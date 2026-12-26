import CaptureEngine
import CoreGraphics
import Foundation
import ScreenMindCore
import SwiftUI

struct InlineTextDraft: Equatable {
    var origin: CGPoint
    var text: String
    var editingElementID: UUID?
    var initialCaretPoint: CGPoint? = nil
}

/// Shared `@MainActor` vector annotation editor state reused by both:
/// 1. Full-screen screenshot selection overlay (`SelectionCanvasView` + double-layer toolbar), and
/// 2. In-place borderless Pin `Space` inline editing (`PinnedImageCanvasView`).
@MainActor
final class AnnotationEditorState: ObservableObject {
    @Published var activeTool: AnnotationToolKind?
    @Published var isPropertyBarExpanded: Bool = false
    @Published var style: AnnotationStyle
    @Published var document: AnnotationDocument = AnnotationDocument()
    @Published var activeDraft: AnnotationElement?
    @Published var inlineTextDraft: InlineTextDraft?
    @Published var hoverWholeEraseElementID: UUID?
    @Published var cursorCanvasPoint: CGPoint?
    @Published var colorPopoverVisible: Bool = false

    @Published var theme: AppTheme
    @Published var palette: ThemePalette
    @Published var language: AppLanguage
    var wheelFilter = WheelStepperFilter(preciseThreshold: 8.0)
    var onCanvasNeedsRedraw: (() -> Void)?
    /// Invoked right before `commitInlineTextIfNeeded()` reads `inlineTextDraft`, allowing
    /// `AnnotationCanvasInteractor` to harvest the live `NSTextField.stringValue` and remove the field.
    var onSyncInlineTextBeforeCommit: (() -> Void)?
    /// Invoked whenever inline text editing finishes (commit or cancel) so any active `NSTextField` is cleanly removed.
    var onCleanupInlineTextField: (() -> Void)?

    init(
        theme: AppTheme,
        palette: ThemePalette? = nil,
        language: AppLanguage = .zhHans,
        defaultBlurStyle: MaskBlurStyle = .frostedGaussian
    ) {
        self.theme = theme
        self.palette = palette ?? theme.palette
        self.language = language
        self.style = AnnotationStyle(blurStyle: defaultBlurStyle)
    }

    var canUndo: Bool { document.canUndo }
    var canRedo: Bool { document.canRedo }
    var hasAnnotations: Bool { !document.isEmpty }

    func selectTool(_ tool: AnnotationToolKind) {
        commitInlineTextIfNeeded()
        ToolbarPopupMenuHelper.dismiss()
        colorPopoverVisible = false
        hoverWholeEraseElementID = nil

        if activeTool == tool {
            // FR-02.2: clicking the active tool again folds/unfolds the secondary property bar
            isPropertyBarExpanded.toggle()
        } else {
            activeTool = tool
            isPropertyBarExpanded = true
            document.clearSelection()
        }
        onCanvasNeedsRedraw?()
    }

    func deactivateTool() {
        commitInlineTextIfNeeded()
        ToolbarPopupMenuHelper.dismiss()
        activeTool = nil
        isPropertyBarExpanded = false
        colorPopoverVisible = false
        hoverWholeEraseElementID = nil
        activeDraft = nil
        onCanvasNeedsRedraw?()
    }

    func updateStyle(recordUndo: Bool = true, _ mutate: (inout AnnotationStyle) -> Void) {
        var next = style
        mutate(&next)
        style = next
        if document.selectedElementID != nil {
            document.applyStyleToSelected(next, recordUndo: recordUndo)
        }
        onCanvasNeedsRedraw?()
    }

    /// Adjusts active tool thickness / eraser diameter / blur radius, or scales a selected shape via scroll wheel
    /// with macOS trackpad anti-jitter filtering (`FR-02.2`, `ui-design-system.md` §3.2).
    @discardableResult
    func handleScrollWheel(deltaY: CGFloat, isPrecise: Bool, isMomentum: Bool) -> Bool {
        let steps = wheelFilter.consume(deltaY: deltaY, isPrecise: isPrecise, isMomentum: isMomentum)
        guard steps != 0 else { return false }

        // When an element is selected and no drawing tool overrides scroll:
        // - shapes / blurs scale geometry in real time (ui-design-system.md §3.2)
        // - text / step counters adjust fontSize directly
        if let selected = document.selectedElement, activeTool == nil {
            switch selected.payload {
            case .shape, .blur:
                let factor = pow(1.06, CGFloat(steps))
                if document.scaleSelectedShape(byFactor: factor, recordUndo: false) {
                    onCanvasNeedsRedraw?()
                    return true
                }
            case .text:
                style.fontSize = min(72, max(10, style.fontSize + CGFloat(steps)))
                document.applyStyleToSelected(style, recordUndo: false)
                onCanvasNeedsRedraw?()
                return true
            case .stepCounter:
                style.fontSize = min(48, max(11, style.fontSize + CGFloat(steps)))
                document.applyStyleToSelected(style, recordUndo: false)
                onCanvasNeedsRedraw?()
                return true
            default:
                break
            }
        }

        switch activeTool {
        case .eraser:
            style.eraserDiameter = WheelStepperFilter.adjustEraserDiameter(style.eraserDiameter, steps: steps)
        case .gaussianBlur:
            style.blurRadius = WheelStepperFilter.adjustBlurRadius(style.blurRadius, steps: steps)
            if document.selectedElementID != nil {
                document.applyStyleToSelected(style, recordUndo: false)
            }
        case .text, .stepCounter:
            let maxSize: CGFloat = (activeTool == .text) ? 72 : 48
            let minSize: CGFloat = (activeTool == .text) ? 10 : 11
            style.fontSize = min(maxSize, max(minSize, style.fontSize + CGFloat(steps)))
            if document.selectedElementID != nil {
                document.applyStyleToSelected(style, recordUndo: false)
            }
        default:
            style.lineWidth = WheelStepperFilter.adjustLineWidth(style.lineWidth, steps: steps)
            if document.selectedElementID != nil {
                document.applyStyleToSelected(style, recordUndo: false)
            }
        }
        onCanvasNeedsRedraw?()
        return true
    }

    func undo() {
        commitInlineTextIfNeeded()
        if document.undo() {
            onCanvasNeedsRedraw?()
        }
    }

    func redo() {
        commitInlineTextIfNeeded()
        if document.redo() {
            onCanvasNeedsRedraw?()
        }
    }

    func clearAll() {
        cancelInlineText()
        document.clearAll()
        activeDraft = nil
        hoverWholeEraseElementID = nil
        onCanvasNeedsRedraw?()
    }

    func deleteSelected() {
        if document.deleteSelectedElement() {
            onCanvasNeedsRedraw?()
        }
    }

    func resetStepCounter() {
        document.resetStepCounter()
        onCanvasNeedsRedraw?()
    }

    func beginInlineText(
        at origin: CGPoint,
        existingElement: AnnotationElement? = nil,
        initialCaretPoint: CGPoint? = nil
    ) {
        commitInlineTextIfNeeded()
        if let existing = existingElement, case let .text(content, orig, fontSize, textStyle) = existing.payload {
            style.fontSize = fontSize
            style.textStyle = textStyle
            style.color = existing.color
            style.opacity = existing.opacity
            inlineTextDraft = InlineTextDraft(
                origin: orig,
                text: content,
                editingElementID: existing.id,
                initialCaretPoint: initialCaretPoint
            )
        } else {
            inlineTextDraft = InlineTextDraft(
                origin: origin,
                text: "",
                editingElementID: nil,
                initialCaretPoint: nil
            )
        }
        onCanvasNeedsRedraw?()
    }

    func commitInlineTextIfNeeded() {
        guard inlineTextDraft != nil else { return }
        onSyncInlineTextBeforeCommit?()
        guard let draft = inlineTextDraft else { return }
        inlineTextDraft = nil
        onCleanupInlineTextField?()
        let trimmed = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let editID = draft.editingElementID {
            if trimmed.isEmpty {
                document.selectedElementID = editID
                document.deleteSelectedElement()
            } else {
                document.updateElement(id: editID, recordUndo: true) { elem in
                    elem.payload = .text(
                        content: trimmed,
                        origin: draft.origin,
                        fontSize: style.fontSize,
                        textStyle: style.textStyle
                    )
                    elem.color = style.color
                    elem.opacity = style.opacity
                }
                document.clearSelection()
            }
        } else if !trimmed.isEmpty {
            let elem = AnnotationElement(
                payload: .text(
                    content: trimmed,
                    origin: draft.origin,
                    fontSize: style.fontSize,
                    textStyle: style.textStyle
                ),
                color: style.color,
                opacity: style.opacity,
                lineWidth: style.lineWidth
            )
            document.addElement(elem, recordUndo: true, autoSelectIfEditable: false)
            document.clearSelection()
        }
        onCanvasNeedsRedraw?()
    }

    func cancelInlineText() {
        inlineTextDraft = nil
        onCleanupInlineTextField?()
        onCanvasNeedsRedraw?()
    }

    /// Syncs the property bar style indicators and reveals the matching tool bar when re-selecting an existing vector (`FR-02.3`).
    func syncStyleFromSelectedElement(revealPropertyBar: Bool = true) {
        guard let selected = document.selectedElement else { return }
        style.color = selected.color
        style.opacity = selected.opacity
        style.lineWidth = selected.lineWidth

        let matchedTool: AnnotationToolKind?
        switch selected.payload {
        case let .shape(geometry, fillMode, _):
            style.shapeGeometry = geometry
            style.shapeFillMode = fillMode
            matchedTool = .shape
        case let .lineArrow(lineStyle, _, _):
            style.lineArrowStyle = lineStyle
            matchedTool = .lineArrow
        case let .blur(_, radius, blurStyle, geometry):
            style.blurRadius = radius
            style.blurStyle = blurStyle
            style.blurGeometry = geometry
            matchedTool = .gaussianBlur
        case let .text(_, _, fontSize, textStyle):
            style.fontSize = fontSize
            style.textStyle = textStyle
            matchedTool = .text
        case let .stepCounter(_, _, radius):
            style.fontSize = min(48, max(11, (radius / 0.85).rounded()))
            matchedTool = .stepCounter
        case .pen:
            matchedTool = .pen
        case .highlighter:
            matchedTool = .highlighter
        case .partialEraser:
            matchedTool = nil
        }

        if revealPropertyBar, let matchedTool {
            activeTool = matchedTool
            isPropertyBarExpanded = true
        }
    }
}
