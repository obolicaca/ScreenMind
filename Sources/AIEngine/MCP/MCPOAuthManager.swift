import CryptoKit
import Foundation
import Network
import ScreenMindCore

/// OAuth 2.1 token bundle persisted exclusively in macOS Keychain for an MCP server.
public struct MCPOAuthTokenBundle: Equatable, Codable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresAt: Date?
    public let tokenEndpoint: String
    public let clientID: String
    public let scope: String?

    public init(
        accessToken: String,
        refreshToken: String? = nil,
        expiresAt: Date? = nil,
        tokenEndpoint: String,
        clientID: String,
        scope: String? = nil
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.tokenEndpoint = tokenEndpoint
        self.clientID = clientID
        self.scope = scope
    }

    public func isExpiredOrNearExpiry(leewaySeconds: TimeInterval = 60, now: Date = Date()) -> Bool {
        guard let expiresAt else { return false }
        return now.addingTimeInterval(leewaySeconds) >= expiresAt
    }
}

public struct MCPOAuthServerMetadata: Equatable, Codable, Sendable {
    public let issuer: String?
    public let authorizationEndpoint: String
    public let tokenEndpoint: String
    public let registrationEndpoint: String?

    enum CodingKeys: String, CodingKey {
        case issuer
        case authorizationEndpoint = "authorization_endpoint"
        case tokenEndpoint = "token_endpoint"
        case registrationEndpoint = "registration_endpoint"
    }

    public init(
        issuer: String? = nil,
        authorizationEndpoint: String,
        tokenEndpoint: String,
        registrationEndpoint: String? = nil
    ) {
        self.issuer = issuer
        self.authorizationEndpoint = authorizationEndpoint
        self.tokenEndpoint = tokenEndpoint
        self.registrationEndpoint = registrationEndpoint
    }
}

public struct MCPOAuthPKCEPair: Equatable, Sendable {
    public let codeVerifier: String
    public let codeChallenge: String
    public let state: String

    public static func generate() -> MCPOAuthPKCEPair {
        let verifier = randomBase64URL(byteCount: 32)
        let digest = SHA256.hash(data: Data(verifier.utf8))
        let challenge = base64URLEncode(Data(digest))
        let state = randomBase64URL(byteCount: 16)
        return MCPOAuthPKCEPair(codeVerifier: verifier, codeChallenge: challenge, state: state)
    }

    public static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func randomBase64URL(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return base64URLEncode(Data(bytes))
    }
}

/// Implements MCP OAuth 2.1 + PKCE (`S256`) browser authorization with ephemeral `127.0.0.1` loopback listener,
/// `.well-known` metadata discovery, Dynamic Client Registration (DCR), and silent `refresh_token` renewal.
public actor MCPOAuthManager {
    public static let oauthBundleKeyName = "__screenmind_oauth_bundle__"

    private let session: URLSession
    private let keychain: KeychainStore
    private var activeListeners: [String: NWListener] = [:]

    public init(session: URLSession = .shared, keychain: KeychainStore = KeychainStore()) {
        self.session = session
        self.keychain = keychain
    }

    // MARK: - Keychain Token Persistence

    public func loadTokenBundle(for serverName: String) -> MCPOAuthTokenBundle? {
        guard let raw = try? keychain.read(for: .mcpEnvSecret(serverName: serverName, keyName: Self.oauthBundleKeyName)),
              let data = raw.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(MCPOAuthTokenBundle.self, from: data)
    }

    public func saveTokenBundle(_ bundle: MCPOAuthTokenBundle, for serverName: String) throws {
        let data = try JSONEncoder().encode(bundle)
        guard let json = String(data: data, encoding: .utf8) else { return }
        try keychain.save(json, for: .mcpEnvSecret(serverName: serverName, keyName: Self.oauthBundleKeyName))
        try keychain.save(bundle.accessToken, for: .mcpToken(serverName: serverName))
    }

    public func clearTokens(for serverName: String) {
        try? keychain.delete(for: .mcpEnvSecret(serverName: serverName, keyName: Self.oauthBundleKeyName))
        try? keychain.delete(for: .mcpToken(serverName: serverName))
    }

    public func cancelAuthentication(for serverName: String) {
        if let listener = activeListeners.removeValue(forKey: serverName) {
            listener.cancel()
        }
    }

    // MARK: - Silent Token Refresh

    public func validAccessToken(for serverName: String) async -> String? {
        guard let bundle = loadTokenBundle(for: serverName) else {
            return try? keychain.read(for: .mcpToken(serverName: serverName))
        }
        if !bundle.isExpiredOrNearExpiry() {
            return bundle.accessToken
        }
        guard let refreshToken = bundle.refreshToken, !refreshToken.isEmpty,
              let tokenURL = URL(string: bundle.tokenEndpoint) else {
            return bundle.accessToken
        }
        do {
            let refreshed = try await refreshAccessToken(
                tokenURL: tokenURL,
                clientID: bundle.clientID,
                refreshToken: refreshToken
            )
            try saveTokenBundle(refreshed, for: serverName)
            return refreshed.accessToken
        } catch {
            return nil
        }
    }

    public func refreshAccessToken(
        tokenURL: URL,
        clientID: String,
        refreshToken: String
    ) async throws -> MCPOAuthTokenBundle {
        var req = URLRequest(url: tokenURL, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let params: [(String, String)] = [
            ("grant_type", "refresh_token"),
            ("refresh_token", refreshToken),
            ("client_id", clientID)
        ]
        req.httpBody = formEncodedBody(params)
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ScreenMindError.mcpConnectionFailed("OAuth 令牌刷新失败，请重新进行身份验证。")
        }
        return try parseTokenResponse(
            data: data,
            tokenEndpoint: tokenURL.absoluteString,
            clientID: clientID,
            fallbackRefreshToken: refreshToken
        )
    }

    // MARK: - Discovery + PKCE Browser Flow

    public func discoverMetadata(for endpointURL: URL) async throws -> MCPOAuthServerMetadata {
        guard var components = URLComponents(url: endpointURL, resolvingAgainstBaseURL: true) else {
            throw ScreenMindError.mcpConnectionFailed("无效的 MCP 服务地址：\(endpointURL.absoluteString)")
        }
        components.path = ""
        components.query = nil
        components.fragment = nil
        guard let originURL = components.url else {
            throw ScreenMindError.mcpConnectionFailed("无法解析 MCP 服务根地址。")
        }

        // Step 1: Try RFC 9728 Protected Resource Metadata (`/.well-known/oauth-protected-resource`)
        var authServerBase = originURL
        let prmURL = originURL.appendingPathComponent(".well-known/oauth-protected-resource")
        if let (data, resp) = try? await session.data(from: prmURL),
           let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let servers = obj["authorization_servers"] as? [String],
           let first = servers.first,
           let parsed = URL(string: first) {
            authServerBase = parsed
        }

        // Step 2: Fetch RFC 8414 Authorization Server Metadata (`/.well-known/oauth-authorization-server` or OIDC)
        let candidates: [URL] = [
            authServerBase.appendingPathComponent(".well-known/oauth-authorization-server"),
            authServerBase.appendingPathComponent(".well-known/openid-configuration")
        ]
        for candidate in candidates {
            if let (data, resp) = try? await session.data(from: candidate),
               let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let metadata = try? JSONDecoder().decode(MCPOAuthServerMetadata.self, from: data) {
                return metadata
            }
        }

        // Step 3: Conventional fallback (`/authorize` + `/token` on authorization server origin)
        return MCPOAuthServerMetadata(
            issuer: authServerBase.absoluteString,
            authorizationEndpoint: authServerBase.appendingPathComponent("authorize").absoluteString,
            tokenEndpoint: authServerBase.appendingPathComponent("token").absoluteString,
            registrationEndpoint: authServerBase.appendingPathComponent("register").absoluteString
        )
    }

    public func authenticateInBrowser(
        serverName: String,
        endpointURL: URL,
        openURL: @Sendable (URL) async -> Void,
        timeoutSeconds: TimeInterval = 180
    ) async throws -> MCPOAuthTokenBundle {
        cancelAuthentication(for: serverName)

        let metadata = try await discoverMetadata(for: endpointURL)
        let pkce = MCPOAuthPKCEPair.generate()

        // Bind ephemeral loopback listener on 127.0.0.1:0
        let (listener, port, callbackTask) = try startLoopbackCallbackServer(
            serverName: serverName,
            expectedState: pkce.state,
            timeoutSeconds: timeoutSeconds
        )
        activeListeners[serverName] = listener
        defer {
            cancelAuthentication(for: serverName)
        }

        let redirectURI = "http://127.0.0.1:\(port)/callback"
        let clientID = await resolveOrRegisterClientID(metadata: metadata, redirectURI: redirectURI)

        guard var authComponents = URLComponents(string: metadata.authorizationEndpoint) else {
            throw ScreenMindError.mcpConnectionFailed("OAuth 授权地址无效：\(metadata.authorizationEndpoint)")
        }
        var items = authComponents.queryItems ?? []
        items.append(contentsOf: [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "code_challenge", value: pkce.codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: pkce.state)
        ])
        authComponents.queryItems = items
        guard let authURL = authComponents.url else {
            throw ScreenMindError.mcpConnectionFailed("无法构造浏览器 OAuth 授权链接。")
        }

        await openURL(authURL)

        let authCode = try await callbackTask.value
        guard let tokenURL = URL(string: metadata.tokenEndpoint) else {
            throw ScreenMindError.mcpConnectionFailed("OAuth Token 端点无效：\(metadata.tokenEndpoint)")
        }

        var tokenReq = URLRequest(url: tokenURL, timeoutInterval: 20)
        tokenReq.httpMethod = "POST"
        tokenReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        tokenReq.setValue("application/json", forHTTPHeaderField: "Accept")
        tokenReq.httpBody = formEncodedBody([
            ("grant_type", "authorization_code"),
            ("code", authCode),
            ("redirect_uri", redirectURI),
            ("client_id", clientID),
            ("code_verifier", pkce.codeVerifier)
        ])

        let (data, response) = try await session.data(for: tokenReq)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let detail = ProviderHelpers.extractErrorMessage(from: data, statusCode: status)
            throw ScreenMindError.mcpConnectionFailed("换取 OAuth 访问令牌失败：\(detail)")
        }

        let bundle = try parseTokenResponse(
            data: data,
            tokenEndpoint: metadata.tokenEndpoint,
            clientID: clientID,
            fallbackRefreshToken: nil
        )
        try saveTokenBundle(bundle, for: serverName)
        return bundle
    }

    // MARK: - Dynamic Client Registration & Helpers

    private func resolveOrRegisterClientID(metadata: MCPOAuthServerMetadata, redirectURI: String) async -> String {
        guard let regURLString = metadata.registrationEndpoint,
              let regURL = URL(string: regURLString) else {
            return "screenmind-desktop"
        }
        var req = URLRequest(url: regURL, timeoutInterval: 10)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload: [String: Any] = [
            "client_name": "ScreenMind",
            "redirect_uris": [redirectURI],
            "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"],
            "token_endpoint_auth_method": "none"
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        if let (data, resp) = try? await session.data(for: req),
           let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let cid = obj["client_id"] as? String, !cid.isEmpty {
            return cid
        }
        return "screenmind-desktop"
    }

    private func parseTokenResponse(
        data: Data,
        tokenEndpoint: String,
        clientID: String,
        fallbackRefreshToken: String?
    ) throws -> MCPOAuthTokenBundle {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = obj["access_token"] as? String, !accessToken.isEmpty else {
            throw ScreenMindError.mcpConnectionFailed("OAuth 服务器未返回有效的 access_token。")
        }
        let refreshToken = (obj["refresh_token"] as? String) ?? fallbackRefreshToken
        let expiresIn = (obj["expires_in"] as? NSNumber)?.doubleValue
        let expiresAt = expiresIn.map { Date().addingTimeInterval($0) }
        let scope = obj["scope"] as? String
        return MCPOAuthTokenBundle(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: expiresAt,
            tokenEndpoint: tokenEndpoint,
            clientID: clientID,
            scope: scope
        )
    }

    private func formEncodedBody(_ pairs: [(String, String)]) -> Data {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let encoded = pairs.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return Data(encoded.utf8)
    }

    // MARK: - Ephemeral Loopback Callback Server (Network.framework)

    private final class CallbackBox: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<String, Error>?

        init(_ continuation: CheckedContinuation<String, Error>) {
            self.continuation = continuation
        }

        func resolve(_ result: Result<String, Error>) {
            lock.lock()
            let cont = continuation
            continuation = nil
            lock.unlock()
            cont?.resume(with: result)
        }
    }

    private final class ListenerStartBox: @unchecked Sendable {
        private let lock = NSLock()
        private var port: UInt16 = 0
        private var error: Error?

        func setReady(port: UInt16) {
            lock.lock()
            self.port = port
            lock.unlock()
        }

        func setFailed(_ err: Error) {
            lock.lock()
            self.error = err
            lock.unlock()
        }

        func snapshot() -> (port: UInt16, error: Error?) {
            lock.lock()
            defer { lock.unlock() }
            return (port, error)
        }
    }

    private func startLoopbackCallbackServer(
        serverName: String,
        expectedState: String,
        timeoutSeconds: TimeInterval
    ) throws -> (NWListener, UInt16, Task<String, Error>) {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: params)
        let queue = DispatchQueue(label: "com.screenmind.mcp.oauth.\(serverName)")

        let readySem = DispatchSemaphore(value: 0)
        let startBox = ListenerStartBox()

        let task = Task<String, Error> {
            try await withCheckedThrowingContinuation { continuation in
                let box = CallbackBox(continuation)

                listener.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        startBox.setReady(port: listener.port?.rawValue ?? 0)
                        readySem.signal()
                    case let .failed(err):
                        startBox.setFailed(err)
                        readySem.signal()
                        box.resolve(.failure(ScreenMindError.mcpConnectionFailed("本地 OAuth 回调监听失败：\(err.localizedDescription)")))
                    case .cancelled:
                        readySem.signal()
                        box.resolve(.failure(CancellationError()))
                    default:
                        break
                    }
                }

                listener.newConnectionHandler = { conn in
                    conn.start(queue: queue)
                    conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                        let requestText = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                        let parsed = Self.parseCallbackRequest(requestText, expectedState: expectedState)
                        let html: String
                        switch parsed {
                        case let .success(code):
                            html = "<!doctype html><html><meta charset='utf-8'><body style='font-family:-apple-system,sans-serif;text-align:center;padding:64px 20px'><h2>ScreenMind 授权成功</h2><p style='color:#666'>您已成功完成 MCP 身份验证，可以关闭此标签页并返回 ScreenMind。</p></body></html>"
                            let httpResp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n\(html)"
                            conn.send(content: Data(httpResp.utf8), completion: .contentProcessed { _ in conn.cancel() })
                            box.resolve(.success(code))
                        case let .failure(err):
                            html = "<!doctype html><html><meta charset='utf-8'><body style='font-family:-apple-system,sans-serif;text-align:center;padding:64px 20px'><h2>授权未完成</h2><p style='color:#c92a3e'>\(err.localizedDescription)</p></body></html>"
                            let httpResp = "HTTP/1.1 400 Bad Request\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n\(html)"
                            conn.send(content: Data(httpResp.utf8), completion: .contentProcessed { _ in conn.cancel() })
                            box.resolve(.failure(err))
                        }
                    }
                }

                listener.start(queue: queue)

                Task {
                    try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                    box.resolve(.failure(ScreenMindError.mcpConnectionFailed("等待浏览器 OAuth 授权超时，请重试。")))
                    listener.cancel()
                }
            }
        }

        _ = readySem.wait(timeout: .now() + 3.0)
        let result = startBox.snapshot()
        if let err = result.error {
            throw err
        }
        guard result.port > 0 else {
            listener.cancel()
            throw ScreenMindError.mcpConnectionFailed("无法绑定本地 OAuth 回调端口。")
        }
        return (listener, result.port, task)
    }

    public static func parseCallbackRequest(_ rawHTTP: String, expectedState: String) -> Result<String, Error> {
        guard let firstLine = rawHTTP.split(separator: "\r\n", maxSplits: 1).first ?? rawHTTP.split(separator: "\n", maxSplits: 1).first else {
            return .failure(ScreenMindError.mcpConnectionFailed("无效的 OAuth 回调请求。"))
        }
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else {
            return .failure(ScreenMindError.mcpConnectionFailed("无效的 OAuth 回调路径。"))
        }
        let pathAndQuery = String(parts[1])
        guard let comps = URLComponents(string: "http://127.0.0.1\(pathAndQuery)") else {
            return .failure(ScreenMindError.mcpConnectionFailed("无法解析 OAuth 回调参数。"))
        }
        let query = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).compactMap { item -> (String, String)? in
            guard let val = item.value else { return nil }
            return (item.name, val)
        })
        if let err = query["error"], !err.isEmpty {
            let desc = query["error_description"] ?? err
            return .failure(ScreenMindError.mcpConnectionFailed("浏览器授权被拒绝：\(desc)"))
        }
        guard query["state"] == expectedState else {
            return .failure(ScreenMindError.mcpConnectionFailed("OAuth state 校验不匹配，已拒绝回调。"))
        }
        guard let code = query["code"], !code.isEmpty else {
            return .failure(ScreenMindError.mcpConnectionFailed("回调中缺少 authorization code。"))
        }
        return .success(code)
    }
}
