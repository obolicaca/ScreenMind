# ScreenMind — 系统架构总览（System Architecture）

> **状态**：待评审确认（已基于总纲 PRD、5 份子 PRD、UI 设计规范与现有 SwiftPM 骨架做全局对齐）  
> **技术基线**：Swift 6（Strict Concurrency）+ SwiftUI + AppKit · macOS 14.0 (Sonoma)+ · 纯 SwiftPM 工程  
> **深度分册**：
> - [技术选型与权衡分析](architecture/tech-stack.md)
> - [模块划分、接口契约与公共能力分级](architecture/module-design.md)
> - [数据模型、SQLite FTS5 与隐私存储](architecture/data-model.md)
> - [架构决策记录（ADR）](adr/README.md)
> - [开发指南与工程规范](guides/development-guide.md)
> - [目录与文件管理权威规范](PROJECT_STRUCTURE.md)
> - [依赖驱动开发路线图](ROADMAP.md)

---

## 1. 系统分层架构

ScreenMind 采用 **四层严格单向依赖架构**（表现与编排层 → 独立业务引擎层 → 持久化层 → 公共基础设施层），杜绝业务引擎间网状耦合：

```mermaid
flowchart TB
    subgraph L1["表现与编排层 — ScreenMindApp (@MainActor)"]
        MB["菜单栏 NSStatusItem + 312pt Control Center NSPopover"]
        Set["790pt 10 项分组偏好设置窗口"]
        WinOCR["1:1 双栏 OCR + AI/翻译窗口"]
        WinCap["多屏选区覆盖层 + 双层标注 + 无边框 Pin"]
        WinCB["480pt / 960pt 超级剪贴板浮窗"]
        WinRec["1:1 等宽录屏回放剪辑工作台"]
        Coord["AppCoordinator\n(全局路由 · 跨引擎事件编排 · 主题/图标联动)"]
    end

    subgraph L2["独立业务引擎层 — 横向零耦合"]
        Cap["CaptureEngine\n(ScreenCaptureKit 截图/窗口吸附/矢量标注/Pin)"]
        OCR["OCREngine\n(Apple Vision 纯离线识字)"]
        CB["ClipboardEngine\n(NSPasteboard 监听/隐私过滤/后台 OCR/模拟粘贴)"]
        AI["AIEngine\n(多模型 SSE/VLM 增强/联网搜索/MCP 客户端)"]
        Rec["RecorderEngine\n(SCStream 录屏/多段拼接/MP4 & GIF 编码)"]
    end

    subgraph L3["本地持久化层 — ScreenMindStorage (actor)"]
        DB["SQLite3 WAL + FTS5 (trigram) + PRAGMA user_version 迁移"]
        Media["本地媒体文件管理与定时孤立清理"]
    end

    subgraph L4["跨模块基础底座 — ScreenMindCore"]
        Theme["双主题 Token (Apple Monochrome / Citrus Frost)"]
        Cfg["AppSettings / SettingsStore (非敏感配置)"]
        KC["KeychainStore (Security.framework 唯一密钥源)"]
        HK["HotKeyManager (Carbon 全局热键)"]
        Perm["PermissionChecker (录屏/辅助功能/麦克风)"]
        Exp["ExportDestinationManager (默认目录 + NSSavePanel)"]
        Log["AppLogger (OSLog 脱敏日志) + 统一错误类型"]
    end

    MB & Set & WinOCR & WinCap & WinCB & WinRec --> Coord
    Coord --> Cap & OCR & CB & AI & Rec
    CB --> OCR
    CB --> DB
    AI --> DB
    DB --> Media
    Cap & OCR & CB & AI & Rec & DB --> L4
```

---

## 2. 核心业务闭环与数据流

```mermaid
sequenceDiagram
    actor User as 用户
    participant HK as HotKeyManager (Carbon)
    participant Coord as AppCoordinator
    participant Cap as CaptureEngine
    participant OCR as OCREngine (Vision)
    participant CB as ClipboardEngine
    participant AI as AIEngine
    participant Rec as RecorderEngine

    User->>HK: 按下 ⇧⌘A（截图）/ ⇧⌘O（OCR）/ ⇧⌘R（录屏）/ ⇧⌘V（剪贴板）/ ⌥⌘A（抓窗口问 AI）
    HK->>Coord: @MainActor 分发 HotkeyAction

    alt 截图选区 + 完成 ✓ (Pin + Copy)
        Coord->>Cap: beginAreaCapture()
        Cap-->>Coord: didFinish(image, .pinAndCopy)
        Coord->>Cap: 展示无边框 PinnedImageWindow
        Coord->>CB: ingestCapturedImage(pngData, source: ScreenMind)
        CB->>OCR: 低优先级后台队列 recognizeLocal()
    else 截图选区直达录屏
        Cap-->>Coord: didFinish(.handoffToRecorder(rect, displayID))
        Coord->>Rec: startRecording(region: customRect) 免重复框选直录
    else 双栏 OCR + AI 增强/问答
        Coord->>OCR: recognizeLocal(cgImage)
        OCR-->>Coord: OCRResult (< 80ms)
        User->>Coord: 点击「AI 增强」或右栏发送追问（可附 MCP / 联网搜索）
        Coord->>AI: streamChat(messages, image, tools)
        AI-->>Coord: AsyncThrowingStream<AIStreamChunk>
    end
```

---

## 3. 状态管理、并发模型与异常处理

### 3.1 状态管理分层（避免全局单一大泥球 Store）
- **应用级持久配置**：`SettingsStore`（`ScreenMindCore`，`@MainActor ObservableObject`），负责双主题、导出路径策略、隐私黑名单等非敏感配置。
- **跨模块运行态**：`AppCoordinator`（`ScreenMindApp`，`@MainActor`），仅持有权限快照、前台活跃应用名、窗口显隐与引擎路由，不侵入各子窗内部复杂 UI 状态。
- **窗口级局部状态**：每个复杂窗口（截图画布状态机、双栏 OCR/AI 视图、剪贴板列表与勾选态、录屏多段拼接时间轴）各自持有独立的 `@MainActor` ViewModel，窗口关闭即释放临时内存（尤其是高分辨率 `CGImage` 与视频预览缓冲）。

### 3.2 Swift 6 严格并发边界
- 所有 AppKit/SwiftUI 交互、窗口管理、`Carbon` 热键、`NSSavePanel` 严格限定 `@MainActor`；
- `SQLiteStore`、`ClipboardService`、`AIEngineService`、`RecorderService` 均采用 `actor` 隔离内部可变状态；
- 跨线程传递的数据模型（`OCRResult`、`ClipboardRecord`、`AIMessage`、`TimelineSegment`、`PermissionSnapshot`）全部显式声明 `Sendable` 值类型。

### 3.3 异常处理与日志策略
- **强类型领域错误**：各模块定义可向用户解释的 `LocalizedError`（如 `KeychainError`、`StorageError`、`CaptureError`、`AIProviderError`、`RecorderError`），UI 层统一映射为非阻塞 Toast 或带恢复按钮的 Alert（例如权限未授予→一键跳系统设置，网络超时→重试）。
- **结构化脱敏日志**：统一使用 Apple `os.Logger(subsystem: "com.screenmind.app", category: "<Module>")`，剪贴板文本、OCR 正文、API 响应正文一律标记 `privacy: .private`，密钥严禁进入任何日志语句。

---

## 4. 环境隔离、安全隐私与自动化测试策略

### 4.1 配置管理与环境隔离
- **密钥零明文**：所有大模型 API Key、搜索密钥、MCP Token 仅存 `KeychainStore`；
- **Debug / Release 环境隔离**：本机联调使用的 LocalProxy 端点（`http://127.0.0.1:8000/v1` / `openai/gpt-4o`）仅应通过 `#if DEBUG` 开发预设或用户手动配置生效，Release 构建默认提供干净引导，不硬编码本地回环地址。

### 4.2 权限矩阵与优雅降级

| macOS 权限 | 使用场景 | 未授权时的降级表现 |
| :--- | :--- | :--- |
| **屏幕录制** (`CGPreflightScreenCaptureAccess`) | 截图、窗口吸附、OCR、录屏、内录系统音、抓当前窗口问 AI | 提示清晰引导卡片并提供一键打开「系统设置 → 屏幕录制」 |
| **辅助功能** (`AXIsProcessTrusted`) | 剪贴板回车自动发送 `⌘V` 模拟粘贴 | 自动降级为「仅写入系统剪贴板 + Toast 提示手动 ⌘V」，不阻塞任何核心功能 |
| **麦克风** (`AVCaptureDevice`) | 仅录屏开启人声解说时按需申请 | 关闭麦克风开关时完全不触发权限弹窗；未授权时仅录画面/系统音 |
| **输入监控**（待确认） | 仅录屏开启全局「快捷键气泡回显」时可能涉及 | 默认关闭或降级仅捕获应用内事件（详见待决策项 #2） |

### 4.3 自动化测试策略（兼顾无 Xcode 的 CLT 环境）
- **测试边界原则**：面向模块外部接口（Seam）测试可观察行为，优先将复杂核心算法抽成无 UI/无系统权限依赖的纯函数或协议可替换模块：
  1. `ScreenMindCore`：主题 Token、导出路径解析与重置、设置编解码、热键映射；
  2. `ScreenMindStorage`：临时目录 SQLite 初始化、迁移幂等性、SHA-256 去重与 `copy_count` 累加、FTS5（含中文）检索、过期与孤立媒体清理；
  3. `OCREngine`：断行合并与空格清理纯逻辑、Vision 夹具识别；
  4. `AIEngine`：OpenAI/Claude/Gemini/LocalProxy SSE 流式分片解析、错误响应处理、MCP JSON-RPC 帧编解码与写入确认门禁；
  5. `RecorderEngine`：多段分割/剔除/拼接区间计算状态机与体积预估纯函数。
- **双轨执行**：`Tests/` 保留标准测试目标供 Xcode / CI（GitHub Actions `macos-15`）运行；纯 CLT 本机环境增加轻量无 XCTest 依赖的校验策略（见 [development-guide.md](guides/development-guide.md)）。

---

## 5. 当前识别的 PRD 冲突、遗漏与架构风险清单

以下为本次全局交叉审计发现的真实差异与风险，已汇总供架构评审确认：

| 编号 | 类型 | 发现详情 | 架构建议 |
| :--- | :--- | :--- | :--- |
| **C-01** | PRD vs 代码/测试冲突 | `ScreenMindCoreTests` 仍断言 `HotkeyAction.allCases.count == 6`（含旧 `⇧⌘Space`），而最新 PRD 已精简移除 `⇧⌘Space` 并扩充为 8 个 Carbon 热键 | 确认以最新 `PRD.md` §3.2 的 8 个热键为准，确认后同步修正测试断言 |
| **C-02** | 文档口径不一致 | 原 `ARCHITECTURE.md` 写单一默认目录 `~/Pictures/ScreenMind/`，最新 PRD 拆分为截图/录屏/OCR 三类独立默认目录；已在本架构与 [data-model.md](architecture/data-model.md) 统一为三目录 | 统一采用三类默认目录（已对齐） |
| **C-03** | Schema 缺失 | 原 `ARCHITECTURE.md` 缺少 `clipboard_items.copy_count`、`meta_summary`、FTS5 同步触发器与 `ai_messages.citations_json` | 已在 [data-model.md](architecture/data-model.md) 完整补齐 |
| **C-04** | 技术可行性冲突 | 子 PRD 05 列出了 `WebM` 导出选项，但 Apple 原生 `AVAssetWriter`/`VideoToolbox` **不支持原生编码 WebM**；强行支持需打包 FFmpeg/libvpx（+40 MB 及许可风险） | **需决策**：v1 仅保留纯原生 `MP4 (H.264/HEVC) / MOV / GIF`，将 WebM 移出 v1 范围 |
| **C-05** | 权限遗漏 | 子 PRD 05 的「录屏快捷键气泡回显」与「全局点击波纹」在跨应用录屏时需 `CGEventTap`（涉及 macOS **辅助功能 / 输入监控** 权限），原权限矩阵未覆盖 | **需决策**：录屏按键气泡作为按需可选增强（需辅助功能/输入监控授权），未授权时自动关闭且不影响基础录屏 |
| **C-06** | 应用图标打包策略 | `AppIcon.icns` 为静态打包资源，而应用有两套定稿图标（G1 黑底白图 / S3 柑橘双折）且 `LSUIElement = true` | **需决策**：明确哪一套作为静态打包进 `ScreenMind.app` 的默认 `.icns`（在访达/应用程序中展示），另一套在运行时按主题动态切换 |
| **C-07** | 调试配置泄漏风险 | 当前骨架 `AppSettings` 默认值直接写入了本机 LocalProxy 地址 `http://127.0.0.1:8000/v1` | 架构上通过 `#if DEBUG` 隔离本机联调默认值，Release 包默认干净引导 |
| **C-08** | CLT 无 XCTest 限制 | 本机无 `Xcode.app`，`swift test` 报 `no such module 'XCTest'` | 明确 CLT 本机验证方式（见 [development-guide.md](guides/development-guide.md) 与待决策项 #3） |
| **C-09** | `OCREngine` 依赖洁净度 | 若 `OCREngine` 直接依赖 `AIEngine` 实现 VLM 增强，会让 `ClipboardEngine` 间接拖入网络与 AI 依赖 | 保持 `OCREngine` 纯离线（仅依赖 `ScreenMindCore`），VLM 增强放在 `AIEngine` 并由 `AppCoordinator` 编排 |
| **C-10** | 滚动长截图范围 | 子 PRD 02 工具条预留了「滚动长截图」图标，跨应用自动滚动拼接实现复杂度与边界用例极高 | 维持子 PRD 02 约定：M1 仅预留禁用/即将推出入口，作为 M4 后独立增强迭代 |
