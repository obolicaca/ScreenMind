# Ticket 02: ScreenCaptureKit 原生录屏、系统音与麦克风采集及零漂移暂停/继续

Status: ready-for-agent
Spec: .scratch/sub-prd-05-screen-recording/spec.md
Blocked by: 01

## Scope
1. 新增 `Sources/RecorderEngine/ScreenCaptureRecorder.swift`：
   - 基于 `SCShareableContent` + `SCContentFilter` + `SCStream` 支持全屏与偶数像素对齐的自定义区域录屏，精准排除指定的红框与控制 HUD 窗口不入画；
   - 支持 `SCStreamConfiguration.capturesAudio = true` 零虚拟声卡内录系统音频；
   - 支持兼容 macOS 14+ 的麦克风人声采集（使用非隔离 `AVAudioEngine` tap 避免 Swift 6 主线程隔离陷阱）并与系统音同步写入；
   - 使用 `AVAssetWriter` + VideoToolbox 硬件编码实时写入临时 `.mov` 母版文件，并通过累计 `pausedDuration` 校正视频与音频 PTS，确保暂停/继续后音画完全同步无跳帧；
   - 实时向外发射时长、实时磁盘体积与音频电平遥测。
2. 升级 `Sources/RecorderEngine/RecorderService.swift` 接入真实 `ScreenCaptureRecorder`，提供 `startRecording`、`pauseRecording`、`resumeRecording`、`stopRecording`、`discardCurrentRecording` 与 `trashExportedFile`。
3. 补充状态机与 PTS 暂停偏移纯算法单测至 `RecorderEngineTests`。
