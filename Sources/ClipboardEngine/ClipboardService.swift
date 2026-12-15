import CoreGraphics
import CryptoKit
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
    func ingestCapturedText(_ text: String, sourceAppName: String) async
    func recentItems(limit: Int) async throws -> [ClipboardRecord]
    func search(query: String, filter: ClipboardFilter) async throws -> [ClipboardRecord]
    func copyToSystemPasteboard(itemID: UUID) async throws
    func pasteToPreviousApp(itemID: UUID, plainTextOnly: Bool) async throws
    func delete(ids: [UUID]) async throws
    func clear(includePinned: Bool) async throws
}

/// Clipboard service backed by `SQLiteStore`.
/// Full pasteboard 0.35s polling, password-manager blacklist, and Super Clipboard window land in Sub-PRD 04 (Phase 3);
/// capture/OCR ingestion and recent-5 lookup are live now for Sub-PRD 03 integration.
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
        AppLogger.clipboard.info("ClipboardService monitoring initialized (full pasteboard poller in Phase 3)")
    }

    public func stopMonitoring() async {
        isMonitoring = false
    }

    public func ingestCapturedImage(pngData: Data, pixelSize: CGSize, sourceAppName: String) async {
        let hash = sha256Hex(pngData)
        do {
            let mediaPath = try await storage.saveClipboardMediaImage(pngData: pngData)
            let ocrResult = try? await ocr.recognizeLocal(imageData: pngData)
            let record = ClipboardRecord(
                contentType: "image",
                contentHash: hash,
                textContent: nil,
                ocrText: ocrResult?.text.isEmpty == false ? ocrResult?.text : nil,
                mediaRelativePath: mediaPath,
                sourceAppBundleID: AppConstants.bundleIdentifier,
                sourceAppName: sourceAppName,
                metaSummary: "PNG \(Int(pixelSize.width))×\(Int(pixelSize.height))"
            )
            try await storage.upsertClipboard(record)
        } catch {
            AppLogger.clipboard.error("Failed to persist captured image into clipboard storage: \(error.localizedDescription, privacy: .public)")
        }
    }

    public func ingestCapturedText(_ text: String, sourceAppName: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }
        let hash = sha256Hex(data)
        let record = ClipboardRecord(
            contentType: "text",
            contentHash: hash,
            textContent: text,
            sourceAppBundleID: AppConstants.bundleIdentifier,
            sourceAppName: sourceAppName,
            metaSummary: "\(trimmed.count) 字符"
        )
        do {
            try await storage.upsertClipboard(record)
        } catch {
            AppLogger.clipboard.error("Failed to persist OCR text into clipboard storage: \(error.localizedDescription, privacy: .public)")
        }
    }

    public func recentItems(limit: Int = 5) async throws -> [ClipboardRecord] {
        try await storage.recentClipboard(limit: limit)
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

    private func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
