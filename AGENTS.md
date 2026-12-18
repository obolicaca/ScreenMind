# ScreenMind

macOS 原生菜单栏效率工具（Swift 6 + SwiftUI + AppKit，macOS 14.0+，纯 SwiftPM 工程），围绕「所见即所捕获，所捕获即所问答」整合截图/标注/贴图、本地与 AI 增强 OCR、剪贴板记忆（SQLite FTS5 + 图片后台 OCR）、悬浮多模态 AI 问答及屏幕录制。

## 文档导航

- 文档总索引：`docs/README.md`
- 产品需求总纲与分模块子 PRD：`docs/PRD.md`、`docs/features/prd-*.md`
- 项目目录与文件管理规范：`docs/PROJECT_STRUCTURE.md`
- 产品与技术架构：`docs/ARCHITECTURE.md`
- 路线图与当前任务：`docs/ROADMAP.md`、`docs/TASKS.md`

## Commands

- Build: `swift build`
- Test: `swift test`（需要完整 Xcode.app 提供 `XCTest`；纯 Command Line Tools 环境下不可用）
- Bundle `.app`: `./scripts/bundle-app.sh`
- Build, bundle & run: `./scripts/run.sh`

## Engineering conventions

- **Toolchain**: Swift 6 strict concurrency, macOS 14.0+ (`arm64`), no dependency on `Xcode.app`.
- **Minimal dependencies**: Prefer system frameworks (`ScreenCaptureKit`, `Vision`, `libsqlite3` + FTS5, `Carbon` hotkeys, `Security` Keychain).
- **Secrets**: API keys live exclusively in macOS Keychain — never write secrets to UserDefaults, SQLite, or plain files.
- **App lifecycle**: Menu bar app (`LSUIElement = true`) using `NSPanel` for floating overlays/windows.

## Git 工作流规范

- **默认本地提交**：每次完成代码修改并验证通过后，默认自动在当前本地分支提交 `git commit`（使用清晰的提交信息），无需等待用户再次提醒。
- **不自动推送与合并**：上述自动提交仅限当前本地分支；除非用户明确指令，不得自动执行 `git push` 或合并回 `main`。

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
