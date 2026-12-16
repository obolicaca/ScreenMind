import AppKit
import CaptureEngine
import Combine
import CoreGraphics
import ScreenMindCore

/// Named macOS hardware virtual key codes used by capture and pin canvases (eliminates magic numbers).
enum AppKeyCode {
    static let returnKey: UInt16 = 36
    static let tab: UInt16 = 48
    static let space: UInt16 = 49
    static let backspace: UInt16 = 51
    static let escape: UInt16 = 53
    static let enterKeypad: UInt16 = 76
    static let forwardDelete: UInt16 = 117
    static let leftArrow: UInt16 = 123
    static let rightArrow: UInt16 = 124
    static let downArrow: UInt16 = 125
    static let upArrow: UInt16 = 126
}

/// Shared AppKit annotation interaction, inline-text editor, and vector overlay renderer
/// reused by both `SelectionCanvasView` (full-screen capture) and `PinnedImageCanvasView` (`Space` inline edit).
@MainActor
final class AnnotationCanvasInteractor: NSObject, NSTextFieldDelegate {
    private enum DragOp {
        case none
        case movingAnnotation(id: UUID, startPoint: CGPoint, original: AnnotationElement, didPushUndo: Bool)
        case resizingHandle(id: UUID, handle: ElementHandle, original: AnnotationElement, didPushUndo: Bool)
        case drawingNew(tool: AnnotationToolKind, startPoint: CGPoint)
        case wholeObjectErasing(didPushUndo: Bool)
    }

    private var dragOp: DragOp = .none
    private var inlineTextField: NSTextField?
    private var inlineTextMaxWidth: CGFloat = 260
    private var inlineStyleCancellable: AnyCancellable?
    private weak var hostView: NSView?
    private weak var activeEditor: AnnotationEditorState?

    var isEditingInlineText: Bool { inlineTextField != nil }
    var isDraggingAnnotation: Bool {
        if case .none = dragOp { return false }
        return true
    }

    // MARK: - Inline Text Lifecycle

    func commitInlineTextIfNeeded(restoringResponder responder: NSResponder? = nil) {
        guard let field = inlineTextField, let editor = activeEditor else { return }
        inlineStyleCancellable?.cancel()
        inlineStyleCancellable = nil
        editor.inlineTextDraft?.text = field.stringValue
        field.removeFromSuperview()
        inlineTextField = nil
        editor.commitInlineTextIfNeeded()
        if let responder {
            hostView?.window?.makeFirstResponder(responder)
        }
        hostView?.needsDisplay = true
    }

    func cancelInlineText(restoringResponder responder: NSResponder? = nil) {
        inlineStyleCancellable?.cancel()
        inlineStyleCancellable = nil
        inlineTextField?.removeFromSuperview()
        inlineTextField = nil
        activeEditor?.cancelInlineText()
        if let responder {
            hostView?.window?.makeFirstResponder(responder)
        }
        hostView?.needsDisplay = true
    }

    func beginInlineText(
        in hostView: NSView,
        canvasOriginInHost: CGPoint,
        canvasSize: CGSize,
        atCanvasPoint canvasPoint: CGPoint,
        existing: AnnotationElement?,
        editor: AnnotationEditorState
    ) {
        commitInlineTextIfNeeded()
        self.hostView = hostView
        self.activeEditor = editor

        let origin: CGPoint
        let initialText: String
        if let existing, case let .text(content, orig, _, _) = existing.payload {
            origin = orig
            initialText = content
            editor.beginInlineText(at: orig, existingElement: existing)
        } else {
            origin = canvasPoint
            initialText = ""
            editor.beginInlineText(at: canvasPoint, existingElement: nil)
        }

        let fieldX = canvasOriginInHost.x + origin.x
        let fieldY = canvasOriginInHost.y + origin.y
        let maxW = max(120, canvasSize.width - origin.x - 8)
        self.inlineTextMaxWidth = maxW

        let field = NSTextField(
            frame: CGRect(x: fieldX, y: fieldY, width: min(260, maxW), height: max(28, editor.style.fontSize * 1.45 + 10))
        )
        field.allowsEditingTextAttributes = true
        field.stringValue = initialText
        field.placeholderString = "输入标注文字…"
        field.backgroundColor = NSColor.white.withAlphaComponent(0.15)
        field.drawsBackground = true
        field.isBordered = false
        field.focusRingType = .none
        field.wantsLayer = true
        field.layer?.cornerRadius = 4
        field.layer?.borderWidth = 1
        field.layer?.borderColor = AnnotationRGBA(hex: editor.palette.accentPrimaryHex).cgColor
        field.delegate = self
        hostView.addSubview(field)
        inlineTextField = field
        hostView.window?.makeFirstResponder(field)
        applyStyleToInlineTextField(field, style: editor.style)

        inlineStyleCancellable = editor.$style
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] nextStyle in
                guard let self, let activeField = self.inlineTextField else { return }
                self.applyStyleToInlineTextField(activeField, style: nextStyle)
            }
    }

    private func applyStyleToInlineTextField(_ field: NSTextField, style: AnnotationStyle) {
        let attrs = style.textStyle.attributedAttributes(
            fontSize: style.fontSize,
            color: style.color,
            opacity: style.opacity,
            includeShadow: false
        )
        if let font = attrs[.font] as? NSFont {
            field.font = font
        }
        if let fg = attrs[.foregroundColor] as? NSColor {
            field.textColor = fg
        }

        if let textView = field.currentEditor() as? NSTextView {
            textView.typingAttributes = attrs
            if !textView.hasMarkedText(), let storage = textView.textStorage, storage.length > 0 {
                let sel = textView.selectedRange()
                storage.setAttributes(attrs, range: NSRange(location: 0, length: storage.length))
                textView.setSelectedRange(sel)
            }
        } else {
            field.attributedStringValue = NSAttributedString(string: field.stringValue, attributes: attrs)
        }

        // Resize field frame cleanly to fit updated font size & content without clipping
        let sample = field.stringValue.isEmpty ? "输入标注文字…" : field.stringValue
        let measured = NSAttributedString(string: sample, attributes: attrs).size()
        var frame = field.frame
        frame.size.height = max(28, ceil(max(measured.height, style.fontSize * 1.35)) + 10)
        frame.size.width = min(inlineTextMaxWidth, max(160, ceil(measured.width) + 28))
        field.frame = frame
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let field = inlineTextField, let editor = activeEditor else { return }
        if let textView = field.currentEditor() as? NSTextView, !textView.hasMarkedText() {
            let attrs = editor.style.textStyle.attributedAttributes(
                fontSize: editor.style.fontSize,
                color: editor.style.color,
                opacity: editor.style.opacity,
                includeShadow: false
            )
            textView.typingAttributes = attrs
            let measured = NSAttributedString(string: field.stringValue.isEmpty ? " " : field.stringValue, attributes: attrs).size()
            var frame = field.frame
            frame.size.width = min(inlineTextMaxWidth, max(160, ceil(measured.width) + 28))
            frame.size.height = max(frame.size.height, ceil(measured.height) + 10)
            field.frame = frame
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitInlineTextIfNeeded(restoringResponder: hostView)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelInlineText(restoringResponder: hostView)
            return true
        }
        return false
    }

    // MARK: - Hover, Mouse Down, Drag & Up

    func handleMouseMoved(atCanvasPoint canvasPt: CGPoint?, editor: AnnotationEditorState) -> Bool {
        guard let canvasPt, editor.activeTool == .eraser else {
            let hadHover = editor.hoverWholeEraseElementID != nil || editor.cursorCanvasPoint != nil
            editor.hoverWholeEraseElementID = nil
            editor.cursorCanvasPoint = nil
            return hadHover
        }

        editor.cursorCanvasPoint = canvasPt
        if editor.style.eraserMode == .wholeObject {
            editor.hoverWholeEraseElementID = editor.document.hitTestElementID(
                at: canvasPt,
                tolerance: max(6, editor.style.eraserDiameter / 2)
            )
        } else {
            editor.hoverWholeEraseElementID = nil
        }
        return true
    }

    /// Attempts to consume a mouseDown inside the annotation canvas.
    /// Returns `true` if the interactor consumed the event (annotation create / edit / erase);
    /// returns `false` if the host view should treat it as a canvas/window drag.
    func handleMouseDown(
        atCanvasPoint canvasPt: CGPoint,
        clickCount: Int,
        hostView: NSView,
        canvasOriginInHost: CGPoint,
        canvasSize: CGSize,
        editor: AnnotationEditorState
    ) -> Bool {
        self.hostView = hostView
        self.activeEditor = editor

        if inlineTextField != nil {
            commitInlineTextIfNeeded(restoringResponder: hostView)
        }

        // 1. Existing transient selected element handles or body
        if let selected = editor.document.selectedElement {
            if let handle = selected.hitTestHandle(at: canvasPt, tolerance: 9) {
                dragOp = .resizingHandle(id: selected.id, handle: handle, original: selected, didPushUndo: false)
                return true
            }
            if selected.hitTest(point: canvasPt, tolerance: 7) {
                if case .text = selected.payload, clickCount == 2 {
                    beginInlineText(
                        in: hostView,
                        canvasOriginInHost: canvasOriginInHost,
                        canvasSize: canvasSize,
                        atCanvasPoint: canvasPt,
                        existing: selected,
                        editor: editor
                    )
                    return true
                }
                dragOp = .movingAnnotation(id: selected.id, startPoint: canvasPt, original: selected, didPushUndo: false)
                return true
            }
        }

        // 2. Active annotation tool
        if let tool = editor.activeTool {
            switch tool {
            case .stepCounter:
                editor.document.addStepCounter(at: canvasPt, style: editor.style)
                return true

            case .text:
                beginInlineText(
                    in: hostView,
                    canvasOriginInHost: canvasOriginInHost,
                    canvasSize: canvasSize,
                    atCanvasPoint: canvasPt,
                    existing: nil,
                    editor: editor
                )
                return true

            case .eraser:
                if editor.style.eraserMode == .wholeObject {
                    let hit = editor.document.eraseWholeObject(
                        at: canvasPt,
                        tolerance: max(6, editor.style.eraserDiameter / 2),
                        recordUndo: true
                    )
                    editor.hoverWholeEraseElementID = nil
                    dragOp = .wholeObjectErasing(didPushUndo: hit != nil)
                } else {
                    editor.activeDraft = AnnotationElement(
                        payload: .partialEraser(points: [canvasPt], diameter: editor.style.eraserDiameter)
                    )
                    dragOp = .drawingNew(tool: .eraser, startPoint: canvasPt)
                }
                return true

            case .pen:
                editor.document.clearSelection()
                editor.activeDraft = AnnotationElement(
                    payload: .pen(points: [canvasPt]),
                    color: editor.style.color,
                    opacity: editor.style.opacity,
                    lineWidth: editor.style.lineWidth
                )
                dragOp = .drawingNew(tool: .pen, startPoint: canvasPt)
                return true

            case .highlighter:
                editor.document.clearSelection()
                editor.activeDraft = AnnotationElement(
                    payload: .highlighter(points: [canvasPt]),
                    color: editor.style.color,
                    opacity: editor.style.opacity,
                    lineWidth: editor.style.lineWidth
                )
                dragOp = .drawingNew(tool: .highlighter, startPoint: canvasPt)
                return true

            case .shape, .lineArrow, .gaussianBlur:
                editor.document.clearSelection()
                dragOp = .drawingNew(tool: tool, startPoint: canvasPt)
                return true
            }
        }

        // 3. No active tool: clicking an already-drawn vector wakes secondary selection & property bar (FR-02.3)
        if editor.document.selectTopmostElement(at: canvasPt) != nil {
            editor.syncStyleFromSelectedElement(revealPropertyBar: true)
            if let sel = editor.document.selectedElement {
                dragOp = .movingAnnotation(id: sel.id, startPoint: canvasPt, original: sel, didPushUndo: false)
            }
            return true
        }

        return false
    }

    func handleMouseDragged(toCanvasPoint canvasPt: CGPoint, editor: AnnotationEditorState) -> Bool {
        switch dragOp {
        case .none:
            return false

        case let .movingAnnotation(id, startPoint, original, didPushUndo):
            let delta = CGSize(width: canvasPt.x - startPoint.x, height: canvasPt.y - startPoint.y)
            editor.document.updateElement(id: id, recordUndo: !didPushUndo) { $0 = original.translated(by: delta) }
            if !didPushUndo {
                dragOp = .movingAnnotation(id: id, startPoint: startPoint, original: original, didPushUndo: true)
            }
            return true

        case let .resizingHandle(id, handle, original, didPushUndo):
            editor.document.updateElement(id: id, recordUndo: !didPushUndo) { $0 = original.updatingHandle(handle, to: canvasPt) }
            if !didPushUndo {
                dragOp = .resizingHandle(id: id, handle: handle, original: original, didPushUndo: true)
            }
            return true

        case let .wholeObjectErasing(didPushUndo):
            let hit = editor.document.eraseWholeObject(
                at: canvasPt,
                tolerance: max(6, editor.style.eraserDiameter / 2),
                recordUndo: !didPushUndo
            )
            if hit != nil && !didPushUndo {
                dragOp = .wholeObjectErasing(didPushUndo: true)
            }
            return true

        case let .drawingNew(tool, startPoint):
            let style = editor.style
            switch tool {
            case .shape:
                let rect = CGRect(
                    x: min(startPoint.x, canvasPt.x),
                    y: min(startPoint.y, canvasPt.y),
                    width: abs(canvasPt.x - startPoint.x),
                    height: abs(canvasPt.y - startPoint.y)
                )
                editor.activeDraft = AnnotationElement(
                    payload: .shape(geometry: style.shapeGeometry, fillMode: style.shapeFillMode, rect: rect),
                    color: style.color,
                    opacity: style.opacity,
                    lineWidth: style.lineWidth
                )

            case .lineArrow:
                editor.activeDraft = AnnotationElement(
                    payload: .lineArrow(style: style.lineArrowStyle, start: startPoint, end: canvasPt),
                    color: style.color,
                    opacity: style.opacity,
                    lineWidth: style.lineWidth
                )

            case .gaussianBlur:
                let rect = CGRect(
                    x: min(startPoint.x, canvasPt.x),
                    y: min(startPoint.y, canvasPt.y),
                    width: abs(canvasPt.x - startPoint.x),
                    height: abs(canvasPt.y - startPoint.y)
                )
                editor.activeDraft = AnnotationElement(
                    payload: .blur(
                        rect: rect,
                        radius: style.blurRadius,
                        blurStyle: style.blurStyle,
                        geometry: style.blurGeometry
                    ),
                    color: style.color,
                    opacity: 1.0,
                    lineWidth: 1.0
                )

            case .pen:
                if var draft = editor.activeDraft, case .pen(var pts) = draft.payload {
                    if let last = pts.last, hypot(canvasPt.x - last.x, canvasPt.y - last.y) >= 1.5 {
                        pts.append(canvasPt)
                        draft.payload = .pen(points: pts)
                        editor.activeDraft = draft
                    }
                }

            case .highlighter:
                if var draft = editor.activeDraft, case .highlighter(var pts) = draft.payload {
                    if let last = pts.last, hypot(canvasPt.x - last.x, canvasPt.y - last.y) >= 2.0 {
                        pts.append(canvasPt)
                        draft.payload = .highlighter(points: pts)
                        editor.activeDraft = draft
                    }
                }

            case .eraser:
                if var draft = editor.activeDraft, case .partialEraser(var pts, let diameter) = draft.payload {
                    if let last = pts.last, hypot(canvasPt.x - last.x, canvasPt.y - last.y) >= 1.5 {
                        pts.append(canvasPt)
                        draft.payload = .partialEraser(points: pts, diameter: diameter)
                        editor.activeDraft = draft
                    }
                }

            case .stepCounter, .text:
                break
            }
            return true
        }
    }

    func handleMouseUp(editor: AnnotationEditorState) -> Bool {
        let wasActive = isDraggingAnnotation
        defer { dragOp = .none }

        if case .drawingNew = dragOp, let draft = editor.activeDraft {
            let valid: Bool = {
                switch draft.payload {
                case let .shape(_, _, r), let .blur(r, _, _, _):
                    return r.width >= 4 && r.height >= 4
                case let .lineArrow(_, s, e):
                    return hypot(e.x - s.x, e.y - s.y) >= 4
                default:
                    return true
                }
            }()
            if valid {
                editor.document.addElement(draft, recordUndo: true, autoSelectIfEditable: true)
            }
            editor.activeDraft = nil
        }
        return wasActive
    }

    // MARK: - Shared Selection Overlay & Eraser Ring Drawing

    static func drawEditingOverlays(
        editor: AnnotationEditorState,
        offset: CGPoint,
        clipRect: CGRect,
        in ctx: CGContext
    ) {
        ctx.saveGState()
        ctx.clip(to: clipRect.insetBy(dx: -10, dy: -10))

        // Whole-object eraser obsidian dashed hover frame
        if editor.activeTool == .eraser,
           editor.style.eraserMode == .wholeObject,
           let hoverID = editor.hoverWholeEraseElementID,
           let hovered = editor.document.elements.first(where: { $0.id == hoverID }) {
            let box = hovered.boundingRect.offsetBy(dx: offset.x, dy: offset.y).insetBy(dx: -4, dy: -4)
            ctx.setStrokeColor(AnnotationPalette.eraserInk.cgColor)
            ctx.setLineWidth(1.5)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.stroke(box)
            ctx.setLineDash(phase: 0, lengths: [])
        }

        // Transient selected vector bounding box + handles
        if let selected = editor.document.selectedElement {
            let box = selected.boundingRect.offsetBy(dx: offset.x, dy: offset.y).insetBy(dx: -3, dy: -3)
            ctx.setStrokeColor(AnnotationRGBA(hex: editor.palette.accentPrimaryHex).cgColor)
            ctx.setLineWidth(1.2)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.stroke(box)
            ctx.setLineDash(phase: 0, lengths: [])

            for (_, handlePt) in selected.handles {
                let p = CGPoint(x: offset.x + handlePt.x, y: offset.y + handlePt.y)
                let handleBox = CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)
                ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
                ctx.fillEllipse(in: handleBox)
                ctx.setStrokeColor(AnnotationRGBA(hex: editor.palette.accentPrimaryHex).cgColor)
                ctx.setLineWidth(1.5)
                ctx.strokeEllipse(in: handleBox)
            }
        }
        ctx.restoreGState()
    }

    static func drawEraserRingCursor(
        editor: AnnotationEditorState,
        at hostPoint: CGPoint?,
        within validRect: CGRect,
        in ctx: CGContext
    ) {
        guard editor.activeTool == .eraser,
              let pt = hostPoint,
              validRect.contains(pt) else { return }

        let d = editor.style.eraserDiameter
        let ring = CGRect(x: pt.x - d / 2, y: pt.y - d / 2, width: d, height: d)
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.78))
        ctx.setLineWidth(2.6)
        ctx.strokeEllipse(in: ring)

        ctx.setStrokeColor(AnnotationPalette.eraserInk.cgColor)
        ctx.setLineWidth(1.4)
        if editor.style.eraserMode == .wholeObject {
            ctx.setLineDash(phase: 0, lengths: [3, 2.5])
        }
        ctx.strokeEllipse(in: ring)
        ctx.restoreGState()
    }
}
