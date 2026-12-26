# ADR-0006：Windows 版采用 Tauri 2 + Rust 引擎 + 双层离线 OCR 与 Ctrl+Shift 热键体系

- **状态**：已采纳（2026-12-26）
- **关联分支**：`feat/windows-version`
- **详细方案**：[windows-architecture.md](../architecture/windows-architecture.md)

## 背景

ScreenMind 现有 macOS 版基于纯 Swift 6 + SwiftUI + AppKit（8 个 SwiftPM 模块）。现需在独立分支 `feat/windows-version` 上构建兼容 **Windows 10 1903+ (`Build 18362`) 与 Windows 11**（`x64` / 可选 `ARM64`）的桌面版，要求在 6 套毛玻璃主题、2 套灵焰 Logo、11 项设置及全部核心功能上与 macOS 最新源码保持 1:1 复刻，同时严格不破坏现有 macOS 工程与 `website/`。

## 决策

1. **技术栈**：采用 **Tauri 2（Rust 7-crate Cargo Workspace 业务引擎 + React 19 / TypeScript + Vite 多窗口前端）**。
   - 底层系统能力（DXGI/WGC、WASAPI Loopback、Media Foundation、Win32 `HWND` 非激活/穿透/不入画、Acrylic/Mica、Credential Manager/DPAPI、`RegisterHotKey`、SQLite WAL+FTS5）全部由 Rust 透过 `windows-rs` / `rusqlite` / `tokio` 原生调用，零 GC 停顿；
   - 表现层直接复用 6 套主题精确色板 Token 与 `website/` 风格，借助系统自带 WebView2 控制包体（~15–25 MB）与常驻内存，并直接以隐藏 WebView2 执行免 Key 9 引擎联网搜索。
2. **双层离线 OCR 策略**：
   - **默认使用系统内置 `Windows.Media.Ocr`**（零额外安装包体积、开箱即用）；
   - 在「偏好设置 → OCR 与翻译」提供 **可选下载的离线增强 ONNX 模型（PaddleOCR / RapidOCR 精简版）**，由用户自主决定是否下载、缓存、切换、校验或删除，避免强行增大基础安装包。
3. **最低系统版本与录屏兼容**：
   - 支持 **Windows 10 1903+ 与 Windows 11**；
   - Win10 2004+ / Win11 启用原生 `WDA_EXCLUDEFROMCAPTURE` 不入画与无黄框 WGC；Win10 1903 自动降级为录制期间避让/收起红框与 HUD。
4. **默认全局快捷键映射（`⌘ → Ctrl`）**：
   - 以 **`Ctrl + Shift`** 组合为主（`Ctrl+Shift+A` 截图、`Ctrl+Shift+O` OCR、`Ctrl+Shift+R` 录屏、`Ctrl+Shift+V` 剪贴板，`Ctrl+Alt+A` 抓窗口 AI、`Ctrl+Alt+P` 贴图显隐、`Ctrl+Shift+Alt+A` 重复选区、`Ctrl+Alt+C` 取色）；
   - 当 `RegisterHotKey` 报系统占用冲突或内部绑定重复时，**主动弹出提醒并在设置页标红高亮**，由用户一键重新录制解决。

## 备选方案权衡

- **WPF / WinUI 3 (.NET 9)**：Win32 操控直接，但 WinUI 3 在 Win10 1903 多无边框透明浮窗受限，且 6 套毛玻璃主题、Markdown 与表格复制需重造大量轮子。
- **Electron**：Web 还原度同样高，但自带 Chromium 导致安装包 150 MB+ 且多透明浮窗常驻内存偏高。
- **默认内置 18 MB ONNX 模型**：开箱精度更高，但用户明确希望保持安装包轻巧并将离线模型下载权交给设置页按需管理。

## 影响

- 新增独立一级目录 `windows/`（与 `Sources/`、`Package.swift`、`website/` 物理隔离）。
- 同步更新 `docs/PROJECT_STRUCTURE.md`、`docs/README.md`、`docs/adr/README.md`、`AGENTS.md` 与 `.gitignore`。
- 所有密钥与令牌严格托管于 Windows Credential Manager / DPAPI，零明文落盘。
