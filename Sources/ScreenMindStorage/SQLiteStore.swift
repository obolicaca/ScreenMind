import Foundation
import ScreenMindCore
import SQLite3

public enum StoragePaths {
    public static func applicationSupportDirectory(
        fileManager: FileManager = .default
    ) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent(AppConstants.appName, isDirectory: true)
    }

    public static func databaseURL(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("screenmind.sqlite")
    }
}

public struct ClipboardRecord: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let contentType: String
    public let contentHash: String
    public var textContent: String?
    public var ocrText: String?
    public var mediaRelativePath: String?
    public var thumbRelativePath: String?
    public var sourceAppBundleID: String?
    public var sourceAppName: String
    public var metaSummary: String
    public var isPinned: Bool
    public var copyCount: Int
    public let firstCopiedAt: Date
    public var lastCopiedAt: Date

    public init(
        id: UUID = UUID(),
        contentType: String,
        contentHash: String,
        textContent: String? = nil,
        ocrText: String? = nil,
        mediaRelativePath: String? = nil,
        thumbRelativePath: String? = nil,
        sourceAppBundleID: String? = nil,
        sourceAppName: String,
        metaSummary: String = "",
        isPinned: Bool = false,
        copyCount: Int = 1,
        firstCopiedAt: Date = Date(),
        lastCopiedAt: Date = Date()
    ) {
        self.id = id
        self.contentType = contentType
        self.contentHash = contentHash
        self.textContent = textContent
        self.ocrText = ocrText
        self.mediaRelativePath = mediaRelativePath
        self.thumbRelativePath = thumbRelativePath
        self.sourceAppBundleID = sourceAppBundleID
        self.sourceAppName = sourceAppName
        self.metaSummary = metaSummary
        self.isPinned = isPinned
        self.copyCount = copyCount
        self.firstCopiedAt = firstCopiedAt
        self.lastCopiedAt = lastCopiedAt
    }
}

public protocol StorageManaging: Sendable {
    func initializeSchema() async throws
    func searchClipboard(query: String, limit: Int) async throws -> [ClipboardRecord]
    func upsertClipboard(_ record: ClipboardRecord) async throws
    func deleteClipboard(ids: [UUID]) async throws
    func clearClipboard(includePinned: Bool) async throws
    func pruneExpiredClipboard(retentionDays: Int, maxItems: Int) async throws -> Int
}

public actor SQLiteStore: StorageManaging {
    public let databaseURL: URL

    public init(databaseURL: URL = StoragePaths.databaseURL()) {
        self.databaseURL = databaseURL
    }

    public static var sqliteVersion: String {
        String(cString: sqlite3_libversion())
    }

    // MARK: - Reserved Seams (Implemented in Phase 3 / Sub-PRD 04)

    public func initializeSchema() async throws {
        // Reserved for SQLite3 WAL + FTS5 schema creation in Sub-PRD 04.
    }

    public func searchClipboard(query: String, limit: Int = 100) async throws -> [ClipboardRecord] {
        []
    }

    public func upsertClipboard(_ record: ClipboardRecord) async throws {}

    public func deleteClipboard(ids: [UUID]) async throws {}

    public func clearClipboard(includePinned: Bool) async throws {}

    public func pruneExpiredClipboard(retentionDays: Int, maxItems: Int) async throws -> Int {
        0
    }
}
