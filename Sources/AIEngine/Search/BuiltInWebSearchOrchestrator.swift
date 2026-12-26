import Foundation
import ScreenMindCore

/// Serialized multi-engine fallback orchestrator for zero-API-key built-in web search.
/// Enforces per-engine & total call time budgets, three-state (`ok`/`empty`/`blocked`) fallback,
/// and result normalization.
public actor BuiltInWebSearchOrchestrator {
    private let executor: any SearchPageExecuting
    private let perEngineTimeout: TimeInterval
    private let totalTimeout: TimeInterval
    private let navigationTimeout: TimeInterval
    private let hydrationTimeout: TimeInterval
    private let extractTimeout: TimeInterval

    public init(
        executor: any SearchPageExecuting,
        perEngineTimeout: TimeInterval = 25,
        totalTimeout: TimeInterval = 45,
        navigationTimeout: TimeInterval = 15,
        hydrationTimeout: TimeInterval = 5,
        extractTimeout: TimeInterval = 10
    ) {
        self.executor = executor
        self.perEngineTimeout = perEngineTimeout
        self.totalTimeout = totalTimeout
        self.navigationTimeout = navigationTimeout
        self.hydrationTimeout = hydrationTimeout
        self.extractTimeout = extractTimeout
    }

    public func search(
        query: String,
        preferredEngineID: String? = nil,
        maxResults: Int = 10,
        generalEngines: [WebSearchEngineItem] = WebSearchEngineItem.defaultGeneralEngines,
        verticalEngines: [WebSearchEngineItem] = WebSearchEngineItem.defaultVerticalEngines,
        enableChineseRouting: Bool = true
    ) async throws -> BuiltInWebSearchOutcome {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else {
            throw ScreenMindError.webSearchFailed("搜索关键词不能为空。")
        }

        let engines = BuiltInSearchRouter.resolveAttemptOrder(
            query: trimmedQuery,
            preferredEngineID: preferredEngineID,
            generalEngines: generalEngines,
            verticalEngines: verticalEngines,
            enableChineseRouting: enableChineseRouting
        )
        guard !engines.isEmpty else {
            throw ScreenMindError.webSearchFailed("未启用任何内置搜索引擎，请前往「偏好设置 → 搜索与联网」开启至少一个引擎。")
        }

        let overallDeadline = Date().addingTimeInterval(max(2.0, totalTimeout))
        var attempts: [SearchEngineAttempt] = []

        for engine in engines {
            try Task.checkCancellation()
            let remainingTotal = overallDeadline.timeIntervalSinceNow
            if remainingTotal <= 0.5 {
                attempts.append(SearchEngineAttempt(
                    engineID: engine.id,
                    engineName: engine.name,
                    outcome: "timeout",
                    detail: "总超时预算已用尽"
                ))
                break
            }

            let engineBudget = min(perEngineTimeout, remainingTotal)
            let startedAt = Date()
            do {
                let raw = try await runWithTimeout(seconds: engineBudget) {
                    try await self.executor.executeSearch(
                        url: engine.url,
                        query: trimmedQuery,
                        extractScript: engine.extractScript,
                        navigationTimeout: min(self.navigationTimeout, engineBudget),
                        hydrationTimeout: min(self.hydrationTimeout, max(0.5, engineBudget * 0.4)),
                        extractTimeout: min(self.extractTimeout, engineBudget)
                    )
                }
                let elapsedMs = max(1, Int(Date().timeIntervalSince(startedAt) * 1000))

                switch raw.status {
                case .blocked:
                    attempts.append(SearchEngineAttempt(
                        engineID: engine.id,
                        engineName: engine.name,
                        outcome: "blocked",
                        durationMs: elapsedMs,
                        detail: "触发反爬或验证码拦截"
                    ))
                case .empty:
                    attempts.append(SearchEngineAttempt(
                        engineID: engine.id,
                        engineName: engine.name,
                        outcome: "empty",
                        durationMs: elapsedMs,
                        detail: "未检测到结果容器"
                    ))
                case .ok:
                    let normalized = BuiltInSearchNormalizer.normalize(
                        rawResults: raw.results,
                        pageURL: raw.finalURL,
                        engineID: engine.id,
                        maxResults: maxResults
                    )
                    if !normalized.isEmpty {
                        attempts.append(SearchEngineAttempt(
                            engineID: engine.id,
                            engineName: engine.name,
                            outcome: "ok",
                            resultCount: normalized.count,
                            durationMs: elapsedMs
                        ))
                        return BuiltInWebSearchOutcome(
                            query: trimmedQuery,
                            winningEngineID: engine.id,
                            winningEngineName: engine.name,
                            results: normalized,
                            attempts: attempts
                        )
                    } else {
                        attempts.append(SearchEngineAttempt(
                            engineID: engine.id,
                            engineName: engine.name,
                            outcome: "no-results",
                            durationMs: elapsedMs
                        ))
                    }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let elapsedMs = max(1, Int(Date().timeIntervalSince(startedAt) * 1000))
                attempts.append(SearchEngineAttempt(
                    engineID: engine.id,
                    engineName: engine.name,
                    outcome: "failed",
                    durationMs: elapsedMs,
                    detail: error.localizedDescription
                ))
            }
        }

        return BuiltInWebSearchOutcome(
            query: trimmedQuery,
            winningEngineID: nil,
            winningEngineName: nil,
            results: [],
            attempts: attempts
        )
    }

    private func runWithTimeout<T: Sendable>(
        seconds: TimeInterval,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(max(0.5, seconds) * 1_000_000_000))
                throw ScreenMindError.webSearchFailed("引擎超时（\(Int(seconds))s）")
            }
            let first = try await group.next()!
            group.cancelAll()
            return first
        }
    }
}

/// Process-wide singleton holder for the default `WKWebView`-backed orchestrator.
actor SharedBuiltInWebSearchHolder {
    static let shared = SharedBuiltInWebSearchHolder()
    private var cached: BuiltInWebSearchOrchestrator?

    func orchestrator() async -> BuiltInWebSearchOrchestrator {
        if let cached { return cached }
        let executor = await MainActor.run { WKWebViewSearchExecutor() }
        let created = BuiltInWebSearchOrchestrator(executor: executor)
        cached = created
        return created
    }
}
