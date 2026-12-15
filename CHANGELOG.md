# Changelog

本文件记录 ScreenMind 的重要版本变更，格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)。

## [Unreleased]

### Added
- **Phase 2C + Phase 4 / 子 PRD 03 完整闭环（双栏 OCR、Pi 风格纯 Swift 6 多模态 AI 问答、翻译对照、联网检索、零依赖原生 MCP 与抓窗口问 AI）**：
  - `ScreenMindCore` & `ScreenMindStorage`：落地 `#if DEBUG` 与 `Release` 默认端点隔离（ADR-0004）、服务商独立 URL/模型记忆、Keychain MCP 环境变量密钥、`SplitPaneLayoutMath` 共享双栏布局数学；落地 SQLite3 WAL + `PRAGMA user_version` v1 线性迁移（5 张完整表 + FTS5 `trigram` 同步触发器 + 4 条内置快捷指令种子 + `media/ai/` 级联清理）。
  - `OCREngine`：移除 VLM 网络耦合保持 100% 离线（ADR-0003）；实现 Apple Vision（`VNRecognizeTextRequest` `.accurate` 中/繁/英/日/韩自动识别）与纯函数 `OCRTextProcessor`（智能段落断行合并与恢复、空白清理、关键词提取及 7 大内置+自定义搜索引擎 URL 模板构造）。
  - `AIEngine`（遵循 ADR-0005 零第三方依赖）：
    - Layer 1 `ProviderGateway` + 共用 `SSEParser`：完整支持 OpenAI 兼容（含本机 LocalProxy `reasoning_content` + `tool_calls` + Base64 多模态 + `/v1/models`）、Anthropic Claude、Google Gemini、Ollama；
    - Layer 2 Pi 风格 `AgentLoop`：透明事件流状态机、零黑盒注入、只读 MCP 自动执行与写入类工具 `ToolApprovalGate` 门禁、协作取消、`TranslationService` 与 `VLMOCRService`；
    - Layer 3 `WebSearchService`：支持 Tavily / Perplexity Sonar / Brave / SearXNG / MCP 搜索与 `[1][2]` 引用角标；
    - Layer 4 零依赖原生 MCP 客户端：`StdioMCPTransport`（含进程级 `StdioMCPProcessRegistry` 退出同步强回收防孤儿进程）、`StreamableHTTPMCPTransport`（`Mcp-Session-Id` + JSON/SSE 双兼容）、`MCPConfigStore`（`mcp.json` 导入并自动剥离敏感凭据至 Keychain）与写入工具安全分类器。
  - `ScreenMindApp`：新增 1:1 严格等宽双栏工作台（`OCRAISplitWindowController`、`LeftOCRWorkbenchView`、`RightAIChatPaneView`、`RightTranslationPaneView`、中轴锁死 `AI 问答 | 翻译对照` 顶栏、共享 `NativeMarkdownView` & `ChatBubbleView` & `MCPWriteApprovalSheet`）、`⌥⌘A` 自适应高度悬浮抓窗口问 AI 卡片（`ActiveWindowAIController`，支持「展开至双栏问答 ↗」无损迁移）、`.ocrCapture` 松手直识模式以及升级后的大模型 / MCP / 搜索 / OCR 偏好设置页。
  - 自动化测试与实机验证：扩展全套 Swift Testing 回归用例至 **84/84 通过（22 Suites）**，完成本机 LocalProxy（`http://127.0.0.1:8000/v1` + `openai/gpt-4o`）实机全链路验证与双轴 Code Review 缺陷清零。
- **Phase 2 / 子 PRD 02（截图选区、双层标注工具条与无边框贴图 Pin）**：
  - `CaptureEngine`：新增多屏 `ScreenCaptureKit` 原生 Retina 快照采集（`ScreenSnapshotter`）、AppKit↔Quartz 多屏坐标换算（`CoordinateMapper`）、窗口 z-order 自动吸附（`WindowHitDetector`）、像素取色与 11×11 放大镜采样（`PixelColorSampler`）、8 种矢量标注引擎与撤销重做栈（`AnnotationModels` / `AnnotationDocument`）、触控板防抖滚轮过滤器（`WheelStepperFilter`）、2x Retina 线程安全毛玻璃模糊与局部橡皮擦无损合成器（`AnnotationRenderer`）、贴图几何/灰度变换（`PinImageTransformer`）。
  - `ScreenMindApp`：新增多屏全屏选区覆盖层（`SelectionOverlayController` / `SelectionCanvasView` / `MagnifierLoupeView`）、Snipaste 风格双层悬浮工具条与调色板（`AnnotationToolbarView` / `AnnotationPropertyBarView` / `ColorPalettePopoverView`）、共享交互器与浮窗提示（`AnnotationCanvasInteractor` / `ToastHUD`）、纯净无边框桌面贴图与 `Space` 原地无遮罩二次标注（`PinWindowManager` / `PinnedImagePanel` / `PinPanelContextActions` / `PinnedImageCanvasView` / `PinContextMenuBuilder`）。
  - `ScreenMindCore` & 工具链：新增 `AppLogger`、`ScreenMindError` 与支持纯 Command Line Tools 运行 Swift Testing 的 `scripts/test.sh`；新增 `Tests/CaptureEngineTests` 覆盖 15 项截图/标注/渲染/贴图回归用例（全套 20/20 通过）。
- **Phase 1 / 子 PRD 01 骨架与全局架构文档**：完成菜单栏 `312pt` Control Center `NSPopover`、G1/S3 双主题图标、10 项分组偏好设置、`KeychainStore`、`HotKeyManager`、`ExportDestinationManager` 与系统架构 / ADR / 依赖路线图文档。
- 初始化 SwiftPM 多模块工程骨架（`ScreenMindCore`、`ScreenMindStorage`、`CaptureEngine`、`OCREngine`、`ClipboardEngine`、`AIEngine`、`RecorderEngine`、`ScreenMindApp`）与 4 个测试目标。
- 添加应用资源配置（`Resources/Info.plist`、`Resources/ScreenMind.entitlements`）与打包启动脚本（`scripts/bundle-app.sh`、`scripts/run.sh`）。
- 建立工程化目录规范、文档导航及 AI Agent 协作配置（`AGENTS.md`、`docs/PROJECT_STRUCTURE.md`、`docs/README.md`、`docs/ROADMAP.md`、`docs/TASKS.md`、`docs/agents/`）。
