# 架构决策记录（Architecture Decision Records, ADR）

本目录记录 ScreenMind 在技术选型、系统架构与工程治理中的重要决策及其背后的权衡依据，遵循 [docs/agents/domain.md](../agents/domain.md) 与 [docs/PROJECT_STRUCTURE.md](../PROJECT_STRUCTURE.md) 约定（命名格式：`NNNN-kebab-case.md`）。

## 决策索引

| 编号 | 决策标题 | 状态 | 关联模块 |
| :--- | :--- | :--- | :--- |
| [0001](0001-pure-swiftpm-native-stack.md) | 采用纯 SwiftPM + Swift 6 + SwiftUI/AppKit 原生栈（零 Electron / 无 Xcode 强依赖） | 提议中（待确认） | 全局工程 |
| [0002](0002-system-sqlite3-fts5-trigram.md) | 采用系统内置 `libsqlite3` + WAL + FTS5（`trigram`）与磁盘分离存储 | 提议中（待确认） | `ScreenMindStorage`、`ClipboardEngine` |
| [0003](0003-acyclic-engines-and-coordinator-seam.md) | 强制业务引擎横向零耦合，通过 `AppCoordinator` 编排跨引擎联动 | 提议中（待确认） | 全部业务引擎、`ScreenMindApp` |
| [0004](0004-keychain-secrets-and-debug-endpoint-isolation.md) | 密钥严格托管于 macOS Keychain，本地联调端点（LocalProxy）通过 `#if DEBUG` 隔离 | 提议中（待确认） | `ScreenMindCore`、`AIEngine` |
| [0005](0005-pi-style-swift-ai-harness-and-mcp.md) | 采用「Pi 风格」纯 Swift 6 轻量 AI Harness 与零依赖原生 MCP 客户端 | **已采纳** | `AIEngine`、`ScreenMindCore`、`ScreenMindApp` |
| [0006](0006-windows-tauri2-rust-architecture.md) | Windows 版采用 Tauri 2 + Rust 引擎 + 双层离线 OCR 与 `Ctrl+Shift` 热键体系 | **已采纳** | `windows/`（全模块） |

## 新增 ADR 规范
- 仅记录具有长期影响、修改成本较高或存在明显备选方案的架构决策。
- 若未来推翻已有 ADR，**不删除旧文件**，而是新增一篇 ADR 并在旧文档顶部标注 `Superseded by ADR-NNNN`。
