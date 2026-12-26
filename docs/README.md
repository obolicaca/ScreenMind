# ScreenMind 文档导航

本目录集中管理 ScreenMind 的所有正式项目文档。新增文档前请先检查是否可以直接更新已有文档，避免文档分散和重复。

## 核心文档索引

| 文档名称 | 文档路径 | 文档用途 | 何时需要阅读 | 何时需要更新 |
| :--- | :--- | :--- | :--- | :--- |
| 项目目录与文件管理规范 | [PROJECT_STRUCTURE.md](PROJECT_STRUCTURE.md) | 权威目录结构、文件分类、命名规范、临时文件与 Git 规则 | 新增/移动文件、拆分模块或开始新会话前 | 增删一级目录、新增 SwiftPM Target 或调整文件管理规范时 |
| 产品需求总纲（Master PRD） | [PRD.md](PRD.md) | 全产品定位、通用规范、快捷键总表、双模式导出规范与 5 份子 PRD 导航 | 规划功能开发、核对跨模块交互或启动任一阶段开发前 | 全局交互规则、导出策略、快捷键或阶段规划变更时 |
| 系统架构总览 | [ARCHITECTURE.md](ARCHITECTURE.md) | 四层系统架构、跨引擎数据流、状态并发、权限矩阵与冲突/风险清单 | 理解系统边界、设计模块接口、开展架构评审前 | 系统分层、模块依赖、权限或核心契约变更时 |
| 技术选型与权衡 | [architecture/tech-stack.md](architecture/tech-stack.md) | 语言、UI、捕获、OCR、SQLite、网络、热键、日志与构建选型及优缺点分析 | 评估依赖引入或技术方案替换前 | 调整关键技术栈或引入外部依赖时 |
| 模块设计与公共能力 | [architecture/module-design.md](architecture/module-design.md) | 8 模块依赖 DAG、接口契约、PRD 映射矩阵与 A/B/C 公共能力分级 | 新增模块接口、跨模块联动或抽取公共能力前 | 模块依赖关系、核心协议或公共基础设施调整时 |
| 数据模型与持久化 | [architecture/data-model.md](architecture/data-model.md) | ER 图、SQLite3 WAL + FTS5 (`trigram`) Schema、迁移策略与媒体清理规则 | 实现或修改存储表、迁移或磁盘缓存前 | 新增表/列、调整 FTS5 策略或目录布局时 |
| Windows 版架构方案 | [architecture/windows-architecture.md](architecture/windows-architecture.md) | Tauri 2 + Rust 架构、API 映射、双层离线 OCR、`Ctrl+Shift` 热键及 Phase 0–5 路线图 | 开发/评审 `windows/` 或同步双端变更前 | Windows 架构、API 策略或阶段里程碑变更时 |
| 架构决策记录（ADR） | [adr/README.md](adr/README.md) | 重要架构与技术选型决策的上下文、备选方案与权衡记录 | 准备推翻或新增重大架构方案前 | 作出或变更长期影响的架构决策时 |
| 工程开发指南 | [guides/development-guide.md](guides/development-guide.md) | CLT 构建命令、Swift 6 并发纪律、脱敏日志、无 Xcode 测试策略与多 Agent 规范 | 接手开发、编写测试或配置本机联调环境前 | 工具链、测试策略或开发规范变化时 |
| 依赖驱动开发路线图 | [ROADMAP.md](ROADMAP.md) | 依赖拓扑图与 Phase 1–5 分阶段详细交付计划、验收标准与风险分析 | 规划阶段性开发顺序或拆分任务前 | 里程碑完成、范围调整或拆分子阶段时 |
| 当前任务与进度 | [TASKS.md](TASKS.md) | 当前迭代正在推进的具体任务清单 | 接手开发、查看当前进度与下一步任务时 | 完成任务、拆分新任务或切换里程碑时 |
| UI 设计规范与主题系统 | [features/ui-design-system.md](features/ui-design-system.md) | 苹果极简黑白灰（主主题）与柑橘冰霜（备选主题）Token、双栏 OCR/AI 与 Snipaste 工具条规范 | 开发任何 UI 浮窗、按钮、配色或交互布局前 | 调整主题色板、新增主题或变更核心界面布局时 |
| AI Agent 协作规范 | [../AGENTS.md](../AGENTS.md) | 面向 AI Coding Agent 的精简规则、常用命令与 Skill 索引 | 每次 AI 会话开始开发前 | 构建命令、工程底线或 Agent 协作规则变更时 |
| 项目介绍与快速启动 | [../README.md](../README.md) | 面向开发者的项目总览与本地构建运行指南 | 首次了解项目或搭建本地环境时 | 启动方式、环境要求或核心功能列表变化时 |
| 版本变更记录 | [../CHANGELOG.md](../CHANGELOG.md) | 按版本记录新增、修改、修复与破坏性变更 | 发版前或回顾历史变更时 | 完成有用户/工程感知的阶段性变更或发布新版本时 |

## 模块级子 PRD 索引（`docs/features/`）

按分步开发顺序拆分的详细功能需求文档，实现对应 SwiftPM Target 前必读：

| 序号 | 子 PRD 文档 | 对应模块 | 目标阶段 |
| :--- | :--- | :--- | :--- |
| 01 | [菜单栏、双主题图标、偏好设置与全局基础能力](features/prd-menubar-and-settings.md) | `ScreenMindCore`、`ScreenMindApp` | Phase 1 (M1-A) |
| 02 | [截图选区、双层标注工具条与无边框贴图（Pin）](features/prd-screenshot-and-pin.md) | `CaptureEngine`、`ScreenMindApp` | Phase 2 (M1-B) |
| 03 | [双栏 OCR 识字、AI 问答、翻译对照与 MCP 扩展](features/prd-ocr-and-ai-split.md) | `OCREngine`、`AIEngine`、`ScreenMindApp` | Phase 2 (OCR) → Phase 4 (M3) |
| 04 | [超级剪贴板与 SQLite FTS5 隐私记忆库](features/prd-super-clipboard.md) | `ClipboardEngine`、`ScreenMindStorage` | Phase 3 (M2) |
| 05 | [区域/全屏录屏、多段剪辑拼接与 GIF/视频导出](features/prd-screen-recording.md) | `RecorderEngine`、`ScreenMindApp` | Phase 5 (M4) |

## Agent 工程 Skill 配置（`docs/agents/`）

| 文档名称 | 文档路径 | 文档用途 | 何时需要阅读 | 何时需要更新 |
| :--- | :--- | :--- | :--- | :--- |
| Issue Tracker 规范 | [agents/issue-tracker.md](agents/issue-tracker.md) | 约定本地 Markdown 票据存放位置（`.scratch/<feature>/`）与状态格式 | 使用 `to-spec`、`to-tickets`、`triage`、`wayfinder` 时 | 切换 Issue 追踪方式（如迁至 GitHub Issues）时 |
| 分诊标签映射 | [agents/triage-labels.md](agents/triage-labels.md) | 5 个标准分诊角色与本项目标签字符串的映射表 | 执行 Issue 分诊或更新票据状态时 | 调整分诊标签命名时 |
| 领域文档约定 | [agents/domain.md](agents/domain.md) | 约定 `GLOSSARY.md` 与 `docs/adr/` 的单上下文布局及消费规则 | 探索领域术语、记录或查阅 ADR 时 | 调整领域文档布局时 |

## 按需创建的规划目录（当前尚未创建）

以下目录将在实际产生对应文档时按需创建，不预先放置空文件：
- `docs/archive/`：已过时但仍需保留历史参考的归档文档
