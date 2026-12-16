import Foundation
import OCREngine
import ScreenMindCore
import ScreenMindStorage

/// Low-priority (`.utility`) strictly serial single-concurrency Vision OCR queue for newly ingested clipboard images (`FR-02.4`).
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
    private var workerTask: Task<Void, Never>?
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
        queuedIDs.insert(itemID)
        pendingJobs.append(Job(itemID: itemID, pngData: pngData))
        startWorkerIfNeeded()
    }

    public func cancelAll() {
        workerTask?.cancel()
        workerTask = nil
        pendingJobs.removeAll()
        queuedIDs.removeAll()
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
        workerTask = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            await self.drainLoop()
        }
    }

    private func drainLoop() async {
        while !Task.isCancelled {
            guard !pendingJobs.isEmpty else { break }
            let job = pendingJobs.removeFirst()

            do {
                let result = try await ocr.recognizeLocal(imageData: job.pngData)
                let trimmed = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    try await storage.updateClipboardOCRText(id: job.itemID, ocrText: trimmed)
                    await onOCRCompleted(job.itemID, trimmed)
                }
            } catch is CancellationError {
                queuedIDs.remove(job.itemID)
                break
            } catch {
                AppLogger.clipboard.error(
                    "Background image OCR failed for \(job.itemID.uuidString, privacy: .public): \(error.localizedDescription, privacy: .public)"
                )
            }

            queuedIDs.remove(job.itemID)
        }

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
