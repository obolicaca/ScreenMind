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

    public func fetchModels(
        config: AIProviderConfig,
        allowInteractiveKeychainRead: Bool = true
    ) async throws -> [AIModelInfo] {
        let resolved = try resolveConfig(config, allowInteractiveKeychainRead: allowInteractiveKeychainRead)
        let provider = adapter(for: resolved.kind)
        do {
            return try await provider.fetchModels(config: resolved, session: session)
        } catch {
            let secretKey = SecretKey.aiProviderAPIKey(providerID: resolved.kind.rawValue)
            if (allowInteractiveKeychainRead || keychain.canReadSilently(for: secretKey)),
               let retriedConfig = retryLocalhostConfigWithKeychainIfUnauthorized(resolved: resolved, error: error) {
                return try await provider.fetchModels(config: retriedConfig, session: session)
            }
            throw error
        }
    }

    public func testConnection(config: AIProviderConfig) async throws -> String {
        let resolved = try resolveConfig(config, allowInteractiveKeychainRead: true)
        let provider = adapter(for: resolved.kind)
        do {
            return try await provider.testConnection(config: resolved, session: session)
        } catch {
            if let retriedConfig = retryLocalhostConfigWithKeychainIfUnauthorized(resolved: resolved, error: error) {
                return try await provider.testConnection(config: retriedConfig, session: session)
            }
            throw error
        }
    }

    public func streamChat(
        config: AIProviderConfig,
        messages: [AIMessage],
        tools: [MCPToolDefinition] = []
    ) -> AsyncThrowingStream<ProviderStreamEvent, Error> {
        let resolved: AIProviderConfig
        do {
            resolved = try resolveConfig(config, allowInteractiveKeychainRead: true)
        } catch {
            return AsyncThrowingStream { continuation in
                continuation.finish(throwing: error)
            }
        }
        let provider = adapter(for: resolved.kind)
        let isLocalWithoutKey = resolved.apiKey == nil
            && ProviderHelpers.isLocalEndpoint(baseURL: resolved.baseURL, kind: resolved.kind)
            && keychain.hasSecret(for: .aiProviderAPIKey(providerID: resolved.kind.rawValue))

        guard isLocalWithoutKey else {
            return provider.streamChat(
                config: resolved,
                messages: messages,
                tools: tools,
                session: session
            )
        }

        // Localhost endpoint with a stored Keychain item: attempt unauthenticated first to avoid
        // unsolicited Keychain ACL dialogs on local proxies (e.g. LocalProxy/Ollama/LM Studio);
        // only read Keychain and retry if the local server explicitly rejects with 401/403.
        return AsyncThrowingStream { continuation in
            let task = Task {
                var emittedAny = false
                do {
                    for try await event in provider.streamChat(
                        config: resolved,
                        messages: messages,
                        tools: tools,
                        session: session
                    ) {
                        emittedAny = true
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch {
                    if !emittedAny,
                       let retriedConfig = retryLocalhostConfigWithKeychainIfUnauthorized(resolved: resolved, error: error) {
                        do {
                            for try await event in provider.streamChat(
                                config: retriedConfig,
                                messages: messages,
                                tools: tools,
                                session: session
                            ) {
                                continuation.yield(event)
                            }
                            continuation.finish()
                        } catch {
                            continuation.finish(throwing: error)
                        }
                    } else {
                        continuation.finish(throwing: error)
                    }
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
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

    private func resolveConfig(
        _ input: AIProviderConfig,
        allowInteractiveKeychainRead: Bool
    ) throws -> AIProviderConfig {
        let normalizedURL = try ProviderHelpers.normalizedBaseURL(
            from: input.baseURL,
            fallback: input.kind.defaultBaseURL
        )
        let isLocal = ProviderHelpers.isLocalEndpoint(baseURL: normalizedURL, kind: input.kind)
        let secretKey = SecretKey.aiProviderAPIKey(providerID: input.kind.rawValue)

        var resolvedKey = input.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        if resolvedKey == nil || resolvedKey?.isEmpty == true {
            if let cached = keychain.readCachedOnly(for: secretKey) {
                let trimmed = cached.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    resolvedKey = trimmed
                }
            } else if !isLocal && (allowInteractiveKeychainRead || keychain.canReadSilently(for: secretKey)) {
                if let stored = try? keychain.read(for: secretKey) {
                    let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        resolvedKey = trimmed
                    }
                }
            }
        }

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

    private func retryLocalhostConfigWithKeychainIfUnauthorized(
        resolved: AIProviderConfig,
        error: Error
    ) -> AIProviderConfig? {
        guard resolved.apiKey == nil,
              ProviderHelpers.isLocalEndpoint(baseURL: resolved.baseURL, kind: resolved.kind),
              Self.isUnauthorizedError(error) else {
            return nil
        }
        let secretKey = SecretKey.aiProviderAPIKey(providerID: resolved.kind.rawValue)
        guard let stored = try? keychain.read(for: secretKey) else { return nil }
        let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var retry = resolved
        retry.apiKey = trimmed
        return retry
    }

    private static func isUnauthorizedError(_ error: Error) -> Bool {
        let desc = error.localizedDescription.lowercased()
        return desc.contains("401")
            || desc.contains("403")
            || desc.contains("unauthorized")
            || desc.contains("forbidden")
            || desc.contains("invalid api key")
            || desc.contains("authentication")
    }
}
