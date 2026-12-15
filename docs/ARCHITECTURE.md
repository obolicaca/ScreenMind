# ScreenMind — 产品与技术架构设计文档

> **项目路径**：`/Users/you/Files/my_self/ScreenMind`  
> **定位**：macOS 原生全能屏幕捕获、剪贴板记忆与 AI 理解效率工具（个人极客工具起步，后续开源 via GitHub + DMG / Homebrew）  
> **技术基线**：Swift 6 + SwiftUI + AppKit · 最低支持 macOS 14.0 (Sonoma)+ · 纯 SwiftPM 工程（不强依赖 Xcode.app）

---

## 1. 产品愿景与核心闭环

**ScreenMind** 围绕「**所见即所捕获，所捕获即所问答**」构建五大核心能力的闭环：

1. **截图（Screenshot）**：区域/窗口选区、基础标注、贴图置顶（Pin），并在结果浮条上一键 OCR 或问 AI。
2. **OCR（文字识别）**：默认本地 Apple Vision 毫秒级离线识别；复杂公式/表格/代码可一键升级为「AI 增强识别」。
3. **剪切板（Clipboard）**：键盘优先的悬浮历史列表、隐私过滤、复制图片自动后台 OCR 全文检索，支持单条/多条一键送入 AI。
4. **AI 问答（AI Q&A）**：可置顶的悬浮多轮对话窗，BYOK 多模型 + 本地模型，支持快捷指令与「一键抓取当前活跃窗口直接问 AI」。
5. **录制（Screen Recording）**：基于 `ScreenCaptureKit` 的区域/窗口/全屏录屏，支持 MP4 / GIF 及系统内录声音 + 麦克风。

```mermaid
flowchart LR
    subgraph Capture["捕获层 (Input)"]
        S["截图 / 贴图"]
        O["框选 OCR"]
        R["屏幕录制 (MP4/GIF)"]
        C["剪贴板监听"]
        W["当前活跃窗口快照"]
    end

    subgraph Core["本地引擎与存储 (Local-First)"]
        V["Apple Vision 离线 OCR"]
        DB["SQLite + FTS5 全文检索"]
        FS["本地媒体存储"]
        KC["macOS Keychain"]
    end

    subgraph Mind["AI 理解层 (ScreenMind)"]
        AI["悬浮 AI 问答窗\n(多轮 / 流式 Markdown / 快捷指令)"]
        M["OpenAI / Claude / Gemini\nOpenAI 兼容 / Ollama / LM Studio"]
    end

    S -->|"一键 OCR"| V
    S -->|"一键问 AI"| AI
    S -->|"自动入库"| C
    O --> V
    V -->|"自动复制 / 浮窗编辑"| C
    V -->|"AI 增强 / 追问"| AI
    C -->|"图片自动后台 OCR"| V
    C --> DB
    C --> FS
    C -->|"单条/多条送入 AI"| AI
    W -->|"全局快捷键直达"| AI
    AI --> M
    KC --> M
    AI -->|"保存对话历史"| DB
    R --> FS
```

---

## 2. 交互形态与全局快捷键

### 2.1 应用形态
- **常驻菜单栏（`LSUIElement = true`）**：无 Dock 图标，点击菜单栏图标可触发各模块、查看最近捕获、打开偏好设置或退出。
- **悬浮微交互窗口（`NSPanel`）**：
  - 视觉主题规范见 [features/ui-design-system.md](features/ui-design-system.md)（默认采用「苹果极简黑白灰」主主题，内置「柑橘冰霜」可选主题）。
  - 截图选区覆盖层：全屏透明窗口（支持多显示器、`canJoinAllSpaces` + `fullScreenAuxiliary`），底部紧贴 Snipaste 风格双层悬浮工具条（一级标注/动作条 + 二级粗细/色板属性条）。
  - OCR 识别与问答/翻译双栏窗：严格左右双栏布局，左栏展示可编辑 OCR 原文与格式切换，右栏支持「AI 问答」与「翻译对照」无缝切换。
  - 贴图窗口（Pin）：无边框置顶浮窗，支持拖拽移动、滚轮缩放、调整透明度、右键一键复制/OCR/问 AI/关闭。
  - 剪贴板浮窗：类似 Maccy/Raycast 的键盘优先左右分栏悬浮面板（左侧搜索+列表，右侧实时预览）。
  - AI 问答浮窗：支持置顶（Pin）与自由拖动缩放，流式输出 Markdown 与代码块一键复制。

### 2.2 默认全局快捷键（全部支持在设置中自定义）

| 功能 | 默认快捷键 | 行为说明 |
| :--- | :--- | :--- |
| 区域/窗口截图 | `⇧⌘A` (Shift+Cmd+A) | 进入选区覆盖层，自动高亮鼠标下窗口，完成后弹出标注与动作浮条 |
| 框选 OCR | `⇧⌘O` (Shift+Cmd+O) | 框选区域后直接本地 Vision 识别，自动复制并弹出可编辑浮条（可切 AI 增强） |
| 剪贴板历史 | `⇧⌘V` (Shift+Cmd+V) | 唤出剪贴板悬浮列表，方向键选择、回车即粘贴到前一个活跃应用 |
| 唤出 AI 问答 | `⇧⌘Space` | 打开/聚焦悬浮 AI 问答窗 |
| 抓当前窗口问 AI | `⌥⌘A` (Opt+Cmd+A) | 自动截取当前最前活跃窗口作为图片上下文，直接弹出 AI 问答窗 |
| 屏幕录制 | `⇧⌘R` (Shift+Cmd+R) | 进入录屏选区或开始/停止当前录制 |

---

## 3. 模块化工程结构（SwiftPM）

本机环境为 **macOS 26.3.2 (arm64) + Swift 6.3.3 Command Line Tools**（无 `Xcode.app`）。工程采用标准 **Swift Package Manager** 多模块拆分，并配合 `scripts/bundle-app.sh` 打包为标准 `ScreenMind.app`（支持 ad-hoc 签名以稳定保留 macOS 权限授权）。

```text
ScreenMind/
├── Package.swift                  # SwiftPM 清单（macOS 14+，模块依赖定义）
├── docs/
│   └── ARCHITECTURE.md            # 本文档
├── scripts/
│   ├── bundle-app.sh              # swift build -> 组装 ScreenMind.app -> codesign
│   ├── run.sh                     # 编译、打包并启动 ScreenMind.app
│   └── package-dmg.sh             # M4: 生成发布用 DMG 与 Homebrew Cask 模板
├── Resources/
│   ├── Info.plist                 # LSUIElement=true, 权限文案 (UsageDescription)
│   ├── ScreenMind.entitlements    # 非沙盒权限声明
│   └── Assets/                    # 菜单栏图标、应用图标
├── Sources/
│   ├── ScreenMindCore/            # 领域模型、设置存储、Keychain、全局快捷键、权限检查
│   ├── ScreenMindStorage/         # SQLite3 + FTS5 封装、图片/附件磁盘管理、自动清理器
│   ├── CaptureEngine/             # ScreenCaptureKit 截图、窗口检测、选区 Overlay、标注渲染、Pin 窗口
│   ├── OCREngine/                 # Apple Vision 本地 OCR、语言配置、VLM AI 增强识别适配
│   ├── ClipboardEngine/           # NSPasteboard 轮询监听、隐私过滤、去重、后台 OCR 队列、模拟粘贴
│   ├── AIEngine/                  # 多提供商协议 (OpenAI/Claude/Gemini/Compatible/Ollama)、SSE 流式解析
│   ├── RecorderEngine/            # ScreenCaptureKit 视频+系统音+麦克风 -> MP4 / GIF 编码
│   └── ScreenMindApp/             # @main 入口、NSStatusItem 菜单栏、各 SwiftUI 浮窗与设置页
└── Tests/
    ├── ScreenMindCoreTests/
    ├── ScreenMindStorageTests/
    ├── OCREngineTests/
    └── AIEngineTests/
```

### 3.1 外部依赖原则
保持极简、零臃肿依赖：
- **数据库**：优先直接使用 macOS 系统自带 `libsqlite3`（自带 FTS5，零第三方编译成本）并封装类型安全的轻量 `SQLiteStore`。
- **全局快捷键**：基于 `Carbon` (`RegisterEventHotKey`) 封装轻量原生管理器（无需辅助功能权限即可监听全局热键；仅「自动粘贴 `⌘V`」需要辅助功能权限）。
- **Markdown 渲染**：M3 阶段采用轻量原生 SwiftUI Markdown 渲染组件（支持标题、列表、表格、代码块语法高亮与一键复制）。

---

## 4. 核心模块技术方案

### 4.1 截图与贴图（`CaptureEngine`）
- **捕获**：使用 `ScreenCaptureKit`（`SCShareableContent` + `SCScreenshotManager.captureImage`）获取高分屏 Retina 原生图像与精确窗口列表（`SCWindow` frame + layer 排序实现鼠标悬停窗口自动吸附）。
- **选区交互**：覆盖所有显示器的无边框 `NSPanel`，展示暗色遮罩、放大镜像素取色、实时尺寸标签。
- **基础标注（v1）**：矢量图层模型（`AnnotationItem`: 矩形、箭头、文字、马赛克/高斯模糊），支持撤销/重做（`⌘Z` / `⇧⌘Z`），导出时合成高分辨率 `CGImage`。
- **贴图置顶（Pin）**：独立 `PinnedImageWindow`（`level = .floating`），支持滚轮缩放、双击关闭、右键菜单（复制、保存、OCR、问 AI、透明度调节）。
- **悬浮动作条**：选区完成后紧贴选区底部出现：`[标注工具] | [贴图] [OCR] [问 AI] [保存] [复制]`。

### 4.2 OCR（`OCREngine`）
- **本地默认引擎**：`VNRecognizeTextRequest`（`recognitionLevel = .accurate`，`usesLanguageCorrection = true`，`automaticallyDetectsLanguage = true`，优先支持 `zh-Hans` / `zh-Hant` / `en-US` / `ja-JP`）。
- **AI 增强模式**：当用户在 OCR 结果浮窗点击「AI 增强（公式/表格/代码）」时，将原裁剪图发送给用户配置的视觉模型（VLM），使用专用系统提示词输出规范 Markdown / LaTeX。

### 4.3 剪切板（`ClipboardEngine`）
- **监听机制**：定时器（0.35s 间隔）检查 `NSPasteboard.general.changeCount`，变化时异步读取内容（避免阻塞主线程）。
- **支持类型**：纯文本、富文本（保留纯文本用于搜索）、图片（PNG/TIFF 压缩落盘 + 生成缩略图）、文件 URL。
- **隐私与安全过滤**：
  - 自动跳过含 `org.nspasteboard.ConcealedType`、`org.nspasteboard.TransientType`、`org.nspasteboard.AutoGeneratedType`、`com.agilebits.onepassword` 等标记的数据。
  - 支持用户配置忽略的应用 Bundle ID 黑名单（默认内置 1Password、Bitwarden、KeePassXC、钥匙串访问等）。
- **后台 OCR 索引**：新入库的图片投递到低优先级串行 `Task` 队列，调用 `OCREngine` 本地识别并将结果写回 `clipboard_items.ocr_text`，同步更新 FTS5 索引。
- **快捷粘贴**：选中条目按回车后，写回 `NSPasteboard.general`，隐藏浮窗，通过 `CGEvent` 发送 `⌘V` 粘贴到前一个活跃应用（无辅助功能权限时降级为仅复制到剪贴板并提示）。

### 4.4 AI 问答（`AIEngine`）
- **统一抽象**：`protocol AIProvider` 支持流式输出 `AsyncThrowingStream<AIStreamChunk, Error>` 与多模态消息（文本 + Base64 图片附件）。
- **原生适配提供商**：
  1. **OpenAI**（`/v1/chat/completions`）
  2. **Anthropic Claude**（`/v1/messages`）
  3. **Google Gemini**（`streamGenerateContent`）
  4. **OpenAI 兼容接口**（自定义 Base URL，覆盖 DeepSeek / OpenRouter / 各类中转）
  5. **本地模型**（Ollama `/api/chat` 与 LM Studio OpenAI 兼容端点）
- **密钥管理**：所有 API Key 仅存储在 macOS **Keychain**（`Security.framework`），绝不写入明文配置文件或 SQLite。
- **快捷指令（Quick Prompts）**：内置「翻译为中文」「解释代码」「总结要点」「提取表格/Markdown」「诊断报错」，支持用户增删改。
- **联网融合搜索与 MCP 扩展**：
  - 支持传统多搜索引擎快捷直达（左栏 OCR 选中词一键跳转 Google / Bing / 百度 / GitHub / Stack Overflow / 知乎 / 自定义引擎）。
  - 支持右栏 AI 联网融合搜索（Tavily / Perplexity / Brave / SearXNG 等，回答附带可点击来源引用角标）。
  - 支持 **MCP（Model Context Protocol）** 客户端接入（`STDIO` 本地命令行与 `Streamable HTTP / SSE` 远程服务），兼容导入 `mcp.json`，密钥与环境变量存于 macOS Keychain，写入类工具调用前弹窗确认。
- **抓当前窗口问 AI**：通过 `NSWorkspace.shared.frontmostApplication` + `SCShareableContent` 定位最前窗口并静默截图，直接作为附件预填进悬浮 AI 问答窗。

### 4.5 屏幕录制（`RecorderEngine`）
- **视频与音频采集**：基于 `SCStream` 同时采集画面（`SCStreamOutputType.screen`）、系统音频（`SCStreamOutputType.audio`，macOS 13+ 原生免虚拟声卡）和麦克风音频（macOS 15+ `SCStreamOutputType.microphone` 或 `AVCaptureSession` 兼容 macOS 14）。
- **编码输出**：
  - **MP4**：`AVAssetWriter`（H.264/HEVC 硬件编码 + AAC 音频混合）。
  - **GIF**：按设定帧率（如 12–15 fps）采样帧并通过 `CGImageDestination` 编码输出优化体积的 GIF。
- **录制状态条**：顶部菜单栏图标变为红点计时器 + 轻量悬浮控制条（暂停/停止/取消），录完后弹出快捷预览浮窗（复制路径、在 Finder 显示、打开）。

---

## 5. 本地存储与 SQLite + FTS5 Schema

### 5.1 磁盘目录规划
- **应用数据目录**：`~/Library/Application Support/ScreenMind/`
  - `screenmind.sqlite`（WAL 模式 + FTS5）
  - `media/clipboard/<uuid>.png` & `<uuid>_thumb.jpg`
  - `media/ai/<uuid>.png`
- **默认导出目录**：`~/Pictures/ScreenMind/`（截图与录屏文件，设置中可自定义）

### 5.2 核心表结构

```sql
-- 1. 剪贴板历史
CREATE TABLE clipboard_items (
    id              TEXT PRIMARY KEY,
    content_type    TEXT NOT NULL,          -- 'text' | 'image' | 'file' | 'rtf'
    content_hash    TEXT NOT NULL,          -- SHA256 用于相邻/全局去重
    text_content    TEXT,                   -- 文本或文件路径
    ocr_text        TEXT,                   -- 图片后台 OCR 提取的文字
    media_path      TEXT,                   -- 相对 media/ 的图片路径
    thumb_path      TEXT,                   -- 缩略图路径
    source_app_id   TEXT,                   -- 来源应用 Bundle ID
    source_app_name TEXT,
    is_pinned       INTEGER NOT NULL DEFAULT 0,
    created_at      INTEGER NOT NULL,       -- Unix epoch ms
    last_used_at    INTEGER NOT NULL
);

CREATE INDEX idx_clipboard_hash ON clipboard_items(content_hash);
CREATE INDEX idx_clipboard_last_used ON clipboard_items(is_pinned DESC, last_used_at DESC);

-- 剪贴板 FTS5 全文检索（覆盖文本 + 图片 OCR 文字 + 来源应用名）
CREATE VIRTUAL TABLE clipboard_fts USING fts5(
    text_content,
    ocr_text,
    source_app_name,
    content='clipboard_items',
    content_rowid='rowid',
    tokenize='unicode61'
);

-- 2. AI 对话会话与消息
CREATE TABLE ai_conversations (
    id          TEXT PRIMARY KEY,
    title       TEXT NOT NULL,
    provider_id TEXT NOT NULL,
    model_name  TEXT NOT NULL,
    is_pinned   INTEGER NOT NULL DEFAULT 0,
    created_at  INTEGER NOT NULL,
    updated_at  INTEGER NOT NULL
);

CREATE TABLE ai_messages (
    id              TEXT PRIMARY KEY,
    conversation_id TEXT NOT NULL REFERENCES ai_conversations(id) ON DELETE CASCADE,
    role            TEXT NOT NULL,          -- 'system' | 'user' | 'assistant'
    content         TEXT NOT NULL,
    attachments_json TEXT,                  -- JSON: [{"type":"image","path":"..."}]
    created_at      INTEGER NOT NULL
);

-- 3. 用户自定义快捷指令 (Quick Prompts)
CREATE TABLE ai_prompts (
    id          TEXT PRIMARY KEY,
    name        TEXT NOT NULL,
    icon        TEXT NOT NULL,
    prompt_body TEXT NOT NULL,
    sort_order  INTEGER NOT NULL DEFAULT 0,
    is_builtin  INTEGER NOT NULL DEFAULT 0
);
```

### 5.3 自动清理策略
- 应用启动及每 6 小时执行一次清理任务：
  - 仅针对 `is_pinned = 0` 的剪贴板记录。
  - 删除超过保留天数（默认 30 天）或超出最大条数（默认 1000 条）的旧记录，并同步清理磁盘上的孤立图片与缩略图。

---

## 6. macOS 权限矩阵

| 权限 | 用途 | 检测与引导方式 |
| :--- | :--- | :--- |
| **屏幕录制** (Screen Recording) | 截图、窗口检测、录屏、系统音频捕获、抓当前窗口问 AI | `CGPreflightScreenCaptureAccess()`，未授权时在引导页一键跳转系统设置 |
| **辅助功能** (Accessibility) | 剪贴板回车后自动模拟 `⌘V` 粘贴到前一个应用 | `AXIsProcessTrusted()`，未授权时优雅降级为仅复制到剪贴板 |
| **麦克风** (Microphone) | 录屏时录制人声（仅用户开启麦克风开关时请求） | `AVCaptureDevice.authorizationStatus(for: .audio)` |

---

## 7. 迭代里程碑规划（M1 – M4）

### M1：应用骨架 + 截图/标注/贴图 + 本地 OCR
- 初始化 SwiftPM 工程、打包脚本 `scripts/bundle-app.sh` 与菜单栏骨架（`LSUIElement`）。
- 权限状态检测与首次引导弹窗、全局快捷键注册中心。
- `CaptureEngine`：多屏区域/窗口选区、基础标注（矩形/箭头/文字/马赛克）、贴图置顶（Pin）、悬浮动作条。
- `OCREngine`：Apple Vision 本地 OCR、框选即识别浮窗（可编辑、自动复制）。
- **验收标准**：能用快捷键流畅完成截图→标注→复制/保存/贴图，以及框选文字毫秒级本地 OCR。

### M2：剪贴板管理器 + SQLite FTS5 + 后台图片 OCR
- `ScreenMindStorage`：SQLite3 + FTS5 数据库初始化、媒体落盘与 30 天/1000 条清理器。
- `ClipboardEngine`：`NSPasteboard` 后台监听、密码管理器隐私过滤、去重、图片自动后台 Vision OCR。
- 键盘优先悬浮列表 UI（搜索、方向键/数字键选择、右侧预览、置顶、回车自动粘贴）。
- **验收标准**：复制文本/图片后自动入库，能通过图片中的中英文文字毫秒级搜出该截图并回车粘贴。

### M3：AI 问答浮窗 + 多模型接入 + 全链路闭环
- `ScreenMindCore` Keychain 管理器 + 模型配置设置页（OpenAI / Claude / Gemini / OpenAI 兼容 / Ollama & LM Studio）。
- `AIEngine`：多提供商流式请求、多模态图片附件、快捷指令管理、本地对话历史持久化。
- 可置顶悬浮 AI 问答窗（流式 Markdown、代码一键复制、多轮追问）。
- **全链路打通**：截图浮条「问 AI」、贴图右键「问 AI」、OCR 浮窗「AI 增强/追问」、剪贴板单选/多选「送入 AI」、全局快捷键「抓当前窗口问 AI」。
- **验收标准**：任一捕获入口均可一键拉起 AI 浮窗并获得流式多模态回答。

### M4：屏幕录制 + 开源发布打包
- `RecorderEngine`：区域/窗口/全屏录屏、MP4 (H.264/HEVC) 与 GIF 导出、可选系统内录音频 + 麦克风。
- 录制状态栏控制条与录后快捷预览。
- 完善 `README.md`、开源协议、DMG 打包脚本与 Homebrew Cask 模板。
- **验收标准**：稳定录制带系统声音/麦克风的 MP4 与流畅 GIF，可一键打包出独立分发的 `ScreenMind.dmg`。
