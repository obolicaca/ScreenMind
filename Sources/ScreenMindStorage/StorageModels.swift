import Foundation
import ScreenMindCore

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

    public static func mcpConfigURL(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("mcp-servers.json")
    }
}

public enum ClipboardFilterKind: String, CaseIterable, Codable, Sendable {
    case all
    case image
    case text
    case codeAndLink
    case pinned
}

public struct ClipboardMediaPaths: Equatable, Sendable {
    public let mediaRelativePath: String
    public let thumbRelativePath: String?

    public init(mediaRelativePath: String, thumbRelativePath: String?) {
        self.mediaRelativePath = mediaRelativePath
        self.thumbRelativePath = thumbRelativePath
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

public struct AIConversationRecord: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var title: String
    public var providerID: String
    public var modelName: String
    public var isPinned: Bool
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        providerID: String,
        modelName: String,
        isPinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.providerID = providerID
        self.modelName = modelName
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct AIMessageAttachmentMetadata: Equatable, Codable, Sendable {
    public let kind: String
    public let mediaRelativePath: String?
    public let label: String
    public let textExcerpt: String?

    public init(
        kind: String,
        mediaRelativePath: String? = nil,
        label: String,
        textExcerpt: String? = nil
    ) {
        self.kind = kind
        self.mediaRelativePath = mediaRelativePath
        self.label = label
        self.textExcerpt = textExcerpt
    }
}

public struct AICitationRecord: Identifiable, Equatable, Codable, Sendable {
    public var id: String { "\(index)-\(url)" }
    public let index: Int
    public let title: String
    public let url: String
    public let snippet: String

    public init(index: Int, title: String, url: String, snippet: String = "") {
        self.index = index
        self.title = title
        self.url = url
        self.snippet = snippet
    }
}

public struct AIMessageRecord: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let conversationID: UUID
    public let role: String
    public var content: String
    public var reasoningContent: String?
    public var attachments: [AIMessageAttachmentMetadata]
    public var citations: [AICitationRecord]
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        conversationID: UUID,
        role: String,
        content: String,
        reasoningContent: String? = nil,
        attachments: [AIMessageAttachmentMetadata] = [],
        citations: [AICitationRecord] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.conversationID = conversationID
        self.role = role
        self.content = content
        self.reasoningContent = reasoningContent
        self.attachments = attachments
        self.citations = citations
        self.createdAt = createdAt
    }
}

public struct AIPromptTemplate: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var name: String
    public var icon: String
    public var promptBody: String
    public var sortOrder: Int
    public var isBuiltin: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        icon: String,
        promptBody: String,
        sortOrder: Int = 0,
        isBuiltin: Bool = false
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.promptBody = promptBody
        self.sortOrder = sortOrder
        self.isBuiltin = isBuiltin
    }

    /// Returns a clean localized title for unmodified built-in quick prompts while preserving any custom user edits.
    public func localizedDisplayName(for language: AppLanguage) -> String {
        guard language == .en, isBuiltin else { return name }
        switch name {
        case "总结要点": return "Summarize"
        case "解释代码": return "Explain Code"
        case "诊断报错": return "Diagnose Error"
        case "提取表格": return "Extract Table"
        default: return name
        }
    }

    /// Returns a clean localized prompt body for unmodified built-in quick prompts while preserving custom edits.
    public func localizedPromptBody(for language: AppLanguage) -> String {
        guard language == .en, isBuiltin else { return promptBody }
        switch name {
        case "总结要点":
            return "Summarize the key points and main conclusions from the provided text and image using clear bullet points."
        case "解释代码":
            return "Explain the core logic, data structures, edge cases, and potential improvements of this code step by step."
        case "诊断报错":
            return "Analyze the root cause of this error or issue, and provide prioritized troubleshooting steps with actionable fixes."
        case "提取表格":
            return "Extract the structured fields, metrics, or comparisons from this content into a clean Markdown table."
        default:
            return promptBody
        }
    }
}

public protocol StorageManaging: Sendable {
    func initializeSchema() async throws
    func currentSchemaVersion() async throws -> Int
    func journalMode() async throws -> String

    // Clipboard
    func recentClipboard(limit: Int) async throws -> [ClipboardRecord]
    func fetchClipboardItem(id: UUID) async throws -> ClipboardRecord?
    func fetchClipboardItem(byContentHash contentHash: String) async throws -> ClipboardRecord?
    func searchClipboard(query: String, limit: Int) async throws -> [ClipboardRecord]
    func searchClipboard(query: String, filter: ClipboardFilterKind, limit: Int) async throws -> [ClipboardRecord]
    func upsertClipboard(_ record: ClipboardRecord) async throws
    func updateClipboardOCRText(id: UUID, ocrText: String) async throws
    func setClipboardPinned(id: UUID, isPinned: Bool) async throws
    func recordClipboardCopyUsage(id: UUID, at date: Date) async throws -> ClipboardRecord?
    func deleteClipboard(ids: [UUID]) async throws
    func clearClipboard(includePinned: Bool) async throws
    func pruneExpiredClipboard(retentionDays: Int, maxItems: Int) async throws -> Int
    func sweepOrphanedClipboardMedia(minimumAgeSeconds: TimeInterval) async throws -> Int

    // AI Conversations & Messages
    func createConversation(_ conversation: AIConversationRecord) async throws
    func updateConversation(_ conversation: AIConversationRecord) async throws
    func listConversations(limit: Int) async throws -> [AIConversationRecord]
    func deleteConversation(id: UUID) async throws
    func appendMessage(_ message: AIMessageRecord) async throws
    func fetchMessages(conversationID: UUID) async throws -> [AIMessageRecord]

    // AI Quick Prompts
    func listPrompts() async throws -> [AIPromptTemplate]
    func upsertPrompt(_ prompt: AIPromptTemplate) async throws
    func deletePrompt(id: UUID) async throws

    // Media Files
    func saveAIMediaImage(pngData: Data) async throws -> String
    func saveClipboardMediaImage(pngData: Data) async throws -> String
    func saveClipboardMedia(pngData: Data, thumbJPEGData: Data?) async throws -> ClipboardMediaPaths
    func loadMediaData(relativePath: String) async throws -> Data
}
