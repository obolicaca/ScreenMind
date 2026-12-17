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

/// Process-local in-memory secret cache preventing repeated Login Keychain IPC queries
/// across tab switches or back-to-back AI requests. Secrets are never persisted outside Keychain.
private final class KeychainSessionCache: @unchecked Sendable {
    static let shared = KeychainSessionCache()

    private let lock = NSLock()
    private var values: [String: String] = [:]

    func get(_ cacheKey: String) -> String? {
        lock.withLock { values[cacheKey] }
    }

    func set(_ value: String, for cacheKey: String) {
        lock.withLock { values[cacheKey] = value }
    }

    func remove(_ cacheKey: String) {
        lock.withLock { _ = values.removeValue(forKey: cacheKey) }
    }

    func removeAll(servicePrefix: String) {
        lock.withLock {
            values = values.filter { !$0.key.hasPrefix(servicePrefix) }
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

    private func cacheKey(for key: SecretKey) -> String {
        "\(service)\u{0000}\(key.accountName)"
    }

    private static let aclMigratedComment = "screenmind.signed.v2"

    /// Saves a secret by replacing the Keychain entry (`SecItemDelete` + `SecItemAdd`) so any stale
    /// ACL from an older ad-hoc build is cleanly refreshed to the current stably signed app identity.
    public func save(_ secret: String, for key: SecretKey) throws {
        guard let data = secret.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.accountName
        ]

        let deleteStatus = SecItemDelete(baseQuery as CFDictionary)
        guard deleteStatus == errSecSuccess || deleteStatus == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(deleteStatus)
        }

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        addQuery[kSecAttrComment as String] = Self.aclMigratedComment
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw KeychainError.unexpectedStatus(addStatus)
        }

        KeychainSessionCache.shared.set(secret, for: cacheKey(for: key))
    }

    /// Returns a secret only if it is already loaded in the current process RAM cache.
    /// Never invokes Security.framework and never triggers a macOS Keychain password dialog.
    public func readCachedOnly(for key: SecretKey) -> String? {
        KeychainSessionCache.shared.get(cacheKey(for: key))
    }

    public func read(for key: SecretKey) throws -> String? {
        let keyID = cacheKey(for: key)
        if let cached = KeychainSessionCache.shared.get(keyID) {
            return cached
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.accountName,
            kSecReturnData as String: true,
            kSecReturnAttributes as String: true,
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
        let dict = item as? [String: Any]
        guard let data = (dict?[kSecValueData as String] as? Data) ?? (item as? Data),
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }

        KeychainSessionCache.shared.set(value, for: keyID)

        // If this entry was created by a legacy ad-hoc build (missing our v2 comment marker)
        // and we are now running inside the stably-signed ScreenMind.app bundle, silently
        // replace the entry once under the current stable signing identity so future rebuilds
        // and restarts never re-trigger macOS Login Keychain password dialogs.
        let existingComment = dict?[kSecAttrComment as String] as? String
        if existingComment != Self.aclMigratedComment,
           Bundle.main.bundleIdentifier == AppConstants.bundleIdentifier {
            try? save(value, for: key)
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
        KeychainSessionCache.shared.remove(cacheKey(for: key))
    }

    /// Checks whether a secret entry exists using a metadata-only query (`kSecReturnAttributes`),
    /// which never triggers macOS Login Keychain password prompts.
    public func hasSecret(for key: SecretKey) -> Bool {
        if let cached = KeychainSessionCache.shared.get(cacheKey(for: key)) {
            return !cached.isEmpty
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.accountName,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        return status == errSecSuccess && item != nil
    }

    /// Returns `true` when reading `key` is safe to perform in background UX (e.g. silent model-list
    /// refresh on window open) without triggering a legacy ad-hoc Keychain password prompt:
    /// - already cached in RAM, OR
    /// - no entry exists in Keychain, OR
    /// - entry carries our `v2` stable-signing migration marker (`kSecAttrComment`).
    /// Uses a metadata-only query (`kSecReturnAttributes`) and never triggers a Keychain prompt itself.
    public func canReadSilently(for key: SecretKey) -> Bool {
        if KeychainSessionCache.shared.get(cacheKey(for: key)) != nil {
            return true
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.accountName,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return true
        }
        guard status == errSecSuccess, let dict = item as? [String: Any] else {
            return false
        }
        let comment = dict[kSecAttrComment as String] as? String
        return comment == Self.aclMigratedComment
    }

    /// Clears only this `KeychainStore.service`'s in-memory session cache (leaves Keychain intact).
    public func clearSessionCache() {
        KeychainSessionCache.shared.removeAll(servicePrefix: "\(service)\u{0000}")
    }
}
