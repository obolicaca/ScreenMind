import Foundation
import ScreenMindCore
import ScreenMindStorage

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
    public let inputSchemaJSON: String?

    public init(
        serverName: String,
        toolName: String,
        description: String,
        isMutating: Bool = false,
        inputSchemaJSON: String? = nil
    ) {
        self.serverName = serverName
        self.toolName = toolName
        self.description = description
        self.isMutating = isMutating
        self.inputSchemaJSON = inputSchemaJSON
    }
}

public actor AIEngineService {
    private let keychain: KeychainStore
    public nonisolated let gateway: ProviderGateway
    public nonisolated let webSearch: WebSearchService

    public init(
        keychain: KeychainStore = KeychainStore(),
        session: URLSession = .shared,
        mcpSearchHandler: WebSearchService.MCPSearchHandler? = nil
    ) {
        self.keychain = keychain
        self.gateway = ProviderGateway(session: session, keychain: keychain)
        self.webSearch = WebSearchService(
            session: session,
            keychain: keychain,
            mcpSearchHandler: mcpSearchHandler
        )
    }

    public func testConnection(provider: AIProviderKind, baseURL: String, modelName: String) async throws -> String {
        let config = AIProviderConfig(
            kind: provider,
            baseURL: baseURL,
            modelName: modelName
        )
        return try await gateway.testConnection(config: config)
    }

    public func fetchModels(provider: AIProviderKind, baseURL: String) async throws -> [String] {
        let infos = try await fetchModelInfos(provider: provider, baseURL: baseURL)
        return infos.map(\.id)
    }

    public func fetchModelInfos(provider: AIProviderKind, baseURL: String) async throws -> [AIModelInfo] {
        let config = AIProviderConfig(
            kind: provider,
            baseURL: baseURL,
            modelName: ""
        )
        return try await gateway.fetchModels(config: config)
    }
}
