# ScreenMind Windows 版完整产品与技术规范（Spec）

Status: ready-for-agent

> **目标平台**：Windows 10 1903+（Build 18362）与 Windows 11（主支持 `x64`，可选 `ARM64`）  
> **技术栈**：Tauri 2（Rust 7-crate 业务引擎 + React 19 / TypeScript + Vite 多窗口前端）  
> **对齐基准**：以仓库最新 macOS 版 8 个核心模块的实际能力、6 套主题、2 套 Logo、11 项设置及 SQLite Schema 为 1:1 复刻真相源  
> **关联文档**：[windows-architecture.md](../docs/architecture/windows-architecture.md) · [ADR-0006](../docs/adr/0006-windows-tauri2-rust-architecture.md) · [AGENTS.md](../AGENTS.md)

---

## Problem Statement

Windows 开发者与重度效率用户在日常工作中同样面临工具割裂问题：截图标注贴图、滚动长图拼接、离线 OCR 识字、剪贴板历史（含截图内文字检索）、多模态 AI 问答/翻译、免 Key 联网搜索、MCP 工具调用与屏幕录制剪辑分散在 5–6 个互不联通的软件中。现有 Windows 工具普遍存在以下痛点：

- 界面风格陈旧或重度依赖系统蓝，缺乏统一的现代化毛玻璃视觉体系与流畅的双语体验；
- 常驻内存高、安装包臃肿，或无法在不抢占输入焦点的情况下把历史剪贴板内容一键贴回原光标；
- 无法将截图、贴图、OCR 原文、剪贴板多选条目或当前活动窗口画面无缝直达多模态 AI 与本地工具链；
- 敏感 API Key 与远程 MCP 鉴权令牌容易散落在明文配置文件中，存在隐私与安全风险。

用户需要一款体积轻巧、本地优先、隐私安全、在界面质感与全部功能模块上**完美复刻 ScreenMind macOS 版**的原生级 Windows 桌面效率套件。

---

## Solution

在独立目录 `windows/` 下构建基于 **Tauri 2（Rust 引擎 + React 19 / TypeScript 前端）** 的 ScreenMind Windows 版，与 macOS 工程严格物理隔离（合并零冲突），并在功能、交互、主题、Schema 与双语体验上做到 1:1 对齐：

- **统一视觉与交互体系**：完整复刻 6 套内置主题（含 Windows Acrylic / Mica 原生毛玻璃适配与降级回退）、2 套灵焰矢量 Logo、系统托盘与任务栏图标实时联动、自定义 `38×22` 胶囊开关、单杠细滑滚动条、紧凑浮层与零裁切炭黑提示框，以及简体中文 / English 实时切换；
- **完整捕获到 AI 闭环**：一条 `Ctrl+Shift` 为主的键盘流打通多屏高 DPI 截图/标注/滚动长图/长图编辑切割、无边框置顶贴图（`Space` 原地二次标注）、双层离线 OCR（默认系统 `Windows.Media.Ocr` + 设置页按需下载离线 ONNX 增强模型）、1:1 双栏 OCR/翻译/多模态 AI 工作台、免 API Key 9 引擎统一联网搜索、原生 MCP 三协议客户端（含 OAuth 2.1 PKCE 与写入确认门禁）、双引擎语音输入、`Ctrl+Alt+A` 抓活动窗口悬浮 AI、SQLite FTS5 超级剪贴板及 3 阶段屏幕录制剪辑导出工作台；
- **轻量与安全并重**：借助系统 WebView2 控制包体与常驻内存；通过预热隐藏窗口池与 Rust 直控 Win32 `HWND` 保证 ≤80–120ms 响应、非激活不抢焦点与 Win10 2004+/Win11 录屏不入画；所有密钥与令牌严格托管于 Windows Credential Manager / DPAPI。

---

## User Stories

### A. 托盘控制中心、外观主题、设置与系统集成
1. As a Windows power user, I want ScreenMind to reside in the system tray with a compact `312px` Control Center popup (smartly positioned for bottom/top/left/right taskbar docks), so that I can launch every workflow in one click without desktop clutter.
2. As a user with aesthetic preferences, I want to switch live among all 6 built-in themes (Apple Monochrome, Citrus Frost, Liquid Crystal, Mist Frosted, Obsidian Smoked, Sakura Mist) with native Windows Acrylic/Mica backdrop support and automatic solid-translucent fallback when system transparency is off, so that the visual experience matches macOS 1:1.
3. As a brand-conscious user, I want to switch between both Flame vector logos (S-Flow Flame and Capture Flame) and have the system tray icon, taskbar icon, and minimized-window icons update immediately to match the active theme.
4. As a bilingual user, I want to toggle live between Simplified Chinese (default) and English without restarting the app, updating every window, tooltip, context menu, and error message immediately.
5. As a multitasker, I want Split OCR/AI, Super Clipboard, and Active Window AI to minimize cleanly to the Windows taskbar and restore their exact geometry and state when clicked.
6. As a keyboard-first user, I want default global shortcuts mirroring macOS (`⌘ → Ctrl`): `Ctrl+Shift+A` (Capture/Pin), `Ctrl+Shift+O` (OCR/Split AI), `Ctrl+Shift+R` (Record/Stop), `Ctrl+Shift+V` (Super Clipboard), `Ctrl+Alt+A` (Active Window AI), `Ctrl+Alt+P` (Toggle Pins), `Ctrl+Shift+Alt+A` (Repeat Last Capture), and `Ctrl+Alt+C` (Color Picker), all customizable via live key recording.
7. As a user encountering shortcut collisions, I want real-time conflict detection via Win32 hotkey registration plus internal duplicate checks that actively alert me with a non-blocking banner/toast and a red inline badge in Settings → Shortcuts so I can rebind cleanly instead of facing silent failure.
8. As a configurator, I want a grouped `760×540` Preferences window with all 11 tabs across 4 sections (Appearance; AI Models, MCP Tools, OCR & Translate, Web Search, Voice Input; Capture & Record, Clipboard, Shortcuts; About, Capabilities & Permissions), so that every option matches macOS.
9. As a privacy-focused user, I want all AI API keys, search API keys, voice API keys, MCP env/header secrets, and OAuth tokens stored exclusively in Windows Credential Manager / DPAPI (never in settings JSON, SQLite, or logs), with silent reads and no repetitive prompts.
10. As a frequent exporter, I want every export action across Screenshot, Recording, and OCR Text categories to support both one-click saving to a customizable/resettable default folder and an on-demand Windows Save File dialog.
11. As a Windows user, I want an optional Launch at Login toggle and a clear Capabilities & Permissions status pane reporting WebView2 readiness, microphone privacy permission, installed Windows OCR language packs, optional ONNX OCR model status, hardware video encoder availability, and elevated-window (UIPI) paste limitations.

### B. 多屏截图、矢量标注、滚动长图、长图工作台与置顶贴图（Pin）
12. As a multi-monitor user with mixed DPI (e.g. 4K 200% + 1080p 100%), I want simultaneous frozen display capture that opens in ≤120ms with accurate physical-pixel coordinate mapping and zero cross-DPI blur or offset.
13. As a user capturing a specific window, I want instant hover window snapping using extended frame bounds (excluding invisible drop-shadow margins, cloaked virtual-desktop windows, and ScreenMind's own overlays), plus 8 resize handles and 1px arrow-key nudging.
14. As a designer or developer, I want an `11×11` pixel magnifier loupe following the cursor showing exact coordinates and `HEX`/`RGB` color (toggleable with `Tab`, copyable with `C` or click in color-picker mode).
15. As a user annotating captures, I want all 8 vector annotation tools (Rectangle/Ellipse with stroke/dashed/filled modes, Line/Arrow with 5 styles, Freehand Pen, Highlighter, Frosted Gaussian Blur / Pixel Mosaic mask with 3 intensity presets, auto-increment Step Counter with S/M/L sizes, inline rich-text with 10 fonts + genuine/synthetic bold/italic/underline/shadow, and dual-mode Partial/Whole-Object Eraser) plus 5 quick colors, 18 curated swatches, custom color picker, and 60-step Undo/Redo.
16. As a laptop/mouse user, I want debounced scroll-wheel smart routing that adjusts brush thickness/eraser/blur/font size when a tool or annotation is active, zooms the canvas when browsing or holding `Ctrl+Scroll`, and passes through cleanly over toolbars and popovers.
17. As a user capturing tall pages or wide spreadsheets, I want vertical and horizontal scrolling capture (manual and auto-scroll) with multi-scale luma strip matching, stationary sidebar masking, sticky header/footer/scrollbar deduplication, jump recovery, and live downscaled preview.
18. As a user editing long images, I want a Long Image Studio with two tabs: Edit (vector annotations, 90° rotate, H/V flip, normalized crop, zoom/pan, undo/redo) and Split (vertical/horizontal/grid up to `16×16`, smart blank-seam / equal / exact pixel-or-percent cuts, overlap, manual cut lines, batch PNG export, and multi-page PDF export).
19. As a user referencing captures on screen, I want borderless always-on-top Pin windows supporting drag, wheel zoom (`35%–200%`), modifier+wheel opacity (`25%–100%`), rotate/flip, grayscale, mini-thumbnail mode (`Shift+Double-Click`), click-through mode (`Ctrl+Alt+T` with exit pill), custom Pin groups, duplicate/replace/clipboard paste, and `Space` in-place annotation editing with zero dark backdrop mask and exact 9-action toolbar parity with Screenshot capture.

### C. 双层离线 OCR、1:1 双栏工作台、多模态 AI、翻译、联网搜索、MCP 与语音
20. As a user running offline OCR, I want system-native `Windows.Media.Ocr` as the zero-bloat default engine (supporting installed system languages with clear missing-language guidance), AND an opt-in offline enhanced ONNX OCR model (PaddleOCR / RapidOCR compact multilingual pack) in Settings → OCR & Translate that I can choose to download, verify, switch to, inspect disk usage for, or delete at any time.
21. As a user reading extracted text, I want a strictly 1:1 equal-width Split Workbench (`1080×700`, collapsible left pane via `[◫]` / `Ctrl+I`, draggable `32%–68%` divider with the top `AI Chat | Translate` segmented seam pixel-locked to the divider), source image preview drawer, smart CJK-aware paragraph line-break merging, monospace code view, whitespace cleanup, in-page find, read aloud, and 7 built-in selection lookup engines (Google, Bing, Baidu, GitHub, Stack Overflow, Zhihu, Wikipedia) plus custom templates.
22. As a user facing dense formulas, multi-column tables, or handwriting, I want one-click VLM OCR enhancement streaming clean GitHub-Flavored Markdown with LaTeX and tables from any configured vision model back into the left pane.
23. As a BYOK AI user, I want unified streaming support for all 6 provider kinds (Anthropic Claude, OpenAI, Google Gemini, OpenAI-Compatible, local Ollama NDJSON, LM Studio), automatic model catalog fetching (`/v1/models` & `/api/tags`), per-provider remembered Base URL/model, and real connectivity testing.
24. As a user working with reasoning models, I want live streaming thinking duration/character counters that auto-collapse once final answer tokens arrive, plus transparent token usage & tokens/sec metrics.
25. As a user relying on diverse open-weight models/proxies, I want an inline `<tool_call>` fallback parser supporting both Qwen3 XML and Hermes JSON formats so tool calls execute cleanly instead of leaking raw markup into chat text.
26. As a daily AI chat user, I want `/` slash commands (IME-safe), `Ctrl+V` image paste, drag-and-drop images and 35+ code/text file types, edit-and-resend, one-click switch-model re-answer, Markdown table copy (TSV & Markdown), code-block copy, session-level AI persona selector, conversation history search/pin/Markdown export, queued follow-up task tray (FIFO, steer, edit-pop), and smart auto-scroll pause with jump-to-bottom pill.
27. As a user translating text side by side, I want a Translation mode in the right pane offering 3 styles (Technical, Natural, Academic), canonical language pickers (`Auto`, `zh-Hans`, `zh-Hant`, `en`, `ja`, `ko`), and one-click source/target swap.
28. As a user needing real-time web knowledge without paying for search APIs, I want built-in zero-API-key 9-engine unified web search (5 general: Bing, Google, Baidu, DuckDuckGo, Brave; 4 Chinese vertical: 360 Search, WeChat Sogou, Zhihu, Toutiao) with Chinese vertical intent routing, auto-fallback, unified drag-to-reorder engine priority, `[1][2]` citations, and optional Tavily/Perplexity/Brave API/SearXNG/MCP backends.
29. As a power user extending AI with external tools, I want a native zero-dependency MCP client supporting all 3 transports (STDIO with orphan-free Windows Job Object shutdown, Streamable HTTP, legacy SSE), browser OAuth 2.1 + PKCE with loopback callback and silent refresh, 2-step `mcp.json` import preview (stripping secret env/header keys into Credential Manager/DPAPI), cross-server tool search, per-tool toggles, and mandatory inline confirmation cards before executing mutating/write tools.
30. As a user preferring dictation, I want dual-engine voice input inside AI composers: Whisper-compatible cloud/local transcription (16kHz mono PCM16 WAV recorded via WASAPI) and optional Windows local speech recognition, with microphone selection, live RMS level meter, 7 locale presets, and `2.5s` silence auto-stop with optional auto-send.
31. As a user stuck on an error, doc, or spreadsheet in another app, I want `Ctrl+Alt+A` to silently capture only the frontmost window with offline OCR into a compact floating AI card (`440×370..560` adaptive height) with one-click Summarize/Explain Code/Diagnose/Table actions and lossless "Expand to Split View ↗" migration.

### D. 超级剪贴板（SQLite FTS5 隐私记忆库）
32. As a heavy copy-paste user, I want event-driven clipboard capture (`AddClipboardFormatListener`, zero polling overhead) classifying 6 content types (image, file, link, code, RTF, text) with SHA-256 deduplication and atomic copy-count tracking in local SQLite WAL + FTS5 (`trigram` with `<3` char `LIKE` fallback).
33. As a user recalling past screenshots, I want pasted/captured images compressed to PNG + `≤160px` JPEG thumbnail and indexed offline in a strictly serial single-concurrency background OCR queue so I can find screenshots by typing words shown inside them.
34. As a security-conscious user, I want automatic exclusion of Windows sensitive clipboard formats (`ExcludeClipboardContentFromMonitorProcessing`, `CanIncludeInClipboardHistory`, `Clipboard Viewer Ignore`) and password managers (1Password, Bitwarden, KeePassXC, plus custom `.exe` blacklist), alongside internal self-write loop suppression.
35. As a speed-focused user, I want a non-activating floating Super Clipboard (`WS_EX_NOACTIVATE`) that pastes directly to my original cursor on single click / `Enter` / `Shift+Enter` (plain text) / `Alt+1…9` / `Alt+P` without stealing focus—gracefully falling back to copy + Toast notice when targeting an elevated (UIPI) window.
36. As a user browsing history, I want dual sort modes (Added Time vs Recently Used), smooth zero-jitter expand from `480pt` compact list to `960pt` 1:1 split detail preview to full screen width, right-click export, inline image edit-sync, multi-select Send to AI, and automatic 6-hour retention pruning (respecting pinned items) with 30-second orphan media safety guard.

### E. 屏幕录制、实时圈注与 1:1 多段剪辑导出工作台
37. As a user creating demos, I want two recording entry points: immediate zero-reselection region recording from the Screenshot/Pin toolbar, and standalone `Ctrl+Shift+R` setup overlay with Fullscreen/Freeform/8 aspect presets (`16:9`, `9:16`, `4:3`, `3:4`, `1:1`, `21:9`), `30/60` fps, system audio, mic, click ripple, keystroke HUD, and 3-2-1 countdown toggles.
38. As a user recording tutorials, I want driverless system audio via WASAPI Loopback + independent microphone capture with zero-drift monotonic pause/resume retiming, live tray timer indicator, and a transparent brush-drawing overlay included in video while keeping the recording border, countdown, and floating HUD excluded from capture on Win10 2004+/Win11 (with graceful border-avoidance fallback on Win10 1903).
39. As a user polishing recordings, I want a strictly 1:1 split Recording Studio (`1120×680`) featuring non-destructive multi-segment split (`S`), `0.15s` min trim handles, segment exclude/restore (last-segment protected), playback auto-skip, exact 9 playback speeds (`0.5×, 0.75×, 1.0×, 1.25×, 1.5×, 1.75×, 2.0×, 3.0×, 4.0×`), fullscreen cinema preview, frame extraction to Pin/OCR/AI, 4-backdrop framing beautification (`0–48px` padding, rounded corners, soft shadow), live output size estimation, hardware-accelerated Media Foundation MP4 (H.264/HEVC)/MOV export + static-frame-dedup GIF export, two-tier Recycle Bin deletion, and automatic ingest of exported files into Super Clipboard.

### F. 分发与合规
40. As an end user installing on Windows 10/11, I want both a lightweight NSIS installer (single-user non-admin install, WebView2 bootstrapper if missing) and a portable `.zip` package with `.sha256` checksums, with zero personal/employer traces or bundled corporate assets.

---

## Implementation Decisions

### 1. Application Layer Architecture (应用层架构)

- **Multi-window surface parity & geometry contract**:
  - **Tray Control Center**: `312px` fixed width, auto height, borderless blur popover anchored intelligently to taskbar dock edge (bottom/top/left/right) and clamped inside active monitor work area.
  - **Settings Window**: `760×540` default (`720×500` min), `192px` sidebar + `540px` max card stack, 11 tabs across 4 groups.
  - **Selection Overlay**: One borderless full-screen `PerMonitorV2` window per physical display; hosts hover window snap outline, `11×11` pixel loupe, and shadow-free dual-layer floating annotation/action toolbar (with auto-flip near bottom edge).
  - **Pin Window**: Borderless topmost floating window per pin (`35%–200%` zoom, `25%–100%` opacity, click-through toggle, `Space` in-place toolbar without full-screen dim mask).
  - **Long Image Studio**: Dual-tab (`Edit` / `Split`) workspace for scrolling captures and oversized images.
  - **Split OCR / AI / Translate Workbench**: `1080×700` default (`920×560` min; collapsed-left min `460px`), strict 50/50 split (`32%–68%` drag bounds, `5px` divider), top segmented control center seam pixel-locked to the vertical divider via shared layout math.
  - **Active Window AI Floating Card**: `440×370` default (`400×340` min, `540×560` max), adaptive height while streaming, lossless expand handoff to Split Workbench.
  - **Super Clipboard**: `480×600` compact list ↔ `960×600` strict 1:1 split detail (zero horizontal jump on left list), unbounded max width up to full display width, non-activating behavior.
  - **Recording Surfaces**: Pre-recording setup overlay, 3-2-1 countdown (`116×116`), shadow-free control HUD (`440×42`), optional border/badge frame, transparent live brush/ripple/keystroke overlay, and `1120×680` (`960×580` min) 1:1 Recording Studio.
- **Pre-warmed hidden window pool**:
  - Selection overlay, Super Clipboard, and Active Window AI stay created and hidden (`visible: false`) at app startup so hotkey triggers update payloads and show the window without WebView2 cold-start white flash (target ≤80–120ms latency).
- **Zero-copy asset transport**:
  - High-DPI frozen display captures, scrolling stitched canvases, clipboard thumbnails, and recorded video previews transfer via a local custom asset protocol (`screenmind-asset://`) / file-backed streaming rather than Base64 IPC JSON payloads.
- **State management layering (no monolithic global store)**:
  - Persistent non-sensitive preferences live in a single synchronized Settings state backed by atomic JSON file persistence in local app data.
  - Cross-module runtime state (permissions/capabilities snapshot, active foreground app info, window visibility, minimized-window stack, active theme/logo) lives in `AppCoordinator`.
  - Heavy transient buffers (high-res image frames, annotation undo stacks, AI stream buffers, video timelines) live strictly inside each window's local ViewModel and release on window close.
- **Unified visual design system (zero system blue)**:
  - Exact 6-theme color & alpha tokens synced 1:1 with macOS `ThemePalette` (including `"外透内实"` translucent outer chrome + high-contrast reading surface polarity and Liquid Crystal luminous rim + glass text shadow).
  - Shared custom UI primitives: `38×22` spring capsule toggle, slim single-bar overlay scrollbar (`7px` rest / `8.5px` hover inside `15px` corridor), `10pt` `CompactPopover` with edge-flip/clamping, right-edge-safe dark floating tooltip, and 2 SVG Flame logo components.

### 2. Technical Architecture & Engine Layer (开发技术架构)

- **Four-layer strictly acyclic DAG (mirroring macOS 8 modules)**:
  1. **Host & UI Layer** (`src-tauri` + React 19 / TypeScript `ui/`): Window lifecycle, tray, `AppCoordinator` routing, IPC command dispatch, and pure presentation components.
  2. **Independent Business Engine Layer** (horizontal zero coupling across peer engines):
     - `screenmind-capture`: Display snapshot, window detection, coordinate mapping, 8-tool vector annotation + 60-step undo/redo, debounced wheel routing, vertical/horizontal scroll stitcher, Long Image splitter + PDF export, Pin transforms, pixel color sampling.
     - `screenmind-ocr`: Strictly offline dual-tier OCR (`Windows.Media.Ocr` default + optional ONNX model manager/runner), language detection, Markdown-aware line-break merging, whitespace cleanup, 7 built-in selection search templates.
     - `screenmind-clipboard`: Event-driven clipboard listener, privacy format/app filter, 6-type classifier + SHA-256 hash, thumbnail generator, serial single-concurrency background image OCR queue, auto-paste performer, 6h retention scheduler.
     - `screenmind-ai`: 6 provider adapters (SSE + Ollama NDJSON), `ProviderGateway`, Pi-style `AgentLoop` with Qwen3 XML / Hermes JSON inline `<tool_call>` fallback, `VLMOCRService`, `TranslationService`, 9-engine web search orchestrator + Chinese vertical router, native MCP 3-transport client + OAuth 2.1 PKCE + safety classifier + `mcp.json` import, dual-engine voice input (WASAPI WAV + Whisper + optional system speech), queued task tray.
     - `screenmind-recorder`: WGC frame capture, WASAPI Loopback + Mic capture, QPC monotonic zero-drift pause retimer, `TimelineDocument` state machine, 4-backdrop framing beautifier, Media Foundation exporter, static-frame-dedup GIF encoder, size estimator.
  3. **Local Persistence Layer** (`screenmind-storage`): Async/actor-isolated SQLite engine (`rusqlite`, bundled SQLite3 with WAL + FTS5 `trigram`), versioned migrations, media lifecycle & orphan GC.
  4. **Core Foundation Layer** (`screenmind-core`): 6 theme palettes, 2 logo IDs, bilingual localization tables, `AppSettings` (backward-compatible serde defaults), Credential Manager + DPAPI secret store, `RegisterHotKey` manager + conflict report types, dual-mode export resolver, shared pure layout math (split pane, clipboard expand, compact popover, tooltip, slim scrollbar, zoom), structured redacted logger, strongly typed domain errors.
- **Single cross-engine seam**: All cross-engine handoffs (`Screenshot → Pin + Clipboard`, `Screenshot/Pin → Direct Record`, `Clipboard multi-select → AI Chat`, `Recording frame → Pin/OCR/AI`, `ActiveWindowAI → Split Workbench`, `VLM OCR → Left OCR Pane`) route strictly through `AppCoordinator` in the Tauri host. `screenmind-ocr` never depends on `screenmind-ai` or networking.
- **IPC surface organization**: Grouped cleanly by domain (`settings`, `hotkeys`, `secrets`, `capture`, `pin`, `long_image`, `ocr`, `clipboard`, `ai`, `search`, `mcp`, `voice`, `recorder`, `export`, `system`). Streaming events (AI tokens/reasoning/usage, OCR progress, clipboard updates, recording telemetry, hotkey conflict notifications) push via typed Tauri events with monotonic generation/session IDs to prevent stale-event races.

### 3. Windows Native Platform Bridge (底层系统接口与兼容策略)

- **Capture & DPI**: Manifest declares `PerMonitorV2`. Primary snapshot uses DXGI Desktop Duplication with automatic fallback to WGC / GDI BitBlt (handling dual-GPU laptops). Window list uses `EnumWindows` + `DwmGetWindowAttribute(DWMWA_EXTENDED_FRAME_BOUNDS)` while filtering `DWMWA_CLOAKED != 0`, `WS_EX_TOOLWINDOW`, and ScreenMind's own PID. Internal geometry stays in virtual-desktop physical pixels (supporting negative monitor origins).
- **Dual-tier offline OCR & model lifecycle**:
  - Default engine is `Windows.Media.Ocr` (reads installed Windows OCR language packs, reports missing packs clearly).
  - Optional enhanced engine (compact PaddleOCR / RapidOCR multilingual ONNX model run via `ort`) is **never bundled in the base installer**. In Settings → OCR & Translate, users see model size, version, SHA-256 verification state, download progress/cancel, local cache path (`%LOCALAPPDATA%\ScreenMind\models\ocr\`), active engine toggle, and one-click Delete. If the optional model is missing or deleted, recognition gracefully falls back to `Windows.Media.Ocr`.
- **Global hotkeys & conflict state machine**:
  - Dedicated hidden Win32 message-only window runs `RegisterHotKey` for all 8 actions (no admin required).
  - State machine tracks each action as `registered | systemConflict | internalConflict | invalidCombo | disabled`. Any conflict emits a structured notification event to show an immediate non-blocking alert Banner/Toast and highlights the conflicting row in Settings → Shortcuts with one-click rebind.
- **Non-activating clipboard & UIPI fallback**:
  - Uses `WS_EX_NOACTIVATE | WS_EX_TOPMOST | WS_EX_TOOLWINDOW` + `SetWinEventHook(EVENT_SYSTEM_FOREGROUND)` to track the previous foreground `HWND`.
  - Uses event-driven `AddClipboardFormatListener` (`WM_CLIPBOARDUPDATE`) and `GetClipboardSequenceNumber()` for loop-free self-write suppression.
  - Filters sensitive formats (`ExcludeClipboardContentFromMonitorProcessing`, `CanIncludeInClipboardHistory`, `Clipboard Viewer Ignore`) and blacklisted owning executables.
  - Single-click paste waits for modifier release, restores focus to `prevHwnd`, and synthesizes `Ctrl+V` via `SendInput`. If UIPI blocks injection into an elevated window, degrades cleanly to copy-only + explanatory Toast.
- **Secrets & OAuth storage**: Short secrets live in Windows Credential Manager (`CredWriteW` / `CredReadW` / `CredDeleteW`); large OAuth token bundles are encrypted via current-user DPAPI (`CryptProtectData`). No plaintext secrets ever enter settings JSON, SQLite, or logs.
- **Glass materials**: Win11 22H2+ uses `DwmSetWindowAttribute(DWMWA_SYSTEMBACKDROP_TYPE)` (Acrylic/Mica) + rounded corner preference; Win10 1903–Win11 21H2 uses `SetWindowCompositionAttribute(ACCENT_ENABLE_ACRYLICBLURBEHIND)`. Disabling OS transparency or unsupported builds smoothly fall back to high-contrast tinted translucent fills.
- **Screen recording & Win10 1903 compatibility**:
  - Capture uses WGC (`Direct3D11CaptureFramePool`, 30/60fps); system audio uses driverless WASAPI Loopback (`48kHz` stereo); mic uses independent WASAPI capture; `QueryPerformanceCounter` drives monotonic pause/resume retiming across all 3 tracks.
  - On **Win10 2004+ / Win11**: enables `IsBorderRequired = false` (no yellow border) and `SetWindowDisplayAffinity(hwnd, WDA_EXCLUDEFROMCAPTURE)` on border, countdown, and HUD panels while keeping live brush and ripple/keystroke overlays capturable.
  - On **Win10 1903 (Build 18362–18363)**: detects build version, automatically hides/shifts border Chrome outside the capture rect during recording, warns cleanly in Capabilities & Permissions about the system yellow frame limitation, and keeps recording functional.
  - Export uses Media Foundation `IMFSinkWriter` (probing hardware H.264/HEVC MFT with automatic software fallback; disabling HEVC cleanly if system codec/extension is absent), Direct2D/`wgpu` offscreen beautification, and streaming static-frame-dedup GIF encoding.
- **Zero-key 9-engine web search**: Hidden isolated WebView2 worker executes the exact 9-engine JS extraction logic and Chinese vertical intent router (360 / WeChat / Zhihu / Toutiao promotion + auto-fallback; `25s` per-engine / `45s` total timeout).
- **MCP subprocess safety**: STDIO child processes attach to a Win32 Job Object configured with `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE` so app exit or crash guarantees zero orphan children.
- **Tray & taskbar dynamic icons**: Converts rendered 6-theme × 2-logo vector frames to Win32 `HICON` handles and updates both tray (`Shell_NotifyIconW`) and open windows (`WM_SETICON`) live.

### 4. Data & Schema Parity (持久化与 Schema 1:1 对齐)

SQLite WAL (`journal_mode = WAL`, `foreign_keys = ON`, `synchronous = NORMAL`, `busy_timeout = 5000`, `PRAGMA user_version = 1`) keeps **exact 5-table parity** with macOS:

```sql
-- 1. clipboard_items (14 columns + 2 indexes)
id TEXT PRIMARY KEY,
content_type TEXT NOT NULL,           -- 'text'|'image'|'code'|'link'|'file'|'rtf'
content_hash TEXT NOT NULL UNIQUE,    -- SHA-256 dedup key
text_content TEXT,
ocr_text TEXT,
media_path TEXT,                      -- media/clipboard/<uuid>.png
thumb_path TEXT,                      -- media/clipboard/<uuid>.jpg (<=160px)
source_app_id TEXT,                   -- exe path / app id
source_app_name TEXT NOT NULL DEFAULT '',
meta_summary TEXT NOT NULL DEFAULT '',
is_pinned INTEGER NOT NULL DEFAULT 0,
copy_count INTEGER NOT NULL DEFAULT 1,
created_at INTEGER NOT NULL,
last_used_at INTEGER NOT NULL

-- 2. clipboard_fts (external content FTS5 trigram + 3 sync triggers; LIKE fallback for <3 chars)
USING fts5(text_content, ocr_text, source_app_name, content='clipboard_items', content_rowid='rowid', tokenize='trigram')

-- 3. ai_conversations (7 columns)
id, title, provider_id, model_name, is_pinned, created_at, updated_at

-- 4. ai_messages (7 columns; reasoningContent stored inside attachments_json envelope)
id, conversation_id REFERENCES ai_conversations(id) ON DELETE CASCADE,
role, content, attachments_json, citations_json, created_at

-- 5. ai_prompts (6 columns; seeded with 4 built-in templates)
id, name, icon, prompt_body, sort_order, is_builtin
```

### 5. Dual-Platform Isolation, Sync & Distribution

- All Windows code, Cargo workspace, frontend, tests, and packaging scripts reside strictly under `windows/`, completely isolated from macOS root directories (`Package.swift`, `Sources/`, `Resources/`, `Tests/`, `scripts/`).
- Per project governance, any shared feature, UI/UX, theme token, logo, copy, Schema, AI/search/MCP, or settings change **must be synchronized across both macOS and Windows** with synchronized verification (explicitly listing pending cross-OS commands when running on a single OS).
- **Distribution targets**: (1) Primary **NSIS `.exe` installer** (non-admin per-user option, WebView2 bootstrapper), (2) **Portable `.zip`**, (3) Optional future **MSIX** package, all accompanied by `.sha256` checksums.

---

## Testing Decisions

- **What makes a good test**: Exercise only public external behavior at module boundaries using deterministic pure inputs, temp directories, and mock HTTP/OS traits—never test private helpers or live external websites/APIs in automated suites.
- **Preferred highest-level test seams** (minimal seam count across the Windows codebase):
  1. **`screenmind-core` seam**: Theme palette parity & contrast invariants, `AppSettings` round-trip & backward-compatible decode, hotkey conflict state machine (internal duplicate + simulated OS collision), dual-mode export path resolution, Credential/DPAPI round-trip (scoped test targets), shared layout math (`SplitPane`, `Clipboard`, `CompactPopover`, `Tooltip`, `Scrollbar`, `Zoom`).
  2. **`screenmind-storage` seam**: Ephemeral temp-directory SQLite v1 migration idempotency, SHA-256 upsert & `copy_count`, FTS5 trigram + `<3` char `LIKE` retrieval (CJK + ASCII), retention pruning protecting pinned items, 30s TOCTOU orphan media cleanup.
  3. **`screenmind-capture` seam**: Multi-monitor mixed-DPI coordinate mapping, window cloaked/shadow/self filtering, 8-tool annotation document + 60-step undo/redo, debounced wheel routing, synthetic-frame vertical/horizontal scroll stitching (sticky-bar dedup), smart seam image splitting & PDF output.
  4. **`screenmind-ocr` seam**: Markdown-aware line-break merging, whitespace cleanup, 7-engine selection URL builder, and opt-in ONNX model manager state machine (missing/downloading/hash-verified/fallback/delete using local temp fixture & mock downloader).
  5. **`screenmind-clipboard` seam**: Privacy format & exe blacklist rejection, self-write sequence-number suppression, 6-type classification, serial OCR queue generation-based cancellation, AI context builder.
  6. **`screenmind-ai` seam**: Mock HTTP SSE/NDJSON fixtures for all 6 providers (including malformed frames), inline Qwen3 XML & Hermes JSON `<tool_call>` parsing, 9-engine vertical intent routing & fallback order, MCP JSON-RPC framing across 3 transports, safety classifier read/write gate, OAuth 2.1 PKCE generation, `mcp.json` import secret stripping, Whisper 16kHz PCM16 WAV framing & silence auto-stop.
  7. **`screenmind-recorder` seam**: `TimelineDocument` split/trim/exclude/restore/auto-skip/last-segment protection, QPC pause retiming across 3 tracks, output size estimator, and synthetic-frame integration export to real MP4/GIF files.
  8. **Frontend (`windows/ui` Vitest) seam**: 6-theme token completeness vs macOS palette, bilingual dictionary key parity (`zh-Hans` / `en`), Markdown table TSV/MD exporter, slash command filter, and smart auto-scroll state reducer.
  9. **Manual / Real-Machine Acceptance Seam**: Clean Win11 (and Win10 1903/2004 VM check) covering tray four-edge positioning, mixed-DPI capture, `Space` Pin re-edit, non-activating click-to-paste (normal + elevated UIPI app), hidden WebView2 search, live MCP approval, WGC/WASAPI recording exclusion & audio sync, and NSIS/portable install smoke test.
- **Prior art**: Mirrors the 137 Swift Testing cases across 30 suites in macOS `Tests/` (`ScreenMindCoreTests`, `ScreenMindStorageTests`, `CaptureEngineTests`, `OCREngineTests`, `ClipboardEngineTests`, `AIEngineTests`, `RecorderEngineTests`).

---

## Out of Scope

- Cloud user accounts, cross-device sync, or telemetry servers;
- Bundling heavy offline OCR ONNX models (~18 MB+) inside the base Windows installer (kept strictly opt-in in Settings);
- Native WebM (VP9/AV1) video encoding in v1 (keeps zero FFmpeg/GPL dependency; MP4 H.264/HEVC, MOV, and GIF cover v1);
- Linux desktop support;
- Auto-updater service in v1 (manual installer/portable releases with SHA-256 checksums);
- Modifying macOS runtime code in `Sources/` during initial Windows scaffolding (unless a real shared spec bug is discovered, in which case dual-platform sync rules apply).

---

## Further Notes

- **Authoritative references**: Detailed API mapping and Phase 0–5 rollout live in [windows-architecture.md](../docs/architecture/windows-architecture.md); rationale is captured in [ADR-0006](../docs/adr/0006-windows-tauri2-rust-architecture.md); permanent privacy and dual-platform sync mandates live in [AGENTS.md](../AGENTS.md).
- **Local environment prerequisite**: Before executing Phase 0 scaffolding, install `Rust (rustup)` (MSVC toolchain) and `Visual Studio 2022 C++ Build Tools` (with Windows 10/11 SDK). `Node.js v24.14.0`, `Python`, `winget`, and `Microsoft Edge WebView2 Runtime` are already present on the current machine.
## 7. Implementation Parity Status (F1–F6 Completed)

All functional parity milestones **F1–F6** against macOS `main` (`Sources/` 8 engines) and the Windows UI Blueprint have been implemented under strict directory isolation (`windows/`):

| Phase | Scope Delivered | Key Verification Coverage |
|---|---|---|
| **F1** | Global native export (`win32_shell.rs`: Quick Save / Save As / WIC JPEG / Explorer Reveal / Recycle Bin), `CF_DIB`+`PNG` & `CF_HDROP` clipboard with self-write echo guard, `ExtractIconExW` app icons, WASAPI mic enumeration & live RMS, real 11-tab persisted Settings & Win32 hotkey hot-rebind | `screenmind-core` (9 tests), `win32_shell` WIC JPEG + unique path test, `screenmind-clipboard` `CF_DIB`+`CF_HDROP` tests |
| **F2** | `AnnotationEngine.ts` (8 vector tools, true Gaussian blur & pixel mosaic, 10-font inline rich text, dual-mode partial/whole eraser, 60-step Undo/Redo, wheel stepper, zero-IPC `11×11` loupe, lossless composite PNG output), full 18-item `PinWindow` actions + real Win32 geometry sync + `Space` inline re-annotation | `annotation.test.ts` (4 tests), `screenmind-capture` (12 tests) |
| **F3** | Real mouse-pass-through scroll capture (`SendInput` wheel + masked `ScrollStitcher`), Smart Seam low-entropy blank-margin cut detector, exact (`px`/`%`) & grid tile slicer with overlap, real multi-page PDF & batch PNG slice export, and `LongImageStudio` Edit + write-back to OCR / SuperClipboard | `screenmind-capture` Smart Seam + Grid/Exact/Overlap + PDF tests |
| **F4** | 4-protocol multimodal image payloads (OpenAI/Claude/Gemini/Ollama), cancellable streaming `AgentLoop` (`ai_agent_chat`), suspended MCP write-tool approval (`respond_mcp_approval`), STDIO + HTTP/SSE `execute_mcp_tool`, 127.0.0.1 OAuth 2.1 PKCE, VLM OCR streaming write-back, SQLite `ai_conversations`/`ai_messages`/`ai_prompts`, 14-engine Web Search, and `ActiveWindowAI` lossless handoff to Split | `screenmind-ai` (14 tests), `screenmind-storage` (5 tests), `screenmind-ocr` (5 tests) |
| **F5** | `SuperClipboardWindow` real `.exe` icons, `clear_all_clipboard`, real bitmap copy/paste, dual-mode export & image edit write-back; real 3-stage Recorder (`WasapiLoopbackCapture` + `WasapiMicStereoCapture` stereo mixing, `RecorderLiveOverlayWindow` capturable brush, real RMS HUD, raw-frame retention, timeline playhead split/trim/exclude/undo, frame extraction, hardware Media Foundation MP4 H.264/HEVC/MOV & GIF dedup export + `CF_HDROP` copy, 2-tier Recycle Bin; `export_demo_recording` removed) | `screenmind-recorder` (12 tests), `app.test.tsx` Stage 8 multi-segment & zero-native-control assertions |
| **F6** | Zero-stub static audit (`export_demo_recording` = 0, zero native `<select>`/`<datalist>`/`checkbox`/`title`), Release portable bundle (`windows/dist/ScreenMind-Portable/ScreenMind.exe` + `.zip` + `.sha256`), and Windows 11 live runtime verification | Full Rust workspace (`72` tests, 0 warnings) + Vitest (`28` tests) + Vite production build |
