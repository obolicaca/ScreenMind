# ScreenMind

macOS 原生菜单栏效率工具（Swift 6 + SwiftUI + AppKit，macOS 14.0+，纯 SwiftPM 工程）及独立目录 `windows/` 下的 Windows 跨平台版（Tauri 2 + Rust + React/TypeScript，Windows 10 1903+ / Windows 11），围绕「所见即所捕获，所捕获即所问答」整合截图/标注/贴图、本地与 AI 增强 OCR、剪贴板记忆（SQLite FTS5 + 图片后台 OCR）、悬浮多模态 AI 问答及屏幕录制。

## 文档导航

- 文档总索引：`docs/README.md`
- 产品需求总纲与分模块子 PRD：`docs/PRD.md`、`docs/features/prd-*.md`
- 项目目录与文件管理规范：`docs/PROJECT_STRUCTURE.md`
- 产品与技术架构：`docs/ARCHITECTURE.md`
- 路线图与当前任务：`docs/ROADMAP.md`、`docs/TASKS.md`

## Commands

### macOS (SwiftPM)
- Build: `swift build`
- Test: `swift test`（需要完整 Xcode.app 提供 `XCTest`；纯 Command Line Tools 环境下不可用） / `./scripts/test.sh`
- Bundle `.app`: `./scripts/bundle-app.sh`
- Build, bundle & run: `./scripts/run.sh`

### Windows (`windows/`, Tauri 2 + Rust + React/TS)
- Rust check: `cargo check --manifest-path windows/Cargo.toml --workspace`
- Rust test: `cargo test --manifest-path windows/Cargo.toml --workspace`
- UI build: `npm --prefix windows/ui run build`
- UI test: `npm --prefix windows/ui test`

## Engineering conventions

- **Toolchain**: Swift 6 strict concurrency, macOS 14.0+ (`arm64`), no dependency on `Xcode.app`.
- **Minimal dependencies**: Prefer system frameworks (`ScreenCaptureKit`, `Vision`, `libsqlite3` + FTS5, `Carbon` hotkeys, `Security` Keychain).
- **Secrets**: API keys live exclusively in macOS Keychain — never write secrets to UserDefaults, SQLite, or plain files.
- **App lifecycle**: Menu bar app (`LSUIElement = true`) using `NSPanel` for floating overlays/windows.

## Git 工作流规范

- **强制先本地提交（每次修改必提交）**：每次完成代码、配置或文档修改并验证通过后，**必须**自动在当前本地分支执行 `git commit`（使用清晰的提交信息），确保每次改动都有独立、可追溯的本地提交记录，无需等待用户再次提醒。
- **严禁自动推送远程与自动合并（推送权归用户）**：本地提交后**严禁**自动执行 `git push` 或合并回 `main`；是否推送到远程仓库及何时推送，**必须由用户本人明确指令确认后方可执行**。

### 身份与隐私合规规范（强制执行）

所有后续开发与协作的 AI Agent 在执行任何代码修改、文档编写、`git commit` 或 `git push` 操作时，**必须严格遵守以下规则**：

1. **固定提交身份**：本仓库所有提交的 Git Author 与 Committer 必须固定为 `obolicaca <1936627702@qq.com>`。每次提交前必须确认本地 `git config user.name` 为 `obolicaca`、`git config user.email` 为 `1936627702@qq.com`，严禁使用任何公司企业邮箱、公司花名、真实姓名或工作账号。
2. **严禁出现任何雇主/云厂商关联信息与敏感数据**：代码、注释、文档、测试、网站、提交信息及版本历史中，严禁写入：
   - 任何与所在公司/云厂商相关的个人信息、企业邮箱域名、工号、花名或内部账号；
   - 任何企业安全水印进程标识、公司内网代理地址/端口、未公开内部模型名或公司内部工具/项目名称；
   - 任何真实 API Key、Token、密钥、凭据，或包含个人本机用户名的绝对路径（如 `/Users/<username>/...`）。
3. **严禁提交办公设备截图**：禁止将任何在公司办公设备留存或截取的屏幕截图、录屏或界面图提交到仓库及 Git 历史中，避免隐藏/可见防泄密水印或工作信息外泄；官网展示与文档默认使用纯代码/CSS/矢量示意图。如需补充截图，仅可在个人纯净设备上新截并经人工核查无水印与敏感信息后提交。
4. **提交与推送前必检**：每次 `git commit` 或 `git push` 前，必须核查 `user.name`、`user.email`、暂存文件列表及内容 diff，确保零密钥、零办公截图、零公司关联痕迹。

### macOS / Windows 双端目录隔离与同步开发验证规范（强制执行）

为确保 macOS 与 Windows 两端长期干净演进、合并零冲突且功能体验 1:1 一致，所有 AI Agent 必须严格遵守以下规则：

1. **严格目录隔离**：
   - macOS 全部源码、资源、测试与脚本仅存放在根目录 `Package.swift`、`Sources/`、`Resources/`、`Tests/`、`scripts/`；
   - Windows 全部源码、配置、前端、测试与脚本**必须严格独立存放于根目录 `windows/` 下**，严禁与 macOS 目录混放或散落到仓库根目录。
2. **双端同步变更**：
   - 无论修改 macOS 还是 Windows 任一端的公共功能、界面交互、6 套主题 Token、2 套 Logo、双语 Copy、SQLite Schema、AI/联网搜索/MCP 协议能力或偏好设置项，都**必须同步在另一端落实等价变更**，保持 1:1 一致；
   - 仅纯底层平台专属修复（如 macOS TCC 权限或 Windows Win32 `HWND`/UIPI 细节）可单端修改，但须在提交信息与说明中明确标注单端原因。
3. **双端同步验证**：
   - 每次涉及双端变更后，必须同步执行两端编译与自动化测试验证（macOS：`swift build` + `./scripts/test.sh`；Windows：`cargo check --manifest-path windows/Cargo.toml --workspace` + `cargo test --manifest-path windows/Cargo.toml --workspace` + `npm --prefix windows/ui run build` + `npm --prefix windows/ui test`）；
   - 当当前宿主机操作系统仅能运行其中一端工具链时（例如 Windows 无法运行 `swift build`/`swift test`，或 macOS 无法运行 Win32 原生集成测试），**必须**对另一端执行静态一致性审查，并在回复与记录中显式列出另一端尚未执行的验证命令与待复核项，严禁谎报未实际跑过的测试通过。

## 项目目录与文件管理

详细规范见 `docs/PROJECT_STRUCTURE.md`，以下为所有会话长期生效的核心规则：

1. 开始开发前，根据任务需要阅读 `docs/PROJECT_STRUCTURE.md`。
2. 新增文件前，必须先检查项目现有目录和同类文件，判断是否存在可以复用的实现或已经约定的位置。
3. 所有新增文件必须符合项目目录管理规范与命名规则（严禁 `_new`、`_old`、`_backup`、`_copy`、`_final` 等命名）。
4. 禁止在项目根目录随意创建临时文件、截图、测试脚本、分析报告和代码备份。
5. 所有一次性开发文件统一放入 `.tmp/`（按 `debug/`、`screenshots/`、`experiments/`、`reports/`、`data/` 分类并按任务建子目录）。
6. 正式项目文档统一按照 `docs/` 中的分类管理，优先更新已有文档而非重复创建。
7. 可复用工程脚本统一放入 `scripts/`。
8. 新增功能优先遵循已有业务模块结构（`Sources/<Engine>/` 与 `Sources/ScreenMindApp/`）。
9. 避免重复创建职责相似的目录、文件和文档。
10. 新增一级目录或调整核心目录结构时，必须有明确的工程理由，并同步更新 `docs/PROJECT_STRUCTURE.md`。
11. 任务结束后检查本次新增文件是否放置正确，清理本次产生且已无价值的临时文件。
12. 禁止随意删除用户文件、其他 Agent 的工作文件、用途不明的文件和未提交修改。
13. 项目实际目录与规范发生变化时，及时更新相应的文档和导航（`docs/PROJECT_STRUCTURE.md`、`docs/README.md`、`AGENTS.md`）。

## Agent skills

### Issue tracker

Local markdown files under `.scratch/<feature>/`. See `docs/agents/issue-tracker.md`.

### Triage labels

Default five canonical roles (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout (`GLOSSARY.md` and `docs/adr/` at repo root). See `docs/agents/domain.md`.
