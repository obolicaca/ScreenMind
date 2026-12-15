# ScreenMind 模块划分、接口契约与公共能力设计（Module Design）

> **状态**：待评审确认  
> **设计语言**：遵循深模块（Deep Module）原则——小接口（Small Interface）+ 清晰接缝（Seam）+ 高内聚实现（Deep Implementation），避免无意义的薄透传抽象层。  
> **配套文档**：[系统总架构](../ARCHITECTURE.md) · [技术选型](tech-stack.md) · [数据模型](data-model.md) · [产品总纲](../PRD.md)

---

## 1. PRD 与模块映射矩阵（完整覆盖核验）

| 子 PRD | 核心业务职责 | 归属引擎模块 | 归属壳层 UI（`ScreenMindApp`） | 依赖的公共能力 |
| :--- | :--- | :--- | :--- | :--- |
| **总纲 PRD** | 全局视觉/快捷键/双模式导出/跨模块联动 | 全部 Target | `AppCoordinator` | 主题、热键、导出管理器、事件编排 |
| **子 PRD 01** | 菜单栏 Control Center `NSPopover`、双主题与 G1/S3 图标、790pt 10 项设置、热键、Keychain、权限、导出路径 | `ScreenMindCore` | `MenuBar/`、`Settings/`、`Shared/BrandIcons` | 配置、钥匙串、热键、权限、导出管理器、日志 |
| **子 PRD 02** | 多屏截图选区、窗口吸附、放大镜取色、双层标注（含毛玻璃高斯模糊、双模式橡皮擦）、无边框 Pin、`Space` 原地编辑与右键菜单 | `CaptureEngine` | `Overlay/`、`Pin/` | 权限、双模式导出、主题 Token、剪贴板入库事件 |
| **子 PRD 03** | 1:1 等宽双栏 OCR + AI/翻译窗、Vision 离线 OCR、VLM 精校、划词多搜索引擎、多模型 SSE、联网检索、MCP 扩展、`⌥⌘A` 抓窗口问 AI | `OCREngine`、`AIEngine`、`ScreenMindStorage` | `OCRWindow/`、`AI/` | Keychain、双模式导出、SSE 网络、日志、剪贴板轻引用 |
| **子 PRD 04** | 默认折叠 `480pt` ↔ `960pt` 1:1 等宽双栏超级剪贴板、后台监听、隐私过滤、去重计数、图片后台 Vision OCR、FTS5 检索、自动粘贴 | `ClipboardEngine`、`ScreenMindStorage`、`OCREngine` | `Clipboard/` | SQLite+FTS5、媒体磁盘存储、权限（辅助功能降级）、定时清理 |
| **子 PRD 05** | 截图直录与 `⇧⌘R` 独立录屏、录制中标注、1:1 等宽回放剪辑与多段无缝拼接时间轴、全屏影院预览、GIF/MP4 导出、删除与双模式保存 | `RecorderEngine` | `Recorder/` | 权限（录屏/麦克风）、双模式导出、文件移入废纸篓、剪贴板入库事件 |

---

## 2. 模块依赖拓扑与严格单向规则

```mermaid
flowchart BT
    Core["ScreenMindCore\n(主题/配置/Keychain/热键/权限/导出路径/日志)"]
    Storage["ScreenMindStorage\n(SQLite3+FTS5/迁移/媒体清理)"]
    OCR["OCREngine\n(Apple Vision 离线识别)"]
    Capture["CaptureEngine\n(选区/窗口吸附/矢量标注/Pin 渲染)"]
    Recorder["RecorderEngine\n(SCStream 录屏/多段拼接/MP4&GIF 编码)"]
    Clipboard["ClipboardEngine\n(剪贴板监听/隐私过滤/后台 OCR/模拟粘贴)"]
    AI["AIEngine\n(多提供商 SSE/联网搜索/MCP 客户端/VLM)"]
    App["ScreenMindApp\n(AppCoordinator + SwiftUI/AppKit UI 壳层)"]

    Storage --> Core
    OCR --> Core
    Capture --> Core
    Recorder --> Core
    Clipboard --> Core
    Clipboard --> Storage
    Clipboard --> OCR
    AI --> Core
    AI --> Storage

    App --> Core
    App --> Storage
    App --> OCR
    App --> Capture
    App --> Recorder
    App --> Clipboard
    App --> AI
```

### 依赖治理硬规则（Architectural Fitness Rules）
1. **严格有向无环（DAG）**：`ScreenMindCore` 位于最底层，禁止依赖任何业务引擎或存储层。
2. **业务引擎横向零耦合**：
   - `CaptureEngine` **禁止**依赖 `OCREngine`、`ClipboardEngine`、`AIEngine`、`RecorderEngine`；
   - `OCREngine` **禁止**依赖 `AIEngine`（保持纯离线 Vision 零网络依赖；VLM 视觉增强由 `AppCoordinator` 将截图交给 `AIEngine` 执行后回填双栏左栏，避免把 `AIEngine` 传递依赖污染到 `ClipboardEngine`！）；
   - `RecorderEngine` **禁止**依赖 `CaptureEngine` 或 `ClipboardEngine`。
3. **跨引擎联动统一收口在 `ScreenMindApp`（`AppCoordinator`）**：
   - 截图 `✓` 完成 → `AppCoordinator` 同时打开 `PinnedImageWindow` 并调用 `ClipboardEngine.ingestCapturedImage(...)`；
   - 截图工具条点「录屏」 → `AppCoordinator` 读取当前选区 `CGRect + displayID` 后直接调用 `RecorderEngine.startRecording(region:)`；
   - 剪贴板单选/多选「送入 AI」 → `AppCoordinator` 组装上下文并聚焦双栏窗口右栏 AI 对话；
   - 录屏「截当前帧 OCR / 发给 AI」 → `AppCoordinator` 路由至 `OCREngine` / `AIEngine`。
4. **UI 与底层逻辑严格分离**：引擎 Target（`CaptureEngine` 除外中与选区/贴图强绑定的底层 `NSPanel`/渲染）不直接持有全局业务窗口路由；所有弹窗/页面跳转由 `ScreenMindApp` 统一协调。

---

## 3. 核心模块职责与关键接缝（Seams & Contracts）

### 3.1 `ScreenMindCore`（跨模块公共底座）
- **职责**：领域常量、双主题语义 Token、非敏感配置持久化、Keychain 密钥管理、Carbon 全局热键、macOS 权限检测、双模式本地导出路径解析、统一结构化日志与错误类型。
- **关键接口**：
  - `SettingsStore`（`@MainActor ObservableObject`）：应用级只读/可写配置源，严禁存密钥。
  - `KeychainStore`（`Sendable`）：`save / read / delete / hasSecret` 统一接缝。
  - `HotKeyManager`（`@MainActor`）：`register(bindings:handler:)` / `rebind(action:combo:)` / `unregisterAll()`。
  - `PermissionChecker`（`Sendable`）：`currentStatus() -> PermissionSnapshot` + `openSystemSettings(for:)`。
  - `ExportDestinationManager`（`@MainActor`）：`resolveExportFileURL(category:suggestedFileName:allowedContentTypes:settings:overrideMode:) -> URL?` + `pickDefaultDirectory(for:currentSettings:) -> URL?`。
  - `AppLogger`：基于 `os.Logger` 按模块分 category 的日志入口（禁止记录明文密钥与隐私剪贴板正文）。

### 3.2 `ScreenMindStorage`（本地持久化与媒体存储层）
- **职责**：SQLite3 WAL 连接管理、版本化迁移（`PRAGMA user_version`）、FTS5 倒排索引与同步触发器、磁盘图片/缩略图原子写入与孤立文件清理。
- **关键接口（`StorageManaging`）**：
  - 剪贴板记录：`upsertClipboard`（含 SHA-256 去重、`copy_count += 1`、`last_used_at` 刷新）、`updateClipboardOCR`、`searchClipboard(query:filter:limit:)`、`togglePin`、`deleteClipboard(ids:)`、`clearClipboard(includePinned:)`、`pruneExpiredClipboard(retentionDays:maxItems:)`。
  - AI 会话与指令：`saveConversation`、`appendMessage`、`listConversations`、`listPrompts`、`upsertPrompt`。
  - 媒体磁盘：`writeImageAsset(pngData:)`（同时生成缩略图并返回相对路径）、`deleteUnusedMediaFiles()`。

### 3.3 `CaptureEngine`（截图、矢量标注与贴图引擎）
- **职责**：多屏 `ScreenCaptureKit` 快照捕获、窗口 z-order 检测与吸附、像素放大镜与取色、矢量标注模型（8 种工具 + 暂态二次编辑 + `⌘Z/⇧⌘Z` 撤销栈 + 高分辨率 2x 合成）、`CIGaussianBlur` 磨砂隐私打码、无边框 `PinnedImageWindow`（含 `Space` 原地无遮罩二次标注与 5 组右键菜单）。
- **关键接口（`Capturing`）**：
  - 向下接收配置（主题、打码默认模式、上一次选区）；
  - 向上通过 `CaptureActionCallback` 输出结果事件：`didFinish(image:action:)`（`.pinAndCopy` / `.copyOnly` / `.save(mode)` / `.sendToOCR` / `.sendToAI` / `.handoffToRecorder(rect:displayID:)`）。

### 3.4 `OCREngine`（纯本地离线 Vision 引擎）
- **职责**：封装 Apple `VNRecognizeTextRequest`，提供毫秒级中/英/日/韩离线文字识别、智能断行合并算法（纯函数，高可测性）、语种与耗时统计。
- **关键接口（`OCRRecognizing`）**：
  - `recognizeLocal(cgImage:languages:mergeLineBreaks:) async throws -> OCRResult`
  - 保持 **100% 离线零网络依赖**；VLM 增强识别归属 `AIEngine` 提供的 `enhanceOCRWithVLM(imagePNGData:model:)`，由 `AppCoordinator` 编排回填。

### 3.5 `ClipboardEngine`（剪贴板记忆与后台索引引擎）
- **职责**：`0.35s` 轻量轮询 `NSPasteboard.general.changeCount`、隐私标记与黑名单过滤、`SHA-256` 去重、来源应用名称与 Bundle ID 捕获、单并发低优先级后台图片 Vision OCR 队列、模拟 `⌘V` 粘贴（无辅助功能权限时优雅降级为复制）。
- **关键接口（`ClipboardManaging`）**：
  - `startMonitoring()` / `stopMonitoring()` / `ingestCapturedImage(pngData:sourceApp:)` / `search(query:filter:)` / `copyItem(id:)` / `pasteItem(id:plainTextOnly:)` / `delete(ids:)` / `clear(includePinned:)`。

### 3.6 `AIEngine`（多模型、翻译、联网搜索与 MCP 引擎）
- **职责**：统一多提供商流式对话协议、OpenAI Chat Completions（覆盖本机 LocalProxy / DeepSeek / OpenRouter）、Anthropic Claude、Google Gemini、Ollama/LM Studio 适配器、`GET /v1/models` 自动拉取、SSE 容错解析器、联网搜索聚合器（Tavily / Perplexity / Brave / SearXNG）、MCP 客户端（`STDIO` + `Streamable HTTP/SSE` + 写入工具确认门禁）。
- **关键接口**：
  - `AIProvider`（`fetchAvailableModels()`、`streamChat(messages:tools:)`）
  - `MCPClientManaging`（`connectAll`、`listTools`、`invokeTool(confirmationHandler:)`、`importConfig(from:)`）
  - `WebSearchProvider`（`search(query:) -> [SearchCitation]`）

### 3.7 `RecorderEngine`（屏幕录制、剪辑拼接与编码引擎）
- **职责**：`SCStream` 区域/全屏视频 + 原生系统音频 + 麦克风采集、录制中状态控制（暂停/继续/丢弃）、多段分割/剔除时间轴模型（纯值类型状态机，高可测性）、`AVMutableComposition` 无损多段拼接、`AVAssetWriter` (`VideoToolbox` H.264/HEVC/MOV) 与 `CGImageDestination` GIF 编码、画面美化背景合成、已导出文件移入废纸篓。
- **关键接口（`RecordingManaging`）**：
  - `startRecording(options:)` / `pause` / `resume` / `stop() -> RecordedClip` / `estimateExportSize(clip:segments:options:)` / `exportClip(clip:segments:options:destinationURL:progress:)` / `trashExportedFile(at:)` / `discardRecording()`。

---

## 4. 公共能力与基础设施分级建设规划（A / B / C）

避免过早建设用不上的抽象，严格按启用时机分为三级：

### A 级：工程初始化 / Phase 1 必须实现（已完成底座，按评审微调）
| 公共能力 | 所属模块 | 说明 |
| :--- | :--- | :--- |
| 双主题语义 Token 与 G1/S3 矢量图标 | `ScreenMindCore` + `ScreenMindApp` | 全应用所有浮窗统一取色与品牌图标源 |
| 非敏感配置管理（`AppSettings` / `SettingsStore`） | `ScreenMindCore` | 10 项设置持久化与响应式绑定 |
| 密钥安全存储（`KeychainStore`） | `ScreenMindCore` | 唯一合法密钥存储位置 |
| 全局快捷键中心（`HotKeyManager`） | `ScreenMindCore` | Carbon 注册与事件分发 |
| 系统权限检查与引导（`PermissionChecker`） | `ScreenMindCore` | 屏幕录制 / 辅助功能 / 麦克风状态检测与跳转 |
| 全局双模式本地导出管理器（`ExportDestinationManager`） | `ScreenMindCore` | 默认目录 + `NSSavePanel` / `NSOpenPanel` 统一封装 |
| 结构化日志与统一错误体系（`AppLogger` / `ScreenMindError`） | `ScreenMindCore` | 隐私脱敏日志 + 统一用户可读错误提示（Toast/Alert） |

### B 级：首个相关业务模块开发时实现（按需就近落地，再沉淀复用）
| 公共能力 | 引入阶段 | 说明 |
| :--- | :--- | :--- |
| 公共窗口壳层组件（单行 `.titlebar`、1:1 等宽分栏与中轴对齐分段器、右对齐 Tooltip、全局 Toast） | Phase 2（第 1/2 页开发时） | 放 `Sources/ScreenMindApp/Shared/`，被 OCR 窗、录屏工作台、剪贴板窗复用 |
| 后台定时清理调度器（剪贴板过期记录 + 孤立媒体文件清理） | Phase 3（M2 剪贴板） | 放 `ScreenMindStorage`，启动与每 6 小时运行 |
| 统一网络请求与 SSE 流式解析器 | Phase 4（M3 AI 问答） | 放 `AIEngine/Networking/`，供全部 6 类 AI 提供商、联网搜索与 MCP HTTP 复用 |
| 轻量原生 Markdown 渲染与代码块复制视图 | Phase 4（M3 AI 问答） | 放 `ScreenMindApp/Shared/`，供双栏 OCR Markdown 视图与 AI 流式对话共用 |
| 跨模块事件协调（`AppCoordinator` 路由与状态同步） | Phase 2–5 渐进扩展 | 截图→剪贴板、截图→录屏、剪贴板→AI 等跨引擎调用集中编排 |

### C 级：未来有明确需求时再实现（当前严禁提前过度设计）
| 公共能力 | 暂缓原因 |
| :--- | :--- |
| 完整多语言国际化框架（`.xcstrings` 多语包） | 当前面向中文个人与极客用户起步，开源国际化阶段再提取文案表 |
| iCloud / 端到端加密云同步 | 当前定位纯本地优先（Local-First），避免过早引入同步冲突与账号体系 |
| 自动更新框架（Sparkle） | 待 M4 完成签名、公证与 GitHub Releases 管道后再集成 |
| 插件市场 / 第三方脚本扩展引擎 | 已有 MCP 满足外部工具扩展，不再重复造插件沙箱 |
| 遥测/崩溃上报平台（Sentry 等） | 隐私优先本地工具，后续开源仅考虑本地崩溃日志导出 |
