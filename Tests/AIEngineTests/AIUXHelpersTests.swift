import AIEngine
import Foundation
import ScreenMindCore
import Testing

@Suite("AI UX Upgrade Helpers")
struct AIUXHelpersTests {
    @Test("Slash command filter extracts single-line leading slash query and matches ZH/EN/key")
    func slashCommandFiltering() {
        #expect(AISlashCommandFilter.activeQuery(from: "") == nil)
        #expect(AISlashCommandFilter.activeQuery(from: "hello /sum") == nil)
        #expect(AISlashCommandFilter.activeQuery(from: "/sum\nnext line") == nil)
        #expect(AISlashCommandFilter.activeQuery(from: "/") == "")
        #expect(AISlashCommandFilter.activeQuery(from: "/code") == "code")

        let items = [
            AISlashCommandItem(id: "1", slashKey: "summarize", titleZH: "总结要点", titleEN: "Summarize", icon: "text.alignleft", prompt: "请总结"),
            AISlashCommandItem(id: "2", slashKey: "translate", titleZH: "翻译润色", titleEN: "Translate", icon: "globe", prompt: "请翻译"),
            AISlashCommandItem(id: "3", slashKey: "code", titleZH: "代码分析", titleEN: "Analyze Code", icon: "chevron.left.forwardslash.chevron.right", prompt: "请分析代码")
        ]

        #expect(AISlashCommandFilter.filter(items, query: "").count == 3)
        #expect(AISlashCommandFilter.filter(items, query: "SUM").map(\.id) == ["1"])
        #expect(AISlashCommandFilter.filter(items, query: "翻译").map(\.id) == ["2"])
        #expect(AISlashCommandFilter.filter(items, query: "code").map(\.id) == ["3"])
    }

    @Test("Session personas resolve appropriate system prompts and inject into AgentLoop context")
    func sessionPersonaContextInjection() {
        #expect(AISessionPersona.defaultAssistant.resolvedSystemInstruction(customPrompt: "ignored") == nil)
        #expect(AISessionPersona.codeExpert.resolvedSystemInstruction(customPrompt: "")?.contains("工程师") == true)
        #expect(AISessionPersona.custom.resolvedSystemInstruction(customPrompt: "   ") == nil)
        #expect(AISessionPersona.custom.resolvedSystemInstruction(customPrompt: "Always reply in Haiku.") == "Always reply in Haiku.")

        let ctx = AgentContextInput(
            ocrText: "Sample OCR",
            sessionSystemPrompt: "Always reply in Haiku."
        )
        let assembled = AgentLoop.defaultTransformContext(
            history: [AIMessage(role: .user, content: "Hi")],
            context: ctx,
            searchResponse: nil
        )
        #expect(assembled.first?.role == .system)
        #expect(assembled.first?.content.contains("Always reply in Haiku.") == true)
        #expect(assembled.first?.content.contains("Sample OCR") == true)
    }

    @Test("MarkdownTableExporter outputs clean TSV and Markdown formats")
    func markdownTableExport() {
        let headers = ["Name", "Score"]
        let rows = [["Alpha", "98"], ["Beta|1", "95"]]

        let tsv = MarkdownTableExporter.toTSV(headers: headers, rows: rows)
        #expect(tsv == "Name\tScore\nAlpha\t98\nBeta|1\t95")

        let md = MarkdownTableExporter.toMarkdown(headers: headers, rows: rows)
        #expect(md.contains("| Name | Score |"))
        #expect(md.contains("| --- | --- |"))
        #expect(md.contains("| Beta\\|1 | 95 |"))
    }

    @Test("Smart auto-scroll pauses when user scrolls away and resumes at bottom")
    func smartAutoScrollStateMachine() {
        var state = AIChatSmartAutoScrollState()
        #expect(state.isFollowingBottom == true)
        #expect(state.shouldAutoScrollOnNewDelta() == true)
        #expect(state.hasUnreadBelow == false)

        state.userScrolledAway()
        #expect(state.isFollowingBottom == false)
        #expect(state.shouldAutoScrollOnNewDelta() == false)
        #expect(state.hasUnreadBelow == true)

        state.jumpToBottom()
        #expect(state.isFollowingBottom == true)
        #expect(state.hasUnreadBelow == false)
        #expect(state.shouldAutoScrollOnNewDelta() == true)
    }

    @Test("AIChatErrorClassifier maps 401, 429, timeout, context length, and vision errors")
    func errorClassification() {
        let auth = AIChatErrorClassifier.classify("HTTP 401 Unauthorized: invalid api key", language: .zhHans)
        #expect(auth.category == .authInvalid)
        #expect(auth.canOpenSettings == true)

        let rate = AIChatErrorClassifier.classify("429 Rate limit exceeded", language: .en)
        #expect(rate.category == .rateLimited)
        #expect(rate.canRetry == true)
        #expect(rate.canSwitchModel == true)

        let ctx = AIChatErrorClassifier.classify("maximum context length exceeded", language: .zhHans)
        #expect(ctx.category == .contextTooLong)
        #expect(ctx.canSwitchModel == true)

        let img = AIChatErrorClassifier.classify("This model does not support image input", language: .en)
        #expect(img.category == .imageUnsupported)
        #expect(img.canSwitchModel == true)

        let timeout = AIChatErrorClassifier.classify("The request timed out", language: .en)
        #expect(timeout.category == .networkOrTimeout)
        #expect(timeout.canRetry == true)
    }

    @Test("History exporter formats Markdown and prefixBefore truncates cleanly for Edit & Resend")
    func historyExportAndEditTruncate() {
        struct MockMsg: Identifiable, Equatable { let id: Int; let text: String }
        let msgs = [MockMsg(id: 1, text: "Q1"), MockMsg(id: 2, text: "A1"), MockMsg(id: 3, text: "Q2"), MockMsg(id: 4, text: "A2")]
        let truncated = AIChatHistoryExporter.prefixBefore(messages: msgs, targetID: 3)
        #expect(truncated?.map(\.id) == [1, 2])
        #expect(AIChatHistoryExporter.prefixBefore(messages: msgs, targetID: 99) == nil)

        let md = AIChatHistoryExporter.exportMarkdown(
            title: "Debug Session",
            messages: [
                AIHistoryMessageExportItem(role: .user, content: "Why is this nil?"),
                AIHistoryMessageExportItem(role: .assistant, content: "Check optional binding.")
            ],
            language: .en
        )
        #expect(md.contains("# Debug Session"))
        #expect(md.contains("## User"))
        #expect(md.contains("## Assistant"))
        #expect(md.contains("Check optional binding."))
    }

    @Test("AIDroppedFileLoader reads text files with truncation cap and rejects unsupported extensions")
    func droppedFileLoader() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let swiftFile = tmpDir.appendingPathComponent("Sample.swift")
        try String(repeating: "a", count: 200).write(to: swiftFile, atomically: true, encoding: .utf8)

        let loaded = AIDroppedFileLoader.load(url: swiftFile, maxTextChars: 50)
        if case let .textFile(fileName, content, wasTruncated) = loaded {
            #expect(fileName == "Sample.swift")
            #expect(content.hasPrefix(String(repeating: "a", count: 50)))
            #expect(content.count < 200)
            #expect(wasTruncated == true)
        } else {
            Issue.record("Expected .textFile payload")
        }

        let binFile = tmpDir.appendingPathComponent("archive.zip")
        try Data([0x50, 0x4B, 0x03, 0x04]).write(to: binFile)
        #expect(AIDroppedFileLoader.load(url: binFile) == nil)
    }

    @Test("AgentLoop gracefully degrades to LLM response when web search fails due to missing API key")
    func agentLoopWebSearchGracefulDegradation() async throws {
        struct MockStreamer: AIModelStreaming {
            func streamChat(
                config: AIProviderConfig,
                messages: [AIMessage],
                tools: [MCPToolDefinition]
            ) -> AsyncThrowingStream<ProviderStreamEvent, Error> {
                AsyncThrowingStream { (continuation: AsyncThrowingStream<ProviderStreamEvent, Error>.Continuation) in
                    continuation.yield(.textDelta("Direct LLM answer"))
                    continuation.finish()
                }
            }
        }

        struct FailingSearch: WebSearchProviding {
            func search(_ request: WebSearchRequest) async throws -> WebSearchResponse {
                throw ScreenMindError.webSearchFailed("未配置 Tavily AI Search 的 API Key")
            }
        }

        let loop = AgentLoop(streamer: MockStreamer(), webSearch: FailingSearch())
        let config = AIProviderConfig(kind: .openAICompatible, baseURL: "http://127.0.0.1:8000/v1", modelName: "openai/gpt-4o-mini")
        let context = AgentContextInput(webSearchEnabled: true, webSearchBackend: .tavily)

        var sawWebSearchFailed = false
        var finalReply = ""
        for try await event in loop.run(config: config, messages: [AIMessage(role: .user, content: "看看")], context: context) {
            switch event {
            case .webSearchFailed:
                sawWebSearchFailed = true
            case let .agentEnd(text, _, _):
                finalReply = text
            default:
                break
            }
        }

        #expect(sawWebSearchFailed == true)
        #expect(finalReply == "Direct LLM answer")
    }
}
