import AppKit
import CaptureEngine
import CoreGraphics
import ScreenMindCore

enum SelectionOverlayMode {
    case areaCapture
    case ocrCapture
    case repeatRegion(CaptureRegionDescriptor)
    case colorPickerOnly
}

enum SelectionPhase: Equatable {
    case selecting
    case selected
}

@MainActor
protocol SelectionCanvasDelegate: AnyObject {
    func canvasDidActivateSelection(on canvas: SelectionCanvasView, selectionRectInFlippedDisplay: CGRect)
    func canvasDidUpdateSelectionRect(on canvas: SelectionCanvasView, selectionRectInFlippedDisplay: CGRect)
    func canvasDidClearSelection(on canvas: SelectionCanvasView)
    func canvasDidRequestComplete(on canvas: SelectionCanvasView)
    func canvasDidRequestCopyOnly(on canvas: SelectionCanvasView)
    func canvasDidRequestSave(on canvas: SelectionCanvasView, overrideMode: ExportSaveMode?, format: ImageExportFormat)
    func canvasDidRequestInstantOCR(on canvas: SelectionCanvasView)
    func canvasDidPickColor(_ color: SampledColor, format: ColorCopyFormat, finishSession: Bool)
    func canvasDidRequestCancel()
}

/// High-frame-rate flipped `NSView` covering a single display for window snapping, region selection,
/// pixel magnifier color picking, and live 60fps vector annotation editing (delegating annotation editing to `AnnotationCanvasInteractor`).
@MainActor
final class SelectionCanvasView: NSView {
    let snapshot: DisplaySnapshot
    let mode: SelectionOverlayMode
    let editorState: AnnotationEditorState
    let renderer = AnnotationRenderer()

    weak var delegate: SelectionCanvasDelegate?

    private(set) var phase: SelectionPhase = .selecting
    /// Selection rectangle in flipped display-local coordinates (origin top-left of this display, points).
    private(set) var selectionRect: CGRect = .zero

    private var hoveredWindow: DetectedWindowInfo?
    private var hoveredWindowFlippedRect: CGRect?
    private var currentMousePoint: CGPoint?
    private var colorFormat: ColorCopyFormat = .hex
    private var trackingArea: NSTrackingArea?

    private let loupeView = MagnifierLoupeView(frame: .zero)
    private let annotationInteractor = AnnotationCanvasInteractor()

    private var cachedSelectionCropRect: CGRect = .zero
    private var cachedSelectionBaseImage: CGImage?

    private enum SelectionDragOp {
        case none
        case creatingSelection(anchor: CGPoint)
        case movingSelection(startMouse: CGPoint, originalRect: CGRect)
        case resizingSelection(handle: SelectionHandle, originalRect: CGRect)
    }

    private enum SelectionHandle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }

    private var selectionDragOp: SelectionDragOp = .none

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(
        snapshot: DisplaySnapshot,
        mode: SelectionOverlayMode,
        editorState: AnnotationEditorState
    ) {
        self.snapshot = snapshot
        self.mode = mode
        self.editorState = editorState
        super.init(frame: NSRect(origin: .zero, size: snapshot.appKitFrame.size))

        wantsLayer = true
        loupeView.palette = editorState.palette
        loupeView.language = editorState.language
        loupeView.isHidden = true
        addSubview(loupeView)

        if case let .repeatRegion(saved) = mode, saved.displayID == snapshot.id {
            let flipped = appKitLocalToFlipped(saved.displayLocalRect)
            let clamped = flipped.intersection(bounds)
            if !clamped.isNull, clamped.width >= 12, clamped.height >= 12 {
                selectionRect = clamped
                phase = .selected
                invalidateSelectionBaseCache()
            }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if case .colorPickerOnly = mode {
            addCursorRect(bounds, cursor: .crosshair)
        } else if phase == .selecting {
            addCursorRect(bounds, cursor: .crosshair)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        if case .colorPickerOnly = mode {
            NSCursor.crosshair.set()
            return
        }
        if phase == .selecting {
            NSCursor.crosshair.set()
            return
        }
        let local = convert(event.locationInWindow, from: nil)
        updateCursorForSelectedPhase(at: local)
    }

    // MARK: - Coordination API

    func clearSelectionBecauseAnotherDisplayActivated() {
        annotationInteractor.commitInlineTextIfNeeded()
        phase = .selecting
        selectionRect = .zero
        hoveredWindow = nil
        hoveredWindowFlippedRect = nil
        currentMousePoint = nil
        loupeView.isHidden = true
        invalidateSelectionBaseCache()
        needsDisplay = true
    }

    func notifyInitialSelectionIfNeeded() {
        if phase == .selected, selectionRect.width >= 12, selectionRect.height >= 12 {
            delegate?.canvasDidActivateSelection(on: self, selectionRectInFlippedDisplay: selectionRect)
        }
    }

    func refreshCursorAtCurrentMouse() {
        let globalMouse = NSEvent.mouseLocation
        guard snapshot.appKitFrame.contains(globalMouse) else { return }
        let localAppKit = CGPoint(
            x: globalMouse.x - snapshot.appKitFrame.minX,
            y: globalMouse.y - snapshot.appKitFrame.minY
        )
        let flippedLocal = CGPoint(x: localAppKit.x, y: bounds.height - localAppKit.y)
        currentMousePoint = flippedLocal

        if case .colorPickerOnly = mode {
            NSCursor.crosshair.set()
            updateMagnifier(at: flippedLocal)
            needsDisplay = true
        } else if phase == .selecting {
            NSCursor.crosshair.set()
            hoveredWindow = WindowHitDetector.hitTest(
                globalPoint: globalMouse,
                windowsFrontToBack: snapshot.windows,
                displayFrame: snapshot.appKitFrame
            )
            if let win = hoveredWindow {
                let winLocalAppKit = CoordinateMapper.globalToDisplayLocal(win.appKitFrame, displayAppKitFrame: snapshot.appKitFrame)
                hoveredWindowFlippedRect = appKitLocalToFlipped(winLocalAppKit)
            } else {
                hoveredWindowFlippedRect = nil
            }
            updateMagnifier(at: flippedLocal)
            needsDisplay = true
        }
    }

    func handleEscapeKey() {
        if ToolbarPopupMenuHelper.isPresented {
            ToolbarPopupMenuHelper.dismiss()
        } else if editorState.colorPopoverVisible {
            editorState.colorPopoverVisible = false
            needsDisplay = true
        } else if annotationInteractor.isEditingInlineText {
            annotationInteractor.cancelInlineText(restoringResponder: self)
        } else if editorState.document.selectedElementID != nil {
            editorState.document.clearSelection()
            needsDisplay = true
        } else if editorState.activeTool != nil {
            editorState.deactivateTool()
        } else {
            delegate?.canvasDidRequestCancel()
        }
    }

    func renderFinalCapturedAsset() -> CapturedImageAsset? {
        annotationInteractor.commitInlineTextIfNeeded(restoringResponder: self)
        guard phase == .selected, selectionRect.width >= 2, selectionRect.height >= 2,
              let baseImage = currentSelectionBaseImage() else {
            return nil
        }

        let composite = renderer.renderComposite(
            baseImage: baseImage,
            logicalSize: selectionRect.size,
            document: editorState.document,
            activeDraft: nil
        ) ?? baseImage

        let descriptor = currentRegionDescriptor()
        return CapturedImageAsset(
            cgImage: composite,
            logicalSize: selectionRect.size,
            backingScaleFactor: snapshot.backingScaleFactor,
            region: descriptor,
            sourceTitle: hoveredWindow?.ownerName
        )
    }

    func currentRegionDescriptor() -> CaptureRegionDescriptor? {
        guard phase == .selected, selectionRect.width >= 2, selectionRect.height >= 2 else { return nil }
        let localAppKit = flippedToAppKitLocal(selectionRect)
        let globalAppKit = CoordinateMapper.displayLocalToGlobal(localAppKit, displayAppKitFrame: snapshot.appKitFrame)
        return CaptureRegionDescriptor(
            displayID: snapshot.id,
            appKitRect: globalAppKit,
            displayLocalRect: localAppKit,
            backingScaleFactor: snapshot.backingScaleFactor
        )
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        ctx.saveGState()
        ctx.translateBy(x: 0, y: bounds.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(snapshot.cgImage, in: bounds)
        ctx.restoreGState()

        if case .colorPickerOnly = mode {
            drawColorPickerCrosshair(in: ctx)
            return
        }

        let activeCutout: CGRect? = {
            if phase == .selected, selectionRect.width > 1, selectionRect.height > 1 {
                return selectionRect
            }
            return hoveredWindowFlippedRect
        }()

        ctx.saveGState()
        let maskPath = CGMutablePath()
        maskPath.addRect(bounds)
        if let cutout = activeCutout {
            maskPath.addRect(cutout)
        }
        ctx.addPath(maskPath)
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: phase == .selected ? 0.42 : 0.34))
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()

        if phase == .selecting, let winRect = hoveredWindowFlippedRect {
            drawSelectionFrame(rect: winRect, isSnapPreview: true, in: ctx)
            if let win = hoveredWindow {
                let title = win.title.isEmpty ? win.ownerName : "\(win.ownerName) · \(win.title)"
                drawDimensionPill(text: "\(Int(winRect.width)) × \(Int(winRect.height)) · \(title)", above: winRect, in: ctx)
            }
            return
        }

        guard phase == .selected, selectionRect.width > 1, selectionRect.height > 1 else { return }

        if let base = currentSelectionBaseImage() {
            let editingID = editorState.inlineTextDraft?.editingElementID
            var liveElements = editingID == nil
                ? editorState.document.elements
                : editorState.document.elements.filter { $0.id != editingID }
            if let draft = editorState.activeDraft {
                liveElements.append(draft)
            }
            if !liveElements.isEmpty,
               let overlayImage = renderer.renderAnnotationOverlayImage(
                   baseImage: base,
                   logicalSize: selectionRect.size,
                   pixelSize: CGSize(width: base.width, height: base.height),
                   elements: liveElements
               ) {
                ctx.saveGState()
                ctx.clip(to: selectionRect)
                ctx.translateBy(x: selectionRect.minX, y: selectionRect.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(overlayImage, in: CGRect(origin: .zero, size: selectionRect.size))
                ctx.restoreGState()
            }
        }

        AnnotationCanvasInteractor.drawEditingOverlays(
            editor: editorState,
            offset: selectionRect.origin,
            clipRect: selectionRect,
            in: ctx
        )

        drawSelectionFrame(rect: selectionRect, isSnapPreview: false, in: ctx)
        drawSelectionHandles(for: selectionRect, in: ctx)
        drawDimensionPill(
            text: "\(Int(selectionRect.width.rounded())) × \(Int(selectionRect.height.rounded()))",
            above: selectionRect,
            in: ctx
        )

        AnnotationCanvasInteractor.drawEraserRingCursor(
            editor: editorState,
            at: currentMousePoint,
            within: selectionRect,
            in: ctx
        )
    }

    private func drawColorPickerCrosshair(in ctx: CGContext) {
        guard let p = currentMousePoint else { return }
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.78))
        ctx.setLineWidth(1)
        ctx.move(to: CGPoint(x: p.x - 14, y: p.y))
        ctx.addLine(to: CGPoint(x: p.x + 14, y: p.y))
        ctx.move(to: CGPoint(x: p.x, y: p.y - 14))
        ctx.addLine(to: CGPoint(x: p.x, y: p.y + 14))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawSelectionFrame(rect: CGRect, isSnapPreview: Bool, in ctx: CGContext) {
        let palette = editorState.palette
        let strokeColor = palette.selectionStrokeNSColor.withAlphaComponent(0.96).cgColor
        let haloColor = palette.selectionHaloNSColor.cgColor

        ctx.saveGState()
        ctx.setStrokeColor(haloColor)
        ctx.setLineWidth(isSnapPreview ? 3.4 : 3.0)
        ctx.stroke(rect.insetBy(dx: -0.5, dy: -0.5))

        ctx.setStrokeColor(strokeColor)
        ctx.setLineWidth(isSnapPreview ? 2.0 : 1.8)
        if isSnapPreview {
            ctx.setLineDash(phase: 0, lengths: [6, 3])
        }
        ctx.stroke(rect)
        ctx.restoreGState()
    }

    private func drawSelectionHandles(for rect: CGRect, in ctx: CGContext) {
        let handleSize: CGFloat = 7
        for (_, center) in selectionHandlePoints(for: rect) {
            let box = CGRect(x: center.x - handleSize / 2, y: center.y - handleSize / 2, width: handleSize, height: handleSize)
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.fillEllipse(in: box)
            ctx.setStrokeColor(AnnotationRGBA(hex: editorState.palette.accentPrimaryHex).cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: box)
        }
    }

    private func drawDimensionPill(text: String, above rect: CGRect, in ctx: CGContext) {
        let palette = editorState.palette
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor(hex: palette.tooltipForegroundHex)
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let textSize = attrStr.size()
        let padH: CGFloat = 8
        let pillW = min(bounds.width - 16, textSize.width + padH * 2)
        let pillH: CGFloat = 22

        let x = max(8, min(bounds.maxX - pillW - 8, rect.minX))
        let y = (rect.minY - pillH - 6 < 8) ? (rect.minY + 8) : (rect.minY - pillH - 6)
        let pillRect = CGRect(x: x, y: y, width: pillW, height: pillH)
        let path = CGPath(roundedRect: pillRect, cornerWidth: 6, cornerHeight: 6, transform: nil)

        ctx.saveGState()
        ctx.setFillColor(NSColor(hex: palette.tooltipBackgroundHex, alpha: 0.90).cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.setStrokeColor(NSColor(hex: palette.tooltipForegroundHex, alpha: 0.16).cgColor)
        ctx.setLineWidth(0.8)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()

        attrStr.draw(at: CGPoint(x: pillRect.minX + padH, y: pillRect.minY + (pillH - textSize.height) / 2))
    }

    // MARK: - Mouse Events

    override func mouseExited(with event: NSEvent) {
        currentMousePoint = nil
        hoveredWindow = nil
        hoveredWindowFlippedRect = nil
        loupeView.isHidden = true
        _ = annotationInteractor.handleMouseMoved(atCanvasPoint: nil, editor: editorState)
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        currentMousePoint = local

        if case .colorPickerOnly = mode {
            NSCursor.crosshair.set()
            updateMagnifier(at: local)
            needsDisplay = true
            return
        }

        if phase == .selecting {
            NSCursor.crosshair.set()
            hoveredWindow = WindowHitDetector.hitTest(
                globalPoint: NSEvent.mouseLocation,
                windowsFrontToBack: snapshot.windows,
                displayFrame: snapshot.appKitFrame
            )
            if let win = hoveredWindow {
                let localAppKit = CoordinateMapper.globalToDisplayLocal(win.appKitFrame, displayAppKitFrame: snapshot.appKitFrame)
                hoveredWindowFlippedRect = appKitLocalToFlipped(localAppKit)
            } else {
                hoveredWindowFlippedRect = nil
            }
            updateMagnifier(at: local)
            needsDisplay = true
            return
        }

        loupeView.isHidden = true
        updateCursorForSelectedPhase(at: local)
        let canvasPt = selectionRect.contains(local) ? toCanvasPoint(local) : nil
        if annotationInteractor.handleMouseMoved(atCanvasPoint: canvasPt, editor: editorState) {
            needsDisplay = true
        }
    }

    private func updateCursorForSelectedPhase(at local: CGPoint) {
        if let handle = hitTestSelectionHandle(at: local) {
            cursor(for: handle).set()
            return
        }
        if selectionRect.contains(local) {
            if !annotationInteractor.isEditingInlineText,
               (editorState.activeTool == nil || editorState.activeTool == .text),
               AnnotationCanvasInteractor.hitTestCommittedText(at: toCanvasPoint(local), editor: editorState) != nil {
                AnnotationCanvasInteractor.fourWayMoveCursor.set()
                return
            }
            if let tool = editorState.activeTool {
                if tool == .text {
                    NSCursor.iBeam.set()
                } else {
                    NSCursor.crosshair.set()
                }
            } else {
                NSCursor.openHand.set()
            }
            return
        }
        NSCursor.crosshair.set()
    }

    private func cursor(for handle: SelectionHandle) -> NSCursor {
        switch handle {
        case .left, .right: .resizeLeftRight
        case .top, .bottom: .resizeUpDown
        case .topLeft, .topRight, .bottomLeft, .bottomRight: .crosshair
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        let local = convert(event.locationInWindow, from: nil)
        currentMousePoint = local

        if case .colorPickerOnly = mode {
            if let color = sampleColorAtFlippedPoint(local) {
                delegate?.canvasDidPickColor(color, format: colorFormat, finishSession: true)
            }
            return
        }

        if phase == .selecting {
            selectionDragOp = .creatingSelection(anchor: local)
            updateMagnifier(at: local)
            needsDisplay = true
            return
        }

        // 1. Check 8 selection resize handles first
        if let selHandle = hitTestSelectionHandle(at: local) {
            annotationInteractor.commitInlineTextIfNeeded(restoringResponder: self)
            selectionDragOp = .resizingSelection(handle: selHandle, originalRect: selectionRect)
            updateMagnifier(at: local)
            return
        }

        // 2. Click outside selection clears transient annotation focus
        guard selectionRect.contains(local) else {
            annotationInteractor.commitInlineTextIfNeeded(restoringResponder: self)
            editorState.document.clearSelection()
            needsDisplay = true
            return
        }

        // 3. Delegate annotation creation / secondary editing / erasing to shared interactor
        let consumed = annotationInteractor.handleMouseDown(
            atCanvasPoint: toCanvasPoint(local),
            clickCount: event.clickCount,
            hostView: self,
            canvasOriginInHost: selectionRect.origin,
            canvasSize: selectionRect.size,
            editor: editorState
        )
        if consumed {
            needsDisplay = true
            return
        }

        // 4. Otherwise drag the entire selection box & display magnifier during fine adjustment
        NSCursor.closedHand.set()
        selectionDragOp = .movingSelection(startMouse: local, originalRect: selectionRect)
        updateMagnifier(at: local)
    }

    override func mouseDragged(with event: NSEvent) {
        let local = clampedToBounds(convert(event.locationInWindow, from: nil))
        currentMousePoint = local

        if annotationInteractor.handleMouseDragged(toCanvasPoint: toCanvasPoint(local), editor: editorState) {
            needsDisplay = true
            return
        }

        switch selectionDragOp {
        case .none:
            break

        case let .creatingSelection(anchor):
            let dragged = CGRect(
                x: min(anchor.x, local.x),
                y: min(anchor.y, local.y),
                width: abs(local.x - anchor.x),
                height: abs(local.y - anchor.y)
            )
            if dragged.width >= 4 || dragged.height >= 4 {
                phase = .selected
                selectionRect = dragged
                invalidateSelectionBaseCache()
                updateMagnifier(at: local)
                // Do NOT present floating toolbar mid-drag (wait until mouseUp confirms >= 8x8 per FR-02)
                needsDisplay = true
            }

        case let .movingSelection(startMouse, originalRect):
            let dx = local.x - startMouse.x
            let dy = local.y - startMouse.y
            var next = originalRect.offsetBy(dx: dx, dy: dy)
            next.origin.x = max(0, min(bounds.width - next.width, next.origin.x))
            next.origin.y = max(0, min(bounds.height - next.height, next.origin.y))
            selectionRect = next
            invalidateSelectionBaseCache()
            updateMagnifier(at: local)
            delegate?.canvasDidUpdateSelectionRect(on: self, selectionRectInFlippedDisplay: selectionRect)
            needsDisplay = true

        case let .resizingSelection(handle, originalRect):
            selectionRect = resizedSelectionRect(originalRect, handle: handle, to: local)
            invalidateSelectionBaseCache()
            updateMagnifier(at: local)
            delegate?.canvasDidUpdateSelectionRect(on: self, selectionRectInFlippedDisplay: selectionRect)
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        if annotationInteractor.handleMouseUp(editor: editorState) {
            needsDisplay = true
            return
        }

        defer { selectionDragOp = .none }

        switch selectionDragOp {
        case .creatingSelection:
            loupeView.isHidden = true
            if phase == .selecting, let winRect = hoveredWindowFlippedRect {
                selectionRect = winRect
                phase = .selected
                invalidateSelectionBaseCache()
                if case .ocrCapture = mode {
                    delegate?.canvasDidRequestInstantOCR(on: self)
                } else {
                    delegate?.canvasDidActivateSelection(on: self, selectionRectInFlippedDisplay: selectionRect)
                }
            } else if phase == .selected, selectionRect.width >= 8, selectionRect.height >= 8 {
                if case .ocrCapture = mode {
                    delegate?.canvasDidRequestInstantOCR(on: self)
                } else {
                    delegate?.canvasDidActivateSelection(on: self, selectionRectInFlippedDisplay: selectionRect)
                }
            } else {
                phase = .selecting
                selectionRect = .zero
                delegate?.canvasDidClearSelection(on: self)
            }
            needsDisplay = true

        case .movingSelection, .resizingSelection:
            loupeView.isHidden = true
            delegate?.canvasDidUpdateSelectionRect(on: self, selectionRectInFlippedDisplay: selectionRect)
            let local = convert(event.locationInWindow, from: nil)
            updateCursorForSelectedPhase(at: local)
            needsDisplay = true

        case .none:
            break
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if annotationInteractor.isEditingInlineText {
            annotationInteractor.commitInlineTextIfNeeded(restoringResponder: self)
            return
        }
        if editorState.activeTool != nil {
            editorState.deactivateTool()
            return
        }
        delegate?.canvasDidRequestCancel()
    }

    override func scrollWheel(with event: NSEvent) {
        guard phase == .selected else { return }
        let action = ScrollWheelRouter.route(
            isOverPassthroughRegion: false,
            commandPressed: event.modifierFlags.contains(.command),
            hasActiveAnnotationTool: editorState.activeTool != nil,
            hasSelectedAnnotation: editorState.document.selectedElementID != nil,
            supportsCanvasZoom: false
        )
        if action == .adjustAnnotation,
           editorState.handleScrollWheel(
               deltaY: event.scrollingDeltaY,
               isPrecise: event.hasPreciseScrollingDeltas,
               isMomentum: event.momentumPhase != []
           ) {
            needsDisplay = true
        }
    }

    // MARK: - Keyboard Shortcuts

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        switch event.keyCode {
        case AppKeyCode.escape:
            handleEscapeKey()
            return

        case AppKeyCode.tab:
            colorFormat.toggle()
            loupeView.colorFormat = colorFormat
            needsDisplay = true
            return

        case AppKeyCode.returnKey, AppKeyCode.enterKeypad:
            if phase == .selected {
                delegate?.canvasDidRequestComplete(on: self)
            }
            return

        case AppKeyCode.backspace, AppKeyCode.forwardDelete:
            if editorState.document.selectedElementID != nil {
                editorState.deleteSelected()
            }
            return

        default:
            break
        }

        if flags.contains(.command), let chars = event.charactersIgnoringModifiers?.lowercased() {
            switch chars {
            case "z":
                flags.contains(.shift) ? editorState.redo() : editorState.undo()
                return
            case "c":
                if phase == .selected { delegate?.canvasDidRequestCopyOnly(on: self) }
                return
            case "s":
                if phase == .selected {
                    delegate?.canvasDidRequestSave(on: self, overrideMode: flags.contains(.shift) ? .askEveryTime : nil, format: .png)
                }
                return
            default:
                break
            }
        }

        // Single-key 'c' copies live cursor color anytime during selecting, color picking, or fine adjustment (FR-01.3)
        if flags.isEmpty, event.charactersIgnoringModifiers?.lowercased() == "c",
           !annotationInteractor.isEditingInlineText, editorState.activeTool == nil {
            if let pt = currentMousePoint, let color = sampleColorAtFlippedPoint(pt) {
                delegate?.canvasDidPickColor(color, format: colorFormat, finishSession: modeIsColorPickerOnly)
            }
            return
        }

        // Arrow keys: 1px (or 10px with Shift) micro-nudge of selection rect + update magnifier at corner
        if phase == .selected, editorState.activeTool == nil {
            let step: CGFloat = flags.contains(.shift) ? 10 : 1
            var dx: CGFloat = 0
            var dy: CGFloat = 0
            switch event.keyCode {
            case AppKeyCode.leftArrow: dx = -step
            case AppKeyCode.rightArrow: dx = step
            case AppKeyCode.downArrow: dy = step
            case AppKeyCode.upArrow: dy = -step
            default: break
            }
            if dx != 0 || dy != 0 {
                var next = selectionRect.offsetBy(dx: dx, dy: dy)
                next.origin.x = max(0, min(bounds.width - next.width, next.origin.x))
                next.origin.y = max(0, min(bounds.height - next.height, next.origin.y))
                selectionRect = next
                invalidateSelectionBaseCache()
                if let pt = currentMousePoint {
                    updateMagnifier(at: pt)
                }
                delegate?.canvasDidUpdateSelectionRect(on: self, selectionRectInFlippedDisplay: selectionRect)
                needsDisplay = true
                return
            }
        }

        super.keyDown(with: event)
    }

    // MARK: - Helpers

    private var modeIsColorPickerOnly: Bool {
        if case .colorPickerOnly = mode { return true }
        return false
    }

    private func toCanvasPoint(_ flippedDisplayPoint: CGPoint) -> CGPoint {
        CGPoint(x: flippedDisplayPoint.x - selectionRect.minX, y: flippedDisplayPoint.y - selectionRect.minY)
    }

    private func clampedToBounds(_ p: CGPoint) -> CGPoint {
        CGPoint(x: max(0, min(bounds.width, p.x)), y: max(0, min(bounds.height, p.y)))
    }

    private func appKitLocalToFlipped(_ appKitLocal: CGRect) -> CGRect {
        CGRect(x: appKitLocal.minX, y: bounds.height - appKitLocal.maxY, width: appKitLocal.width, height: appKitLocal.height)
    }

    private func flippedToAppKitLocal(_ flipped: CGRect) -> CGRect {
        CGRect(x: flipped.minX, y: bounds.height - flipped.maxY, width: flipped.width, height: flipped.height)
    }

    private func invalidateSelectionBaseCache() {
        cachedSelectionCropRect = .zero
        cachedSelectionBaseImage = nil
    }

    private func currentSelectionBaseImage() -> CGImage? {
        if cachedSelectionCropRect == selectionRect, let cached = cachedSelectionBaseImage {
            return cached
        }
        let localAppKit = flippedToAppKitLocal(selectionRect)
        let pixelRect = CoordinateMapper.displayLocalToImagePixelRect(
            localAppKit,
            displaySize: snapshot.appKitFrame.size,
            imagePixelSize: CGSize(width: snapshot.cgImage.width, height: snapshot.cgImage.height)
        )
        guard pixelRect.width >= 1, pixelRect.height >= 1,
              let cropped = snapshot.cgImage.cropping(to: pixelRect) else {
            return nil
        }
        cachedSelectionCropRect = selectionRect
        cachedSelectionBaseImage = cropped
        return cropped
    }

    private func sampleColorAtFlippedPoint(_ flippedPoint: CGPoint) -> SampledColor? {
        let localAppKitPoint = CGPoint(x: flippedPoint.x, y: bounds.height - flippedPoint.y)
        let pixelPt = CoordinateMapper.displayLocalPointToImagePixel(
            localAppKitPoint,
            displaySize: snapshot.appKitFrame.size,
            imagePixelSize: CGSize(width: snapshot.cgImage.width, height: snapshot.cgImage.height)
        )
        return PixelColorSampler.sampleColor(in: snapshot.cgImage, atPixel: pixelPt)
    }

    private func updateMagnifier(at flippedPoint: CGPoint) {
        let localAppKitPoint = CGPoint(x: flippedPoint.x, y: bounds.height - flippedPoint.y)
        let pixelPt = CoordinateMapper.displayLocalPointToImagePixel(
            localAppKitPoint,
            displaySize: snapshot.appKitFrame.size,
            imagePixelSize: CGSize(width: snapshot.cgImage.width, height: snapshot.cgImage.height)
        )
        loupeView.patch = PixelColorSampler.sampleMagnifierPatch(in: snapshot.cgImage, centerPixel: pixelPt, radius: 5)
        loupeView.colorFormat = colorFormat
        loupeView.isHidden = false

        let size = MagnifierLoupeView.loupeSize
        let offset: CGFloat = 18
        var x = flippedPoint.x + offset
        var y = flippedPoint.y + offset
        if x + size.width > bounds.maxX - 10 { x = flippedPoint.x - size.width - offset }
        if y + size.height > bounds.maxY - 10 { y = flippedPoint.y - size.height - offset }
        let clampedX = min(max(8, bounds.maxX - size.width - 8), max(8, x))
        let clampedY = min(max(8, bounds.maxY - size.height - 8), max(8, y))
        loupeView.frame = CGRect(x: clampedX, y: clampedY, width: size.width, height: size.height)
    }

    private func selectionHandlePoints(for rect: CGRect) -> [(SelectionHandle, CGPoint)] {
        [
            (.topLeft, CGPoint(x: rect.minX, y: rect.minY)),
            (.top, CGPoint(x: rect.midX, y: rect.minY)),
            (.topRight, CGPoint(x: rect.maxX, y: rect.minY)),
            (.right, CGPoint(x: rect.maxX, y: rect.midY)),
            (.bottomRight, CGPoint(x: rect.maxX, y: rect.maxY)),
            (.bottom, CGPoint(x: rect.midX, y: rect.maxY)),
            (.bottomLeft, CGPoint(x: rect.minX, y: rect.maxY)),
            (.left, CGPoint(x: rect.minX, y: rect.midY))
        ]
    }

    private func hitTestSelectionHandle(at pt: CGPoint) -> SelectionHandle? {
        for (handle, center) in selectionHandlePoints(for: selectionRect) {
            if hypot(pt.x - center.x, pt.y - center.y) <= 8 {
                return handle
            }
        }
        return nil
    }

    private func resizedSelectionRect(_ rect: CGRect, handle: SelectionHandle, to pt: CGPoint) -> CGRect {
        var minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        switch handle {
        case .topLeft: minX = pt.x; minY = pt.y
        case .top: minY = pt.y
        case .topRight: maxX = pt.x; minY = pt.y
        case .right: maxX = pt.x
        case .bottomRight: maxX = pt.x; maxY = pt.y
        case .bottom: maxY = pt.y
        case .bottomLeft: minX = pt.x; maxY = pt.y
        case .left: minX = pt.x
        }
        let nMinX = max(0, min(minX, maxX))
        let nMaxX = min(bounds.width, max(minX, maxX))
        let nMinY = max(0, min(minY, maxY))
        let nMaxY = min(bounds.height, max(minY, maxY))
        return CGRect(x: nMinX, y: nMinY, width: max(12, nMaxX - nMinX), height: max(12, nMaxY - nMinY))
    }
}
