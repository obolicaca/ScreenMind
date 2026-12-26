import AppKit
import CaptureEngine
import Combine
import CoreGraphics
import ScreenMindCore
import SwiftUI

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
    private var inlineTextContainer: DraggableInlineTextContainerView?
    private var inlineTextField: NSTextField?
    private var inlineTextCanvasOrigin: CGPoint = .zero
    private var inlineTextCanvasSize: CGSize = .zero
    private var inlineTextMaxWidth: CGFloat = 260
    private var inlineStyleCancellable: AnyCancellable?
    private weak var hostView: NSView?
    private weak var activeEditor: AnnotationEditorState?

    var isEditingInlineText: Bool { inlineTextField != nil }
    var isDraggingAnnotation: Bool {
        if case .none = dragOp { return false }
        return true
    }

    /// Crisp macOS-style 4-way cross-arrow move cursor shown when hovering or dragging committed text annotations.
    static let fourWayMoveCursor: NSCursor = {
        let size = NSSize(width: 22, height: 22)
        let image = NSImage(size: size, flipped: false) { rect in
            let cx = rect.midX
            let cy = rect.midY
            let shaft: CGFloat = 1.6
            let tip: CGFloat = 9.0
            let headBase: CGFloat = 5.4
            let headHalf: CGFloat = 3.2

            let path = NSBezierPath()
            // Top arrow -> right -> bottom -> left clockwise outline
            path.move(to: NSPoint(x: cx, y: cy + tip))
            path.line(to: NSPoint(x: cx + headHalf, y: cy + headBase))
            path.line(to: NSPoint(x: cx + shaft * 0.5, y: cy + headBase))
            path.line(to: NSPoint(x: cx + shaft * 0.5, y: cy + shaft * 0.5))
            path.line(to: NSPoint(x: cx + headBase, y: cy + shaft * 0.5))
            path.line(to: NSPoint(x: cx + headBase, y: cy + headHalf))
            path.line(to: NSPoint(x: cx + tip, y: cy))
            path.line(to: NSPoint(x: cx + headBase, y: cy - headHalf))
            path.line(to: NSPoint(x: cx + headBase, y: cy - shaft * 0.5))
            path.line(to: NSPoint(x: cx + shaft * 0.5, y: cy - shaft * 0.5))
            path.line(to: NSPoint(x: cx + shaft * 0.5, y: cy - headBase))
            path.line(to: NSPoint(x: cx + headHalf, y: cy - headBase))
            path.line(to: NSPoint(x: cx, y: cy - tip))
            path.line(to: NSPoint(x: cx - headHalf, y: cy - headBase))
            path.line(to: NSPoint(x: cx - shaft * 0.5, y: cy - headBase))
            path.line(to: NSPoint(x: cx - shaft * 0.5, y: cy - shaft * 0.5))
            path.line(to: NSPoint(x: cx - headBase, y: cy - shaft * 0.5))
            path.line(to: NSPoint(x: cx - headBase, y: cy - headHalf))
            path.line(to: NSPoint(x: cx - tip, y: cy))
            path.line(to: NSPoint(x: cx - headBase, y: cy + headHalf))
            path.line(to: NSPoint(x: cx - headBase, y: cy + shaft * 0.5))
            path.line(to: NSPoint(x: cx - shaft * 0.5, y: cy + shaft * 0.5))
            path.line(to: NSPoint(x: cx - shaft * 0.5, y: cy + headBase))
            path.line(to: NSPoint(x: cx - headHalf, y: cy + headBase))
            path.close()

            path.lineJoinStyle = .round
            NSColor.white.setStroke()
            path.lineWidth = 2.4
            path.stroke()
            NSColor.black.setFill()
            path.fill()
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: 11, y: 11))
    }()

    /// Finds the topmost committed `.text` annotation under `canvasPt` (excluding any element currently being edited inline).
    static func hitTestCommittedText(at canvasPt: CGPoint, editor: AnnotationEditorState) -> AnnotationElement? {
        let editingID = editor.inlineTextDraft?.editingElementID
        for elem in editor.document.elements.reversed() {
            guard elem.id != editingID else { continue }
            if case .text = elem.payload, elem.boundingRect.insetBy(dx: -5, dy: -4).contains(canvasPt) {
                return elem
            }
        }
        return nil
    }

    /// Places the blinking insertion caret inside `field`'s active field editor at the character nearest `localPt`.
    static func positionTextCaret(in field: NSTextField, atLocalPoint localPt: CGPoint) {
        guard let textView = field.currentEditor() as? NSTextView else { return }
        let ptInTextView = textView.convert(localPt, from: field)
        let idx = textView.characterIndexForInsertion(at: ptInTextView)
        let clamped = min(max(0, idx), (field.stringValue as NSString).length)
        textView.setSelectedRange(NSRange(location: clamped, length: 0))
    }

    // MARK: - Inline Text Lifecycle

    func commitInlineTextIfNeeded(restoringResponder responder: NSResponder? = nil) {
        guard let field = inlineTextField, let editor = activeEditor else { return }
        editor.inlineTextDraft?.text = field.stringValue
        cleanupInlineTextFieldView(restoringResponder: responder)
        editor.commitInlineTextIfNeeded()
        hostView?.needsDisplay = true
    }

    func cancelInlineText(restoringResponder responder: NSResponder? = nil) {
        cleanupInlineTextFieldView(restoringResponder: responder)
        activeEditor?.cancelInlineText()
        hostView?.needsDisplay = true
    }

    private func cleanupInlineTextFieldView(restoringResponder responder: NSResponder? = nil) {
        inlineStyleCancellable?.cancel()
        inlineStyleCancellable = nil
        activeEditor?.onSyncInlineTextBeforeCommit = nil
        activeEditor?.onCleanupInlineTextField = nil
        if let container = inlineTextContainer {
            container.removeFromSuperview()
            inlineTextContainer = nil
            inlineTextField = nil
        } else if let field = inlineTextField {
            field.removeFromSuperview()
            inlineTextField = nil
        }
        if let responder = responder ?? hostView {
            hostView?.window?.makeFirstResponder(responder)
        }
    }

    func beginInlineText(
        in hostView: NSView,
        canvasOriginInHost: CGPoint,
        canvasSize: CGSize,
        atCanvasPoint canvasPoint: CGPoint,
        existing: AnnotationElement?,
        initialCaretCanvasPoint: CGPoint? = nil,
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
            editor.beginInlineText(at: orig, existingElement: existing, initialCaretPoint: initialCaretCanvasPoint)
        } else {
            origin = canvasPoint
            initialText = ""
            editor.beginInlineText(at: canvasPoint, existingElement: nil, initialCaretPoint: nil)
        }

        let fieldX = canvasOriginInHost.x + origin.x - 4
        let fieldY = canvasOriginInHost.y + origin.y - 4
        let maxW = max(120, canvasSize.width - origin.x - 4)
        self.inlineTextCanvasOrigin = canvasOriginInHost
        self.inlineTextCanvasSize = canvasSize
        self.inlineTextMaxWidth = maxW

        let halo = DraggableInlineTextContainerView.outerHalo
        let initFieldSize = CGSize(width: min(240, maxW), height: max(24, ceil(editor.style.fontSize * 1.25) + 8))
        let field = NSTextField(
            frame: CGRect(x: halo, y: halo, width: initFieldSize.width, height: initFieldSize.height)
        )
        let centeredCell = VerticallyCenteredTextFieldCell(textCell: initialText)
        centeredCell.isEditable = true
        centeredCell.isSelectable = true
        centeredCell.isScrollable = false
        centeredCell.wraps = true
        centeredCell.usesSingleLineMode = false
        centeredCell.isBordered = false
        centeredCell.drawsBackground = true
        centeredCell.backgroundColor = NSColor.white.withAlphaComponent(0.15)
        centeredCell.placeholderString = L10n.text("输入标注文字…", "Type annotation…", language: editor.language)
        field.cell = centeredCell
        field.allowsEditingTextAttributes = true
        field.stringValue = initialText
        field.backgroundColor = NSColor.white.withAlphaComponent(0.15)
        field.drawsBackground = true
        field.isBordered = false
        field.focusRingType = .none
        field.wantsLayer = true
        field.layer?.cornerRadius = 4
        field.layer?.borderWidth = 1
        field.layer?.borderColor = AnnotationRGBA(hex: editor.palette.accentPrimaryHex).cgColor
        field.delegate = self

        let containerFrame = CGRect(
            x: fieldX - halo,
            y: fieldY - halo,
            width: initFieldSize.width + halo * 2,
            height: initFieldSize.height + halo * 2
        )
        let container = DraggableInlineTextContainerView(
            frame: containerFrame,
            innerField: field,
            canvasBoundsInHost: CGRect(origin: canvasOriginInHost, size: canvasSize)
        )
        container.onOriginMoved = { [weak self, weak editor] newFieldOriginInHost in
            guard let self else { return }
            let newCanvasOrigin = CGPoint(
                x: newFieldOriginInHost.x - self.inlineTextCanvasOrigin.x + 4,
                y: newFieldOriginInHost.y - self.inlineTextCanvasOrigin.y + 4
            )
            editor?.inlineTextDraft?.origin = newCanvasOrigin
            self.inlineTextMaxWidth = max(120, self.inlineTextCanvasSize.width - newCanvasOrigin.x - 4)
        }
        hostView.addSubview(container)
        inlineTextContainer = container
        inlineTextField = field
        editor.onSyncInlineTextBeforeCommit = { [weak self, weak editor] in
            guard let self, let activeField = self.inlineTextField else { return }
            editor?.inlineTextDraft?.text = activeField.stringValue
        }
        editor.onCleanupInlineTextField = { [weak self] in
            self?.cleanupInlineTextFieldView(restoringResponder: self?.hostView)
        }
        hostView.window?.makeFirstResponder(field)
        applyStyleToInlineTextField(field, style: editor.style)
        if let caretCanvasPt = initialCaretCanvasPoint {
            let fieldOriginInHost = CGPoint(x: container.frame.minX + halo, y: container.frame.minY + halo)
            let localPt = CGPoint(
                x: (canvasOriginInHost.x + caretCanvasPt.x) - fieldOriginInHost.x,
                y: (canvasOriginInHost.y + caretCanvasPt.y) - fieldOriginInHost.y
            )
            Self.positionTextCaret(in: field, atLocalPoint: localPt)
        }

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

        // Resize field frame tightly around actual single-line or multi-line glyph metrics
        resizeInlineTextField(field, attrs: attrs, maxWidth: inlineTextMaxWidth, language: activeEditor?.language ?? .zhHans)
    }

    private func resizeInlineTextField(
        _ field: NSTextField,
        attrs: [NSAttributedString.Key: Any],
        maxWidth: CGFloat,
        language: AppLanguage
    ) {
        let size = Self.measureInlineTextBoxSize(
            text: field.stringValue,
            attrs: attrs,
            maxWidth: maxWidth,
            language: language
        )
        if let container = inlineTextContainer {
            let halo = DraggableInlineTextContainerView.outerHalo
            var cFrame = container.frame
            cFrame.size = CGSize(width: size.width + halo * 2, height: size.height + halo * 2)
            container.frame = cFrame
            field.frame = CGRect(x: halo, y: halo, width: size.width, height: size.height)
        } else {
            var frame = field.frame
            frame.size = size
            field.frame = frame
        }
        if let textView = field.currentEditor() as? NSTextView,
           let cell = field.cell as? VerticallyCenteredTextFieldCell {
            let target = cell.drawingRect(forBounds: field.bounds)
            textView.superview?.frame = target
        }
    }

    static func measureInlineTextBoxSize(
        text: String,
        attrs: [NSAttributedString.Key: Any],
        maxWidth: CGFloat,
        language: AppLanguage
    ) -> CGSize {
        let placeholder = L10n.text("输入标注文字…", "Type annotation…", language: language)
        let raw = text.isEmpty ? placeholder : (text.hasSuffix("\n") ? text + " " : text)
        let constraint = CGSize(width: max(100, maxWidth - 16), height: .greatestFiniteMagnitude)
        let rect = NSAttributedString(string: raw, attributes: attrs).boundingRect(
            with: constraint,
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let width = min(maxWidth, max(120, ceil(rect.width) + 20))
        let height = max(24, ceil(rect.height) + 8)
        return CGSize(width: width, height: height)
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let field = inlineTextField, let editor = activeEditor else { return }
        editor.inlineTextDraft?.text = field.stringValue
        if let textView = field.currentEditor() as? NSTextView, !textView.hasMarkedText() {
            let attrs = editor.style.textStyle.attributedAttributes(
                fontSize: editor.style.fontSize,
                color: editor.style.color,
                opacity: editor.style.opacity,
                includeShadow: false
            )
            textView.typingAttributes = attrs
            resizeInlineTextField(field, attrs: attrs, maxWidth: inlineTextMaxWidth, language: editor.language)
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        // IME safety: never commit/cancel inline annotation while Pinyin/Kana/Hangul composition is active
        if textView.hasMarkedText() {
            return false
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:))
            || commandSelector == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)) {
            let flags = NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) ?? []
            if flags.contains(.shift) || flags.contains(.command) {
                textView.insertNewlineIgnoringFieldEditor(nil)
                if let field = inlineTextField, let editor = activeEditor {
                    editor.inlineTextDraft?.text = field.stringValue
                    let attrs = editor.style.textStyle.attributedAttributes(
                        fontSize: editor.style.fontSize,
                        color: editor.style.color,
                        opacity: editor.style.opacity,
                        includeShadow: false
                    )
                    resizeInlineTextField(field, attrs: attrs, maxWidth: inlineTextMaxWidth, language: editor.language)
                }
                return true
            }
            commitInlineTextIfNeeded(restoringResponder: hostView)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            if ToolbarPopupMenuHelper.isPresented {
                ToolbarPopupMenuHelper.dismiss()
                return true
            }
            if let editor = activeEditor, editor.colorPopoverVisible {
                editor.colorPopoverVisible = false
                return true
            }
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

        // 1. Committed text annotations: single-click drags to reposition, double-click edits at exact caret position
        //    (works cleanly both when the Text tool is active and when no tool is selected).
        if editor.activeTool == nil || editor.activeTool == .text,
           let hitText = Self.hitTestCommittedText(at: canvasPt, editor: editor) {
            if clickCount >= 2 {
                beginInlineText(
                    in: hostView,
                    canvasOriginInHost: canvasOriginInHost,
                    canvasSize: canvasSize,
                    atCanvasPoint: canvasPt,
                    existing: hitText,
                    initialCaretCanvasPoint: canvasPt,
                    editor: editor
                )
                return true
            }
            editor.document.clearSelection()
            dragOp = .movingAnnotation(id: hitText.id, startPoint: canvasPt, original: hitText, didPushUndo: false)
            Self.fourWayMoveCursor.set()
            return true
        }

        // 2. Existing transient selected element handles or body
        if let selected = editor.document.selectedElement {
            if let handle = selected.hitTestHandle(at: canvasPt, tolerance: 9) {
                dragOp = .resizingHandle(id: selected.id, handle: handle, original: selected, didPushUndo: false)
                return true
            }
            if selected.hitTest(point: canvasPt, tolerance: 7) {
                if case .text = selected.payload, clickCount >= 2 {
                    beginInlineText(
                        in: hostView,
                        canvasOriginInHost: canvasOriginInHost,
                        canvasSize: canvasSize,
                        atCanvasPoint: canvasPt,
                        existing: selected,
                        initialCaretCanvasPoint: canvasPt,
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

/// Vertically centers single-line text and the active field editor inside inline `NSTextField`
/// so there is never an asymmetric blank gap below the text.
private final class VerticallyCenteredTextFieldCell: NSTextFieldCell {
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        let insetRect = NSRect(
            x: rect.minX + 4,
            y: rect.minY,
            width: max(1, rect.width - 8),
            height: rect.height
        )
        let textHeight: CGFloat
        if !stringValue.isEmpty {
            let sample = stringValue.hasSuffix("\n") ? stringValue + " " : stringValue
            let attrs: [NSAttributedString.Key: Any] = font.map { [.font: $0] } ?? [:]
            let measured = NSAttributedString(string: sample, attributes: attrs).boundingRect(
                with: CGSize(width: max(1, insetRect.width), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            textHeight = ceil(measured.height)
        } else if let font = self.font {
            textHeight = ceil(NSAttributedString(string: "中A", attributes: [.font: font]).size().height)
        } else {
            textHeight = insetRect.height
        }
        let offsetY = max(0, floor((insetRect.height - textHeight) / 2.0))
        return NSRect(
            x: insetRect.minX,
            y: insetRect.minY + offsetY,
            width: insetRect.width,
            height: min(insetRect.height, textHeight + 2)
        )
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect {
        drawingRect(forBounds: rect)
    }

    override func edit(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        event: NSEvent?
    ) {
        super.edit(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj, delegate: delegate, event: event)
    }

    override func select(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        start selStart: Int,
        length selLength: Int
    ) {
        super.select(
            withFrame: drawingRect(forBounds: rect),
            in: controlView,
            editor: textObj,
            delegate: delegate,
            start: selStart,
            length: selLength
        )
    }
}

/// Transparent hit-testing wrapper around an active inline `NSTextField` that provides an 8pt border grab ring:
/// - Interior clicks go directly to `NSTextField` / `NSTextView` for I-beam caret & text selection.
/// - Hovering or dragging the border ring shows the macOS 4-way move cursor and repositions the active text box
///   without committing or losing keyboard focus.
@MainActor
private final class DraggableInlineTextContainerView: NSView {
    static let outerHalo: CGFloat = 5
    static let innerGrabInset: CGFloat = 3

    let innerField: NSTextField
    let canvasBoundsInHost: CGRect
    var onOriginMoved: ((CGPoint) -> Void)?

    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint = .zero
    private var trackingAreaRef: NSTrackingArea?

    override var isFlipped: Bool { true }

    init(frame: CGRect, innerField: NSTextField, canvasBoundsInHost: CGRect) {
        self.innerField = innerField
        self.canvasBoundsInHost = canvasBoundsInHost
        super.init(frame: frame)
        addSubview(innerField)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    private func isOnBorderRing(_ localPoint: NSPoint) -> Bool {
        guard bounds.contains(localPoint) else { return false }
        let interior = innerField.frame.insetBy(dx: Self.innerGrabInset, dy: Self.innerGrabInset)
        return !interior.contains(localPoint)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        if isOnBorderRing(local) {
            return self
        }
        return super.hitTest(point)
    }

    override func mouseMoved(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        if isOnBorderRing(local) {
            AnnotationCanvasInteractor.fourWayMoveCursor.set()
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        if isOnBorderRing(local) {
            AnnotationCanvasInteractor.fourWayMoveCursor.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard isOnBorderRing(local) else {
            super.mouseDown(with: event)
            return
        }
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = frame.origin
        AnnotationCanvasInteractor.fourWayMoveCursor.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let startMouse = dragStartMouse else { return }
        let current = NSEvent.mouseLocation
        let dx = current.x - startMouse.x
        let rawDy = current.y - startMouse.y
        let dy = (superview?.isFlipped == true) ? -rawDy : rawDy

        let halo = Self.outerHalo
        let minX = canvasBoundsInHost.minX - halo
        let maxX = max(minX, canvasBoundsInHost.maxX - innerField.frame.width - halo)
        let minY = canvasBoundsInHost.minY - halo
        let maxY = max(minY, canvasBoundsInHost.maxY - innerField.frame.height - halo)

        let nextX = min(maxX, max(minX, dragStartOrigin.x + dx))
        let nextY = min(maxY, max(minY, dragStartOrigin.y + dy))
        frame.origin = NSPoint(x: nextX, y: nextY)
        AnnotationCanvasInteractor.fourWayMoveCursor.set()
        onOriginMoved?(CGPoint(x: nextX + halo, y: nextY + halo))
    }

    override func mouseUp(with event: NSEvent) {
        dragStartMouse = nil
        window?.makeFirstResponder(innerField)
    }
}

/// Reusable SwiftUI wrapper around the exact same inline AppKit `NSTextField` used by
/// `SelectionCanvasView` and `PinnedImageCanvasView`, enabling direct on-canvas text placement
/// in `LongImageStudioView` (`Enter` to confirm, `⌘+Enter` / `⇧+Enter` for newline, `Esc` to cancel).
struct InlineAnnotationCanvasTextField: NSViewRepresentable {
    @Binding var text: String
    let style: AnnotationStyle
    let displayScale: CGFloat
    let accentHex: UInt32
    let language: AppLanguage
    var initialCaretLocalPoint: CGPoint? = nil
    let onCommit: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(frame: .zero)
        let cell = VerticallyCenteredTextFieldCell(textCell: text)
        cell.isEditable = true
        cell.isSelectable = true
        cell.isScrollable = false
        cell.wraps = true
        cell.usesSingleLineMode = false
        cell.isBordered = false
        cell.drawsBackground = true
        cell.backgroundColor = NSColor.white.withAlphaComponent(0.18)
        cell.placeholderString = L10n.text("输入标注文字…", "Type annotation…", language: language)
        field.cell = cell
        field.allowsEditingTextAttributes = true
        field.stringValue = text
        field.backgroundColor = NSColor.white.withAlphaComponent(0.18)
        field.drawsBackground = true
        field.isBordered = false
        field.focusRingType = .none
        field.wantsLayer = true
        field.layer?.cornerRadius = 4
        field.layer?.borderWidth = 1
        field.layer?.borderColor = AnnotationRGBA(hex: accentHex).cgColor
        field.delegate = context.coordinator
        applyStyle(to: field)
        let caretLocalPt = initialCaretLocalPoint
        DispatchQueue.main.async { [weak field] in
            guard let field, let win = field.window else { return }
            win.makeFirstResponder(field)
            if let caretLocalPt {
                AnnotationCanvasInteractor.positionTextCaret(in: field, atLocalPoint: caretLocalPt)
            }
        }
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        nsView.layer?.borderColor = AnnotationRGBA(hex: accentHex).cgColor
        applyStyle(to: nsView)
    }

    private func applyStyle(to field: NSTextField) {
        let scaledFontSize = max(10, style.fontSize * max(0.2, displayScale))
        let attrs = style.textStyle.attributedAttributes(
            fontSize: scaledFontSize,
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
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: InlineAnnotationCanvasTextField

        init(_ parent: InlineAnnotationCanvasTextField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            if parent.text != field.stringValue {
                parent.text = field.stringValue
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if textView.hasMarkedText() {
                return false
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:))
                || commandSelector == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)) {
                let flags = NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) ?? []
                if flags.contains(.shift) || flags.contains(.command) {
                    textView.insertNewlineIgnoringFieldEditor(nil)
                    if let field = control as? NSTextField {
                        parent.text = field.stringValue
                    }
                    return true
                }
                if let field = control as? NSTextField {
                    parent.text = field.stringValue
                }
                parent.onCommit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onCancel()
                return true
            }
            return false
        }
    }
}
