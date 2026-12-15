# ADR-0001：采用纯 SwiftPM + Swift 6 + SwiftUI/AppKit 原生栈

- **状态**：提议中（待架构评审确认）
- **日期**：2026-12-15

## 背景
ScreenMind 是一款常驻 macOS 菜单栏的高频屏幕捕获、OCR、剪贴板与 AI 工具，需要极低内存占用、毫秒级热键响应、多屏透明无边框浮窗与原生 `ScreenCaptureKit` / `Vision` 能力，同时当前开发机仅安装 Command Line Tools（无 `Xcode.app`）。

## 决策
1. 使用 **Swift 6（Strict Concurrency）+ SwiftUI（业务视图）+ AppKit（`NSStatusItem` / `NSPanel` / 画布 / 系统面板）**。
2. 工程完全以 **Swift Package Manager (`Package.swift`)** 管理 8 个独立 Target，配合 `scripts/bundle-app.sh` 组装与签名 `.app`，不引入 `.xcodeproj`。
3. 系统框架优先（`ScreenCaptureKit`、`Vision`、`Carbon`、`Security`、`AVAssetWriter`、`libsqlite3`），保持零重型第三方依赖。

## 备选方案
- **Electron / Tauri**：跨平台生态丰富，但 Electron 常驻内存高且 macOS 多屏无边框覆盖层、窗口吸附、ScreenCaptureKit 需大量原生桥接代码；Tauri 同样面临深层 AppKit 窗口控制与双向 FFI 维护负担。
- **Xcode Project (`.xcodeproj`)**：在纯 CLT 环境无法构建，且 `project.pbxproj` 在多 AI Agent 协作下极易产生合并冲突。

## 影响
- **正向**：静态内存低、冷启动快、多 Agent 协作零工程文件冲突、长期升级成本低。
- **权衡**：本机纯 CLT 环境无法直接执行依赖 `XCTest` 的 `swift test`，需通过 CI（macOS Runner）及本机轻量验证手段补齐回归覆盖。
