import Foundation
import ScreenMindCore
import ScreenMindStorage

public protocol MCPClientManaging: Sendable {
    func loadConfigs() async throws -> [MCPServerConfig]
    func saveConfigs(_ configs: [MCPServerConfig]) async throws
    func importMCPJSON(data: Data) async throws -> [MCPServerConfig]
    func connect(serverName: String) async throws -> [MCPToolDefinition]
    func disconnect(serverName: String) async
    func connectionState(for serverName: String) async -> MCPServerConnectionState
    func allConnectionStates() async -> [String: MCPServerConnectionState]
    func discoveredTools(for serverName: String) async -> [MCPToolDefinition]
    func enabledTools(forServerNames names: [String]) async -> [MCPToolDefinition]
    func allConnectedTools() async -> [MCPToolDefinition]
    func callTool(serverName: String, toolName: String, argumentsJSON: String) async throws -> MCPToolCallResult
    func shutdownAll() async
}

/// Actor managing configured MCP servers, connection lifecycle, cached tool registry,
/// Keychain-backed runtime secret injection, and graceful teardown of all active transports.
public actor MCPClientManager: MCPClientManaging {
    public typealias TransportFactory = @Sendable (
        _ config: MCPServerConfig,
        _ runtimeEnv: [String: String],
        _ runtimeHeaders: [String: String]
    ) throws -> any MCPTransport

    public let configStore: MCPConfigStore
    public let keychain: KeychainStore
    public let oauthManager: MCPOAuthManager
    private let session: URLSession
    private let transportFactory: TransportFactory

    private var configs: [MCPServerConfig] = []
    private var hasLoadedConfigs = false
    private var activeTransports: [String: any MCPTransport] = [:]
    private var states: [String: MCPServerConnectionState] = [:]
    private var toolsByServer: [String: [MCPToolDefinition]] = [:]
    private var connectionGeneration: [String: UInt64] = [:]

    public init(
        configStore: MCPConfigStore = MCPConfigStore(),
        keychain: KeychainStore = KeychainStore(),
        session: URLSession = .shared,
        transportFactory: TransportFactory? = nil
    ) {
        self.configStore = configStore
        self.keychain = keychain
        self.oauthManager = MCPOAuthManager(session: session, keychain: keychain)
        self.session = session
        if let transportFactory {
            self.transportFactory = transportFactory
        } else {
            self.transportFactory = { config, runtimeEnv, runtimeHeaders in
                switch config.transport {
                case .stdio:
                    return StdioMCPTransport(
                        serverName: config.name,
                        command: config.commandOrURL,
                        args: config.args,
                        environment: runtimeEnv
                    )
                case .streamableHTTP:
                    let trimmed = config.commandOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let url = URL(string: trimmed),
                          let scheme = url.scheme?.lowercased(),
                          scheme == "http" || scheme == "https" else {
                        throw ScreenMindError.mcpConnectionFailed("无效的 MCP HTTP 服务地址：\(config.commandOrURL)")
                    }
                    return StreamableHTTPMCPTransport(
                        serverName: config.name,
                        endpointURL: url,
                        headers: runtimeHeaders,
                        session: session
                    )
                case .sse:
                    let trimmed = config.commandOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let url = URL(string: trimmed),
                          let scheme = url.scheme?.lowercased(),
                          scheme == "http" || scheme == "https" else {
                        throw ScreenMindError.mcpConnectionFailed("无效的 MCP SSE 服务地址：\(config.commandOrURL)")
                    }
                    return SSEMCPTransport(
                        serverName: config.name,
                        sseURL: url,
                        headers: runtimeHeaders,
                        session: session
                    )
                }
            }
        }
    }

    // MARK: - Config Persistence

    public func loadConfigs() async throws -> [MCPServerConfig] {
        let loaded = try configStore.load()
        configs = loaded
        hasLoadedConfigs = true
        for config in loaded where states[config.name] == nil {
            states[config.name] = .disconnected
        }
        return loaded
    }

    public func saveConfigs(_ updated: [MCPServerConfig]) async throws {
        try configStore.save(updated)
        let validNames = Set(updated.map(\.name))
        for existingName in Array(activeTransports.keys) where !validNames.contains(existingName) {
            await disconnect(serverName: existingName)
        }
        configs = updated
        hasLoadedConfigs = true
        for config in updated where states[config.name] == nil {
            states[config.name] = .disconnected
        }
    }

    public func previewImportMCPJSON(data: Data) async throws -> [MCPImportPreviewItem] {
        try configStore.previewStandardMCPJSON(data: data)
    }

    public func importMCPJSON(data: Data) async throws -> [MCPServerConfig] {
        let imported = try configStore.importStandardMCPJSON(data: data, keychain: keychain, persist: true)
        configs = try configStore.load()
        hasLoadedConfigs = true
        for config in configs where states[config.name] == nil {
            states[config.name] = .disconnected
        }
        return imported
    }

    public func upsertServer(
        _ config: MCPServerConfig,
        secretEnvValues: [String: String] = [:],
        secretHeaderValues: [String: String] = [:]
    ) async throws {
        var sanitized = config

        var secretEnvKeys = Set(sanitized.secretEnvKeys)
        for (key, value) in secretEnvValues {
            if !value.isEmpty {
                try keychain.save(value, for: .mcpEnvSecret(serverName: sanitized.name, keyName: key))
            }
            secretEnvKeys.insert(key)
            sanitized.nonSecretEnv.removeValue(forKey: key)
        }
        for (key, value) in sanitized.nonSecretEnv where MCPConfigStore.isSecretKeyName(key) {
            if !value.isEmpty {
                try keychain.save(value, for: .mcpEnvSecret(serverName: sanitized.name, keyName: key))
            }
            secretEnvKeys.insert(key)
            sanitized.nonSecretEnv.removeValue(forKey: key)
        }
        sanitized.secretEnvKeys = secretEnvKeys.sorted()

        var secretHeaderKeys = Set(sanitized.secretHeaderKeys)
        for (key, value) in secretHeaderValues {
            if !value.isEmpty {
                try keychain.save(value, for: .mcpEnvSecret(serverName: sanitized.name, keyName: key))
            }
            secretHeaderKeys.insert(key)
            sanitized.headers.removeValue(forKey: key)
        }
        for (key, value) in sanitized.headers where MCPConfigStore.isSecretKeyName(key) {
            if !value.isEmpty {
                try keychain.save(value, for: .mcpEnvSecret(serverName: sanitized.name, keyName: key))
            }
            secretHeaderKeys.insert(key)
            sanitized.headers.removeValue(forKey: key)
        }
        sanitized.secretHeaderKeys = secretHeaderKeys.sorted()

        try await ensureConfigsLoaded()
        let previousConfig = configs.first(where: { $0.id == sanitized.id || $0.name == sanitized.name })
        let connectionConfigChanged: Bool = {
            guard let prev = previousConfig else { return false }
            return prev.transport != sanitized.transport
                || prev.commandOrURL != sanitized.commandOrURL
                || prev.args != sanitized.args
                || prev.nonSecretEnv != sanitized.nonSecretEnv
                || prev.headers != sanitized.headers
                || !secretEnvValues.isEmpty
                || !secretHeaderValues.isEmpty
                || !sanitized.isEnabled
        }()

        if connectionConfigChanged {
            await disconnect(serverName: sanitized.name)
            if let prev = previousConfig, prev.name != sanitized.name {
                await disconnect(serverName: prev.name)
            }
        }

        var updated = configs
        if let idx = updated.firstIndex(where: { $0.id == sanitized.id || $0.name == sanitized.name }) {
            updated[idx] = sanitized
        } else {
            updated.append(sanitized)
        }
        try await saveConfigs(updated)
    }

    /// Renames an existing MCP server while migrating all Keychain secrets and cleaning up old transports cleanly.
    /// Old Keychain entries are only removed AFTER the renamed config is successfully persisted.
    public func renameServer(
        from oldName: String,
        to config: MCPServerConfig,
        secretEnvValues: [String: String] = [:],
        secretHeaderValues: [String: String] = [:]
    ) async throws {
        guard oldName != config.name else {
            try await upsertServer(config, secretEnvValues: secretEnvValues, secretHeaderValues: secretHeaderValues)
            return
        }
        await disconnect(serverName: oldName)
        await disconnect(serverName: config.name)
        try await ensureConfigsLoaded()
        let existingOld = configs.first(where: { $0.name == oldName })
        if let existingOld {
            try configStore.migrateSecrets(
                from: existingOld,
                to: config.name,
                keychain: keychain,
                deleteOldSecrets: false
            )
        }
        let previousConfigs = configs
        configs.removeAll { $0.name == oldName }
        do {
            try await upsertServer(config, secretEnvValues: secretEnvValues, secretHeaderValues: secretHeaderValues)
        } catch {
            configs = previousConfigs
            throw error
        }
        states.removeValue(forKey: oldName)
        toolsByServer.removeValue(forKey: oldName)
        connectionGeneration.removeValue(forKey: oldName)
        if let existingOld {
            configStore.deleteSecrets(for: existingOld, keychain: keychain)
        }
    }

    public func removeServer(named serverName: String) async throws {
        await disconnect(serverName: serverName)
        try await ensureConfigsLoaded()
        if let existing = configs.first(where: { $0.name == serverName }) {
            configStore.deleteSecrets(for: existing, keychain: keychain)
        }
        let remaining = configs.filter { $0.name != serverName }
        states.removeValue(forKey: serverName)
        toolsByServer.removeValue(forKey: serverName)
        connectionGeneration.removeValue(forKey: serverName)
        try await saveConfigs(remaining)
    }

    // MARK: - Connection Lifecycle

    public func connect(serverName: String) async throws -> [MCPToolDefinition] {
        try await ensureConfigsLoaded()
        guard let config = configs.first(where: { $0.name == serverName }) else {
            throw ScreenMindError.mcpConnectionFailed("未找到名为「\(serverName)」的 MCP 服务配置。")
        }

        let connectGen = (connectionGeneration[serverName] ?? 0) &+ 1
        connectionGeneration[serverName] = connectGen

        if let existing = activeTransports.removeValue(forKey: serverName) {
            await existing.disconnect()
        }
        guard connectionGeneration[serverName] == connectGen else {
            throw CancellationError()
        }

        states[serverName] = .connecting
        toolsByServer[serverName] = []

        let runtimeEnv = configStore.resolveRuntimeEnv(for: config, keychain: keychain)
        var runtimeHeaders = configStore.resolveRuntimeHeaders(for: config, keychain: keychain)

        // Silently refresh expired OAuth access tokens before connecting HTTP / SSE servers
        if config.transport != .stdio,
           (config.authMode == .oauth || !runtimeHeaders.keys.contains(where: { $0.caseInsensitiveCompare("Authorization") == .orderedSame })),
           let oauthToken = await oauthManager.validAccessToken(for: serverName),
           !oauthToken.isEmpty {
            runtimeHeaders["Authorization"] = oauthToken.lowercased().hasPrefix("bearer ") ? oauthToken : "Bearer \(oauthToken)"
        }

        let transport: any MCPTransport
        do {
            transport = try transportFactory(config, runtimeEnv, runtimeHeaders)
        } catch {
            if connectionGeneration[serverName] == connectGen {
                states[serverName] = .failed(error.localizedDescription)
            }
            throw error
        }

        do {
            try await transport.connect()
            guard connectionGeneration[serverName] == connectGen, !Task.isCancelled else {
                await transport.disconnect()
                throw CancellationError()
            }
            let tools = try await transport.listTools()
            guard connectionGeneration[serverName] == connectGen, !Task.isCancelled else {
                await transport.disconnect()
                throw CancellationError()
            }
            activeTransports[serverName] = transport
            toolsByServer[serverName] = tools
            states[serverName] = .connected(toolCount: tools.count)

            // Persist lastVerifiedAt & cached tool summary so restarts show tools immediately
            if let idx = configs.firstIndex(where: { $0.name == serverName }) {
                configs[idx].lastVerifiedAt = Date()
                configs[idx].cachedTools = tools
                try? configStore.save(configs)
            }
            return tools
        } catch {
            await transport.disconnect()
            if connectionGeneration[serverName] == connectGen {
                if error is CancellationError {
                    states[serverName] = .disconnected
                } else if MCPErrorDiagnostics.isAuthRequiredError(error) {
                    states[serverName] = .authRequired(error.localizedDescription)
                } else {
                    states[serverName] = .failed(error.localizedDescription)
                }
                toolsByServer.removeValue(forKey: serverName)
            }
            throw error
        }
    }

    /// Launches browser-based OAuth 2.1 + PKCE sign-in for a remote MCP server, stores tokens in Keychain,
    /// and automatically reconnects to refresh its tool manifest.
    @discardableResult
    public func authenticateServerInBrowser(
        serverName: String,
        openURL: @Sendable (URL) async -> Void
    ) async throws -> [MCPToolDefinition] {
        try await ensureConfigsLoaded()
        guard let idx = configs.firstIndex(where: { $0.name == serverName }) else {
            throw ScreenMindError.mcpConnectionFailed("未找到名为「\(serverName)」的 MCP 服务配置。")
        }
        let config = configs[idx]
        guard config.transport != .stdio,
              let endpointURL = URL(string: config.commandOrURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw ScreenMindError.mcpConnectionFailed("仅远程 HTTP / SSE MCP 服务支持浏览器 OAuth 身份验证。")
        }

        states[serverName] = .authenticating
        do {
            _ = try await oauthManager.authenticateInBrowser(
                serverName: serverName,
                endpointURL: endpointURL,
                openURL: openURL
            )
            configs[idx].authMode = .oauth
            configs[idx].isEnabled = true
            try? configStore.save(configs)
            return try await connect(serverName: serverName)
        } catch is CancellationError {
            states[serverName] = .authRequired("已取消浏览器身份验证。")
            throw CancellationError()
        } catch {
            states[serverName] = .authRequired(error.localizedDescription)
            throw error
        }
    }

    public func cancelBrowserAuthentication(serverName: String) async {
        await oauthManager.cancelAuthentication(for: serverName)
        if case .authenticating = states[serverName] {
            states[serverName] = .authRequired("已取消浏览器身份验证。")
        }
    }

    public func setToolEnabled(serverName: String, toolName: String, enabled: Bool) async throws {
        try await ensureConfigsLoaded()
        guard let idx = configs.firstIndex(where: { $0.name == serverName }) else { return }
        var disabled = Set(configs[idx].disabledToolNames)
        if enabled {
            disabled.remove(toolName)
        } else {
            disabled.insert(toolName)
        }
        configs[idx].disabledToolNames = disabled.sorted()
        try configStore.save(configs)
    }

    public func connectAllEnabled() async {
        _ = try? await ensureConfigsLoaded()
        for config in configs where config.isEnabled {
            _ = try? await connect(serverName: config.name)
        }
    }

    public func disconnect(serverName: String) async {
        connectionGeneration[serverName] = (connectionGeneration[serverName] ?? 0) &+ 1
        if let transport = activeTransports.removeValue(forKey: serverName) {
            await transport.disconnect()
        }
        toolsByServer.removeValue(forKey: serverName)
        states[serverName] = .disconnected
    }

    public func connectionState(for serverName: String) async -> MCPServerConnectionState {
        states[serverName] ?? .disconnected
    }

    public func allConnectionStates() async -> [String: MCPServerConnectionState] {
        states
    }

    public func discoveredTools(for serverName: String) async -> [MCPToolDefinition] {
        toolsByServer[serverName] ?? []
    }

    public func enabledTools(forServerNames names: [String]) async -> [MCPToolDefinition] {
        guard !names.isEmpty else { return [] }
        let disabledByServer: [String: Set<String>] = Dictionary(
            uniqueKeysWithValues: configs.map { ($0.name, Set($0.disabledToolNames)) }
        )
        var result: [MCPToolDefinition] = []
        var seen: Set<String> = []
        for serverName in names {
            guard let serverTools = toolsByServer[serverName] else { continue }
            let disabled = disabledByServer[serverName] ?? []
            for tool in serverTools where !disabled.contains(tool.toolName) && seen.insert(tool.id).inserted {
                result.append(tool)
            }
        }
        return result
    }

    public func allConnectedTools() async -> [MCPToolDefinition] {
        var result: [MCPToolDefinition] = []
        for serverName in activeTransports.keys.sorted() {
            if let tools = toolsByServer[serverName] {
                result.append(contentsOf: tools)
            }
        }
        return result
    }

    public func callTool(
        serverName: String,
        toolName: String,
        argumentsJSON: String
    ) async throws -> MCPToolCallResult {
        if let transport = activeTransports[serverName] {
            return try await transport.callTool(name: toolName, argumentsJSON: argumentsJSON)
        }

        try await ensureConfigsLoaded()
        if let config = configs.first(where: { $0.name == serverName && $0.isEnabled }) {
            _ = try await connect(serverName: config.name)
            if let transport = activeTransports[serverName] {
                return try await transport.callTool(name: toolName, argumentsJSON: argumentsJSON)
            }
        }

        throw ScreenMindError.mcpConnectionFailed("MCP 服务「\(serverName)」尚未连接。")
    }

    public func shutdownAll() async {
        let allKnownNames = Set(connectionGeneration.keys).union(states.keys).union(activeTransports.keys)
        for name in allKnownNames {
            connectionGeneration[name] = (connectionGeneration[name] ?? 0) &+ 1
            states[name] = .disconnected
        }
        let transports = activeTransports
        activeTransports.removeAll()
        toolsByServer.removeAll()
        for (_, transport) in transports {
            await transport.disconnect()
        }
    }

    private func ensureConfigsLoaded() async throws {
        if !hasLoadedConfigs {
            _ = try await loadConfigs()
        }
    }
}
