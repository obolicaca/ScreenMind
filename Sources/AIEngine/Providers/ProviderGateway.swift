import Foundation
import ScreenMindCore

/// Layer-1 AI gateway (Pi `pi-ai` equivalent) routing requests to native provider wire adapters,
/// resolving Keychain secrets, and enforcing localhost vs remote API key rules.
public struct ProviderGateway: Sendable {
    public let session: URLSession
    public let keychain: KeychainStore

    private let openAIProvider: OpenAICompatibleProvider
    private let anthropicProvider: AnthropicProvider
    private let geminiProvider: GeminiProvider
    private let ollamaProvider: OllamaProvider

    public init(
        session: URLSession = .shared,
        keychain: KeychainStore = KeychainStore()
    ) {
        self.session = session
        self.keychain = keychain
        self.openAIProvider = OpenAICompatibleProvider()
        self.anthropicProvider = AnthropicProvider()
        self.geminiProvider = GeminiProvider()
        self.ollamaProvider = OllamaProvider()
    }

    public func fetchModels(config: AIProviderConfig) async throws -> [AIModelInfo] {
        let resolved = try resolveConfig(config)
        let provider = adapter(for: resolved.kind)
        return try await provider.fetchModels(config: resolved, session: session)
    }

    public func testConnection(config: AIProviderConfig) async throws -> String {
        let resolved = try resolveConfig(config)
        let provider = adapter(for: resolved.kind)
        return try await provider.testConnection(config: resolved, session: session)
    }

    public func streamChat(
        config: AIProviderConfig,
        messages: [AIMessage],
        tools: [MCPToolDefinition] = []
    ) -> AsyncThrowingStream<ProviderStreamEvent, Error> {
        let resolved: AIProviderConfig
        do {
            resolved = try resolveConfig(config)
        } catch {
            return AsyncThrowingStream { continuation in
                continuation.finish(throwing: error)
            }
        }
        let provider = adapter(for: resolved.kind)
        return provider.streamChat(
            config: resolved,
            messages: messages,
            tools: tools,
            session: session
        )
    }

    // MARK: - Resolution

    private func adapter(for kind: AIProviderKind) -> any AIProvider {
        switch kind {
        case .openAICompatible, .openAI, .lmStudio:
            return openAIProvider
        case .claude:
            return anthropicProvider
        case .gemini:
            return geminiProvider
        case .ollama:
            return ollamaProvider
        }
    }

    private func resolveConfig(_ input: AIProviderConfig) throws -> AIProviderConfig {
        let normalizedURL = try ProviderHelpers.normalizedBaseURL(
            from: input.baseURL,
            fallback: input.kind.defaultBaseURL
        )

        var resolvedKey = input.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        if resolvedKey == nil || resolvedKey?.isEmpty == true {
            if let stored = try? keychain.read(for: .aiProviderAPIKey(providerID: input.kind.rawValue)) {
                let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    resolvedKey = trimmed
                }
            }
        }

        let isLocal = ProviderHelpers.isLocalEndpoint(baseURL: normalizedURL, kind: input.kind)
        if !isLocal, (resolvedKey == nil || resolvedKey?.isEmpty == true) {
            throw ScreenMindError.aiConfigurationMissing(
                "未配置 \(input.kind.displayName) 的 API Key，请前往「偏好设置 → 大模型」填写并保存至钥匙串。"
            )
        }

        var copy = input
        copy.baseURL = normalizedURL
        copy.apiKey = (resolvedKey?.isEmpty == false) ? resolvedKey : nil
        return copy
    }
}
