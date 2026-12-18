import AIEngine
import Foundation
import ScreenMindCore
import Security
import Testing

@Suite("AIEngine Baseline")
struct AIEngineTests {
    @Test("AI provider kinds and stream chunk defaults match spec")
    func providerKinds() {
        #expect(AIProviderKind.allCases.count == 6)
        #expect(!AIStreamChunk(deltaText: "hello").isFinished)
    }
}

@Suite("SSEParser Incremental Framing")
struct SSEParserTests {
    @Test("Handles arbitrary chunk splits, multi-byte UTF-8 boundaries, CRLF, comments, multi-line data, and [DONE]")
    func parsesChunkedSSEFramesAccurately() {
        var parser = SSEParser()

        // Include UTF-8 BOM, comment line, event name, multi-line data with CRLF, Chinese chars split mid-character, and [DONE].
        let fullPayload = "\u{FEFF}: keep-alive comment\r\n"
            + "event: message_delta\r\n"
            + "id: evt-1\r\n"
            + "data: line 1 你好\r\n"
            + "data:  line 2 世界\r\n"
            + "\r\n"
            + "data: {\"delta\":\"ok\"}\n\n"
            + "data: [DONE]\n\n"

        let allBytes = Array(fullPayload.utf8)
        var events: [SSEEvent] = []

        // Feed in adversarial tiny 3-byte chunks so CRLF pairs and 3-byte Chinese UTF-8 characters are split across chunks.
        var offset = 0
        while offset < allBytes.count {
            let end = min(offset + 3, allBytes.count)
            let chunk = Data(allBytes[offset..<end])
            events.append(contentsOf: parser.feed(chunk))
            offset = end
        }
        events.append(contentsOf: parser.finish())

        #expect(events.count == 3)
        #expect(events[0] == SSEEvent(event: "message_delta", data: "line 1 你好\n line 2 世界", id: "evt-1"))
        #expect(!events[0].isDone)
        #expect(events[1] == SSEEvent(event: nil, data: "{\"delta\":\"ok\"}", id: nil))
        #expect(!events[1].isDone)
        #expect(events[2].data == "[DONE]")
        #expect(events[2].isDone)
    }

    @Test("finish() flushes trailing event when stream ends without final blank line")
    func finishFlushesTrailingFrame() {
        var parser = SSEParser()
        let mid = parser.feed(Data("event: content_block_delta\ndata: {\"text\":\"tail\"}".utf8))
        #expect(mid.isEmpty)

        let flushed = parser.finish()
        #expect(flushed == [SSEEvent(event: "content_block_delta", data: "{\"text\":\"tail\"}", id: nil)])
    }
}

// MARK: - Isolated Thread-Safe URLProtocol Mock Harness

private struct CapturedHTTPRequest: Sendable {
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

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Value

    init(_ value: Value) {
        self.storage = value
    }

    func withLock<R>(_ body: (inout Value) -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body(&storage)
    }
}

private final class MockHTTPRegistry: @unchecked Sendable {
    typealias Handler = @Sendable (CapturedHTTPRequest) throws -> (Int, [String: String], [Data])

    static let shared = MockHTTPRegistry()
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

private final class IsolatedMockURLProtocol: URLProtocol {
    static let sessionHeader = "X-ScreenMind-Mock-Session"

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
              let handler = MockHTTPRegistry.shared.handler(for: token),
              let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let bodyData = request.httpBody ?? Self.readBodyStream(request.httpBodyStream)
        let captured = CapturedHTTPRequest(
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
            let readCount = stream.read(&buffer, maxLength: buffer.count)
            if readCount > 0 {
                data.append(buffer, count: readCount)
            } else {
                break
            }
        }
        return data.isEmpty ? nil : data
    }
}

private func makeIsolatedMockSession(
    handler: @escaping MockHTTPRegistry.Handler
) -> (session: URLSession, cleanup: () -> Void) {
    let token = UUID().uuidString
    MockHTTPRegistry.shared.register(token: token, handler: handler)
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [IsolatedMockURLProtocol.self]
    config.httpAdditionalHeaders = [IsolatedMockURLProtocol.sessionHeader: token]
    let session = URLSession(configuration: config)
    return (session, {
        session.invalidateAndCancel()
        MockHTTPRegistry.shared.unregister(token: token)
    })
}

private func makeIsolatedKeychain() -> KeychainStore {
    KeychainStore(service: "com.screenmind.tests.\(UUID().uuidString)")
}

// MARK: - Slice 2: OpenAI / LocalProxy + ProviderGateway + AIEngineService

@Suite("OpenAI-Compatible / LocalProxy Provider & ProviderGateway")
struct OpenAIProviderTests {
    @Test("LocalProxy localhost GET /v1/models parses display_name & modalities.input without requiring API key")
    func localProxyFetchModelsLocalhostNoKey() async throws {
        let requests = LockedBox<[CapturedHTTPRequest]>([])
        let (session, cleanup) = makeIsolatedMockSession { req in
            requests.withLock { $0.append(req) }
            let json = """
            {
              "object": "list",
              "data": [
                {
                  "id": "openai/gpt-4o",
                  "display_name": "GPT-4o",
                  "modalities": { "input": ["text", "image"], "output": ["text"] }
                },
                {
                  "id": "deepseek-chat",
                  "modalities": { "input": ["text"], "output": ["text"] }
                }
              ]
            }
            """
            return (200, ["Content-Type": "application/json"], [Data(json.utf8)])
        }
        defer { cleanup() }

        let gateway = ProviderGateway(session: session, keychain: makeIsolatedKeychain())
        let config = AIProviderConfig(
            kind: .openAICompatible,
            baseURL: "http://127.0.0.1:8000/v1",
            modelName: "openai/gpt-4o",
            apiKey: nil
        )

        let models = try await gateway.fetchModels(config: config)
        #expect(models.count == 2)
        #expect(models[0].id == "openai/gpt-4o")
        #expect(models[0].displayName == "GPT-4o")
        #expect(models[0].capabilities.supportsVision == true)
        #expect(models[1].id == "deepseek-chat")
        #expect(models[1].capabilities.supportsVision == false)

        let captured = requests.withLock { $0 }
        #expect(captured.count == 1)
        #expect(captured[0].method == "GET")
        #expect(captured[0].url.absoluteString == "http://127.0.0.1:8000/v1/models")
        #expect(captured[0].header("Authorization") == nil)
    }

    @Test("Localhost fetchModels skips Keychain when unauthenticated succeeds, and retries with Keychain on 401")
    func localhostFetchModelsSkipsKeychainUnless401() async throws {
        let keychain = makeIsolatedKeychain()
        let key = SecretKey.aiProviderAPIKey(providerID: AIProviderKind.openAICompatible.rawValue)
        try keychain.save("sk-localhost-secret", for: key)
        defer { try? keychain.delete(for: key) }
        keychain.clearSessionCache()

        // Case 1: Localhost returns 200 without auth -> should NOT read Keychain or send Authorization header
        let reqsNoAuth = LockedBox<[CapturedHTTPRequest]>([])
        let (session1, cleanup1) = makeIsolatedMockSession { req in
            reqsNoAuth.withLock { $0.append(req) }
            let json = #"{"object":"list","data":[{"id":"local-model"}]}"#
            return (200, ["Content-Type": "application/json"], [Data(json.utf8)])
        }
        defer { cleanup1() }

        let gateway1 = ProviderGateway(session: session1, keychain: keychain)
        let config = AIProviderConfig(
            kind: .openAICompatible,
            baseURL: "http://127.0.0.1:8000/v1",
            modelName: "local-model",
            apiKey: nil
        )
        let models1 = try await gateway1.fetchModels(config: config, allowInteractiveKeychainRead: false)
        #expect(models1.map(\.id) == ["local-model"])
        #expect(reqsNoAuth.withLock { $0 }.count == 1)
        #expect(reqsNoAuth.withLock { $0 }[0].header("Authorization") == nil)
        #expect(keychain.readCachedOnly(for: key) == nil)

        // Case 2: Localhost requires auth (401 first, 200 when Bearer token supplied) -> retries once with Keychain
        let reqsWithRetry = LockedBox<[CapturedHTTPRequest]>([])
        let (session2, cleanup2) = makeIsolatedMockSession { req in
            reqsWithRetry.withLock { $0.append(req) }
            if req.header("Authorization") == "Bearer sk-localhost-secret" {
                let json = #"{"object":"list","data":[{"id":"authed-local-model"}]}"#
                return (200, ["Content-Type": "application/json"], [Data(json.utf8)])
            }
            return (401, ["Content-Type": "application/json"], [Data(#"{"error":"unauthorized"}"#.utf8)])
        }
        defer { cleanup2() }

        let gateway2 = ProviderGateway(session: session2, keychain: keychain)
        let models2 = try await gateway2.fetchModels(config: config, allowInteractiveKeychainRead: false)
        #expect(models2.map(\.id) == ["authed-local-model"])
        let captured2 = reqsWithRetry.withLock { $0 }
        #expect(captured2.count == 2)
        #expect(captured2[0].header("Authorization") == nil)
        #expect(captured2[1].header("Authorization") == "Bearer sk-localhost-secret")
    }

    @Test("Remote fetchModels silently reads v2 Keychain items after restart, but skips legacy items when non-interactive")
    func remoteFetchModelsRespectsCanReadSilentlyForV2AndLegacyKeychain() async throws {
        let keychain = makeIsolatedKeychain()
        let key = SecretKey.aiProviderAPIKey(providerID: AIProviderKind.openAI.rawValue)
        defer { try? keychain.delete(for: key) }

        // 1. Stably-signed v2 Keychain item (written via save()): canReadSilently == true even with empty RAM cache
        try keychain.save("sk-remote-v2-secret", for: key)
        keychain.clearSessionCache()
        #expect(keychain.readCachedOnly(for: key) == nil)
        #expect(keychain.canReadSilently(for: key) == true)

        let reqsV2 = LockedBox<[CapturedHTTPRequest]>([])
        let (sessionV2, cleanupV2) = makeIsolatedMockSession { req in
            reqsV2.withLock { $0.append(req) }
            let json = #"{"object":"list","data":[{"id":"gpt-4o"}]}"#
            return (200, ["Content-Type": "application/json"], [Data(json.utf8)])
        }
        defer { cleanupV2() }

        let gatewayV2 = ProviderGateway(session: sessionV2, keychain: keychain)
        let remoteConfig = AIProviderConfig(
            kind: .openAI,
            baseURL: "https://api.openai.com/v1",
            modelName: "gpt-4o",
            apiKey: nil
        )
        let models = try await gatewayV2.fetchModels(config: remoteConfig, allowInteractiveKeychainRead: false)
        #expect(models.map(\.id) == ["gpt-4o"])
        #expect(reqsV2.withLock { $0 }.first?.header("Authorization") == "Bearer sk-remote-v2-secret")

        // 2. Legacy ad-hoc item (no kSecAttrComment v2 marker): canReadSilently == false -> skipped when non-interactive
        try keychain.delete(for: key)
        let legacyAdd: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychain.service,
            kSecAttrAccount as String: key.accountName,
            kSecValueData as String: Data("sk-legacy-secret".utf8)
        ]
        #expect(SecItemAdd(legacyAdd as CFDictionary, nil) == errSecSuccess)
        keychain.clearSessionCache()
        #expect(keychain.canReadSilently(for: key) == false)

        let reqsLegacy = LockedBox<[CapturedHTTPRequest]>([])
        let (sessionLegacy, cleanupLegacy) = makeIsolatedMockSession { req in
            reqsLegacy.withLock { $0.append(req) }
            return (200, ["Content-Type": "application/json"], [Data(#"{"object":"list","data":[]}"#.utf8)])
        }
        defer { cleanupLegacy() }

        let gatewayLegacy = ProviderGateway(session: sessionLegacy, keychain: keychain)
        do {
            _ = try await gatewayLegacy.fetchModels(config: remoteConfig, allowInteractiveKeychainRead: false)
            Issue.record("Expected aiConfigurationMissing for non-interactive legacy Keychain read")
        } catch let error as ScreenMindError {
            if case .aiConfigurationMissing = error {
                // Expected: never read legacy item without explicit user trigger
            } else {
                Issue.record("Unexpected ScreenMindError: \(error)")
            }
        }
        #expect(reqsLegacy.withLock { $0 }.isEmpty)
        #expect(keychain.readCachedOnly(for: key) == nil)
    }

    @Test("OpenAI/LocalProxy stream parses reasoning_content, reasoning, text, split tool_calls, and sends Base64 image_url")
    func openAIStreamingMultimodalReasoningAndSplitToolCalls() async throws {
        let requests = LockedBox<[CapturedHTTPRequest]>([])
        let sseChunks: [Data] = [
            Data("data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"Step 1: \"}}]}\n\n".utf8),
            Data("data: {\"choices\":[{\"delta\":{\"reasoning\":\"check image\"}}]}\n\n".utf8),
            Data("data: {\"choices\":[{\"delta\":{\"content\":\"Hello \"}}]}\n\n".utf8),
            Data("data: {\"choices\":[{\"delta\":{\"content\":\"world\"}}]}\n\n".utf8),
            Data("data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"id\":\"call_1\",\"type\":\"function\",\"function\":{\"name\":\"search_docs\",\"arguments\":\"{\\\"q\\\":\\\"\"}}]}}]}\n\n".utf8),
            Data("data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"function\":{\"arguments\":\"swift 6\\\"}\"}}]},\"finish_reason\":\"tool_calls\"}]}\n\n".utf8),
            Data("data: [DONE]\n\n".utf8)
        ]

        let (session, cleanup) = makeIsolatedMockSession { req in
            requests.withLock { $0.append(req) }
            return (200, ["Content-Type": "text/event-stream"], sseChunks)
        }
        defer { cleanup() }

        let gateway = ProviderGateway(session: session, keychain: makeIsolatedKeychain())
        let config = AIProviderConfig(
            kind: .openAICompatible,
            baseURL: "http://127.0.0.1:8000/v1",
            modelName: "openai/gpt-4o",
            apiKey: "sk-local-proxy-test"
        )
        let fakePNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let messages = [
            AIMessage(role: .system, content: "You are helpful."),
            AIMessage(role: .user, content: "Explain this screenshot", imagePNGData: fakePNG)
        ]
        let tools = [
            MCPToolDefinition(
                serverName: "docs",
                toolName: "search_docs",
                description: "Search docs",
                isMutating: false,
                inputSchemaJSON: #"{"type":"object","properties":{"q":{"type":"string"}},"required":["q"]}"#
            )
        ]

        var events: [ProviderStreamEvent] = []
        for try await event in gateway.streamChat(config: config, messages: messages, tools: tools) {
            events.append(event)
        }

        #expect(events == [
            .reasoningDelta("Step 1: "),
            .reasoningDelta("check image"),
            .textDelta("Hello "),
            .textDelta("world"),
            .toolCall(AIToolCallRequest(id: "call_1", name: "search_docs", argumentsJSON: #"{"q":"swift 6"}"#)),
            .finished(stopReason: "tool_calls")
        ])

        let captured = try #require(requests.withLock { $0.first })
        #expect(captured.method == "POST")
        #expect(captured.url.absoluteString == "http://127.0.0.1:8000/v1/chat/completions")
        #expect(captured.header("Authorization") == "Bearer sk-local-proxy-test")

        let json = try captured.jsonObject()
        #expect(json["model"] as? String == "openai/gpt-4o")
        #expect(json["stream"] as? Bool == true)
        let sentMessages = try #require(json["messages"] as? [[String: Any]])
        #expect(sentMessages.count == 2)
        let userContent = try #require(sentMessages[1]["content"] as? [[String: Any]])
        let imagePart = try #require(userContent.first { ($0["type"] as? String) == "image_url" })
        let imageURLDict = try #require(imagePart["image_url"] as? [String: Any])
        #expect(imageURLDict["url"] as? String == "data:image/png;base64,\(fakePNG.base64EncodedString())")
    }

    @Test("Remote OpenAI endpoint rejects empty API key with aiConfigurationMissing")
    func remoteEndpointRequiresAPIKey() async throws {
        let called = LockedBox<Bool>(false)
        let (session, cleanup) = makeIsolatedMockSession { _ in
            called.withLock { $0 = true }
            return (200, [:], [])
        }
        defer { cleanup() }

        let gateway = ProviderGateway(session: session, keychain: makeIsolatedKeychain())
        let config = AIProviderConfig(
            kind: .openAI,
            baseURL: "https://api.openai.com/v1",
            modelName: "gpt-4o",
            apiKey: nil
        )

        var caughtError: ScreenMindError?
        do {
            _ = try await gateway.fetchModels(config: config)
        } catch let err as ScreenMindError {
            caughtError = err
        }

        if case .aiConfigurationMissing = caughtError {
            // expected
        } else {
            Issue.record("Expected ScreenMindError.aiConfigurationMissing, got \(String(describing: caughtError))")
        }
        #expect(called.withLock { $0 } == false)
    }

    @Test("OpenAI stream assembles multiple interleaved tool_calls by index and surfaces HTTP errors cleanly")
    func openAIInterleavedToolsAndHTTPError() async throws {
        let interleavedChunks: [Data] = [
            Data("data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"id\":\"c0\",\"function\":{\"name\":\"tool_a\",\"arguments\":\"{\\\"a\\\":\"}}]},\"finish_reason\":null}]}\n\n".utf8),
            Data("data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":1,\"id\":\"c1\",\"function\":{\"name\":\"tool_b\",\"arguments\":\"{\\\"b\\\":\"}}]},\"finish_reason\":null}]}\n\n".utf8),
            Data("data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"function\":{\"arguments\":\"1}\"}},{\"index\":1,\"function\":{\"arguments\":\"2}\"}}]},\"finish_reason\":\"tool_calls\"}]}\n\n".utf8),
            Data("data: [DONE]\n\n".utf8)
        ]

        let (okSession, okCleanup) = makeIsolatedMockSession { _ in
            (200, ["Content-Type": "text/event-stream"], interleavedChunks)
        }
        defer { okCleanup() }

        let okGateway = ProviderGateway(session: okSession, keychain: makeIsolatedKeychain())
        var events: [ProviderStreamEvent] = []
        for try await event in okGateway.streamChat(
            config: AIProviderConfig(kind: .lmStudio, baseURL: "http://localhost:1234/v1", modelName: "local-model"),
            messages: [AIMessage(role: .user, content: "run two tools")]
        ) {
            events.append(event)
        }
        #expect(events == [
            .toolCall(AIToolCallRequest(id: "c0", name: "tool_a", argumentsJSON: #"{"a":1}"#)),
            .toolCall(AIToolCallRequest(id: "c1", name: "tool_b", argumentsJSON: #"{"b":2}"#)),
            .finished(stopReason: "tool_calls")
        ])

        let (errSession, errCleanup) = makeIsolatedMockSession { _ in
            let body = #"{"error":{"message":"Invalid API key provided"}}"#
            return (401, ["Content-Type": "application/json"], [Data(body.utf8)])
        }
        defer { errCleanup() }

        let errGateway = ProviderGateway(session: errSession, keychain: makeIsolatedKeychain())
        var caughtError: ScreenMindError?
        do {
            for try await _ in errGateway.streamChat(
                config: AIProviderConfig(kind: .openAICompatible, baseURL: "http://[::1]:8000/v1", modelName: "test-model"),
                messages: [AIMessage(role: .user, content: "hi")]
            ) {}
        } catch let err as ScreenMindError {
            caughtError = err
        }

        if case let .aiNetworkFailed(detail) = caughtError {
            #expect(detail.contains("401"))
            #expect(detail.contains("Invalid API key provided"))
        } else {
            Issue.record("Expected aiNetworkFailed(HTTP 401), got \(String(describing: caughtError))")
        }
    }

    @Test("AIEngineService delegates testConnection and fetchModels to ProviderGateway")
    func aiEngineServiceDelegatesToGateway() async throws {
        let (session, cleanup) = makeIsolatedMockSession { req in
            if req.url.path.hasSuffix("/models") {
                let body = #"{"data":[{"id":"openai/gpt-4o","display_name":"GPT-4o"}]}"#
                return (200, ["Content-Type": "application/json"], [Data(body.utf8)])
            } else {
                let body = #"{"id":"chatcmpl-1","choices":[{"message":{"role":"assistant","content":"pong"},"finish_reason":"stop"}]}"#
                return (200, ["Content-Type": "application/json"], [Data(body.utf8)])
            }
        }
        defer { cleanup() }

        let service = AIEngineService(keychain: makeIsolatedKeychain(), session: session)
        let models = try await service.fetchModels(provider: .openAICompatible, baseURL: "http://127.0.0.1:8000/v1")
        #expect(models == ["openai/gpt-4o"])

        let status = try await service.testConnection(
            provider: .openAICompatible,
            baseURL: "http://127.0.0.1:8000/v1",
            modelName: "openai/gpt-4o"
        )
        #expect(status.contains("连接成功"))
        #expect(!status.contains("接口预留"))
    }
}

// MARK: - Slice 3: Anthropic Claude Provider

@Suite("Anthropic Claude Provider")
struct AnthropicProviderTests {
    @Test("Streams thinking_delta, text_delta, split tool_use input_json_delta, and sends Base64 image & Claude headers")
    func anthropicStreamingMultimodalThinkingAndToolUse() async throws {
        let requests = LockedBox<[CapturedHTTPRequest]>([])
        let sseChunks: [Data] = [
            Data("event: message_start\ndata: {\"type\":\"message_start\",\"message\":{\"id\":\"msg_1\"}}\n\n".utf8),
            Data("event: content_block_start\ndata: {\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"thinking\",\"thinking\":\"\"}}\n\n".utf8),
            Data("event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"thinking_delta\",\"thinking\":\"Analyzing image...\"}}\n\n".utf8),
            Data("event: content_block_stop\ndata: {\"type\":\"content_block_stop\",\"index\":0}\n\n".utf8),
            Data("event: content_block_start\ndata: {\"type\":\"content_block_start\",\"index\":1,\"content_block\":{\"type\":\"text\",\"text\":\"\"}}\n\n".utf8),
            Data("event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"text_delta\",\"text\":\"Found a bug.\"}}\n\n".utf8),
            Data("event: content_block_stop\ndata: {\"type\":\"content_block_stop\",\"index\":1}\n\n".utf8),
            Data("event: content_block_start\ndata: {\"type\":\"content_block_start\",\"index\":2,\"content_block\":{\"type\":\"tool_use\",\"id\":\"toolu_01\",\"name\":\"read_file\",\"input\":{}}}\n\n".utf8),
            Data("event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":2,\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\"{\\\"path\\\":\"}}\n\n".utf8),
            Data("event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":2,\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\"\\\"Package.swift\\\"}\"}}\n\n".utf8),
            Data("event: content_block_stop\ndata: {\"type\":\"content_block_stop\",\"index\":2}\n\n".utf8),
            Data("event: message_delta\ndata: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"tool_use\"}}\n\n".utf8),
            Data("event: message_stop\ndata: {\"type\":\"message_stop\"}\n\n".utf8)
        ]

        let (session, cleanup) = makeIsolatedMockSession { req in
            requests.withLock { $0.append(req) }
            return (200, ["Content-Type": "text/event-stream"], sseChunks)
        }
        defer { cleanup() }

        let gateway = ProviderGateway(session: session, keychain: makeIsolatedKeychain())
        let config = AIProviderConfig(
            kind: .claude,
            baseURL: "https://api.anthropic.com",
            modelName: "claude-3-7-sonnet-latest",
            apiKey: "sk-ant-test-key"
        )
        let fakePNG = Data([0x89, 0x50, 0x4E, 0x47])
        let messages = [
            AIMessage(role: .system, content: "Be concise."),
            AIMessage(role: .user, content: "Inspect screenshot", imagePNGData: fakePNG),
            AIMessage(
                role: .assistant,
                content: "",
                toolCalls: [AIToolCallRequest(id: "toolu_00", name: "list_dir", argumentsJSON: #"{"dir":"."}"#)]
            ),
            AIMessage.toolResult(AIToolResultMessage(toolCallID: "toolu_00", toolName: "list_dir", content: "Package.swift"))
        ]
        let tools = [
            MCPToolDefinition(
                serverName: "fs",
                toolName: "read_file",
                description: "Read a file",
                isMutating: false,
                inputSchemaJSON: #"{"type":"object","properties":{"path":{"type":"string"}},"required":["path"]}"#
            )
        ]

        var events: [ProviderStreamEvent] = []
        for try await event in gateway.streamChat(config: config, messages: messages, tools: tools) {
            events.append(event)
        }

        #expect(events == [
            .reasoningDelta("Analyzing image..."),
            .textDelta("Found a bug."),
            .toolCall(AIToolCallRequest(id: "toolu_01", name: "read_file", argumentsJSON: #"{"path":"Package.swift"}"#)),
            .finished(stopReason: "tool_use")
        ])

        let captured = try #require(requests.withLock { $0.first })
        #expect(captured.method == "POST")
        #expect(captured.url.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(captured.header("x-api-key") == "sk-ant-test-key")
        #expect(captured.header("anthropic-version") == "2023-06-01")

        let json = try captured.jsonObject()
        #expect(json["system"] as? String == "Be concise.")
        #expect(json["model"] as? String == "claude-3-7-sonnet-latest")
        let sentMessages = try #require(json["messages"] as? [[String: Any]])
        #expect(sentMessages.count == 3)

        let firstUserBlocks = try #require(sentMessages[0]["content"] as? [[String: Any]])
        let imageBlock = try #require(firstUserBlocks.first { ($0["type"] as? String) == "image" })
        let source = try #require(imageBlock["source"] as? [String: Any])
        #expect(source["type"] as? String == "base64")
        #expect(source["media_type"] as? String == "image/png")
        #expect(source["data"] as? String == fakePNG.base64EncodedString())

        let toolResultMsg = sentMessages[2]
        #expect(toolResultMsg["role"] as? String == "user")
        let toolResultBlocks = try #require(toolResultMsg["content"] as? [[String: Any]])
        #expect(toolResultBlocks.first?["type"] as? String == "tool_result")
        #expect(toolResultBlocks.first?["tool_use_id"] as? String == "toolu_00")
    }

    @Test("Anthropic fetchModels parses /v1/models response")
    func anthropicFetchModels() async throws {
        let (session, cleanup) = makeIsolatedMockSession { _ in
            let body = """
            {
              "data": [
                { "id": "claude-3-7-sonnet-20250219", "display_name": "Claude 3.7 Sonnet" }
              ]
            }
            """
            return (200, ["Content-Type": "application/json"], [Data(body.utf8)])
        }
        defer { cleanup() }

        let gateway = ProviderGateway(session: session, keychain: makeIsolatedKeychain())
        let models = try await gateway.fetchModels(config: AIProviderConfig(
            kind: .claude,
            baseURL: "https://api.anthropic.com",
            modelName: "claude-3-7-sonnet-20250219",
            apiKey: "sk-ant-key"
        ))
        #expect(models.count == 1)
        #expect(models[0].id == "claude-3-7-sonnet-20250219")
        #expect(models[0].displayName == "Claude 3.7 Sonnet")
        #expect(models[0].capabilities.supportsVision == true)
        #expect(models[0].capabilities.supportsReasoning == true)
    }
}

// MARK: - Slice 4: Google Gemini Provider

@Suite("Google Gemini Provider")
struct GeminiProviderTests {
    @Test("Streams SSE thought parts, text parts, functionCall, and sends inline_data image + x-goog-api-key")
    func geminiSSEStreamingMultimodalThoughtAndFunctionCall() async throws {
        let requests = LockedBox<[CapturedHTTPRequest]>([])
        let sseChunks: [Data] = [
            Data("data: {\"candidates\":[{\"content\":{\"role\":\"model\",\"parts\":[{\"thought\":true,\"text\":\"Thinking through screenshot...\"}]}}]}\n\n".utf8),
            Data("data: {\"candidates\":[{\"content\":{\"role\":\"model\",\"parts\":[{\"text\":\"Here is the answer.\"}]}}]}\n\n".utf8),
            Data("data: {\"candidates\":[{\"content\":{\"role\":\"model\",\"parts\":[{\"functionCall\":{\"name\":\"lookup_issue\",\"args\":{\"id\":42}}}]},\"finishReason\":\"STOP\"}]}\n\n".utf8)
        ]

        let (session, cleanup) = makeIsolatedMockSession { req in
            requests.withLock { $0.append(req) }
            return (200, ["Content-Type": "text/event-stream"], sseChunks)
        }
        defer { cleanup() }

        let gateway = ProviderGateway(session: session, keychain: makeIsolatedKeychain())
        let config = AIProviderConfig(
            kind: .gemini,
            baseURL: "https://generativelanguage.googleapis.com",
            modelName: "gemini-2.5-flash",
            apiKey: "AIza-test-key"
        )
        let fakePNG = Data([0x89, 0x50, 0x4E, 0x47, 0x01])
        let messages = [
            AIMessage(role: .system, content: "System rule."),
            AIMessage(role: .user, content: "Check bug", imagePNGData: fakePNG),
            AIMessage.toolResult(AIToolResultMessage(toolCallID: "c1", toolName: "lookup_issue", content: "Open"))
        ]
        let tools = [
            MCPToolDefinition(
                serverName: "tracker",
                toolName: "lookup_issue",
                description: "Lookup issue by id",
                isMutating: false,
                inputSchemaJSON: #"{"type":"object","properties":{"id":{"type":"integer"}},"required":["id"]}"#
            )
        ]

        var events: [ProviderStreamEvent] = []
        for try await event in gateway.streamChat(config: config, messages: messages, tools: tools) {
            events.append(event)
        }

        #expect(events.count == 4)
        #expect(events[0] == .reasoningDelta("Thinking through screenshot..."))
        #expect(events[1] == .textDelta("Here is the answer."))
        if case let .toolCall(call) = events[2] {
            #expect(call.name == "lookup_issue")
            #expect(call.argumentsJSON == #"{"id":42}"#)
            #expect(!call.id.isEmpty)
        } else {
            Issue.record("Expected .toolCall at index 2, got \(events[2])")
        }
        #expect(events[3] == .finished(stopReason: "STOP"))

        let captured = try #require(requests.withLock { $0.first })
        #expect(captured.method == "POST")
        #expect(captured.url.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:streamGenerateContent?alt=sse")
        #expect(captured.header("x-goog-api-key") == "AIza-test-key")

        let json = try captured.jsonObject()
        let sysInstruction = try #require(json["systemInstruction"] as? [String: Any])
        let sysParts = try #require(sysInstruction["parts"] as? [[String: Any]])
        #expect(sysParts.first?["text"] as? String == "System rule.")

        let contents = try #require(json["contents"] as? [[String: Any]])
        #expect(contents.count == 2)
        let userParts = try #require(contents[0]["parts"] as? [[String: Any]])
        let inlinePart = try #require(userParts.first { $0["inline_data"] != nil })
        let inlineData = try #require(inlinePart["inline_data"] as? [String: Any])
        #expect(inlineData["mime_type"] as? String == "image/png")
        #expect(inlineData["data"] as? String == fakePNG.base64EncodedString())
    }

    @Test("Gemini fetchModels parses /v1beta/models and filters generateContent models")
    func geminiFetchModels() async throws {
        let (session, cleanup) = makeIsolatedMockSession { _ in
            let body = """
            {
              "models": [
                {
                  "name": "models/gemini-2.5-flash",
                  "displayName": "Gemini 2.5 Flash",
                  "supportedGenerationMethods": ["generateContent", "countTokens"]
                },
                {
                  "name": "models/text-embedding-004",
                  "displayName": "Text Embedding 004",
                  "supportedGenerationMethods": ["embedContent"]
                }
              ]
            }
            """
            return (200, ["Content-Type": "application/json"], [Data(body.utf8)])
        }
        defer { cleanup() }

        let gateway = ProviderGateway(session: session, keychain: makeIsolatedKeychain())
        let models = try await gateway.fetchModels(config: AIProviderConfig(
            kind: .gemini,
            baseURL: "https://generativelanguage.googleapis.com",
            modelName: "gemini-2.5-flash",
            apiKey: "AIza-key"
        ))
        #expect(models.count == 1)
        #expect(models[0].id == "gemini-2.5-flash")
        #expect(models[0].displayName == "Gemini 2.5 Flash")
        #expect(models[0].capabilities.supportsVision == true)
    }
}

// MARK: - Slice 5: Ollama Provider

@Suite("Ollama Local Provider")
struct OllamaProviderTests {
    @Test("GET /api/tags lists local models without API key and infers vision capability")
    func ollamaFetchModelsFromTags() async throws {
        let requests = LockedBox<[CapturedHTTPRequest]>([])
        let (session, cleanup) = makeIsolatedMockSession { req in
            requests.withLock { $0.append(req) }
            let body = """
            {
              "models": [
                {
                  "name": "qwen2.5vl:7b",
                  "details": { "family": "qwen25vl", "families": ["qwen25vl", "clip"] }
                },
                {
                  "name": "deepseek-r1:8b",
                  "details": { "family": "llama", "families": ["llama"] }
                }
              ]
            }
            """
            return (200, ["Content-Type": "application/json"], [Data(body.utf8)])
        }
        defer { cleanup() }

        let gateway = ProviderGateway(session: session, keychain: makeIsolatedKeychain())
        let models = try await gateway.fetchModels(config: AIProviderConfig(
            kind: .ollama,
            baseURL: "http://127.0.0.1:11434",
            modelName: "qwen2.5vl:7b",
            apiKey: nil
        ))

        #expect(models.count == 2)
        #expect(models[0].id == "qwen2.5vl:7b")
        #expect(models[0].capabilities.supportsVision == true)
        #expect(models[1].id == "deepseek-r1:8b")
        #expect(models[1].capabilities.supportsVision == false)
        #expect(models[1].capabilities.supportsReasoning == true)

        let captured = try #require(requests.withLock { $0.first })
        #expect(captured.url.absoluteString == "http://127.0.0.1:11434/api/tags")
        #expect(captured.header("Authorization") == nil)
    }

    @Test("POST /api/chat streams NDJSON thinking, content, tool_calls, done, and sends base64 images")
    func ollamaNDJSONStreamingWithImagesAndToolCalls() async throws {
        let requests = LockedBox<[CapturedHTTPRequest]>([])
        let ndjson = """
        {"model":"qwen3:8b","message":{"role":"assistant","content":"","thinking":"Let me inspect..."},"done":false}
        {"model":"qwen3:8b","message":{"role":"assistant","content":"Done!"},"done":false}
        {"model":"qwen3:8b","message":{"role":"assistant","content":"","tool_calls":[{"function":{"name":"run_query","arguments":{"limit":3}}}]},"done":false}
        {"model":"qwen3:8b","message":{"role":"assistant","content":""},"done":true,"done_reason":"stop"}
        """
        // Split NDJSON across arbitrary mid-line chunks to prove buffering handles partial JSON lines.
        let bytes = Array(ndjson.utf8)
        let chunks = stride(from: 0, to: bytes.count, by: 23).map { start in
            Data(bytes[start..<min(start + 23, bytes.count)])
        }

        let (session, cleanup) = makeIsolatedMockSession { req in
            requests.withLock { $0.append(req) }
            return (200, ["Content-Type": "application/x-ndjson"], chunks)
        }
        defer { cleanup() }

        let gateway = ProviderGateway(session: session, keychain: makeIsolatedKeychain())
        let fakePNG = Data([0x89, 0x50, 0x4E, 0x47, 0xAA])
        let config = AIProviderConfig(
            kind: .ollama,
            baseURL: "http://127.0.0.1:11434",
            modelName: "qwen3:8b",
            apiKey: nil
        )
        let messages = [
            AIMessage(role: .user, content: "Analyze image", imagePNGData: fakePNG)
        ]

        var events: [ProviderStreamEvent] = []
        for try await event in gateway.streamChat(config: config, messages: messages) {
            events.append(event)
        }

        #expect(events.count == 4)
        #expect(events[0] == .reasoningDelta("Let me inspect..."))
        #expect(events[1] == .textDelta("Done!"))
        if case let .toolCall(call) = events[2] {
            #expect(call.name == "run_query")
            #expect(call.argumentsJSON == #"{"limit":3}"#)
        } else {
            Issue.record("Expected .toolCall at index 2, got \(events[2])")
        }
        #expect(events[3] == .finished(stopReason: "stop"))

        let captured = try #require(requests.withLock { $0.first })
        #expect(captured.method == "POST")
        #expect(captured.url.absoluteString == "http://127.0.0.1:11434/api/chat")
        let json = try captured.jsonObject()
        let sentMessages = try #require(json["messages"] as? [[String: Any]])
        let sentImages = try #require(sentMessages[0]["images"] as? [String])
        #expect(sentImages == [fakePNG.base64EncodedString()])
    }
}

// MARK: - Slice 6: WebSearchService

@Suite("WebSearchService Multi-Backend Adapters & Citations")
struct WebSearchServiceTests {
    @Test("Tavily POST /search returns summary, 1-indexed citations, and [1][2] prompt formatting")
    func tavilySearchAndCitations() async throws {
        let requests = LockedBox<[CapturedHTTPRequest]>([])
        let (session, cleanup) = makeIsolatedMockSession { req in
            requests.withLock { $0.append(req) }
            let body = """
            {
              "answer": "Swift 6 enables strict concurrency by default.",
              "results": [
                {
                  "title": "Swift 6 Release Notes",
                  "url": "https://www.swift.org/blog/swift-6-released/",
                  "content": "Complete concurrency checking is enabled in Swift 6 language mode."
                },
                {
                  "title": "Migrating to Swift 6",
                  "url": "https://www.swift.org/migration/",
                  "content": "Step by step guide to data-race safety."
                }
              ]
            }
            """
            return (200, ["Content-Type": "application/json"], [Data(body.utf8)])
        }
        defer { cleanup() }

        let service = WebSearchService(session: session, keychain: makeIsolatedKeychain())
        let response = try await service.search(WebSearchRequest(
            query: "Swift 6 strict concurrency",
            backend: .tavily,
            maxResults: 5,
            apiKey: "tvly-test-key"
        ))

        #expect(response.summary == "Swift 6 enables strict concurrency by default.")
        #expect(response.citations.count == 2)
        #expect(response.citations[0] == SearchCitation(
            index: 1,
            title: "Swift 6 Release Notes",
            url: "https://www.swift.org/blog/swift-6-released/",
            snippet: "Complete concurrency checking is enabled in Swift 6 language mode."
        ))
        #expect(response.citations[1].index == 2)

        let promptBlock = response.formattedPromptContext()
        #expect(promptBlock.contains("[1]"))
        #expect(promptBlock.contains("[2]"))
        #expect(promptBlock.contains("https://www.swift.org/blog/swift-6-released/"))

        let captured = try #require(requests.withLock { $0.first })
        #expect(captured.method == "POST")
        #expect(captured.url.absoluteString == "https://api.tavily.com/search")
        let json = try captured.jsonObject()
        #expect(json["api_key"] as? String == "tvly-test-key")
        #expect(json["query"] as? String == "Swift 6 strict concurrency")
    }

    @Test("Brave GET /res/v1/web/search sends X-Subscription-Token and parses 1-indexed citations")
    func braveSearch() async throws {
        let requests = LockedBox<[CapturedHTTPRequest]>([])
        let (session, cleanup) = makeIsolatedMockSession { req in
            requests.withLock { $0.append(req) }
            let body = """
            {
              "web": {
                "results": [
                  {
                    "title": "Apple Vision Framework",
                    "url": "https://developer.apple.com/documentation/vision",
                    "description": "Apply computer vision algorithms to perform tasks on images."
                  }
                ]
              }
            }
            """
            return (200, ["Content-Type": "application/json"], [Data(body.utf8)])
        }
        defer { cleanup() }

        let service = WebSearchService(session: session, keychain: makeIsolatedKeychain())
        let citations = try await service.search(
            query: "Apple Vision OCR",
            backend: .brave,
            maxResults: 3,
            apiKey: "BSA-test-token",
            baseURL: nil
        )

        #expect(citations.count == 1)
        #expect(citations[0].index == 1)
        #expect(citations[0].title == "Apple Vision Framework")
        #expect(citations[0].snippet.contains("computer vision"))

        let captured = try #require(requests.withLock { $0.first })
        #expect(captured.method == "GET")
        #expect(captured.url.host == "api.search.brave.com")
        #expect(captured.url.path == "/res/v1/web/search")
        #expect(captured.header("X-Subscription-Token") == "BSA-test-token")
    }

    @Test("SearXNG GET /search?format=json works without API key and caps results to maxResults")
    func searxngSearch() async throws {
        let requests = LockedBox<[CapturedHTTPRequest]>([])
        let (session, cleanup) = makeIsolatedMockSession { req in
            requests.withLock { $0.append(req) }
            let body = """
            {
              "results": [
                { "title": "Result A", "url": "https://a.example", "content": "Snippet A" },
                { "title": "Result B", "url": "https://b.example", "content": "Snippet B" },
                { "title": "Result C", "url": "https://c.example", "content": "Snippet C" }
              ]
            }
            """
            return (200, ["Content-Type": "application/json"], [Data(body.utf8)])
        }
        defer { cleanup() }

        let service = WebSearchService(session: session, keychain: makeIsolatedKeychain())
        let response = try await service.search(WebSearchRequest(
            query: "macOS ScreenCaptureKit",
            backend: .searxng,
            maxResults: 2,
            apiKey: nil,
            baseURL: "http://127.0.0.1:8080/"
        ))

        #expect(response.citations.count == 2)
        #expect(response.citations[0].index == 1)
        #expect(response.citations[1].index == 2)
        #expect(response.citations[1].title == "Result B")

        let captured = try #require(requests.withLock { $0.first })
        #expect(captured.method == "GET")
        #expect(captured.url.absoluteString.hasPrefix("http://127.0.0.1:8080/search?"))
        #expect(captured.url.absoluteString.contains("format=json"))
    }

    @Test("Perplexity Sonar POST /chat/completions extracts summary and 1-indexed citations")
    func perplexitySonarSearch() async throws {
        let requests = LockedBox<[CapturedHTTPRequest]>([])
        let (session, cleanup) = makeIsolatedMockSession { req in
            requests.withLock { $0.append(req) }
            let body = """
            {
              "choices": [
                {
                  "message": {
                    "role": "assistant",
                    "content": "MCP uses JSON-RPC 2.0 over stdio or Streamable HTTP [1][2]."
                  }
                }
              ],
              "citations": [
                "https://modelcontextprotocol.io/specification",
                "https://github.com/modelcontextprotocol/specification"
              ]
            }
            """
            return (200, ["Content-Type": "application/json"], [Data(body.utf8)])
        }
        defer { cleanup() }

        let service = WebSearchService(session: session, keychain: makeIsolatedKeychain())
        let response = try await service.search(WebSearchRequest(
            query: "MCP specification transport",
            backend: .perplexitySonar,
            maxResults: 5,
            apiKey: "pplx-test-key"
        ))

        #expect(response.summary == "MCP uses JSON-RPC 2.0 over stdio or Streamable HTTP [1][2].")
        #expect(response.citations.count == 2)
        #expect(response.citations[0].index == 1)
        #expect(response.citations[0].url == "https://modelcontextprotocol.io/specification")
        #expect(response.citations[1].index == 2)
        #expect(response.citations[1].url == "https://github.com/modelcontextprotocol/specification")

        let captured = try #require(requests.withLock { $0.first })
        #expect(captured.method == "POST")
        #expect(captured.url.absoluteString == "https://api.perplexity.ai/chat/completions")
        #expect(captured.header("Authorization") == "Bearer pplx-test-key")
    }

    @Test("MCP search delegates to injectable closure and normalizes 1-based citation indices")
    func mcpSearchDelegation() async throws {
        let service = WebSearchService(
            session: .shared,
            keychain: makeIsolatedKeychain(),
            mcpSearchHandler: { query, limit in
                #expect(query == "local notes")
                #expect(limit == 2)
                return [
                    SearchCitation(index: 99, title: "Note 1", url: "file:///notes/1.md", snippet: "First"),
                    SearchCitation(index: 100, title: "Note 2", url: "file:///notes/2.md", snippet: "Second"),
                    SearchCitation(index: 101, title: "Note 3", url: "file:///notes/3.md", snippet: "Third")
                ]
            }
        )

        let response = try await service.search(WebSearchRequest(
            query: "local notes",
            backend: .mcpSearch,
            maxResults: 2
        ))

        #expect(response.citations.count == 2)
        #expect(response.citations[0].index == 1)
        #expect(response.citations[1].index == 2)
    }

    @Test("Missing API key for remote search backend throws webSearchFailed")
    func missingKeyThrowsWebSearchFailed() async {
        let service = WebSearchService(session: .shared, keychain: makeIsolatedKeychain())
        var caught: ScreenMindError?
        do {
            _ = try await service.search(WebSearchRequest(query: "test", backend: .tavily, apiKey: nil))
        } catch let error as ScreenMindError {
            caught = error
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }

        if case .webSearchFailed = caught {
            // expected
        } else {
            Issue.record("Expected ScreenMindError.webSearchFailed, got \(String(describing: caught))")
        }
    }
}
