# ScreenMind 全局系统架构与分阶段交付规范（Spec）

Status: ready-for-human

## Problem Statement

macOS 开发者与重度效率用户在日常工作中需要频繁在不同工具之间来回切换（如截图标注贴图、离线 OCR 识字、剪贴板历史检索、多模态 AI 问答/翻译、区域录屏导出 GIF/MP4）。现有割裂工具不仅常驻内存高、快捷键与交互风格不统一，还缺乏从「屏幕捕获 → 离线识字与本地记忆 → 多模态 AI 理解」的无缝数据闭环；同时在工程层面，多模块高度联动若缺乏严格的单向依赖与公共底座规划，后续分步迭代和多会话 AI Agent 协作极易演变为网状耦合与重复造轮子。

## Solution

基于已定稿的总体 PRD 与 5 份子 PRD，将 ScreenMind 设计为一套 **纯原生 SwiftPM（Swift 6 + SwiftUI + AppKit，macOS 14.0+）四层单向架构**：
- 最底层由 `ScreenMindCore` 统一提供双主题 Token、非敏感偏好存储、macOS Keychain 唯一密钥源、Carbon 全局热键、系统权限检测、双模式本地导出（默认目录 + 原生 `NSSavePanel`/`NSOpenPanel`）与脱敏结构化日志；
- 中间层由 `ScreenMindStorage`（系统 `libsqlite3` WAL + FTS5 `trigram` + 媒体磁盘分离存储）与五大横向零耦合业务引擎（`CaptureEngine`、`OCREngine`、`ClipboardEngine`、`AIEngine`、`RecorderEngine`）构成；
- 顶层由 `ScreenMindApp` 的 `AppCoordinator` 负责菜单栏 Control Center `NSPopover`、10 项分组设置、各悬浮窗口路由与全部跨引擎联动编排，并按依赖拓扑分 5 个阶段（Phase 1–5）增量交付、逐段验收。

## User Stories

1. As a macOS power user, I want ScreenMind to live unobtrusively in the menu bar (`LSUIElement`) with a compact Control Center-style popover and dual-theme icons (Apple Monochrome G1 / Citrus Frost S3), so that I can invoke every core workflow without Dock clutter or menu duplication.
2. As a keyboard-first developer, I want global Carbon hotkeys (`⇧⌘A`, `⇧⌘O`, `⇧⌘R`, `⇧⌘V`, `⌥⌘A`, `⌥⌘P`, `⌃⇧⌘A`, `⌃⌘C`) to work reliably across any foreground app without requiring Accessibility permissions, so that capturing or recalling content takes one keystroke.
3. As a privacy-conscious user, I want all AI provider API keys, web search keys, and MCP tokens stored exclusively in macOS Keychain (never in `UserDefaults`, SQLite, plain files, or logs), so that my credentials cannot leak.
4. As a user exporting files frequently, I want every local export button (screenshots, pins, OCR markdown/text, recordings/GIFs) to support both one-click default-folder saving (with customizable & resettable defaults) and an on-demand macOS native `NSSavePanel`, so that I get speed by default and precision whenever needed.
5. As a user capturing screen regions, I want smart window snapping, a pixel magnifier color picker, Snipaste-style dual-layer annotation tools (including frosted Gaussian blur masking, dual-mode black-ink eraser, and jitter-free wheel-controlled brush dot), and one-click `✓` Pin + Copy, so that I can annotate and reference anything on screen cleanly.
6. As a user referencing pinned screenshots, I want borderless floating Pin windows that support drag, scroll zoom, opacity adjustment, `Space` inline re-editing without a dark full-screen backdrop mask, and a native macOS right-click context menu, so that pinned images never interrupt my active workspace.
7. As a user extracting text from screens, I want instant offline Apple Vision OCR inside a strictly 1:1 equal-width split window (with the top `AI 问答 | 翻译对照` segmented control centered directly on the 50% vertical divider), view switching, line-break merging, in-page search, and multi-engine selected-text lookup, so that I can process text in milliseconds without network dependency.
8. As a user working with complex formulas, tables, or code, I want one-click VLM visual enhancement, multi-provider streaming AI Q&A (OpenAI-compatible including local LocalProxy, Claude, Gemini, Ollama), web-search citations, MCP tool extensions (with mandatory confirmation before mutating tools), and `⌥⌘A` frontmost-window AI Q&A, so that any captured context becomes immediately actionable.
9. As a user with heavy clipboard workflows, I want a lightweight Super Clipboard that opens collapsed (`480pt`) and expands smoothly via `⌘I` or titlebar `[◫]` to a 1:1 equal-width split view (`960pt`), shows real source app icons on every row, copies immediately on left-click while tracking copy count and timestamps, indexes pasted images via background Vision OCR into SQLite FTS5, and automatically skips password managers, so that I can find even text inside past screenshots in milliseconds.
10. As a user recording screen demos, I want direct-start recording from an existing screenshot selection or standalone `⇧⌘R` full-screen/region setup with native system audio + optional mic, followed by a 1:1 equal-width playback studio with multi-segment split/exclude/stitch timeline, fullscreen cinema preview, GIF/MP4 hardware export, and a toolbar delete button to trash exported files or discard recordings, so that I can ship crisp demos without external video tools.
11. As a maintainer and AI coding agent, I want clear acyclic SwiftPM module seams, documented ADRs, versioned SQLite migrations, and a dependency-ordered phased roadmap, so that each sub-PRD can be implemented and verified incrementally without regressions.

## Implementation Decisions

- **Four-layer acyclic architecture**: `ScreenMindApp` (`@MainActor` UI + `AppCoordinator`) → independent business engines (`CaptureEngine`, `OCREngine`, `ClipboardEngine`, `AIEngine`, `RecorderEngine`) → `ScreenMindStorage` (`actor SQLiteStore`) → `ScreenMindCore`.
- **Zero lateral coupling between engines**: `CaptureEngine`, `OCREngine`, `AIEngine`, and `RecorderEngine` never import each other. Specifically, `OCREngine` remains 100% offline Apple Vision (depends only on `ScreenMindCore`), while VLM OCR enhancement lives in `AIEngine` and is orchestrated by `AppCoordinator` so `ClipboardEngine` never pulls in network/AI dependencies.
- **Single cross-engine seam**: All cross-module handoffs (screenshot `✓` → Pin + Clipboard ingest; screenshot toolbar → direct recording with exact `CGRect` + display ID; clipboard single/multi-select → AI chat; recording frame → Pin/OCR/AI) route through `AppCoordinator`.
- **Persistence & FTS5 contract**: System `libsqlite3` in WAL mode with `PRAGMA user_version` migrations; external-content `clipboard_fts` using `trigram` tokenizer kept consistent via `INSERT/UPDATE/DELETE` triggers (with short 1–2 char `LIKE` fallback); `clipboard_items` includes `copy_count` and `meta_summary`; `ai_messages` includes `citations_json`; media PNGs and thumbnails live on disk under Application Support with 6-hour periodic orphan cleanup.
- **Security & environment isolation**: All secrets live strictly in macOS Keychain via `KeychainStore`. Local development testing defaults (such as local LocalProxy proxy) are isolated behind `#if DEBUG` and never hardcoded into Release builds.
- **Pending human architecture decisions** (blocking Phase 2+ code changes until confirmed):
  1. Recording export formats in v1: whether to drop `WebM` from v1 to stay 100% native (`AVAssetWriter` MP4 H.264/HEVC, MOV, GIF) without bundling FFmpeg/libvpx.
  2. Global keystroke HUD / click ripple during screen recording: confirm graceful opt-in behind Accessibility/Input Monitoring permission rather than blocking basic recording.
  3. CLT-only automated test execution strategy (no `Xcode.app` / `XCTest` on local machine).
  4. Which finalized icon (`G1` dark monochrome vs `S3` citrus colorful) serves as the static bundled `AppIcon.icns` in `ScreenMind.app`.
  5. Confirm synchronizing the 8 finalized Carbon hotkeys (removing legacy `⇧⌘Space`) and updating existing unit test expectations once coding resumes.

## Testing Decisions

- **Behavior-focused seam testing**: Tests exercise public module interfaces and pure state machines rather than private implementation internals.
- **Primary testable seams**:
  - `ScreenMindCore`: theme palette tokens, `AppSettings` round-trip persistence, `ExportDestinationManager` path resolution/reset, hotkey mapping.
  - `ScreenMindStorage`: ephemeral temp-directory SQLite schema creation, migration idempotency, SHA-256 dedup & `copy_count` increment, FTS5 trigram + short-query Chinese/English retrieval, retention pruning & orphan file cleanup.
  - `OCREngine`: line-break merging and whitespace cleanup pure transforms; Vision recognition against static image fixtures.
  - `AIEngine`: recorded SSE stream parser fixtures (OpenAI/LocalProxy, Claude, Gemini, Ollama, malformed frames), MCP JSON-RPC framing & write-confirmation gate.
  - `RecorderEngine`: multi-segment split/exclude/restore/stitch time-range state machine and output size estimation pure functions.
- **Dual execution model**: Maintain standard `Tests/` targets for Xcode / CI (`macos-15` GitHub Actions), paired with a lightweight CLT-compatible verification approach on local Xcode-free machines (subject to human confirmation on Decision #3).

## Out of Scope

- No business code edits, dependency installations, or PRD document modifications are performed in this architecture-review phase.
- Cross-platform Windows/Linux support, Electron/Tauri wrappers, cloud sync / user accounts, Sparkle auto-updater, and scrolling long-screenshot stitching are deferred beyond v1.0.

## Further Notes

- Authoritative architecture documentation has been consolidated in the repository's existing `docs/` taxonomy without duplicating files: `docs/ARCHITECTURE.md`, `docs/architecture/{tech-stack,module-design,data-model}.md`, `docs/adr/{README,0001..0004}.md`, `docs/guides/development-guide.md`, `docs/ROADMAP.md`, `docs/PROJECT_STRUCTURE.md`, and `docs/README.md`.
- Execution stops here awaiting human review and confirmation of the architecture plan and the 5 explicit decision items before any Phase 2 code work begins.
