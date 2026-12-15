# 当前开发任务与进度（Tasks）

> 里程碑总览见 [ROADMAP.md](ROADMAP.md)；产品总纲与 5 份子 PRD 见 [PRD.md](PRD.md)；架构总览见 [ARCHITECTURE.md](ARCHITECTURE.md)。

## 已完成（M0 + Phase 1 骨架 + 全局架构设计）
- [x] 初始化本地 Git 仓库、SwiftPM 多模块工程与打包签名脚本（`scripts/bundle-app.sh`、`scripts/run.sh`）
- [x] 定稿 5 页交互原型、双主题与双定稿 Logo（G1 / S3）、UI 规范与全套总纲/子 PRD（`ab31a73`）
- [x] **子 PRD 01（底座）**：在 `ScreenMindCore` 完成双主题 Token（`AppTheme` / `ThemePalette`）、`AppSettings` + `SettingsStore`、`KeychainStore`、`HotKeyManager`（`Carbon` 全局热键）、`PermissionChecker` 与 `ExportDestinationManager`
- [x] **全引擎接口预留**：为 `ScreenMindStorage`、`CaptureEngine`、`OCREngine`、`ClipboardEngine`、`AIEngine`、`RecorderEngine` 预留清晰可编译的协议接口与桩实现
- [x] **子 PRD 01（壳层 UI）**：在 `ScreenMindApp` 实现 `LSUIElement` 菜单栏 `18pt` 模板图标、`312pt` Control Center `NSPopover`、G1 / S3 双主题矢量图标、`790pt` 10 项分组偏好设置窗口与 `AppCoordinator`
- [x] **全局架构与规划定稿**：完成系统架构（`ARCHITECTURE.md`）、技术选型（`tech-stack.md`）、模块与公共能力（`module-design.md`）、数据模型（`data-model.md`）、4 份 ADR（`docs/adr/`）、开发指南（`development-guide.md`）与依赖驱动路线图（`ROADMAP.md`）

---

## 已完成：Phase 2（子 PRD 02 — 截图选区、双层标注工具条与无边框贴图 Pin）

- [x] **T1：公共底座补全、模块接缝升级与 `TASKS.md` 细化**
  - [x] 在 `ScreenMindCore` 补全 `AppLogger`（按模块 `os.Logger`）与 `ScreenMindError`
  - [x] 在 `Package.swift` 为 `CaptureEngine` 链接 `AppKit`/`CoreImage`/`ScreenCaptureKit`/`UniformTypeIdentifiers` 并注册 `CaptureEngineTests`
  - [x] 升级 `CaptureModels` / `CaptureService` 对外契约并在 `ClipboardManaging` 补齐 `ingestCapturedImage` 接缝
  - [x] 验证 `swift build` 与 `scripts/test.sh`（Swift Testing，6 项基线测试全绿）通过
- [x] **T2：多屏 `ScreenCaptureKit` 快照、坐标换算、窗口智能吸附与像素取色**
  - [x] 实现 `CoordinateMapper`（AppKit ↔ Quartz 多屏坐标与 Backing Scale 像素裁剪换算）
  - [x] 实现 `WindowHitDetector`（可见窗口 z-order 筛选与鼠标悬停吸附）
  - [x] 实现 `PixelColorSampler`（像素取色 `HEX`/`RGB` 与放大镜子图采样）
  - [x] 实现 `ScreenSnapshotter`（多显示器原生 Retina 快照 + 活动窗口捕获）并接入 `CaptureService`
  - [x] 完成 T2 单元测试（多屏/副屏负坐标/2x 裁切/窗口命中/取色格式）
- [x] **T3：8 种矢量标注引擎、撤销重做栈、滚轮防抖与 2x Retina 离屏合成器**
  - [x] 实现 `AnnotationModels`（形状/线箭 5 线型/画笔/荧光笔/毛玻璃高斯模糊与马赛克/步骤标/文字/双模式橡皮擦）
  - [x] 实现 `AnnotationDocument`（暂态二次选中编辑、位移缩放改色、整条/局部擦除、`⌘Z/⇧⌘Z/清空` 撤销栈、步骤号自增重置、滚轮缩放选中图形）
  - [x] 实现 `WheelStepperFilter`（触控板滚轮累加阈值与惯性防抖，线宽 `1–18px` / 橡皮擦默认 `8px` 范围 `3–48px`）
  - [x] 实现 `AnnotationRenderer`（线程安全 `NSLock` 模糊缓存、2x Retina 合成、`CIGaussianBlur` 预缓存无灰块、矢量独立透明层局部擦除不伤底图、极细矩形圆角安全防护）
  - [x] 完成 T3 单元测试（含真实像素级局部擦除底图完整性、模糊合成与极细矩形安全回归测试）
- [x] **T4：多屏全屏选区覆盖层、8 控制点微调与像素放大镜取色 UI**
  - [x] 实现多屏 `SelectionOverlayPanel`（`.screenSaver` + `canJoinAllSpaces` + `fullScreenAuxiliary`）与 `SelectionOverlayController`（跨屏切换隔离与未确认不弹工具条）
  - [x] 实现 `SelectionCanvasView`（暗色遮罩挖空、窗口吸附高亮、8 控制点缩放、方向键 1px 微调、顶部 `W × H` 尺寸气泡、`Esc`/右键取消、`mouseExited` 清理）
  - [x] 实现 `MagnifierLoupeView`（像素放大镜、实时 `HEX`/`RGB` 切换、`C` 复制色值、`⌃⌘C` 独立取色模式）
  - [x] 打通 `⌃⇧⌘A` 重复上次选区恢复
- [x] **T5：Snipaste 双层悬浮工具条、调色板、原地文字与全局 `ToastHUD`**
  - [x] 实现单行 12pt 圆角主工具条（4 大分组、触底自动翻转防出屏、双模式保存 `⌘S`+`▾`、独立复制 `⌘C`、完成 `✓`、`canBecomeKey=false` 防抢焦点）
  - [x] 实现单行可折叠二级动态属性条（固定 `68pt × 24pt` 纯单圆点防抖滚轮指示器、3pt 单次撤销透明度滑块、步骤标字号、5 预设色）
  - [x] 实现 `ColorPalettePopoverView`（18 精选色 + 系统任意取色器 + HEX 输入）与右侧防裁切定位
  - [x] 抽取跨模块共享 `AnnotationCanvasInteractor`（画布内原地无框文字输入、二次选中唤起属性条、双模式深墨黑 `#1D1D1F` 实线/虚线橡皮擦光标）
  - [x] 实现跨模块共享 `ToastHUD`
- [x] **T6：无边框桌面贴图、`Space` 原地无遮罩二次标注与 5 组右键菜单**
  - [x] 实现 `PinImageTransformer`（90° 旋转、水平/垂直翻转、灰度滤镜、缩放与缩略图尺寸换算）及 3 项像素级单元测试
  - [x] 实现 `PinWindowManager`（多贴图管理、`activePinCount` & `clickThroughCount` 同步、`⌥⌘P` 批量显隐、菜单栏恢复穿透贴图、剪贴板新建与文件替换）
  - [x] 实现 `PinnedImagePanel` / `PinPanelContextActions` & `PinnedImageCanvasView`（无边框阴影、拖拽、滚轮缩放 `35%–200%` + HUD、`⌥/⇧+滚轮` 透明度 `25%–100%`、双击关闭、`⇧+双击` 缩略图、鼠标穿透 `⌥⌘T` + 屏幕内钳制退出胶囊）
  - [x] 实现左键聚焦按 `Space` 原地无全屏暗色遮罩二次标注与再按 `Space` 2x 合成保存（`Esc` 逐级退出工具，编辑期锁定贴图缩放防变形）
  - [x] 实现 `PinContextMenuBuilder`（完整 5 组级联原生毛玻璃 `NSMenu`：输出/OCR/AI、显示行为、缩放/透明度滑块/图像旋转翻转灰度重置、资产管理、生命周期与只读尺寸锁定）
- [x] **T7：全链路联调、自动化测试、Code Review、打包输出与验收交付**
  - [x] 在 `AppCoordinator` 替换 `⇧⌘A` / `⌥⌘P` / `⌃⇧⌘A` / `⌃⌘C` 为真实编排，支持聚焦贴图响应 `⇧⌘O`/`⌥⌘A`、接入双模式保存、剪贴板入库接缝与 OCR/AI/录屏交接回调
  - [x] 迁移全量测试至 Swift 6 原生 `Testing` 框架并新增 `scripts/test.sh`，完成 `20/20` 全绿回归测试（覆盖 8 个 Suite）
  - [x] 完成双轴 Code Review（Standards + Spec），修复全部高优缺陷与代码重复
  - [x] 通过 Debug + Release（`3.8 MB` 原生 `arm64`）生产构建、代码签名校验与实机启动冒烟测试
  - [x] 输出最终 Mac 软件至 `.output/ScreenMind.app`，同步 `docs/PROJECT_STRUCTURE.md`、`docs/guides/development-guide.md`、`CHANGELOG.md` 并完成本地 Git 提交

---

## 后续待开发阶段（按依赖路线图顺排）
- [ ] **Phase 2C（子 PRD 03 前半：本地离线 OCR）**：在 `OCREngine` 实现 `VNRecognizeTextRequest` 离线识别与 `ScreenMindApp` 1:1 等宽双栏 OCR 窗口
- [ ] **Phase 3（子 PRD 04：超级剪贴板）**：在 `ScreenMindStorage` + `ClipboardEngine` 实现 SQLite3 + FTS5、后台图片 OCR、`480pt / 960pt` 浮窗、隐私过滤与自动粘贴
- [ ] **Phase 4（子 PRD 03 后半：AI 问答 / 翻译 / 联网 / MCP）**：在 `AIEngine` 实现多提供商 SSE 流式对话（含本机 LocalProxy `openai/gpt-4o` 实测）、翻译对照、联网搜索、MCP 与 `⌥⌘A` 抓窗口问 AI
- [ ] **Phase 5（子 PRD 05：屏幕录制与导出）**：在 `RecorderEngine` 实现区域/全屏录屏、系统音+麦克风、多段拼接时间轴、GIF/MP4 导出、删除与双模式保存
