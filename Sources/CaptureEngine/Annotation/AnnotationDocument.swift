import CoreGraphics
import Foundation
import ScreenMindCore

/// Pure value-type state machine managing vector annotations, transient secondary selection,
/// step counter auto-increment, whole-object erasing, and bounded undo/redo history (`⌘Z` / `⇧⌘Z`).
public struct AnnotationDocument: Equatable, Sendable {
    public private(set) var elements: [AnnotationElement] = []
    public var selectedElementID: UUID?
    public private(set) var nextStepNumber: Int = 1

    private var undoStack: [[AnnotationElement]] = []
    private var redoStack: [[AnnotationElement]] = []
    private let maxHistoryDepth: Int

    public init(maxHistoryDepth: Int = 60) {
        self.maxHistoryDepth = max(5, maxHistoryDepth)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var isEmpty: Bool { elements.isEmpty }

    public var selectedElement: AnnotationElement? {
        guard let id = selectedElementID else { return nil }
        return elements.first { $0.id == id }
    }

    // MARK: - History Snapshots

    public mutating func pushUndoSnapshot() {
        undoStack.append(elements)
        if undoStack.count > maxHistoryDepth {
            undoStack.removeFirst(undoStack.count - maxHistoryDepth)
        }
        redoStack.removeAll()
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(elements)
        elements = previous
        reconcileSelectionAndStepCounter()
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(elements)
        elements = next
        reconcileSelectionAndStepCounter()
        return true
    }

    public mutating func clearAll() {
        guard !elements.isEmpty else { return }
        pushUndoSnapshot()
        elements.removeAll()
        selectedElementID = nil
        nextStepNumber = 1
    }

    // MARK: - Element Mutations

    @discardableResult
    public mutating func addElement(
        _ element: AnnotationElement,
        recordUndo: Bool = true,
        autoSelectIfEditable: Bool = true
    ) -> UUID {
        if recordUndo {
            pushUndoSnapshot()
        }
        elements.append(element)
        if case let .stepCounter(number, _, _) = element.payload {
            nextStepNumber = max(nextStepNumber, number + 1)
        }
        if autoSelectIfEditable && element.supportsTransientSelection {
            selectedElementID = element.id
        } else {
            selectedElementID = nil
        }
        return element.id
    }

    /// Creates and appends a step-counter badge using the current `nextStepNumber`, then increments it.
    @discardableResult
    public mutating func addStepCounter(at center: CGPoint, style: AnnotationStyle) -> AnnotationElement {
        let radius = max(12.0, min(20.0, style.fontSize * 0.85))
        let element = AnnotationElement(
            payload: .stepCounter(number: nextStepNumber, center: center, radius: radius),
            color: style.color,
            opacity: style.opacity,
            lineWidth: style.lineWidth
        )
        addElement(element, recordUndo: true, autoSelectIfEditable: true)
        return element
    }

    public mutating func resetStepCounter() {
        nextStepNumber = 1
    }

    public mutating func updateElement(
        id: UUID,
        recordUndo: Bool = false,
        _ mutate: (inout AnnotationElement) -> Void
    ) {
        guard let idx = elements.firstIndex(where: { $0.id == id }) else { return }
        if recordUndo {
            pushUndoSnapshot()
        }
        mutate(&elements[idx])
    }

    /// Applies live style modifications (color, opacity, line width, shape/line subtypes, blur radius, font size)
    /// to the currently selected transient element (`FR-02.3`).
    public mutating func applyStyleToSelected(_ style: AnnotationStyle, recordUndo: Bool = true) {
        guard let id = selectedElementID,
              let idx = elements.firstIndex(where: { $0.id == id }) else { return }
        if recordUndo {
            pushUndoSnapshot()
        }
        var item = elements[idx]
        item.color = style.color
        item.opacity = style.opacity
        item.lineWidth = style.lineWidth

        switch item.payload {
        case let .shape(_, _, rect):
            item.payload = .shape(geometry: style.shapeGeometry, fillMode: style.shapeFillMode, rect: rect)
        case let .lineArrow(_, start, end):
            item.payload = .lineArrow(style: style.lineArrowStyle, start: start, end: end)
        case let .blur(rect, _, _, _):
            item.payload = .blur(rect: rect, radius: style.blurRadius, blurStyle: style.blurStyle, geometry: style.blurGeometry)
        case let .text(content, origin, _, _):
            item.payload = .text(content: content, origin: origin, fontSize: style.fontSize, textStyle: style.textStyle)
        case let .stepCounter(number, center, _):
            item.payload = .stepCounter(number: number, center: center, radius: max(12.0, min(20.0, style.fontSize * 0.85)))
        case .pen, .highlighter, .partialEraser:
            break
        }
        elements[idx] = item
    }

    /// Scales the currently selected shape/blur uniformly around its center (for scroll-wheel shape scaling).
    @discardableResult
    public mutating func scaleSelectedShape(byFactor factor: CGFloat, recordUndo: Bool = false) -> Bool {
        guard let id = selectedElementID,
              let idx = elements.firstIndex(where: { $0.id == id }) else { return false }

        var item = elements[idx]
        switch item.payload {
        case let .shape(geometry, fillMode, rawRect):
            if recordUndo { pushUndoSnapshot() }
            let r = rawRect.standardized
            let newW = max(12, r.width * factor)
            let newH = max(12, r.height * factor)
            let scaled = CGRect(x: r.midX - newW / 2, y: r.midY - newH / 2, width: newW, height: newH)
            item.payload = .shape(geometry: geometry, fillMode: fillMode, rect: scaled)
            elements[idx] = item
            return true

        case let .blur(rawRect, radius, blurStyle, geometry):
            if recordUndo { pushUndoSnapshot() }
            let r = rawRect.standardized
            let newW = max(12, r.width * factor)
            let newH = max(12, r.height * factor)
            let scaled = CGRect(x: r.midX - newW / 2, y: r.midY - newH / 2, width: newW, height: newH)
            item.payload = .blur(rect: scaled, radius: radius, blurStyle: blurStyle, geometry: geometry)
            elements[idx] = item
            return true

        default:
            return false
        }
    }

    @discardableResult
    public mutating func deleteSelectedElement() -> Bool {
        guard let id = selectedElementID,
              let idx = elements.firstIndex(where: { $0.id == id }) else {
            return false
        }
        pushUndoSnapshot()
        elements.remove(at: idx)
        selectedElementID = nil
        reconcileSelectionAndStepCounter()
        return true
    }

    // MARK: - Selection & Whole-Object Eraser

    @discardableResult
    public mutating func selectTopmostElement(at point: CGPoint, tolerance: CGFloat = 7.0) -> UUID? {
        let hitID = hitTestElementID(at: point, tolerance: tolerance)
        selectedElementID = hitID
        return hitID
    }

    public func hitTestElementID(at point: CGPoint, tolerance: CGFloat = 7.0) -> UUID? {
        for element in elements.reversed() {
            guard !element.isPartialEraser else { continue }
            if element.hitTest(point: point, tolerance: tolerance) {
                return element.id
            }
        }
        return nil
    }

    /// Removes the topmost non-eraser element hit by the whole-object eraser cursor.
    /// Pass `recordUndo: true` on the first deletion of a drag gesture, and `false` for subsequent hits in the same drag.
    @discardableResult
    public mutating func eraseWholeObject(at point: CGPoint, tolerance: CGFloat, recordUndo: Bool) -> UUID? {
        guard let hitID = hitTestElementID(at: point, tolerance: tolerance),
              let idx = elements.firstIndex(where: { $0.id == hitID }) else {
            return nil
        }
        if recordUndo {
            pushUndoSnapshot()
        }
        elements.remove(at: idx)
        if selectedElementID == hitID {
            selectedElementID = nil
        }
        reconcileSelectionAndStepCounter()
        return hitID
    }

    public mutating func clearSelection() {
        selectedElementID = nil
    }

    private mutating func reconcileSelectionAndStepCounter() {
        if let sel = selectedElementID, !elements.contains(where: { $0.id == sel }) {
            selectedElementID = nil
        }
        let maxStep = elements.compactMap { elem -> Int? in
            if case let .stepCounter(num, _, _) = elem.payload { return num }
            return nil
        }.max() ?? 0
        nextStepNumber = maxStep + 1
    }
}
