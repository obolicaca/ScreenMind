import Foundation
import ScreenMindCore

/// Zero-dependency native MCP Streamable HTTP / SSE JSON-RPC 2.0 transport built on `URLSession` + `SSEParser`.
/// Persists `Mcp-Session-Id` across requests and parses both `application/json` and `text/event-stream` responses.
public actor StreamableHTTPMCPTransport: MCPTransport {
    public let serverName: String
    public let endpointURL: URL
    public let headers: [String: String]
    public let timeoutSeconds: TimeInterval

    private let session: URLSession
    private var sessionID: String?
    private var nextRequestID: Int64 = 0
    private var isConnected = false

    public init(
        serverName: String,
        endpointURL: URL,
        headers: [String: String] = [:],
        session: URLSession = .shared,
        timeoutSeconds: TimeInterval = 20
    ) {
        self.serverName = serverName
        self.endpointURL = endpointURL
        self.headers = headers
        self.session = session
        self.timeoutSeconds = max(0.1, timeoutSeconds)
    }

    public func currentSessionID() -> String? {
        sessionID
    }

    public func connect() async throws {
        sessionID = nil
        isConnected = false

        let initID = allocateRequestID()
        let initRequest = MCPProtocolCodec.makeInitializeRequest(id: initID)
        _ = try await sendJSONRPCRequest(initRequest, expectedID: initID, isToolExecution: false)

        // Per MCP Streamable HTTP spec, send `notifications/initialized` with the session ID.
        try await sendNotification(MCPProtocolCodec.makeInitializedNotification())
        isConnected = true
    }

    public func listTools() async throws -> [MCPToolDefinition] {
        guard isConnected else {
            throw ScreenMindError.mcpConnectionFailed("MCP HTTP 服务「\(serverName)」尚未连接。")
        }

        var collected: [MCPToolDefinition] = []
        var cursor: String?
        let maxPages = 20

        for _ in 0..<maxPages {
            let id = allocateRequestID()
            let request = MCPProtocolCodec.makeToolsListRequest(id: id, cursor: cursor)
            let result = try await sendJSONRPCRequest(request, expectedID: id, isToolExecution: false)
            let page = MCPProtocolCodec.parseToolsListResult(result, serverName: serverName)
            collected.append(contentsOf: page.tools)
            guard let nextCursor = page.nextCursor, !nextCursor.isEmpty else {
                break
            }
            cursor = nextCursor
        }

        return collected
    }

    public func callTool(name: String, argumentsJSON: String) async throws -> MCPToolCallResult {
        guard isConnected else {
            throw ScreenMindError.mcpConnectionFailed("MCP HTTP 服务「\(serverName)」尚未连接。")
        }

        let id = allocateRequestID()
        let request = MCPProtocolCodec.makeToolsCallRequest(
            id: id,
            name: name,
            argumentsJSON: argumentsJSON
        )
        let result = try await sendJSONRPCRequest(request, expectedID: id, isToolExecution: true)
        return MCPProtocolCodec.parseToolCallResult(result)
    }

    public func disconnect() async {
        isConnected = false
        sessionID = nil
    }

    // MARK: - HTTP & Dual JSON/SSE Decoding

    private func allocateRequestID() -> JSONRPCID {
        nextRequestID += 1
        return .int(nextRequestID)
    }

    private func buildPOSTRequest(body: Data) -> URLRequest {
        var request = URLRequest(url: endpointURL, timeoutInterval: timeoutSeconds)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if let sessionID, !sessionID.isEmpty {
            request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
        }
        request.httpBody = body
        return request
    }

    private func captureSessionID(from response: HTTPURLResponse) {
        if let incoming = response.value(forHTTPHeaderField: "Mcp-Session-Id")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !incoming.isEmpty {
            sessionID = incoming
        }
    }

    private func sendNotification(_ notification: JSONRPCRequest) async throws {
        let body = try MCPProtocolCodec.encodeCompact(notification)
        let request = buildPOSTRequest(body: body)

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw ScreenMindError.mcpConnectionFailed("MCP HTTP 服务返回了非 HTTP 响应。")
            }
            captureSessionID(from: http)
            guard (200..<300).contains(http.statusCode) else {
                throw MCPErrorDiagnostics.formatHTTPError(
                    statusCode: http.statusCode,
                    body: data,
                    serverName: serverName
                )
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ScreenMindError {
            throw error
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            throw MCPErrorDiagnostics.formatNetworkError(error, serverName: serverName)
        }
    }

    private func sendJSONRPCRequest(
        _ rpcRequest: JSONRPCRequest,
        expectedID: JSONRPCID,
        isToolExecution: Bool
    ) async throws -> JSONValue {
        let body = try MCPProtocolCodec.encodeCompact(rpcRequest)
        let request = buildPOSTRequest(body: body)

        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw mapError("MCP HTTP 服务返回了非 HTTP 响应。", isToolExecution: isToolExecution)
            }
            captureSessionID(from: http)

            guard (200..<300).contains(http.statusCode) else {
                let errorData = await ProviderHelpers.readErrorBody(from: bytes)
                if isToolExecution {
                    let detail = ProviderHelpers.extractErrorMessage(from: errorData, statusCode: http.statusCode)
                    throw mapError(detail, isToolExecution: true)
                }
                throw MCPErrorDiagnostics.formatHTTPError(
                    statusCode: http.statusCode,
                    body: errorData,
                    serverName: serverName
                )
            }

            let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if contentType.contains("text/event-stream") {
                return try await readSSEResponse(
                    bytes: bytes,
                    expectedID: expectedID,
                    isToolExecution: isToolExecution
                )
            } else {
                var rawData = Data()
                for try await byte in bytes {
                    try Task.checkCancellation()
                    rawData.append(byte)
                }
                return try parseJSONResponse(
                    data: rawData,
                    expectedID: expectedID,
                    isToolExecution: isToolExecution
                )
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ScreenMindError {
            throw error
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            if isToolExecution {
                throw mapError(error.localizedDescription, isToolExecution: true)
            }
            throw MCPErrorDiagnostics.formatNetworkError(error, serverName: serverName)
        }
    }

    private func readSSEResponse(
        bytes: URLSession.AsyncBytes,
        expectedID: JSONRPCID,
        isToolExecution: Bool
    ) async throws -> JSONValue {
        var parser = SSEParser()
        var chunkBuffer: [UInt8] = []
        chunkBuffer.reserveCapacity(512)
        var fallbackResponse: JSONRPCResponse?

        func inspectEvents(_ events: [SSEEvent]) throws -> JSONValue? {
            for event in events {
                if event.isDone {
                    continue
                }
                let trimmed = event.data.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, let payload = trimmed.data(using: .utf8) else {
                    continue
                }
                guard let decoded = try? JSONDecoder().decode(JSONRPCResponse.self, from: payload) else {
                    continue
                }
                // Ignore server notifications (no id, only method).
                if decoded.id == nil && decoded.method != nil {
                    continue
                }
                if decoded.id == expectedID {
                    return try unwrapResponse(decoded, isToolExecution: isToolExecution)
                }
                if decoded.result != nil || decoded.error != nil {
                    fallbackResponse = decoded
                }
            }
            return nil
        }

        for try await byte in bytes {
            try Task.checkCancellation()
            chunkBuffer.append(byte)
            if byte == 0x0A || chunkBuffer.count >= 1024 {
                let events = parser.feed(Data(chunkBuffer))
                chunkBuffer.removeAll(keepingCapacity: true)
                if let matched = try inspectEvents(events) {
                    return matched
                }
            }
        }

        if !chunkBuffer.isEmpty {
            let events = parser.feed(Data(chunkBuffer))
            if let matched = try inspectEvents(events) {
                return matched
            }
        }
        let trailing = parser.finish()
        if let matched = try inspectEvents(trailing) {
            return matched
        }

        if let fallbackResponse {
            return try unwrapResponse(fallbackResponse, isToolExecution: isToolExecution)
        }

        throw mapError("MCP SSE 响应流未包含匹配的 JSON-RPC 结果。", isToolExecution: isToolExecution)
    }

    private func parseJSONResponse(
        data: Data,
        expectedID: JSONRPCID,
        isToolExecution: Bool
    ) throws -> JSONValue {
        let decoder = JSONDecoder()
        if let single = try? decoder.decode(JSONRPCResponse.self, from: data),
           single.result != nil || single.error != nil {
            return try unwrapResponse(single, isToolExecution: isToolExecution)
        }

        if let batch = try? decoder.decode([JSONRPCResponse].self, from: data) {
            if let matched = batch.first(where: { $0.id == expectedID }) {
                return try unwrapResponse(matched, isToolExecution: isToolExecution)
            }
            if let firstValid = batch.first(where: { $0.result != nil || $0.error != nil }) {
                return try unwrapResponse(firstValid, isToolExecution: isToolExecution)
            }
        }

        throw mapError("无法解析 MCP HTTP JSON-RPC 响应。", isToolExecution: isToolExecution)
    }

    private func unwrapResponse(
        _ response: JSONRPCResponse,
        isToolExecution: Bool
    ) throws -> JSONValue {
        if let rpcError = response.error {
            throw mapError("[\(rpcError.code)] \(rpcError.message)", isToolExecution: isToolExecution)
        }
        return response.result ?? .object([:])
    }

    private func mapError(_ message: String, isToolExecution: Bool) -> ScreenMindError {
        if isToolExecution {
            return .mcpToolExecutionFailed(message)
        }
        return .mcpConnectionFailed(message)
    }
}
