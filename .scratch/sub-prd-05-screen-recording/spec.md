# Spec: 子 PRD 05 — 区域/全屏录屏、多段剪辑拼接时间轴、GIF/视频硬件导出与 DMG 分发

Status: ready-for-agent
Spec-ID: sub-prd-05-screen-recording
Related-PRD: docs/features/prd-screen-recording.md, docs/PRD.md, docs/features/ui-design-system.md
Related-ADRs: ADR-0001, ADR-0003

---

## Problem Statement

在日常开发调试、Bug 复现、产品演示与写技术文档时，仅靠静态截图无法表达连续交互过程与系统声音；而现有的 macOS 录屏流程割裂且繁琐：

1. **选区重复操作**：用户刚用截图工具框选好精确区域，临时决定改为录屏时，传统工具往往要求取消截图再重新框选一次。
2. **系统内录门槛高**：许多录屏工具需要安装第三方虚拟声卡驱动才能录制系统声音，且录制过程中缺乏暂停/继续、临时画笔圈注重点与点击波纹/按键提示。
3. **轻剪辑与格式导出链条过长**：录完 10–30 秒演示后，若中间出现误操作、等待加载或停顿，用户不得不打开笨重的专业视频剪辑软件裁切拼接，再找第三方工具或 FFmpeg 转成体积合适的 GIF 或 MP4。
4. **导出路径与废片清理不便**：用户既希望高频演示一键直存到默认目录并自动可粘贴，又希望偶尔能弹出 macOS 原生保存对话框另存到项目文件夹；对于录废的片段或刚导出的错误文件，也缺乏就地一键移入废纸篓的安全清理手段。
5. **与现有工作流割裂**：录屏回放中的关键帧无法直接置顶贴图（Pin）、一键离线 OCR 识字或送入多模态 AI 分析，导出的成品也不会自动进入超级剪贴板历史；同时项目尚缺标准 DMG 分发镜像打包能力。

---

## Solution

基于 macOS 原生 `ScreenCaptureKit` 与 `VideoToolbox` 硬件编码，在保持零第三方依赖、纯原生轻量体验的前提下，打造三阶段闭环录屏工作台与原生 DMG 分发能力：

1. **阶段一 · 选区直达与极简录前配置**：
   - 从截图或贴图编辑工具条点击「录屏」时，直接继承当前选区与显示器坐标并立即开录，零二次框选；
   - 通过 `⇧⌘R` 或菜单栏独立进入时，提供全屏 / 自由框选 / `16:9` / `4:3` / `1:1` 范围切换、实时分辨率显示，以及涵盖系统声音内录（免虚拟声卡）、麦克风人声、鼠标点击波纹、快捷键气泡回显、3 秒倒计时与 `60 / 30 fps` 的极简无阴影参数条。
2. **阶段二 · 不入画红框与可控悬浮 HUD**：
   - 录制区域四周显示不入画的醒目红色边界与 `● REC 00:xx` 顶部徽标，菜单栏图标同步切换为红点实时计时；
   - 悬浮控制条实时展示时长、体积估算与音频电平，支持零音画漂移的暂停/继续、录制中临时画笔圈重点（可一键清除）、丢弃重录及「停止并剪辑导出」（亦可再次按 `⇧⌘R` 停止）。
3. **阶段三 · 1:1 严格等宽回放剪辑与多格式导出工作台**：
   - 左右两栏严格保持 50% / 50% 等宽对称，统一单行顶栏中央的 `转为 GIF 动图 | 导出视频 (MP4 / MOV)` 分段切换器中缝像素级锁死对齐下方 50% 竖向分割线；
   - 左栏提供带实时画框美化预览的播放器、倍速/循环/静音控制、`F` 全屏沉浸影院回放，以及支持定位红线、`S` 多段分割、拖拽入出点与内部分割线、双击或 `Backspace` 无损剔除/恢复片段、自动跳段回放与一键重置的拼接时间轴；
   - 右栏顶置单行快捷工具条整合重新录制、截取当前帧、当前帧贴图（Pin）、当前帧 OCR、分割、打开目录、两档确认的「🗑️ 删除」浮层（移入废纸篓删除最近导出文件 / 彻底删除本次录屏并返回）及「✨ 发给 AI 分析」；
   - 右栏参数与导出区支持 GIF（帧率、缩放、色彩压缩、循环、静止帧去重）与原生硬件加速视频（`MP4 · H.264`、`MP4 · HEVC`、`MOV`、原画/标准/轻量画质、帧率、保留音轨）、4 档画框美化底框与留白边距、实时输出体积预估、一键复制成品、全局双模式导出（默认 `~/Movies/ScreenMind/` 或弹出 `NSSavePanel` 另存为，底部支持直接更改默认目录），且导出成品自动入库超级剪贴板。
4. **分发打包闭环**：
   - 提供可重复执行的原生 macOS DMG 镜像打包流程，产出带 `/Applications` 快捷链接的压缩安装包与校验值。

---

## User Stories

### A. 阶段一：录屏唤出、直达录制与录前参数配置
1. As a user who just selected a screenshot region, I want clicking the record button on the screenshot toolbar to immediately lock that exact region and start recording without asking me to re-select or confirm, so that switching from screenshot to recording is effortless.
2. As a user editing a pinned desktop image with `Space`, I want clicking the record button on the Pin toolbar to exit editing and start recording the Pin's exact screen area, so that I can record activity inside a known bounding box immediately.
3. As a keyboard-driven user, I want pressing `⇧⌘R` or clicking「录制屏幕」in the menu bar popover to open a multi-display recording setup overlay, so that I can configure a fresh recording from anywhere.
4. As a user preparing a demo, I want one-click aspect mode pills (`全屏`, `自由框选`, `16:9`, `4:3`, `1:1`) with live `W × H` pixel readout, so that I can quickly match video proportions for slides, GitHub issues, or social posts.
5. As a user capturing a software walkthrough with sound, I want native system audio recording enabled without installing any third-party virtual audio driver, so that app audio is captured cleanly out of the box.
6. As a user narrating a bug reproduction, I want an optional microphone toggle that requests macOS Microphone permission only when turned on, so that my mic stays untouched when recording silent demos.
7. As a user making instructional clips, I want pre-recording toggles for mouse click ripples, keystroke bubble display, 3-second countdown, and frame rate (`60 fps` / `30 fps`), so that recordings are clear and expressive.
8. As a user who changes my mind before recording starts, I want pressing `Esc` or clicking Cancel during setup or countdown to dismiss cleanly without leaving stray files on disk, so that cancelling is instant and clean.

### B. 阶段二：录制进行中边界、悬浮 HUD、临时圈注与特效
9. As a recording user, I want a vivid red border around my recording region and a `● REC 00:xx` badge that never appear in the final video, so that I always know what is being captured without polluting the output.
10. As a menu bar user, I want the ScreenMind menu bar icon to show a red recording indicator and live elapsed timer while recording, so that I can see recording status and stop recording even if I hide or move focus away.
11. As a user recording a multi-step demo, I want a shadow-free floating control HUD excluded from capture that shows live duration, live size estimate, and real-time audio level meter, so that I can monitor capture health at a glance.
12. As a user who needs a moment mid-recording, I want to pause and resume recording seamlessly without audio/video sync drift or glitches in the resulting file, so that I do not have to start over when interrupted.
13. As a presenter explaining UI details live, I want a temporary annotation brush toggle on the recording HUD that lets me draw highlight strokes directly on screen (captured into the video) and clear them with one click, so that viewers follow my emphasis.
14. As a user recording tutorials, I want optional mouse click ripples and keystroke HUD bubbles to appear cleanly in the recorded video when enabled, so that shortcut usage and clicks are self-explanatory.
15. As a user who makes a mistake early in a take, I want a「丢弃重录」action on the HUD that discards the temporary recording file and returns to setup immediately, so that retakes take one click.
16. As a user finishing a recording, I want clicking「停止并剪辑导出」on the HUD or pressing `⇧⌘R` again to stop capture cleanly and open the 1:1 split playback and export studio automatically, so that editing starts right away.

### C. 阶段三：1:1 等宽回放、全屏影院预览与多段无缝拼接时间轴
17. As a visual user, I want the recording studio window to maintain a strict 50% / 50% equal-width split with the titlebar's `转为 GIF 动图 | 导出视频 (MP4 / MOV)` segmented switch center seam pixel-locked to the vertical divider, so that the workspace feels balanced and consistent with the OCR/AI workbench.
18. As a dual-theme and bilingual user, I want the recording studio and all recording overlays to honor both「苹果极简黑白灰」and「柑橘冰霜」themes, live Simplified Chinese / English switching, and dark floating tooltips on every icon button, so that the entire app feels unified.
19. As a user reviewing a recording, I want playback controls for Play/Pause (`Space`), stitched current/total time, speed (`0.5x / 1x / 1.5x / 2x`), beautification preview toggle, loop, mute, and fullscreen cinema playback (`F`), so that I can inspect the clip thoroughly before exporting.
20. As a user verifying visual clarity, I want pressing `F` or clicking fullscreen to open an immersive dark cinema modal that plays the stitched sequence with scrubbable progress, speed control, and `Esc`/`F` dismissal, so that I can verify small text and animations at full scale.
21. As a user removing dead air or mistakes from the middle of a clip, I want to scrub the playhead anywhere on the timeline and press `S` (or click split) to divide a segment into numbered pieces (`①`, `②`, `③`…), so that I can isolate unwanted sections.
22. As a user fine-tuning cut points, I want to drag start/end trim handles and any internal split boundary smoothly with minimum-segment protection, so that edits are frame-accurate and never corrupt the timeline.
23. As a user pruning unwanted sections, I want to double-click a segment or press `Backspace` to non-destructively exclude it (and double-click again to restore it), while preventing deletion of the last remaining kept segment, so that editing is fast and safe.
24. As a user previewing my edits, I want both normal playback and fullscreen preview to automatically skip excluded segments and display the final stitch order (e.g., `拼接：① → ③ → ⑤`) and stitched duration in real time, so that what I watch matches what gets exported.
25. As a user who wants to undo all cuts, I want a one-click「重置」button on the timeline that restores the full unedited single segment immediately, so that I can re-edit from scratch without re-recording.

### D. 右栏跨模块联动、画面美化、多格式导出、删除与超级剪贴板
26. As a power user repurposing a recording frame, I want single-row top toolbar buttons to grab the current video frame as a PNG/copy, pin the current frame onto the desktop, send the current frame to offline OCR, or send it directly to AI Q&A for analysis, so that video frames integrate seamlessly with Pin, OCR, and AI.
27. As a user optimizing a GIF for docs or chat, I want GIF mode controls for frame rate (`10 / 15 / 24 / 30 fps`), scale (`100% / 75% / 50%`), color palette (`256 / 128 / 64`), loop behavior, and static-frame deduplication, so that I can balance smoothness against file size.
28. As a user exporting high-quality videos, I want Video mode controls for native hardware-encoded formats (`MP4 · H.264`, `MP4 · HEVC`, `MOV`), quality tiers (`原画 / 标准 / 轻量`), frame rate (`60 / 30 fps`), and audio track inclusion, so that exports finish quickly on Apple Silicon with sharp quality.
29. As a user making polished product demos, I want frame beautification options with 4 backdrop styles (None / Soft Gray / Obsidian / Warm Apricot) and a `0–48px` padding slider reflected live in the left player and baked accurately into exported GIF/video files, so that clips look presentation-ready without external editors.
30. As a user avoiding oversized uploads, I want a live estimated file size readout that updates instantly as I trim segments or adjust FPS, scale, quality, or deduplication, along with a friendly hint when estimated GIF size is large, so that I never wait for a bloated export.
31. As a user with flexible saving habits, I want both a one-click「复制 GIF / MP4」action and a split export button (`[⬇ 导出 | ▾]`) plus a bottom path bar supporting direct save to default `~/Movies/ScreenMind/` (changeable via `NSOpenPanel` and synced with Settings) and on-demand `NSSavePanel` save-as, so that exporting fits both rapid and structured workflows.
32. As a Super Clipboard user, I want every exported GIF or video file to be automatically indexed into Super Clipboard history without self-capture loops, so that I can quickly retrieve or re-paste recent recordings later.
33. As a user managing disk clutter safely, I want a two-option confirmation popover on the toolbar's「🗑️ 删除」button allowing me to move either the most recently exported GIF/video file to macOS Trash or trash the entire current recording and return cleanly to setup, so that mistakes are cleaned up safely via Trash.
34. As a user installing or sharing ScreenMind on macOS, I want a repeatable native DMG packaging script that builds a compressed drag-to-Applications `.dmg` image with a SHA-256 checksum, so that final distribution is clean and self-contained.

---

## Implementation Decisions

### 1. 模块边界与依赖治理（遵循 ADR-0001 / ADR-0003）
- **`RecorderEngine`（深模块，零横向引擎耦合）**：
  - 仅依赖 `ScreenMindCore` 与 macOS 原生系统框架（`ScreenCaptureKit`、`AVFoundation`、`CoreMedia`、`CoreVideo`、`CoreImage`、`ImageIO`、`VideoToolbox`、`UniformTypeIdentifiers`、`AppKit`），严禁依赖 `CaptureEngine`、`OCREngine`、`ClipboardEngine` 或 `AIEngine`。
  - 统一对外暴露高杠杆的 `RecordingManaging` 协议与 `RecorderService` 门面，内部封装采集会话、时间轴纯模型、体积预估器、画面美化合成器、多段视频硬件导出器与 GIF 编码器。
- **`ClipboardEngine`（轻量文件入库接缝扩展）**：
  - 扩展 `ClipboardManaging` 与 `ClipboardService` 增加导出文件入库接口与防回环文件复制能力，使录屏导出的 `.gif` / `.mp4` / `.mov` 能以文件条目写入 SQLite + FTS5 历史，同时写入内部标记避免 `PasteboardPoller` 重复抓取。
- **`ScreenMindApp`（三阶段 UI 与 `AppCoordinator` 唯一跨引擎编排接缝）**：
  - 新增录屏 UI 子模块承载阶段一选区与参数覆盖层、阶段二红框/悬浮 HUD/临时圈注与特效层、阶段三 1:1 等宽双栏回放剪辑与导出工作台；
  - 所有跨引擎编排统一收口在 `AppCoordinator` 的录屏扩展中：包括 `⇧⌘R` 热键切换（空闲进选区、录制中直接停止进工作台）、菜单栏红点计时状态同步、截图与贴图工具条的选区直录交接、工作台当前帧送往 Pin / OCR / AI，以及导出成品入库超级剪贴板与 `shutdown()` 安全停录清理。

### 2. 录制管线与零漂移音画同步契约
- **区域对齐与窗口排除**：
  - 自定义选区按所在显示器的 Retina 像素缩放比换算为 `ScreenCaptureKit` 裁剪矩形，并将输出像素宽高规整为偶数（满足 VideoToolbox H.264/HEVC 编码器硬约束）；
  - 构造内容过滤器时按窗口编号精准排除红框边界窗口与悬浮控制 HUD 窗口，使其绝不入画，同时允许录制中开启的临时画笔圈注层与鼠标波纹/按键气泡层正常入画。
- **双轨音频与兼容 macOS 14+**：
  - 系统内录直接启用 `SCStreamConfiguration` 音频捕获，零第三方虚拟声卡；
  - 麦克风人声通过非隔离 `AVAudioEngine` 音频回调工厂采集（遵循项目 Swift 6 并发防线，禁止在 `@MainActor` 方法内直接构造 ObjC 音频回调闭包以防后台音频队列触发主线程断言），并仅在用户勾选麦克风开关时按需请求权限。
- **零漂移暂停/继续**：
  - 维护独立的单调时间轴偏移量（累计暂停时长），对恢复后的每一帧视频与音频 `CMSampleBuffer` 统一重映射 PTS 时间戳后再写入 `AVAssetWriterInput`，保证单份临时 `.mov` 母版无缝连续、无音画错位。
- **磁盘生命周期**：
  - 录制母版写入系统临时目录；丢弃重录、彻底删除本次录屏或退出应用时及时清理未保留临时文件，绝不产生静默 `try?` 吞错（统一经 `AppLogger.recorder` 记录并向 UI 透出明确错误）。

### 3. 纯函数多段剪辑时间轴与体积预估契约
- **时间轴状态机（值类型，零 UI 依赖）**：
  - 以有序分段数组覆盖完整 `[0, totalDuration]`，支持红线处分割（距分段两端需 `≥ 0.15s`）、任意边界拖拽微调（强制保持每段 `≥ 0.15s`）、无损剔除与恢复（永远保留至少 1 个有效段）、一键重置；
  - 提供确定性的拼接时长、原始时间 ↔ 拼接时间双向换算、`nextPlayableTime(from:)` 自动跳段查询、有效 `CMTimeRange` 列表及拼接摘要文案（如 `拼接：① → ③ → ⑤`）。
- **体积预估器（纯函数）**：
  - 基于拼接后有效时长、输出像素尺寸、目标帧率、GIF 色彩档位/缩放比例/静止帧去重系数，或视频编码（H.264/HEVC/MOV）、画质档位与音轨开关实时计算预估字节数与大体积友好提示。

### 4. 硬件多段拼接导出与帧差去重 GIF 编码契约
- **多段拼接与画面美化**：
  - 使用 `AVMutableComposition` 按保留段区间无损组装视频与（可选）音频轨道；
  - 当启用非空背景底框或留白边距（`0–48px`）时，通过共享的 `CoreImage` 画面美化合成器在圆角视频画面外叠加背景底框、留白与柔和阴影，确保左侧回放预览与最终导出画面视觉一致。
- **硬件视频编码**：
  - 采用 `AVAssetReader` + `AVAssetWriter` + `VideoToolbox`（H.264 / HEVC）输出 `.mp4` 与 `.mov`，支持原画 / 标准 / 轻量三档码率与 `60 / 30 fps` 控制；
  - 提供单帧精确提取接口用于工作台的当前帧截图、贴图、OCR 与 AI 分析。
- **帧差去重 GIF 编码**：
  - 按目标帧率（`10 / 15 / 24 / 30 fps`）与缩放比例（`100% / 75% / 50%`）逐帧采样拼接组合，开启静止帧去重时对相邻帧执行轻量像素差异比对，将静止重复帧合并并累加前一帧的 GIF 延迟时间，最后经 `CGImageDestination` (`UTType.gif`) 写入文件。

### 5. UI 视觉不变量与双模式保存/删除交互
- 严格遵循全局锁定不变量：所有悬浮选区/控制条窗口禁用系统窗口阴影与外扩卡片阴影；所有纯图标按钮统一使用全局炭黑悬浮 Tooltip（`.darkTooltip(...)`，右顶栏对齐 `.trailing`），禁止混用原生 `.help(...)`；双栏回放工作台复用 `SplitPaneLayoutMath` 保持严格 50% / 50% 等宽与顶栏中缝锁死；支持苹果极简黑白灰 / 柑橘冰霜双主题及中英双语实时切换。
- 双模式保存严格复用 `ExportDestinationManager`（类别 `.recording`，初始默认路径 `~/Movies/ScreenMind/`，支持底部直接 `更改` 默认目录与设置页「截图与录制」双向同步，及随时弹出 `NSSavePanel` 另存为）。
- 删除按钮采用两档明确浮层确认，且所有磁盘删除一律使用 `FileManager.default.trashItem` 移入 macOS 废纸篓以防误删不可逆。

### 6. 原生 DMG 分发打包契约
- 在工程脚本目录提供基于 macOS 系统原生 `hdiutil` 的可重复 DMG 打包脚本：接收已签名的 Release `.app` 产物，构建临时 staging 目录并包含 `/Applications` 符号链接，生成 `UDZO` 压缩只读镜像输出至 `dist/` 目录并计算输出 `SHA-256` 校验值。

---

## Testing Decisions

### 好测试的原则
- **只测对外行为与契约，不测私有实现细节**：通过公共协议、纯值类型输入输出及真实产物文件断言验证正确性，避免对内部私有变量或 Mock 调用次数做脆弱断言。
- **离线确定性、零实屏与零外网依赖**：无需用户手动授权屏幕录制或连接外部服务即可在 `./scripts/test.sh`（Swift Testing）中秒级稳定跑通。

### 测试接缝（Testing Seams）
遵循「最少、最高层接缝」原则，采用以下 **3 处高层接缝** 覆盖全部核心行为：
1. **`TimelineDocument` & `RecordingSizeEstimator` 纯值接口接缝**（覆盖时间轴全状态转移：分割、最小段长边界钳制、剔除/恢复、末段保护、跳段播放映射、双向时间换算、拼接摘要，以及 GIF/视频体积预估单调性与大体积预警）。
2. **`RecorderService` / `RecordingManaging` 媒体管线高层接缝**（覆盖暂停/继续 PTS 偏移校正纯算法、以 `AVAssetWriter` 动态合成真实多帧 `.mov` 测试样本执行真实的多段拼接导出，验证导出 `MP4 H.264` / `MP4 HEVC` / `MOV` 的容器可读性、精确拼接时长、美化底框输出分辨率、真实 GIF 的帧数/缩放/静止帧去重体积压缩，以及 `trashExportedFile` 安全移入废纸篓）。
3. **`ClipboardManaging` 文件入库接缝**（验证录屏导出成品调用文件入库后正确写入 SQLite、可通过搜索检索且携带防回环标记）。

### 既有测试先例（Prior Art）
- 参照 `CaptureEngineTests` 中以合成像素 `CGImage` 验证真实离屏渲染与变换的做法；
- 参照 `OCREngineTests` 与 `ClipboardEngineIntegrationTests` 中动态生成临时媒体样本端到端验证真实系统框架（Vision / SQLite FTS5）并在 `defer` 中清理临时目录的做法；
- 参照 `AIEngineTests` 中将非隔离后台回调放入后台 `DispatchQueue` 实测防 Swift 6 `@MainActor` 断言崩溃的做法。

---

## Out of Scope

- **WebM（VP8/VP9/AV1）原生容器导出**：遵循 ADR-0001 零第三方依赖、不捆绑 FFmpeg / `libvpx` 的工程约束，本期导出聚焦 macOS 原生硬件编码支持的 `MP4 (H.264)`、`MP4 (HEVC)`、`MOV` 与 `GIF`；WebM 不做虚假占位或静默降级。
- **多轨专业非线性视频剪辑**：不引入多视频轨画中画、转场滤镜、关键帧动画、音频淡入淡出波形精细编辑或字幕轨。
- **摄像头画中画（Webcam PiP）与云端视频托管分享**：本期专注本地屏幕演示录屏、剪辑导出与本地剪贴板/AI 联动。
- **Apple Developer 公证（Notarization）与自动更新服务器（Sparkle）**：本机无付费 Apple Developer ID 证书，Release 与 DMG 采用本机稳定签名证书（`ScreenMind Local Dev`）交付，公证与线上分发留待正式开源发布阶段。

---

## Further Notes

- **权限与签名体验**：得益于本机已配置并受信任的 `ScreenMind Local Dev` 稳定代码签名证书，子 PRD 05 迭代重编后已授予的「屏幕录制」「麦克风」权限将自动保留，无需反复在系统设置中移除重加。
- **与既有子 PRD 01–04 衔接**：子 PRD 05 完成后，总纲 PRD 的全部 5 个核心模块（菜单栏与设置、截图与贴图、双栏 OCR/AI/翻译/MCP/语音/排队、超级剪贴板、录屏与剪辑导出）即全部达成 100% 闭环，可直接进行 M4 阶段最终验收与合并回 `main`。
