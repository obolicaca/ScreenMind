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

    /// Imports Claude Desktop / Cursor standard `{"mcpServers": { ... }}` (or VS Code `{"servers": { ... }}`) JSON.
    /// Automatically strips secret env vars and headers into `KeychainStore` under `.mcpEnvSecret(serverName:keyName:)`,
    /// keeping only key names in `secretEnvKeys`/`secretHeaderKeys` and NEVER writing secret values to `mcp-servers.json`.
    public func importStandardMCPJSON(
        data: Data,
        keychain: KeychainStore,
        persist: Bool = true
    ) throws -> [MCPServerConfig] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScreenMindError.mcpConnectionFailed("mcp.json 格式无效：顶层必须是 JSON 对象。")
        }

        let serversDict = (root["mcpServers"] as? [String: Any])
            ?? (root["servers"] as? [String: Any])

        guard let serversDict else {
            throw ScreenMindError.mcpConnectionFailed("mcp.json 缺少 \"mcpServers\" 字段。")
        }

        let existing = (try? load()) ?? []
        let existingByName = Dictionary(existing.map { ($0.name, $0) }, uniquingKeysWith: { _, latest in latest })

        var imported: [MCPServerConfig] = []
        imported.reserveCapacity(serversDict.count)

        for serverName in serversDict.keys.sorted() {
            let trimmedName = serverName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty,
                  let entry = serversDict[serverName] as? [String: Any] else {
                continue
            }

            let command = (entry["command"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let urlString = (entry["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let typeHint = (entry["type"] as? String)?.lowercased()

            let transport: MCPTransportKind
            let commandOrURL: String
            if let command, !command.isEmpty, typeHint != "http" && typeHint != "sse" && typeHint != "streamable-http" {
                transport = .stdio
                commandOrURL = command
            } else if let urlString, !urlString.isEmpty {
                transport = .streamableHTTP
                commandOrURL = urlString
            } else if let command, !command.isEmpty {
                transport = .stdio
                commandOrURL = command
            } else {
                continue
            }

            let args = (entry["args"] as? [String]) ?? []

            var nonSecretEnv: [String: String] = [:]
            var secretEnvKeys: [String] = []
            if let rawEnv = entry["env"] as? [String: Any] {
                for envKey in rawEnv.keys.sorted() {
                    let value = stringValue(from: rawEnv[envKey])
                    if Self.isSecretKeyName(envKey) {
                        if !value.isEmpty {
                            try keychain.save(value, for: .mcpEnvSecret(serverName: trimmedName, keyName: envKey))
                        }
                        secretEnvKeys.append(envKey)
                    } else {
                        nonSecretEnv[envKey] = value
                    }
                }
            }

            var nonSecretHeaders: [String: String] = [:]
            var secretHeaderKeys: [String] = []
            if let rawHeaders = entry["headers"] as? [String: Any] {
                for headerKey in rawHeaders.keys.sorted() {
                    let value = stringValue(from: rawHeaders[headerKey])
                    if Self.isSecretKeyName(headerKey) {
                        if !value.isEmpty {
                            try keychain.save(value, for: .mcpEnvSecret(serverName: trimmedName, keyName: headerKey))
                        }
                        secretHeaderKeys.append(headerKey)
                    } else {
                        nonSecretHeaders[headerKey] = value
                    }
                }
            }

            let isEnabled: Bool
            if let disabled = entry["disabled"] as? Bool {
                isEnabled = !disabled
            } else if let enabled = entry["enabled"] as? Bool {
                isEnabled = enabled
            } else {
                isEnabled = existingByName[trimmedName]?.isEnabled ?? true
            }

            let requiresWriteConfirmation = (entry["requiresWriteConfirmation"] as? Bool)
                ?? existingByName[trimmedName]?.requiresWriteConfirmation
                ?? true

            let config = MCPServerConfig(
                id: existingByName[trimmedName]?.id ?? UUID(),
                name: trimmedName,
                transport: transport,
                commandOrURL: commandOrURL,
                args: args,
                nonSecretEnv: nonSecretEnv,
                secretEnvKeys: secretEnvKeys,
                headers: nonSecretHeaders,
                secretHeaderKeys: secretHeaderKeys,
                isEnabled: isEnabled,
                requiresWriteConfirmation: requiresWriteConfirmation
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
        return resolved
    }

    public func deleteSecrets(for config: MCPServerConfig, keychain: KeychainStore) {
        for key in config.secretEnvKeys {
            try? keychain.delete(for: .mcpEnvSecret(serverName: config.name, keyName: key))
        }
        for key in config.secretHeaderKeys {
            try? keychain.delete(for: .mcpEnvSecret(serverName: config.name, keyName: key))
        }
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
        let allKeys = Set(oldConfig.secretEnvKeys).union(oldConfig.secretHeaderKeys)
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
