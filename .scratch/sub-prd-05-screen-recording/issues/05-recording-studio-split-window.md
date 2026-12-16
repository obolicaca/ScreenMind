# Ticket 05: 阶段三 1:1 等宽录屏回放剪辑与 GIF/视频导出工作台

Status: ready-for-agent
Spec: .scratch/sub-prd-05-screen-recording/spec.md
Blocked by: 01, 03

## Scope
1. 新增 `Sources/ScreenMindApp/Recorder/RecordingStudioViewModel.swift`：管理 `AVPlayer` 播放、自动跳过剔除段、全屏状态、`TimelineDocument` 编辑、参数配置、实时体积预估、异步导出进度、最近导出文件路径跟踪与安全删除状态。
2. 新增 `Sources/ScreenMindApp/Recorder/RecordingTimelineView.swift`：交互式多段拼接时间轴（点击定位红线、`S` 分割、首尾及内部边界拖拽微调、双击/`Backspace` 剔除与恢复、底栏拼接顺序与总时长、`重置`）。
3. 新增 `Sources/ScreenMindApp/Recorder/RecordingStudioWindowController.swift` 与左右栏视图（`RecordingPlayerPaneView.swift` + `RecordingExportPaneView.swift`）：
   - 严格 50% / 50% 等宽双栏，复用 `SplitPaneLayoutMath` 锁死顶栏 `转为 GIF 动图 | 导出视频 (MP4 / MOV)` 分段中缝与下方分割线对齐；
   - 左栏支持实时美化底框预览、播放控制条（`Space`、`0.5x/1x/1.5x/2x`、循环、静音、`F` 全屏影院模态预览）；
   - 右栏含顶置单行工具条（重新录制、截当前帧、贴图 Pin、当前帧 OCR、分割、打开目录、两档确认 `🗑️ 删除浮层`、`✨ 发给 AI 分析`）、GIF/视频编码参数卡、美化与特效卡及吸底导出卡（实时体积预估、`复制`、拆分导出主按钮 `[⬇ 导出 | ▾]`、底部默认路径显示/`更改`/`另存到其他位置…`）。
4. 支持苹果极简黑白灰 / 柑橘冰霜双主题、中英双语（`L10n`）与全局 `.darkTooltip(...)`。
