import CoreGraphics
import Foundation
import OCREngine
import ScreenMindCore
import ScreenMindStorage

public enum ClipboardContentType: String, Codable, Sendable {
    case text
    case code
    case link
    case image
    case file
    case rtf

    public var displayLabel: String {
        switch self {
        case .image: "图片截图"
        case .code: "代码片段"
        case .link: "网页链接"
        case .file: "文件"
        case .rtf: "富文本"
        case .text: "纯文本"
        }
    }

    public var symbolName: String {
        switch self {
        case .image: "photo"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .link: "link"
        case .file: "doc"
        case .rtf, .text: "doc.plaintext"
        }
    }
}

public extension ClipboardRecord {
    var contentKind: ClipboardContentType {
        ClipboardContentType(rawValue: contentType) ?? .text
    }

    var isImageRecord: Bool {
        contentKind == .image
    }
}

public enum ClipboardFilter: String, CaseIterable, Sendable {
    case all
    case image
    case text
    case code
    case pinned

    public var storageFilter: ClipboardFilterKind {
        switch self {
        case .all: .all
        case .image: .image
        case .text: .text
        case .code: .codeAndLink
        case .pinned: .pinned
        }
    }
}

public struct ClipboardServiceConfiguration: Equatable, Sendable {
    public var ignoredBundleIDs: [String]
    public var backgroundImageOCR: Bool
    public var retentionDays: Int
    public var maxItems: Int

    public init(
        ignoredBundleIDs: [String] = AppSettings().ignoredBundleIDs,
        backgroundImageOCR: Bool = true,
        retentionDays: Int = 30,
        maxItems: Int = 1000
    ) {
        self.ignoredBundleIDs = ignoredBundleIDs
        self.backgroundImageOCR = backgroundImageOCR
        self.retentionDays = retentionDays
        self.maxItems = maxItems
    }
}

public enum ClipboardChangeEvent: Equatable, Sendable {
    case upserted(UUID)
    case ocrUpdated(UUID)
    case copyUsed(UUID)
    case updated(UUID)
    case deleted([UUID])
    case cleared
    case pruned(Int)
}

public protocol ClipboardManaging: Sendable {
    func startMonitoring() async
    func stopMonitoring() async
    func ingestCapturedImage(pngData: Data, pixelSize: CGSize, sourceAppName: String) async
    func ingestCapturedText(_ text: String, sourceAppName: String) async
    func ingestExportedFile(url: URL, sourceAppName: String) async
    func copyFileMarkedInternal(url: URL) async
    func recentItems(limit: Int) async throws -> [ClipboardRecord]
    func search(query: String, filter: ClipboardFilter) async throws -> [ClipboardRecord]
    func copyToSystemPasteboard(itemID: UUID) async throws
    func pasteToPreviousApp(itemID: UUID, plainTextOnly: Bool) async throws
    func delete(ids: [UUID]) async throws
    func clear(includePinned: Bool) async throws
}

/// Full Sub-PRD 04 Super Clipboard engine backed by `SQLiteStore` + `OCREngine`.
/// Coordinates `0.35s` pasteboard polling, privacy filtering, SHA-256 deduplication,
/// thumbnail persistence, low-priority serial background Vision OCR, Accessibility-guarded auto-paste,
/// and 6-hour retention pruning.
public actor ClipboardService: ClipboardManaging {
    public let pollingIntervalSeconds: TimeInterval
    private let storage: any StorageManaging
    private let ocr: any OCRRecognizing
    private let poller: PasteboardPoller
    private let autoPaste: AutoPastePerformer
    private let retentionScheduler: ClipboardRetentionScheduler
    private let configurationProvider: @Sendable () -> ClipboardServiceConfiguration

    private var ocrQueue: BackgroundImageOCRQueue?
    private var subscribers: [UUID: AsyncStream<ClipboardChangeEvent>.Continuation] = [:]
    private var isMonitoring = false

    public init(
        pollingIntervalSeconds: TimeInterval = 0.35,
        storage: any StorageManaging = SQLiteStore(),
        ocr: any OCRRecognizing = OCRService(),
        reader: any PasteboardReading = SystemPasteboardReader(),
        writer: any PasteboardWriting = SystemPasteboardWriter(),
        keyDispatcher: any PasteKeyDispatching = SystemPasteKeyDispatcher(),
        configurationProvider: @escaping @Sendable () -> ClipboardServiceConfiguration = { ClipboardServiceConfiguration() }
    ) {
        self.pollingIntervalSeconds = pollingIntervalSeconds
        self.storage = storage
        self.ocr = ocr
        self.poller = PasteboardPoller(reader: reader)
        self.autoPaste = AutoPastePerformer(writer: writer, keyDispatcher: keyDispatcher)
        self.retentionScheduler = ClipboardRetentionScheduler(storage: storage)
        self.configurationProvider = configurationProvider
    }

    // MARK: - Live Event Stream

    public func changesStream() -> AsyncStream<ClipboardChangeEvent> {
        let token = UUID()
        return AsyncStream { continuation in
            subscribers[token] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeSubscriber(token) }
            }
        }
    }

    private func removeSubscriber(_ token: UUID) {
        subscribers.removeValue(forKey: token)
    }

    private func broadcast(_ event: ClipboardChangeEvent) {
        for continuation in subscribers.values {
            continuation.yield(event)
        }
    }

    // MARK: - Lifecycle

    public func startMonitoring() async {
        guard !isMonitoring else { return }
        isMonitoring = true
        ensureOCRQueue()

        let configProvider = configurationProvider
        await poller.start(
            intervalSeconds: pollingIntervalSeconds,
            ignoredBundleIDsProvider: { configProvider().ignoredBundleIDs },
            onSnapshot: { [weak self] snapshot in
                guard let self else { return }
                _ = await self.ingestSnapshot(snapshot)
            }
        )

        await retentionScheduler.start(
            initialDelaySeconds: 10,
            intervalSeconds: 6 * 3600,
            policyProvider: {
                let cfg = configProvider()
                return (cfg.retentionDays, cfg.maxItems)
            },
            onCompleted: { [weak self] report in
                if report.prunedRecords > 0 {
                    await self?.broadcast(.pruned(report.prunedRecords))
                }
            }
        )
        AppLogger.clipboard.info("ClipboardService monitoring started (0.35s poller + 6h retention scheduler)")
    }

    public func stopMonitoring() async {
        isMonitoring = false
        await poller.stop()
        await retentionScheduler.stop()
        await ocrQueue?.cancelAll()
    }

    /// Registers a `changeCount` produced externally by ScreenMind (e.g. screenshot copy) so the poller never duplicates it.
    public func markExternalSelfWrite(changeCount: Int) async {
        await poller.markSelfWrite(changeCount: changeCount)
    }

    /// Writes plain text to the system pasteboard stamped with ScreenMind's internal marker so the poller skips re-ingesting it.
    public func copyTextMarkedInternal(_ text: String) async {
        let count = await autoPaste.writer.writeText(text, includeInternalMarker: true)
        await poller.markSelfWrite(changeCount: count)
    }

    /// Writes an image PNG to the system pasteboard stamped with ScreenMind's internal marker so the poller skips re-ingesting it.
    public func copyImageMarkedInternal(pngData: Data, fallbackText: String? = nil) async {
        let count = await autoPaste.writer.writeImage(
            pngData: pngData,
            fallbackText: fallbackText,
            includeInternalMarker: true
        )
        await poller.markSelfWrite(changeCount: count)
    }

    /// Writes an exported local file URL (e.g. GIF / MP4 / MOV) to the pasteboard stamped with ScreenMind's internal marker.
    public func copyFileMarkedInternal(url: URL) async {
        let count = await autoPaste.writer.writeFilePaths(
            [url.path],
            plainTextOnly: false,
            includeInternalMarker: true
        )
        await poller.markSelfWrite(changeCount: count)
    }

    // MARK: - Ingestion

    @discardableResult
    public func ingestSnapshot(_ snapshot: PasteboardSnapshot) async -> ClipboardRecord? {
        let config = configurationProvider()
        if ClipboardPrivacyFilter.shouldIgnore(
            pasteboardTypes: snapshot.types,
            sourceAppBundleID: snapshot.sourceAppBundleID,
            ignoredBundleIDs: config.ignoredBundleIDs
        ) {
            return nil
        }

        guard let payload = ClipboardContentClassifier.classify(snapshot) else {
            return nil
        }

        return await persistClassifiedPayload(
            payload,
            sourceAppBundleID: snapshot.sourceAppBundleID,
            sourceAppName: snapshot.sourceAppName
        )
    }

    public func ingestCapturedImage(pngData: Data, pixelSize: CGSize, sourceAppName: String) async {
        guard let normalized = ClipboardImageProcessor.normalizeImageData(pngData) else { return }
        let w = Int(normalized.pixelSize.width)
        let h = Int(normalized.pixelSize.height)
        let payload = ClassifiedClipboardPayload(
            contentType: .image,
            contentHash: ClipboardContentClassifier.sha256Hex(normalized.pngData),
            textContent: nil,
            pngData: normalized.pngData,
            thumbJPEGData: normalized.thumbJPEGData,
            pixelSize: normalized.pixelSize,
            metaSummary: "PNG \(w)×\(h)"
        )
        _ = await persistClassifiedPayload(
            payload,
            sourceAppBundleID: AppConstants.bundleIdentifier,
            sourceAppName: sourceAppName
        )
    }

    public func ingestCapturedText(_ text: String, sourceAppName: String) async {
        _ = await saveTextRecord(text, sourceAppName: sourceAppName, pinned: false)
    }

    /// Persists text into Super Clipboard history (optionally pinned) and writes it to the system pasteboard
    /// while marking the pasteboard changeCount as self-written so the background poller does not duplicate it.
    @discardableResult
    public func copyAndPersistText(
        _ text: String,
        sourceAppName: String,
        writeToSystemPasteboard: Bool = true,
        pinned: Bool = false
    ) async -> ClipboardRecord? {
        if writeToSystemPasteboard {
            await copyTextMarkedInternal(text)
        }
        return await saveTextRecord(text, sourceAppName: sourceAppName, pinned: pinned)
    }

    private func saveTextRecord(_ text: String, sourceAppName: String, pinned: Bool) async -> ClipboardRecord? {
        let snapshot = PasteboardSnapshot(
            changeCount: -1,
            types: ["public.utf8-plain-text"],
            sourceAppBundleID: AppConstants.bundleIdentifier,
            sourceAppName: sourceAppName,
            plainText: text
        )
        guard let payload = ClipboardContentClassifier.classify(snapshot) else { return nil }
        guard let record = await persistClassifiedPayload(
            payload,
            sourceAppBundleID: AppConstants.bundleIdentifier,
            sourceAppName: sourceAppName
        ) else {
            return nil
        }
        if pinned && !record.isPinned {
            try? await storage.setClipboardPinned(id: record.id, isPinned: true)
            broadcast(.updated(record.id))
            return (try? await storage.fetchClipboardItem(id: record.id)) ?? record
        }
        return record
    }

    /// Indexes an exported local media file (GIF / MP4 / MOV) directly into Super Clipboard history.
    public func ingestExportedFile(url: URL, sourceAppName: String) async {
        let path = url.path
        guard !path.isEmpty else { return }
        let ext = url.pathExtension.uppercased()
        let byteSize = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
        let sizeText: String
        if byteSize >= 1024 * 1024 {
            sizeText = String(format: "%.1f MB", Double(byteSize) / (1024.0 * 1024.0))
        } else if byteSize >= 1024 {
            sizeText = "\(max(1, byteSize / 1024)) KB"
        } else {
            sizeText = "\(byteSize) B"
        }
        let summary = ext.isEmpty ? "文件 · \(sizeText)" : "\(ext) · \(sizeText)"
        let payload = ClassifiedClipboardPayload(
            contentType: .file,
            contentHash: ClipboardContentClassifier.sha256Hex(Data(("file:" + path).utf8)),
            textContent: path,
            pngData: nil,
            thumbJPEGData: nil,
            pixelSize: nil,
            metaSummary: summary
        )
        _ = await persistClassifiedPayload(
            payload,
            sourceAppBundleID: AppConstants.bundleIdentifier,
            sourceAppName: sourceAppName
        )
    }

    // MARK: - Queries & Mutations

    public func recentItems(limit: Int = 5) async throws -> [ClipboardRecord] {
        try await storage.recentClipboard(limit: limit)
    }

    public func fetchItem(id: UUID) async throws -> ClipboardRecord? {
        try await storage.fetchClipboardItem(id: id)
    }

    public func search(query: String, filter: ClipboardFilter) async throws -> [ClipboardRecord] {
        try await search(query: query, filter: filter.storageFilter, limit: 200)
    }

    public func search(
        query: String,
        filter: ClipboardFilterKind,
        limit: Int = 200
    ) async throws -> [ClipboardRecord] {
        try await storage.searchClipboard(query: query, filter: filter, limit: limit)
    }

    public func loadMediaData(relativePath: String) async throws -> Data {
        try await storage.loadMediaData(relativePath: relativePath)
    }

    @discardableResult
    public func togglePin(itemID: UUID) async throws -> ClipboardRecord? {
        guard let existing = try await storage.fetchClipboardItem(id: itemID) else { return nil }
        try await storage.setClipboardPinned(id: itemID, isPinned: !existing.isPinned)
        broadcast(.updated(itemID))
        return try await storage.fetchClipboardItem(id: itemID)
    }

    public func copyToSystemPasteboard(itemID: UUID) async throws {
        _ = try await copyItem(itemID: itemID, plainTextOnly: false)
    }

    @discardableResult
    public func copyItem(itemID: UUID, plainTextOnly: Bool = false) async throws -> ClipboardRecord? {
        guard let record = try await storage.fetchClipboardItem(id: itemID) else { return nil }
        let mediaData = await loadOptionalMedia(for: record, skipIfPlainText: plainTextOnly)
        let changeCount = await autoPaste.writeItemToPasteboard(record, mediaData: mediaData, plainTextOnly: plainTextOnly)
        await poller.markSelfWrite(changeCount: changeCount)
        let updated = try await storage.recordClipboardCopyUsage(id: itemID, at: Date())
        broadcast(.copyUsed(itemID))
        return updated
    }

    public func pasteToPreviousApp(itemID: UUID, plainTextOnly: Bool) async throws {
        _ = try await pasteItem(itemID: itemID, plainTextOnly: plainTextOnly, beforeKeyPress: nil)
    }

    @discardableResult
    public func pasteItem(
        itemID: UUID,
        plainTextOnly: Bool,
        beforeKeyPress: (@Sendable () async -> Void)?
    ) async throws -> (result: AutoPasteResult, updatedRecord: ClipboardRecord?) {
        guard let record = try await storage.fetchClipboardItem(id: itemID) else {
            return (.copiedFallbackRequiresAccessibility, nil)
        }
        let mediaData = await loadOptionalMedia(for: record, skipIfPlainText: plainTextOnly)
        let outcome = await autoPaste.performPaste(
            for: record,
            mediaData: mediaData,
            plainTextOnly: plainTextOnly,
            beforeKeyPress: beforeKeyPress
        )
        await poller.markSelfWrite(changeCount: outcome.changeCount)
        let updated = try await storage.recordClipboardCopyUsage(id: itemID, at: Date())
        broadcast(.copyUsed(itemID))
        return (outcome.result, updated)
    }

    public func delete(ids: [UUID]) async throws {
        guard !ids.isEmpty else { return }
        await ocrQueue?.cancel(itemIDs: ids)
        try await storage.deleteClipboard(ids: ids)
        broadcast(.deleted(ids))
    }

    public func clear(includePinned: Bool) async throws {
        if includePinned {
            await ocrQueue?.cancelAll()
        } else {
            // Query pinned items to preserve their OCR jobs while cancelling ALL unpinned jobs regardless of total history size.
            let pinned = try await storage.searchClipboard(
                query: "",
                filter: .pinned,
                limit: 10_000
            )
            await ocrQueue?.cancelAll(except: Set(pinned.map(\.id)))
        }
        try await storage.clearClipboard(includePinned: includePinned)
        broadcast(.cleared)
    }

    @discardableResult
    public func runRetentionCleanupNow() async throws -> ClipboardRetentionReport {
        let cfg = configurationProvider()
        let report = try await retentionScheduler.runNow(
            retentionDays: cfg.retentionDays,
            maxItems: cfg.maxItems
        )
        if report.prunedRecords > 0 {
            broadcast(.pruned(report.prunedRecords))
        }
        return report
    }

    public func waitForBackgroundOCRIdle() async {
        await ocrQueue?.waitUntilIdle()
    }

    // MARK: - Private Helpers

    private func persistClassifiedPayload(
        _ payload: ClassifiedClipboardPayload,
        sourceAppBundleID: String?,
        sourceAppName: String
    ) async -> ClipboardRecord? {
        do {
            let existing = try await storage.fetchClipboardItem(byContentHash: payload.contentHash)

            var mediaPath = existing?.mediaRelativePath
            var thumbPath = existing?.thumbRelativePath

            // Only write new media files to disk when the existing canonical row does not yet own them
            if payload.contentType == .image,
               let pngData = payload.pngData,
               mediaPath == nil {
                let saved = try await storage.saveClipboardMedia(
                    pngData: pngData,
                    thumbJPEGData: payload.thumbJPEGData
                )
                mediaPath = saved.mediaRelativePath
                thumbPath = saved.thumbRelativePath
            }

            let now = Date()
            let candidate = ClipboardRecord(
                id: existing?.id ?? UUID(),
                contentType: payload.contentType.rawValue,
                contentHash: payload.contentHash,
                textContent: payload.textContent,
                ocrText: existing?.ocrText,
                mediaRelativePath: mediaPath,
                thumbRelativePath: thumbPath,
                sourceAppBundleID: sourceAppBundleID,
                sourceAppName: sourceAppName,
                metaSummary: payload.metaSummary,
                isPinned: existing?.isPinned ?? false,
                copyCount: 1,
                firstCopiedAt: existing?.firstCopiedAt ?? now,
                lastCopiedAt: now
            )

            try await storage.upsertClipboard(candidate)
            let canonical = try await storage.fetchClipboardItem(byContentHash: payload.contentHash) ?? candidate
            broadcast(.upserted(canonical.id))

            // Enqueue low-priority serial Vision OCR for image items when enabled and OCR text is not yet populated
            if payload.contentType == .image,
               configurationProvider().backgroundImageOCR,
               (canonical.ocrText?.isEmpty ?? true),
               let pngData = payload.pngData {
                ensureOCRQueue()
                await ocrQueue?.enqueue(itemID: canonical.id, pngData: pngData)
            }

            return canonical
        } catch {
            AppLogger.clipboard.error("Failed persisting clipboard item: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func loadOptionalMedia(for record: ClipboardRecord, skipIfPlainText: Bool) async -> Data? {
        guard !skipIfPlainText,
              record.isImageRecord,
              let path = record.mediaRelativePath else {
            return nil
        }
        do {
            return try await storage.loadMediaData(relativePath: path)
        } catch {
            AppLogger.clipboard.error("Failed loading clipboard media \(path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func ensureOCRQueue() {
        guard ocrQueue == nil else { return }
        ocrQueue = BackgroundImageOCRQueue(
            ocr: ocr,
            storage: storage,
            onOCRCompleted: { [weak self] itemID, _ in
                await self?.broadcast(.ocrUpdated(itemID))
            }
        )
    }
}
