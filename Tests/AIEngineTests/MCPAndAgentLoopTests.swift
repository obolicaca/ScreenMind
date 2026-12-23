import AIEngine
import Darwin
import Foundation
import ScreenMindCore
import Testing

// MARK: - Slice 1: MCPModels & MCPToolSafetyClassifier

@Suite("MCP Tool Safety Classifier & Models")
struct MCPToolSafetyClassifierTests {
    @Test("Honors MCP annotations with destructiveHint taking highest priority over readOnlyHint and name")
    func honorsMCPAnnotationsPrecedence() {
        // destructiveHint == true always wins, even if readOnlyHint == true or name looks read-only
        #expect(MCPToolSafetyClassifier.isMutatingTool(
            name: "read_file",
            description: "Claims to read",
            readOnlyHint: true,
            destructiveHint: true
        ) == true)

        // readOnlyHint == true overrides mutating verb in name
        #expect(MCPToolSafetyClassifier.isMutatingTool(
            name: "run_readonly_sql",
            description: "Executes read-only SELECT",
            readOnlyHint: true,
            destructiveHint: false
        ) == false)

        // readOnlyHint == false marks even a read-named tool as mutating
        #expect(MCPToolSafetyClassifier.isMutatingTool(
            name: "get_next_job",
            description: "Pops a job from the queue",
            readOnlyHint: false,
            destructiveHint: nil
        ) == true)
    }

    @Test("Classifies mutating vs read-only tool names across snake_case, kebab-case, and camelCase")
    func classifiesVerbHeuristicsAccurately() {
        let expectedMutating = [
            "write_file",
            "createIssue",
            "update_record",
            "delete-note",
            "remove_member",
            "edit_file",
            "modifyConfig",
            "append_log",
            "insert_row",
            "patch_user",
            "put_object",
            "http_post",
            "sendEmail",
            "run_command",
            "exec_sql",
            "executeScript",
            "shell",
            "bash",
            "git_commit",
            "git_push",
            "merge_pull_request",
            "deploy_service",
            "drop_table",
            "truncate_logs",
            "rename_file",
            "move_document",
            "mkdir",
            "rm",
            "set_preference",
            "find_and_delete"
        ]

        for name in expectedMutating {
            #expect(
                MCPToolSafetyClassifier.isMutatingTool(name: name, description: "") == true,
                "Expected '\(name)' to be classified as mutating"
            )
        }

        let expectedReadOnly = [
            "read_file",
            "list_directory",
            "search_docs",
            "get_settings",
            "fetch_webpage",
            "query_metrics",
            "describe_table",
            "inspect_container",
            "lookup_issue",
            "get_commit",
            "get_post",
            "format_markdown",
            "dataset_summary"
        ]

        for name in expectedReadOnly {
            #expect(
                MCPToolSafetyClassifier.isMutatingTool(name: name, description: "") == false,
                "Expected '\(name)' to be classified as read-only"
            )
        }
    }

    @Test("MCPServerConfig decodes legacy JSON payloads with backward-compatible defaults")
    func serverConfigBackwardCompatibleCodable() throws {
        let legacyJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "name": "legacy-fs",
          "transport": "stdio",
          "commandOrURL": "/usr/local/bin/mcp-fs",
          "isEnabled": true,
          "requiresWriteConfirmation": true
        }
        """

        let decoded = try JSONDecoder().decode(MCPServerConfig.self, from: Data(legacyJSON.utf8))
        #expect(decoded.name == "legacy-fs")
        #expect(decoded.transport == .stdio)
        #expect(decoded.args.isEmpty)
        #expect(decoded.nonSecretEnv.isEmpty)
        #expect(decoded.secretEnvKeys.isEmpty)
        #expect(decoded.headers.isEmpty)
        #expect(decoded.secretHeaderKeys.isEmpty)
    }

    @Test("MCPToolDefinition auto-classifies isMutating when omitted and preserves explicit annotations")
    func toolDefinitionAutoClassification() {
        let mutatingTool = MCPToolDefinition(
            serverName: "fs",
            toolName: "write_file",
            description: "Writes text to a file",
            readOnlyHint: nil,
            destructiveHint: nil,
            inputSchemaJSON: #"{"type":"object"}"#
        )
        #expect(mutatingTool.isMutating == true)

        let readOnlyAnnotated = MCPToolDefinition(
            serverName: "db",
            toolName: "run_query",
            description: "Runs SELECT query",
            readOnlyHint: true,
            destructiveHint: false
        )
        #expect(readOnlyAnnotated.isMutating == false)
        #expect(readOnlyAnnotated.readOnlyHint == true)
        #expect(readOnlyAnnotated.destructiveHint == false)

        let state = MCPServerConnectionState.connected(toolCount: 2)
        #expect(state == .connected(toolCount: 2))

        let approval = MCPToolApprovalRequest(
            serverName: "fs",
            toolName: "write_file",
            argumentsJSON: #"{"path":"/tmp/a.txt"}"#,
            description: "Write file"
        )
        #expect(approval.serverName == "fs")

        let result = MCPToolCallResult(content: "ok", isError: false)
        #expect(result.content == "ok")
        #expect(result.isError == false)
    }
}

// MARK: - Slice 2: MCPConfigStore & Keychain Secret Stripping

@Suite("MCPConfigStore & Keychain Secret Stripping")
struct MCPConfigStoreTests {
    @Test("Identifies secret key names case-insensitively without false positives")
    func detectsSecretKeyNames() {
        let secretKeys = [
            "GITHUB_TOKEN",
            "API_KEY",
            "openai_api_key",
            "Authorization",
            "X-Auth-Token",
            "CLIENT_SECRET",
            "DB_PASSWORD",
            "SMTP_PASS",
            "GOOGLE_CREDENTIALS",
            "Session-Cookie"
        ]
        for key in secretKeys {
            #expect(MCPConfigStore.isSecretKeyName(key) == true, "Expected '\(key)' to be treated as secret")
        }

        let nonSecretKeys = [
            "NODE_ENV",
            "LOG_LEVEL",
            "WORKSPACE_DIR",
            "Content-Type",
            "X-Workspace-ID"
        ]
        for key in nonSecretKeys {
            #expect(MCPConfigStore.isSecretKeyName(key) == false, "Expected '\(key)' to be non-secret")
        }
    }

    @Test("Imports standard mcp.json, strips secret env/headers into isolated Keychain, never writes secrets to disk, and resolves at runtime")
    func importsStandardMCPJSONAndStripsSecretsToKeychain() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("screenmind-mcp-config-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let configURL = tempDir.appendingPathComponent("mcp-servers.json")
        let keychain = KeychainStore(service: "com.screenmind.test.\(UUID().uuidString)")
        defer {
            try? keychain.delete(for: .mcpEnvSecret(serverName: "github", keyName: "GITHUB_TOKEN"))
            try? keychain.delete(for: .mcpEnvSecret(serverName: "github", keyName: "API_KEY"))
            try? keychain.delete(for: .mcpEnvSecret(serverName: "remote-docs", keyName: "Authorization"))
        }

        let mcpJSON = """
        {
          "mcpServers": {
            "github": {
              "command": "npx",
              "args": ["-y", "@modelcontextprotocol/server-github"],
              "env": {
                "GITHUB_TOKEN": "ghp_topsecret_123",
                "API_KEY": "sk_secret_456",
                "NODE_ENV": "production"
              }
            },
            "remote-docs": {
              "url": "https://mcp.example.com/v1",
              "headers": {
                "Authorization": "Bearer tok_secret_789",
                "X-Workspace": "screenmind"
              }
            }
          }
        }
        """

        let store = MCPConfigStore(fileURL: configURL)
        let imported = try store.importStandardMCPJSON(data: Data(mcpJSON.utf8), keychain: keychain)
        #expect(imported.count == 2)

        // Verify persisted JSON file on disk NEVER contains secret values.
        let persistedRawText = try String(contentsOf: configURL, encoding: .utf8)
        #expect(!persistedRawText.contains("ghp_topsecret_123"))
        #expect(!persistedRawText.contains("sk_secret_456"))
        #expect(!persistedRawText.contains("tok_secret_789"))
        #expect(persistedRawText.contains("production"))
        #expect(persistedRawText.contains("screenmind"))

        // Reload from disk and verify structure.
        let reloaded = try store.load()
        #expect(reloaded.count == 2)

        let github = try #require(reloaded.first { $0.name == "github" })
        #expect(github.transport == .stdio)
        #expect(github.commandOrURL == "npx")
        #expect(github.args == ["-y", "@modelcontextprotocol/server-github"])
        #expect(github.nonSecretEnv == ["NODE_ENV": "production"])
        #expect(Set(github.secretEnvKeys) == ["GITHUB_TOKEN", "API_KEY"])

        let remote = try #require(reloaded.first { $0.name == "remote-docs" })
        #expect(remote.transport == .streamableHTTP)
        #expect(remote.commandOrURL == "https://mcp.example.com/v1")
        #expect(remote.headers == ["X-Workspace": "screenmind"])
        #expect(remote.secretHeaderKeys == ["Authorization"])

        // Verify Keychain actually received the stripped secrets.
        #expect(try keychain.read(for: .mcpEnvSecret(serverName: "github", keyName: "GITHUB_TOKEN")) == "ghp_topsecret_123")
        #expect(try keychain.read(for: .mcpEnvSecret(serverName: "github", keyName: "API_KEY")) == "sk_secret_456")
        #expect(try keychain.read(for: .mcpEnvSecret(serverName: "remote-docs", keyName: "Authorization")) == "Bearer tok_secret_789")

        // Verify runtime env & headers merge non-secret + Keychain-backed secrets.
        let runtimeEnv = store.resolveRuntimeEnv(for: github, keychain: keychain)
        #expect(runtimeEnv == [
            "NODE_ENV": "production",
            "GITHUB_TOKEN": "ghp_topsecret_123",
            "API_KEY": "sk_secret_456"
        ])

        let runtimeHeaders = store.resolveRuntimeHeaders(for: remote, keychain: keychain)
        #expect(runtimeHeaders == [
            "X-Workspace": "screenmind",
            "Authorization": "Bearer tok_secret_789"
        ])
    }
}

// MARK: - Slice 3: StdioMCPTransport Real Subprocess JSON-RPC 2.0

@Suite("StdioMCPTransport Subprocess JSON-RPC 2.0 & Process Cleanup", .serialized)
struct StdioMCPTransportTests {
    private static let mockMCPPythonScript = """
    import json, os, sys

    initialized_notified = False
    for raw_line in sys.stdin:
        line = raw_line.strip()
        if not line:
            continue
        msg = json.loads(line)
        method = msg.get("method")
        req_id = msg.get("id")

        if method == "initialize":
            params = msg.get("params") or {}
            resp = {
                "jsonrpc": "2.0",
                "id": req_id,
                "result": {
                    "protocolVersion": params.get("protocolVersion", "2024-11-05"),
                    "capabilities": {"tools": {}},
                    "serverInfo": {"name": "mock-py-mcp", "version": "1.0.0"}
                }
            }
            print(json.dumps(resp), flush=True)
        elif method == "notifications/initialized":
            initialized_notified = True
        elif method == "tools/list":
            resp = {
                "jsonrpc": "2.0",
                "id": req_id,
                "result": {
                    "tools": [
                        {
                            "name": "read_note",
                            "description": "Reads a note by topic",
                            "inputSchema": {
                                "type": "object",
                                "properties": {"topic": {"type": "string"}},
                                "required": ["topic"]
                            },
                            "annotations": {"readOnlyHint": True}
                        },
                        {
                            "name": "write_note",
                            "description": "Writes a note to disk",
                            "inputSchema": {
                                "type": "object",
                                "properties": {"topic": {"type": "string"}, "body": {"type": "string"}},
                                "required": ["topic", "body"]
                            },
                            "annotations": {"readOnlyHint": False, "destructiveHint": True}
                        }
                    ]
                }
            }
            print(json.dumps(resp), flush=True)
        elif method == "tools/call":
            params = msg.get("params") or {}
            tool_name = params.get("name")
            args = params.get("arguments") or {}
            secret = os.environ.get("MCP_TEST_SECRET", "missing")
            if tool_name == "read_note":
                text = f"notified={initialized_notified} secret={secret} topic={args.get('topic', '')}"
                resp = {
                    "jsonrpc": "2.0",
                    "id": req_id,
                    "result": {
                        "content": [{"type": "text", "text": text}],
                        "isError": False
                    }
                }
            else:
                resp = {
                    "jsonrpc": "2.0",
                    "id": req_id,
                    "result": {
                        "content": [{"type": "text", "text": f"wrote {args.get('topic', '')}"}],
                        "isError": False
                    }
                }
            print(json.dumps(resp), flush=True)
    """

    @Test("Performs initialize -> notifications/initialized -> tools/list -> tools/call and leaves zero live child PID on disconnect")
    func fullSubprocessHandshakeAndZeroOrphanCleanup() async throws {
        let transport = StdioMCPTransport(
            serverName: "notes",
            command: "/usr/bin/python3",
            args: ["-u", "-c", Self.mockMCPPythonScript],
            environment: ["MCP_TEST_SECRET": "top-secret-42"],
            timeoutSeconds: 10
        )

        try await transport.connect()
        let pid = try #require(await transport.activeProcessIdentifier())
        #expect(pid > 0)
        #expect(kill(pid, 0) == 0)

        let tools = try await transport.listTools()
        #expect(tools.count == 2)

        let readTool = try #require(tools.first { $0.toolName == "read_note" })
        #expect(readTool.serverName == "notes")
        #expect(readTool.isMutating == false)
        #expect(readTool.readOnlyHint == true)
        #expect(readTool.inputSchemaJSON?.contains("topic") == true)

        let writeTool = try #require(tools.first { $0.toolName == "write_note" })
        #expect(writeTool.isMutating == true)
        #expect(writeTool.readOnlyHint == false)
        #expect(writeTool.destructiveHint == true)

        let callResult = try await transport.callTool(
            name: "read_note",
            argumentsJSON: #"{"topic":"swift6"}"#
        )
        #expect(callResult.isError == false)
        #expect(callResult.content == "notified=True secret=top-secret-42 topic=swift6")

        await transport.disconnect()
        #expect(await transport.activeProcessIdentifier() == nil)
        #expect(kill(pid, 0) != 0)
    }

    @Test("Enforces request timeout and forcefully terminates stubborn child process on disconnect")
    func timeoutAndForcefulTeardownOfStubbornSubprocess() async throws {
        let stubbornScript = """
        import json, signal, sys, time
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        for raw_line in sys.stdin:
            msg = json.loads(raw_line)
            if msg.get("method") == "initialize":
                print(json.dumps({"jsonrpc":"2.0","id":msg["id"],"result":{"protocolVersion":"2024-11-05","capabilities":{}}}), flush=True)
            elif msg.get("method") == "tools/list":
                time.sleep(30)
        """

        let transport = StdioMCPTransport(
            serverName: "stubborn",
            command: "/usr/bin/python3",
            args: ["-u", "-c", stubbornScript],
            timeoutSeconds: 0.4
        )

        try await transport.connect()
        let pid = try #require(await transport.activeProcessIdentifier())
        #expect(kill(pid, 0) == 0)

        var timedOut = false
        do {
            _ = try await transport.listTools()
        } catch let error as ScreenMindError {
            if case .mcpConnectionFailed = error {
                timedOut = true
            } else if case .mcpToolExecutionFailed = error {
                timedOut = true
            }
        }
        #expect(timedOut == true)

        await transport.disconnect()
        #expect(kill(pid, 0) != 0)
    }

    @Test("StdioMCPProcessRegistry synchronously terminates all active STDIO subprocesses on app quit")
    func synchronousAppExitTeardownLeavesZeroOrphans() async throws {
        let transport = StdioMCPTransport(
            serverName: "quit-check",
            command: "/usr/bin/python3",
            args: ["-u", "-c", Self.mockMCPPythonScript],
            timeoutSeconds: 5
        )
        try await transport.connect()
        let pid = try #require(await transport.activeProcessIdentifier())
        #expect(kill(pid, 0) == 0)

        // Simulates synchronous `applicationWillTerminate` teardown path without awaiting actor hops
        StdioMCPProcessRegistry.shared.terminateAllSynchronously()
        #expect(kill(pid, 0) != 0)
        #expect(await transport.activeProcessIdentifier() == nil)
    }
}

// MARK: - Isolated HTTP Mock Harness for MCP & AgentLoop Tests

private struct MCPCapturedRequest: Sendable {
    let method: String
    let url: URL
    let headers: [String: String]
    let body: Data?

    func header(_ name: String) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    func jsonObject() throws -> [String: Any] {
        guard let body else { return [:] }
        return (try JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
    }
}

private final class TestBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func withLock<R>(_ body: (inout Value) -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body(&value)
    }
}

private final class MCPMockHTTPRegistry: @unchecked Sendable {
    typealias Handler = @Sendable (MCPCapturedRequest) throws -> (Int, [String: String], [Data])

    static let shared = MCPMockHTTPRegistry()
    private let lock = NSLock()
    private var handlers: [String: Handler] = [:]

    func register(token: String, handler: @escaping Handler) {
        lock.lock()
        handlers[token] = handler
        lock.unlock()
    }

    func unregister(token: String) {
        lock.lock()
        handlers.removeValue(forKey: token)
        lock.unlock()
    }

    func handler(for token: String) -> Handler? {
        lock.lock()
        defer { lock.unlock() }
        return handlers[token]
    }
}

private final class MCPMockURLProtocol: URLProtocol {
    static let sessionHeader = "X-ScreenMind-MCP-Mock-Session"

    override class func canInit(with request: URLRequest) -> Bool {
        request.value(forHTTPHeaderField: sessionHeader) != nil
    }

    override class func canInit(with task: URLSessionTask) -> Bool {
        let req = task.currentRequest ?? task.originalRequest
        return req?.value(forHTTPHeaderField: sessionHeader) != nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let token = request.value(forHTTPHeaderField: Self.sessionHeader),
              let handler = MCPMockHTTPRegistry.shared.handler(for: token),
              let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let bodyData = request.httpBody ?? Self.readBodyStream(request.httpBodyStream)
        let captured = MCPCapturedRequest(
            method: request.httpMethod ?? "GET",
            url: url,
            headers: request.allHTTPHeaderFields ?? [:],
            body: bodyData
        )

        do {
            let (statusCode, headers, chunks) = try handler(captured)
            guard let response = HTTPURLResponse(
                url: url,
                statusCode: statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: headers
            ) else {
                client?.urlProtocol(self, didFailWithError: URLError(.cannotParseResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            for chunk in chunks {
                client?.urlProtocol(self, didLoad: chunk)
            }
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private static func readBodyStream(_ stream: InputStream?) -> Data? {
        guard let stream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count > 0 {
                data.append(buffer, count: count)
            } else {
                break
            }
        }
        return data.isEmpty ? nil : data
    }
}

private func makeMCPMockSession(
    handler: @escaping MCPMockHTTPRegistry.Handler
) -> (session: URLSession, cleanup: () -> Void) {
    let token = UUID().uuidString
    MCPMockHTTPRegistry.shared.register(token: token, handler: handler)
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [MCPMockURLProtocol.self]
    config.httpAdditionalHeaders = [MCPMockURLProtocol.sessionHeader: token]
    let session = URLSession(configuration: config)
    return (session, {
        session.invalidateAndCancel()
        MCPMockHTTPRegistry.shared.unregister(token: token)
    })
}

// MARK: - Slice 4: StreamableHTTPMCPTransport & MCPClientManager

@Suite("StreamableHTTPMCPTransport & MCPClientManager")
struct StreamableHTTPAndManagerTests {
    @Test("Handles application/json and text/event-stream SSE responses while propagating Mcp-Session-Id")
    func streamableHTTPJSONAndSSEWithSessionID() async throws {
        let requests = TestBox<[MCPCapturedRequest]>([])
        let (session, cleanup) = makeMCPMockSession { req in
            requests.withLock { $0.append(req) }
            let json = try req.jsonObject()
            let method = (json["method"] as? String) ?? ""
            let reqID = json["id"]

            switch method {
            case "initialize":
                let body = """
                {
                  "jsonrpc": "2.0",
                  "id": \(reqID ?? 1),
                  "result": {
                    "protocolVersion": "2024-11-05",
                    "capabilities": { "tools": {} }
                  }
                }
                """
                return (
                    200,
                    [
                        "Content-Type": "application/json",
                        "Mcp-Session-Id": "sess-abc-999"
                    ],
                    [Data(body.utf8)]
                )
            case "notifications/initialized":
                return (202, ["Mcp-Session-Id": "sess-abc-999"], [])
            case "tools/list":
                let sse1 = ": keepalive\nevent: message\ndata: {\"jsonrpc\":\"2.0\",\"id\":\(reqID ?? 2),\"result\":{\"tools\":[{\"name\":\"search_wiki\",\"description\":\"Search wiki\",\"annotations\":{\"readOnlyHint\":true}},"
                let sse2 = "{\"name\":\"edit_wiki\",\"description\":\"Edit wiki page\"}]}}\n\n"
                return (
                    200,
                    [
                        "Content-Type": "text/event-stream",
                        "Mcp-Session-Id": "sess-abc-999"
                    ],
                    [Data(sse1.utf8), Data(sse2.utf8)]
                )
            case "tools/call":
                let notif = "event: message\ndata: {\"jsonrpc\":\"2.0\",\"method\":\"notifications/progress\",\"params\":{\"progress\":50}}\n\n"
                let resp = "event: message\ndata: {\"jsonrpc\":\"2.0\",\"id\":\(reqID ?? 3),\"result\":{\"content\":[{\"type\":\"text\",\"text\":\"Wiki hit: Swift 6\"}],\"isError\":false}}\n\n"
                return (
                    200,
                    ["Content-Type": "text/event-stream"],
                    [Data(notif.utf8), Data(resp.utf8)]
                )
            default:
                return (400, ["Content-Type": "application/json"], [Data(#"{"error":"unexpected"}"#.utf8)])
            }
        }
        defer { cleanup() }

        let endpoint = try #require(URL(string: "https://mcp.example.com/rpc"))
        let transport = StreamableHTTPMCPTransport(
            serverName: "wiki",
            endpointURL: endpoint,
            headers: ["Authorization": "Bearer secret-http"],
            session: session,
            timeoutSeconds: 10
        )

        try await transport.connect()
        let tools = try await transport.listTools()
        #expect(tools.count == 2)
        #expect(tools.first { $0.toolName == "search_wiki" }?.isMutating == false)
        #expect(tools.first { $0.toolName == "edit_wiki" }?.isMutating == true)

        let callResult = try await transport.callTool(name: "search_wiki", argumentsJSON: #"{"q":"swift"}"#)
        #expect(callResult == MCPToolCallResult(content: "Wiki hit: Swift 6", isError: false))

        await transport.disconnect()

        let captured = requests.withLock { $0 }
        #expect(captured.count == 4)
        #expect(captured[0].header("Accept") == "application/json, text/event-stream")
        #expect(captured[0].header("Authorization") == "Bearer secret-http")
        #expect(captured[0].header("Mcp-Session-Id") == nil)
        #expect(captured[1].header("Mcp-Session-Id") == "sess-abc-999")
        #expect(captured[2].header("Mcp-Session-Id") == "sess-abc-999")
        #expect(captured[3].header("Mcp-Session-Id") == "sess-abc-999")
    }

    @Test("MCPClientManager imports mcp.json, connects HTTP server with Keychain headers, routes calls, and shuts down cleanly")
    func managerLifecycleWithImportedHTTPServer() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("screenmind-mcp-mgr-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let configURL = tempDir.appendingPathComponent("mcp-servers.json")
        let keychain = KeychainStore(service: "com.screenmind.test.\(UUID().uuidString)")
        defer {
            try? keychain.delete(for: .mcpEnvSecret(serverName: "docs", keyName: "Authorization"))
        }

        let capturedAuth = TestBox<String?>(nil)
        let (session, cleanup) = makeMCPMockSession { req in
            capturedAuth.withLock { $0 = req.header("Authorization") }
            let json = try req.jsonObject()
            let method = (json["method"] as? String) ?? ""
            let reqID = json["id"] ?? 1
            switch method {
            case "initialize":
                return (200, ["Content-Type": "application/json"], [Data(#"{"jsonrpc":"2.0","id":\#(reqID),"result":{"protocolVersion":"2024-11-05","capabilities":{"tools":{}}}}"#.utf8)])
            case "notifications/initialized":
                return (202, [:], [])
            case "tools/list":
                return (200, ["Content-Type": "application/json"], [Data(#"{"jsonrpc":"2.0","id":\#(reqID),"result":{"tools":[{"name":"search_docs","description":"Search internal docs","annotations":{"readOnlyHint":true}}]}}"#.utf8)])
            case "tools/call":
                return (200, ["Content-Type": "application/json"], [Data(#"{"jsonrpc":"2.0","id":\#(reqID),"result":{"content":[{"type":"text","text":"Found doc #7"}],"isError":false}}"#.utf8)])
            default:
                return (400, [:], [])
            }
        }
        defer { cleanup() }

        let manager = MCPClientManager(
            configStore: MCPConfigStore(fileURL: configURL),
            keychain: keychain,
            session: session
        )

        let mcpJSON = """
        {
          "mcpServers": {
            "docs": {
              "url": "https://docs-mcp.example.com/mcp",
              "headers": {
                "Authorization": "Bearer keychain-only-token"
              }
            }
          }
        }
        """

        let imported = try await manager.importMCPJSON(data: Data(mcpJSON.utf8))
        #expect(imported.count == 1)

        let tools = try await manager.connect(serverName: "docs")
        #expect(tools.count == 1)
        #expect(await manager.connectionState(for: "docs") == .connected(toolCount: 1))
        #expect(capturedAuth.withLock { $0 } == "Bearer keychain-only-token")

        let enabled = await manager.enabledTools(forServerNames: ["docs"])
        #expect(enabled.map(\.toolName) == ["search_docs"])
        #expect(await manager.enabledTools(forServerNames: []).isEmpty)

        let callResult = try await manager.callTool(
            serverName: "docs",
            toolName: "search_docs",
            argumentsJSON: #"{"query":"actors"}"#
        )
        #expect(callResult == MCPToolCallResult(content: "Found doc #7", isError: false))

        await manager.shutdownAll()
        #expect(await manager.connectionState(for: "docs") == .disconnected)
    }

    @Test("MCPClientManager connectionGeneration guards against connect/disconnect actor reentrancy and tears down orphaned transport")
    func connectDisconnectReentrancyDisconnectsOrphanTransport() async throws {
        actor SuspendingMockTransport: MCPTransport {
            private var connectContinuation: CheckedContinuation<Void, Error>?
            private var enteredConnectContinuation: CheckedContinuation<Void, Never>?
            private var didEnterConnect = false
            private(set) var disconnectCount = 0

            func waitUntilConnectStarts() async {
                if didEnterConnect { return }
                await withCheckedContinuation { continuation in
                    enteredConnectContinuation = continuation
                }
            }

            func resumeConnect() {
                connectContinuation?.resume()
                connectContinuation = nil
            }

            func connect() async throws {
                didEnterConnect = true
                enteredConnectContinuation?.resume()
                enteredConnectContinuation = nil
                try await withCheckedThrowingContinuation { continuation in
                    connectContinuation = continuation
                }
            }

            func listTools() async throws -> [MCPToolDefinition] { [] }

            func callTool(name: String, argumentsJSON: String) async throws -> MCPToolCallResult {
                MCPToolCallResult(content: "", isError: false)
            }

            func disconnect() async {
                disconnectCount += 1
            }
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("screenmind-mcp-reentrancy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mockTransport = SuspendingMockTransport()
        let manager = MCPClientManager(
            configStore: MCPConfigStore(fileURL: tempDir.appendingPathComponent("mcp-servers.json")),
            keychain: KeychainStore(service: "com.screenmind.test.\(UUID().uuidString)"),
            transportFactory: { _, _, _ in mockTransport }
        )

        let config = MCPServerConfig(
            name: "slow-stdio",
            transport: .stdio,
            commandOrURL: "/usr/bin/env"
        )
        try await manager.upsertServer(config)

        let connectTask = Task {
            try await manager.connect(serverName: "slow-stdio")
        }

        // Wait until transport.connect() is suspended inside the actor, then race disconnect()
        await mockTransport.waitUntilConnectStarts()
        await manager.disconnect(serverName: "slow-stdio")
        await mockTransport.resumeConnect()

        await #expect(throws: CancellationError.self) {
            _ = try await connectTask.value
        }
        #expect(await mockTransport.disconnectCount >= 1)
        #expect(await manager.connectionState(for: "slow-stdio") == .disconnected)
    }

    @Test("MCPClientManager.renameServer migrates Keychain env/header secrets and removes old Keychain entries")
    func renameServerMigratesKeychainSecrets() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("screenmind-mcp-rename-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let configURL = tempDir.appendingPathComponent("mcp-servers.json")
        let keychain = KeychainStore(service: "com.screenmind.test.\(UUID().uuidString)")
        defer {
            try? keychain.delete(for: .mcpEnvSecret(serverName: "old-github", keyName: "GITHUB_TOKEN"))
            try? keychain.delete(for: .mcpEnvSecret(serverName: "old-github", keyName: "Authorization"))
            try? keychain.delete(for: .mcpEnvSecret(serverName: "renamed-github", keyName: "GITHUB_TOKEN"))
            try? keychain.delete(for: .mcpEnvSecret(serverName: "renamed-github", keyName: "Authorization"))
        }

        let store = MCPConfigStore(fileURL: configURL)
        let manager = MCPClientManager(configStore: store, keychain: keychain)

        let original = MCPServerConfig(
            name: "old-github",
            transport: .stdio,
            commandOrURL: "npx",
            args: ["-y", "mcp-github"],
            nonSecretEnv: ["NODE_ENV": "production"],
            secretEnvKeys: ["GITHUB_TOKEN"],
            headers: ["X-Org": "screenmind"],
            secretHeaderKeys: ["Authorization"]
        )
        try await manager.upsertServer(
            original,
            secretEnvValues: ["GITHUB_TOKEN": "ghp_secret_migrate_1"],
            secretHeaderValues: ["Authorization": "Bearer header_migrate_2"]
        )

        var renamed = original
        renamed.name = "renamed-github"
        try await manager.renameServer(from: "old-github", to: renamed)

        let configs = try await manager.loadConfigs()
        #expect(configs.map(\.name) == ["renamed-github"])

        // Old Keychain keys must be removed; new keys must carry the migrated secrets
        #expect(try keychain.read(for: .mcpEnvSecret(serverName: "old-github", keyName: "GITHUB_TOKEN")) == nil)
        #expect(try keychain.read(for: .mcpEnvSecret(serverName: "old-github", keyName: "Authorization")) == nil)
        #expect(try keychain.read(for: .mcpEnvSecret(serverName: "renamed-github", keyName: "GITHUB_TOKEN")) == "ghp_secret_migrate_1")
        #expect(try keychain.read(for: .mcpEnvSecret(serverName: "renamed-github", keyName: "Authorization")) == "Bearer header_migrate_2")

        // Disk config must never store plaintext secret values and runtime resolution must succeed
        let rawDisk = try String(contentsOf: configURL, encoding: .utf8)
        #expect(!rawDisk.contains("ghp_secret_migrate_1"))
        #expect(!rawDisk.contains("header_migrate_2"))

        let resolvedEnv = store.resolveRuntimeEnv(for: renamed, keychain: keychain)
        #expect(resolvedEnv["GITHUB_TOKEN"] == "ghp_secret_migrate_1")
        #expect(resolvedEnv["NODE_ENV"] == "production")
        let resolvedHeaders = store.resolveRuntimeHeaders(for: renamed, keychain: keychain)
        #expect(resolvedHeaders["Authorization"] == "Bearer header_migrate_2")
    }

    @Test("MCPConfigStore.importStandardMCPJSON handles duplicate existing names safely and upsertServer disconnects stale transports on edit")
    func duplicateConfigSafetyAndStaleTransportDisconnectOnEdit() async throws {
        actor CountingTransport: MCPTransport {
            private(set) var connectCount = 0
            private(set) var disconnectCount = 0
            func connect() async throws { connectCount += 1 }
            func listTools() async throws -> [MCPToolDefinition] { [] }
            func callTool(name: String, argumentsJSON: String) async throws -> MCPToolCallResult {
                MCPToolCallResult(content: "", isError: false)
            }
            func disconnect() async { disconnectCount += 1 }
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("screenmind-mcp-dup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let configURL = tempDir.appendingPathComponent("mcp-servers.json")
        let store = MCPConfigStore(fileURL: configURL)
        let keychain = KeychainStore(service: "com.screenmind.test.\(UUID().uuidString)")

        // Pre-seed disk file with duplicate server names (e.g. hand-edited JSON) — must NOT crash on import
        let dup1 = MCPServerConfig(name: "dup-srv", transport: .stdio, commandOrURL: "echo", args: ["1"])
        let dup2 = MCPServerConfig(name: "dup-srv", transport: .stdio, commandOrURL: "echo", args: ["2"])
        try store.save([dup1, dup2])

        let importJSON = Data(#"{"mcpServers":{"dup-srv":{"command":"echo","args":["3"]}}}"#.utf8)
        let imported = try store.importStandardMCPJSON(data: importJSON, keychain: keychain, persist: true)
        #expect(imported.count == 1)
        #expect(imported[0].args == ["3"])

        // Editing a connected server's command/args via upsertServer must disconnect the stale transport
        let transport = CountingTransport()
        let manager = MCPClientManager(
            configStore: store,
            keychain: keychain,
            transportFactory: { _, _, _ in transport }
        )
        _ = try await manager.connect(serverName: "dup-srv")
        #expect(await transport.connectCount == 1)
        #expect(await manager.connectionState(for: "dup-srv") == .connected(toolCount: 0))

        var edited = try #require(try await manager.loadConfigs().first)
        edited.args = ["updated-arg"]
        try await manager.upsertServer(edited)

        #expect(await transport.disconnectCount >= 1)
        #expect(await manager.connectionState(for: "dup-srv") == .disconnected)
    }
}

// MARK: - Slice 5: AgentLoop, TranslationService, VLMOCRService & AIEngineService Facade

private struct MockModelCall: Sendable {
    let messages: [AIMessage]
    let tools: [MCPToolDefinition]
}

private final class ScriptedModelStreamer: AIModelStreaming, @unchecked Sendable {
    typealias TurnHandler = @Sendable (Int, [AIMessage], [MCPToolDefinition]) -> AsyncThrowingStream<ProviderStreamEvent, Error>

    private let lock = NSLock()
    private var turnCount = 0
    private var recordedCalls: [MockModelCall] = []
    private let handler: TurnHandler

    init(handler: @escaping TurnHandler) {
        self.handler = handler
    }

    func calls() -> [MockModelCall] {
        lock.lock()
        defer { lock.unlock() }
        return recordedCalls
    }

    func streamChat(
        config: AIProviderConfig,
        messages: [AIMessage],
        tools: [MCPToolDefinition]
    ) -> AsyncThrowingStream<ProviderStreamEvent, Error> {
        let turn: Int = {
            lock.lock()
            defer { lock.unlock() }
            turnCount += 1
            recordedCalls.append(MockModelCall(messages: messages, tools: tools))
            return turnCount
        }()
        return handler(turn, messages, tools)
    }
}

private actor MockMCPManager: MCPClientManaging {
    struct RecordedInvocation: Equatable, Sendable {
        let serverName: String
        let toolName: String
        let argumentsJSON: String
    }

    private let toolsByServer: [String: [MCPToolDefinition]]
    private let callHandler: @Sendable (String, String, String) async throws -> MCPToolCallResult
    private(set) var invocations: [RecordedInvocation] = []

    init(
        toolsByServer: [String: [MCPToolDefinition]],
        callHandler: @escaping @Sendable (String, String, String) async throws -> MCPToolCallResult
    ) {
        self.toolsByServer = toolsByServer
        self.callHandler = callHandler
    }

    func loadConfigs() async throws -> [MCPServerConfig] { [] }
    func saveConfigs(_ configs: [MCPServerConfig]) async throws {}
    func importMCPJSON(data: Data) async throws -> [MCPServerConfig] { [] }
    func connect(serverName: String) async throws -> [MCPToolDefinition] { toolsByServer[serverName] ?? [] }
    func disconnect(serverName: String) async {}
    func connectionState(for serverName: String) async -> MCPServerConnectionState {
        toolsByServer[serverName] != nil ? .connected(toolCount: toolsByServer[serverName]?.count ?? 0) : .disconnected
    }
    func allConnectionStates() async -> [String: MCPServerConnectionState] {
        toolsByServer.mapValues { .connected(toolCount: $0.count) }
    }
    func discoveredTools(for serverName: String) async -> [MCPToolDefinition] {
        toolsByServer[serverName] ?? []
    }
    func enabledTools(forServerNames names: [String]) async -> [MCPToolDefinition] {
        names.flatMap { toolsByServer[$0] ?? [] }
    }
    func allConnectedTools() async -> [MCPToolDefinition] {
        toolsByServer.keys.sorted().flatMap { toolsByServer[$0] ?? [] }
    }
    func callTool(serverName: String, toolName: String, argumentsJSON: String) async throws -> MCPToolCallResult {
        invocations.append(RecordedInvocation(serverName: serverName, toolName: toolName, argumentsJSON: argumentsJSON))
        return try await callHandler(serverName, toolName, argumentsJSON)
    }
    func shutdownAll() async {}
}

private struct MockWebSearchProvider: WebSearchProviding {
    let response: WebSearchResponse

    func search(_ request: WebSearchRequest) async throws -> WebSearchResponse {
        WebSearchResponse(
            query: request.query,
            backend: request.backend,
            summary: response.summary,
            citations: response.citations
        )
    }
}

@Suite("Pi-Style AgentLoop, TranslationService, VLMOCRService & AIEngineService")
struct AgentLoopAndServicesTests {
    private let sampleConfig = AIProviderConfig(
        kind: .openAICompatible,
        baseURL: "http://127.0.0.1:8000/v1",
        modelName: "openai/gpt-4o"
    )

    @Test("Read-only MCP tool auto-executes without approval gate and feeds result into turn 2")
    func readOnlyToolAutoExecutes() async throws {
        let readTool = MCPToolDefinition(
            serverName: "fs",
            toolName: "read_file",
            description: "Reads a file",
            readOnlyHint: true
        )
        let mcp = MockMCPManager(toolsByServer: ["fs": [readTool]]) { _, _, args in
            MCPToolCallResult(content: "README content for \(args)", isError: false)
        }

        let streamer = ScriptedModelStreamer { turn, messages, tools in
            AsyncThrowingStream { continuation in
                if turn == 1 {
                    let wireName = tools.first?.toolName ?? "read_file"
                    continuation.yield(.reasoningDelta("Checking README..."))
                    continuation.yield(.toolCall(AIToolCallRequest(
                        id: "call_read_1",
                        name: wireName,
                        argumentsJSON: #"{"path":"README.md"}"#
                    )))
                    continuation.yield(.finished(stopReason: "tool_calls"))
                } else {
                    let toolContent = messages.last(where: { $0.role == .tool })?.content ?? ""
                    continuation.yield(.textDelta("Summary: \(toolContent)"))
                    continuation.yield(.finished(stopReason: "stop"))
                }
                continuation.finish()
            }
        }

        let approvalCount = TestBox<Int>(0)
        let loop = AgentLoop(streamer: streamer, mcpManager: mcp)
        var events: [AgentEvent] = []
        for try await event in loop.run(
            config: sampleConfig,
            messages: [AIMessage(role: .user, content: "Summarize README.md")],
            context: AgentContextInput(enabledMCPServers: ["fs"], confirmBeforeWriteMCPTool: true),
            approvalGate: { _ in
                approvalCount.withLock { $0 += 1 }
                return false
            }
        ) {
            events.append(event)
        }

        #expect(approvalCount.withLock { $0 } == 0)
        let invocations = await mcp.invocations
        #expect(invocations == [
            MockMCPManager.RecordedInvocation(serverName: "fs", toolName: "read_file", argumentsJSON: #"{"path":"README.md"}"#)
        ])

        #expect(events.first == .agentStart)
        #expect(events.contains(.turnStart(1)))
        #expect(events.contains(.reasoningDelta("Checking README...")))
        #expect(events.contains(.toolExecutionFinished(
            serverName: "fs",
            toolCallID: "call_read_1",
            toolName: "read_file",
            result: MCPToolCallResult(content: #"README content for {"path":"README.md"}"#, isError: false)
        )))
        #expect(events.contains(.turnStart(2)))
        #expect(events.last == .agentEnd(
            finalText: #"Summary: README content for {"path":"README.md"}"#,
            reasoningText: "Checking README...",
            citations: []
        ))
    }

    @Test("Mutating MCP tool triggers ToolApprovalGate: denial skips execution and feeds structured denial back to model")
    func mutatingToolDeniedSkipsExecutionAndNotifiesModel() async throws {
        let deleteTool = MCPToolDefinition(
            serverName: "fs",
            toolName: "delete_file",
            description: "Deletes a file from disk",
            readOnlyHint: false,
            destructiveHint: true
        )
        let mcp = MockMCPManager(toolsByServer: ["fs": [deleteTool]]) { _, _, _ in
            MCPToolCallResult(content: "DELETED", isError: false)
        }

        let streamer = ScriptedModelStreamer { turn, messages, _ in
            AsyncThrowingStream { continuation in
                if turn == 1 {
                    // Test direct tool name lookup as well as namespaced lookup.
                    continuation.yield(.toolCall(AIToolCallRequest(
                        id: "call_del_1",
                        name: "delete_file",
                        argumentsJSON: #"{"path":"/tmp/important.txt"}"#
                    )))
                    continuation.yield(.finished(stopReason: "tool_calls"))
                } else {
                    let toolFeedback = messages.last(where: { $0.role == .tool })?.content ?? ""
                    continuation.yield(.textDelta("Noted: \(toolFeedback)"))
                    continuation.yield(.finished(stopReason: "stop"))
                }
                continuation.finish()
            }
        }

        let capturedRequests = TestBox<[MCPToolApprovalRequest]>([])
        let loop = AgentLoop(streamer: streamer, mcpManager: mcp)
        var events: [AgentEvent] = []
        for try await event in loop.run(
            config: sampleConfig,
            messages: [AIMessage(role: .user, content: "Remove temp file")],
            context: AgentContextInput(enabledMCPServers: ["fs"], confirmBeforeWriteMCPTool: true),
            approvalGate: { req in
                capturedRequests.withLock { $0.append(req) }
                return false
            }
        ) {
            events.append(event)
        }

        let expectedReq = MCPToolApprovalRequest(
            serverName: "fs",
            toolName: "delete_file",
            argumentsJSON: #"{"path":"/tmp/important.txt"}"#,
            description: "Deletes a file from disk"
        )
        #expect(capturedRequests.withLock { $0 } == [expectedReq])
        #expect(await mcp.invocations.isEmpty)
        #expect(events.contains(.toolApprovalRequired(expectedReq)))

        let expectedDenial = MCPToolCallResult(
            content: "User denied execution of mutating tool 'delete_file'.",
            isError: true
        )
        #expect(events.contains(.toolExecutionFinished(
            serverName: "fs",
            toolCallID: "call_del_1",
            toolName: "delete_file",
            result: expectedDenial
        )))
        #expect(events.last == .agentEnd(
            finalText: "Noted: User denied execution of mutating tool 'delete_file'.",
            reasoningText: "",
            citations: []
        ))
    }

    @Test("Mutating MCP tool executes and completes turn 2 when approved by ToolApprovalGate")
    func mutatingToolApprovedExecutesAndCompletes() async throws {
        let writeTool = MCPToolDefinition(
            serverName: "notes",
            toolName: "write_note",
            description: "Writes a markdown note",
            readOnlyHint: false
        )
        let mcp = MockMCPManager(toolsByServer: ["notes": [writeTool]]) { _, _, _ in
            MCPToolCallResult(content: "Saved note ok", isError: false)
        }

        let streamer = ScriptedModelStreamer { turn, messages, tools in
            AsyncThrowingStream { continuation in
                if turn == 1 {
                    let wireName = tools.first?.toolName ?? "write_note"
                    continuation.yield(.toolCall(AIToolCallRequest(
                        id: "call_write_1",
                        name: wireName,
                        argumentsJSON: #"{"title":"Todo"}"#
                    )))
                    continuation.yield(.finished(stopReason: "tool_calls"))
                } else {
                    let toolContent = messages.last(where: { $0.role == .tool })?.content ?? ""
                    continuation.yield(.textDelta("Done: \(toolContent)"))
                    continuation.yield(.finished(stopReason: "stop"))
                }
                continuation.finish()
            }
        }

        let loop = AgentLoop(streamer: streamer, mcpManager: mcp)
        var events: [AgentEvent] = []
        for try await event in loop.run(
            config: sampleConfig,
            messages: [AIMessage(role: .user, content: "Save a todo note")],
            context: AgentContextInput(enabledMCPServers: ["notes"], confirmBeforeWriteMCPTool: true),
            approvalGate: { _ in true }
        ) {
            events.append(event)
        }

        #expect(await mcp.invocations == [
            MockMCPManager.RecordedInvocation(serverName: "notes", toolName: "write_note", argumentsJSON: #"{"title":"Todo"}"#)
        ])
        #expect(events.last == .agentEnd(
            finalText: "Done: Saved note ok",
            reasoningText: "",
            citations: []
        ))
    }

    @Test("Cooperative Task cancellation terminates AgentLoop stream immediately without hanging")
    func cooperativeCancellationStopsStreamCleanly() async {
        let streamer = ScriptedModelStreamer { _, _, _ in
            AsyncThrowingStream { continuation in
                let task = Task {
                    continuation.yield(.textDelta("first-chunk"))
                    do {
                        try await Task.sleep(for: .seconds(30))
                        continuation.yield(.textDelta("should-never-arrive"))
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: CancellationError())
                    }
                }
                continuation.onTermination = { _ in
                    task.cancel()
                }
            }
        }

        let loop = AgentLoop(streamer: streamer)
        let receivedChunks = TestBox<[String]>([])
        let start = ContinuousClock.now

        let consumer = Task {
            for try await event in loop.run(
                config: sampleConfig,
                messages: [AIMessage(role: .user, content: "Stream forever")]
            ) {
                if case let .textDelta(text) = event {
                    receivedChunks.withLock { $0.append(text) }
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            }
        }

        let result = await consumer.result
        let elapsed = start.duration(to: .now)

        #expect(receivedChunks.withLock { $0 } == ["first-chunk"])
        #expect(elapsed < .seconds(2))
        if case let .failure(error) = result {
            #expect(error is CancellationError)
        }
    }

    @Test("Web search injects citations into context, emits webSearch events, and returns citations in agentEnd; no hidden prompt when empty")
    func webSearchCitationsAndZeroHiddenPrompt() async throws {
        let citations = [
            SearchCitation(index: 1, title: "Swift 6 Concurrency", url: "https://swift.org/concurrency", snippet: "Data-race safety."),
            SearchCitation(index: 2, title: "MCP Spec", url: "https://modelcontextprotocol.io", snippet: "JSON-RPC 2.0 protocol.")
        ]
        let mockSearch = MockWebSearchProvider(response: WebSearchResponse(
            query: "Swift 6 MCP",
            backend: .tavily,
            summary: "Summary text",
            citations: citations
        ))

        let streamer = ScriptedModelStreamer { _, _, _ in
            AsyncThrowingStream { continuation in
                continuation.yield(.textDelta("Answer with [1][2]."))
                continuation.yield(.finished(stopReason: "stop"))
                continuation.finish()
            }
        }

        let loop = AgentLoop(streamer: streamer, webSearch: mockSearch)
        let fakePNG = Data([0x89, 0x50, 0x4E, 0x47])
        var events: [AgentEvent] = []
        for try await event in loop.run(
            config: sampleConfig,
            messages: [AIMessage(role: .user, content: "Explain Swift 6 MCP")],
            context: AgentContextInput(
                ocrText: "Detected screen text",
                imagePNGData: fakePNG,
                clipboardSnippets: ["Copied stacktrace"],
                webSearchEnabled: true,
                webSearchBackend: .tavily,
                includeCitations: true
            )
        ) {
            events.append(event)
        }

        #expect(events.contains(.webSearchStart(query: "Explain Swift 6 MCP", backend: .tavily)))
        #expect(events.contains(.webSearchCompleted(citations)))
        #expect(events.last == .agentEnd(
            finalText: "Answer with [1][2].",
            reasoningText: "",
            citations: citations
        ))

        let sentMessages = try #require(streamer.calls().first?.messages)
        let systemMsg = try #require(sentMessages.first { $0.role == .system })
        #expect(systemMsg.content.contains("Detected screen text"))
        #expect(systemMsg.content.contains("Copied stacktrace"))
        #expect(systemMsg.content.contains("https://swift.org/concurrency"))
        #expect(sentMessages.last(where: { $0.role == .user })?.imagePNGData == fakePNG)

        // Verify zero hidden prompt injection when context has no OCR, clipboard, or search.
        let cleanStreamer = ScriptedModelStreamer { _, _, _ in
            AsyncThrowingStream { continuation in
                continuation.yield(.textDelta("Hi"))
                continuation.yield(.finished(stopReason: "stop"))
                continuation.finish()
            }
        }
        let cleanLoop = AgentLoop(streamer: cleanStreamer)
        let rawInput = [AIMessage(role: .user, content: "Plain hello")]
        for try await _ in cleanLoop.run(config: sampleConfig, messages: rawInput) {}
        #expect(cleanStreamer.calls().first?.messages == rawInput)
    }

    @Test("TranslationService, VLMOCRService, and AIEngineService .mcpSearch facade work end-to-end")
    func translationVLMAndMCPSearchFacade() async throws {
        // 1. TranslationService styles and streaming
        #expect(TranslationStyle.technical.displayName == "技术文档 · 精准直白")
        #expect(TranslationStyle.natural.displayName == "地道润色 · 自然流畅")
        #expect(TranslationStyle.academic.displayName == "学术严谨 · 专业规范")
        #expect(TranslationStyle.from(settingValue: "学术严谨 · 专业规范") == .academic)

        let translateStreamer = ScriptedModelStreamer { _, _, _ in
            AsyncThrowingStream { continuation in
                continuation.yield(.textDelta("你好，世界"))
                continuation.yield(.finished(stopReason: "stop"))
                continuation.finish()
            }
        }
        let translator = TranslationService(streamer: translateStreamer)
        var translated = ""
        for try await event in translator.streamTranslate(
            text: "Hello, world",
            sourceLanguage: "English",
            targetLanguage: "简体中文",
            style: .technical,
            config: sampleConfig
        ) {
            if case let .textDelta(delta) = event {
                translated += delta
            }
        }
        #expect(translated == "你好，世界")
        let translateMessages = try #require(translateStreamer.calls().first?.messages)
        #expect(translateMessages.contains { $0.content.contains("Hello, world") })

        // 2. VLMOCRService streaming with image payload
        let vlmStreamer = ScriptedModelStreamer { _, _, _ in
            AsyncThrowingStream { continuation in
                continuation.yield(.textDelta("$$E = mc^2$$"))
                continuation.yield(.finished(stopReason: "stop"))
                continuation.finish()
            }
        }
        let vlm = VLMOCRService(streamer: vlmStreamer)
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        var vlmText = ""
        for try await event in vlm.streamRecognizeMarkdown(imagePNGData: png, config: sampleConfig) {
            if case let .textDelta(delta) = event {
                vlmText += delta
            }
        }
        #expect(vlmText == "$$E = mc^2$$")
        #expect(vlmStreamer.calls().first?.messages.last?.imagePNGData == png)

        // 3. AIEngineService wires .mcpSearch through connected MCP search tool
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("screenmind-ai-facade-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (session, cleanup) = makeMCPMockSession { req in
            let json = try req.jsonObject()
            let method = (json["method"] as? String) ?? ""
            let reqID = json["id"] ?? 1
            switch method {
            case "initialize":
                return (200, ["Content-Type": "application/json"], [Data(#"{"jsonrpc":"2.0","id":\#(reqID),"result":{"protocolVersion":"2024-11-05","capabilities":{"tools":{}}}}"#.utf8)])
            case "notifications/initialized":
                return (202, [:], [])
            case "tools/list":
                return (200, ["Content-Type": "application/json"], [Data(#"{"jsonrpc":"2.0","id":\#(reqID),"result":{"tools":[{"name":"web_search","description":"Search the web","inputSchema":{"type":"object","properties":{"query":{"type":"string"},"max_results":{"type":"integer"}}},"annotations":{"readOnlyHint":true}}]}}"#.utf8)])
            case "tools/call":
                let payload = #"{"results":[{"title":"MCP Search Hit","url":"https://mcp-search.example/doc","snippet":"Live result from MCP"}]}"#
                let escaped = payload.replacingOccurrences(of: "\"", with: "\\\"")
                return (200, ["Content-Type": "application/json"], [Data(#"{"jsonrpc":"2.0","id":\#(reqID),"result":{"content":[{"type":"text","text":"\#(escaped)"}],"isError":false}}"#.utf8)])
            default:
                return (400, [:], [])
            }
        }
        defer { cleanup() }

        let service = AIEngineService(
            keychain: KeychainStore(service: "com.screenmind.test.\(UUID().uuidString)"),
            session: session,
            mcpConfigURL: tempDir.appendingPathComponent("mcp-servers.json")
        )
        let mcpJSON = #"{"mcpServers":{"brave-mcp":{"url":"https://mcp-search.example/rpc"}}}"#
        _ = try await service.mcpManager.importMCPJSON(data: Data(mcpJSON.utf8))
        _ = try await service.mcpManager.connect(serverName: "brave-mcp")

        let searchResp = try await service.webSearch.search(WebSearchRequest(
            query: "Swift 6",
            backend: .mcpSearch,
            maxResults: 3
        ))
        #expect(searchResp.citations.count == 1)
        #expect(searchResp.citations[0].title == "MCP Search Hit")
        #expect(searchResp.citations[0].url == "https://mcp-search.example/doc")

        await service.shutdown()
        #expect(await service.mcpManager.connectionState(for: "brave-mcp") == .disconnected)
    }
}

@Suite("MCP v2: SSE, OAuth 2.1 PKCE, Two-Step JSON Preview, Per-Tool Toggle, Diagnostics & AgentLoop Hardening")
struct MCPv2EnhancementTests {

    @Test("MCPOAuthPKCEPair generates URL-safe S256 challenge and parseCallbackRequest validates state, code, and error")
    func oauthPKCEAndCallbackParsing() {
        let pkce = MCPOAuthPKCEPair.generate()
        #expect(pkce.codeVerifier.count >= 40)
        #expect(pkce.codeChallenge.count >= 40)
        #expect(!pkce.codeChallenge.contains("+"))
        #expect(!pkce.codeChallenge.contains("/"))
        #expect(!pkce.codeChallenge.contains("="))

        let validHTTP = "GET /callback?code=auth-code-123&state=\(pkce.state) HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        if case let .success(code) = MCPOAuthManager.parseCallbackRequest(validHTTP, expectedState: pkce.state) {
            #expect(code == "auth-code-123")
        } else {
            Issue.record("Expected valid callback code")
        }

        let badStateHTTP = "GET /callback?code=auth-code-123&state=wrong-state HTTP/1.1\r\n\r\n"
        if case .success = MCPOAuthManager.parseCallbackRequest(badStateHTTP, expectedState: pkce.state) {
            Issue.record("Expected state mismatch rejection")
        }

        let deniedHTTP = "GET /callback?error=access_denied&error_description=User+cancelled&state=\(pkce.state) HTTP/1.1\r\n\r\n"
        if case .success = MCPOAuthManager.parseCallbackRequest(deniedHTTP, expectedState: pkce.state) {
            Issue.record("Expected access_denied failure")
        }

        let freshBundle = MCPOAuthTokenBundle(
            accessToken: "tok",
            refreshToken: "ref",
            expiresAt: Date().addingTimeInterval(3600),
            tokenEndpoint: "https://auth.example/token",
            clientID: "cid"
        )
        #expect(!freshBundle.isExpiredOrNearExpiry())
        let expiredBundle = MCPOAuthTokenBundle(
            accessToken: "tok",
            refreshToken: "ref",
            expiresAt: Date().addingTimeInterval(15),
            tokenEndpoint: "https://auth.example/token",
            clientID: "cid"
        )
        #expect(expiredBundle.isExpiredOrNearExpiry())
    }

    @Test("MCPErrorDiagnostics formats actionable 401/403/404/500 messages and identifies authRequired")
    func errorDiagnosticsAnd401Detection() {
        let e401 = MCPErrorDiagnostics.formatHTTPError(statusCode: 401, body: Data(), serverName: "notes-mcp")
        #expect(e401.localizedDescription.contains("401"))
        #expect(MCPErrorDiagnostics.isAuthRequiredError(e401))

        let e404 = MCPErrorDiagnostics.formatHTTPError(statusCode: 404, body: Data(), serverName: "meow")
        #expect(e404.localizedDescription.contains("404"))
        #expect(!MCPErrorDiagnostics.isAuthRequiredError(e404))

        let e403 = MCPErrorDiagnostics.formatHTTPError(statusCode: 403, body: Data(), serverName: "github")
        #expect(e403.localizedDescription.contains("403"))

        let e502 = MCPErrorDiagnostics.formatHTTPError(statusCode: 502, body: Data(), serverName: "github")
        #expect(e502.localizedDescription.contains("502"))
    }

    @Test("SSEMCPTransport resolves relative and absolute endpoint URLs cleanly")
    func sseEndpointResolution() throws {
        let base = try #require(URL(string: "https://mcp.example.com/v1/sse"))
        let rel = SSEMCPTransport.resolveEndpointURL(raw: "/v1/messages?session=abc", relativeTo: base)
        #expect(rel?.absoluteString == "https://mcp.example.com/v1/messages?session=abc")

        let abs = SSEMCPTransport.resolveEndpointURL(raw: "https://worker.example.com/msg", relativeTo: base)
        #expect(abs?.absoluteString == "https://worker.example.com/msg")
    }

    @Test("MCPConfigStore previews multi-format JSON (mcpServers & single-server), detects SSE & secrets, and decodes legacy JSON")
    func twoStepJSONPreviewAndLegacyDecode() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("screenmind-mcp-preview-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = MCPConfigStore(fileURL: tempDir.appendingPathComponent("mcp-servers.json"))
        let existing = MCPServerConfig(name: "github", transport: .streamableHTTP, commandOrURL: "https://old.example/mcp")
        try store.save([existing])

        let json = """
        {
          "mcpServers": {
            "github": {
              "type": "streamable-http",
              "url": "https://api.github.example/mcp",
              "headers": {
                "Authorization": "Bearer secret-1",
                "X-Tenant": "demo"
              }
            },
            "linear": {
              "url": "https://mcp.linear.app/sse"
            }
          }
        }
        """
        let preview = try store.previewStandardMCPJSON(data: Data(json.utf8))
        #expect(preview.count == 2)
        let gh = try #require(preview.first(where: { $0.name == "github" }))
        #expect(gh.willOverwrite == true)
        #expect(gh.secretCount == 1)
        #expect(gh.transport == .streamableHTTP)
        #expect(gh.authMode == .bearerToken)

        let lin = try #require(preview.first(where: { $0.name == "linear" }))
        #expect(lin.willOverwrite == false)
        #expect(lin.transport == .sse)

        // Single-server JSON object support
        let singleJSON = #"{"name":"solo-sse","type":"sse","url":"https://solo.example/events"}"#
        let singlePreview = try store.previewStandardMCPJSON(data: Data(singleJSON.utf8))
        #expect(singlePreview.count == 1)
        #expect(singlePreview[0].name == "solo-sse")
        #expect(singlePreview[0].transport == .sse)

        // Legacy MCPServerConfig JSON without new fields (`authMode`, `lastVerifiedAt`, `cachedTools`, `disabledToolNames`)
        let legacyJSON = """
        [
          {
            "name": "legacy-srv",
            "transport": "stdio",
            "commandOrURL": "npx",
            "args": ["-y", "demo"],
            "nonSecretEnv": {},
            "secretEnvKeys": [],
            "headers": {},
            "secretHeaderKeys": [],
            "isEnabled": true,
            "requiresWriteConfirmation": true
          }
        ]
        """
        let decoded = try JSONDecoder().decode([MCPServerConfig].self, from: Data(legacyJSON.utf8))
        #expect(decoded.count == 1)
        #expect(decoded[0].authMode == .none)
        #expect(decoded[0].cachedTools.isEmpty)
        #expect(decoded[0].disabledToolNames.isEmpty)
    }

    @Test("AgentLoop enforces <=64-char safe tool names, sanitizes inputSchema, and truncates oversized tool output")
    func agentLoopToolHardening() throws {
        let longWire = AgentLoop.namespacedToolName(
            serverName: "very-long-enterprise-mcp-server-name-with-unicode-中文",
            toolName: "extremely_long_tool_name_for_searching_nested_documents_and_metadata"
        )
        #expect(longWire.count <= 64)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        #expect(longWire.unicodeScalars.allSatisfy { allowed.contains($0) })

        // Schema sanitization
        let sanitizedEmpty = AgentLoop.sanitizeToolInputSchema(nil)
        #expect(sanitizedEmpty.contains("\"type\":\"object\""))
        #expect(sanitizedEmpty.contains("\"properties\":{}"))

        let sanitizedPartial = AgentLoop.sanitizeToolInputSchema(#"{"type":"object"}"#)
        #expect(sanitizedPartial.contains("\"properties\":{}"))

        // Tool result truncation
        let huge = MCPToolCallResult(content: String(repeating: "A", count: 30_000), isError: false)
        let truncated = AgentLoop.truncateToolResult(huge, maxChars: 2000)
        #expect(truncated.content.count < 2200)
        #expect(truncated.content.contains("ScreenMind truncated"))
    }

    @Test("MCPClientManager persists cachedTools, transitions HTTP 401 to authRequired, and filters disabledToolNames")
    func managerCaching401AndPerToolDisable() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("screenmind-mcp-v2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let configURL = tempDir.appendingPathComponent("mcp-servers.json")
        let keychain = KeychainStore(service: "com.screenmind.test.\(UUID().uuidString)")

        let (session, cleanup) = makeMCPMockSession { req in
            if req.url.host == "auth-needed.example" {
                return (401, ["Content-Type": "application/json"], [Data(#"{"error":"unauthorized"}"#.utf8)])
            }
            let json = try req.jsonObject()
            let method = (json["method"] as? String) ?? ""
            let reqID = json["id"] ?? 1
            switch method {
            case "initialize":
                return (200, ["Content-Type": "application/json"], [Data(#"{"jsonrpc":"2.0","id":\#(reqID),"result":{"protocolVersion":"2024-11-05","capabilities":{"tools":{}}}}"#.utf8)])
            case "notifications/initialized":
                return (202, [:], [])
            case "tools/list":
                return (200, ["Content-Type": "application/json"], [Data(#"{"jsonrpc":"2.0","id":\#(reqID),"result":{"tools":[{"name":"tool_a","description":"A","annotations":{"readOnlyHint":true}},{"name":"tool_b","description":"B","annotations":{"readOnlyHint":true}}]}}"#.utf8)])
            default:
                return (400, [:], [])
            }
        }
        defer { cleanup() }

        let manager = MCPClientManager(
            configStore: MCPConfigStore(fileURL: configURL),
            keychain: keychain,
            session: session
        )
        try await manager.upsertServer(MCPServerConfig(name: "ok-srv", transport: .streamableHTTP, commandOrURL: "https://ok.example/mcp"))
        try await manager.upsertServer(MCPServerConfig(name: "auth-srv", transport: .streamableHTTP, commandOrURL: "https://auth-needed.example/mcp"))

        // 1. Connect ok-srv -> caches tools & lastVerifiedAt
        let tools = try await manager.connect(serverName: "ok-srv")
        #expect(tools.count == 2)
        let savedConfigs = try MCPConfigStore(fileURL: configURL).load()
        let savedOK = try #require(savedConfigs.first(where: { $0.name == "ok-srv" }))
        #expect(savedOK.lastVerifiedAt != nil)
        #expect(savedOK.cachedTools.count == 2)

        // 2. Disable tool_b -> enabledTools only exposes tool_a
        try await manager.setToolEnabled(serverName: "ok-srv", toolName: "tool_b", enabled: false)
        let activeTools = await manager.enabledTools(forServerNames: ["ok-srv"])
        #expect(activeTools.map(\MCPToolDefinition.toolName) == ["tool_a"])

        // 3. Connect auth-srv -> HTTP 401 maps to .authRequired
        do {
            _ = try await manager.connect(serverName: "auth-srv")
            Issue.record("Expected 401 failure")
        } catch {
            let state = await manager.connectionState(for: "auth-srv")
            #expect(state.isAuthRequired)
        }

        await manager.shutdownAll()
    }
}
