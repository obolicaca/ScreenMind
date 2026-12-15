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
        switch self {
        case .claude: "Anthropic Claude"
        case .openAI: "OpenAI"
        case .gemini: "Google Gemini"
        case .openAICompatible: "OpenAI 兼容（LocalProxy / DeepSeek / OpenRouter）"
        case .ollama: "Ollama 本地离线模型"
        case .lmStudio: "LM Studio 本地模型"
        }
    }
}

public enum AIMessageRole: String, Codable, Sendable {
    case system
    case user
    case assistant
}

public struct AIMessage: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let role: AIMessageRole
    public let content: String
    public let imagePNGData: Data?

    public init(id: UUID = UUID(), role: AIMessageRole, content: String, imagePNGData: Data? = nil) {
        self.id = id
        self.role = role
        self.content = content
        self.imagePNGData = imagePNGData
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

public enum MCPTransportKind: String, Codable, Sendable {
    case stdio
    case streamableHTTP
}

public struct MCPServerConfig: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var name: String
    public var transport: MCPTransportKind
    public var commandOrURL: String
    public var isEnabled: Bool
    public var requiresWriteConfirmation: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        transport: MCPTransportKind,
        commandOrURL: String,
        isEnabled: Bool = true,
        requiresWriteConfirmation: Bool = true
    ) {
        self.id = id
        self.name = name
        self.transport = transport
        self.commandOrURL = commandOrURL
        self.isEnabled = isEnabled
        self.requiresWriteConfirmation = requiresWriteConfirmation
    }
}

public struct MCPToolDefinition: Equatable, Codable, Sendable {
    public let serverName: String
    public let toolName: String
    public let description: String
    public let isMutating: Bool

    public init(serverName: String, toolName: String, description: String, isMutating: Bool = false) {
        self.serverName = serverName
        self.toolName = toolName
        self.description = description
        self.isMutating = isMutating
    }
}

public protocol AIProvider: Sendable {
    var kind: AIProviderKind { get }
    var modelName: String { get }
    func fetchAvailableModels() async throws -> [String]
    func streamChat(
        messages: [AIMessage],
        tools: [MCPToolDefinition]
    ) -> AsyncThrowingStream<AIStreamChunk, Error>
}

/// Skeleton coordinator for Sub-PRD 03 (`AIEngine`).
/// Real OpenAI-Compatible (including local LocalProxy http://127.0.0.1:8000/v1), Claude, Gemini, Ollama, and MCP clients will be filled in Phase 4 (M3).
public actor AIEngineService {
    private let keychain: KeychainStore

    public init(keychain: KeychainStore = KeychainStore()) {
        self.keychain = keychain
    }

    public func testConnection(provider: AIProviderKind, baseURL: String, modelName: String) async throws -> String {
        NSLog("[ScreenMind][AIEngine] Reserved seam: testConnection(%@, %@, %@)", provider.rawValue, baseURL, modelName)
        return "接口预留就绪（将在 Phase 4 接入真实网络连通性测试）"
    }

    public func fetchModels(provider: AIProviderKind, baseURL: String) async throws -> [String] {
        NSLog("[ScreenMind][AIEngine] Reserved seam: fetchModels(%@, %@)", provider.rawValue, baseURL)
        return ["openai/gpt-4o"]
    }
}
