import Foundation
import OCREngine
import ScreenMindCore
import ScreenMindStorage

/// Low-priority (`.utility`) strictly serial single-concurrency Vision OCR queue for newly ingested clipboard images (`FR-02.4`).
/// Uses a monotonic `generation` token so `cancelAll()` + immediate re-enqueue can never race or clobber a new worker.
public actor BackgroundImageOCRQueue {
    private struct Job {
        let itemID: UUID
        let pngData: Data
    }

    private let ocr: any OCRRecognizing
    private let storage: any StorageManaging
    private let onOCRCompleted: @Sendable (UUID, String) async -> Void

    private var pendingJobs: [Job] = []
    private var queuedIDs: Set<UUID> = []
    private var cancelledIDs: Set<UUID> = []
    private var activeItemID: UUID?
    private var workerTask: Task<Void, Never>?
    private var generation: UInt64 = 0
    private var idleWaiters: [CheckedContinuation<Void, Never>] = []

    public init(
        ocr: any OCRRecognizing,
        storage: any StorageManaging,
        onOCRCompleted: @escaping @Sendable (UUID, String) async -> Void
    ) {
        self.ocr = ocr
        self.storage = storage
        self.onOCRCompleted = onOCRCompleted
    }

    public func enqueue(itemID: UUID, pngData: Data) {
        guard !pngData.isEmpty, !queuedIDs.contains(itemID) else { return }
        cancelledIDs.remove(itemID)
        queuedIDs.insert(itemID)
        pendingJobs.append(Job(itemID: itemID, pngData: pngData))
        startWorkerIfNeeded()
    }

    /// Cancels any pending or active OCR jobs for the specified deleted item IDs so deleted records are never written back.
    public func cancel(itemIDs: [UUID]) {
        guard !itemIDs.isEmpty else { return }
        let targetSet = Set(itemIDs)
        pendingJobs.removeAll { targetSet.contains($0.itemID) }
        for id in targetSet {
            queuedIDs.remove(id)
            if activeItemID == id {
                cancelledIDs.insert(id)
            }
        }
    }

    /// Cancels every pending or active OCR job EXCEPT those whose IDs are in `keepIDs` (used when clearing unpinned history).
    public func cancelAll(except keepIDs: Set<UUID>) {
        if keepIDs.isEmpty {
            cancelAll()
            return
        }
        pendingJobs.removeAll { !keepIDs.contains($0.itemID) }
        queuedIDs = queuedIDs.filter { keepIDs.contains($0) || $0 == activeItemID }
        if let active = activeItemID, !keepIDs.contains(active) {
            cancelledIDs.insert(active)
            queuedIDs.remove(active)
        }
    }

    public func cancelAll() {
        generation &+= 1
        workerTask?.cancel()
        workerTask = nil
        activeItemID = nil
        pendingJobs.removeAll()
        queuedIDs.removeAll()
        cancelledIDs.removeAll()
        resumeIdleWaiters()
    }

    /// Suspends until all queued and active background OCR jobs finish.
    public func waitUntilIdle() async {
        if workerTask == nil && pendingJobs.isEmpty {
            return
        }
        await withCheckedContinuation { continuation in
            idleWaiters.append(continuation)
        }
    }

    private func startWorkerIfNeeded() {
        guard workerTask == nil else { return }
        let runGeneration = generation
        workerTask = Task(priority: .utility) { [weak self] in
            await self?.drainLoop(generation: runGeneration)
        }
    }

    private func drainLoop(generation runGeneration: UInt64) async {
        while !Task.isCancelled && self.generation == runGeneration {
            guard !pendingJobs.isEmpty else { break }
            let job = pendingJobs.removeFirst()
            activeItemID = job.itemID

            do {
                let result = try await ocr.recognizeLocal(imageData: job.pngData)
                guard !Task.isCancelled, self.generation == runGeneration else {
                    return
                }
                if cancelledIDs.remove(job.itemID) != nil {
                    activeItemID = nil
                    queuedIDs.remove(job.itemID)
                    continue
                }
                let trimmed = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    guard !cancelledIDs.contains(job.itemID) else {
                        cancelledIDs.remove(job.itemID)
                        activeItemID = nil
                        queuedIDs.remove(job.itemID)
                        continue
                    }
                    try await storage.updateClipboardOCRText(id: job.itemID, ocrText: trimmed)
                    guard !Task.isCancelled, self.generation == runGeneration else {
                        return
                    }
                    if cancelledIDs.remove(job.itemID) != nil {
                        activeItemID = nil
                        queuedIDs.remove(job.itemID)
                        continue
                    }
                    await onOCRCompleted(job.itemID, trimmed)
                }
            } catch is CancellationError {
                return
            } catch {
                AppLogger.clipboard.error(
                    "Background image OCR failed for \(job.itemID.uuidString, privacy: .public): \(error.localizedDescription, privacy: .public)"
                )
            }

            if self.generation == runGeneration {
                activeItemID = nil
                queuedIDs.remove(job.itemID)
                cancelledIDs.remove(job.itemID)
            }
        }

        // Only the active generation may clear `workerTask` and signal idle waiters.
        guard self.generation == runGeneration else { return }
        activeItemID = nil
        workerTask = nil
        if pendingJobs.isEmpty {
            resumeIdleWaiters()
        } else if !Task.isCancelled {
            startWorkerIfNeeded()
        }
    }

    private func resumeIdleWaiters() {
        let waiters = idleWaiters
        idleWaiters.removeAll()
        for waiter in waiters {
            waiter.resume()
        }
    }
}
