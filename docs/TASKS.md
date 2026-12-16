# 当前开发任务与进度（Tasks）

> 里程碑总览见 [ROADMAP.md](ROADMAP.md)；产品总纲与 5 份子 PRD 见 [PRD.md](PRD.md)；架构总览见 [ARCHITECTURE.md](ARCHITECTURE.md)。

## 已完成（M0 + Phase 1 骨架 + 全局架构设计）
- [x] 初始化本地 Git 仓库、SwiftPM 多模块工程与打包签名脚本（`scripts/bundle-app.sh`、`scripts/run.sh`）
- [x] 定稿 5 页交互原型、双主题与双定稿 Logo（G1 / S3）、UI 规范与全套总纲/子 PRD（`ab31a73`）
- [x] **子 PRD 01（底座）**：在 `ScreenMindCore` 完成双主题 Token（`AppTheme` / `ThemePalette`）、`AppSettings` + `SettingsStore`、`KeychainStore`、`HotKeyManager`（`Carbon` 全局热键）、`PermissionChecker` 与 `ExportDestinationManager`
- [x] **全引擎接口预留**：为 `ScreenMindStorage`、`CaptureEngine`、`OCREngine`、`ClipboardEngine`、`AIEngine`、`RecorderEngine` 预留清晰可编译的协议接口与桩实现
- [x] **子 PRD 01（壳层 UI）**：在 `ScreenMindApp` 实现 `LSUIElement` 菜单栏 `18pt` 模板图标、`312pt` Control Center `NSPopover`、G1 / S3 双主题矢量图标、`790pt` 10 项分组偏好设置窗口与 `AppCoordinator`
- [x] **全局架构与规划定稿**：完成系统架构（`ARCHITECTURE.md`）、技术选型（`tech-stack.md`）、模块与公共能力（`module-design.md`）、数据模型（`data-model.md`）、4 份 ADR（`docs/adr/`）、开发指南（`development-guide.md`）与依赖驱动路线图（`ROADMAP.md`）

---

## 已完成：Phase 2（子 PRD 02 — 截图选区、双层标注工具条与无边框贴图 Pin）

- [x] **T1：公共底座补全、模块接缝升级与 `TASKS.md` 细化**
  - [x] 在 `ScreenMindCore` 补全 `AppLogger`（按模块 `os.Logger`）与 `ScreenMindError`
  - [x] 在 `Package.swift` 为 `CaptureEngine` 链接 `AppKit`/`CoreImage`/`ScreenCaptureKit`/`UniformTypeIdentifiers` 并注册 `CaptureEngineTests`
  - [x] 升级 `CaptureModels` / `CaptureService` 对外契约并在 `ClipboardManaging` 补齐 `ingestCapturedImage` 接缝
  - [x] 验证 `swift build` 与 `scripts/test.sh`（Swift Testing，6 项基线测试全绿）通过
- [x] **T2：多屏 `ScreenCaptureKit` 快照、坐标换算、窗口智能吸附与像素取色**
  - [x] 实现 `CoordinateMapper`（AppKit ↔ Quartz 多屏坐标与 Backing Scale 像素裁剪换算）
  - [x] 实现 `WindowHitDetector`（可见窗口 z-order 筛选与鼠标悬停吸附）
  - [x] 实现 `PixelColorSampler`（像素取色 `HEX`/`RGB` 与放大镜子图采样）
  - [x] 实现 `ScreenSnapshotter`（多显示器原生 Retina 快照 + 活动窗口捕获）并接入 `CaptureService`
  - [x] 完成 T2 单元测试（多屏/副屏负坐标/2x 裁切/窗口命中/取色格式）
- [x] **T3：8 种矢量标注引擎、撤销重做栈、滚轮防抖与 2x Retina 离屏合成器**
  - [x] 实现 `AnnotationModels`（形状/线箭 5 线型/画笔/荧光笔/毛玻璃高斯模糊与马赛克/步骤标/文字/双模式橡皮擦）
  - [x] 实现 `AnnotationDocument`（暂态二次选中编辑、位移缩放改色、整条/局部擦除、`⌘Z/⇧⌘Z/清空` 撤销栈、步骤号自增重置、滚轮缩放选中图形）
  - [x] 实现 `WheelStepperFilter`（触控板滚轮累加阈值与惯性防抖，线宽 `1–18px` / 橡皮擦默认 `8px` 范围 `3–48px`）
  - [x] 实现 `AnnotationRenderer`（线程安全 `NSLock` 模糊缓存、2x Retina 合成、`CIGaussianBlur` 预缓存无灰块、矢量独立透明层局部擦除不伤底图、极细矩形圆角安全防护）
  - [x] 完成 T3 单元测试（含真实像素级局部擦除底图完整性、模糊合成与极细矩形安全回归测试）
- [x] **T4：多屏全屏选区覆盖层、8 控制点微调与像素放大镜取色 UI**
  - [x] 实现多屏 `SelectionOverlayPanel`（`.screenSaver` + `canJoinAllSpaces` + `fullScreenAuxiliary`）与 `SelectionOverlayController`（跨屏切换隔离与未确认不弹工具条）
  - [x] 实现 `SelectionCanvasView`（暗色遮罩挖空、窗口吸附高亮、8 控制点缩放、方向键 1px 微调、顶部 `W × H` 尺寸气泡、`Esc`/右键取消、`mouseExited` 清理）
  - [x] 实现 `MagnifierLoupeView`（像素放大镜、实时 `HEX`/`RGB` 切换、`C` 复制色值、`⌃⌘C` 独立取色模式）
  - [x] 打通 `⌃⇧⌘A` 重复上次选区恢复
- [x] **T5：Snipaste 双层悬浮工具条、调色板、原地文字与全局 `ToastHUD`**
  - [x] 实现单行 12pt 圆角主工具条（4 大分组、触底自动翻转防出屏、双模式保存 `⌘S`+`▾`、独立复制 `⌘C`、完成 `✓`、`canBecomeKey=false` 防抢焦点）
  - [x] 实现单行可折叠二级动态属性条（固定 `68pt × 24pt` 纯单圆点防抖滚轮指示器、3pt 单次撤销透明度滑块、步骤标字号、5 预设色）
  - [x] 实现 `ColorPalettePopoverView`（18 精选色 + 系统任意取色器 + HEX 输入）与右侧防裁切定位
  - [x] 抽取跨模块共享 `AnnotationCanvasInteractor`（画布内原地无框文字输入、二次选中唤起属性条、双模式深墨黑 `#1D1D1F` 实线/虚线橡皮擦光标）
  - [x] 实现跨模块共享 `ToastHUD`
- [x] **T6：无边框桌面贴图、`Space` 原地无遮罩二次标注与 5 组右键菜单**
  - [x] 实现 `PinImageTransformer`（90° 旋转、水平/垂直翻转、灰度滤镜、缩放与缩略图尺寸换算）及 3 项像素级单元测试
  - [x] 实现 `PinWindowManager`（多贴图管理、`activePinCount` & `clickThroughCount` 同步、`⌥⌘P` 批量显隐、菜单栏恢复穿透贴图、剪贴板新建与文件替换）
  - [x] 实现 `PinnedImagePanel` / `PinPanelContextActions` & `PinnedImageCanvasView`（无边框阴影、拖拽、滚轮缩放 `35%–200%` + HUD、`⌥/⇧+滚轮` 透明度 `25%–100%`、双击关闭、`⇧+双击` 缩略图、鼠标穿透 `⌥⌘T` + 屏幕内钳制退出胶囊）
  - [x] 实现左键聚焦按 `Space` 原地无全屏暗色遮罩二次标注与再按 `Space` 2x 合成保存（`Esc` 逐级退出工具，编辑期锁定贴图缩放防变形）
  - [x] 实现 `PinContextMenuBuilder`（完整 5 组级联原生毛玻璃 `NSMenu`：输出/OCR/AI、显示行为、缩放/透明度滑块/图像旋转翻转灰度重置、资产管理、生命周期与只读尺寸锁定）
- [x] **T7：全链路联调、自动化测试、Code Review、打包输出与验收交付**
  - [x] 在 `AppCoordinator` 替换 `⇧⌘A` / `⌥⌘P` / `⌃⇧⌘A` / `⌃⌘C` 为真实编排，支持聚焦贴图响应 `⇧⌘O`/`⌥⌘A`、接入双模式保存、剪贴板入库接缝与 OCR/AI/录屏交接回调
  - [x] 迁移全量测试至 Swift 6 原生 `Testing` 框架并新增 `scripts/test.sh`，完成 `20/20` 全绿回归测试（覆盖 8 个 Suite）
  - [x] 完成双轴 Code Review（Standards + Spec），修复全部高优缺陷与代码重复
  - [x] 通过 Debug + Release（`3.8 MB` 原生 `arm64`）生产构建、代码签名校验与实机启动冒烟测试
  - [x] 输出最终 Mac 软件至 `.output/ScreenMind.app`，同步 `docs/PROJECT_STRUCTURE.md`、`docs/guides/development-guide.md`、`CHANGELOG.md` 并完成本地 Git 提交

---

## 已完成：Phase 2C + Phase 4（子 PRD 03 完整闭环 — 双栏 OCR、Pi 风格纯 Swift 6 多模态 AI、翻译对照、联网检索、原生 MCP 与抓窗口问 AI）

> 架构决策见 [ADR-0005](adr/0005-pi-style-swift-ai-harness-and-mcp.md)；详细规格与任务拆解见 `.scratch/sub-prd-03-ocr-ai-mcp/spec.md`。

- [x] **T1：`ScreenMindCore` 扩展（`#if DEBUG` LocalProxy 隔离 / Keychain MCP 凭据 / 领域错误）与 `ScreenMindStorage` SQLite3 WAL v1 底座**
  - [x] 升级 `Package.swift` 链接 `Vision` 及测试目标依赖
  - [x] 在 `AppSettings` 落地 `#if DEBUG` 与 `Release` 默认端点隔离（ADR-0004）、自定义搜索引擎模板、翻译语言与双栏几何持久化
  - [x] 扩展 `KeychainStore`（MCP 环境变量密钥）与 `ScreenMindError`（OCR / AI / 搜索 / MCP 错误）
  - [x] 在 `ScreenMindStorage` 落地 SQLite3 WAL + `PRAGMA user_version` v1 线性迁移（5 表 + FTS5 `trigram` 同步触发器 + 4 条内置快捷指令种子 + `media/ai/` 附件托管）
  - [x] 补全 `ScreenMindCoreTests` 与 `ScreenMindStorageTests`（TDD 全绿）
- [x] **T2：`OCREngine` Apple Vision 离线识别与纯函数文本管线**
  - [x] 移除 `OCREngine` 中的 VLM 网络耦合，严格保持离线纯净度（ADR-0003）
  - [x] 实现 `VNRecognizeTextRequest`（`.accurate`、简繁中/英/日/韩自动检测）与行块坐标/耗时统计
  - [x] 实现 `OCRTextProcessor`（智能段落断行合并与恢复、空白清理、关键词提取与多搜索引擎 URL 构造器）
  - [x] 补全 `OCREngineTests`（合成中英文图像真实 Vision 识别 + 文本管线单测）
- [x] **T3：`AIEngine` Layer 1（Pi 风格 `ProviderGateway` & `SSEParser`）与 Layer 3（`WebSearchService`）**
  - [x] 实现零依赖 `SSEParser` 与 4 家原生流式适配器（OpenAI 兼容/LocalProxy、Anthropic Claude、Google Gemini、Ollama）
  - [x] 支持 `GET /v1/models` 模型自动拉取、多模态 Base64 图片、`reasoning_content`/`thinking_delta` 推理流与 `tool_calls` 增量拼装
  - [x] 实现 `WebSearchService`（Tavily / Perplexity Sonar / Brave / SearXNG / MCP 搜索）与 `[1][2]` 引用角标生成
  - [x] 补全 `AIEngineTests`（`URLProtocol` Mock 全协议流式单测与联网解析单测）
- [x] **T4：`AIEngine` Layer 4（零依赖原生 MCP 客户端）与 Layer 2（Pi 风格 `AgentLoop` / 翻译 / VLM）**
  - [x] 实现 `StdioMCPTransport`（进程级同步强回收防孤儿进程）与 `StreamableHTTPMCPTransport`（`Mcp-Session-Id` + JSON/SSE 双兼容）
  - [x] 实现 `MCPConfigStore`（`mcp-servers.json` + 标准 `mcp.json` 导入并自动剥离敏感键转存 Keychain）与写入类工具判定器
  - [x] 实现 Pi 风格透明事件流 `AgentLoop`（`ToolApprovalGate` 只读放行/写入确认、轮次上限、协作取消）、`TranslationService` 与 `VLMOCRService`
  - [x] 补全 `AIEngineTests`（真实子进程 STDIO 握手与退出同步回收验证、HTTP MCP、`mcp.json` Keychain 剥离、`AgentLoop` 门禁批准/拒绝/取消测试）
- [x] **T5：`ScreenMindApp` 1:1 严格等宽双栏工作台与左栏 OCR 全套交互**
  - [x] 实现 `OCRAISplitWindowController`（`1080pt` 默认 / `920pt` 最小、`32%–68%` 拖拽中线、顶栏分段器中缝与分割线像素级锁死同步跟随、设置平滑切换与置顶）
  - [x] 实现共享原生 `NativeMarkdownView`（标题/列表/表格/带一键复制代码块）
  - [x] 实现 `LeftOCRWorkbenchView`（38pt 等高防溢出单行工具栏、三视图、断行合并、清空格、字号、TTS、`⌘F` 页内查找、原图抽屉、划词多引擎搜索、双模式 `.md/.txt` 导出、VLM 增强按钮与底部状态条）
- [x] **T6：`ScreenMindApp` 右栏流式 AI 问答 / 翻译对照与偏好设置联调升级**
  - [x] 实现 `RightAIChatPaneView`（可折叠思考过程、流式 Markdown、`[1][2]` 可点击引用角标、MCP 工具状态卡与防挂起原生写入确认弹窗、4 枚快捷指令与增删改管理、历史会话切换、带真实应用图标的最近 5 条剪贴板引用上弹浮层）
  - [x] 实现 `RightTranslationPaneView`（翻译引擎切换/源目标语种互换/翻译风格/流式译文/TTS/复制/重译）
  - [x] 升级 `SettingsWindowView`（大模型各服务商独立配置/真实拉取模型与连通性测试、MCP 服务器增删改启停与 `mcp.json` 导入、搜索 SearXNG 与自定义划词模板、OCR 翻译默认项）
- [x] **T7：`⌥⌘A` 抓活动窗口悬浮 AI 卡片、全链路联动、本机 LocalProxy 实测、Code Review 与 `.output` 交付**
  - [x] 在 `SelectionOverlayController` 增加 `.ocrCapture` 松手直识模式，实现自适应高度 `ActiveWindowAIController`（支持「展开至双栏问答 ↗」无损迁移）
  - [x] 在 `AppCoordinator` 打通 `⇧⌘O`、`⌥⌘A`、截图/贴图 OCR/AI 回调与退出时 STDIO MCP 子进程同步全量清理
  - [x] 完成全量 TDD 回归测试（84/84 通过）、本机 LocalProxy（`http://127.0.0.1:8000/v1` + `openai/gpt-4o`）真实多模态/推理/VLM/翻译实测与双轴 Code Review 缺陷清零
  - [x] 打包 Release 版本至 `.output/ScreenMind.app`、签名与启动冒烟验证，同步 `docs/PROJECT_STRUCTURE.md` 与 `CHANGELOG.md`

---

## 已完成：Phase 3（子 PRD 04 完整闭环 — 超级剪贴板、后台图片 Vision OCR、SQLite FTS5 隐私记忆库 + 三项 UI 体验缺陷修复）

> 详细规格与验收清单见 `.scratch/sub-prd-04-super-clipboard/spec.md`。

- [x] **T1：`ScreenMindStorage` 剪贴板扩展与 `ClipboardEngineTests` 注册**
  - [x] 在 `Package.swift` 为 `ClipboardEngine` 链接 `AppKit`/`ApplicationServices`/`CoreGraphics`/`ImageIO`/`UniformTypeIdentifiers` 并注册 `ClipboardEngineTests`
  - [x] 拆出 `SQLiteStore+Clipboard.swift`，扩展 `ClipboardFilterKind` SQL 下推筛选、`fetchClipboardItem(id:/byContentHash:)`、`updateClipboardOCRText`（触发 FTS5 同步）、`setClipboardPinned`、`recordClipboardCopyUsage`、`saveClipboardMedia(pngData:thumbJPEGData:)` 与带 30s TOCTOU 保护窗的 `sweepOrphanedClipboardMedia`
  - [x] 补全 `ScreenMindStorageTests` TDD 覆盖
- [x] **T2：`ClipboardEngine` 隐私过滤、内容分类、缩略图与 `0.35s` 轮询器**
  - [x] 实现 `ClipboardPrivacyFilter`（拦截 `ConcealedType`/`TransientType`/`AutoGeneratedType`/`1Password`/`password-manager`/`com.screenmind.internal` 及大小写无关黑名单 Bundle ID）
  - [x] 实现 `ClipboardContentClassifier`（`image`/`file`/`link`/`code`/`rtf`/`text` 分类、Finder 文件图标避让与 `SHA-256` 去重哈希）与 `ClipboardImageProcessor`（PNG 归一化 + `≤ 160px` JPEG 缩略图）
  - [x] 实现 `PasteboardReading` 接缝与 `PasteboardPoller`（`0.35s` 轻量轮询、自写 `changeCount` 防回环抑制）与 `ClipboardEngineTests`
- [x] **T3：`ClipboardEngine` 后台串行 Vision OCR 队列、自动粘贴降级、定时清理与纯几何/上下文算法**
  - [x] 实现 `BackgroundImageOCRQueue`（`.utility` 单并发队列 + monotonic `generation` 防取消重入竞态）、`AutoPastePerformer`（`AXIsProcessTrusted` 权限检测 + `CGEvent` `⌘V` + 无权限优雅降级）、`ClipboardRetentionScheduler`（启动 `+10s` + 每 `6h` 自动清理）
  - [x] 实现 `SuperClipboardLayoutMath`（`480pt ↔ 960pt` 左栏零跳动防出屏）与 `ClipboardAIContextBuilder`（多选 N 条合并结构化上下文与主图提取）
  - [x] 在 `ClipboardEngineTests` 完成含真实离线 `OCRService` 合成中英文 PNG 识别入库→FTS5 搜出及取消竞态回归测试
- [x] **T4：三大实机 UI 缺陷 + `</>` 代码块空白修复**
  - [x] **消除悬浮工具条下方灰影**：关闭 `FloatingToolbarPanel.hasShadow` 并移除 `AnnotationToolbarView` / `AnnotationPropertyBarView` 向下外扩 `.shadow(...)`
  - [x] **贴图 `Space` 原地编辑工具条 100% 对齐截图完整 4 组**：统一 `AnnotationToolbarView`，并在 `PinnedImagePanel` / `PinPanelContextActions` / `PinWindowManager` 完整打通先合成新标注再执行克隆新贴图、长截图提示、录屏选区交接、OCR、AI、双模式保存（含快捷键 `⌘S`/`⇧⌘S`）、复制（`⌘C`）与保存返回
  - [x] **全局零裁切黑色悬浮 Tooltip**：落地 `FloatingTooltipLayoutMath`（含右对齐 `.trailing`）、`ThemePalette` 提示色 Token 与顶层无焦点穿透 `FloatingDarkTooltipPresenter`（`NSTrackingArea(.activeAlways)` + 即时点击/滚轮防幽灵隐藏），全面覆盖双栏 OCR/AI/翻译、截图工具条、贴图编辑条、抓窗口 AI 与超级剪贴板全图标按钮
  - [x] **修复双栏左栏 `</>` 代码块等宽视图空白**：落地 `OCRTextContainerSpec` 与 `AutoSizingOCRScrollView` 同步非零容器宽高，恢复清晰等宽排版与横纵滚动高亮
- [x] **T5：`ScreenMindApp` 超级剪贴板 `480pt ↔ 960pt` 浮窗、Maccy 来源卡与设置页剪贴板升级**
  - [x] 实现 `SuperClipboardWindowController`（精确 `480pt` / `960pt` 零跳动平滑展开、捕获 `previousFrontmostApp`、防 IME 拼音劫持键盘导航、统一 40pt 顶栏与右对齐 Tooltip）
  - [x] 实现 `SuperClipboardViewModel`（非保留环异步流、隐藏态零重查、单击复制原地刷新不跳行）、`SuperClipboardListView` + `SuperClipboardRowView`（置顶区+分隔线、缓存真实应用图标、微缩图与 `OCR`/`OCR 命中` 徽标、独立复选框/置顶/复制菜单、多选清空与双选项一键清空）、`SuperClipboardDetailView`（`原图 / 图内 OCR 文字` 切换、固定 4 行 Maccy 来源元信息卡与底栏 1 秒联动）
  - [x] 抽取并升级 `SettingsClipboardPaneView`（保留周期、最大条数、可视化 `.app` 选包/手动增删隐私黑名单与「立即清理过期历史」）
- [x] **T6：`AppCoordinator` 全链路闭环、双轴 Code Review、全量回归与 `.output` Release 交付**
  - [x] 抽取 `AppCoordinator+Clipboard.swift`，接通 `⇧⌘V` 超级剪贴板、截图/OCR/VLM 自动复制隐私安全入库、双栏 AI 右栏最近 5 条纯隐私过滤同步、贴图/翻译/多选合并上下文直达双栏 AI，并消除 `shutdown()` 懒加载初始化
  - [x] 完成并行双轴 Code Review（Standards + Spec），清零全部硬规范与并发/交互/隐私缺陷并补充回归测试
  - [x] **实机体验反馈迭代（`c039b19`）**：OCR 左栏新增直达超级剪贴板入口图标、截图 OCR 默认展开原图对照抽屉（上图下文）、双栏顶栏右侧新增 `[◫]`（`⌘I`）右栏展开/收起按钮、落地 `zh-Hans`/`en` 本地化资源包与 `LocalizedOCRTextView` 中英双语右键菜单（设置页外观主题新增简体中文/English 实时切换），并修复旧版翻译目标语种（如 `"英文"`→`"English"`）导致下拉框空白的问题
  - [x] **AI 模型选择器微调**：修复双栏 AI 顶栏与设置页模型下拉按钮双箭头问题，升级为共享可搜索弹窗 `ModelSelectorPopoverView`（自动聚焦搜索框、多关键词/首字母模糊排序高亮、前缀分组浏览、Vision/Reasoning 能力微标、键盘 `↑↓`/`↵`/`Esc` 防 IME 劫持导航与自定义模型一键选用）与 `AIModelSearchFilter` 单测
  - [x] **双引擎 AI 语音输入、极简按钮态与多行快捷键输入框**：在 `AIEngine/Voice/` 落地 Apple 原生实时语音识别（`SFSpeechRecognizer` 端侧离线优先）+ 云端 Whisper `/audio/transcriptions` 双引擎、静音自动停止、麦克风选择与实时试麦；在双栏 AI 与 `⌥⌘A` 抓窗口发送键旁采用无额外顶部语音条的极简圆形按钮（录音态红圆白波纹，点击即停）与 `ComposerMultilineTextView`（回车发送、`⌘+回车` / `⇧+回车` / `⌥+回车` 换行且不劫持中文 IME）；新增独立「语音输入」设置页及系统权限页「语音识别」状态联动
  - [x] **AI 输入框双层重构 + 任务排队与实时引导插队**：将剪贴板引用升级为输入框底栏统一胶囊，解放上方全宽多行输入区；落地 `AITaskQueue` 与 Codex/Antigravity 风格贴顶排队托盘 `QueuedTasksTrayView`，支持流式生成中按回车/快捷指令继续排队、自动顺序消化，并支持一键「↳ 引导」立即暂停当前流并切入插队指令、撤回编辑与移除队列（双栏 AI 与 `⌥⌘A` 抓窗口悬浮窗双端统一）
  - [x] 全套 `./scripts/test.sh` **119/119 通过（27 Suites）**，构建并使用 `ScreenMind Local Dev` 稳定证书签名 Release 版 `.output/ScreenMind.app`，完成实机启动冒烟与文档同步

---

## 已完成：Phase 5 / M4 收官（子 PRD 05 完整闭环 — 区域/全屏录屏、多段剪辑拼接时间轴、GIF/视频硬件导出与原生 DMG 分发）

> 详细规格与 6 张任务票据见 `.scratch/sub-prd-05-screen-recording/spec.md`。

- [x] **T1：`RecorderEngine` 框架配置、领域模型、多段剪辑时间轴与体积预估器**
  - [x] 在 `Package.swift` 为 `RecorderEngine` 链接 `AppKit`/`AVFoundation`/`CoreGraphics`/`CoreImage`/`CoreMedia`/`CoreVideo`/`ImageIO`/`ScreenCaptureKit`/`UniformTypeIdentifiers`/`VideoToolbox` 并注册 `RecorderEngineTests`
  - [x] 实现 `RecordingModels`（比例预设、录制状态、遥测、GIF/视频参数、4 档画面美化底框/留白与 `RecordingManaging` 协议）、`TimelineDocument`（`S` 多段分割、最小 `0.15s` 边界钳制、无损剔除/恢复与末段保护、自动跳段映射、双向时间换算与拼接摘要）与 `RecordingSizeEstimator`
- [x] **T2：`ScreenCaptureRecorder` 原生录屏、系统音与麦克风采集及零漂移暂停/继续**
  - [x] 实现 `RecordingTimestampRetimer`（视频/系统音/麦克风三轨独立单调 PTS + 共享累计暂停偏移，杜绝多轮暂停与双轨音频漂移）、`RecordingRegionGeometry`（多屏 AppKit→ScreenCaptureKit 裁剪与偶数像素对齐）与非隔离 `RecorderMicTapFactory`（规避 Swift 6 `@MainActor` 音频线程陷阱）
  - [x] 实现 `ScreenCaptureRecorder`（排除红框与 HUD 窗口、免虚拟声卡 `SCStreamConfiguration.capturesAudio`、按需授权麦克风采集、`AVAssetWriter` 实时 `.mov` 母版写入与 10Hz 遥测流）并接入 `RecorderService`
- [x] **T3：`FrameBeautifier`、`ClipExporter`（MP4/HEVC/MOV）与帧差去重 `GIFEncoder`**
  - [x] 实现 Metal 加速 `FrameBeautifier`（4 档底框 + `0–48px` 留白 + 圆角/柔影）、`ClipExporter`（`AVMutableComposition` 无损多段拼接、VideoToolbox H.264/HEVC/MOV 硬件编码、`extractFrame(at:)`）与 `GIFEncoder`（缩放、256/128/64 色彩压缩与 24×24 RGB 静止帧去重延迟合并）
  - [x] 在 `RecorderEngineTests` 落地动态合成真实多帧 `.mov` 的离线端到端集成测试，实测验证多段拼接时长、美化尺寸、MP4 H.264 / HEVC / MOV 容器可读性及 GIF 去重体积压缩
- [x] **T4：阶段一录前选区参数覆盖层与阶段二红框/悬浮 HUD/圈注/特效层**
  - [x] 实现 `RecordingSetupOverlayController`（多屏选区覆盖层、全屏/自由/16:9/4:3/1:1 比例锁定、8 控制点缩放、实时 `W × H` 像素读数与无阴影录前参数条）
  - [x] 实现 `RecordingActiveHUDController`（3-2-1 倒计时含全局/局部 `Esc` 取消、不入画红框与 `● REC 00:xx` 徽标、自动扩宽的无阴影悬浮 HUD、可入画临时画笔圈注层含一键清屏及鼠标点击波纹/快捷键气泡特效层）
- [x] **T5：阶段三严格 1:1 等宽录屏回放剪辑与 GIF/视频导出工作台**
  - [x] 实现 `RecordingStudioViewModel`、`RecordingTimelineView`（轨道坐标对齐拖拽定位红线、`S` 分割、边界手柄拖拽、双击/`Backspace` 无损剔除/恢复与自动跳段回放）、`RecordingPlayerPaneView`（实时美化预览 + `F` 全屏沉浸影院模态回放）、`RecordingExportPaneView`（顶置单行快捷条含两档确认 `🗑️` 移入废纸篓浮层与 `✨ 发给 AI 分析`、编码参数卡、美化卡、实时体积预估、复制与双模式拆分导出按钮）与 `RecordingStudioWindowController`（`SplitPaneLayoutMath` 严格 50%/50% 等宽锁死顶栏中缝）
- [x] **T6：`AppCoordinator+Recorder` 全链路闭环、超级剪贴板文件入库、原生 DMG 打包、双轴 Review 与发布**
  - [x] 扩展 `ClipboardService`（`ingestExportedFile` + `copyFileMarkedInternal` 防回环）并补充 `ClipboardEngineTests` 回归验证
  - [x] 落地 `AppCoordinator+Recorder.swift`、菜单栏红点实时计时与录制中快捷暂停/停止条、截图/贴图选区免重框直录、工作台当前帧 Pin/OCR/AI 路由及退出临时母版清理
  - [x] 新增 `scripts/package-dmg.sh`（原生 `hdiutil` UDZO 压缩镜像 + `/Applications` 快捷方式 + SHA-256 校验）
  - [x] 完成并行双轴 Code Review（Standards + Spec），清零时间轴点击/拖拽坐标系、窗口重开快捷键、双轨音频 PTS 碰撞、全屏红框裁切与导出失败挂起等全部缺陷；全套 `./scripts/test.sh` **137/137 通过（30 Suites）**，构建稳定签名 Release 版 `.output/ScreenMind.app` 与 `dist/` DMG 安装包
