import Foundation
import ScreenMindCore
import ScreenMindStorage

/// Persists non-secret MCP server definitions to disk (`mcp-servers.json`),
/// imports standard Claude Desktop / Cursor `mcp.json` configurations,
/// and isolates secret environment variables / HTTP headers exclusively in macOS Keychain.
public struct MCPConfigStore: Sendable {
    private static let secretKeyMarkers: [String] = [
        "KEY",
        "TOKEN",
        "SECRET",
        "PASSWORD",
        "PASS",
        "AUTH",
        "CREDENTIAL",
        "COOKIE"
    ]

    public let fileURL: URL

    public init(fileURL: URL = StoragePaths.mcpConfigURL()) {
        self.fileURL = fileURL
    }

    public static func isSecretKeyName(_ key: String) -> Bool {
        let upper = key.uppercased()
        return secretKeyMarkers.contains { upper.contains($0) }
    }

    public func load() throws -> [MCPServerConfig] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        do {
            let data = try Data(contentsOf: fileURL)
            if data.isEmpty {
                return []
            }
            return try JSONDecoder().decode([MCPServerConfig].self, from: data)
        } catch {
            throw ScreenMindError.storageError("读取 MCP 配置文件失败：\(error.localizedDescription)")
        }
    }

    public func save(_ configs: [MCPServerConfig]) throws {
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(configs)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            throw ScreenMindError.storageError("保存 MCP 配置文件失败：\(error.localizedDescription)")
        }
    }

    /// Parses standard Claude Desktop / Cursor `{"mcpServers": {...}}`, VS Code `{"servers": {...}}`,
    /// OR a single-server JSON object (`{"name": "...", "url": "..."}` / `{"command": "..."}`)
    /// without mutating disk or Keychain, returning structured preview items for two-step UI confirmation.
    public func previewStandardMCPJSON(data: Data) throws -> [MCPImportPreviewItem] {
        let parsedEntries = try parseServerEntries(from: data)
        let existing = (try? load()) ?? []
        let existingNames = Set(existing.map(\.name))

        return parsedEntries.map { entry in
            let secretEnvCount = entry.rawEnv.keys.filter { Self.isSecretKeyName($0) }.count
            let secretHeaderCount = entry.rawHeaders.keys.filter { Self.isSecretKeyName($0) }.count
            return MCPImportPreviewItem(
                name: entry.name,
                transport: entry.transport,
                commandOrURL: entry.commandOrURL,
                args: entry.args,
                secretCount: secretEnvCount + secretHeaderCount,
                willOverwrite: existingNames.contains(entry.name),
                authMode: entry.authMode
            )
        }
    }

    private struct ParsedJSONServerEntry {
        let name: String
        let transport: MCPTransportKind
        let commandOrURL: String
        let args: [String]
        let rawEnv: [String: String]
        let rawHeaders: [String: String]
        let authMode: MCPAuthMode
        let explicitEnabled: Bool?
        let explicitRequiresWriteConfirmation: Bool?
    }

    private func parseServerEntries(from data: Data) throws -> [ParsedJSONServerEntry] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScreenMindError.mcpConnectionFailed("JSON 格式无效：顶层必须是 JSON 对象。")
        }

        let serversDict: [String: Any]
        if let wrapped = (root["mcpServers"] as? [String: Any]) ?? (root["servers"] as? [String: Any]) {
            serversDict = wrapped
        } else if root["url"] is String || root["command"] is String {
            let inferredName = (root["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let serverKey = (inferredName?.isEmpty == false ? inferredName! : "imported-mcp")
            serversDict = [serverKey: root]
        } else {
            throw ScreenMindError.mcpConnectionFailed("JSON 缺少 \"mcpServers\" 字段，或未包含有效的 url / command。")
        }

        var entries: [ParsedJSONServerEntry] = []
        entries.reserveCapacity(serversDict.count)

        for serverName in serversDict.keys.sorted() {
            let trimmedName = serverName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty,
                  let entry = serversDict[serverName] as? [String: Any] else {
                continue
            }

            let command = (entry["command"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let urlString = (entry["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let typeHint = ((entry["type"] as? String) ?? (entry["transport"] as? String))?.lowercased()

            let transport: MCPTransportKind
            let commandOrURL: String
            if let command, !command.isEmpty, typeHint != "http" && typeHint != "sse" && typeHint != "streamable-http" && typeHint != "streamablehttp" {
                transport = .stdio
                commandOrURL = command
            } else if let urlString, !urlString.isEmpty {
                let isSSE = typeHint == "sse"
                    || (typeHint == nil && (URL(string: urlString)?.path.lowercased().hasSuffix("/sse") == true))
                transport = isSSE ? .sse : .streamableHTTP
                commandOrURL = urlString
            } else if let command, !command.isEmpty {
                transport = .stdio
                commandOrURL = command
            } else {
                continue
            }

            let args = (entry["args"] as? [String]) ?? []

            var rawEnv: [String: String] = [:]
            if let dict = entry["env"] as? [String: Any] {
                for key in dict.keys.sorted() {
                    rawEnv[key] = stringValue(from: dict[key])
                }
            }

            var rawHeaders: [String: String] = [:]
            if let dict = entry["headers"] as? [String: Any] {
                for key in dict.keys.sorted() {
                    rawHeaders[key] = stringValue(from: dict[key])
                }
            }

            let explicitAuth = (entry["authMode"] as? String)?.lowercased()
            let authMode: MCPAuthMode
            if explicitAuth == "oauth" {
                authMode = .oauth
            } else if explicitAuth == "bearer" || explicitAuth == "bearer_token"
                || rawHeaders.keys.contains(where: { $0.caseInsensitiveCompare("Authorization") == .orderedSame }) {
                authMode = .bearerToken
            } else {
                authMode = .none
            }

            let explicitEnabled: Bool?
            if let disabled = entry["disabled"] as? Bool {
                explicitEnabled = !disabled
            } else if let enabled = entry["enabled"] as? Bool {
                explicitEnabled = enabled
            } else {
                explicitEnabled = nil
            }

            entries.append(ParsedJSONServerEntry(
                name: trimmedName,
                transport: transport,
                commandOrURL: commandOrURL,
                args: args,
                rawEnv: rawEnv,
                rawHeaders: rawHeaders,
                authMode: authMode,
                explicitEnabled: explicitEnabled,
                explicitRequiresWriteConfirmation: entry["requiresWriteConfirmation"] as? Bool
            ))
        }

        guard !entries.isEmpty else {
            throw ScreenMindError.mcpConnectionFailed("未解析到任何有效的 MCP 服务器配置。")
        }
        return entries
    }

    /// Imports Claude Desktop / Cursor standard `{"mcpServers": { ... }}` (or VS Code `{"servers": { ... }}` / single-server JSON).
    /// Automatically strips secret env vars and headers into `KeychainStore` under `.mcpEnvSecret(serverName:keyName:)`,
    /// keeping only key names in `secretEnvKeys`/`secretHeaderKeys` and NEVER writing secret values to `mcp-servers.json`.
    public func importStandardMCPJSON(
        data: Data,
        keychain: KeychainStore,
        persist: Bool = true
    ) throws -> [MCPServerConfig] {
        let parsedEntries = try parseServerEntries(from: data)
        let existing = (try? load()) ?? []
        let existingByName = Dictionary(existing.map { ($0.name, $0) }, uniquingKeysWith: { _, latest in latest })

        var imported: [MCPServerConfig] = []
        imported.reserveCapacity(parsedEntries.count)

        for entry in parsedEntries {
            var nonSecretEnv: [String: String] = [:]
            var secretEnvKeys: [String] = []
            for envKey in entry.rawEnv.keys.sorted() {
                let value = entry.rawEnv[envKey] ?? ""
                if Self.isSecretKeyName(envKey) {
                    if !value.isEmpty {
                        try keychain.save(value, for: .mcpEnvSecret(serverName: entry.name, keyName: envKey))
                    }
                    secretEnvKeys.append(envKey)
                } else {
                    nonSecretEnv[envKey] = value
                }
            }

            var nonSecretHeaders: [String: String] = [:]
            var secretHeaderKeys: [String] = []
            for headerKey in entry.rawHeaders.keys.sorted() {
                let value = entry.rawHeaders[headerKey] ?? ""
                if Self.isSecretKeyName(headerKey) {
                    if !value.isEmpty {
                        try keychain.save(value, for: .mcpEnvSecret(serverName: entry.name, keyName: headerKey))
                    }
                    secretHeaderKeys.append(headerKey)
                } else {
                    nonSecretHeaders[headerKey] = value
                }
            }

            let prev = existingByName[entry.name]
            let config = MCPServerConfig(
                id: prev?.id ?? UUID(),
                name: entry.name,
                transport: entry.transport,
                commandOrURL: entry.commandOrURL,
                args: entry.args,
                nonSecretEnv: nonSecretEnv,
                secretEnvKeys: secretEnvKeys,
                headers: nonSecretHeaders,
                secretHeaderKeys: secretHeaderKeys,
                authMode: entry.authMode,
                isEnabled: entry.explicitEnabled ?? prev?.isEnabled ?? true,
                requiresWriteConfirmation: entry.explicitRequiresWriteConfirmation ?? prev?.requiresWriteConfirmation ?? true,
                lastVerifiedAt: prev?.lastVerifiedAt,
                cachedTools: prev?.cachedTools ?? [],
                disabledToolNames: prev?.disabledToolNames ?? []
            )
            imported.append(config)
        }

        if persist {
            var merged = existing
            for config in imported {
                if let idx = merged.firstIndex(where: { $0.name == config.name }) {
                    merged[idx] = config
                } else {
                    merged.append(config)
                }
            }
            try save(merged)
        }

        return imported
    }

    public func resolveRuntimeEnv(
        for config: MCPServerConfig,
        keychain: KeychainStore
    ) -> [String: String] {
        var resolved = config.nonSecretEnv
        for key in config.secretEnvKeys {
            if let secret = try? keychain.read(for: .mcpEnvSecret(serverName: config.name, keyName: key)),
               !secret.isEmpty {
                resolved[key] = secret
            }
        }
        return resolved
    }

    public func resolveRuntimeHeaders(
        for config: MCPServerConfig,
        keychain: KeychainStore
    ) -> [String: String] {
        var resolved = config.headers
        for key in config.secretHeaderKeys {
            if let secret = try? keychain.read(for: .mcpEnvSecret(serverName: config.name, keyName: key)),
               !secret.isEmpty {
                resolved[key] = secret
            } else if key.caseInsensitiveCompare("Authorization") == .orderedSame,
                      let token = try? keychain.read(for: .mcpToken(serverName: config.name)),
                      !token.isEmpty {
                resolved[key] = token.lowercased().hasPrefix("bearer ") ? token : "Bearer \(token)"
            }
        }
        let hasAuthHeader = resolved.keys.contains { $0.caseInsensitiveCompare("Authorization") == .orderedSame }
        if !hasAuthHeader,
           (config.authMode == .bearerToken || config.authMode == .oauth),
           let token = try? keychain.read(for: .mcpToken(serverName: config.name)),
           !token.isEmpty {
            resolved["Authorization"] = token.lowercased().hasPrefix("bearer ") ? token : "Bearer \(token)"
        }
        return resolved
    }

    public func deleteSecrets(for config: MCPServerConfig, keychain: KeychainStore) {
        for key in config.secretEnvKeys {
            try? keychain.delete(for: .mcpEnvSecret(serverName: config.name, keyName: key))
        }
        for key in config.secretHeaderKeys {
            try? keychain.delete(for: .mcpEnvSecret(serverName: config.name, keyName: key))
        }
        try? keychain.delete(for: .mcpEnvSecret(serverName: config.name, keyName: MCPOAuthManager.oauthBundleKeyName))
        try? keychain.delete(for: .mcpToken(serverName: config.name))
    }

    /// Copies all Keychain secrets associated with `oldConfig.name` to `newServerName`.
    /// Set `deleteOldSecrets: false` when the caller wants to defer old-key removal until config persistence succeeds.
    public func migrateSecrets(
        from oldConfig: MCPServerConfig,
        to newServerName: String,
        keychain: KeychainStore,
        deleteOldSecrets: Bool = true
    ) throws {
        guard oldConfig.name != newServerName else { return }
        var allKeys = Set(oldConfig.secretEnvKeys).union(oldConfig.secretHeaderKeys)
        allKeys.insert(MCPOAuthManager.oauthBundleKeyName)
        for key in allKeys {
            if let existing = try? keychain.read(for: .mcpEnvSecret(serverName: oldConfig.name, keyName: key)),
               !existing.isEmpty {
                try keychain.save(existing, for: .mcpEnvSecret(serverName: newServerName, keyName: key))
            }
        }
        if let token = try? keychain.read(for: .mcpToken(serverName: oldConfig.name)),
           !token.isEmpty {
            try keychain.save(token, for: .mcpToken(serverName: newServerName))
        }
        if deleteOldSecrets {
            deleteSecrets(for: oldConfig, keychain: keychain)
        }
    }

    private func stringValue(from raw: Any?) -> String {
        if let str = raw as? String {
            return str
        }
        if let num = raw as? NSNumber {
            return num.stringValue
        }
        return ""
    }
}
