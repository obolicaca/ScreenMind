import Foundation
import ScreenMindCore

public struct WebSearchRequest: Equatable, Sendable {
    public var query: String
    public var backend: WebSearchBackend
    public var maxResults: Int
    public var apiKey: String?
    public var baseURL: String?
    public var timeoutSeconds: TimeInterval
    public var preferredEngineID: String?
    public var generalEngines: [WebSearchEngineItem]
    public var verticalEngines: [WebSearchEngineItem]
    public var enableChineseRouting: Bool

    public init(
        query: String,
        backend: WebSearchBackend = .builtInBrowser,
        maxResults: Int = 8,
        apiKey: String? = nil,
        baseURL: String? = nil,
        timeoutSeconds: TimeInterval = 25,
        preferredEngineID: String? = nil,
        generalEngines: [WebSearchEngineItem] = WebSearchEngineItem.defaultGeneralEngines,
        verticalEngines: [WebSearchEngineItem] = WebSearchEngineItem.defaultVerticalEngines,
        enableChineseRouting: Bool = true
    ) {
        self.query = query
        self.backend = backend
        self.maxResults = max(1, min(maxResults, 20))
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.timeoutSeconds = timeoutSeconds
        self.preferredEngineID = preferredEngineID
        self.generalEngines = generalEngines
        self.verticalEngines = verticalEngines
        self.enableChineseRouting = enableChineseRouting
    }
}

public struct WebSearchResponse: Equatable, Sendable {
    public let query: String
    public let backend: WebSearchBackend
    public let summary: String?
    public let citations: [SearchCitation]

    public init(
        query: String,
        backend: WebSearchBackend,
        summary: String? = nil,
        citations: [SearchCitation]
    ) {
        self.query = query
        self.backend = backend
        self.summary = summary
        self.citations = citations
    }

    /// Formats web search results into a transparent context block suitable for LLM grounding
    /// with explicit 1-indexed `[1][2]` reference tags.
    public func formattedPromptContext() -> String {
        var lines: [String] = []
        lines.append("【实时联网检索结果（来源：\(backend.displayName)，关键词：\(query)）】")
        if let summary, !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("摘要：\(summary)")
        }
        for citation in citations {
            lines.append("[\(citation.index)] \(citation.title) (\(citation.url))")
            if !citation.snippet.isEmpty {
                lines.append("    \(citation.snippet)")
            }
        }
        lines.append("请在回答中引用上述资料时使用对应的角标（如 [1]、[2]）。")
        return lines.joined(separator: "\n")
    }

    /// Formats 1-indexed citations as clickable Markdown references.
    public func formattedCitationFootnotes() -> String {
        citations
            .map { "[\($0.index)] [\($0.title)](\($0.url))" }
            .joined(separator: "\n")
    }
}

public protocol WebSearchProviding: Sendable {
    func search(_ request: WebSearchRequest) async throws -> WebSearchResponse
}

public extension WebSearchProviding {
    func search(
        query: String,
        backend: WebSearchBackend = .tavily,
        maxResults: Int = 5,
        apiKey: String? = nil,
        baseURL: String? = nil
    ) async throws -> [SearchCitation] {
        let response = try await search(
            WebSearchRequest(
                query: query,
                backend: backend,
                maxResults: maxResults,
                apiKey: apiKey,
                baseURL: baseURL
            )
        )
        return response.citations
    }
}

/// Layer-3 unified web search service with zero third-party dependencies.
/// Supports built-in zero-API-key multi-engine WKWebView search, Tavily, Brave Search API,
/// SearXNG, Perplexity Sonar, and an injectable MCP search handler.
public struct WebSearchService: WebSearchProviding, Sendable {
    public typealias MCPSearchHandler = @Sendable (_ query: String, _ maxResults: Int) async throws -> [SearchCitation]

    public let session: URLSession
    public let keychain: KeychainStore
    private let mcpSearchHandler: MCPSearchHandler?
    private let builtInOrchestrator: BuiltInWebSearchOrchestrator?

    public init(
        session: URLSession = .shared,
        keychain: KeychainStore = KeychainStore(),
        mcpSearchHandler: MCPSearchHandler? = nil,
        builtInOrchestrator: BuiltInWebSearchOrchestrator? = nil
    ) {
        self.session = session
        self.keychain = keychain
        self.mcpSearchHandler = mcpSearchHandler
        self.builtInOrchestrator = builtInOrchestrator
    }

    public func search(_ request: WebSearchRequest) async throws -> WebSearchResponse {
        let trimmedQuery = request.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else {
            throw ScreenMindError.webSearchFailed("搜索关键词为空。")
        }

        var normalized = request
        normalized.query = trimmedQuery

        switch normalized.backend {
        case .builtInBrowser:
            return try await searchBuiltInBrowser(normalized)
        case .tavily:
            return try await searchTavily(normalized)
        case .brave:
            return try await searchBrave(normalized)
        case .searxng:
            return try await searchSearXNG(normalized)
        case .perplexitySonar:
            return try await searchPerplexitySonar(normalized)
        case .mcpSearch:
            return try await searchViaMCP(normalized)
        }
    }

    // MARK: - Unified Multi-Engine Search (Zero-Key + API + SearXNG + MCP in User Priority Order)

    private func searchBuiltInBrowser(_ request: WebSearchRequest) async throws -> WebSearchResponse {
        let orchestrator: BuiltInWebSearchOrchestrator
        if let injected = builtInOrchestrator {
            orchestrator = injected
        } else {
            orchestrator = await SharedBuiltInWebSearchHolder.shared.orchestrator()
        }

        // Build ordered enabled list honoring user priority + optional preferredEngineID
        var ordered = request.generalEngines.filter(\.isEnabled)
        if let pref = request.preferredEngineID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !pref.isEmpty,
           let idx = ordered.firstIndex(where: { $0.id.lowercased() == pref }) {
            let item = ordered.remove(at: idx)
            ordered.insert(item, at: 0)
        }

        var allAttempts: [SearchEngineAttempt] = []
        var webBatch: [WebSearchEngineItem] = []

        func flushWebBatch() async throws -> WebSearchResponse? {
            guard !webBatch.isEmpty else { return nil }
            let batch = webBatch
            webBatch = []
            let outcome = try await orchestrator.search(
                query: request.query,
                preferredEngineID: request.preferredEngineID,
                maxResults: request.maxResults,
                generalEngines: batch,
                verticalEngines: request.verticalEngines,
                enableChineseRouting: request.enableChineseRouting
            )
            allAttempts.append(contentsOf: outcome.attempts)
            if !outcome.results.isEmpty {
                return WebSearchResponse(
                    query: request.query,
                    backend: .builtInBrowser,
                    summary: outcome.formattedToolOutput(),
                    citations: outcome.citations
                )
            }
            return nil
        }

        for item in ordered {
            try Task.checkCancellation()
            switch item.kind {
            case .builtInWeb, .customWeb:
                webBatch.append(item)
            case .tavilyAPI, .perplexityAPI, .braveAPI, .searxng, .mcpSearch:
                if let webHit = try await flushWebBatch() {
                    return webHit
                }
                let startedAt = Date()
                do {
                    let subResp = try await runProviderEngineItem(item, request: request)
                    let elapsedMs = max(1, Int(Date().timeIntervalSince(startedAt) * 1000))
                    if !subResp.citations.isEmpty || !(subResp.summary?.isEmpty ?? true) {
                        return subResp
                    }
                    allAttempts.append(SearchEngineAttempt(engineID: item.id, engineName: item.name, outcome: "no-results", durationMs: elapsedMs))
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    let elapsedMs = max(1, Int(Date().timeIntervalSince(startedAt) * 1000))
                    allAttempts.append(SearchEngineAttempt(engineID: item.id, engineName: item.name, outcome: "failed", durationMs: elapsedMs, detail: error.localizedDescription))
                }
            }
        }

        if let webHit = try await flushWebBatch() {
            return webHit
        }

        let emptyOutcome = BuiltInWebSearchOutcome(
            query: request.query,
            winningEngineID: nil,
            winningEngineName: nil,
            results: [],
            attempts: allAttempts
        )
        return WebSearchResponse(
            query: request.query,
            backend: .builtInBrowser,
            summary: emptyOutcome.formattedToolOutput(),
            citations: []
        )
    }

    private func runProviderEngineItem(_ item: WebSearchEngineItem, request: WebSearchRequest) async throws -> WebSearchResponse {
        var sub = request
        switch item.kind {
        case .tavilyAPI:
            sub.backend = .tavily
            return try await searchTavily(sub)
        case .perplexityAPI:
            sub.backend = .perplexitySonar
            return try await searchPerplexitySonar(sub)
        case .braveAPI:
            sub.backend = .brave
            return try await searchBrave(sub)
        case .searxng:
            sub.backend = .searxng
            sub.baseURL = item.urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? request.baseURL : item.urlTemplate
            return try await searchSearXNG(sub)
        case .mcpSearch:
            sub.backend = .mcpSearch
            return try await searchViaMCP(sub)
        case .builtInWeb, .customWeb:
            return try await searchBuiltInBrowser(sub)
        }
    }

    /// Runs a live single-engine diagnostic test for any engine kind in the unified Settings list.
    public func testSingleEngine(_ engine: WebSearchEngineItem, sampleQuery: String = "Swift 6") async throws -> BuiltInWebSearchOutcome {
        let startedAt = Date()
        switch engine.kind {
        case .tavilyAPI, .perplexityAPI, .braveAPI, .searxng, .mcpSearch:
            let req = WebSearchRequest(query: sampleQuery, backend: .builtInBrowser, maxResults: 5)
            do {
                let resp = try await runProviderEngineItem(engine, request: req)
                let elapsedMs = max(1, Int(Date().timeIntervalSince(startedAt) * 1000))
                let items = resp.citations.map { BuiltInSearchResultItem(title: $0.title, url: $0.url, snippet: $0.snippet) }
                return BuiltInWebSearchOutcome(
                    query: sampleQuery,
                    winningEngineID: items.isEmpty ? nil : engine.id,
                    winningEngineName: items.isEmpty ? nil : engine.name,
                    results: items,
                    attempts: [SearchEngineAttempt(engineID: engine.id, engineName: engine.name, outcome: items.isEmpty ? "no-results" : "ok", resultCount: items.count, durationMs: elapsedMs)]
                )
            } catch {
                let elapsedMs = max(1, Int(Date().timeIntervalSince(startedAt) * 1000))
                return BuiltInWebSearchOutcome(
                    query: sampleQuery,
                    winningEngineID: nil,
                    winningEngineName: nil,
                    results: [],
                    attempts: [SearchEngineAttempt(engineID: engine.id, engineName: engine.name, outcome: "failed", durationMs: elapsedMs, detail: error.localizedDescription)]
                )
            }
        case .builtInWeb, .customWeb:
            let orchestrator: BuiltInWebSearchOrchestrator
            if let injected = builtInOrchestrator {
                orchestrator = injected
            } else {
                orchestrator = await SharedBuiltInWebSearchHolder.shared.orchestrator()
            }
            var forcedEnabled = engine
            forcedEnabled.isEnabled = true
            return try await orchestrator.search(
                query: sampleQuery,
                preferredEngineID: forcedEnabled.id,
                maxResults: 5,
                generalEngines: [forcedEnabled],
                verticalEngines: [],
                enableChineseRouting: false
            )
        }
    }

    // MARK: - Tavily

    private func searchTavily(_ request: WebSearchRequest) async throws -> WebSearchResponse {
        let apiKey = try requireAPIKey(for: request)
        let endpoint = normalizedEndpoint(request.baseURL, fallback: "https://api.tavily.com/search")
        let url = try makeSearchURL(endpoint)

        var httpRequest = URLRequest(url: url, timeoutInterval: request.timeoutSeconds)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        httpRequest.setValue("application/json", forHTTPHeaderField: "Accept")

        let payload: [String: Any] = [
            "api_key": apiKey,
            "query": request.query,
            "max_results": request.maxResults,
            "include_answer": true,
            "search_depth": "basic"
        ]
        httpRequest.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data = try await executeHTTP(httpRequest)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScreenMindError.webSearchFailed("Tavily 返回了无法解析的 JSON 响应。")
        }

        let summary = (json["answer"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawResults = (json["results"] as? [[String: Any]]) ?? []
        let citations = rawResults.prefix(request.maxResults).enumerated().compactMap { offset, item -> SearchCitation? in
            guard let itemURL = item["url"] as? String, !itemURL.isEmpty else { return nil }
            let title = (item["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? titleFromURL(itemURL)
            let snippet = (item["content"] as? String) ?? (item["snippet"] as? String) ?? ""
            return SearchCitation(
                index: offset + 1,
                title: title,
                url: itemURL,
                snippet: snippet.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        return WebSearchResponse(
            query: request.query,
            backend: .tavily,
            summary: summary?.isEmpty == false ? summary : nil,
            citations: reindex(citations)
        )
    }

    // MARK: - Brave Search API

    private func searchBrave(_ request: WebSearchRequest) async throws -> WebSearchResponse {
        let apiKey = try requireAPIKey(for: request)
        let endpoint = normalizedEndpoint(request.baseURL, fallback: "https://api.search.brave.com/res/v1/web/search")
        guard var components = URLComponents(string: endpoint) else {
            throw ScreenMindError.webSearchFailed("无效的 Brave Search 地址：\(endpoint)")
        }
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "q", value: request.query))
        items.append(URLQueryItem(name: "count", value: String(request.maxResults)))
        components.queryItems = items

        guard let url = components.url else {
            throw ScreenMindError.webSearchFailed("无法构造 Brave Search 请求 URL。")
        }

        var httpRequest = URLRequest(url: url, timeoutInterval: request.timeoutSeconds)
        httpRequest.httpMethod = "GET"
        httpRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        httpRequest.setValue(apiKey, forHTTPHeaderField: "X-Subscription-Token")

        let data = try await executeHTTP(httpRequest)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScreenMindError.webSearchFailed("Brave Search 返回了无法解析的 JSON 响应。")
        }

        let webDict = json["web"] as? [String: Any]
        let rawResults = (webDict?["results"] as? [[String: Any]]) ?? []
        let citations = rawResults.prefix(request.maxResults).enumerated().compactMap { offset, item -> SearchCitation? in
            guard let itemURL = item["url"] as? String, !itemURL.isEmpty else { return nil }
            let title = (item["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? titleFromURL(itemURL)
            let snippet = (item["description"] as? String) ?? ""
            return SearchCitation(
                index: offset + 1,
                title: title,
                url: itemURL,
                snippet: snippet.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        return WebSearchResponse(
            query: request.query,
            backend: .brave,
            summary: nil,
            citations: reindex(citations)
        )
    }

    // MARK: - SearXNG

    private func searchSearXNG(_ request: WebSearchRequest) async throws -> WebSearchResponse {
        let rawBase = normalizedEndpoint(request.baseURL, fallback: "http://127.0.0.1:8080")
        let searchBase = rawBase.hasSuffix("/search") ? rawBase : "\(rawBase)/search"

        guard var components = URLComponents(string: searchBase) else {
            throw ScreenMindError.webSearchFailed("无效的 SearXNG 服务地址：\(rawBase)")
        }
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "q", value: request.query))
        items.append(URLQueryItem(name: "format", value: "json"))
        components.queryItems = items

        guard let url = components.url else {
            throw ScreenMindError.webSearchFailed("无法构造 SearXNG 请求 URL。")
        }

        var httpRequest = URLRequest(url: url, timeoutInterval: request.timeoutSeconds)
        httpRequest.httpMethod = "GET"
        httpRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        if let optionalKey = resolveOptionalAPIKey(for: request) {
            httpRequest.setValue("Bearer \(optionalKey)", forHTTPHeaderField: "Authorization")
        }

        let data = try await executeHTTP(httpRequest)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScreenMindError.webSearchFailed("SearXNG 返回了无法解析的 JSON 响应。")
        }

        let rawResults = (json["results"] as? [[String: Any]]) ?? []
        let citations = rawResults.prefix(request.maxResults).enumerated().compactMap { offset, item -> SearchCitation? in
            guard let itemURL = item["url"] as? String, !itemURL.isEmpty else { return nil }
            let title = (item["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? titleFromURL(itemURL)
            let snippet = (item["content"] as? String) ?? (item["snippet"] as? String) ?? ""
            return SearchCitation(
                index: offset + 1,
                title: title,
                url: itemURL,
                snippet: snippet.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        return WebSearchResponse(
            query: request.query,
            backend: .searxng,
            summary: nil,
            citations: reindex(citations)
        )
    }

    // MARK: - Perplexity Sonar

    private func searchPerplexitySonar(_ request: WebSearchRequest) async throws -> WebSearchResponse {
        let apiKey = try requireAPIKey(for: request)
        let endpoint = normalizedEndpoint(request.baseURL, fallback: "https://api.perplexity.ai/chat/completions")
        let url = try makeSearchURL(endpoint)

        var httpRequest = URLRequest(url: url, timeoutInterval: request.timeoutSeconds)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        httpRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        httpRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let payload: [String: Any] = [
            "model": "sonar",
            "messages": [
                ["role": "user", "content": request.query]
            ]
        ]
        httpRequest.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data = try await executeHTTP(httpRequest)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScreenMindError.webSearchFailed("Perplexity Sonar 返回了无法解析的 JSON 响应。")
        }

        var summary: String?
        if let choices = json["choices"] as? [[String: Any]],
           let first = choices.first,
           let message = first["message"] as? [String: Any],
           let content = message["content"] as? String {
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                summary = trimmed
            }
        }

        var citations: [SearchCitation] = []
        if let richResults = json["search_results"] as? [[String: Any]], !richResults.isEmpty {
            citations = richResults.prefix(request.maxResults).enumerated().compactMap { offset, item in
                guard let itemURL = item["url"] as? String, !itemURL.isEmpty else { return nil }
                let title = (item["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? titleFromURL(itemURL)
                let snippet = (item["snippet"] as? String) ?? ""
                return SearchCitation(index: offset + 1, title: title, url: itemURL, snippet: snippet)
            }
        } else if let rawCitationURLs = json["citations"] as? [String] {
            citations = rawCitationURLs.prefix(request.maxResults).enumerated().compactMap { offset, itemURL in
                let trimmed = itemURL.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                return SearchCitation(
                    index: offset + 1,
                    title: titleFromURL(trimmed),
                    url: trimmed,
                    snippet: ""
                )
            }
        }

        return WebSearchResponse(
            query: request.query,
            backend: .perplexitySonar,
            summary: summary,
            citations: reindex(citations)
        )
    }

    // MARK: - MCP Search

    private func searchViaMCP(_ request: WebSearchRequest) async throws -> WebSearchResponse {
        guard let handler = mcpSearchHandler else {
            throw ScreenMindError.webSearchFailed("未配置或未启用支持联网检索的 MCP 工具服务。")
        }
        do {
            let rawCitations = try await handler(request.query, request.maxResults)
            let normalized = reindex(Array(rawCitations.prefix(request.maxResults)))
            return WebSearchResponse(
                query: request.query,
                backend: .mcpSearch,
                summary: nil,
                citations: normalized
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ScreenMindError {
            throw error
        } catch {
            throw ScreenMindError.webSearchFailed(error.localizedDescription)
        }
    }

    // MARK: - Shared Helpers

    private func resolveOptionalAPIKey(for request: WebSearchRequest) -> String? {
        if let direct = request.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !direct.isEmpty {
            return direct
        }
        for backendID in [request.backend.rawValue, request.backend.displayName] {
            if let stored = try? keychain.read(for: .searchAPIKey(backendID: backendID)) {
                let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
        }
        return nil
    }

    private func requireAPIKey(for request: WebSearchRequest) throws -> String {
        guard let key = resolveOptionalAPIKey(for: request) else {
            throw ScreenMindError.webSearchFailed(
                "未配置 \(request.backend.displayName) 的 API Key，请前往「偏好设置 → 搜索与联网」保存至钥匙串。"
            )
        }
        return key
    }

    private func normalizedEndpoint(_ override: String?, fallback: String) -> String {
        let trimmed = override?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let effective = trimmed.isEmpty ? fallback : trimmed
        return effective.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
    }

    private func makeSearchURL(_ string: String) throws -> URL {
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw ScreenMindError.webSearchFailed("无效的搜索服务 URL：\(string)")
        }
        return url
    }

    private func executeHTTP(_ request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw ScreenMindError.webSearchFailed("搜索服务返回了非 HTTP 响应。")
            }
            guard (200..<300).contains(http.statusCode) else {
                let detail = ProviderHelpers.extractErrorMessage(from: data, statusCode: http.statusCode)
                throw ScreenMindError.webSearchFailed(detail)
            }
            return data
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ScreenMindError {
            throw error
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            throw ScreenMindError.webSearchFailed(error.localizedDescription)
        }
    }

    private func reindex(_ citations: [SearchCitation]) -> [SearchCitation] {
        citations.enumerated().map { offset, item in
            SearchCitation(
                index: offset + 1,
                title: item.title,
                url: item.url,
                snippet: item.snippet
            )
        }
    }

    private func titleFromURL(_ rawURL: String) -> String {
        if let url = URL(string: rawURL), let host = url.host, !host.isEmpty {
            return host
        }
        return rawURL
    }
}
