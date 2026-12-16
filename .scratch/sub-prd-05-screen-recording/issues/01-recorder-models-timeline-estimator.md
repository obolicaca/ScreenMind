# Ticket 01: RecorderEngine 框架配置、领域模型、多段剪辑时间轴与体积预估器

Status: ready-for-agent
Spec: .scratch/sub-prd-05-screen-recording/spec.md
Blocked by: none

## Scope
1. 更新 `Package.swift`：为 `RecorderEngine` 链接 `AppKit`、`AVFoundation`、`CoreGraphics`、`CoreImage`、`CoreMedia`、`CoreVideo`、`ImageIO`、`ScreenCaptureKit`、`UniformTypeIdentifiers`、`VideoToolbox`，并注册 `RecorderEngineTests` 测试目标。
2. 新增 `Sources/RecorderEngine/RecordingModels.swift`：定义录屏比例预设、录制状态、实时遥测、GIF/视频导出参数、画面美化底框/留白选项与导出结果模型；升级 `RecordingManaging` 协议契约。
3. 新增 `Sources/RecorderEngine/TimelineDocument.swift`：实现纯函数无损多段分割（`S`）、边界微调（最小段长 `0.15s`）、剔除/恢复（保护最后 1 个保留段）、自动跳过剔除段的播放位置映射与拼接总时长/标签计算。
4. 新增 `Sources/RecorderEngine/RecordingSizeEstimator.swift`：实现 GIF 与 MP4/HEVC/MOV 实时输出体积预估与友好提示。
5. 新增 `Tests/RecorderEngineTests/TimelineAndEstimatorTests.swift`，完成全量 TDD 验证并通过 `./scripts/test.sh`。
