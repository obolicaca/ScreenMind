import Foundation
import ScreenMindCore
import ScreenMindStorage

public actor AIEngineService {
    private let keychain: KeychainStore
    public nonisolated let gateway: ProviderGateway
    public nonisolated let webSearch: WebSearchService
    public nonisolated let mcpManager: MCPClientManager
    public nonisolated let agentLoop: AgentLoop
    public nonisolated let translationService: TranslationService
    public nonisolated let vlmOCRService: VLMOCRService

    public init(
        keychain: KeychainStore = KeychainStore(),
        session: URLSession = .shared,
        mcpConfigURL: URL = StoragePaths.mcpConfigURL(),
        mcpSearchHandler: WebSearchService.MCPSearchHandler? = nil
    ) {
        self.keychain = keychain
        let gateway = ProviderGateway(session: session, keychain: keychain)
        let mcpManager = MCPClientManager(
            configStore: MCPConfigStore(fileURL: mcpConfigURL),
            keychain: keychain,
            session: session
        )
        let resolvedSearchHandler = mcpSearchHandler ?? Self.makeMCPSearchHandler(mcpManager: mcpManager)
        let webSearch = WebSearchService(
            session: session,
            keychain: keychain,
            mcpSearchHandler: resolvedSearchHandler
        )

        self.gateway = gateway
        self.mcpManager = mcpManager
        self.webSearch = webSearch
        self.agentLoop = AgentLoop(
            gateway: gateway,
            mcpManager: mcpManager,
            webSearch: webSearch
        )
        self.translationService = TranslationService(gateway: gateway)
        self.vlmOCRService = VLMOCRService(gateway: gateway)
    }

    public func testConnection(provider: AIProviderKind, baseURL: String, modelName: String) async throws -> String {
        let config = AIProviderConfig(
            kind: provider,
            baseURL: baseURL,
            modelName: modelName
        )
        return try await gateway.testConnection(config: config)
    }

    public func fetchModels(provider: AIProviderKind, baseURL: String) async throws -> [String] {
        let infos = try await fetchModelInfos(provider: provider, baseURL: baseURL)
        return infos.map(\.id)
    }

    public func fetchModelInfos(
        provider: AIProviderKind,
        baseURL: String,
        allowInteractiveKeychainRead: Bool = true
    ) async throws -> [AIModelInfo] {
        let config = AIProviderConfig(
            kind: provider,
            baseURL: baseURL,
            modelName: ""
        )
        return try await gateway.fetchModels(
            config: config,
            allowInteractiveKeychainRead: allowInteractiveKeychainRead
        )
    }

    public nonisolated func runAgentChat(
        config: AIProviderConfig,
        messages: [AIMessage],
        context: AgentContextInput = AgentContextInput(),
        approvalGate: ToolApprovalGate? = nil
    ) -> AsyncThrowingStream<AgentEvent, Error> {
        agentLoop.run(
            config: config,
            messages: messages,
            context: context,
            approvalGate: approvalGate
        )
    }

    public nonisolated func streamTranslate(
        text: String,
        sourceLanguage: String = "自动检测",
        targetLanguage: String = "简体中文",
        style: TranslationStyle = .technical,
        config: AIProviderConfig
    ) -> AsyncThrowingStream<ProviderStreamEvent, Error> {
        translationService.streamTranslate(
            text: text,
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage,
            style: style,
            config: config
        )
    }

    public nonisolated func streamVLMOCR(
        imagePNGData: Data,
        config: AIProviderConfig
    ) -> AsyncThrowingStream<ProviderStreamEvent, Error> {
        vlmOCRService.streamRecognizeMarkdown(
            imagePNGData: imagePNGData,
            config: config
        )
    }

    public func shutdown() async {
        await mcpManager.shutdownAll()
    }

    public nonisolated func terminateAllSubprocessesSynchronously() {
        StdioMCPProcessRegistry.shared.terminateAllSynchronously()
    }

    // MARK: - Default MCP Search Wiring

    private static func makeMCPSearchHandler(
        mcpManager: MCPClientManager
    ) -> WebSearchService.MCPSearchHandler {
        { query, maxResults in
            let tools = await mcpManager.allConnectedTools()
            guard let searchTool = selectBestSearchTool(from: tools) else {
                throw ScreenMindError.webSearchFailed(
                    "未找到已连接的 MCP 搜索工具，请先在「偏好设置 → MCP 扩展」启用并连接支持搜索的服务。"
                )
            }

            let argsJSON = buildSearchArgumentsJSON(
                for: searchTool,
                query: query,
                maxResults: maxResults
            )
            let result = try await mcpManager.callTool(
                serverName: searchTool.serverName,
                toolName: searchTool.toolName,
                argumentsJSON: argsJSON
            )
            if result.isError {
                throw ScreenMindError.webSearchFailed(result.content)
            }

            return parseCitationsFromMCPContent(
                result.content,
                serverName: searchTool.serverName,
                toolName: searchTool.toolName,
                maxResults: maxResults
            )
        }
    }

    private static func selectBestSearchTool(from tools: [MCPToolDefinition]) -> MCPToolDefinition? {
        let candidates = tools.filter { !$0.isMutating }
        let scored: [(MCPToolDefinition, Int)] = candidates.compactMap { tool in
            let name = tool.toolName.lowercased()
            let desc = tool.description.lowercased()
            var score = 0
            if name.contains("web_search") || name.contains("websearch") { score += 50 }
            if name.contains("search") { score += 30 }
            if name.contains("tavily") || name.contains("brave") || name.contains("perplexity") || name.contains("searx") || name.contains("exa") {
                score += 20
            }
            if name.contains("query") || name.contains("lookup") { score += 10 }
            if desc.contains("web search") || desc.contains("search the web") { score += 15 }
            else if desc.contains("search") { score += 5 }
            return score > 0 ? (tool, score) : nil
        }
        return scored.max(by: { $0.1 < $1.1 })?.0
    }

    private static func buildSearchArgumentsJSON(
        for tool: MCPToolDefinition,
        query: String,
        maxResults: Int
    ) -> String {
        var args: [String: Any] = [:]
        var queryKey = "query"
        var limitKey: String?

        if let schemaJSON = tool.inputSchemaJSON,
           let data = schemaJSON.data(using: .utf8),
           let schema = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let props = schema["properties"] as? [String: Any] {
            let propKeys = Set(props.keys)
            for candidate in ["query", "q", "search_query", "keyword", "keywords", "text", "input"] {
                if propKeys.contains(candidate) {
                    queryKey = candidate
                    break
                }
            }
            for candidate in ["max_results", "count", "limit", "num_results", "top_k"] {
                if propKeys.contains(candidate) {
                    limitKey = candidate
                    break
                }
            }
        }

        args[queryKey] = query
        if let limitKey {
            args[limitKey] = maxResults
        }
        return ProviderHelpers.serializeJSONString(args)
    }

    private static func parseCitationsFromMCPContent(
        _ content: String,
        serverName: String,
        toolName: String,
        maxResults: Int
    ) -> [SearchCitation] {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if let data = trimmed.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) {
            let items: [[String: Any]]
            if let array = json as? [[String: Any]] {
                items = array
            } else if let dict = json as? [String: Any] {
                items = (dict["results"] as? [[String: Any]])
                    ?? (dict["items"] as? [[String: Any]])
                    ?? (dict["data"] as? [[String: Any]])
                    ?? []
            } else {
                items = []
            }

            if !items.isEmpty {
                let parsed = items.prefix(maxResults).enumerated().compactMap { offset, item -> SearchCitation? in
                    let url = (item["url"] as? String)
                        ?? (item["link"] as? String)
                        ?? (item["href"] as? String)
                        ?? ""
                    guard !url.isEmpty else { return nil }
                    let title = ((item["title"] as? String) ?? (item["name"] as? String))
                        .flatMap { $0.isEmpty ? nil : $0 } ?? url
                    let snippet = (item["snippet"] as? String)
                        ?? (item["content"] as? String)
                        ?? (item["description"] as? String)
                        ?? ""
                    return SearchCitation(index: offset + 1, title: title, url: url, snippet: snippet)
                }
                if !parsed.isEmpty {
                    return parsed
                }
            }
        }

        // Fallback: extract Markdown links [title](https://...) from text
        let mdPattern = #"\[([^\]]+)\]\((https?://[^\s\)]+)\)"#
        if let regex = try? NSRegularExpression(pattern: mdPattern) {
            let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            let matches = regex.matches(in: trimmed, range: nsRange)
            if !matches.isEmpty {
                return matches.prefix(maxResults).enumerated().compactMap { offset, match in
                    guard let titleRange = Range(match.range(at: 1), in: trimmed),
                          let urlRange = Range(match.range(at: 2), in: trimmed) else {
                        return nil
                    }
                    return SearchCitation(
                        index: offset + 1,
                        title: String(trimmed[titleRange]),
                        url: String(trimmed[urlRange]),
                        snippet: ""
                    )
                }
            }
        }

        // Plain-text fallback so model still receives the MCP search answer.
        return [
            SearchCitation(
                index: 1,
                title: "\(serverName)/\(toolName)",
                url: "mcp://\(serverName)/\(toolName)",
                snippet: trimmed
            )
        ]
    }
}
