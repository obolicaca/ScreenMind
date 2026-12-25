import Foundation
import ScreenMindCore

// MARK: - Three-State Extraction Contract & Result Models

public enum SearchExtractionStatus: String, Codable, Equatable, Sendable {
    case ok
    case empty
    case blocked
}

public struct RawSearchResultItem: Equatable, Codable, Sendable {
    public let title: String
    public let url: String
    public let snippet: String?

    public init(title: String, url: String, snippet: String? = nil) {
        self.title = title
        self.url = url
        self.snippet = snippet
    }
}

public struct RawSearchExtractionResult: Equatable, Sendable {
    public let status: SearchExtractionStatus
    public let results: [RawSearchResultItem]
    public let finalURL: URL

    public init(status: SearchExtractionStatus, results: [RawSearchResultItem], finalURL: URL) {
        self.status = status
        self.results = results
        self.finalURL = finalURL
    }
}

public struct BuiltInSearchResultItem: Equatable, Sendable {
    public let title: String
    public let url: String
    public let snippet: String

    public init(title: String, url: String, snippet: String) {
        self.title = title
        self.url = url
        self.snippet = snippet
    }
}

public struct SearchEngineAttempt: Equatable, Sendable {
    public let engineID: String
    public let engineName: String
    public let outcome: String
    public let resultCount: Int
    public let durationMs: Int
    public let detail: String?

    public init(
        engineID: String,
        engineName: String,
        outcome: String,
        resultCount: Int = 0,
        durationMs: Int = 0,
        detail: String? = nil
    ) {
        self.engineID = engineID
        self.engineName = engineName
        self.outcome = outcome
        self.resultCount = resultCount
        self.durationMs = durationMs
        self.detail = detail
    }
}

public struct BuiltInWebSearchOutcome: Equatable, Sendable {
    public let query: String
    public let winningEngineID: String?
    public let winningEngineName: String?
    public let results: [BuiltInSearchResultItem]
    public let attempts: [SearchEngineAttempt]

    public init(
        query: String,
        winningEngineID: String?,
        winningEngineName: String?,
        results: [BuiltInSearchResultItem],
        attempts: [SearchEngineAttempt]
    ) {
        self.query = query
        self.winningEngineID = winningEngineID
        self.winningEngineName = winningEngineName
        self.results = results
        self.attempts = attempts
    }

    public var citations: [SearchCitation] {
        results.enumerated().map { offset, item in
            SearchCitation(
                index: offset + 1,
                title: item.title,
                url: item.url,
                snippet: item.snippet
            )
        }
    }

    /// Formats results as concise Markdown for LLM tool consumption, including fallback attempt summary.
    public func formattedToolOutput(language: AppLanguage = .zhHans) -> String {
        if !results.isEmpty {
            var lines: [String] = []
            if let engine = winningEngineName {
                lines.append(L10n.text(
                    "搜索引擎：\(engine)（共 \(results.count) 条结果）",
                    "Search engine: \(engine) (\(results.count) results)",
                    language: language
                ))
            }
            for (idx, item) in results.enumerated() {
                lines.append("\(idx + 1). **\(item.title)**")
                lines.append("   \(item.url)")
                if !item.snippet.isEmpty {
                    lines.append("   \(item.snippet)")
                }
            }
            let failedAttempts = attempts.filter { $0.engineID != winningEngineID }
            if !failedAttempts.isEmpty {
                let summary = failedAttempts.map { "\($0.engineName): \($0.outcome)" }.joined(separator: "; ")
                lines.append("")
                lines.append(L10n.text("（此前跳过/回退：\(summary)）", "(Prior fallbacks: \(summary))", language: language))
            }
            return lines.joined(separator: "\n")
        }

        let attemptSummary = attempts.map { att in
            let extra = att.detail.map { " (\($0))" } ?? ""
            return "- \(att.engineName) [\(att.engineID)]: \(att.outcome)\(extra)"
        }.joined(separator: "\n")

        return L10n.text(
            "本次联网检索未能从任何已启用引擎获取到有效结果（不代表互联网上不存在相关页面）。各引擎尝试情况：\n\(attemptSummary)",
            "Web search returned no usable results from any enabled engine (this does not prove the information does not exist online). Attempts:\n\(attemptSummary)",
            language: language
        )
    }
}

/// Testing & execution seam for loading a search URL and running a DOM extraction script.
public protocol SearchPageExecuting: Sendable {
    func executeSearch(
        url: URL,
        query: String,
        extractScript: String,
        navigationTimeout: TimeInterval,
        hydrationTimeout: TimeInterval,
        extractTimeout: TimeInterval
    ) async throws -> RawSearchExtractionResult
}

// MARK: - Built-In 9 Engine DOM Extraction Scripts (Cebian-aligned)

public enum BuiltInSearchScripts: Sendable {
    /// Default skeleton pre-filled when the user creates a custom engine with JS extraction.
    public static let customTemplateSkeleton = """
    function extract({ document, query }) {
      const links = Array.from(document.querySelectorAll('a[href^="http"]'));
      const results = [];
      for (const a of links) {
        const title = (a.textContent || '').trim();
        if (title.length < 4) continue;
        results.push({ title, url: a.href, snippet: '' });
        if (results.length >= 10) break;
      }
      return { status: results.length ? 'ok' : 'empty', results };
    }
    """

    public static func defaultScript(for engineID: String) -> String {
        switch engineID {
        case "bing": return bing
        case "brave": return brave
        case "google": return google
        case "duckduckgo": return duckduckgo
        case "baidu": return baidu
        case "so360": return so360
        case "wechat": return wechat
        case "zhihu": return zhihu
        case "toutiao": return toutiao
        default: return genericFallback
        }
    }

    public static let bing = """
    function extract({ document, query }) {
      if (document.querySelector('.b_no')) {
        return { status: 'ok', results: [] };
      }
      const container = document.querySelector('#b_results');
      if (!container) return { status: 'empty', results: [] };
      const items = Array.from(container.querySelectorAll('li.b_algo'));
      const results = [];
      for (const item of items) {
        const a = item.querySelector('h2 a');
        if (!a || !a.href) continue;
        const title = (a.textContent || '').trim();
        const snipEl = item.querySelector('.b_caption p, .b_lineclamp2, .b_algoSlug');
        const snippet = snipEl ? (snipEl.textContent || '').trim() : '';
        if (title) results.push({ title, url: a.href, snippet });
      }
      return { status: 'ok', results };
    }
    """

    public static let brave = """
    function extract({ document, query }) {
      const href = String(window.location && window.location.href || '');
      if (/captcha|challenge|verify/i.test(href) || document.querySelector('#captcha-form, .challenge-form')) {
        return { status: 'blocked', results: [] };
      }
      const container = document.querySelector('#results, main');
      if (!container) return { status: 'empty', results: [] };
      const items = Array.from(container.querySelectorAll('.snippet[data-type="web"], .snippet, [data-pos]'));
      if (!items.length) return { status: 'empty', results: [] };
      const results = [];
      for (const item of items) {
        const a = item.querySelector('a[href^="http"]');
        if (!a || !a.href) continue;
        const titleEl = item.querySelector('.title, .heading-serpresult, h2, h3') || a;
        const title = (titleEl.textContent || '').trim();
        const snipEl = item.querySelector('.snippet-description, .snippet-content, .content');
        const snippet = snipEl ? (snipEl.textContent || '').trim() : '';
        if (title) results.push({ title, url: a.href, snippet });
      }
      return { status: 'ok', results };
    }
    """

    public static let google = """
    function extract({ document, query }) {
      const href = String(window.location && window.location.href || '');
      if (href.includes('consent.google.com') || href.includes('/sorry/') || document.querySelector('#captcha-form')) {
        return { status: 'blocked', results: [] };
      }
      const container = document.querySelector('#rso, #search');
      if (!container) return { status: 'empty', results: [] };
      const headings = Array.from(container.querySelectorAll('a h3'));
      const results = [];
      for (const h3 of headings) {
        const a = h3.closest('a');
        if (!a || !a.href || !/^https?:\\/\\//i.test(a.href)) continue;
        const title = (h3.textContent || '').trim();
        const card = a.closest('div.g, div.MjjYud, div[data-hveid]') || a.parentElement;
        const snipEl = card ? card.querySelector('div[data-sncf], div[style*="-webkit-line-clamp"], .VwiC3b') : null;
        const snippet = snipEl ? (snipEl.textContent || '').trim() : '';
        if (title) results.push({ title, url: a.href, snippet });
      }
      return { status: 'ok', results };
    }
    """

    public static let duckduckgo = """
    function extract({ document, query }) {
      const href = String(window.location && window.location.href || '');
      if (href.includes('/challenge') || document.querySelector('.anomaly-modal__title')) {
        return { status: 'blocked', results: [] };
      }
      const container = document.querySelector('.results, #links');
      if (!container) return { status: 'empty', results: [] };
      const items = Array.from(container.querySelectorAll('.result'));
      const results = [];
      for (const item of items) {
        const a = item.querySelector('a.result__a');
        if (!a || !a.getAttribute('href')) continue;
        const title = (a.textContent || '').trim();
        const snipEl = item.querySelector('.result__snippet');
        const snippet = snipEl ? (snipEl.textContent || '').trim() : '';
        if (title) results.push({ title, url: a.href || a.getAttribute('href'), snippet });
      }
      return { status: 'ok', results };
    }
    """

    public static let baidu = """
    function extract({ document, query }) {
      const href = String(window.location && window.location.href || '');
      if (href.includes('wappass.') || href.includes('captcha') || document.querySelector('#seccodeImage, #captcha')) {
        return { status: 'blocked', results: [] };
      }
      const container = document.querySelector('#content_left');
      if (!container) return { status: 'empty', results: [] };
      const items = Array.from(container.querySelectorAll('.result, .result-op'));
      const results = [];
      for (const item of items) {
        const a = item.querySelector('h3 a');
        if (!a) continue;
        const title = (a.textContent || '').trim();
        const mu = item.getAttribute('mu');
        const url = (mu && /^https?:\\/\\//i.test(mu)) ? mu : (a.href || '');
        const snipEl = item.querySelector('[class*="content-right"], .c-abstract, .c-span-last');
        const snippet = snipEl ? (snipEl.textContent || '').trim() : '';
        if (title && url) results.push({ title, url, snippet });
      }
      return { status: 'ok', results };
    }
    """

    public static let so360 = """
    function extract({ document, query }) {
      const href = String(window.location && window.location.href || '');
      if (/captcha|verify|wappass/i.test(href) || document.querySelector('#seccodeImage, #captcha, form[action*="captcha"]')) {
        return { status: 'blocked', results: [] };
      }
      const container = document.querySelector('#main, ul.result');
      if (!container) return { status: 'empty', results: [] };
      const items = Array.from(container.querySelectorAll('li.res-list'));
      const results = [];
      for (const item of items) {
        const a = item.querySelector('h3 a');
        if (!a) continue;
        const title = (a.textContent || '').trim();
        const url = a.getAttribute('data-mdurl') || a.href || '';
        const snipEl = item.querySelector('.res-desc, p.res-desc, .res-rich');
        const snippet = snipEl ? (snipEl.textContent || '').trim() : '';
        if (title && url) results.push({ title, url, snippet });
      }
      return { status: 'ok', results };
    }
    """

    public static let wechat = """
    function extract({ document, query }) {
      const href = String(window.location && window.location.href || '');
      if (/captcha|verify|antispider|wappass/i.test(href) || document.querySelector('#seccodeImage, #captcha, form[action*="captcha"]')) {
        return { status: 'blocked', results: [] };
      }
      const container = document.querySelector('ul.news-list, .news-box');
      if (!container) return { status: 'empty', results: [] };
      const items = Array.from(container.querySelectorAll('li'));
      const results = [];
      for (const item of items) {
        const a = item.querySelector('h3 a');
        if (!a || !a.href) continue;
        const title = (a.textContent || '').trim();
        const snipEl = item.querySelector('p.txt-info');
        const snippet = snipEl ? (snipEl.textContent || '').trim() : '';
        if (title) results.push({ title, url: a.href, snippet });
      }
      return { status: 'ok', results };
    }
    """

    public static let zhihu = """
    function extract({ document, query }) {
      const href = String(window.location && window.location.href || '');
      if (/captcha|verify|signin|unhuman/i.test(href) || document.querySelector('#seccodeImage, #captcha, form[action*="captcha"]')) {
        return { status: 'blocked', results: [] };
      }
      const items = Array.from(document.querySelectorAll('.SearchResult-Card, .List-item'));
      if (!items.length) return { status: 'empty', results: [] };
      const results = [];
      for (const item of items) {
        const a = item.querySelector('h2 a, .ContentItem-title a');
        if (!a || !a.href) continue;
        const title = (a.textContent || '').trim();
        const snipEl = item.querySelector('.RichContent-inner, .SearchItem-meta');
        const snippet = snipEl ? (snipEl.textContent || '').trim() : '';
        if (title) results.push({ title, url: a.href, snippet });
      }
      return { status: 'ok', results };
    }
    """

    public static let toutiao = """
    function extract({ document, query }) {
      const href = String(window.location && window.location.href || '');
      if (/captcha|verify|wappass/i.test(href) || document.querySelector('#seccodeImage, #captcha, form[action*="captcha"]')) {
        return { status: 'blocked', results: [] };
      }
      const items = Array.from(document.querySelectorAll('[data-log-extra], .result-content, .cs-view-block'));
      if (!items.length) return { status: 'empty', results: [] };
      const results = [];
      for (const item of items) {
        const a = item.querySelector('a[href^="http"]');
        if (!a || !a.href) continue;
        const title = (a.textContent || '').trim();
        if (title.length < 4) continue;
        const snipEl = item.querySelector('p, .text-darker');
        const snippet = snipEl ? (snipEl.textContent || '').trim() : '';
        results.push({ title, url: a.href, snippet });
      }
      return { status: 'ok', results };
    }
    """

    public static let genericFallback = """
    function extract({ document, query }) {
      const links = Array.from(document.querySelectorAll('main a[href^="http"], article a[href^="http"], a[href^="http"]'));
      const results = [];
      for (const a of links) {
        const title = (a.textContent || '').trim();
        if (title.length < 4) continue;
        results.push({ title, url: a.href, snippet: '' });
        if (results.length >= 12) break;
      }
      return { status: results.length ? 'ok' : 'empty', results };
    }
    """
}

// MARK: - URL Unwrapping & Normalization

public enum BuiltInSearchNormalizer: Sendable {
    public static func unwrapURL(_ rawURL: String, engineID: String, pageURL: URL) -> String? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let resolved: URL?
        if trimmed.hasPrefix("//"), let scheme = pageURL.scheme {
            resolved = URL(string: "\(scheme):\(trimmed)")
        } else {
            resolved = URL(string: trimmed, relativeTo: pageURL)?.absoluteURL
        }
        guard let url = resolved else { return nil }

        // 1. Bing ck/a redirect: ?u=a1<base64url>
        if engineID == "bing" || (url.host?.lowercased().hasSuffix("bing.com") == true && url.path.hasPrefix("/ck/a")) {
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let uParam = comps.queryItems?.first(where: { $0.name == "u" })?.value,
               uParam.hasPrefix("a1") {
                let encoded = String(uParam.dropFirst(2))
                if let decoded = decodeBase64URL(encoded),
                   let target = URL(string: decoded),
                   isAllowedHTTP(target) {
                    return target.absoluteString
                }
            }
        }

        // 2. DuckDuckGo redirect: ?uddg=<percent-encoded>
        if engineID == "duckduckgo" || (url.host?.lowercased().contains("duckduckgo.com") == true) {
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let uddg = comps.queryItems?.first(where: { $0.name == "uddg" })?.value,
               let target = URL(string: uddg),
               isAllowedHTTP(target) {
                return target.absoluteString
            }
        }

        guard isAllowedHTTP(url) else { return nil }
        return url.absoluteString
    }

    public static func normalize(
        rawResults: [RawSearchResultItem],
        pageURL: URL,
        engineID: String,
        maxResults: Int = 10
    ) -> [BuiltInSearchResultItem] {
        let limit = min(max(1, maxResults), 20)
        var seenURLs: Set<String> = []
        var normalized: [BuiltInSearchResultItem] = []

        for item in rawResults {
            guard let cleanURL = unwrapURL(item.url, engineID: engineID, pageURL: pageURL) else {
                continue
            }
            guard !seenURLs.contains(cleanURL) else { continue }
            let cleanTitle = collapseSingleLine(item.title, maxLength: 200)
            guard !cleanTitle.isEmpty else { continue }
            let cleanSnippet = collapseSingleLine(item.snippet ?? "", maxLength: 300)

            seenURLs.insert(cleanURL)
            normalized.append(BuiltInSearchResultItem(title: cleanTitle, url: cleanURL, snippet: cleanSnippet))
            if normalized.count >= limit { break }
        }
        return normalized
    }

    private static func isAllowedHTTP(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return (scheme == "http" || scheme == "https") && !(url.host ?? "").isEmpty
    }

    private static func collapseSingleLine(_ text: String, maxLength: Int) -> String {
        let collapsed = text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard collapsed.count > maxLength else { return collapsed }
        return String(collapsed.prefix(maxLength))
    }

    private static func decodeBase64URL(_ input: String) -> String? {
        var base64 = input
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: base64) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

// MARK: - Engine Routing & Chinese Intent Promotion

public struct ResolvedSearchEngine: Equatable, Sendable {
    public let id: String
    public let name: String
    public let url: URL
    public let extractScript: String
    public let whenHint: String

    public init(id: String, name: String, url: URL, extractScript: String, whenHint: String) {
        self.id = id
        self.name = name
        self.url = url
        self.extractScript = extractScript
        self.whenHint = whenHint
    }
}

public enum BuiltInSearchRouter: Sendable {
    public static func containsChinese(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
        }
    }

    public static func buildURL(template: String, query: String, preferCNBing: Bool) -> URL? {
        var effectiveTemplate = template.trimmingCharacters(in: .whitespacesAndNewlines)
        if preferCNBing && effectiveTemplate.contains("https://www.bing.com/") {
            effectiveTemplate = effectiveTemplate.replacingOccurrences(of: "https://www.bing.com/", with: "https://cn.bing.com/")
        }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#/")
        let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? query
        let filled = effectiveTemplate.replacingOccurrences(of: "{query}", with: encoded)
        guard let url = URL(string: filled),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              !(url.host ?? "").isEmpty else {
            return nil
        }
        return url
    }

    public static func resolveAttemptOrder(
        query: String,
        preferredEngineID: String? = nil,
        generalEngines: [WebSearchEngineItem],
        verticalEngines: [WebSearchEngineItem],
        enableChineseRouting: Bool = true
    ) -> [ResolvedSearchEngine] {
        let isChinese = containsChinese(query)
        let lowerQuery = query.lowercased()
        let enabledGeneral = generalEngines.filter(\.isEnabled)
        var orderedItems = enabledGeneral.filter { !$0.isVertical }
        var enabledVerticals: [String: WebSearchEngineItem] = [:]
        for item in verticalEngines where item.isEnabled {
            enabledVerticals[item.id] = item
        }
        // Unified list overrides legacy verticalSearchEngines when present inside generalEngines
        for item in generalEngines where item.isVertical {
            if item.isEnabled {
                enabledVerticals[item.id] = item
            } else {
                enabledVerticals.removeValue(forKey: item.id)
            }
        }

        if enableChineseRouting {
            let hasBaseChinese = orderedItems.contains { $0.id == "baidu" || $0.id == "bing" }
            if hasBaseChinese {
                var promoted: [WebSearchEngineItem] = []
                if let wechat = enabledVerticals["wechat"],
                   (query.contains("微信") || query.contains("公众号") || lowerQuery.contains("weixin.sogou.com") || lowerQuery.contains("mp.weixin.qq.com")) {
                    promoted.append(wechat)
                }
                if let zhihu = enabledVerticals["zhihu"],
                   (query.contains("知乎") || lowerQuery.contains("zhihu.com")) {
                    promoted.append(zhihu)
                }
                if let toutiao = enabledVerticals["toutiao"],
                   (query.contains("今日头条") || lowerQuery.contains("toutiao.com")) {
                    promoted.append(toutiao)
                }
                if !promoted.isEmpty {
                    orderedItems.insert(contentsOf: promoted, at: 0)
                }
                if isChinese, let so360 = enabledVerticals["so360"] {
                    if let baiduOrBingIdx = orderedItems.lastIndex(where: { $0.id == "baidu" || $0.id == "bing" }) {
                        orderedItems.insert(so360, at: baiduOrBingIdx + 1)
                    } else {
                        orderedItems.append(so360)
                    }
                }
            }
        }

        if let preferred = preferredEngineID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !preferred.isEmpty {
            if let existingIdx = orderedItems.firstIndex(where: { $0.id.lowercased() == preferred }) {
                let item = orderedItems.remove(at: existingIdx)
                orderedItems.insert(item, at: 0)
            } else if let vertical = enabledVerticals[preferred] {
                orderedItems.insert(vertical, at: 0)
            }
        }

        var seenIDs: Set<String> = []
        var resolved: [ResolvedSearchEngine] = []
        for item in orderedItems {
            guard !seenIDs.contains(item.id) else { continue }
            guard let url = buildURL(template: item.urlTemplate, query: query, preferCNBing: isChinese) else { continue }
            let customScript = item.extractScript.trimmingCharacters(in: .whitespacesAndNewlines)
            let script = customScript.isEmpty ? BuiltInSearchScripts.defaultScript(for: item.id) : customScript
            seenIDs.insert(item.id)
            resolved.append(
                ResolvedSearchEngine(
                    id: item.id,
                    name: item.name,
                    url: url,
                    extractScript: script,
                    whenHint: item.whenHint
                )
            )
        }
        return resolved
    }

    public static func describeEnabledEngines(
        generalEngines: [WebSearchEngineItem],
        verticalEngines: [WebSearchEngineItem],
        enableChineseRouting: Bool
    ) -> String {
        let enabledGeneral = generalEngines.filter(\.isEnabled)
        let enabledVertical = enableChineseRouting ? verticalEngines.filter(\.isEnabled) : []
        let all = enabledGeneral + enabledVertical
        guard !all.isEmpty else { return "none" }
        return all.map { item in
            let hint = item.whenHint.trimmingCharacters(in: .whitespacesAndNewlines)
            return hint.isEmpty ? "\(item.id) (\(item.name))" : "\(item.id) (\(item.name); \(hint))"
        }.joined(separator: ", ")
    }
}
