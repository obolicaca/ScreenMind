# Changelog

本文件记录 ScreenMind 的重要版本变更，格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)。

## [Unreleased]

### Added
- **Phase 2 / 子 PRD 02（截图选区、双层标注工具条与无边框贴图 Pin）**：
  - `CaptureEngine`：新增多屏 `ScreenCaptureKit` 原生 Retina 快照采集（`ScreenSnapshotter`）、AppKit↔Quartz 多屏坐标换算（`CoordinateMapper`）、窗口 z-order 自动吸附（`WindowHitDetector`）、像素取色与 11×11 放大镜采样（`PixelColorSampler`）、8 种矢量标注引擎与撤销重做栈（`AnnotationModels` / `AnnotationDocument`）、触控板防抖滚轮过滤器（`WheelStepperFilter`）、2x Retina 线程安全毛玻璃模糊与局部橡皮擦无损合成器（`AnnotationRenderer`）、贴图几何/灰度变换（`PinImageTransformer`）。
  - `ScreenMindApp`：新增多屏全屏选区覆盖层（`SelectionOverlayController` / `SelectionCanvasView` / `MagnifierLoupeView`）、Snipaste 风格双层悬浮工具条与调色板（`AnnotationToolbarView` / `AnnotationPropertyBarView` / `ColorPalettePopoverView`）、共享交互器与浮窗提示（`AnnotationCanvasInteractor` / `ToastHUD`）、纯净无边框桌面贴图与 `Space` 原地无遮罩二次标注（`PinWindowManager` / `PinnedImagePanel` / `PinPanelContextActions` / `PinnedImageCanvasView` / `PinContextMenuBuilder`）。
  - `ScreenMindCore` & 工具链：新增 `AppLogger`、`ScreenMindError` 与支持纯 Command Line Tools 运行 Swift Testing 的 `scripts/test.sh`；新增 `Tests/CaptureEngineTests` 覆盖 15 项截图/标注/渲染/贴图回归用例（全套 20/20 通过）。
- **Phase 1 / 子 PRD 01 骨架与全局架构文档**：完成菜单栏 `312pt` Control Center `NSPopover`、G1/S3 双主题图标、10 项分组偏好设置、`KeychainStore`、`HotKeyManager`、`ExportDestinationManager` 与系统架构 / ADR / 依赖路线图文档。
- 初始化 SwiftPM 多模块工程骨架（`ScreenMindCore`、`ScreenMindStorage`、`CaptureEngine`、`OCREngine`、`ClipboardEngine`、`AIEngine`、`RecorderEngine`、`ScreenMindApp`）与 4 个测试目标。
- 添加应用资源配置（`Resources/Info.plist`、`Resources/ScreenMind.entitlements`）与打包启动脚本（`scripts/bundle-app.sh`、`scripts/run.sh`）。
- 建立工程化目录规范、文档导航及 AI Agent 协作配置（`AGENTS.md`、`docs/PROJECT_STRUCTURE.md`、`docs/README.md`、`docs/ROADMAP.md`、`docs/TASKS.md`、`docs/agents/`）。
