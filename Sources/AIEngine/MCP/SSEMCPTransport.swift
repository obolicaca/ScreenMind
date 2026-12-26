import Foundation
import ScreenMindCore

/// Actionable MCP HTTP/network error formatter shared across Streamable HTTP and Legacy SSE transports.
public enum MCPErrorDiagnostics {
    public static func formatHTTPError(
        statusCode: Int,
        body: Data,
        serverName: String,
        language: AppLanguage = .zhHans
    ) -> ScreenMindError {
        switch statusCode {
        case 401:
            return .mcpConnectionFailed(
                L10n.text(
                    "未通过身份验证 (401)。请点击「进行身份验证」或检查访问令牌后重试。",
                    "Authentication failed (401). Click Authenticate or check your access token.",
                    language: language
                )
            )
        case 403:
            return .mcpConnectionFailed(
                L10n.text(
                    "权限不足 (403)。当前账号或令牌无权访问此 MCP 服务。",
                    "Access forbidden (403). Your account or token lacks permission for this MCP server.",
                    language: language
                )
            )
        case 404:
            return .mcpConnectionFailed(
                L10n.text(
                    "找不到 MCP 端点 (404)。请检查服务器地址和路径。",
                    "MCP endpoint not found (404). Check the server URL and path.",
                    language: language
                )
            )
        case 500...599:
            return .mcpConnectionFailed(
                L10n.text(
                    "远端 MCP 服务器异常 (\(statusCode))。请稍后重试或检查服务端日志。",
                    "Remote MCP server error (\(statusCode)). Retry later or check server logs.",
                    language: language
                )
            )
        default:
            let raw = ProviderHelpers.extractErrorMessage(from: body, statusCode: statusCode)
            return .mcpConnectionFailed(raw)
        }
    }

    public static func formatNetworkError(_ error: Error, serverName: String, language: AppLanguage = .zhHans) -> ScreenMindError {
        if let smError = error as? ScreenMindError {
            return smError
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut:
                return .mcpConnectionFailed(
                    L10n.text(
                        "连接超时。请检查网络或确认服务器是否正在运行。",
                        "Connection timed out. Check network connectivity or server availability.",
                        language: language
                    )
                )
            case .cannotFindHost, .dnsLookupFailed:
                return .mcpConnectionFailed(
                    L10n.text(
                        "无法解析服务器域名。请检查 URL 是否拼写正确。",
                        "Cannot resolve server host. Verify the server URL.",
                        language: language
                    )
                )
            case .cannotConnectToHost:
                return .mcpConnectionFailed(
                    L10n.text(
                        "无法连接到服务器（连接被拒绝）。请确认端口与服务已启动。",
                        "Connection refused. Verify the port and that the server is running.",
                        language: language
                    )
                )
            default:
                break
            }
        }
        let msg = error.localizedDescription
        if msg.localizedCaseInsensitiveContains("No such file or directory")
            || msg.localizedCaseInsensitiveContains("not found")
            || msg.contains("127") {
            return .mcpConnectionFailed(
                L10n.text(
                    "找不到可执行命令。请确认已安装对应 CLI（如 npx / uvx / node）或在路径中配置完整地址。",
                    "Executable not found. Ensure the CLI (e.g. npx / uvx / node) is installed or provide an absolute path.",
                    language: language
                )
            )
        }
        return .mcpConnectionFailed(msg)
    }

    public static func isAuthRequiredError(_ error: Error) -> Bool {
        let msg = error.localizedDescription
        return msg.contains("(401)") || msg.contains("401") && (msg.contains("身份验证") || msg.localizedCaseInsensitiveContains("unauthorized") || msg.localizedCaseInsensitiveContains("authentication"))
    }
}

/// Native Legacy HTTP + SSE MCP transport (2024-11-05 MCP SSE specification).
/// Opens a persistent `GET` SSE stream, captures the server-advertised `event: endpoint` POST URL,
/// sends JSON-RPC requests via `POST`, and resolves matching `JSONRPCResponse` messages delivered over SSE.
public actor SSEMCPTransport: MCPTransport {
    public let serverName: String
    public let sseURL: URL
    public let headers: [String: String]
    public let timeoutSeconds: TimeInterval

    private let session: URLSession
    private var postEndpointURL: URL?
    private var sseTask: Task<Void, Never>?
    private var endpointContinuation: CheckedContinuation<URL, Error>?
    private var pendingRequests: [JSONRPCID: CheckedContinuation<JSONValue, Error>] = [:]
    private var nextRequestID: Int64 = 0
    private var isConnected = false

    public init(
        serverName: String,
        sseURL: URL,
        headers: [String: String] = [:],
        session: URLSession = .shared,
        timeoutSeconds: TimeInterval = 20
    ) {
        self.serverName = serverName
        self.sseURL = sseURL
        self.headers = headers
        self.session = session
        self.timeoutSeconds = max(0.2, timeoutSeconds)
    }

    public func currentPostEndpointURL() -> URL? {
        postEndpointURL
    }

    public func connect() async throws {
        await disconnect()

        // 1. Open persistent SSE stream and await the `event: endpoint` handshake
        let endpoint = try await openSSEAndAwaitEndpoint()
        self.postEndpointURL = endpoint

        do {
            // 2. JSON-RPC initialize -> notifications/initialized
            let initID = allocateRequestID()
            let initReq = MCPProtocolCodec.makeInitializeRequest(id: initID)
            _ = try await sendRequest(initReq, expectedID: initID)
            try await sendNotification(MCPProtocolCodec.makeInitializedNotification())
            isConnected = true
        } catch {
            await disconnect()
            throw error
        }
    }

    public func listTools() async throws -> [MCPToolDefinition] {
        guard isConnected else {
            throw ScreenMindError.mcpConnectionFailed("MCP SSE 服务「\(serverName)」尚未连接。")
        }

        var collected: [MCPToolDefinition] = []
        var cursor: String?
        for _ in 0..<20 {
            let id = allocateRequestID()
            let req = MCPProtocolCodec.makeToolsListRequest(id: id, cursor: cursor)
            let result = try await sendRequest(req, expectedID: id)
            let page = MCPProtocolCodec.parseToolsListResult(result, serverName: serverName)
            collected.append(contentsOf: page.tools)
            guard let nextCursor = page.nextCursor, !nextCursor.isEmpty else { break }
            cursor = nextCursor
        }
        return collected
    }

    public func callTool(name: String, argumentsJSON: String) async throws -> MCPToolCallResult {
        guard isConnected else {
            throw ScreenMindError.mcpConnectionFailed("MCP SSE 服务「\(serverName)」尚未连接。")
        }
        let id = allocateRequestID()
        let req = MCPProtocolCodec.makeToolsCallRequest(id: id, name: name, argumentsJSON: argumentsJSON)
        let result = try await sendRequest(req, expectedID: id)
        return MCPProtocolCodec.parseToolCallResult(result)
    }

    public func disconnect() async {
        isConnected = false
        postEndpointURL = nil
        sseTask?.cancel()
        sseTask = nil
        if let cont = endpointContinuation {
            endpointContinuation = nil
            cont.resume(throwing: CancellationError())
        }
        failAllPending(with: CancellationError())
    }

    // MARK: - SSE Stream & Endpoint Handshake

    private func openSSEAndAwaitEndpoint() async throws -> URL {
        let timeoutNs = UInt64(timeoutSeconds * 1_000_000_000)
        let timeoutSec = Int(timeoutSeconds)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.endpointContinuation = continuation

                self.sseTask = Task { [weak self] in
                    guard let self else { return }
                    await self.runSSELoop()
                }

                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: timeoutNs)
                    await self?.failEndpointHandshakeIfPending(
                        ScreenMindError.mcpConnectionFailed("等待 SSE 端点握手超时（\(timeoutSec)s）。请检查 URL 是否为有效的 SSE 端点。")
                    )
                }
            }
        } onCancel: {
            Task { await self.disconnect() }
        }
    }

    private func runSSELoop() async {
        var req = URLRequest(url: sseURL, timeoutInterval: max(timeoutSeconds, 60))
        req.httpMethod = "GET"
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        for (key, value) in headers {
            req.setValue(value, forHTTPHeaderField: key)
        }

        do {
            let (bytes, response) = try await session.bytes(for: req)
            guard let http = response as? HTTPURLResponse else {
                let err = ScreenMindError.mcpConnectionFailed("MCP SSE 服务返回了非 HTTP 响应。")
                failEndpointHandshakeIfPending(err)
                failAllPending(with: err)
                return
            }
            guard (200..<300).contains(http.statusCode) else {
                let errBody = await ProviderHelpers.readErrorBody(from: bytes)
                let err = MCPErrorDiagnostics.formatHTTPError(
                    statusCode: http.statusCode,
                    body: errBody,
                    serverName: serverName
                )
                failEndpointHandshakeIfPending(err)
                failAllPending(with: err)
                return
            }

            var parser = SSEParser()
            for try await byte in bytes {
                if Task.isCancelled { break }
                let events = parser.feed(Data([byte]))
                for event in events {
                    handleSSEEvent(event)
                }
            }
            for event in parser.finish() {
                handleSSEEvent(event)
            }
            let eofErr = ScreenMindError.mcpConnectionFailed("MCP SSE 连接已断开。")
            failEndpointHandshakeIfPending(eofErr)
            failAllPending(with: eofErr)
        } catch is CancellationError {
            failEndpointHandshakeIfPending(CancellationError())
            failAllPending(with: CancellationError())
        } catch {
            let formatted = MCPErrorDiagnostics.formatNetworkError(error, serverName: serverName)
            failEndpointHandshakeIfPending(formatted)
            failAllPending(with: formatted)
        }
    }

    private func handleSSEEvent(_ event: SSEEvent) {
        let eventName = (event.event ?? "message").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let payload = event.data.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !payload.isEmpty else { return }

        if eventName == "endpoint" {
            if let resolved = Self.resolveEndpointURL(raw: payload, relativeTo: sseURL) {
                if let cont = endpointContinuation {
                    endpointContinuation = nil
                    cont.resume(returning: resolved)
                }
            } else {
                failEndpointHandshakeIfPending(
                    ScreenMindError.mcpConnectionFailed("MCP SSE 返回了无效的回调端点：\(payload)")
                )
            }
            return
        }

        if let data = payload.data(using: .utf8),
           let rpc = try? JSONDecoder().decode(JSONRPCResponse.self, from: data),
           let id = rpc.id,
           let cont = pendingRequests.removeValue(forKey: id) {
            if let rpcErr = rpc.error {
                cont.resume(throwing: ScreenMindError.mcpToolExecutionFailed("[\(rpcErr.code)] \(rpcErr.message)"))
            } else {
                cont.resume(returning: rpc.result ?? .object([:]))
            }
        }
    }

    public static func resolveEndpointURL(raw: String, relativeTo base: URL) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let direct = URL(string: trimmed), direct.scheme != nil {
            return direct
        }
        return URL(string: trimmed, relativeTo: base)?.absoluteURL
    }

    // MARK: - POST Dispatch

    private func allocateRequestID() -> JSONRPCID {
        nextRequestID += 1
        return .int(nextRequestID)
    }

    private func buildPOSTRequest(body: Data) throws -> URLRequest {
        guard let url = postEndpointURL else {
            throw ScreenMindError.mcpConnectionFailed("MCP SSE 尚未获取消息端点。")
        }
        var req = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        for (key, value) in headers {
            req.setValue(value, forHTTPHeaderField: key)
        }
        req.httpBody = body
        return req
    }

    private func sendNotification(_ notification: JSONRPCRequest) async throws {
        let body = try MCPProtocolCodec.encodeCompact(notification)
        let req = try buildPOSTRequest(body: body)
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw ScreenMindError.mcpConnectionFailed("MCP SSE 通知返回了非 HTTP 响应。")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw MCPErrorDiagnostics.formatHTTPError(statusCode: http.statusCode, body: data, serverName: serverName)
        }
    }

    private func sendRequest(_ rpcRequest: JSONRPCRequest, expectedID: JSONRPCID) async throws -> JSONValue {
        let body = try MCPProtocolCodec.encodeCompact(rpcRequest)
        let req = try buildPOSTRequest(body: body)
        let timeoutNs = UInt64(timeoutSeconds * 1_000_000_000)
        let timeoutSec = Int(timeoutSeconds)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pendingRequests[expectedID] = continuation

                Task { [weak self] in
                    do {
                        let (data, response) = try await self?.session.data(for: req) ?? (Data(), URLResponse())
                        guard let self else { return }
                        if let http = response as? HTTPURLResponse {
                            if !(200..<300).contains(http.statusCode) {
                                let err = MCPErrorDiagnostics.formatHTTPError(
                                    statusCode: http.statusCode,
                                    body: data,
                                    serverName: self.serverName
                                )
                                await self.failPending(id: expectedID, with: err)
                                return
                            }
                            // Some SSE servers also reply inline in the POST 200 body.
                            if !data.isEmpty,
                               let rpc = try? JSONDecoder().decode(JSONRPCResponse.self, from: data),
                               rpc.id == expectedID {
                                await self.resolveInlinePOSTResponse(id: expectedID, rpc: rpc)
                            }
                        }
                    } catch {
                        await self?.failPending(id: expectedID, with: MCPErrorDiagnostics.formatNetworkError(error, serverName: self?.serverName ?? ""))
                    }
                }

                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: timeoutNs)
                    await self?.failPending(
                        id: expectedID,
                        with: ScreenMindError.mcpToolExecutionFailed("MCP SSE 请求超时（\(timeoutSec)s）。")
                    )
                }
            }
        } onCancel: {
            Task { await self.failPending(id: expectedID, with: CancellationError()) }
        }
    }

    private func resolveInlinePOSTResponse(id: JSONRPCID, rpc: JSONRPCResponse) {
        guard let cont = pendingRequests.removeValue(forKey: id) else { return }
        if let rpcErr = rpc.error {
            cont.resume(throwing: ScreenMindError.mcpToolExecutionFailed("[\(rpcErr.code)] \(rpcErr.message)"))
        } else {
            cont.resume(returning: rpc.result ?? .object([:]))
        }
    }

    private func failEndpointHandshakeIfPending(_ error: Error) {
        if let cont = endpointContinuation {
            endpointContinuation = nil
            cont.resume(throwing: error)
        }
    }

    private func failPending(id: JSONRPCID, with error: Error) {
        if let cont = pendingRequests.removeValue(forKey: id) {
            cont.resume(throwing: error)
        }
    }

    private func failAllPending(with error: Error) {
        let all = pendingRequests
        pendingRequests.removeAll()
        for (_, cont) in all {
            cont.resume(throwing: error)
        }
    }
}
