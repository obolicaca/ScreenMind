import Foundation
import ScreenMindCore
import WebKit

/// Native macOS offscreen singleton `WKWebView` executor for zero-API-key DOM search extraction.
/// Uses `WKWebsiteDataStore.nonPersistent()` (incognito), blocks images/media/fonts via `WKContentRuleList`,
/// and runs user/built-in `extract({ document, query })` inside `WKContentWorld.defaultClient` to bypass page CSP.
@MainActor
public final class WKWebViewSearchExecutor: NSObject, SearchPageExecuting, WKNavigationDelegate {
    private var webView: WKWebView?
    private var compiledBlockRuleList: WKContentRuleList?
    private var navigationContinuation: CheckedContinuation<URL, Error>?
    private var navigationTimeoutTask: Task<Void, Never>?
    private var navigationGeneration: UInt64 = 0

    private static let safariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15"

    private static let blockHeavyResourcesRulesJSON = """
    [
      {
        "trigger": { "url-filter": ".*", "resource-type": ["image", "media", "font"] },
        "action": { "type": "block" }
      }
    ]
    """

    public override init() {
        super.init()
    }

    public func executeSearch(
        url: URL,
        query: String,
        extractScript: String,
        navigationTimeout: TimeInterval = 15,
        hydrationTimeout: TimeInterval = 5,
        extractTimeout: TimeInterval = 10
    ) async throws -> RawSearchExtractionResult {
        try Task.checkCancellation()
        let wv = await ensureWebView()
        defer {
            wv.stopLoading()
        }

        // 1. Navigate with timeout
        let finalURL = try await load(url: url, in: wv, timeout: navigationTimeout)
        try Task.checkCancellation()

        // 2. Run extract({ document, query }) with 500ms hydration polling up to hydrationTimeout
        let deadline = Date().addingTimeInterval(max(0.5, hydrationTimeout))
        var lastResult = RawSearchExtractionResult(status: .empty, results: [], finalURL: finalURL)

        while true {
            try Task.checkCancellation()
            let currentURL = wv.url ?? finalURL
            let extraction = try await evaluateExtract(
                script: extractScript,
                query: query,
                in: wv,
                fallbackURL: currentURL,
                timeout: extractTimeout
            )
            lastResult = extraction

            switch extraction.status {
            case .ok, .blocked:
                return extraction
            case .empty:
                if Date() >= deadline {
                    return lastResult
                }
                try await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }

    // MARK: - WebView Lifecycle

    private func ensureWebView() async -> WKWebView {
        if let existing = webView {
            return existing
        }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.suppressesIncrementalRendering = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        if compiledBlockRuleList == nil {
            compiledBlockRuleList = await compileBlockRuleList()
        }
        if let ruleList = compiledBlockRuleList {
            config.userContentController.add(ruleList)
        }

        let created = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 900), configuration: config)
        created.customUserAgent = Self.safariUserAgent
        created.navigationDelegate = self
        self.webView = created
        return created
    }

    private func recycleWebView() {
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView = nil
    }

    private func compileBlockRuleList() async -> WKContentRuleList? {
        await withCheckedContinuation { continuation in
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "com.screenmind.search.block-heavy-media.v1",
                encodedContentRuleList: Self.blockHeavyResourcesRulesJSON
            ) { ruleList, _ in
                continuation.resume(returning: ruleList)
            }
        }
    }

    // MARK: - Navigation & Timeout

    private func load(url: URL, in wv: WKWebView, timeout: TimeInterval) async throws -> URL {
        finishNavigation(with: .failure(CancellationError()))
        navigationGeneration &+= 1
        let gen = navigationGeneration
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                self.navigationContinuation = continuation
                self.navigationTimeoutTask?.cancel()
                self.navigationTimeoutTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(max(1.0, timeout) * 1_000_000_000))
                    guard !Task.isCancelled,
                          let self,
                          self.navigationGeneration == gen,
                          self.navigationContinuation != nil else { return }
                    wv.stopLoading()
                    self.finishNavigation(with: .failure(ScreenMindError.webSearchFailed("页面加载超时（\(Int(timeout))s）")))
                }
                wv.load(request)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, self.navigationGeneration == gen else { return }
                self.webView?.stopLoading()
                self.finishNavigation(with: .failure(CancellationError()))
            }
        }
    }

    private func finishNavigation(with result: Result<URL, Error>) {
        navigationTimeoutTask?.cancel()
        navigationTimeoutTask = nil
        guard let cont = navigationContinuation else { return }
        navigationContinuation = nil
        cont.resume(with: result)
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let url = webView.url {
            finishNavigation(with: .success(url))
        } else {
            finishNavigation(with: .failure(ScreenMindError.webSearchFailed("页面加载完成但 URL 为空")))
        }
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        finishNavigation(with: .failure(ScreenMindError.webSearchFailed(error.localizedDescription)))
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        finishNavigation(with: .failure(ScreenMindError.webSearchFailed(error.localizedDescription)))
    }

    // MARK: - JS Extraction in defaultClient World (CSP-safe)

    private func evaluateExtract(
        script: String,
        query: String,
        in wv: WKWebView,
        fallbackURL: URL,
        timeout: TimeInterval
    ) async throws -> RawSearchExtractionResult {
        let wrapper = """
        \(script)
        if (typeof extract !== 'function') {
          return JSON.stringify({ status: 'empty', results: [] });
        }
        const raw = await Promise.resolve(extract({ document, query }));
        return JSON.stringify(raw || { status: 'empty', results: [] });
        """

        let jsonString: String = try await withCheckedThrowingContinuation { continuation in
            var resumed = false
            let finish: @MainActor (Result<String, Error>) -> Void = { result in
                guard !resumed else { return }
                resumed = true
                continuation.resume(with: result)
            }

            let evalTask = Task { @MainActor in
                do {
                    let result = try await wv.callAsyncJavaScript(
                        wrapper,
                        arguments: ["query": query],
                        in: nil,
                        contentWorld: .defaultClient
                    )
                    let str = (result as? String) ?? "{\"status\":\"empty\",\"results\":[]}"
                    finish(.success(str))
                } catch {
                    finish(.failure(error))
                }
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(max(1.0, timeout) * 1_000_000_000))
                guard !resumed else { return }
                evalTask.cancel()
                self?.recycleWebView()
                finish(.failure(ScreenMindError.webSearchFailed("提取脚本执行超时（\(Int(timeout))s）")))
            }
        }

        return Self.parseExtractionJSON(jsonString, finalURL: wv.url ?? fallbackURL)
    }

    private static func parseExtractionJSON(_ jsonString: String, finalURL: URL) -> RawSearchExtractionResult {
        guard let data = jsonString.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return RawSearchExtractionResult(status: .empty, results: [], finalURL: finalURL)
        }
        let statusRaw = (obj["status"] as? String)?.lowercased() ?? "empty"
        let status = SearchExtractionStatus(rawValue: statusRaw) ?? .empty
        let rawList = (obj["results"] as? [[String: Any]]) ?? []
        let items = rawList.compactMap { entry -> RawSearchResultItem? in
            guard let title = entry["title"] as? String,
                  let url = entry["url"] as? String else {
                return nil
            }
            let snippet = entry["snippet"] as? String
            return RawSearchResultItem(title: title, url: url, snippet: snippet)
        }
        return RawSearchExtractionResult(status: status, results: items, finalURL: finalURL)
    }
}
