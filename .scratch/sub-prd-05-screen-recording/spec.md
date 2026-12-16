# Spec: 子 PRD 05（区域/全屏录屏、多段剪辑拼接时间轴、GIF/视频硬件导出与 DMG 分发）

Status: ready-for-agent
Spec-ID: sub-prd-05-screen-recording
Related-PRD: docs/features/prd-screen-recording.md, docs/PRD.md, docs/features/ui-design-system.md
Related-ADRs: ADR-0001, ADR-0003

---

## Problem Statement

完成子 PRD 01–04 后，ScreenMind 已具备菜单栏控制中心、多屏截图与贴图、双栏 OCR/AI/翻译/MCP/语音/排队以及超级剪贴板隐私记忆库，但在最后收官的「动态演示与录屏交付」环节仍处于接口骨架态：

1. **录屏入口与截图选区尚未打通**：按 `⇧⌘R` 或从截图/贴图工具条点「录制当前区域」仍弹出预留占位提示，缺少真实的 `ScreenCaptureKit` 区域/全屏录制、系统音内录与麦克风采集。
2. **缺少录制过程可视化边界与可控 HUD**：录屏期间需要不入画的醒目红框边界、菜单栏红点计时状态、暂停/继续（音画无漂移）、录制中临时画笔圈注以及鼠标点击波纹/按键回显。
3. **缺少 1:1 等宽剪辑拼接与多格式硬件导出工作台**：用户录完 10–30 秒演示后常需快速切掉中间卡顿片段、预览拼接效果并一键导出体积友好的 GIF 或硬件加速 MP4/MOV，同时支持双模式保存（默认 `~/Movies/ScreenMind/` 或 `NSSavePanel`）、一键删除已导出产物/放弃本次录屏，以及导出后自动入库超级剪贴板。
4. **缺少最终分发打包脚本**：尚无自动化 DMG 制作脚本（`scripts/package-dmg.sh`）用于交付可拖拽安装的分发镜像。

---

## Solution

在严格遵循 **纯 Swift 6 + SwiftUI + AppKit、macOS 14.0+ (`arm64`)、零第三方依赖（ADR-0001）与单向无环模块 DAG（ADR-0003）** 的前提下，完整交付子 PRD 05 录屏闭环与 DMG 分发能力：

### 1. 深模块引擎层（`RecorderEngine`，独立可测试接缝）
- **在 `Package.swift` 中为 `RecorderEngine` 链接原生系统框架**（`AppKit`、`AVFoundation`、`CoreGraphics`、`CoreImage`、`CoreMedia`、`CoreVideo`、`ImageIO`、`ScreenCaptureKit`、`UniformTypeIdentifiers`、`VideoToolbox`）并注册 **`RecorderEngineTests`** 测试目标。
- **`RecordingModels.swift`**：扩展完整领域契约，包括 `RecordingAspectPreset`（全屏/自由/16:9/4:3/1:1）、`RecordingSessionState`、`RecordingTelemetry`（时长/实时体积/音频电平）、`RecordingBackdropStyle`（无底框/柔灰/深曜石/暖杏）、`GIFExportSettings`（帧率/缩放/色数/循环/静止帧去重）、`VideoExportSettings`（`MP4 H.264` / `MP4 HEVC` / `MOV H.264`、原画/标准/轻量画质、帧率、保留音轨）、`FrameBeautificationOptions`（底框 + 留白边距 `0–48px`）与 `RecordingExportRequest`。
- **`TimelineDocument.swift`（纯函数时间轴状态机）**：
  - 管理有序 `[TimelineSegment]` 覆盖 `[0, totalDuration]`；
  - 支持 `split(at:)`（`S` 快捷键，距边界 `≥ 0.15s`）、`toggleKeep(segmentID:)` / `exclude(segmentID:)`（保护最后 1 个保留段不可剔除）、拖拽调整首尾及内部切割边界（最小段长 `0.15s`）、`reset()`；
  - 提供拼接回放映射：`stitchedDuration`、`nextPlayableTime(from:)`（播放自动跳过剔除段）、`stitchedTime(forRawTime:)`、`rawTime(forStitchedTime:)`、`keptTimeRanges` 与底栏摘要（如 `拼接：① → ③ → ⑤`）。
- **`RecordingSizeEstimator.swift`（纯函数体积预估器）**：
  - 根据拼接后有效时长、输出分辨率、帧率、GIF 色彩/缩放/去重或视频编码/画质/音轨实时计算预估输出字节数、格式化文本与体积提示（如大体积 GIF 友好提示降帧或缩放）。
- **`ScreenCaptureRecorder.swift`（`ScreenCaptureKit` + `AVAssetWriter` + 零漂移暂停/继续）**：
  - 使用 `SCStream` 捕获指定显示器全屏或精确偶数像素裁剪区域（H.264/HEVC 硬件编码要求宽高偶数对齐），按窗口 ID 排除红框与悬浮 HUD 窗口不入画，同时允许录制中圈注画笔与波纹/按键特效窗入画；
  - `SCStreamConfiguration.capturesAudio = true` 零虚拟声卡内录系统音频；开启麦克风时通过非隔离 `AVAudioEngine` tap（严格遵循 Swift 6 并发防线）将人声写入同步音轨；
  - 暂停/继续通过累计 `pausedDuration` 校正所有后续视频/音频 `CMSampleBuffer` PTS 时间戳，确保单文件无缝衔接无音画不同步；
  - 原始录制暂存于系统临时目录，丢弃或彻底删除时及时清理磁盘缓存。
- **`ClipExporter.swift` & `GIFEncoder.swift`（硬件拼接导出与帧差去重 GIF）**：
  - 基于 `AVMutableComposition` 无损拼接所有 `isKept == true` 时间区间；
  - 开启画面美化（底框/留白边距）时挂载 `CoreImage` 视频合成器渲染圆角阴影与背景底框；
  - 视频导出走 `AVAssetReader` + `AVAssetWriter`（VideoToolbox H.264/HEVC 硬件编码，可控码率与帧率）；
  - GIF 导出走 `AVAssetImageGenerator` 按目标帧率采样 + 缩放 + 可选美化 + **像素采样帧差去重**（合并连续静止帧并累加 `kCGImagePropertyGIFUnclampedDelayTime` 显著压缩体积）+ `CGImageDestination` (`UTType.gif`) 编码；
  - 说明：遵循 ADR-0001 零第三方依赖原则，视频容器聚焦 macOS 原生硬件编码的 `MP4 (H.264)`、`MP4 (HEVC)` 与 `MOV`，不在无 FFmpeg 环境下做虚假 WebM 占位。

### 2. 三阶段原生 macOS 界面（`Sources/ScreenMindApp/Recorder/`）
- **阶段一：`RecordingSetupOverlayController`（独立选区与录前参数条）**：
  - 从截图或贴图工具条点「录屏」时**跳过阶段一直接锁定当前选区开录**（`FR-01.1` 路径 A）；
  - 按 `⇧⌘R` 或菜单栏点击「录制屏幕」进入阶段一（路径 B）：支持多屏自由框选 + 范围模式一键切换（`全屏` / `自由框选` / `16:9` / `4:3` / `1:1`）+ 实时分辨率显示 + 极简无阴影底部录前参数条（系统音、麦克风、鼠标波纹、按键回显、3 秒倒计时、60/30 fps、取消、`开始录制`），所有纯图标使用 `.darkTooltip(...)`。
- **阶段二：`RecordingActiveHUDController`（红框边界、悬浮 HUD、实时圈注与特效层）**：
  - 不入画的点击穿透红框边界窗（`RecordingBorderPanel`）+ 顶部 `● REC 00:xx` 徽标；
  - 不入画的无阴影悬浮控制条（`RecordingHUDPanel`）：实时时长、实时体积、音频电平条、`暂停/继续`、`画笔圈重点`（切换可入画的轻量临时涂鸦层 + 一键清屏）、`丢弃重录`、红色主按钮 `停止并剪辑导出`（再次按 `⇧⌘R` 也可停止）；
  - 可选入画的点击波纹与快捷键气泡层（全局只读监听，开启对应开关时激活）；
  - 顶部菜单栏图标在录屏期同步显示红点与实时计时，点击可直接停止或恢复控制条。
- **阶段三：`RecordingStudioWindowController`（1:1 严格等宽回放剪辑与导出工作台）**：
  - 复用 `SplitPaneLayoutMath` 实现严格 50% / 50% 等宽双栏（默认 `1080pt`），`44pt` 统一顶栏正中分段切换器（`转为 GIF 动图 | 导出视频 (MP4 / MOV)`）中缝像素级锁死对齐下方 50% 分割线；右侧 `⚙️` 与 `📌`；
  - **左栏（影院回放与多段拼接时间轴）**：`AVPlayer` 实时播放（含实时美化底框预览）、`Space` 播放/暂停、倍速（`0.5x/1x/1.5x/2x`）、循环、静音、`F` 全屏沉浸影院回放模态层；交互时间轴支持点击定位红线、`S` 分割、拖拽入出点与内部分割线、双击/`Backspace` 无损剔除与恢复、自动跳过剔除段回放、底栏展示拼接顺序与总时长及 `重置`；
  - **右栏（顶置快捷工具条 + 参数卡 + 双模式吸底导出）**：
    - 顶置单行图标工具条：`重新录制 (⇧⌘R)`、`截取当前帧`、`当前帧贴图 (Pin)`、`当前帧 OCR`、`分割片段 (S)`、`打开目录`、**`🗑️ 删除浮层`（移入废纸篓删除最近导出文件 / 彻底删除本次录屏并返回）**、`✨ 发给 AI 分析`；
    - 编码参数卡（GIF / 视频模式随顶栏切换）、画面美化与特效卡（4 档底框 + `0–48px` 留白滑块 + 特效开关）；
    - 吸底导出卡：实时体积预估与友好提示、`复制 GIF / MP4` + **拆分导出主按钮 `[⬇ 导出 GIF / MP4 | ▾]`**（默认目录 `~/Movies/ScreenMind/` / `NSSavePanel` 另存为 / 偏好设置）、底部路径行（`更改` + `另存到其他位置…`）。

### 3. 全链路接线、超级剪贴板联动与 DMG 分发
- 在 `AppCoordinator+Recorder.swift` 接通 `⇧⌘R`、菜单栏入口、截图/贴图工具条「录制当前区域」免重框直录、录制工作台「当前帧贴图 / OCR / AI」路由及菜单栏红点计时状态。
- 扩展 `ClipboardService` 新增 `ingestExportedFile(url:sourceAppName:)`（及防回环文件复制），录屏导出成品自动入库超级剪贴板并可一键粘贴。
- 新增 `scripts/package-dmg.sh`（基于系统原生 `hdiutil`，生成带 `/Applications` 快捷链接的压缩 Release `.dmg` 至 `dist/` 并输出 SHA-256 校验值）。

---

## Testing Decisions

1. **`RecorderEngineTests`（纯算法 + 真实媒体管线离线 TDD）**：
   - `TimelineDocumentTests`：单段分割、多段切割、边界拖拽最小段长夹紧、剔除中间段、保护最后 1 段不可剔除、双击恢复、`nextPlayableTime` 自动跳段、`stitchedTime <-> rawTime` 双向精确换算、重置与拼接标签；
   - `RecordingSizeEstimatorTests`：GIF 帧率/缩放/色数/去重开关与视频编码/画质/音轨对预估体积的单调性与合理区间验证；
   - `ClipExporterIntegrationTests`：使用 `AVAssetWriter` 在测试临时目录动态合成真实带色彩条与帧变化的测试 `.mov` 视频（零外部 Fixture 二进制），端到端验证：
     - 多段拼接导出真实 MP4（H.264 & HEVC）且输出时长严格等于保留段之和、带美化底框时分辨率按留白正确扩展；
     - 导出真实 GIF（校验 `CGImageSource` 帧数、延迟时间、尺寸缩放以及静止帧去重确实合并冗余帧并缩小体积）；
     - `trashExportedFile` 安全处理及错误边界。
2. **全量回归**：`./scripts/test.sh` 全套件 0 失败、0 Swift 6 并发警告。
3. **双轴 Code Review + Release 实机签名与 DMG 验证**：
   - 并行运行 `Standards` + `Spec` 双轴代码审查并清零全部缺陷；
   - 使用 `ScreenMind Local Dev` 稳定证书构建并签名 `.output/ScreenMind.app`，执行 `scripts/package-dmg.sh` 验证 DMG 镜像生成与结构完整性。

---

## Ticket Breakdown

- `01-recorder-models-timeline-estimator`：`Package.swift` 框架链接与 `RecorderEngineTests` 注册、`RecordingModels`、`TimelineDocument`、`RecordingSizeEstimator` 及全量单测
- `02-screen-capture-recorder-and-audio`：`ScreenCaptureKit` (`SCStream`) + `AVAssetWriter` + 系统音/麦克风采集 + 零漂移暂停/继续 + `RecorderService` 实装
- `03-clip-exporter-gif-and-integration-tests`：`AVMutableComposition` 多段拼接、CoreImage 美化合成、VideoToolbox MP4/HEVC/MOV 与去重 GIF 编码器 + 真实合成视频集成单测
- `04-recording-setup-and-active-hud`：阶段一选区参数覆盖层、阶段二红框边界 / 悬浮控制 HUD / 临时圈注画笔 / 点击波纹与按键气泡
- `05-recording-studio-split-window`：阶段三 1:1 等宽双栏回放剪辑与导出工作台（含全屏影院、交互时间轴、双模式导出、删除浮层与中英双语）
- `06-coordinator-clipboard-dmg-review-release`：`AppCoordinator+Recorder` 全链路闭环、导出入库超级剪贴板、`scripts/package-dmg.sh`、双轴 Code Review、Release `.output/ScreenMind.app` & 文档同步
