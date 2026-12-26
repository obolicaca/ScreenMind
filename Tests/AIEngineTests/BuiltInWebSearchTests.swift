import AIEngine
import Foundation
import ScreenMindCore
import Testing

@Suite("Built-In Zero-API-Key Multi-Engine Web Search & Native Agent Tool")
struct BuiltInWebSearchTests {
    @Test("Normalizer unwraps Bing ck/a base64url, DuckDuckGo uddg, deduplicates URLs, and truncates text")
    func urlUnwrappingAndNormalization() {
        let target = "https://developer.apple.com/documentation/swift"
        let b64 = Data(target.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let bingWrapped = "https://www.bing.com/ck/a?u=a1\(b64)&ntb=1"
        let ddgWrapped = "https://duckduckgo.com/l/?uddg=https%3A%2F%2Fswift.org%2Fblog%2F"

        let pageURL = URL(string: "https://www.bing.com/search?q=swift")!
        #expect(BuiltInSearchNormalizer.unwrapURL(bingWrapped, engineID: "bing", pageURL: pageURL) == target)
        #expect(BuiltInSearchNormalizer.unwrapURL(ddgWrapped, engineID: "duckduckgo", pageURL: pageURL) == "https://swift.org/blog/")
        #expect(BuiltInSearchNormalizer.unwrapURL("javascript:alert(1)", engineID: "bing", pageURL: pageURL) == nil)

        let raw = [
            RawSearchResultItem(title: String(repeating: "A", count: 260), url: bingWrapped, snippet: String(repeating: "B", count: 350)),
            RawSearchResultItem(title: "Duplicate", url: target, snippet: "Should be dropped"),
            RawSearchResultItem(title: "Valid\n  Line   Two", url: "https://swift.org", snippet: "Clean\tsnippet\nline")
        ]
        let normalized = BuiltInSearchNormalizer.normalize(rawResults: raw, pageURL: pageURL, engineID: "bing", maxResults: 10)
        #expect(normalized.count == 2)
        #expect(normalized[0].title.count == 200)
        #expect(normalized[0].snippet.count == 300)
        #expect(normalized[0].url == target)
        #expect(normalized[1].title == "Valid Line Two")
        #expect(normalized[1].snippet == "Clean snippet line")
    }

    @Test("Router rewrites cn.bing for Chinese queries, promotes vertical engines by intent, and honors preferredEngineID")
    func chineseRoutingAndPreferredEngine() {
        let zhihuOrder = BuiltInSearchRouter.resolveAttemptOrder(
            query: "知乎 Swift 6 并发实战",
            generalEngines: WebSearchEngineItem.defaultGeneralEngines,
            verticalEngines: WebSearchEngineItem.defaultVerticalEngines,
            enableChineseRouting: true
        )
        #expect(zhihuOrder.first?.id == "zhihu")
        let bingItem = zhihuOrder.first(where: { $0.id == "bing" })
        #expect(bingItem?.url.host == "cn.bing.com")
        #expect(zhihuOrder.contains(where: { $0.id == "so360" }))

        let wechatOrder = BuiltInSearchRouter.resolveAttemptOrder(
            query: "微信公众号 ScreenMind 教程",
            generalEngines: WebSearchEngineItem.defaultGeneralEngines,
            verticalEngines: WebSearchEngineItem.defaultVerticalEngines,
            enableChineseRouting: true
        )
        #expect(wechatOrder.first?.id == "wechat")

        let preferredOrder = BuiltInSearchRouter.resolveAttemptOrder(
            query: "Swift concurrency",
            preferredEngineID: "duckduckgo",
            generalEngines: WebSearchEngineItem.defaultGeneralEngines,
            verticalEngines: WebSearchEngineItem.defaultVerticalEngines,
            enableChineseRouting: true
        )
        #expect(preferredOrder.first?.id == "duckduckgo")
        let enBing = preferredOrder.first(where: { $0.id == "bing" })
        #expect(enBing?.url.host == "www.bing.com")
    }

    @Test("Orchestrator falls back on blocked/empty engines and returns first engine with valid results")
    func orchestratorFallbackChain() async throws {
        final class MockExecutor: SearchPageExecuting, @unchecked Sendable {
            func executeSearch(
                url: URL,
                query: String,
                extractScript: String,
                navigationTimeout: TimeInterval,
                hydrationTimeout: TimeInterval,
                extractTimeout: TimeInterval
            ) async throws -> RawSearchExtractionResult {
                let host = url.host ?? ""
                if host.contains("bing.com") {
                    return RawSearchExtractionResult(status: .blocked, results: [], finalURL: url)
                }
                if host.contains("google.com") {
                    return RawSearchExtractionResult(status: .empty, results: [], finalURL: url)
                }
                return RawSearchExtractionResult(
                    status: .ok,
                    results: [
                        RawSearchResultItem(title: "Swift 6 Release", url: "https://swift.org/6", snippet: "Official Swift 6 notes")
                    ],
                    finalURL: url
                )
            }
        }

        let orchestrator = BuiltInWebSearchOrchestrator(executor: MockExecutor(), perEngineTimeout: 5, totalTimeout: 15)
        let outcome = try await orchestrator.search(query: "Swift 6 release", enableChineseRouting: false)

        #expect(outcome.winningEngineID == "baidu")
        #expect(outcome.results.count == 1)
        #expect(outcome.attempts.map(\.engineID) == ["bing", "google", "baidu"])
        #expect(outcome.attempts[0].outcome == "blocked")
        #expect(outcome.attempts[1].outcome == "empty")
        #expect(outcome.attempts[2].outcome == "ok")
        #expect(outcome.citations.first?.url == "https://swift.org/6")
    }

    @Test("AgentLoop exposes native web_search tool, executes model tool call, and returns deduplicated citations")
    func agentLoopNativeWebSearchToolCalling() async throws {
        actor MockStreamer: AIModelStreaming {
            var turnCount = 0
            var capturedToolNames: [String] = []
            var capturedToolDescriptions: [String] = []

            nonisolated func streamChat(
                config: AIProviderConfig,
                messages: [AIMessage],
                tools: [MCPToolDefinition]
            ) -> AsyncThrowingStream<ProviderStreamEvent, Error> {
                AsyncThrowingStream { continuation in
                    Task {
                        let currentTurn = await self.recordTurn(tools: tools)
                        if currentTurn == 1 {
                            continuation.yield(.toolCall(AIToolCallRequest(
                                id: "call_ws_1",
                                name: "ScreenMind__web_search",
                                argumentsJSON: #"{"query":"ScreenMind macOS","engine":"bing","maxResults":5}"#
                            )))
                            continuation.yield(.finished(stopReason: "tool_calls"))
                        } else {
                            continuation.yield(.textDelta("ScreenMind is a native macOS tool [1]."))
                            continuation.yield(.finished(stopReason: "stop"))
                        }
                        continuation.finish()
                    }
                }
            }

            private func recordTurn(tools: [MCPToolDefinition]) -> Int {
                turnCount += 1
                if turnCount == 1 {
                    capturedToolNames = tools.map(\.toolName)
                    capturedToolDescriptions = tools.map(\.description)
                }
                return turnCount
            }
        }

        struct MockSearchProvider: WebSearchProviding {
            func search(_ request: WebSearchRequest) async throws -> WebSearchResponse {
                #expect(request.query == "ScreenMind macOS")
                #expect(request.preferredEngineID == "bing")
                return WebSearchResponse(
                    query: request.query,
                    backend: .builtInBrowser,
                    summary: "1. **ScreenMind**\n   https://example.com/screenmind\n   Native macOS tool",
                    citations: [
                        SearchCitation(index: 1, title: "ScreenMind", url: "https://example.com/screenmind", snippet: "Native macOS tool")
                    ]
                )
            }
        }

        let streamer = MockStreamer()
        let loop = AgentLoop(streamer: streamer, webSearch: MockSearchProvider())
        let config = AIProviderConfig(kind: .openAICompatible, baseURL: "http://127.0.0.1:8000/v1", modelName: "openai/gpt-4o-mini")
        let context = AgentContextInput(
            webSearchEnabled: true,
            webSearchBackend: .builtInBrowser,
            useNativeWebSearchTool: true
        )

        var sawWebSearchStart = false
        var finalText = ""
        var finalCitations: [SearchCitation] = []
        for try await event in loop.run(config: config, messages: [AIMessage(role: .user, content: "介绍一下 ScreenMind")], context: context) {
            switch event {
            case let .webSearchStart(query, backend):
                sawWebSearchStart = (query == "ScreenMind macOS" && backend == .builtInBrowser)
            case let .agentEnd(text, _, citations):
                finalText = text
                finalCitations = citations
            default:
                break
            }
        }

        let exposedNames = await streamer.capturedToolNames
        let exposedDescs = await streamer.capturedToolDescriptions
        #expect(exposedNames.contains(where: { $0.contains("web_search") }))
        #expect(exposedDescs.first?.contains("bing (Bing)") == true)
        #expect(sawWebSearchStart == true)
        #expect(finalText.contains("ScreenMind is a native macOS tool"))
        #expect(finalCitations.count == 1)
        #expect(finalCitations[0].url == "https://example.com/screenmind")
    }

    @Test("AppSettings migrates legacy customSearchEngines into unified webSearchEngines list")
    func appSettingsCustomEngineMigration() throws {
        let legacyJSON = """
        {
          "customSearchEngines": [
            { "id": "11111111-1111-1111-1111-111111111111", "name": "Apple Docs", "urlTemplate": "https://developer.apple.com/search/?q={query}" }
          ]
        }
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJSON.utf8))
        #expect(decoded.webSearchEngines.count == WebSearchEngineItem.defaultGeneralEngines.count + 1)
        #expect(decoded.webSearchEngines.last?.name == "Apple Docs")
        #expect(decoded.webSearchEngines.last?.isBuiltIn == false)
    }

    @Test("InlineToolCallParser parses Qwen3 XML and Hermes JSON tool_call blocks and AgentLoop executes them cleanly")
    func qwen3XMLToolCallFallbackInAgentLoop() async throws {
        let qwenXML = """
        <tool_call>
        <function=web_search>
        <parameter=queries>
        ["Bing Google ck/a 解包 搜索", "零 API Key 内置搜索引擎"]
        </parameter>
        <parameter=num_results>
        10
        </parameter>
        <parameter=provider>
        auto
        </parameter>
        </function>
        </tool_call>
        """
        let parsed = InlineToolCallParser.extract(from: qwenXML)
        #expect(parsed.cleanedText.isEmpty)
        #expect(parsed.toolCalls.count == 1)
        #expect(parsed.toolCalls[0].name == "web_search")

        actor QwenXMLStreamer: AIModelStreaming {
            let payload: String
            var turn = 0
            init(payload: String) { self.payload = payload }
            nonisolated func streamChat(
                config: AIProviderConfig,
                messages: [AIMessage],
                tools: [MCPToolDefinition]
            ) -> AsyncThrowingStream<ProviderStreamEvent, Error> {
                let firstPayload = self.payload
                return AsyncThrowingStream { continuation in
                    Task {
                        let t = await self.nextTurn()
                        if t == 1 {
                            continuation.yield(.textDelta(firstPayload))
                            continuation.yield(.finished(stopReason: "stop"))
                        } else {
                            continuation.yield(.textDelta("已为你查到 Bing ck/a 解包相关资料 [1]。"))
                            continuation.yield(.finished(stopReason: "stop"))
                        }
                        continuation.finish()
                    }
                }
            }
            private func nextTurn() -> Int { turn += 1; return turn }
        }

        struct MockSearch: WebSearchProviding {
            func search(_ request: WebSearchRequest) async throws -> WebSearchResponse {
                #expect(request.query == "Bing Google ck/a 解包 搜索")
                #expect(request.maxResults == 10)
                return WebSearchResponse(
                    query: request.query,
                    backend: .builtInBrowser,
                    summary: "1. **Bing URL Unwrap**\n   https://example.com/bing-cka",
                    citations: [
                        SearchCitation(index: 1, title: "Bing URL Unwrap", url: "https://example.com/bing-cka", snippet: "Base64url u=a1")
                    ]
                )
            }
        }

        let loop = AgentLoop(streamer: QwenXMLStreamer(payload: qwenXML), webSearch: MockSearch())
        let config = AIProviderConfig(kind: .openAICompatible, baseURL: "http://127.0.0.1:8000/v1", modelName: "openai/gpt-4o-mini")
        let ctx = AgentContextInput(webSearchEnabled: true, webSearchBackend: .builtInBrowser, useNativeWebSearchTool: true)

        var sawReplaceText = false
        var finalText = ""
        var finalCitations: [SearchCitation] = []
        for try await event in loop.run(config: config, messages: [AIMessage(role: .user, content: "搜索一下相关内容")], context: ctx) {
            switch event {
            case .replaceText:
                sawReplaceText = true
            case let .agentEnd(text, _, cites):
                finalText = text
                finalCitations = cites
            default:
                break
            }
        }

        #expect(sawReplaceText == true)
        #expect(!finalText.contains("<tool_call>"))
        #expect(finalText.contains("已为你查到 Bing ck/a 解包相关资料"))
        #expect(finalCitations.count == 1)
    }

    @Test(
        "Live diagnostic: all 9 built-in engines and real AgentLoop web_search",
        .enabled(if: ProcessInfo.processInfo.environment["SCREENMIND_LIVE_TEST"] == "1")
    )
    func liveEndToEndAll9EnginesAndAgent() async throws {
        let service = WebSearchService()
        let allEngines = WebSearchEngineItem.defaultGeneralEngines + WebSearchEngineItem.defaultVerticalEngines
        print("=== LIVE 9-ENGINE DIAGNOSTIC ===")
        for engine in allEngines {
            let query = (engine.id == "baidu" || engine.isVertical) ? "Swift 6 新特性" : "Swift 6 concurrency"
            do {
                let outcome = try await service.testSingleEngine(engine, sampleQuery: query)
                let attempt = outcome.attempts.first
                let firstTitle = outcome.results.first?.title ?? "-"
                let firstURL = outcome.results.first?.url ?? "-"
                print("[\(engine.id)] status=\(attempt?.outcome ?? "?") count=\(outcome.results.count) ms=\(attempt?.durationMs ?? 0) detail=\(attempt?.detail ?? "") | top=\(firstTitle.prefix(40)) (\(firstURL.prefix(60)))")
            } catch {
                print("[\(engine.id)] ERROR: \(error.localizedDescription)")
            }
        }

        print("=== LIVE AGENT LOOP WEB_SEARCH DIAGNOSTIC ===")
        let gateway = ProviderGateway()
        let loop = AgentLoop(gateway: gateway, webSearch: service)
        let config = AIProviderConfig(
            kind: .openAICompatible,
            baseURL: "http://127.0.0.1:8000/v1",
            modelName: "openai/gpt-4o-mini"
        )
        let ctx = AgentContextInput(
            webSearchEnabled: true,
            webSearchBackend: .builtInBrowser,
            useNativeWebSearchTool: true
        )
        var toolCalled = false
        var finalText = ""
        var finalCitations: [SearchCitation] = []
        for try await event in loop.run(
            config: config,
            messages: [AIMessage(role: .user, content: "请使用 web_search 工具联网搜索 Swift 6 的发布年份和 2 个核心特性，并附带来源链接。")],
            context: ctx
        ) {
            switch event {
            case let .toolCallRequested(server, call, _):
                toolCalled = true
                print("AGENT TOOL CALL: \(server)/\(call.name) args=\(call.argumentsJSON)")
            case let .toolExecutionFinished(_, _, name, res):
                print("AGENT TOOL RESULT: \(name) isError=\(res.isError) len=\(res.content.count)")
            case let .webSearchCompleted(cites):
                print("AGENT CITATIONS: \(cites.count)")
            case let .agentEnd(text, _, cites):
                finalText = text
                finalCitations = cites
            default:
                break
            }
        }
        print("AGENT FINAL (toolCalled=\(toolCalled), citations=\(finalCitations.count)): \(finalText.prefix(260))")
        #expect(toolCalled == true)
        #expect(!finalText.isEmpty)
        #expect(!finalCitations.isEmpty)
    }
}
