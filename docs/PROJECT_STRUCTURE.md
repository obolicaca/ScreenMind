# ScreenMind 项目目录与文件管理规范

> 本文档是 **ScreenMind** 项目目录结构、文件分类与命名约定的权威规范。所有参与开发的开发者与 AI Coding Agent 在新增、移动或重构文件前，均应以此为准。

---

## 1. 目录设计原则

1. **严格遵循 SwiftPM 官方工程约定**：ScreenMind 是纯 SwiftPM 构建的 macOS 原生应用（Swift 6 + SwiftUI + AppKit，macOS 14.0+），源码与测试直接采用 SwiftPM 标准的 `Sources/` 与 `Tests/` 结构，不强行套用前端/Node 的 `src/`、`public/`、`dist/` 习惯。
2. **按业务能力垂直拆分模块**：每个核心业务域对应独立的 SwiftPM Target（`CaptureEngine`、`OCREngine`、`ClipboardEngine`、`AIEngine`、`RecorderEngine`、`ScreenMindStorage`），同业务的类型、状态、逻辑集中管理，模块边界由 `Package.swift` 强制约束。
3. **跨模块共享克制收敛**：只有真正被多个业务 Target 复用的领域模型、权限检查、Keychain 封装、全局快捷键和公共工具才进入 `ScreenMindCore`，避免把业务代码塞进公共层。
4. **扁平清晰、拒绝过度工程化**：当前需要的目录直接创建；未来按需使用的目录仅在本规范中标注，**不预先生成空目录或无用占位文件**。
5. **正式资产与临时产物严格物理隔离**：所有一次性调试脚本、截图、实验 Demo、分析报告统一落在被 Git 忽略的 `.tmp/` 目录，绝不污染根目录、`Sources/` 和 `docs/`。
6. **密钥与配置分离**：本项目所有第三方 API Key 强制存于 macOS Keychain，不使用 `.env` 运行时配置文件，因此根目录不设立 `.env.example`。

---

## 2. 完整项目目录树

以下为当前实际项目结构（已排除 `.git/`、`.build/`、构建产物等无关生成内容；标注 `（规划中，按需创建）` 的目录当前尚未创建）：

```text
ScreenMind/
├── AGENTS.md                        # AI Agent 开发与协作核心规则
├── README.md                        # 项目介绍、快速启动与文档入口
├── CHANGELOG.md                     # 版本变更记录（Keep a Changelog）
├── Package.swift                    # SwiftPM 工程清单与模块依赖定义
├── .gitignore                       # Git 忽略规则
├── .editorconfig                    # 编辑器缩进、换行与字符集统一配置
│
├── Sources/                         # 正式业务源代码（SwiftPM Target）
│   ├── ScreenMindApp/               # 应用入口（@main）、菜单栏、浮窗 UI、设置页
│   │   ├── ActiveWindowAI/          # 抓当前活动窗口悬浮 AI 问答卡片（⌥⌘A）
│   │   ├── OCRAISplit/              # 1:1 等宽双栏 OCR / AI 问答 / 翻译对照工作台（⇧⌘O）
│   │   ├── Overlay/                 # 全屏多屏选区覆盖层、放大镜、双层悬浮工具条与调色板
│   │   ├── Pin/                     # 无边框桌面贴图（Pin）、Space 原地标注与 5 组右键菜单
│   │   ├── Recorder/                # 三阶段屏幕录制 UI（录前选区参数覆盖层、红框/悬浮 HUD/圈注/特效、1:1 等宽剪辑导出工作台）
│   │   ├── Settings/                # 分模块设置子页（大模型 / MCP 扩展 / 搜索与联网 / 语音输入 / 剪贴板与隐私）
│   │   ├── Shared/                  # 跨页面共享 UI（NativeMarkdownView、ChatBubbleView、ModelSelectorPopoverView、ComposerMultilineTextView、QueuedTasksTrayView、VoiceComposerControls、FloatingDarkTooltip、ToastHUD、AnnotationCanvasInteractor）
│   │   └── SuperClipboard/          # 超级剪贴板 480pt↔960pt 浮窗、Maccy 来源卡与多选 AI 联动（⇧⌘V）
│   ├── ScreenMindCore/              # 跨模块共享：领域模型、主题 Token、中英本地化（AppLocalization）、几何数学与 UI 契约、日志、错误、权限、Keychain、全局热键、导出
│   ├── ScreenMindStorage/           # 本地存储：SQLite3 WAL + FTS5（含剪贴板筛选与孤立媒体清扫）、Migrations/ 与媒体文件托管
│   ├── CaptureEngine/               # 截图与贴图引擎（Capture/ 快照与变换 + Annotation/ 矢量标注与渲染）
│   ├── OCREngine/                   # 100% 离线 Apple Vision 本地 OCR 与纯函数文本清洗/划词搜索管线
│   ├── ClipboardEngine/             # 0.35s 轮询、隐私过滤、内容分类与缩略图、后台串行图片 OCR、自动粘贴降级与定时清理
│   ├── AIEngine/                    # Pi 风格纯 Swift 6 AI Harness（Models/ + Providers/ + Search/ + MCP/ + Agent/ + Voice/）
│   └── RecorderEngine/              # ScreenCaptureKit 录屏、零漂移双轨音视频采集、多段剪辑时间轴、体积预估、CoreImage 美化、VideoToolbox MP4/HEVC/MOV 与帧差去重 GIF 编码
│
├── Resources/                       # 应用打包资源（Info.plist、权限声明、本地化包与图标）
│   ├── Info.plist                   # LSUIElement=true、AppIcon、中英本地化声明与系统权限说明文案
│   ├── ScreenMind.entitlements      # 非沙盒权限声明
│   ├── zh-Hans.lproj/               # 简体中文本地化资源包（Localizable.strings）
│   ├── en.lproj/                    # 英文本地化资源包（Localizable.strings）
│   └── Assets/                      # 应用图标资源（AppIcon.icns）
│
├── Tests/                           # 正式自动化测试（SwiftPM Test Target，基于 Swift Testing）
│   ├── ScreenMindCoreTests/         # ScreenMindCore 单元测试（含 Tooltip 定位与 UI 契约回归）
│   ├── ScreenMindStorageTests/      # ScreenMindStorage 单元测试与 SQLite/FTS5/孤立媒体清扫集成测试
│   ├── CaptureEngineTests/          # CaptureEngine 坐标/吸附/取色/矢量渲染/Pin 变换单元测试
│   ├── OCREngineTests/              # OCREngine 单元测试
│   ├── ClipboardEngineTests/        # ClipboardEngine 隐私过滤/分类/真实离线 Vision OCR 入库/自动粘贴/布局测试
│   ├── AIEngineTests/               # AIEngine 单元测试与流式解析测试
│   ├── RecorderEngineTests/         # RecorderEngine 时间轴、体积预估、PTS 暂停偏移、音频回调安全与真实 MP4/HEVC/MOV/GIF 导出集成测试
│   └── Fixtures/                    # （规划中，按需创建）测试图片、样例文本、Mock 响应
│
├── scripts/                         # 可长期复用的工程脚本
│   ├── bundle-app.sh                # 编译并组装/ad-hoc 签名 build/ScreenMind.app
│   ├── run.sh                       # 编译、打包并直接启动 ScreenMind.app
│   ├── test.sh                      # 兼容纯 CLT 与 Xcode 环境的 Swift Testing 自动化测试入口
│   └── package-dmg.sh               # 基于原生 hdiutil 的压缩 UDZO DMG 镜像打包与 SHA-256 校验脚本
│
├── windows/                         # Windows 跨平台独立工程（Tauri 2 + Rust + React/TS，与 macOS 物理隔离便于干净合并）
│   └── README.md                    # Windows 工程入口、目录规划与双端同步约定（crates/、src-tauri/、ui/、scripts/ 按阶段落地）
│
├── website/                         # 官方对客产品展示网站（纯静态多页 HTML/CSS/JS，零构建依赖，直出 GitHub Pages）
│   ├── .nojekyll                    # 禁用 GitHub Pages Jekyll 处理，原样托管静态资源
│   ├── index.html                   # 产品首页（主题联动模块预览、核心卖点、方案对比与下载入口）
│   ├── docs.html                    # 完整产品文档中心（11 章使用说明、目录搜索与页内 TOC）
│   ├── changelog.html               # 独立版本更新日志页（按新增/优化/修复筛选）
│   ├── styles/                      # 6 套主题精确 Token（tokens.css）与全站多页排版样式（site.css）
│   └── scripts/                     # 共享壳层/主题/灯箱（site-core.js）及首页/文档/更新日志脚本
│
├── docs/                            # 正式项目文档
│   ├── README.md                    # 文档总索引与导航
│   ├── PROJECT_STRUCTURE.md         # 本规范：目录结构与文件管理权威文档
│   ├── PRD.md                       # 产品需求总纲（Master PRD）与分步开发导航
│   ├── ARCHITECTURE.md              # 系统架构总览（分层、数据流、并发与风险清单）
│   ├── ROADMAP.md                   # 依赖驱动分阶段开发路线图（Phase 1–5）
│   ├── TASKS.md                     # 当前迭代任务与进度
│   ├── architecture/                # 深度技术架构分册
│   │   ├── tech-stack.md            # 技术选型、备选对比与风险评估
│   │   ├── module-design.md         # 模块边界、依赖 DAG、接口契约与 A/B/C 公共能力分级
│   │   ├── data-model.md            # ER 图、SQLite3+FTS5 Schema、迁移与磁盘生命周期
│   │   └── windows-architecture.md  # Windows 版技术架构、API 映射与分阶段实施方案（Tauri 2）
│   ├── adr/                         # 架构决策记录（ADR，NNNN-kebab-case.md）
│   │   ├── README.md                # ADR 索引与新增规范
│   │   └── 0001-*.md ~ 0006-*.md    # 关键技术栈、存储、解耦、安全、Pi 风格 AI/MCP 与 Windows 架构决策记录
│   ├── guides/                      # 工程开发、调试与发布指南
│   │   └── development-guide.md     # CLT 工具链、Swift 6 并发、测试与多 Agent 协作指南
│   ├── features/                    # 模块级详细子 PRD 与 UI 设计规范
│   │   ├── ui-design-system.md      # 双主题配色 Token 与视觉规范
│   │   ├── prd-menubar-and-settings.md
│   │   ├── prd-screenshot-and-pin.md
│   │   ├── prd-ocr-and-ai-split.md
│   │   ├── prd-super-clipboard.md
│   │   └── prd-screen-recording.md
│   ├── agents/                      # 工程 Skill 配置文件（issue-tracker / triage / domain）
│   └── archive/                     # （规划中，按需创建）已过时但需留档的历史文档
│
├── .scratch/                        # （规划中，按需创建）本地 Markdown Issue Tracker（见 docs/agents/issue-tracker.md）
├── .github/workflows/               # GitHub Actions CI/CD 工作流
│   └── pages.yml                    # 监听 main 分支 website/ 变更自动部署至 GitHub Pages
│
├── .tmp/                            # 本地临时工作目录（Git 忽略，严禁提交）
│   ├── debug/                       # 临时调试代码、一次性脚本
│   ├── screenshots/                 # 调试截图、UI 对比图
│   ├── experiments/                 # 实验性代码、技术预研 Demo
│   ├── reports/                     # 临时分析报告、性能基准报告
│   └── data/                        # 临时抓取数据、测试 JSON/图片样本
│
├── build/                           # 本地打包产物（build/ScreenMind.app，Git 忽略）
├── .output/                         # 阶段交付成品输出目录（.output/ScreenMind.app，Git 忽略）
├── dist/                            # 正式分发产物目录（ScreenMind-*.dmg 与 .sha256，Git 忽略）
├── logs/                            # （规划中，按需生成）本地运行日志（Git 忽略）
└── coverage/                        # （规划中，按需生成）测试覆盖率报告（Git 忽略）
```

---

## 3. 各目录职责说明

| 目录路径 | 目录职责 | 允许存放的文件 | 不适合存放的文件 | 是否纳入 Git | 使用示例 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Sources/ScreenMindApp/` | 应用壳层与交互 UI | `@main` 入口、菜单栏控制器、`NSPanel` 浮窗、SwiftUI 视图与 ViewModel | 底层数据库 SQL、网络协议解析、OCR/录屏底层逻辑 | 是 | `Sources/ScreenMindApp/Overlay/SelectionPanel.swift` |
| `Sources/ScreenMindCore/` | 跨模块共享基础能力 | 领域模型、错误类型、快捷键定义、权限检查、Keychain 封装 | 仅单一模块使用的类型、具体 UI 组件 | 是 | `Sources/ScreenMindCore/KeychainStore.swift` |
| `Sources/<Engine>/` | 独立业务能力引擎 | 该领域服务、协议、内部模型、底层系统框架封装 | 其他业务域的逻辑、临时调试脚本 | 是 | `Sources/OCREngine/VisionTextRecognizer.swift` |
| `Resources/` | `.app` 打包所需静态资源 | `Info.plist`、`.entitlements`、应用图标、菜单栏图标 | 源码文件、调试截图、构建产物 | 是 | `Resources/Info.plist` |
| `Tests/` | 长期回归验证测试 | 单元测试、集成测试、`Fixtures/` 静态测试样例 | 一次性探索脚本、敏感真实数据 | 是 | `Tests/AIEngineTests/SSEParserTests.swift` |
| `scripts/` | 可复用工程脚本 | 编译打包、运行启动、发布 DMG、维护检查脚本 | 一次性临时脚本、手写笔记 | 是 | `scripts/bundle-app.sh` |
| `windows/` | Windows 版独立工程根目录 | Tauri 2 + Rust 7-crate 引擎、React/TS 前端、Windows 测试与打包脚本（与 macOS 严格隔离便于合并，公共变更须双端同步与验证） | macOS Swift 代码、临时调试文件、编译缓存 | 是 | `windows/README.md` |
| `website/` | 官方产品展示静态网站 | 纯静态 HTML/CSS/原生 JS、`.nojekyll` 与官网静态资源（相对路径 `./`，直出 GitHub Pages） | Node/npm 打包产物、Swift 源码、临时调试截图 | 是 | `website/index.html` |
| `.github/workflows/` | CI/CD 自动化工作流 | GitHub Actions YAML（如 GitHub Pages 自动发布） | 密钥、临时脚本 | 是 | `.github/workflows/pages.yml` |
| `docs/` | 正式项目文档 | 架构文档、规范、路线图、任务清单、功能设计、ADR、指南 | 临时分析报告、草稿截图、代码备份 | 是 | `docs/features/clipboard-fts5.md` |
| `docs/agents/` | AI 工程 Skill 配置 | `issue-tracker.md`、`triage-labels.md`、`domain.md` | 普通业务文档、临时记录 | 是 | `docs/agents/issue-tracker.md` |
| `.scratch/` | 本地 Issue Tracker | 按特性组织的 spec 与 issue 票据（`.scratch/<feature>/`） | 临时调试产物、大型二进制文件 | 视团队约定（当前不忽略，便于追踪） | `.scratch/m1-screenshot/spec.md` |
| `.tmp/` | 本地一次性临时工作区 | 调试脚本、截图、实验 Demo、临时报告、临时数据 | 任何需长期保留的正式代码或正式文档 | **否** | `.tmp/debug/vision-benchmark/run.swift` |
| `build/`、`dist/` | 构建与发布产物 | `ScreenMind.app`、`ScreenMind.dmg` | 源代码、手写配置 | **否** | `build/ScreenMind.app` |
| `logs/`、`coverage/` | 本地运行日志与覆盖率 | `.log` 文件、覆盖率 `.profdata` / HTML 报告 | 源码、正式文档 | **否** | `logs/screenmind-debug.log` |

---

## 4. 新增文件决策指南

### 4.1 决策速查表

| 你想新增什么？ | 应该放在哪里？ | 说明与前提 |
| :--- | :--- | :--- |
| 新的业务功能代码 | 对应的 `Sources/<Engine>/` + `Sources/ScreenMindApp/` | 先检查该引擎已有文件，按功能归属放入；UI 放 `ScreenMindApp`，核心逻辑放对应 Engine |
| 跨模块共享的公共组件/类型/工具 | `Sources/ScreenMindCore/`（非 UI）或 `Sources/ScreenMindApp/Shared/`（纯 SwiftUI 公共组件） | 必须有至少 2 个模块复用需求时再抽取 |
| 新的 AI 提供商或外部 API 调用 | `Sources/AIEngine/`（如 `Providers/ClaudeProvider.swift`） | 遵循 `AIProvider` 协议，密钥一律走 `ScreenMindCore` Keychain |
| 新的工具函数 | 先放在调用方所属模块的 `Utils/` 或同文件；跨模块共用时再放入 `Sources/ScreenMindCore/` | 避免过早建全局大杂烩 `Utils.swift` |
| 新的功能需求 / 详细设计文档 | `docs/features/<feature-slug>.md` | 先确认 `docs/ARCHITECTURE.md` 是否只需直接补充即可 |
| 新的技术决策记录（ADR） | `docs/adr/<NNNN>-<slug>.md` | 与 `docs/agents/domain.md` 约定保持一致 |
| 新的正式自动化测试 | `Tests/<ModuleName>Tests/<Subject>Tests.swift` | 具备长期回归验证价值才放入 `Tests/` |
| 一次性测试脚本 / 调试代码 | `.tmp/debug/<task-slug>/` | 用完后及时清理，禁止放根目录或 `scripts/` |
| 调试截图 / UI 对比图 | `.tmp/screenshots/<task-slug>/` | 禁止散落在根目录、`Resources/` 或 `docs/` |
| 实验性 Demo / 技术预研 | `.tmp/experiments/<topic-slug>/` | 确认可行后再按规范整理进 `Sources/` |
| 可重复使用的构建/维护脚本 | `scripts/<action-target>.sh` | 名称须直白表达用途，并赋予可执行权限 |

### 4.2 新增文件决策流程图

```mermaid
flowchart TD
    Start["准备新增一个文件"] --> Q1{"是否为一次性调试、截图、<br/>实验 Demo 或临时报告？"}
    Q1 -->|"是"| Tmp[".tmp/<类别>/<任务名>/"]
    Q1 -->|"否"| Q2{"是否为正式文档或决策记录？"}
    Q2 -->|"是"| Doc{"文档类型？"}
    Doc -->|"架构决策 (ADR)"| ADR["docs/adr/NNNN-slug.md"]
    Doc -->|"功能设计"| FeatDoc["docs/features/slug.md"]
    Doc -->|"开发/发布指南"| GuideDoc["docs/guides/slug.md"]
    Doc -->|"更新已有核心文档"| ExistingDoc["优先更新 ARCHITECTURE / ROADMAP / TASKS"]
    Q2 -->|"否"| Q3{"是否为可复用工程脚本？"}
    Q3 -->|"是"| Scripts["scripts/动词-对象.sh"]
    Q3 -->|"否"| Q4{"是否为长期回归测试？"}
    Q4 -->|"是"| Tests["Tests/<Module>Tests/"]
    Q4 -->|"否"| Q5{"是否为跨 2+ 模块共享代码？"}
    Q5 -->|"是"| Core["Sources/ScreenMindCore/ (逻辑)<br/>或 Sources/ScreenMindApp/Shared/ (UI)"]
    Q5 -->|"否"| Module["放入对应业务 Target：<br/>Sources/<Engine>/ 或 Sources/ScreenMindApp/"]
```

---

## 5. 文件与目录命名规范

### 5.1 命名规则表

| 分类 | 命名风格 | 正确示例 | 错误示例 |
| :--- | :--- | :--- | :--- |
| SwiftPM 模块目录 | `UpperCamelCase` | `Sources/CaptureEngine/` | `Sources/capture-engine/`、`Sources/capture_engine/` |
| 模块内子目录 | `UpperCamelCase` | `Sources/AIEngine/Providers/` | `Sources/AIEngine/providers_v2/` |
| SwiftUI 视图 / 窗口组件 | `UpperCamelCase`（与主类型同名） | `PinnedImageWindow.swift`、`ClipboardPanelView.swift` | `pinned_window.swift`、`panel2.swift` |
| 服务 / 引擎类文件 | `UpperCamelCase` + 角色后缀 | `VisionOCRService.swift`、`KeychainStore.swift` | `ocr_helper_new.swift`、`service.swift` |
| 工具函数 / 扩展文件 | `UpperCamelCase`（扩展用 `Type+Topic.swift`） | `CGImage+Resize.swift`、`HashUtilities.swift` | `utils_final.swift`、`common2.swift` |
| 类型 / 协议定义文件 | `UpperCamelCase` | `AIProvider.swift`、`ClipboardItem.swift` | `types_backup.swift`、`models_old.swift` |
| 测试文件 | `<被测类型或模块>Tests.swift` | `SQLiteStoreTests.swift`、`SSEParserTests.swift` | `test1.swift`、`my_test_copy.swift` |
| 工程脚本 | `kebab-case.sh`（动词-对象） | `bundle-app.sh`、`package-dmg.sh` | `build_new.sh`、`runFinal.sh` |
| 功能文档 | `kebab-case.md` | `docs/features/clipboard-fts5.md` | `docs/features/剪贴板_最终版.md` |
| 技术决策文档（ADR） | `NNNN-kebab-case.md` | `docs/adr/0001-use-system-sqlite3.md` | `docs/adr/decision_new.md` |
| 临时任务目录 | `kebab-case` | `.tmp/debug/ocr-latency/` | `.tmp/debug/temp1/` |

### 5.2 严禁的历史版本命名方式

所有代码历史与变更均由 **Git** 管理，**绝对禁止**使用以下文件名管理版本或备份：
- `xxx_new`、`xxx_old`、`xxx_backup`、`xxx_copy`
- `xxx_final`、`xxx_final_final`、`xxx_修改版`、`xxx_最新版`、`xxx_最终版`
- `test1`、`test2`、`test3`、`temp1`、`temp2`

> 例外：具有明确语义的协议/接口版本号（如 `OpenAIV1Client.swift`）或数据库 Schema 迁移编号（如 `Migration001_InitialSchema.swift`）允许保留。

---

## 6. 项目根目录治理规则

1. **根目录只允许保留项目级必需文件**：
   - 工程清单：`Package.swift`
   - 核心文档：`README.md`、`AGENTS.md`、`CHANGELOG.md`（以及将来按需添加的 `LICENSE`、`GLOSSARY.md`）
   - 仓库/编辑器配置：`.gitignore`、`.editorconfig`
2. **禁止在根目录放置**：截图、日志、临时脚本、零散 `.md` 笔记、数据库文件、手动复制的代码备份。
3. **新增一级目录前必须同时满足**：
   - 无法合理归入现有 `Sources/`、`Resources/`、`Tests/`、`scripts/`、`docs/`、`.tmp/`；
   - 属于工具链或平台强制约定（如 `.github/`），或具备独立长期工程职责；
   - 必须同步更新本文档（`docs/PROJECT_STRUCTURE.md`）与 `docs/README.md`。

---

## 7. 临时文件生命周期管理

- **创建位置**：一律放入 `.tmp/<分类>/<任务名>/`，其中 `<分类>` 包括 `debug`、`screenshots`、`experiments`、`reports`、`data`。多 Agent 并行工作时必须按任务名建独立子目录，防止互相覆盖。
- **保留条件**：仅在当前调试、排查或预研任务仍在进行，或需要向用户展示临时证据（如截图/基准报告）时保留。
- **清理时机**：每次任务验收完成后，主动清理本次创建且已无保留价值的 `.tmp/` 子目录；**禁止删除其他任务或用途不明的临时文件**。
- **转为正式项目资产的条件**：
  - 实验性 Demo 验证通过 → 按模块规范重构后合入 `Sources/`；
  - 临时测试脚本具备长期回归价值 → 整理为正式测试放入 `Tests/`；
  - 临时调试脚本具备重复使用价值 → 规范化参数与错误处理后放入 `scripts/`；
  - 临时分析报告形成长期设计结论 → 提炼后写入 `docs/ARCHITECTURE.md` 或 `docs/adr/`。

---

## 8. Git 管理规则

- **必须纳入 Git 管理**：
  - `Package.swift`（以及未来若引入外部依赖时的 `Package.resolved`）
  - `Sources/`、`Resources/`、`Tests/`、`scripts/`、`website/`、`.github/workflows/`、`docs/`
  - 根目录正式文档与配置（`README.md`、`AGENTS.md`、`CHANGELOG.md`、`.gitignore`、`.editorconfig`）
- **必须被 `.gitignore` 忽略（严禁提交）**：
  - 临时工作区：`.tmp/`
  - 编译缓存与构建产物：`.build/`、`.swiftpm/`、`build/`、`dist/`、`*.app/`、`*.dmg`、`*.pkg`
  - 运行日志与覆盖率：`logs/`、`*.log`、`coverage/`、`*.profdata`、`*.xcresult/`
  - 敏感凭据与本地数据库：`.env`、`.env.*`、`*.p12`、`*.mobileprovision`、`*.key`、`*.pem`、`*.sqlite`、`*.sqlite-*`、`*.db`
  - 系统与个人 IDE 文件：`.DS_Store`、`xcuserdata/`、`*.xcuserstate`、`DerivedData/`

---

## 9. 目录扩展与调整规则

1. **何时拆分模块内子目录**：当单个 Target（如 `Sources/CaptureEngine/`）下文件数超过约 8–10 个，或出现清晰子职责（如 `Selection/`、`Annotation/`、`Pin/`）时，在模块内部按子域建 1 层子目录，总嵌套深度尽量不超过 3 层。
2. **何时新增 SwiftPM Target**：仅当新增一块可独立编译、独立测试且边界清晰的新核心能力时，才在 `Package.swift` 新增 Target；优先复用现有 8 个 Target。
3. **何时抽取公共能力**：遵循「三次法则 / 至少两处真实复用」原则，确认被多个业务模块依赖后再提升至 `ScreenMindCore`。
4. **调整目录后的同步义务**：任何一级目录增删、Target 增减或重大目录结构调整，必须在同一次变更中同步更新：
   - `docs/PROJECT_STRUCTURE.md`（目录树与职责表）
   - `docs/README.md`（若涉及文档路径变化）
   - `AGENTS.md`（若涉及核心规则或常用命令变化）
