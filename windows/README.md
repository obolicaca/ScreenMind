# ScreenMind Windows (`windows/`)

ScreenMind 的 **Windows 独立工程目录**（目标系统：**Windows 10 1903+ (`Build 18362`) 与 Windows 11**，支持 `x64` 与可选 `ARM64`），基于 **Tauri 2（Rust 7-crate Cargo Workspace + React 19 / TypeScript + Vite）**。

> **产品与技术规范（Spec）**：[SPEC.md](SPEC.md)  
> **架构蓝图**：[docs/architecture/windows-architecture.md](../docs/architecture/windows-architecture.md)  
> **架构决策**：[ADR-0006](../docs/adr/0006-windows-tauri2-rust-architecture.md)

## 目录隔离与双端同步约定

1. **物理目录严格隔离**：本目录存放 Windows 版**全部**源码、配置、前端、测试与构建脚本，不与根目录的 macOS 工程（`Package.swift`、`Sources/`、`Resources/`、`Tests/`、`scripts/`）混放，确保分支演进与合并零冲突。
2. **双端同步变更与验证**：任何涉及公共功能、UI/交互、6 套主题 Token、2 套 Logo、双语 Copy、SQLite Schema、AI/搜索/MCP 能力或设置项的修改，均必须按 [AGENTS.md](../AGENTS.md) 规则同步更新 macOS 与 Windows 两端，并同步执行验证（当前宿主机不支持的另一端须显式列出待补跑命令）。

## 规划中的工程结构（按 Phase 0–5 逐步落地）

- `Cargo.toml` & `crates/`：7 个严格单向依赖 DAG 的 Rust 业务引擎 crate（`screenmind-core`、`screenmind-storage`、`screenmind-capture`、`screenmind-ocr`、`screenmind-clipboard`、`screenmind-ai`、`screenmind-recorder`）
- `src-tauri/`：Tauri 2 宿主应用（全局协调、Win32 `HWND` 样式/毛玻璃/不入画、动态托盘与任务栏图标、隐藏 WebView2 搜索执行器）
- `ui/`：React 19 + TypeScript 多窗口前端（6 套主题精确 CSS 变量、2 套矢量灵焰 Logo、全部 9 类窗口模块与 Vitest 单测）
- `scripts/`：Windows 构建、测试、NSIS 安装包与便携版打包校验脚本

## 常用命令（Phase 0 脚手架就绪后生效）

```powershell
# Rust 后端检查与测试（在 windows/ 目录下执行）
cargo check --workspace
cargo test --workspace

# 前端构建与测试（在仓库根目录执行）
npm --prefix windows/ui run build
npm --prefix windows/ui test
```
