import Foundation
import Security

public enum SecretKey: Sendable, Hashable {
    case aiProviderAPIKey(providerID: String)
    case searchAPIKey(backendID: String)
    case voiceAPIKey
    case mcpToken(serverName: String)
    case mcpEnvSecret(serverName: String, keyName: String)

    public var accountName: String {
        switch self {
        case let .aiProviderAPIKey(providerID): "ai.provider.\(providerID)"
        case let .searchAPIKey(backendID): "search.backend.\(backendID)"
        case .voiceAPIKey: "voice.transcription.apiKey"
        case let .mcpToken(serverName): "mcp.server.\(serverName)"
        case let .mcpEnvSecret(serverName, keyName): "mcp.server.\(serverName).env.\(keyName)"
        }
    }
}

public enum KeychainError: Error, LocalizedError, Sendable {
    case encodingFailed
    case unexpectedStatus(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .encodingFailed:
            "密钥字符串编码失败。"
        case let .unexpectedStatus(status):
            "macOS 钥匙串操作失败（OSStatus: \(status)）。"
        }
    }
}

/// Deep module wrapping macOS Security.framework Keychain APIs.
/// All ScreenMind secrets (API keys, search keys, MCP tokens) live exclusively here.
public struct KeychainStore: Sendable {
    public let service: String

    public init(service: String = AppConstants.keychainService) {
        self.service = service
    }

    public func save(_ secret: String, for key: SecretKey) throws {
        guard let data = secret.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.accountName
        ]

        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributesToUpdate as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }

        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainError.unexpectedStatus(addStatus)
            }
            return
        }

        throw KeychainError.unexpectedStatus(updateStatus)
    }

    public func read(for key: SecretKey) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.accountName,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
        guard let data = item as? Data, let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        return value
    }

    public func delete(for key: SecretKey) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.accountName
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    public func hasSecret(for key: SecretKey) -> Bool {
        (try? read(for: key)).map { !$0.isEmpty } ?? false
    }
}
