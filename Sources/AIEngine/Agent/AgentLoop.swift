import CryptoKit
import Foundation
import ScreenMindCore

/// Minimal Layer-1 streaming seam consumed by `AgentLoop`, `TranslationService`, and `VLMOCRService`.
public protocol AIModelStreaming: Sendable {
    func streamChat(
        config: AIProviderConfig,
        messages: [AIMessage],
        tools: [MCPToolDefinition]
    ) -> AsyncThrowingStream<ProviderStreamEvent, Error>
}

extension ProviderGateway: AIModelStreaming {}

/// Layer-2 Pi-style transparent async event stream state machine (`pi-agent-core` equivalent).
/// Zero hidden/bloated prompt injection: only injects explicitly attached OCR, clipboard, image, and web-search context.
public struct AgentLoop: Sendable {
    public typealias ContextTransformer = @Sendable (
        _ history: [AIMessage],
        _ context: AgentContextInput,
        _ searchResponse: WebSearchResponse?
    ) -> [AIMessage]

    private let streamer: any AIModelStreaming
    private let mcpManager: (any MCPClientManaging)?
    private let webSearch: (any WebSearchProviding)?
    private let contextTransformer: ContextTransformer

    public init(
        streamer: any AIModelStreaming,
        mcpManager: (any MCPClientManaging)? = nil,
        webSearch: (any WebSearchProviding)? = nil,
        contextTransformer: ContextTransformer? = nil
    ) {
        self.streamer = streamer
        self.mcpManager = mcpManager
        self.webSearch = webSearch
        self.contextTransformer = contextTransformer ?? Self.defaultTransformContext
    }

    public init(
        gateway: ProviderGateway,
        mcpManager: (any MCPClientManaging)? = nil,
        webSearch: (any WebSearchProviding)? = nil,
        contextTransformer: ContextTransformer? = nil
    ) {
        self.init(
            streamer: gateway,
            mcpManager: mcpManager,
            webSearch: webSearch,
            contextTransformer: contextTransformer
        )
    }

    public func run(
        config: AIProviderConfig,
        messages: [AIMessage],
        context: AgentContextInput = AgentContextInput(),
        approvalGate: ToolApprovalGate? = nil
    ) -> AsyncThrowingStream<AgentEvent, Error> {
        let streamer = self.streamer
        let mcpManager = self.mcpManager
        let webSearch = self.webSearch
        let transformContext = self.contextTransformer

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try Task.checkCancellation()
                    continuation.yield(.agentStart)

                    // 1. Optional pre-turn web search grounding (used for legacy/API backends; built-in browser uses native `web_search` tool)
                    var citations: [SearchCitation] = []
                    var searchResponse: WebSearchResponse?
                    let shouldUseNativeWebSearchTool = context.webSearchEnabled
                        && webSearch != nil
                        && context.webSearchBackend == .builtInBrowser
                        && context.useNativeWebSearchTool

                    if context.webSearchEnabled,
                       !shouldUseNativeWebSearchTool,
                       let webSearch,
                       let query = Self.extractSearchQuery(from: messages),
                       !query.isEmpty {
                        try Task.checkCancellation()
                        continuation.yield(.webSearchStart(query: query, backend: context.webSearchBackend))

                        let request = WebSearchRequest(
                            query: query,
                            backend: context.webSearchBackend,
                            maxResults: 5,
                            baseURL: context.webSearchBackend == .searxng ? context.searxngBaseURL : nil,
                            generalEngines: context.webSearchEngines,
                            verticalEngines: context.verticalSearchEngines,
                            enableChineseRouting: context.enableChineseVerticalSearchRouting
                        )
                        do {
                            let response = try await webSearch.search(request)
                            try Task.checkCancellation()

                            searchResponse = response
                            citations = response.citations
                            continuation.yield(.webSearchCompleted(citations))
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            // Gracefully degrade: never block the user's configured LLM if web search is unconfigured or unavailable.
                            continuation.yield(.webSearchFailed(error.localizedDescription))
                        }
                    }

                    // 2. Transparent context assembly (zero hidden prompt injection when inputs are empty)
                    var workingMessages = transformContext(messages, context, searchResponse)

                    // 3. Collect enabled MCP tools + optional native `web_search` tool & build collision-free wire mapping
                    var discoveredTools: [MCPToolDefinition]
                    if let mcpManager, !context.enabledMCPServers.isEmpty {
                        discoveredTools = await mcpManager.enabledTools(forServerNames: context.enabledMCPServers)
                    } else {
                        discoveredTools = []
                    }

                    let nativeWebSearchToolName = "web_search"
                    if shouldUseNativeWebSearchTool {
                        discoveredTools.insert(
                            Self.makeNativeWebSearchToolDefinition(context: context),
                            at: 0
                        )
                    }

                    let toolRegistry = ToolRoutingTable(tools: discoveredTools)

                    // 4. Bounded multi-turn agent loop
                    let maxTurns = max(1, context.maxTurns)
                    var accumulatedText = ""
                    var accumulatedReasoning = ""

                    for turn in 1...maxTurns {
                        try Task.checkCancellation()
                        continuation.yield(.turnStart(turn))

                        var turnText = ""
                        var turnToolCalls: [AIToolCallRequest] = []

                        let providerStream = streamer.streamChat(
                            config: config,
                            messages: workingMessages,
                            tools: toolRegistry.wireTools
                        )

                        for try await event in providerStream {
                            try Task.checkCancellation()
                            switch event {
                            case let .reasoningDelta(delta):
                                accumulatedReasoning.append(delta)
                                continuation.yield(.reasoningDelta(delta))
                            case let .textDelta(delta):
                                turnText.append(delta)
                                accumulatedText.append(delta)
                                continuation.yield(.textDelta(delta))
                            case let .toolCall(call):
                                turnToolCalls.append(call)
                            case let .usage(usage):
                                continuation.yield(.usage(usage))
                            case .finished:
                                break
                            }
                        }

                        try Task.checkCancellation()

                        // Fallback for models/proxies (e.g. Qwen3 XML or Hermes JSON) that emit
                        // `<tool_call>...</tool_call>` inside plain text instead of structured `delta.tool_calls`.
                        if turnToolCalls.isEmpty && !toolRegistry.wireTools.isEmpty {
                            let parsed = InlineToolCallParser.extract(from: turnText)
                            if !parsed.toolCalls.isEmpty {
                                turnToolCalls = parsed.toolCalls
                                let removedLength = turnText.count
                                if accumulatedText.count >= removedLength {
                                    accumulatedText.removeLast(removedLength)
                                }
                                turnText = parsed.cleanedText
                                if !turnText.isEmpty {
                                    accumulatedText.append(turnText)
                                }
                                continuation.yield(.replaceText(accumulatedText))
                            }
                        }

                        guard !turnToolCalls.isEmpty else {
                            continuation.yield(.turnEnd(turn))
                            break
                        }

                        workingMessages.append(AIMessage(
                            role: .assistant,
                            content: turnText,
                            toolCalls: turnToolCalls
                        ))

                        for call in turnToolCalls {
                            try Task.checkCancellation()

                            // Handle native built-in `web_search` tool calls directly without MCP server routing
                            if shouldUseNativeWebSearchTool,
                               let webSearch,
                               (call.name == nativeWebSearchToolName || call.name.hasSuffix("__web_search")) {
                                let parsedArgs = Self.parseWebSearchToolArgs(call.argumentsJSON)
                                continuation.yield(.toolCallRequested(
                                    serverName: "ScreenMind",
                                    toolCall: call,
                                    isMutating: false
                                ))

                                let executionResult: MCPToolCallResult
                                if parsedArgs.query.isEmpty {
                                    executionResult = MCPToolCallResult(
                                        content: "Parameter 'query' is required and must be a non-empty search phrase.",
                                        isError: true
                                    )
                                } else {
                                    continuation.yield(.webSearchStart(query: parsedArgs.query, backend: context.webSearchBackend))
                                    do {
                                        let req = WebSearchRequest(
                                            query: parsedArgs.query,
                                            backend: context.webSearchBackend,
                                            maxResults: parsedArgs.maxResults,
                                            baseURL: context.webSearchBackend == .searxng ? context.searxngBaseURL : nil,
                                            preferredEngineID: parsedArgs.engine,
                                            generalEngines: context.webSearchEngines,
                                            verticalEngines: context.verticalSearchEngines,
                                            enableChineseRouting: context.enableChineseVerticalSearchRouting
                                        )
                                        let resp = try await webSearch.search(req)
                                        try Task.checkCancellation()
                                        if !resp.citations.isEmpty {
                                            citations = Self.mergeCitations(existing: citations, incoming: resp.citations)
                                            continuation.yield(.webSearchCompleted(citations))
                                        }
                                        let output = resp.summary?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                                            ? resp.summary!
                                            : resp.formattedPromptContext()
                                        executionResult = MCPToolCallResult(content: output, isError: false)
                                    } catch is CancellationError {
                                        throw CancellationError()
                                    } catch {
                                        continuation.yield(.webSearchFailed(error.localizedDescription))
                                        executionResult = MCPToolCallResult(
                                            content: "Web search failed: \(error.localizedDescription)",
                                            isError: false
                                        )
                                    }
                                }

                                continuation.yield(.toolExecutionFinished(
                                    serverName: "ScreenMind",
                                    toolCallID: call.id,
                                    toolName: nativeWebSearchToolName,
                                    result: executionResult
                                ))
                                workingMessages.append(.toolResult(AIToolResultMessage(
                                    toolCallID: call.id,
                                    toolName: call.name,
                                    content: executionResult.content,
                                    isError: executionResult.isError
                                )))
                                continue
                            }

                            guard let resolvedTool = toolRegistry.resolve(wireOrDirectName: call.name) else {
                                let missingResult = MCPToolCallResult(
                                    content: "Tool '\(call.name)' is not available in the enabled MCP servers.",
                                    isError: true
                                )
                                continuation.yield(.toolCallRequested(
                                    serverName: "unknown",
                                    toolCall: call,
                                    isMutating: false
                                ))
                                continuation.yield(.toolExecutionFinished(
                                    serverName: "unknown",
                                    toolCallID: call.id,
                                    toolName: call.name,
                                    result: missingResult
                                ))
                                workingMessages.append(.toolResult(AIToolResultMessage(
                                    toolCallID: call.id,
                                    toolName: call.name,
                                    content: missingResult.content,
                                    isError: true
                                )))
                                continue
                            }

                            continuation.yield(.toolCallRequested(
                                serverName: resolvedTool.serverName,
                                toolCall: call,
                                isMutating: resolvedTool.isMutating
                            ))

                            let executionResult: MCPToolCallResult
                            if resolvedTool.isMutating && context.confirmBeforeWriteMCPTool {
                                let approvalRequest = MCPToolApprovalRequest(
                                    serverName: resolvedTool.serverName,
                                    toolName: resolvedTool.toolName,
                                    argumentsJSON: call.argumentsJSON,
                                    description: resolvedTool.description
                                )
                                continuation.yield(.toolApprovalRequired(approvalRequest))

                                let approved: Bool
                                if let approvalGate {
                                    approved = await approvalGate(approvalRequest)
                                } else {
                                    approved = false
                                }
                                try Task.checkCancellation()

                                if approved {
                                    executionResult = try await Self.executeMCPTool(
                                        resolvedTool,
                                        argumentsJSON: call.argumentsJSON,
                                        mcpManager: mcpManager
                                    )
                                } else {
                                    executionResult = MCPToolCallResult(
                                        content: "User denied execution of mutating tool '\(resolvedTool.toolName)'.",
                                        isError: true
                                    )
                                }
                            } else {
                                executionResult = try await Self.executeMCPTool(
                                    resolvedTool,
                                    argumentsJSON: call.argumentsJSON,
                                    mcpManager: mcpManager
                                )
                            }

                            continuation.yield(.toolExecutionFinished(
                                serverName: resolvedTool.serverName,
                                toolCallID: call.id,
                                toolName: resolvedTool.toolName,
                                result: executionResult
                            ))

                            workingMessages.append(.toolResult(AIToolResultMessage(
                                toolCallID: call.id,
                                toolName: call.name,
                                content: executionResult.content,
                                isError: executionResult.isError
                            )))
                        }

                        continuation.yield(.turnEnd(turn))
                    }

                    try Task.checkCancellation()
                    continuation.yield(.agentEnd(
                        finalText: accumulatedText,
                        reasoningText: accumulatedReasoning,
                        citations: citations
                    ))
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    // MARK: - Transparent Default Context Assembly

    public static func defaultTransformContext(
        history: [AIMessage],
        context: AgentContextInput,
        searchResponse: WebSearchResponse?
    ) -> [AIMessage] {
        var sections: [String] = []

        if let sessionPrompt = context.sessionSystemPrompt?.trimmingCharacters(in: .whitespacesAndNewlines),
           !sessionPrompt.isEmpty {
            sections.append(sessionPrompt)
        }

        if let ocrText = context.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !ocrText.isEmpty {
            sections.append("【当前屏幕识别文本（OCR，仅在用户提问与当前画面相关时参考，无关通用问题无需强行关联）】\n\(ocrText)")
        }

        let validSnippets = context.clipboardSnippets
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !validSnippets.isEmpty {
            let formattedSnippets = validSnippets.enumerated()
                .map { "(\($0.offset + 1)) \($0.element)" }
                .joined(separator: "\n")
            sections.append("【引用的剪贴板片段】\n\(formattedSnippets)")
        }

        if let searchResponse,
           (!searchResponse.citations.isEmpty || searchResponse.summary != nil) {
            if context.includeCitations {
                sections.append(searchResponse.formattedPromptContext())
            } else {
                var lines: [String] = ["【实时联网检索结果（来源：\(searchResponse.backend.displayName)）】"]
                if let summary = searchResponse.summary, !summary.isEmpty {
                    lines.append("摘要：\(summary)")
                }
                for citation in searchResponse.citations {
                    lines.append("- \(citation.title) (\(citation.url)): \(citation.snippet)")
                }
                sections.append(lines.joined(separator: "\n"))
            }
        }

        var result = history

        if !sections.isEmpty {
            let combinedContext = sections.joined(separator: "\n\n")
            if let first = result.first, first.role == .system {
                let merged = first.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? combinedContext
                    : "\(first.content)\n\n\(combinedContext)"
                result[0] = AIMessage(
                    id: first.id,
                    role: .system,
                    content: merged
                )
            } else {
                result.insert(AIMessage(role: .system, content: combinedContext), at: 0)
            }
        }

        if let imagePNGData = context.imagePNGData, !imagePNGData.isEmpty,
           let lastUserIndex = result.lastIndex(where: { $0.role == .user }),
           result[lastUserIndex].imagePNGData == nil {
            let original = result[lastUserIndex]
            result[lastUserIndex] = AIMessage(
                id: original.id,
                role: .user,
                content: original.content,
                imagePNGData: imagePNGData,
                toolCalls: original.toolCalls,
                toolCallID: original.toolCallID,
                toolName: original.toolName
            )
        }

        return result
    }

    // MARK: - Native `web_search` Tool Helpers

    private static func makeNativeWebSearchToolDefinition(context: AgentContextInput) -> MCPToolDefinition {
        let engineSummary = BuiltInSearchRouter.describeEnabledEngines(
            generalEngines: context.webSearchEngines,
            verticalEngines: context.verticalSearchEngines,
            enableChineseRouting: context.enableChineseVerticalSearchRouting
        )
        let desc = """
        Search the live web for up-to-date facts, docs, news, or error solutions. \
        Use concise distilled keywords (do NOT URL-encode). \
        Enabled engines in fallback order: \(engineSummary). \
        When results are returned, cite sources with [1], [2] markers if helpful.
        """
        let schemaJSON = """
        {
          "type": "object",
          "properties": {
            "query": {
              "type": "string",
              "description": "Search query keywords or natural-language phrase (not URL-encoded)."
            },
            "engine": {
              "type": "string",
              "description": "Optional preferred engine ID to try first (e.g. bing, baidu, google, duckduckgo, brave, zhihu, wechat)."
            },
            "maxResults": {
              "type": "integer",
              "description": "Optional max results (1-20, default 8)."
            }
          },
          "required": ["query"]
        }
        """
        return MCPToolDefinition(
            serverName: "ScreenMind",
            toolName: "web_search",
            description: desc,
            isMutating: false,
            readOnlyHint: true,
            destructiveHint: false,
            inputSchemaJSON: schemaJSON
        )
    }

    private static func parseWebSearchToolArgs(_ json: String) -> (query: String, engine: String?, maxResults: Int) {
        guard let data = json.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ("", nil, 8)
        }
        var query = (dict["query"] as? String)
            ?? (dict["q"] as? String)
            ?? (dict["keyword"] as? String)
            ?? ""
        query = query.trimmingCharacters(in: .whitespacesAndNewlines)

        // Support models that pass `queries: ["...", "..."]` (e.g. Qwen3 XML tool calls)
        if query.isEmpty {
            if let arr = dict["queries"] as? [String],
               let first = arr.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }).first(where: { !$0.isEmpty }) {
                query = first
            } else if let rawQueries = dict["queries"] as? String {
                let trimmed = rawQueries.trimmingCharacters(in: .whitespacesAndNewlines)
                if let qData = trimmed.data(using: .utf8),
                   let arr = try? JSONSerialization.jsonObject(with: qData) as? [String],
                   let first = arr.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }).first(where: { !$0.isEmpty }) {
                    query = first
                } else {
                    query = trimmed
                }
            }
        }

        let engine = ((dict["engine"] as? String) ?? (dict["provider"] as? String))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedEngine: String? = (engine == nil || engine?.isEmpty == true || engine?.lowercased() == "auto") ? nil : engine

        let maxResults: Int
        if let n = dict["maxResults"] as? Int ?? dict["max_results"] as? Int ?? dict["num_results"] as? Int {
            maxResults = n
        } else if let s = (dict["maxResults"] as? String ?? dict["max_results"] as? String ?? dict["num_results"] as? String),
                  let n = Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) {
            maxResults = n
        } else {
            maxResults = 8
        }
        return (query, normalizedEngine, min(max(1, maxResults), 20))
    }

    private static func mergeCitations(existing: [SearchCitation], incoming: [SearchCitation]) -> [SearchCitation] {
        var seen = Set(existing.map(\.url))
        var merged = existing
        for item in incoming where !seen.contains(item.url) {
            seen.insert(item.url)
            merged.append(item)
        }
        return merged.enumerated().map { idx, item in
            SearchCitation(index: idx + 1, title: item.title, url: item.url, snippet: item.snippet)
        }
    }

    // MARK: - Helpers

    /// Produces a cross-provider safe tool identifier matching `^[a-zA-Z0-9_-]{1,64}$`.
    /// Truncates long names deterministically with an 8-char SHA-256 hex suffix to prevent collisions.
    public static func namespacedToolName(serverName: String, toolName: String) -> String {
        let safeServer = sanitizeIdentifier(serverName)
        let safeTool = sanitizeIdentifier(toolName)
        let raw = "mcp__\(safeServer)__\(safeTool)"
        if raw.count <= 64 {
            return raw
        }
        let digest = SHA256.hash(data: Data("\(serverName)::\(toolName)".utf8))
        let hash8 = digest.prefix(4).map { String(format: "%02x", $0) }.joined()
        let prefixLen = 64 - 1 - hash8.count
        return "\(raw.prefix(prefixLen))_\(hash8)"
    }

    /// Ensures every MCP tool's `inputSchema` is a valid JSON Schema object with top-level `"type": "object"`
    /// and `"properties"` dictionary so strict LLM APIs (OpenAI / Anthropic / Gemini) never return HTTP 400.
    public static func sanitizeToolInputSchema(_ rawJSON: String?) -> String {
        let fallback = "{\"type\":\"object\",\"properties\":{}}"
        guard let rawJSON = rawJSON?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawJSON.isEmpty,
              let data = rawJSON.data(using: .utf8),
              var obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return fallback
        }
        if (obj["type"] as? String)?.isEmpty != false {
            obj["type"] = "object"
        }
        if (obj["type"] as? String) == "object", obj["properties"] == nil {
            obj["properties"] = [String: Any]()
        }
        guard let cleanData = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
              let cleanString = String(data: cleanData, encoding: .utf8) else {
            return fallback
        }
        return cleanString
    }

    /// Caps huge MCP tool responses to protect the model context window while preserving head & tail context.
    public static func truncateToolResult(_ result: MCPToolCallResult, maxChars: Int = 24_000) -> MCPToolCallResult {
        guard result.content.count > maxChars, maxChars > 200 else {
            return result
        }
        let omitted = result.content.count - maxChars
        let headCount = Int(Double(maxChars) * 0.78)
        let tailCount = maxChars - headCount
        let head = result.content.prefix(headCount)
        let tail = result.content.suffix(tailCount)
        let truncated = "\(head)\n\n… [ScreenMind truncated \(omitted) characters to fit context window] …\n\n\(tail)"
        return MCPToolCallResult(content: truncated, isError: result.isError)
    }

    private static func sanitizeIdentifier(_ raw: String) -> String {
        let mapped = raw.map { ch -> Character in
            if ch.isASCII && (ch.isLetter || ch.isNumber || ch == "_" || ch == "-") {
                return ch
            }
            return "_"
        }
        let str = String(mapped)
        return str.isEmpty ? "mcp" : str
    }

    private static func extractSearchQuery(from messages: [AIMessage]) -> String? {
        messages.last(where: { $0.role == .user })?
            .content
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func executeMCPTool(
        _ tool: MCPToolDefinition,
        argumentsJSON: String,
        mcpManager: (any MCPClientManaging)?
    ) async throws -> MCPToolCallResult {
        guard let mcpManager else {
            return MCPToolCallResult(
                content: "MCP client manager is not configured.",
                isError: true
            )
        }
        do {
            let rawResult = try await mcpManager.callTool(
                serverName: tool.serverName,
                toolName: tool.toolName,
                argumentsJSON: argumentsJSON
            )
            return truncateToolResult(rawResult)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return MCPToolCallResult(
                content: "Tool execution error: \(error.localizedDescription)",
                isError: true
            )
        }
    }
}

// MARK: - Collision-Free Wire Tool Registry

private struct ToolRoutingTable: Sendable {
    let wireTools: [MCPToolDefinition]
    private let byWireName: [String: MCPToolDefinition]
    private let byDirectName: [String: MCPToolDefinition]
    private let ambiguousDirectNames: Set<String>

    init(tools: [MCPToolDefinition]) {
        var usedWireNames: Set<String> = []
        var wireList: [MCPToolDefinition] = []
        var wireMap: [String: MCPToolDefinition] = [:]
        var directMap: [String: MCPToolDefinition] = [:]
        var directCounts: [String: Int] = [:]

        for tool in tools {
            directCounts[tool.toolName, default: 0] += 1
        }
        let ambiguous = Set(directCounts.filter { $0.value > 1 }.keys)

        for tool in tools {
            let baseWire = AgentLoop.namespacedToolName(serverName: tool.serverName, toolName: tool.toolName)
            var candidate = baseWire
            var suffix = 2
            while !usedWireNames.insert(candidate).inserted {
                let tag = "_\(suffix)"
                candidate = "\(baseWire.prefix(64 - tag.count))\(tag)"
                suffix += 1
            }

            wireMap[candidate] = tool
            if !ambiguous.contains(tool.toolName) {
                directMap[tool.toolName] = tool
            }

            wireList.append(MCPToolDefinition(
                serverName: tool.serverName,
                toolName: candidate,
                description: tool.description.isEmpty ? "[\(tool.serverName)] \(tool.toolName)" : "[\(tool.serverName)] \(tool.description)",
                isMutating: tool.isMutating,
                readOnlyHint: tool.readOnlyHint,
                destructiveHint: tool.destructiveHint,
                inputSchemaJSON: AgentLoop.sanitizeToolInputSchema(tool.inputSchemaJSON)
            ))
        }

        self.wireTools = wireList
        self.byWireName = wireMap
        self.byDirectName = directMap
        self.ambiguousDirectNames = ambiguous
    }

    func resolve(wireOrDirectName name: String) -> MCPToolDefinition? {
        if let exact = byWireName[name] {
            return exact
        }
        if !ambiguousDirectNames.contains(name), let direct = byDirectName[name] {
            return direct
        }
        if name.hasPrefix("mcp__") {
            let stripped = String(name.dropFirst("mcp__".count))
            if let separatorRange = stripped.range(of: "__") {
                let serverPart = String(stripped[..<separatorRange.lowerBound])
                let toolPart = String(stripped[separatorRange.upperBound...])
                if let matched = byWireName.values.first(where: {
                    $0.serverName == serverPart && $0.toolName == toolPart
                }) {
                    return matched
                }
            }
        }
        return nil
    }
}
