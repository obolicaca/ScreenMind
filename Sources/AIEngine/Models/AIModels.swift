import Foundation
import ScreenMindCore
import ScreenMindStorage

public enum AIProviderKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case claude
    case openAI
    case gemini
    case openAICompatible
    case ollama
    case lmStudio

    public var id: String { rawValue }

    public var displayName: String {
        localizedDisplayName(for: .zhHans)
    }

    public func localizedDisplayName(for language: AppLanguage) -> String {
        switch self {
        case .claude: "Anthropic Claude"
        case .openAI: "OpenAI"
        case .gemini: "Google Gemini"
        case .openAICompatible:
            L10n.text("OpenAI 兼容（自定义端点）", "OpenAI Compatible (Custom)", language: language)
        case .ollama:
            L10n.text("Ollama 本地离线模型", "Ollama Local Models", language: language)
        case .lmStudio:
            L10n.text("LM Studio 本地模型", "LM Studio Local Models", language: language)
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .claude: "https://api.anthropic.com"
        case .openAI: "https://api.openai.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com"
        case .openAICompatible: ""
        case .ollama: "http://127.0.0.1:11434"
        case .lmStudio: "http://127.0.0.1:1234/v1"
        }
    }

    public var isLocalByDefault: Bool {
        self == .ollama || self == .lmStudio
    }
}

public struct AIProviderConfig: Equatable, Codable, Sendable {
    public var kind: AIProviderKind
    public var baseURL: String
    public var modelName: String
    public var apiKey: String?
    public var timeoutSeconds: TimeInterval

    public init(
        kind: AIProviderKind,
        baseURL: String,
        modelName: String,
        apiKey: String? = nil,
        timeoutSeconds: TimeInterval = 60
    ) {
        self.kind = kind
        self.baseURL = baseURL
        self.modelName = modelName
        self.apiKey = apiKey
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct AIModelCapabilities: Equatable, Codable, Sendable {
    public var supportsVision: Bool
    public var supportsReasoning: Bool
    public var supportsTools: Bool

    public init(
        supportsVision: Bool = false,
        supportsReasoning: Bool = false,
        supportsTools: Bool = true
    ) {
        self.supportsVision = supportsVision
        self.supportsReasoning = supportsReasoning
        self.supportsTools = supportsTools
    }
}

public struct AIModelInfo: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let displayName: String
    public let capabilities: AIModelCapabilities

    public init(
        id: String,
        displayName: String? = nil,
        capabilities: AIModelCapabilities = AIModelCapabilities()
    ) {
        self.id = id
        if let displayName, !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.displayName = displayName
        } else {
            self.displayName = id
        }
        self.capabilities = capabilities
    }
}

public enum AIMessageRole: String, Codable, Sendable {
    case system
    case user
    case assistant
    case tool
}

public struct AIToolCallRequest: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let name: String
    public let argumentsJSON: String

    public init(id: String, name: String, argumentsJSON: String) {
        self.id = id
        self.name = name
        self.argumentsJSON = argumentsJSON
    }
}

public struct AIToolResultMessage: Equatable, Codable, Sendable {
    public let toolCallID: String
    public let toolName: String
    public let content: String
    public let isError: Bool

    public init(
        toolCallID: String,
        toolName: String,
        content: String,
        isError: Bool = false
    ) {
        self.toolCallID = toolCallID
        self.toolName = toolName
        self.content = content
        self.isError = isError
    }
}

public struct AIMessage: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let role: AIMessageRole
    public let content: String
    public let imagePNGData: Data?
    public let toolCalls: [AIToolCallRequest]
    public let toolCallID: String?
    public let toolName: String?

    public init(
        id: UUID = UUID(),
        role: AIMessageRole,
        content: String,
        imagePNGData: Data? = nil,
        toolCalls: [AIToolCallRequest] = [],
        toolCallID: String? = nil,
        toolName: String? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.imagePNGData = imagePNGData
        self.toolCalls = toolCalls
        self.toolCallID = toolCallID
        self.toolName = toolName
    }

    public static func toolResult(_ result: AIToolResultMessage) -> AIMessage {
        AIMessage(
            role: .tool,
            content: result.content,
            toolCallID: result.toolCallID,
            toolName: result.toolName
        )
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case role
        case content
        case imagePNGData
        case toolCalls
        case toolCallID
        case toolName
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        role = try container.decode(AIMessageRole.self, forKey: .role)
        content = try container.decode(String.self, forKey: .content)
        imagePNGData = try container.decodeIfPresent(Data.self, forKey: .imagePNGData)
        toolCalls = try container.decodeIfPresent([AIToolCallRequest].self, forKey: .toolCalls) ?? []
        toolCallID = try container.decodeIfPresent(String.self, forKey: .toolCallID)
        toolName = try container.decodeIfPresent(String.self, forKey: .toolName)
    }
}

public struct AIStreamChunk: Equatable, Sendable {
    public let deltaText: String
    public let isFinished: Bool

    public init(deltaText: String, isFinished: Bool = false) {
        self.deltaText = deltaText
        self.isFinished = isFinished
    }
}

public struct AIResponseUsage: Equatable, Codable, Sendable {
    public var modelName: String
    public var inputTokens: Int?
    public var outputTokens: Int?
    public var cachedInputTokens: Int?
    public var cacheWriteTokens: Int?
    public var durationSeconds: Double

    public init(
        modelName: String = "",
        inputTokens: Int? = nil,
        outputTokens: Int? = nil,
        cachedInputTokens: Int? = nil,
        cacheWriteTokens: Int? = nil,
        durationSeconds: Double = 0
    ) {
        self.modelName = modelName
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cachedInputTokens = cachedInputTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.durationSeconds = durationSeconds
    }

    public var uncachedInputTokens: Int? {
        guard let input = inputTokens else { return nil }
        let cached = cachedInputTokens ?? 0
        return max(0, input - cached)
    }

    public var hasCacheMetrics: Bool {
        (cachedInputTokens ?? 0) > 0 || (cacheWriteTokens ?? 0) > 0
    }

    public var tokensPerSecond: Double? {
        guard let out = outputTokens, out > 0, durationSeconds > 0.02 else { return nil }
        return Double(out) / durationSeconds
    }

    public static func formatCount(_ value: Int) -> String {
        if value >= 1_000_000 {
            return String(format: "%.1fM", Double(value) / 1_000_000.0)
        }
        if value >= 1_000 {
            return String(format: "%.1fk", Double(value) / 1_000.0)
        }
        return "\(value)"
    }
}

public enum ProviderStreamEvent: Equatable, Sendable {
    case reasoningDelta(String)
    case textDelta(String)
    case toolCall(AIToolCallRequest)
    case usage(AIResponseUsage)
    case finished(stopReason: String?)
}

public struct SearchCitation: Identifiable, Equatable, Codable, Sendable {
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

    public var storageRecord: AICitationRecord {
        AICitationRecord(index: index, title: title, url: url, snippet: snippet)
    }
}

public enum WebSearchBackend: String, CaseIterable, Codable, Sendable, Identifiable {
    case builtInBrowser
    case tavily
    case perplexitySonar
    case brave
    case searxng
    case mcpSearch

    public var id: String { rawValue }

    public var displayName: String {
        localizedDisplayName(for: .zhHans)
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .tavily, .perplexitySonar, .brave:
            return true
        case .builtInBrowser, .searxng, .mcpSearch:
            return false
        }
    }

    public func localizedDisplayName(for language: AppLanguage) -> String {
        switch self {
        case .builtInBrowser: L10n.text("内置多引擎（免 API Key）", "Built-in Multi-Engine (No API Key)", language: language)
        case .tavily: "Tavily AI Search"
        case .perplexitySonar: "Perplexity Sonar"
        case .brave: "Brave Search API"
        case .searxng: "SearXNG"
        case .mcpSearch: L10n.text("通过已启用的 MCP 搜索", "Via Enabled MCP Servers", language: language)
        }
    }

    public static func from(settingValue: String) -> WebSearchBackend {
        if let direct = WebSearchBackend(rawValue: settingValue) {
            return direct
        }
        let lower = settingValue.lowercased()
        if lower.contains("builtin") || lower.contains("built-in") || settingValue.contains("内置") || settingValue.contains("免") {
            return .builtInBrowser
        }
        if lower.contains("perplexity") || lower.contains("sonar") { return .perplexitySonar }
        if lower.contains("brave") { return .brave }
        if lower.contains("searx") { return .searxng }
        if lower.contains("mcp") { return .mcpSearch }
        if lower.contains("tavily") { return .tavily }
        return .builtInBrowser
    }
}
