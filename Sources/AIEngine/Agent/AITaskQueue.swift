import Foundation

/// A queued user follow-up instruction waiting to run after the active AI turn,
/// or ready to be steered immediately into the live conversation.
public struct QueuedAITask: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let prompt: String
    public let clipboardSnippetTexts: [String]
    public let attachmentCount: Int
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        prompt: String,
        clipboardSnippetTexts: [String] = [],
        attachmentCount: Int? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.prompt = prompt
        self.clipboardSnippetTexts = clipboardSnippetTexts
        self.attachmentCount = attachmentCount ?? clipboardSnippetTexts.count
        self.createdAt = createdAt
    }

    /// Single-line compact preview for the docked queue tray.
    public var singleLinePreview: String {
        prompt
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Deterministic FIFO task queue with non-destructive edit pop and out-of-order steering support.
public struct AITaskQueue: Equatable, Sendable {
    public private(set) var items: [QueuedAITask]

    public init(items: [QueuedAITask] = []) {
        self.items = items
    }

    public var isEmpty: Bool { items.isEmpty }
    public var count: Int { items.count }

    /// Appends a non-empty prompt to the tail of the queue. Returns `nil` for whitespace-only input.
    @discardableResult
    public mutating func enqueue(
        prompt: String,
        clipboardSnippetTexts: [String] = [],
        attachmentCount: Int? = nil,
        id: UUID = UUID(),
        createdAt: Date = Date()
    ) -> QueuedAITask? {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let task = QueuedAITask(
            id: id,
            prompt: trimmed,
            clipboardSnippetTexts: clipboardSnippetTexts,
            attachmentCount: attachmentCount,
            createdAt: createdAt
        )
        items.append(task)
        return task
    }

    /// Pops and returns the oldest queued task (FIFO).
    public mutating func dequeueNext() -> QueuedAITask? {
        guard !items.isEmpty else { return nil }
        return items.removeFirst()
    }

    /// Extracts a specific queued task to immediately steer / inject into the active conversation,
    /// preserving the relative order of all remaining queued tasks.
    public mutating func steer(id: UUID) -> QueuedAITask? {
        remove(id: id)
    }

    /// Removes and returns a queued task by ID (used for both deletion and popping back into the composer to edit).
    @discardableResult
    public mutating func remove(id: UUID) -> QueuedAITask? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        return items.remove(at: index)
    }

    /// Moves a queued task to the front so it runs next after the current turn completes.
    public mutating func moveToFront(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), index > 0 else { return }
        let task = items.remove(at: index)
        items.insert(task, at: 0)
    }

    public mutating func clear() {
        items.removeAll()
    }
}
