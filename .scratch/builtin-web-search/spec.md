# Spec: Built-In Zero-API-Key Multi-Engine Web Search & Native Agent `web_search`

Status: ready-for-agent

## Problem Statement

ScreenMind's AI Q&A workbench currently relies on third-party paid search APIs (Tavily, Brave Search API, Perplexity Sonar) or self-hosted SearXNG for live web grounding, and performs a rigid single pre-turn search using the raw user message before the model even sees the screenshot or OCR text. As a result:

- Users without a paid search API key cannot use AI web search out of the box.
- Even when a search backend is configured, raw conversational prompts (e.g., "看看这个报错怎么修") produce poor search queries compared to letting the LLM distill targeted keywords and run follow-up searches.
- Users cannot configure, reorder, toggle, or add custom web search engines with DOM extraction rules in one unified place inside Settings.

## Solution

Introduce a native macOS zero-API-key multi-engine web search architecture inspired by Cebian—built purely on Swift 6, `WebKit` (`WKWebView`), and `URLSession` with zero external runtime dependencies—and expose it to ScreenMind's AI agent as a first-class native `web_search` tool:

- **Default zero-key backend**: Add a "Built-in Multi-Engine (No API Key)" backend as the default AI web search backend, while preserving Tavily, Perplexity Sonar, Brave Search API, SearXNG, and MCP search as selectable alternatives.
- **9 built-in engines + custom engines**: Ship 5 general engines (Bing, Brave, Google, DuckDuckGo, Baidu) in a user-reorderable fallback chain plus 4 Chinese vertical intent-routed engines (360 Search, WeChat/Sogou, Zhihu, Toutiao), alongside user-defined custom engines (`name`, `urlTemplate`, optional `when` hint, optional JS `extract` script).
- **Native Agent `web_search` tool calling**: When web search is enabled in AI chat, inject a dynamic `web_search(query, engine?, maxResults?)` tool into the agent loop whose description lists all currently enabled engines and their applicability hints. The model decides when to search, crafts precise queries, can run multi-turn follow-up searches, and cites discovered sources via `[1][2]` citations and collapsible tool cards.
- **Unified Settings UI**: Upgrade the Search & Web settings pane with a single reorderable engine list (built-in + custom engines together) showing drag handles, priority numbers, a "Preferred" badge on the first enabled engine, inline detail/script editing, quick single-engine testing, toggles, a `…` action menu, an inline `+ Add Engine` form, and a collapsible Chinese vertical engine section.

## User Stories

1. As a ScreenMind user, I want AI web search to work out of the box without paying for or configuring any third-party search API key, so that I can ask real-time questions immediately after installing the app.
2. As a ScreenMind user, I want the "Built-in Multi-Engine (No API Key)" backend to be the default AI web search backend, so that turning on the globe button works immediately without auth errors.
3. As a ScreenMind user, I want the Search API Key field to stay hidden when the built-in zero-key backend is selected, so that the Search & Web settings pane stays clean and uncluttered.
4. As a ScreenMind user, I want to still be able to switch to Tavily, Brave Search API, Perplexity Sonar, SearXNG, or MCP Search if I already have those services configured, so that existing workflows remain supported.
5. As an AI chat user, I want the model to autonomously decide whether my question needs web search and invoke a `web_search` tool with refined keywords, so that conversational questions about a screenshot produce relevant search results instead of searching raw chat phrases.
6. As an AI chat user, I want the model to be able to run multiple `web_search` calls across turns (e.g., refining keywords or switching from Bing to Baidu/Zhihu), so that complex research or debugging questions get thorough answers.
7. As an AI chat user, I want the model to see which engines are enabled and their `when` applicability hints (such as Baidu for Chinese queries), so that it picks the best engine for the query.
8. As an AI chat user, I want to see a collapsible `web_search` tool card in the assistant bubble showing the engine used, execution duration, arguments, and extracted results, so that the search process is transparent.
9. As an AI chat user, I want URLs returned by `web_search` to appear as clickable `[1][2]` citation chips at the bottom of the assistant reply when citations are enabled, so that I can verify sources in my browser.
10. As an AI chat user, I want search execution to automatically fall back to the next enabled engine when an engine hits a CAPTCHA/anti-bot block, returns no results, or times out, so that a single blocked site does not break my answer.
11. As an AI chat user, I want Bing redirect links (`ck/a?...&u=a1...`), DuckDuckGo redirect links (`uddg`), and Baidu jump links (`mu` attribute) to be unwrapped into clean destination URLs, so that citations open directly without tracker redirects.
12. As a Chinese-language user, I want Chinese queries to automatically use `cn.bing.com` and route intent-matched vertical queries (containing 微信/公众号, 知乎, 今日头条) to the corresponding vertical engines when Chinese vertical routing is enabled, so that Chinese information retrieval is accurate.
13. As a ScreenMind user, I want background web search to run inside an isolated non-persistent offscreen WebKit session with images/media blocked, so that searches are fast, private, and never open or hijack my browser tabs.
14. As a ScreenMind user, I want the background search runner to strictly enforce per-navigation, per-extraction, per-engine, and total call timeouts and stop loading on cancellation, so that a slow page never hangs the app or leaks memory.
15. As a ScreenMind user, I want all built-in and custom search engines to live in one unified, reorderable list in Search & Web settings, so that I can drag or move any engine (including custom ones) to position 1 as my preferred engine.
16. As a ScreenMind user, I want the first enabled engine in the list to display a "Preferred" badge and custom engines to display a "Custom" badge, so that fallback priority is immediately clear.
17. As a ScreenMind user, I want to click an engine row's expand chevron to inspect or edit its URL template, `when` hint, and DOM extraction script inline, and restore built-in defaults if needed, so that power users can tune extraction without leaving Settings.
18. As a ScreenMind user, I want an inline `+ Add Engine` form in Search & Web settings to add a custom engine with name, `{query}` URL template, optional `when` hint, and optional JS `extract` script, so that I can integrate any documentation or search site.
19. As a ScreenMind user, I want newly added custom engines to automatically appear in both the left OCR selection-search popover and the AI web search engine pool, so that I configure each site only once.
20. As a ScreenMind user, I want a one-click "Test" action on any search engine in Settings to verify that it returns live results and see its latency, so that I can diagnose network or script issues immediately.
21. As a ScreenMind user, I want the right AI chat toolbar's Web Search popover to display the active backend and the current enabled fallback chain (e.g., `Bing → Baidu → DuckDuckGo`) with a shortcut to Manage Engines, so that I know which engines are active without leaving the chat.
22. As an AI chat user, I want all-engines-failed search outcomes to return a structured summary of per-engine attempts back to the model (rather than crashing the turn), so that the model can inform me honestly and still answer from its own knowledge.
23. As a ScreenMind user, I want all new Search & Web settings controls, engine cards, popovers, and status messages to adapt cleanly to all 6 built-in themes and Simplified Chinese / English localization.

## Implementation Decisions

- **Engine catalog & unified config model**: Define a Codable, Sendable search engine configuration model in `ScreenMindCore` covering both built-in and custom engines (`id`, `name`, `urlTemplate`, `whenHint`, `extractScript`, `isEnabled`, `isBuiltIn`, `isVertical`). Persist the ordered general engine list and vertical engine toggles in `AppSettings` with backward-compatible decoding that migrates any existing `customSearchEngines` entries seamlessly and defaults `defaultAISearchBackend` to the built-in multi-engine backend.
- **9 built-in engines & Chinese routing**: Implement the 5 general engines (`bing`, `brave`, `google`, `duckduckgo`, `baidu`) and 4 Chinese vertical engines (`so360`, `wechat`, `zhihu`, `toutiao`) in `AIEngine` with their Cebian-aligned URL templates, link-unwrapping logic, CAPTCHA/anti-bot `blocked` detection, and Chinese query routing (`cn.bing.com` rewrite + keyword-triggered vertical promotion + `so360` Chinese fallback).
- **Three-state extraction contract & normalization**: Every engine extraction script receives `{ document, query }` and returns `{ status: "ok" | "empty" | "blocked", results: [{ title, url, snippet? }] }`. Normalize results by collapsing whitespace to single lines, truncating titles to 200 characters and snippets to 300 characters, resolving relative URLs against the final page URL, discarding non-`http(s)` links, deduplicating by URL, and capping by `maxResults` (default 8–10, clamped 1–20).
- **Dual-channel native execution**:
  - Use a fast `URLSession` HTTP channel for pure-HTML engines (such as DuckDuckGo HTML) when applicable, falling back cleanly to WebKit if needed.
  - Use a `@MainActor` offscreen singleton `WKWebView` backed by `WKWebsiteDataStore.nonPersistent()`, macOS Safari user-agent, and a compiled `WKContentRuleList` blocking image/media/font loads for speed. Execute `extract` via `callAsyncJavaScript` in `WKContentWorld.defaultClient` so site CSPs never block execution.
  - Enforce Cebian's timing budgets: 15s navigation timeout, 500ms × 10 hydration polling on `empty`, 10s extraction timeout (recycling the webview on timeout), 25s per-engine budget, and 45s total budget, all serialized through an actor queue.
- **Native Agent `web_search` tool in `AgentLoop`**:
  - When `webSearchEnabled` is true and the active backend is the built-in multi-engine backend (or any configured search provider), expose a synthetic built-in tool named `web_search` alongside enabled MCP tools, with dynamically generated description listing enabled engines and `when` hints.
  - Route model tool calls targeting `web_search` directly to the search service inside `AgentLoop` (read-only, never prompting write-approval), emitting standard tool lifecycle events for UI transparency and collecting returned `SearchCitation` items into `webSearchCompleted` and `agentEnd`.
  - When all engines fail or are blocked, return a non-error structured summary of attempts to the model so it responds gracefully.
  - Preserve pre-turn grounding compatibility when explicitly requested or when using legacy pre-search flows.
- **Unified Settings & Chat Popover UI**:
  - Refactor the Search & Web settings pane using native ScreenMind settings components (`SettingsPaneHeader`, `SettingsGroupedCard`, `SettingsCardDivider`, `.compactPopover`, `.darkTooltip`) to display the reorderable engine list (drag-and-drop + `…` menu move up/down/set preferred/test/reset/delete), inline expandable engine editor, inline `+ Add Engine` card, and collapsible Chinese vertical engines section.
  - Update the AI chat Web Search popover to show the built-in zero-key backend first, active fallback chain summary, and a direct "Manage Engines…" deep link.
  - Sync custom engines added in the unified list with the left OCR selection-search popover.

## Testing Decisions

- **Testing philosophy**: Test external behavior and contracts at clean seams—never private implementation details or live external internet flakiness in unit tests.
- **Primary testing seams**:
  1. **Search execution seam (`SearchPageExecuting` protocol)**: Inject a mock page executor into `BuiltInWebSearchOrchestrator` to deterministically test the full orchestration contract: three-state `ok`/`empty`/`blocked` handling, hydration polling retries, multi-engine fallback order, explicit `engine` prioritization, Chinese vertical routing (`cn.bing.com`, WeChat, Zhihu, Toutiao, 360), timeout/cancellation handling, and all-failed structured summary reporting.
  2. **Normalization & link-unwrapping seam (`BuiltInSearchNormalizer`)**: Pure unit tests for Bing `ck/a` base64url unwrapping, DuckDuckGo `uddg` unwrapping, relative URL resolution, non-`http(s)` filtering, URL deduplication, and 200/300 character truncation.
  3. **AgentLoop seam (`AIModelStreaming` + `WebSearchProviding`)**: Existing highest-level seam in `AIEngineTests`—verify that when `webSearchEnabled` is true, `AgentLoop` exposes the `web_search` tool with dynamic engine descriptions, executes multi-turn `web_search` tool calls from the model, accumulates deduplicated `[1][2]` citations, and degrades gracefully when all engines fail.
  4. **Settings persistence seam (`AppSettings` Codable)**: Verify backward compatibility with legacy `AppSettings` JSON and migration of `customSearchEngines`.
- **Prior art**: Mirrors existing `MCPAndAgentLoopTests` and `AIEngineTests` Swift Testing suites in `Tests/AIEngineTests/`.

## Out of Scope

- Bypassing CAPTCHAs, solving anti-bot challenges, or automating login flows on search engines (blocked engines must immediately fall back to the next engine).
- Full-page crawling/scraping of arbitrary destination web pages beyond search result listings (can be added later as a separate `fetch_url` tool if desired).
- Embedding Node.js, Playwright, or Chromium binaries.

## Further Notes

- All UI changes must maintain 100% parity across all 6 built-in themes and Simplified Chinese / English localization, with zero compiler warnings under Swift 6 strict concurrency.
- After automated tests pass, perform a live end-to-end verification in the running signed Release app against real Chinese and English queries with zero search API keys configured.
