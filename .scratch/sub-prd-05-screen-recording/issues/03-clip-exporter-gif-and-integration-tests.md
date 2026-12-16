# Ticket 03: 多段拼接硬件导出器（MP4/HEVC/MOV）与帧差去重 GIF 编码器

Status: ready-for-agent
Spec: .scratch/sub-prd-05-screen-recording/spec.md
Blocked by: 01, 02

## Scope
1. 新增 `Sources/RecorderEngine/FrameBeautifier.swift`：基于 `CoreImage` 的可复用单帧/视频合成美化器（4 档底框：无底框 / 柔灰 / 深曜石 / 暖杏 + `0–48px` 留白 + 圆角与柔和阴影），同时供左侧回放预览与导出合成复用。
2. 新增 `Sources/RecorderEngine/ClipExporter.swift`：
   - 基于 `AVMutableComposition` 按 `TimelineDocument.keptSegments` 无损拼接保留片段（可选保留或移除音轨）；
   - 通过 `AVAssetReader` + `AVAssetWriter`（VideoToolbox H.264 / HEVC 硬件编码）支持 `MP4 (H.264)`、`MP4 (HEVC)` 与 `MOV` 导出，支持原画/标准/轻量三档画质与帧率控制；
   - 支持从母版视频精确抓取指定时间戳的高清静态帧（`extractFrame(at:)`）用于工作台截图、贴图、OCR 与 AI 分析。
3. 新增 `Sources/RecorderEngine/GIFEncoder.swift`：
   - 基于拼接组合按目标帧率（`10 / 15 / 24 / 30 fps`）与缩放比例（`100% / 75% / 50%`）采样，支持可选美化合成与像素帧差静止帧去重（合并重复帧并累加帧延迟），使用 `CGImageDestination` (`UTType.gif`) 输出高质量 GIF。
4. 新增 `Tests/RecorderEngineTests/ClipExporterIntegrationTests.swift`：动态合成真实多帧 `.mov` 测试样本，离线验证多段拼接时长精度、美化尺寸扩展、MP4/HEVC 真实导出与 GIF 帧差去重体积缩减。
