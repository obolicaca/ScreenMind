import AppKit
import AVFoundation
import CoreAudio
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit
import ScreenMindCore
import VideoToolbox

// MARK: - Pure PTS Retimer (Zero A/V Drift Across Pause/Resume)

public enum RecordingSampleTrack: Sendable {
    case video
    case systemAudio
    case microphone
}

/// Pure monotonic timestamp retimer shared across video, system audio, and microphone tracks.
/// Removes pause gaps identically across all tracks while keeping per-track monotonic PTS guards
/// so simultaneous system audio + microphone capture never collide or drift across pauses.
public struct RecordingTimestampRetimer: Sendable {
    public private(set) var basePTS: CMTime?
    public private(set) var isPaused: Bool = false
    private var pauseStartPTS: CMTime?
    public private(set) var accumulatedPauseDuration: CMTime = .zero
    private var lastVideoEmittedPTS: CMTime?
    private var lastSystemAudioEmittedPTS: CMTime?
    private var lastMicAudioEmittedPTS: CMTime?

    public init() {}

    public var elapsedSeconds: Double {
        let v = lastVideoEmittedPTS?.seconds ?? 0
        let sys = lastSystemAudioEmittedPTS?.seconds ?? 0
        let mic = lastMicAudioEmittedPTS?.seconds ?? 0
        return max(0, max(v, max(sys, mic)))
    }

    public mutating func setPaused(_ paused: Bool, atRawPTS rawPTS: CMTime? = nil) {
        guard paused != isPaused else { return }
        if paused {
            isPaused = true
            pauseStartPTS = rawPTS
        } else {
            if let start = pauseStartPTS, let resumePTS = rawPTS, resumePTS > start {
                accumulatedPauseDuration = CMTimeAdd(accumulatedPauseDuration, CMTimeSubtract(resumePTS, start))
                pauseStartPTS = nil
            }
            isPaused = false
        }
    }

    /// Convenience overload kept for video vs single-audio callers.
    public mutating func adjustedPTS(forRawPTS rawPTS: CMTime, isVideo: Bool) -> CMTime? {
        adjustedPTS(forRawPTS: rawPTS, track: isVideo ? .video : .systemAudio)
    }

    /// Computes a zero-based, pause-gap-removed presentation timestamp for an incoming sample buffer.
    /// Returns `nil` if currently paused or if an audio frame arrives before the first video frame.
    public mutating func adjustedPTS(forRawPTS rawPTS: CMTime, track: RecordingSampleTrack) -> CMTime? {
        guard rawPTS.isValid, !rawPTS.isIndefinite else { return nil }

        if isPaused {
            if pauseStartPTS == nil {
                pauseStartPTS = rawPTS
            }
            return nil
        }

        // If resumed without an explicit resume PTS, close the pause gap using the first incoming frame.
        if let start = pauseStartPTS {
            if rawPTS > start {
                accumulatedPauseDuration = CMTimeAdd(accumulatedPauseDuration, CMTimeSubtract(rawPTS, start))
            }
            pauseStartPTS = nil
        }

        if basePTS == nil {
            guard track == .video else { return nil }
            basePTS = rawPTS
        }

        guard let base = basePTS else { return nil }
        var adjusted = CMTimeSubtract(CMTimeSubtract(rawPTS, base), accumulatedPauseDuration)
        if adjusted < .zero {
            adjusted = .zero
        }

        switch track {
        case .video:
            if let last = lastVideoEmittedPTS, adjusted <= last {
                adjusted = CMTimeAdd(last, CMTime(value: 1, timescale: 600))
            }
            lastVideoEmittedPTS = adjusted
        case .systemAudio:
            if let last = lastSystemAudioEmittedPTS, adjusted < last {
                adjusted = last
            }
            lastSystemAudioEmittedPTS = adjusted
        case .microphone:
            if let last = lastMicAudioEmittedPTS, adjusted < last {
                adjusted = last
            }
            lastMicAudioEmittedPTS = adjusted
        }

        return adjusted
    }
}

// MARK: - Pure Multi-Display Crop & Even-Pixel Alignment

public struct ResolvedRecordingCrop: Equatable, Sendable {
    /// Display-local top-left coordinate rect in points (for `SCStreamConfiguration.sourceRect`).
    public let sourceRectPoints: CGRect
    /// Even-aligned output pixel width (for `SCStreamConfiguration.width` & VideoToolbox).
    public let pixelWidth: Int
    /// Even-aligned output pixel height (for `SCStreamConfiguration.height` & VideoToolbox).
    public let pixelHeight: Int

    public var pixelSize: CGSize {
        CGSize(width: pixelWidth, height: pixelHeight)
    }
}

public enum RecordingRegionGeometry: Sendable {
    public static func resolveCrop(
        appKitRect: CGRect,
        displayAppKitFrame: CGRect,
        backingScaleFactor: CGFloat
    ) -> ResolvedRecordingCrop {
        let scale = max(1.0, backingScaleFactor)
        let clamped = appKitRect.intersection(displayAppKitFrame)
        let effective = clamped.isNull || clamped.width < 16 || clamped.height < 16
            ? displayAppKitFrame
            : clamped

        let localX = max(0, effective.origin.x - displayAppKitFrame.origin.x)
        let localYFromTop = max(0, displayAppKitFrame.maxY - effective.maxY)
        let localW = min(effective.width, displayAppKitFrame.width - localX)
        let localH = min(effective.height, displayAppKitFrame.height - localYFromTop)

        let rawPixelW = max(16, Int((localW * scale).rounded()))
        let rawPixelH = max(16, Int((localH * scale).rounded()))
        let evenW = max(16, (rawPixelW / 2) * 2)
        let evenH = max(16, (rawPixelH / 2) * 2)

        return ResolvedRecordingCrop(
            sourceRectPoints: CGRect(x: localX, y: localYFromTop, width: localW, height: localH),
            pixelWidth: evenW,
            pixelHeight: evenH
        )
    }

    public static func evenPixelSize(for displayPoints: CGSize, backingScaleFactor: CGFloat) -> CGSize {
        let scale = max(1.0, backingScaleFactor)
        let w = max(16, (Int((displayPoints.width * scale).rounded()) / 2) * 2)
        let h = max(16, (Int((displayPoints.height * scale).rounded()) / 2) * 2)
        return CGSize(width: w, height: h)
    }
}

// MARK: - Nonisolated Microphone Tap Factory (Swift 6 Safe)

/// Builds `AVAudioNodeTapBlock` closures outside `@MainActor` isolation so real-time audio queues
/// never hit Swift 6's `_swift_task_checkIsolatedSwift` assertion trap.
public enum RecorderMicTapFactory {
    public nonisolated static func makeTapBlock(
        onBuffer: @escaping @Sendable (AVAudioPCMBuffer, Float) -> Void
    ) -> AVAudioNodeTapBlock {
        { buffer, _ in
            let peak = computePeakLevel(from: buffer)
            onBuffer(buffer, peak)
        }
    }

    public nonisolated static func computePeakLevel(from buffer: AVAudioPCMBuffer) -> Float {
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0 }
        if let channelData = buffer.floatChannelData {
            let samples = channelData[0]
            var sumSq: Float = 0
            let strideStep = max(1, frameLength / 256)
            var count = 0
            var idx = 0
            while idx < frameLength {
                let s = samples[idx]
                sumSq += s * s
                count += 1
                idx += strideStep
            }
            let rms = sqrt(sumSq / Float(max(1, count)))
            return min(1.0, rms * 2.8)
        }
        return 0
    }
}

// MARK: - Live ScreenCaptureKit + AVAssetWriter Recorder

final class ScreenCaptureRecorder: NSObject, @unchecked Sendable, SCStreamOutput, SCStreamDelegate {
    private let sampleQueue = DispatchQueue(label: "com.screenmind.recorder.sampleQueue", qos: .userInitiated)
    private let options: RecordingOptions
    private let onTelemetry: @Sendable (RecordingTelemetry) -> Void
    private let onStreamError: @Sendable (Error) -> Void

    private var stream: SCStream?
    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var systemAudioInput: AVAssetWriterInput?
    private var micAudioInput: AVAssetWriterInput?
    private let micLock = NSLock()
    private var micAudioEngine: AVAudioEngine?

    private var outputURL: URL
    private var retimer = RecordingTimestampRetimer()
    private var writerSessionStarted = false
    private var isStopping = false
    private var outputPixelSize: CGSize = .zero
    private var hasRecordedAudio = false
    private var latestAudioLevel: Float = 0
    private var lastTelemetryEmitTime: CFAbsoluteTime = 0
    private var cachedFileBytes: Int64 = 0
    private var lastFileSizeCheckTime: CFAbsoluteTime = 0

    init(
        options: RecordingOptions,
        onTelemetry: @escaping @Sendable (RecordingTelemetry) -> Void,
        onStreamError: @escaping @Sendable (Error) -> Void
    ) {
        self.options = options
        self.onTelemetry = onTelemetry
        self.onStreamError = onStreamError

        let tempFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScreenMindRecordings", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: tempFolder, withIntermediateDirectories: true)
        } catch {
            AppLogger.recorder.error("Failed to create temp recording directory: \(error.localizedDescription, privacy: .public)")
        }
        self.outputURL = tempFolder.appendingPathComponent("recording-\(UUID().uuidString).mov")
        super.init()
    }

    func start() async throws {
        // 1. Optional microphone authorization on demand (only when toggled on)
        var micEnabled = options.captureMicrophone
        if micEnabled {
            let micGranted = await ensureMicrophoneAuthorized()
            if !micGranted {
                throw ScreenMindError.permissionDenied(.microphone)
            }
        }

        // 2. Discover displays via ScreenCaptureKit
        let shareable: SCShareableContent
        do {
            shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch let scError as SCStreamError where scError.code == .userDeclined {
            throw ScreenMindError.permissionDenied(.screenRecording)
        } catch {
            let ns = error as NSError
            if ns.domain == SCStreamErrorDomain && ns.code == -3801 {
                throw ScreenMindError.permissionDenied(.screenRecording)
            }
            throw ScreenMindError.captureFailed("无法获取屏幕捕获列表：\(error.localizedDescription)")
        }

        guard !shareable.displays.isEmpty else {
            throw ScreenMindError.captureFailed("未检测到可用显示器")
        }

        // 3. Snapshot NSScreen frames & backing scales on MainActor
        let screenMetrics = await MainActor.run { () -> [(id: CGDirectDisplayID, frame: CGRect, scale: CGFloat)] in
            NSScreen.screens.compactMap { screen in
                guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                    return nil
                }
                return (CGDirectDisplayID(num.uint32Value), screen.frame, screen.backingScaleFactor)
            }
        }

        // 4. Resolve target SCDisplay & crop geometry
        let targetDisplay = resolveTargetDisplay(
            displays: shareable.displays,
            screenMetrics: screenMetrics,
            region: options.region
        )
        let metric = screenMetrics.first(where: { $0.id == targetDisplay.displayID })
        let displayFrame = metric?.frame ?? CGRect(x: 0, y: 0, width: CGFloat(targetDisplay.width), height: CGFloat(targetDisplay.height))
        let backingScale = metric?.scale ?? 2.0

        let streamConfig = SCStreamConfiguration()
        streamConfig.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(15, options.framesPerSecond)))
        streamConfig.pixelFormat = kCVPixelFormatType_32BGRA
        streamConfig.showsCursor = true
        streamConfig.queueDepth = 6

        if let customRect = options.region.customAppKitRect {
            let crop = RecordingRegionGeometry.resolveCrop(
                appKitRect: customRect,
                displayAppKitFrame: displayFrame,
                backingScaleFactor: backingScale
            )
            streamConfig.sourceRect = crop.sourceRectPoints
            streamConfig.width = crop.pixelWidth
            streamConfig.height = crop.pixelHeight
            outputPixelSize = crop.pixelSize
        } else {
            let size = RecordingRegionGeometry.evenPixelSize(
                for: displayFrame.size,
                backingScaleFactor: backingScale
            )
            streamConfig.width = Int(size.width)
            streamConfig.height = Int(size.height)
            outputPixelSize = size
        }

        if options.captureSystemAudio {
            streamConfig.capturesAudio = true
            streamConfig.excludesCurrentProcessAudio = false
            streamConfig.sampleRate = 48_000
            streamConfig.channelCount = 2
        } else {
            streamConfig.capturesAudio = false
        }

        // 5. Exclude red border & HUD windows so they never appear in the final video
        let excludedSet = Set(options.excludedWindowNumbers)
        let excludedWindows = shareable.windows.filter { excludedSet.contains(Int($0.windowID)) }
        let filter = SCContentFilter(display: targetDisplay, excludingWindows: excludedWindows)

        // 6. Prepare microphone engine first so we know its exact sample rate & channel count for AVAssetWriter
        var micFormat: AVAudioFormat?
        if micEnabled {
            let engine = AVAudioEngine()
            let hwFormat = engine.inputNode.outputFormat(forBus: 0)
            if hwFormat.sampleRate > 0 && hwFormat.channelCount > 0 {
                micFormat = hwFormat
                micLock.withLock { self.micAudioEngine = engine }
            } else {
                micEnabled = false
                AppLogger.recorder.warning("Microphone input format unavailable; continuing without mic track")
            }
        }

        // 7 & 8. Configure AVAssetWriter and start SCStream (clean up mic/writer/file on any early failure)
        do {
            try configureAssetWriter(
                pixelSize: outputPixelSize,
                fps: options.framesPerSecond,
                includeSystemAudio: options.captureSystemAudio,
                micFormat: micFormat
            )

            let createdStream = SCStream(filter: filter, configuration: streamConfig, delegate: self)
            try createdStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
            if options.captureSystemAudio {
                try createdStream.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue)
            }
            self.stream = createdStream

            try await createdStream.startCapture()
        } catch let scError as SCStreamError where scError.code == .userDeclined {
            cleanupFailedStart()
            throw ScreenMindError.permissionDenied(.screenRecording)
        } catch let error as ScreenMindError {
            cleanupFailedStart()
            throw error
        } catch {
            cleanupFailedStart()
            throw ScreenMindError.captureFailed("启动录屏流失败：\(error.localizedDescription)")
        }

        // 9. Start microphone tap on nonisolated audio callback
        let activeMicEngine = micLock.withLock { micAudioEngine }
        if micEnabled, let engine = activeMicEngine, let format = micFormat {
            let tapBlock = RecorderMicTapFactory.makeTapBlock { [weak self] buffer, peak in
                self?.handleMicPCMBuffer(buffer, peakLevel: peak)
            }
            engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format, block: tapBlock)
            do {
                try engine.start()
            } catch {
                AppLogger.recorder.error("Microphone AVAudioEngine start failed: \(error.localizedDescription, privacy: .public)")
                engine.inputNode.removeTap(onBus: 0)
                micLock.withLock {
                    if micAudioEngine === engine {
                        micAudioEngine = nil
                    }
                }
            }
        }

        AppLogger.recorder.info(
            "ScreenCaptureRecorder started (\(Int(self.outputPixelSize.width))x\(Int(self.outputPixelSize.height))@\(self.options.framesPerSecond)fps, sysAudio=\(self.options.captureSystemAudio), mic=\(micEnabled))"
        )
    }

    func pause() {
        sampleQueue.async { [weak self] in
            guard let self, !self.isStopping else { return }
            self.retimer.setPaused(true)
            self.emitTelemetryLocked(force: true)
        }
    }

    func resume() {
        sampleQueue.async { [weak self] in
            guard let self, !self.isStopping else { return }
            self.retimer.setPaused(false)
            self.emitTelemetryLocked(force: true)
        }
    }

    func stop() async throws -> RecordedClipInfo? {
        stopMicrophoneEngine()

        if let activeStream = stream {
            do {
                try await activeStream.stopCapture()
            } catch {
                AppLogger.recorder.warning("SCStream stopCapture warning: \(error.localizedDescription, privacy: .public)")
            }
            stream = nil
        }

        let finishSnapshot: (writer: AVAssetWriter?, started: Bool, duration: Double, size: CGSize, hasAudio: Bool) =
            await withCheckedContinuation { continuation in
                sampleQueue.async { [weak self] in
                    guard let self else {
                        continuation.resume(returning: (nil, false, 0, .zero, false))
                        return
                    }
                    self.isStopping = true
                    if self.writerSessionStarted, self.assetWriter?.status == .writing {
                        self.videoInput?.markAsFinished()
                        self.systemAudioInput?.markAsFinished()
                        self.micAudioInput?.markAsFinished()
                    }
                    continuation.resume(returning: (
                        self.assetWriter,
                        self.writerSessionStarted,
                        self.retimer.elapsedSeconds,
                        self.outputPixelSize,
                        self.hasRecordedAudio
                    ))
                }
            }

        guard let writer = finishSnapshot.writer, finishSnapshot.started else {
            removeOutputFileQuietly()
            return nil
        }

        if writer.status == .writing {
            await writer.finishWriting()
        }

        if writer.status == .failed {
            let reason = writer.error?.localizedDescription ?? "未知写入错误"
            AppLogger.recorder.error("AVAssetWriter finishWriting failed: \(reason, privacy: .public)")
            removeOutputFileQuietly()
            throw ScreenMindError.exportFailed("录屏缓存写入失败：\(reason)")
        }

        guard FileManager.default.fileExists(atPath: outputURL.path) else {
            return nil
        }

        // Probe exact container duration & audio track availability
        let asset = AVURLAsset(url: outputURL)
        let probedDuration: Double
        do {
            let cmDuration = try await asset.load(.duration)
            probedDuration = (cmDuration.isNumeric && cmDuration.seconds > 0.05) ? cmDuration.seconds : max(0.2, finishSnapshot.duration)
        } catch {
            AppLogger.recorder.warning("Failed to probe recorded clip duration: \(error.localizedDescription, privacy: .public)")
            probedDuration = max(0.2, finishSnapshot.duration)
        }
        let audioTracks: [AVAssetTrack]
        do {
            audioTracks = try await asset.loadTracks(withMediaType: .audio)
        } catch {
            AppLogger.recorder.warning("Failed to probe recorded clip audio tracks: \(error.localizedDescription, privacy: .public)")
            audioTracks = []
        }

        return RecordedClipInfo(
            fileURL: outputURL,
            durationSeconds: probedDuration,
            pixelSize: finishSnapshot.size,
            framesPerSecond: options.framesPerSecond,
            hasAudioTrack: !audioTracks.isEmpty || finishSnapshot.hasAudio,
            showClickRippleHint: options.showClickRipple,
            showKeystrokeHUDHint: options.showKeystrokeHUD
        )
    }

    func discard() async {
        stopMicrophoneEngine()
        if let activeStream = stream {
            try? await activeStream.stopCapture()
            stream = nil
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sampleQueue.async { [weak self] in
                guard let self else {
                    continuation.resume()
                    return
                }
                self.isStopping = true
                self.assetWriter?.cancelWriting()
                self.assetWriter = nil
                self.videoInput = nil
                self.systemAudioInput = nil
                self.micAudioInput = nil
                continuation.resume()
            }
        }
        removeOutputFileQuietly()
    }

    // MARK: - SCStreamOutput & SCStreamDelegate

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard CMSampleBufferDataIsReady(sampleBuffer), !isStopping else { return }

        switch type {
        case .screen:
            handleVideoSampleBuffer(sampleBuffer)
        case .audio:
            handleSystemAudioSampleBuffer(sampleBuffer)
        case .microphone:
            break
        @unknown default:
            break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        AppLogger.recorder.error("SCStream stopped with error: \(error.localizedDescription, privacy: .public)")
        stopMicrophoneEngine()
        onStreamError(error)
    }

    // MARK: - Sample Queue Processing

    private func handleVideoSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        // Ignore non-complete frames (e.g. idle/blank SCStream status updates)
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let statusRaw = attachments.first?[.status] as? Int,
           let status = SCFrameStatus(rawValue: statusRaw),
           status != .complete {
            return
        }

        let rawPTS = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard let adjustedPTS = retimer.adjustedPTS(forRawPTS: rawPTS, track: .video) else {
            return
        }

        guard let writer = assetWriter, let vInput = videoInput else { return }

        if !writerSessionStarted {
            guard writer.status == .unknown else { return }
            if !writer.startWriting() {
                AppLogger.recorder.error("AVAssetWriter startWriting failed: \(writer.error?.localizedDescription ?? "unknown", privacy: .public)")
                return
            }
            writer.startSession(atSourceTime: .zero)
            writerSessionStarted = true
        }

        guard writer.status == .writing, vInput.isReadyForMoreMediaData else { return }
        if let retimed = Self.retimeSampleBuffer(sampleBuffer, to: adjustedPTS) {
            vInput.append(retimed)
        }
        emitTelemetryLocked(force: false)
    }

    private func handleSystemAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        let level = Self.computeAudioLevel(from: sampleBuffer)
        latestAudioLevel = max(level, latestAudioLevel * 0.72)

        guard writerSessionStarted,
              let writer = assetWriter,
              writer.status == .writing,
              let aInput = systemAudioInput,
              aInput.isReadyForMoreMediaData else {
            return
        }

        let rawPTS = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard let adjustedPTS = retimer.adjustedPTS(forRawPTS: rawPTS, track: .systemAudio) else {
            return
        }

        if let retimed = Self.retimeSampleBuffer(sampleBuffer, to: adjustedPTS) {
            if aInput.append(retimed) {
                hasRecordedAudio = true
            }
        }
    }

    private func handleMicPCMBuffer(_ pcmBuffer: AVAudioPCMBuffer, peakLevel: Float) {
        // Capture host clock timestamp immediately on the audio thread to stay aligned with ScreenCaptureKit's host-time PTS.
        let hostPTS = CMClockGetTime(CMClockGetHostTimeClock())
        guard let sampleBuffer = Self.makeAudioSampleBuffer(from: pcmBuffer, presentationTimeStamp: hostPTS) else {
            return
        }
        // `CMSampleBuffer` is immutable once created; wrap for Swift 6 Sendable queue hop.
        let boxed = UncheckedSampleBufferBox(buffer: sampleBuffer)

        sampleQueue.async { [weak self] in
            guard let self, !self.isStopping else { return }
            self.latestAudioLevel = max(peakLevel, self.latestAudioLevel * 0.72)
            guard self.writerSessionStarted,
                  let writer = self.assetWriter,
                  writer.status == .writing,
                  let mInput = self.micAudioInput,
                  mInput.isReadyForMoreMediaData else {
                return
            }
            let rawPTS = CMSampleBufferGetPresentationTimeStamp(boxed.buffer)
            guard let adjustedPTS = self.retimer.adjustedPTS(forRawPTS: rawPTS, track: .microphone) else {
                return
            }
            if let retimed = Self.retimeSampleBuffer(boxed.buffer, to: adjustedPTS) {
                if mInput.append(retimed) {
                    self.hasRecordedAudio = true
                }
            }
        }
    }

    private func emitTelemetryLocked(force: Bool) {
        let now = CFAbsoluteTimeGetCurrent()
        if !force && (now - lastTelemetryEmitTime) < 0.1 {
            return
        }
        lastTelemetryEmitTime = now

        if force || (now - lastFileSizeCheckTime) >= 0.4 {
            lastFileSizeCheckTime = now
            if let attrs = try? FileManager.default.attributesOfItem(atPath: outputURL.path),
               let sizeNum = attrs[.size] as? NSNumber {
                cachedFileBytes = sizeNum.int64Value
            }
        }

        let telemetry = RecordingTelemetry(
            elapsedSeconds: retimer.elapsedSeconds,
            estimatedFileBytes: cachedFileBytes,
            audioLevel: retimer.isPaused ? 0 : latestAudioLevel,
            isPaused: retimer.isPaused,
            pixelSize: outputPixelSize
        )
        latestAudioLevel *= 0.65
        onTelemetry(telemetry)
    }

    // MARK: - Helpers

    private func configureAssetWriter(
        pixelSize: CGSize,
        fps: Int,
        includeSystemAudio: Bool,
        micFormat: AVAudioFormat?
    ) throws {
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)

        let pixels = Double(pixelSize.width * pixelSize.height)
        let targetBitrate = Int(min(max(pixels * 7.5, 6_000_000), 30_000_000))
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(pixelSize.width),
            AVVideoHeightKey: Int(pixelSize.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: targetBitrate,
                AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoMaxKeyFrameIntervalKey: max(15, fps),
                AVVideoAllowFrameReorderingKey: false,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ]

        let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        vInput.expectsMediaDataInRealTime = true
        guard writer.canAdd(vInput) else {
            throw ScreenMindError.captureFailed("无法添加视频硬件编码轨到 AVAssetWriter")
        }
        writer.add(vInput)
        self.videoInput = vInput

        if includeSystemAudio {
            let sysAudioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 160_000
            ]
            let sInput = AVAssetWriterInput(mediaType: .audio, outputSettings: sysAudioSettings)
            sInput.expectsMediaDataInRealTime = true
            if writer.canAdd(sInput) {
                writer.add(sInput)
                self.systemAudioInput = sInput
            }
        }

        if let micFormat {
            let channels = min(2, max(1, Int(micFormat.channelCount)))
            let micSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: micFormat.sampleRate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitRateKey: 128_000
            ]
            let mInput = AVAssetWriterInput(mediaType: .audio, outputSettings: micSettings)
            mInput.expectsMediaDataInRealTime = true
            if writer.canAdd(mInput) {
                writer.add(mInput)
                self.micAudioInput = mInput
            }
        }

        self.assetWriter = writer
    }

    private func resolveTargetDisplay(
        displays: [SCDisplay],
        screenMetrics: [(id: CGDirectDisplayID, frame: CGRect, scale: CGFloat)],
        region: RecordingRegionMode
    ) -> SCDisplay {
        if let requestedID = region.displayID,
           let matched = displays.first(where: { $0.displayID == requestedID }) {
            return matched
        }
        if let rect = region.customAppKitRect {
            let center = CGPoint(x: rect.midX, y: rect.midY)
            if let metric = screenMetrics.first(where: { $0.frame.contains(center) }),
               let matched = displays.first(where: { $0.displayID == metric.id }) {
                return matched
            }
        }
        let mainID = CGMainDisplayID()
        return displays.first(where: { $0.displayID == mainID }) ?? displays[0]
    }

    private func ensureMicrophoneAuthorized() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    private func stopMicrophoneEngine() {
        let engine = micLock.withLock { () -> AVAudioEngine? in
            let current = micAudioEngine
            micAudioEngine = nil
            return current
        }
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }

    private func cleanupFailedStart() {
        stopMicrophoneEngine()
        stream = nil
        assetWriter?.cancelWriting()
        assetWriter = nil
        removeOutputFileQuietly()
    }

    private func removeOutputFileQuietly() {
        if FileManager.default.fileExists(atPath: outputURL.path) {
            do {
                try FileManager.default.removeItem(at: outputURL)
            } catch {
                AppLogger.recorder.warning("Failed to remove temp recording file: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private static func retimeSampleBuffer(_ sampleBuffer: CMSampleBuffer, to newPTS: CMTime) -> CMSampleBuffer? {
        var count: CMItemCount = 0
        guard CMSampleBufferGetSampleTimingInfoArray(
            sampleBuffer,
            entryCount: 0,
            arrayToFill: nil,
            entriesNeededOut: &count
        ) == noErr, count > 0 else {
            return nil
        }

        var timingInfos = Array(repeating: CMSampleTimingInfo(), count: count)
        guard CMSampleBufferGetSampleTimingInfoArray(
            sampleBuffer,
            entryCount: count,
            arrayToFill: &timingInfos,
            entriesNeededOut: &count
        ) == noErr else {
            return nil
        }

        let originalFirstPTS = timingInfos[0].presentationTimeStamp
        let delta = CMTimeSubtract(newPTS, originalFirstPTS)
        for i in 0 ..< count {
            timingInfos[i].presentationTimeStamp = CMTimeAdd(timingInfos[i].presentationTimeStamp, delta)
            if timingInfos[i].decodeTimeStamp.isValid {
                timingInfos[i].decodeTimeStamp = CMTimeAdd(timingInfos[i].decodeTimeStamp, delta)
            }
        }

        var output: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleTimingEntryCount: count,
            sampleTimingArray: &timingInfos,
            sampleBufferOut: &output
        )
        return status == noErr ? output : nil
    }

    private static func makeAudioSampleBuffer(
        from pcmBuffer: AVAudioPCMBuffer,
        presentationTimeStamp: CMTime
    ) -> CMSampleBuffer? {
        let frameCount = CMItemCount(pcmBuffer.frameLength)
        guard frameCount > 0 else { return nil }
        let asbd = pcmBuffer.format.streamDescription
        var formatDesc: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: asbd,
            layoutSize: 0,
            layout: nil,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &formatDesc
        ) == noErr, let formatDesc else {
            return nil
        }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(pcmBuffer.format.sampleRate)),
            presentationTimeStamp: presentationTimeStamp,
            decodeTimeStamp: .invalid
        )

        var sampleBuffer: CMSampleBuffer?
        guard CMSampleBufferCreate(
            allocator: kCFAllocatorDefault,
            dataBuffer: nil,
            dataReady: false,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: formatDesc,
            sampleCount: frameCount,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 0,
            sampleSizeArray: nil,
            sampleBufferOut: &sampleBuffer
        ) == noErr, let sampleBuffer else {
            return nil
        }

        guard CMSampleBufferSetDataBufferFromAudioBufferList(
            sampleBuffer,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0,
            bufferList: pcmBuffer.audioBufferList
        ) == noErr else {
            return nil
        }

        return sampleBuffer
    }

    private static func computeAudioLevel(from sampleBuffer: CMSampleBuffer) -> Float {
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return 0 }
        var lengthAtOffset = 0
        var totalLength = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(
            blockBuffer,
            atOffset: 0,
            lengthAtOffsetOut: &lengthAtOffset,
            totalLengthOut: &totalLength,
            dataPointerOut: &dataPointer
        ) == kCMBlockBufferNoErr, let ptr = dataPointer, totalLength >= MemoryLayout<Float>.size else {
            return 0
        }

        let floatCount = totalLength / MemoryLayout<Float>.size
        let floats = ptr.withMemoryRebound(to: Float.self, capacity: floatCount) { $0 }
        let step = max(1, floatCount / 128)
        var sumSq: Float = 0
        var samples = 0
        var idx = 0
        while idx < floatCount {
            let v = floats[idx]
            if v.isFinite {
                sumSq += v * v
                samples += 1
            }
            idx += step
        }
        guard samples > 0 else { return 0 }
        return min(1.0, sqrt(sumSq / Float(samples)) * 3.0)
    }
}

private struct UncheckedSampleBufferBox: @unchecked Sendable {
    let buffer: CMSampleBuffer
}
