import AppKit
import Foundation

/// High-level seam abstracting `NSPasteboard.general` and frontmost app inspection for deterministic TDD.
public protocol PasteboardReading: Sendable {
    func currentChangeCount() async -> Int
    func readSnapshot() async -> PasteboardSnapshot?
}

/// Real macOS pasteboard reader querying `NSPasteboard.general` on the main actor.
public final class SystemPasteboardReader: PasteboardReading {
    public init() {}

    public func currentChangeCount() async -> Int {
        await MainActor.run {
            NSPasteboard.general.changeCount
        }
    }

    public func readSnapshot() async -> PasteboardSnapshot? {
        await MainActor.run {
            let pb = NSPasteboard.general
            let count = pb.changeCount
            let types = (pb.types ?? []).map(\.rawValue)
            guard !types.isEmpty else { return nil }

            let frontmost = NSWorkspace.shared.frontmostApplication
            let bundleID = frontmost?.bundleIdentifier
            let appName = frontmost?.localizedName ?? "系统"

            let plainText = pb.string(forType: .string)
            let rtfData = pb.data(forType: .rtf)

            let imageData: Data? = pb.data(forType: .png)
                ?? pb.data(forType: .tiff)
                ?? pb.data(forType: NSPasteboard.PasteboardType("public.jpeg"))

            let fileURLs: [URL] = (pb.readObjects(forClasses: [NSURL.self], options: [
                .urlReadingFileURLsOnly: true
            ]) as? [URL]) ?? []

            return PasteboardSnapshot(
                changeCount: count,
                types: types,
                sourceAppBundleID: bundleID,
                sourceAppName: appName,
                plainText: plainText,
                rtfData: rtfData,
                imageData: imageData,
                fileURLs: fileURLs
            )
        }
    }
}

/// Lightweight `0.35s` pasteboard poller with changeCount deduplication, self-write suppression, and privacy filtering.
public actor PasteboardPoller {
    private let reader: any PasteboardReading
    private var lastSeenChangeCount: Int?
    private var ignoredChangeCounts: Set<Int> = []
    private var pollingTask: Task<Void, Never>?

    public init(reader: any PasteboardReading = SystemPasteboardReader()) {
        self.reader = reader
    }

    /// Seeds the initial `changeCount` so monitoring starts cleanly without importing stale pre-launch clipboard state.
    public func primeInitialChangeCount() async {
        lastSeenChangeCount = await reader.currentChangeCount()
    }

    /// Marks a `changeCount` produced by ScreenMind itself so the next poll never re-ingests it.
    public func markSelfWrite(changeCount: Int) {
        ignoredChangeCounts.insert(changeCount)
        // Bound set size cleanly
        if ignoredChangeCounts.count > 32 {
            let sorted = ignoredChangeCounts.sorted()
            ignoredChangeCounts = Set(sorted.suffix(16))
        }
    }

    /// Performs a single poll tick. Returns a privacy-approved snapshot only when the pasteboard genuinely changed.
    public func pollOnce(ignoredBundleIDs: [String]) async -> PasteboardSnapshot? {
        let currentCount = await reader.currentChangeCount()
        if let last = lastSeenChangeCount, currentCount == last {
            return nil
        }
        lastSeenChangeCount = currentCount

        if ignoredChangeCounts.remove(currentCount) != nil {
            return nil
        }

        guard let snapshot = await reader.readSnapshot() else {
            return nil
        }
        // If another write occurred between currentChangeCount() and readSnapshot(), advance
        // lastSeenChangeCount to snapshot.changeCount so the next tick does not double-ingest it,
        // and re-check self-write suppression against the snapshot's actual changeCount.
        if snapshot.changeCount != currentCount {
            if let last = lastSeenChangeCount {
                lastSeenChangeCount = max(last, snapshot.changeCount)
            } else {
                lastSeenChangeCount = snapshot.changeCount
            }
            if ignoredChangeCounts.remove(snapshot.changeCount) != nil {
                return nil
            }
        }
        if ClipboardPrivacyFilter.shouldIgnore(
            pasteboardTypes: snapshot.types,
            sourceAppBundleID: snapshot.sourceAppBundleID,
            ignoredBundleIDs: ignoredBundleIDs
        ) {
            return nil
        }
        return snapshot
    }

    public func start(
        intervalSeconds: TimeInterval,
        ignoredBundleIDsProvider: @escaping @Sendable () -> [String],
        onSnapshot: @escaping @Sendable (PasteboardSnapshot) async -> Void
    ) {
        stop()
        let sleepNanos = UInt64(max(0.05, intervalSeconds) * 1_000_000_000)
        pollingTask = Task(priority: .utility) { [weak self] in
            guard let initial = self else { return }
            await initial.primeInitialChangeCount()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNanos)
                guard !Task.isCancelled, let poller = self else { break }
                let ignored = ignoredBundleIDsProvider()
                if let snapshot = await poller.pollOnce(ignoredBundleIDs: ignored) {
                    await onSnapshot(snapshot)
                }
            }
        }
    }

    public func stop() {
        pollingTask?.cancel()
        pollingTask = nil
    }
}
