import Foundation
import ScreenMindCore
import ScreenMindStorage

public struct ClipboardRetentionReport: Equatable, Sendable {
    public let prunedRecords: Int
    public let sweptOrphanFiles: Int

    public init(prunedRecords: Int, sweptOrphanFiles: Int) {
        self.prunedRecords = prunedRecords
        self.sweptOrphanFiles = sweptOrphanFiles
    }
}

/// Runs automatic clipboard retention pruning & orphaned media sweeping at startup (+10s) and every 6 hours (`FR-04`).
public actor ClipboardRetentionScheduler {
    private let storage: any StorageManaging
    private var scheduledTask: Task<Void, Never>?

    public init(storage: any StorageManaging) {
        self.storage = storage
    }

    @discardableResult
    public func runNow(
        retentionDays: Int,
        maxItems: Int,
        minimumOrphanAgeSeconds: TimeInterval = 30
    ) async throws -> ClipboardRetentionReport {
        let pruned = try await storage.pruneExpiredClipboard(
            retentionDays: max(1, retentionDays),
            maxItems: max(1, maxItems)
        )
        let swept = try await storage.sweepOrphanedClipboardMedia(minimumAgeSeconds: minimumOrphanAgeSeconds)
        return ClipboardRetentionReport(prunedRecords: pruned, sweptOrphanFiles: swept)
    }

    public func start(
        initialDelaySeconds: TimeInterval = 10,
        intervalSeconds: TimeInterval = 6 * 3600,
        policyProvider: @escaping @Sendable () -> (retentionDays: Int, maxItems: Int),
        onCompleted: (@Sendable (ClipboardRetentionReport) async -> Void)? = nil
    ) {
        stop()
        scheduledTask = Task(priority: .background) { [weak self] in
            let initialNanos = UInt64(max(0.1, initialDelaySeconds) * 1_000_000_000)
            let intervalNanos = UInt64(max(60, intervalSeconds) * 1_000_000_000)

            try? await Task.sleep(nanoseconds: initialNanos)
            while !Task.isCancelled {
                guard let scheduler = self else { break }
                let policy = policyProvider()
                do {
                    let report = try await scheduler.runNow(
                        retentionDays: policy.retentionDays,
                        maxItems: policy.maxItems
                    )
                    if report.prunedRecords > 0 || report.sweptOrphanFiles > 0 {
                        AppLogger.clipboard.info(
                            "Retention cleanup removed \(report.prunedRecords) records & \(report.sweptOrphanFiles) orphan media files"
                        )
                    }
                    await onCompleted?(report)
                } catch {
                    AppLogger.clipboard.error("Retention cleanup failed: \(error.localizedDescription, privacy: .public)")
                }

                try? await Task.sleep(nanoseconds: intervalNanos)
            }
        }
    }

    public func stop() {
        scheduledTask?.cancel()
        scheduledTask = nil
    }
}
