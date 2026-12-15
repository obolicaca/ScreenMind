# Issue 06: Right Pane AI Chat, Translation Mode, Write-Tool Approval & Settings Upgrade

Status: ready-for-agent
Spec: .scratch/sub-prd-03-ocr-ai-mcp/spec.md
Blocked by: 05

## Scope
- `ScreenMindApp/OCRAISplit/RightAIChatPaneView.swift`:
  - Single-row `38pt` rounded toolbar matching Left OCR toolbar height 1:1:
    - Provider/Model picker dropdown (dynamically lists configured provider & fetched/available models + quick switch)
    - AI Web Search toggle & config popover (Tavily / Perplexity Sonar / Brave / SearXNG / MCP search)
    - MCP Tools toggle & popover (check/uncheck connected MCP servers for current session, shows discovered tool count, shortcut to Settings MCP tab)
    - Quick prompt icon buttons (loads persisted `ai_prompts` from SQLite: 总结要点 / 解释代码 / 诊断报错 / 提取表格, plus prompt manager popover to add/edit/delete)
    - Session controls: Copy latest reply, Regenerate, Clear conversation, History conversations drawer/popover (browse/load/delete persisted SQLite `ai_conversations`)
  - Streaming conversation list:
    - User & Assistant bubbles with `NativeMarkdownView`, collapsible Thinking/Reasoning disclosure block (`reasoningDelta`), inline MCP tool execution status pills, clickable `[1][2]` web search citation chips opening URLs in default browser.
    - Native macOS confirmation sheet/alert when `AgentLoop` hits `ToolApprovalGate` for a mutating MCP tool (displays server name, tool name, formatted JSON arguments, Allow / Deny buttons).
  - Bottom composer:
    - Left icon button: "引用剪贴板历史" popover opening upward with up to 5 recent clipboard items (from `SQLiteStore` + live `NSPasteboard` fallback, showing app icon/name + preview; click inserts quoted context pill into prompt; footer button opens Super Clipboard entry).
    - Multiline input with Return-to-send (`Shift+Return` newline), attached context badges (OCR text + screenshot badge + clipboard snippets), and Send / Stop button.
- `ScreenMindApp/OCRAISplit/RightTranslationPaneView.swift`:
  - Single-row `38pt` rounded toolbar: Translation engine selector, Source ↔ Target language pickers + swap button, Style selector (`技术文档` / `地道润色` / `学术严谨`), TTS speak/stop, Copy translation, Re-translate.
  - Full-height streaming Markdown/text translation area synced with Left OCR text.
- `ScreenMindApp/SettingsWindowView.swift` (and extracted sub-views to stay modular):
  - `大模型` tab: Real `自动获取模型 (GET /v1/models)` button + selectable dropdown of fetched models + real `测试连通性` with latency/status feedback + per-provider Base URL & Keychain API Key switching.
  - `MCP 扩展` tab: Server list (status dot, enable toggle, tool count, test/reconnect, edit, delete), Add/Edit server sheet (`STDIO` or `Streamable HTTP`), and one-click `导入 mcp.json…` (`NSOpenPanel`) showing how many servers were imported & secrets migrated to Keychain.
  - `搜索与联网` tab: Add SearXNG option & Base URL field, plus editable custom selection search engine templates (`名称` + `https://...{query}`).
  - `OCR 与翻译` tab: Add default source/target translation language & style pickers.

## Testing Seam (TDD)
- Build verification + unit tests for view-model chat session persistence flow (sending message -> persisted to `SQLiteStore` -> reload restores messages & citations; prompt CRUD persisted; translation state transitions).
