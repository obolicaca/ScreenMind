import CoreGraphics
import Foundation
import OCREngine
import ScreenMindCore
import ScreenMindStorage

public enum ClipboardContentType: String, Codable, Sendable {
    case text
    case image
    case file
    case rtf
}

public enum ClipboardFilter: String, CaseIterable, Sendable {
    case all
    case image
    case text
    case code
    case pinned
}

public protocol ClipboardManaging: Sendable {
    func startMonitoring() async
    func stopMonitoring() async
    func ingestCapturedImage(pngData: Data, pixelSize: CGSize, sourceAppName: String) async
    func search(query: String, filter: ClipboardFilter) async throws -> [ClipboardRecord]
    func copyToSystemPasteboard(itemID: UUID) async throws
    func pasteToPreviousApp(itemID: UUID, plainTextOnly: Bool) async throws
    func delete(ids: [UUID]) async throws
    func clear(includePinned: Bool) async throws
}

/// Skeleton adapter for Sub-PRD 04 (`ClipboardEngine`).
/// Pasteboard polling, privacy filtering, SHA-256 dedup, and background Vision OCR queue will be implemented in Phase 3 (M2).
public actor ClipboardService: ClipboardManaging {
    public let pollingIntervalSeconds: TimeInterval
    private let storage: any StorageManaging
    private let ocr: any OCRRecognizing
    private var isMonitoring = false

    public init(
        pollingIntervalSeconds: TimeInterval = 0.35,
        storage: any StorageManaging = SQLiteStore(),
        ocr: any OCRRecognizing = OCRService()
    ) {
        self.pollingIntervalSeconds = pollingIntervalSeconds
        self.storage = storage
        self.ocr = ocr
    }

    public func startMonitoring() async {
        isMonitoring = true
        AppLogger.clipboard.info("Reserved seam: startMonitoring(interval=\(self.pollingIntervalSeconds, format: .fixed(precision: 2))s)")
    }

    public func stopMonitoring() async {
        isMonitoring = false
    }

    public func ingestCapturedImage(pngData: Data, pixelSize: CGSize, sourceAppName: String) async {
        AppLogger.clipboard.info(
            "Ingest captured image seam invoked (bytes=\(pngData.count), size=\(Int(pixelSize.width))x\(Int(pixelSize.height)), source=\(sourceAppName, privacy: .public))"
        )
    }

    public func search(query: String, filter: ClipboardFilter) async throws -> [ClipboardRecord] {
        try await storage.searchClipboard(query: query, limit: 100)
    }

    public func copyToSystemPasteboard(itemID: UUID) async throws {}

    public func pasteToPreviousApp(itemID: UUID, plainTextOnly: Bool) async throws {}

    public func delete(ids: [UUID]) async throws {
        try await storage.deleteClipboard(ids: ids)
    }

    public func clear(includePinned: Bool) async throws {
        try await storage.clearClipboard(includePinned: includePinned)
    }
}
