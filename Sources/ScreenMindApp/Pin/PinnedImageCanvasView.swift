import AppKit
import CaptureEngine
import CoreGraphics
import ScreenMindCore

@MainActor
protocol PinnedImageCanvasDelegate: AnyObject {
    func pinCanvasDidRequestDrag(by delta: CGSize)
    func pinCanvasDidDoubleClick(shiftPressed: Bool)
    func pinCanvasDidScroll(deltaY: CGFloat, isPrecise: Bool, isMomentum: Bool, modifiers: NSEvent.ModifierFlags)
    func pinCanvasDidRequestContextMenu(at event: NSEvent)
    func pinCanvasDidPressSpace()
    func pinCanvasDidPressEscape()
    func pinCanvasDidRequestShortcut(_ shortcut: PinKeyboardShortcut)
}

enum PinKeyboardShortcut {
    case copyImage
    case saveDefault
    case saveAskPath
    case sendToOCR
    case sendToAI
    case toggleClickThrough
    case newFromClipboard
    case destroyPin
}

/// Pure borderless canvas inside `PinnedImagePanel`.
/// Delegates all `Space` in-place annotation editing to `AnnotationCanvasInteractor`
/// while strictly keeping the desktop bright without any full-screen dark mask (`FR-03.2`).
@MainActor
final class PinnedImageCanvasView: NSView {
    weak var delegate: PinnedImageCanvasDelegate?

    var displayedImage: CGImage {
        didSet { needsDisplay = true }
    }
    var palette: ThemePalette = AppTheme.appleMonochrome.palette {
        didSet { needsDisplay = true }
    }
    var isInlineEditing: Bool = false {
        didSet { needsDisplay = true }
    }
    var showsRimBorder: Bool = true {
        didSet { needsDisplay = true }
    }
    var inlineEditorState: AnnotationEditorState? {
        didSet { needsDisplay = true }
    }
    var transientHUDText: String? {
        didSet { needsDisplay = true }
    }

    let renderer = AnnotationRenderer()

    private let annotationInteractor = AnnotationCanvasInteractor()
    private var trackingArea: NSTrackingArea?
    private var currentMousePoint: CGPoint?
    private var dragStartScreenPoint: CGPoint?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(frame frameRect: NSRect, displayedImage: CGImage) {
        self.displayedImage = displayedImage
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 4
        layer?.masksToBounds = true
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
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    func commitInlineTextFieldIfNeeded() {
        annotationInteractor.commitInlineTextIfNeeded(restoringResponder: self)
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        ctx.saveGState()
        ctx.interpolationQuality = .high
        ctx.translateBy(x: 0, y: bounds.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(displayedImage, in: bounds)
        ctx.restoreGState()

        if isInlineEditing, let editor = inlineEditorState {
            let editingID = editor.inlineTextDraft?.editingElementID
            var liveElements = editingID == nil
                ? editor.document.elements
                : editor.document.elements.filter { $0.id != editingID }
            if let draft = editor.activeDraft {
                liveElements.append(draft)
            }
            if !liveElements.isEmpty,
               let overlay = renderer.renderAnnotationOverlayImage(
                   baseImage: displayedImage,
                   logicalSize: bounds.size,
                   pixelSize: CGSize(width: displayedImage.width, height: displayedImage.height),
                   elements: liveElements
               ) {
                ctx.saveGState()
                ctx.translateBy(x: 0, y: bounds.height)
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(overlay, in: bounds)
                ctx.restoreGState()
            }

            // Soft glowing edge highlight strictly confined to the pin itself (NO full-screen dark veil!)
            let glowColor = AnnotationRGBA(hex: palette.accentPrimaryHex).withAlpha(0.85).cgColor
            ctx.saveGState()
            ctx.setStrokeColor(glowColor)
            ctx.setLineWidth(2.5)
            ctx.stroke(bounds.insetBy(dx: 1.25, dy: 1.25))
            ctx.restoreGState()

            AnnotationCanvasInteractor.drawEditingOverlays(editor: editor, offset: .zero, clipRect: bounds, in: ctx)
            AnnotationCanvasInteractor.drawEraserRingCursor(editor: editor, at: currentMousePoint, within: bounds, in: ctx)
        } else if showsRimBorder {
            // Subtle 6-theme luminous rim when Pin shadow/edge glow is enabled
            let rimPath = CGPath(
                roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                cornerWidth: 4,
                cornerHeight: 4,
                transform: nil
            )
            ctx.saveGState()
            ctx.setStrokeColor(NSColor(hex: palette.pinRimGlowHex, alpha: palette.pinRimBorderAlpha).cgColor)
            ctx.setLineWidth(1.0)
            ctx.addPath(rimPath)
            ctx.strokePath()
            ctx.restoreGState()
        }

        if let hud = transientHUDText, !hud.isEmpty {
            drawTransientHUD(hud, in: ctx)
        }
    }

    private func drawTransientHUD(_ text: String, in ctx: CGContext) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor(hex: palette.tooltipForegroundHex)
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let sz = attrStr.size()
        let pillW = sz.width + 20
        let pillH = sz.height + 10
        let rect = CGRect(x: (bounds.width - pillW) / 2, y: (bounds.height - pillH) / 2, width: pillW, height: pillH)
        let path = CGPath(roundedRect: rect, cornerWidth: pillH / 2, cornerHeight: pillH / 2, transform: nil)

        ctx.saveGState()
        ctx.setFillColor(NSColor(hex: palette.tooltipBackgroundHex, alpha: 0.90).cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.setStrokeColor(NSColor(hex: palette.tooltipForegroundHex, alpha: 0.16).cgColor)
        ctx.setLineWidth(0.8)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()

        attrStr.draw(at: CGPoint(x: rect.minX + 10, y: rect.minY + 5))
    }

    // MARK: - Mouse & Scroll Events

    override func mouseExited(with event: NSEvent) {
        currentMousePoint = nil
        if let editor = inlineEditorState, annotationInteractor.handleMouseMoved(atCanvasPoint: nil, editor: editor) {
            needsDisplay = true
        }
    }

    override func mouseMoved(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        currentMousePoint = local
        guard isInlineEditing, let editor = inlineEditorState else { return }
        if !annotationInteractor.isEditingInlineText,
           (editor.activeTool == nil || editor.activeTool == .text),
           AnnotationCanvasInteractor.hitTestCommittedText(at: local, editor: editor) != nil {
            AnnotationCanvasInteractor.fourWayMoveCursor.set()
        } else if let tool = editor.activeTool {
            if tool == .text {
                NSCursor.iBeam.set()
            } else {
                NSCursor.crosshair.set()
            }
        } else {
            NSCursor.arrow.set()
        }
        if annotationInteractor.handleMouseMoved(atCanvasPoint: local, editor: editor) {
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        let local = convert(event.locationInWindow, from: nil)
        currentMousePoint = local

        if isInlineEditing, let editor = inlineEditorState {
            let consumed = annotationInteractor.handleMouseDown(
                atCanvasPoint: local,
                clickCount: event.clickCount,
                hostView: self,
                canvasOriginInHost: .zero,
                canvasSize: bounds.size,
                editor: editor
            )
            if consumed {
                needsDisplay = true
            } else {
                dragStartScreenPoint = NSEvent.mouseLocation
            }
            return
        }

        if event.clickCount == 2 {
            delegate?.pinCanvasDidDoubleClick(shiftPressed: event.modifierFlags.contains(.shift))
            return
        }

        dragStartScreenPoint = NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        let local = CGPoint(
            x: max(0, min(bounds.width, convert(event.locationInWindow, from: nil).x)),
            y: max(0, min(bounds.height, convert(event.locationInWindow, from: nil).y))
        )
        currentMousePoint = local

        if isInlineEditing, let editor = inlineEditorState,
           annotationInteractor.handleMouseDragged(toCanvasPoint: local, editor: editor) {
            needsDisplay = true
            return
        }

        guard let startScreen = dragStartScreenPoint else { return }
        let curScreen = NSEvent.mouseLocation
        let delta = CGSize(width: curScreen.x - startScreen.x, height: curScreen.y - startScreen.y)
        dragStartScreenPoint = curScreen
        delegate?.pinCanvasDidRequestDrag(by: delta)
    }

    override func mouseUp(with event: NSEvent) {
        dragStartScreenPoint = nil
        if isInlineEditing, let editor = inlineEditorState, annotationInteractor.handleMouseUp(editor: editor) {
            needsDisplay = true
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        delegate?.pinCanvasDidRequestContextMenu(at: event)
    }

    override func scrollWheel(with event: NSEvent) {
        let isMomentum = event.momentumPhase != []
        let editor = isInlineEditing ? inlineEditorState : nil
        // During inline editing, freeze pin zoom so WYSIWYG coordinates stay 1:1; route scroll to annotation tool/shape
        let action = ScrollWheelRouter.route(
            isOverPassthroughRegion: false,
            commandPressed: event.modifierFlags.contains(.command),
            hasActiveAnnotationTool: editor?.activeTool != nil,
            hasSelectedAnnotation: editor?.document.selectedElementID != nil,
            supportsCanvasZoom: !isInlineEditing
        )
        switch action {
        case .adjustAnnotation:
            if let editor, editor.handleScrollWheel(
                deltaY: event.scrollingDeltaY,
                isPrecise: event.hasPreciseScrollingDeltas,
                isMomentum: isMomentum
            ) {
                needsDisplay = true
            }
        case .zoomCanvas:
            delegate?.pinCanvasDidScroll(
                deltaY: event.scrollingDeltaY,
                isPrecise: event.hasPreciseScrollingDeltas,
                isMomentum: isMomentum,
                modifiers: event.modifierFlags
            )
        case .passThrough:
            break
        }
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if event.keyCode == AppKeyCode.space, flags.isEmpty {
            commitInlineTextFieldIfNeeded()
            delegate?.pinCanvasDidPressSpace()
            return
        }

        if event.keyCode == AppKeyCode.escape {
            if ToolbarPopupMenuHelper.isPresented {
                ToolbarPopupMenuHelper.dismiss()
            } else if CompactPopoverRegistry.shared.isAnyPresented {
                CompactPopoverRegistry.shared.dismissTopmost()
            } else if let editor = inlineEditorState, editor.colorPopoverVisible {
                editor.colorPopoverVisible = false
                needsDisplay = true
            } else if annotationInteractor.isEditingInlineText {
                annotationInteractor.cancelInlineText(restoringResponder: self)
            } else if isInlineEditing, inlineEditorState?.document.selectedElementID != nil {
                inlineEditorState?.document.clearSelection()
                needsDisplay = true
            } else if isInlineEditing, inlineEditorState?.activeTool != nil {
                // Exit active tool first without losing annotations (matches PRD state diagram)
                inlineEditorState?.deactivateTool()
            } else {
                delegate?.pinCanvasDidPressEscape()
            }
            return
        }

        if isInlineEditing, (event.keyCode == AppKeyCode.backspace || event.keyCode == AppKeyCode.forwardDelete) {
            inlineEditorState?.deleteSelected()
            return
        }

        if flags.contains(.command), let chars = event.charactersIgnoringModifiers?.lowercased() {
            switch chars {
            case "z" where isInlineEditing:
                flags.contains(.shift) ? inlineEditorState?.redo() : inlineEditorState?.undo()
                return
            case "c":
                delegate?.pinCanvasDidRequestShortcut(.copyImage)
                return
            case "s":
                delegate?.pinCanvasDidRequestShortcut(flags.contains(.shift) ? .saveAskPath : .saveDefault)
                return
            case "v":
                delegate?.pinCanvasDidRequestShortcut(.newFromClipboard)
                return
            case "w" where flags.contains(.shift):
                delegate?.pinCanvasDidRequestShortcut(.destroyPin)
                return
            case "t" where flags.contains(.option):
                delegate?.pinCanvasDidRequestShortcut(.toggleClickThrough)
                return
            case "o" where flags.contains(.shift):
                delegate?.pinCanvasDidRequestShortcut(.sendToOCR)
                return
            case "a" where flags.contains(.option):
                delegate?.pinCanvasDidRequestShortcut(.sendToAI)
                return
            default:
                break
            }
        }

        super.keyDown(with: event)
    }
}
