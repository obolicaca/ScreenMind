import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ScreenMindCore
import VideoToolbox

/// Multi-segment lossless composition stitcher, hardware VideoToolbox MP4/HEVC/MOV exporter,
/// and exact-timestamp still-frame extractor for Sub-PRD 05.
enum ClipExporter {
    struct StitchedComposition {
        let composition: AVMutableComposition
        let sourcePixelSize: CGSize
        let stitchedDuration: Double
        let hasAudio: Bool
    }

    /// Builds a lossless `AVMutableComposition` stitching every kept segment from `timeline`.
    static func buildStitchedComposition(
        sourceURL: URL,
        timeline: TimelineDocument,
        includeAudio: Bool
    ) async throws -> StitchedComposition {
        let asset = AVURLAsset(url: sourceURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let sourceVideoTrack = videoTracks.first else {
            throw ScreenMindError.exportFailed("录屏母版文件缺少有效视频轨")
        }

        let naturalSize = try await sourceVideoTrack.load(.naturalSize)
        let preferredTransform = try await sourceVideoTrack.load(.preferredTransform)
        let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let pixelSize = CGSize(width: abs(transformedRect.width), height: abs(transformedRect.height))

        let assetDuration = try await asset.load(.duration)
        let assetDurationSeconds = assetDuration.isNumeric ? assetDuration.seconds : timeline.totalDuration

        let composition = AVMutableComposition()
        guard let compVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw ScreenMindError.exportFailed("无法创建多段拼接视频轨")
        }
        compVideoTrack.preferredTransform = preferredTransform

        let sourceAudioTracks: [AVAssetTrack]
        if includeAudio {
            do {
                sourceAudioTracks = try await asset.loadTracks(withMediaType: .audio)
            } catch {
                AppLogger.recorder.warning("Failed to load audio tracks for stitching: \(error.localizedDescription, privacy: .public)")
                sourceAudioTracks = []
            }
        } else {
            sourceAudioTracks = []
        }
        var compAudioTracks: [(source: AVAssetTrack, dest: AVMutableCompositionTrack)] = []
        for sAudio in sourceAudioTracks {
            if let dest = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ) {
                compAudioTracks.append((sAudio, dest))
            }
        }

        var cursor: CMTime = .zero
        let kept = timeline.keptSegments
        guard !kept.isEmpty else {
            throw ScreenMindError.exportFailed("请至少保留一个时间轴片段再导出")
        }

        for segment in kept {
            let clampedStart = min(max(0, segment.startSeconds), max(0, assetDurationSeconds - 0.02))
            let clampedEnd = min(max(clampedStart + 0.02, segment.endSeconds), assetDurationSeconds)
            let range = CMTimeRange(
                start: CMTime(seconds: clampedStart, preferredTimescale: 600),
                end: CMTime(seconds: clampedEnd, preferredTimescale: 600)
            )
            try compVideoTrack.insertTimeRange(range, of: sourceVideoTrack, at: cursor)
            for pair in compAudioTracks {
                do {
                    try pair.dest.insertTimeRange(range, of: pair.source, at: cursor)
                } catch {
                    AppLogger.recorder.warning("Skipping partial audio segment insert: \(error.localizedDescription, privacy: .public)")
                }
            }
            cursor = CMTimeAdd(cursor, range.duration)
        }

        return StitchedComposition(
            composition: composition,
            sourcePixelSize: pixelSize,
            stitchedDuration: max(0.05, cursor.seconds),
            hasAudio: !compAudioTracks.isEmpty
        )
    }

    /// Exports stitched segments to `MP4 (H.264)`, `MP4 (HEVC)`, or `MOV` via hardware VideoToolbox.
    static func exportVideo(
        request: ClipExportRequest,
        options: VideoExportOptions,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> ClipExportResult {
        try Task.checkCancellation()
        onProgress?(0.02)
        let stitched = try await buildStitchedComposition(
            sourceURL: request.sourceURL,
            timeline: request.timeline,
            includeAudio: options.includeAudio
        )
        try Task.checkCancellation()

        let outputSize = options.beautify.outputPixelSize(for: stitched.sourcePixelSize)
        let destinationURL = request.destinationURL
        try FileManager.default.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }

        let fileType: AVFileType = options.format == .mov ? .mov : .mp4
        let codec: AVVideoCodecType = options.format == .mp4HEVC ? .hevc : .h264
        let targetBitrate = RecordingSizeEstimator.targetVideoBitrate(outputPixelSize: outputSize, options: options)

        let reader = try AVAssetReader(asset: stitched.composition)
        let compVideoTracks = try await stitched.composition.loadTracks(withMediaType: .video)
        guard let videoTrack = compVideoTracks.first else {
            throw ScreenMindError.exportFailed("拼接组合缺少视频轨")
        }

        let readerVideoOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
        )
        readerVideoOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(readerVideoOutput) else {
            throw ScreenMindError.exportFailed("无法初始化视频解码输出")
        }
        reader.add(readerVideoOutput)

        var readerAudioOutput: AVAssetReaderAudioMixOutput?
        if stitched.hasAudio {
            let audioTracks = try await stitched.composition.loadTracks(withMediaType: .audio)
            if !audioTracks.isEmpty {
                let mixOut = AVAssetReaderAudioMixOutput(
                    audioTracks: audioTracks,
                    audioSettings: [
                        AVFormatIDKey: kAudioFormatLinearPCM,
                        AVSampleRateKey: 48_000,
                        AVNumberOfChannelsKey: 2,
                        AVLinearPCMBitDepthKey: 16,
                        AVLinearPCMIsFloatKey: false,
                        AVLinearPCMIsBigEndianKey: false,
                        AVLinearPCMIsNonInterleaved: false
                    ]
                )
                mixOut.alwaysCopiesSampleData = false
                if reader.canAdd(mixOut) {
                    reader.add(mixOut)
                    readerAudioOutput = mixOut
                }
            }
        }

        let writer = try AVAssetWriter(outputURL: destinationURL, fileType: fileType)
        var compressionProps: [String: Any] = [
            AVVideoAverageBitRateKey: targetBitrate,
            AVVideoExpectedSourceFrameRateKey: options.framesPerSecond,
            AVVideoMaxKeyFrameIntervalKey: max(15, options.framesPerSecond * 2)
        ]
        if codec == .h264 {
            compressionProps[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
        }

        let writerVideoSettings: [String: Any] = [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: Int(outputSize.width),
            AVVideoHeightKey: Int(outputSize.height),
            AVVideoCompressionPropertiesKey: compressionProps
        ]
        let writerVideoInput = AVAssetWriterInput(mediaType: .video, outputSettings: writerVideoSettings)
        writerVideoInput.expectsMediaDataInRealTime = false

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerVideoInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(outputSize.width),
                kCVPixelBufferHeightKey as String: Int(outputSize.height),
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
            ]
        )

        guard writer.canAdd(writerVideoInput) else {
            throw ScreenMindError.exportFailed("无法初始化硬件视频编码器（\(options.format.shortLabel(language: .zhHans))）")
        }
        writer.add(writerVideoInput)

        var writerAudioInput: AVAssetWriterInput?
        if readerAudioOutput != nil {
            let audioInput = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 48_000,
                    AVNumberOfChannelsKey: 2,
                    AVEncoderBitRateKey: 160_000
                ]
            )
            audioInput.expectsMediaDataInRealTime = false
            if writer.canAdd(audioInput) {
                writer.add(audioInput)
                writerAudioInput = audioInput
            }
        }

        try Task.checkCancellation()
        guard reader.startReading() else {
            throw ScreenMindError.exportFailed("无法读取源录屏数据：\(reader.error?.localizedDescription ?? "未知错误")")
        }
        guard writer.startWriting() else {
            reader.cancelReading()
            throw ScreenMindError.exportFailed("无法写入导出文件：\(writer.error?.localizedDescription ?? "未知错误")")
        }
        writer.startSession(atSourceTime: .zero)

        let box = ExportPipelineBox(
            reader: reader,
            writer: writer,
            videoOutput: readerVideoOutput,
            videoInput: writerVideoInput,
            pixelBufferAdaptor: adaptor,
            audioOutput: readerAudioOutput,
            audioInput: writerAudioInput,
            outputSize: outputSize,
            beautify: options.beautify,
            targetFPS: options.framesPerSecond,
            totalDuration: stitched.stitchedDuration,
            onProgress: onProgress
        )

        do {
            try Task.checkCancellation()
            try await withTaskCancellationHandler {
                try await box.runToCompletion()
            } onCancel: {
                box.cancel()
            }
        } catch is CancellationError {
            box.cancel()
            try? FileManager.default.removeItem(at: destinationURL)
            throw CancellationError()
        } catch {
            if box.isCancelled {
                try? FileManager.default.removeItem(at: destinationURL)
                throw CancellationError()
            }
            try? FileManager.default.removeItem(at: destinationURL)
            throw error
        }

        let fileSize = (try? FileManager.default.attributesOfItem(atPath: destinationURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        onProgress?(1.0)

        return ClipExportResult(
            outputURL: destinationURL,
            format: options.format,
            fileSizeBytes: fileSize,
            durationSeconds: stitched.stitchedDuration,
            pixelSize: outputSize,
            frameCount: nil
        )
    }

    /// Extracts a crisp still `CGImage` at `seconds` (with optional beautification applied).
    static func extractFrame(
        from sourceURL: URL,
        atSeconds seconds: Double,
        beautify: FrameBeautifyOptions?
    ) async throws -> CGImage {
        let asset = AVURLAsset(url: sourceURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

        let duration = try await asset.load(.duration)
        let maxSec = duration.isNumeric ? max(0, duration.seconds - 0.01) : max(0, seconds)
        let clampedSec = min(max(0, seconds), maxSec)
        let targetTime = CMTime(seconds: clampedSec, preferredTimescale: 600)

        let rawImage: CGImage
        do {
            rawImage = try await generator.image(at: targetTime).image
        } catch {
            // Fallback with relaxed tolerance if exact frame decode fails on edge timestamps
            generator.requestedTimeToleranceBefore = CMTime(seconds: 0.1, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: 600)
            rawImage = try await generator.image(at: targetTime).image
        }

        if let beautify, beautify.isEnabled,
           let styled = FrameBeautifier.beautify(cgImage: rawImage, options: beautify) {
            return styled
        }
        return rawImage
    }
}

/// Coordinates concurrent video & audio pump queues for `AVAssetReader` -> `AVAssetWriter`.
private final class ExportPipelineBox: @unchecked Sendable {
    let reader: AVAssetReader
    let writer: AVAssetWriter
    let videoOutput: AVAssetReaderTrackOutput
    let videoInput: AVAssetWriterInput
    let pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor
    let audioOutput: AVAssetReaderAudioMixOutput?
    let audioInput: AVAssetWriterInput?
    let outputSize: CGSize
    let beautify: FrameBeautifyOptions
    let targetFPS: Int
    let totalDuration: Double
    let onProgress: (@Sendable (Double) -> Void)?

    init(
        reader: AVAssetReader,
        writer: AVAssetWriter,
        videoOutput: AVAssetReaderTrackOutput,
        videoInput: AVAssetWriterInput,
        pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor,
        audioOutput: AVAssetReaderAudioMixOutput?,
        audioInput: AVAssetWriterInput?,
        outputSize: CGSize,
        beautify: FrameBeautifyOptions,
        targetFPS: Int,
        totalDuration: Double,
        onProgress: (@Sendable (Double) -> Void)?
    ) {
        self.reader = reader
        self.writer = writer
        self.videoOutput = videoOutput
        self.videoInput = videoInput
        self.pixelBufferAdaptor = pixelBufferAdaptor
        self.audioOutput = audioOutput
        self.audioInput = audioInput
        self.outputSize = outputSize
        self.beautify = beautify
        self.targetFPS = targetFPS
        self.totalDuration = max(0.05, totalDuration)
        self.onProgress = onProgress
    }

    private let cancelLock = NSLock()
    private let videoQueue = DispatchQueue(label: "com.screenmind.exporter.video", qos: .userInitiated)
    private let audioQueue = DispatchQueue(label: "com.screenmind.exporter.audio", qos: .userInitiated)
    private var _isCancelled = false
    private var videoFinished = false
    private var audioFinished = false
    private var videoContinuation: CheckedContinuation<Void, Never>?
    private var audioContinuation: CheckedContinuation<Void, Never>?
    private var lastEmittedSeconds = -10.0

    var isCancelled: Bool {
        cancelLock.lock()
        defer { cancelLock.unlock() }
        return _isCancelled
    }

    func cancel() {
        cancelLock.lock()
        let alreadyCancelled = _isCancelled
        _isCancelled = true
        cancelLock.unlock()
        guard !alreadyCancelled else { return }
        // Wake both pump queues serially so any suspended continuation finishes cleanly without racing copy/append.
        videoQueue.async { [weak self] in
            self?.finishVideo(markInputFinished: false)
        }
        audioQueue.async { [weak self] in
            self?.finishAudio(markInputFinished: false)
        }
    }

    private func finishVideo(markInputFinished: Bool) {
        cancelLock.lock()
        let shouldFinish = !videoFinished
        videoFinished = true
        let cont = videoContinuation
        videoContinuation = nil
        cancelLock.unlock()

        if shouldFinish && markInputFinished && writer.status == .writing {
            videoInput.markAsFinished()
        }
        cont?.resume()
    }

    private func finishAudio(markInputFinished: Bool) {
        cancelLock.lock()
        let shouldFinish = !audioFinished
        audioFinished = true
        let cont = audioContinuation
        audioContinuation = nil
        cancelLock.unlock()

        if shouldFinish && markInputFinished && writer.status == .writing {
            audioInput?.markAsFinished()
        }
        cont?.resume()
    }

    func runToCompletion() async throws {
        try Task.checkCancellation()

        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                await self.pumpVideo()
            }
            if self.audioOutput != nil && self.audioInput != nil {
                group.addTask {
                    await self.pumpAudio()
                }
            }
        }

        if isCancelled || Task.isCancelled {
            reader.cancelReading()
            writer.cancelWriting()
            throw CancellationError()
        }

        await writer.finishWriting()

        if isCancelled || Task.isCancelled {
            throw CancellationError()
        }
        if reader.status == .failed {
            throw ScreenMindError.exportFailed("读取录屏数据中断：\(reader.error?.localizedDescription ?? "未知错误")")
        }
        if writer.status == .failed {
            throw ScreenMindError.exportFailed("视频硬件编码失败：\(writer.error?.localizedDescription ?? "未知错误")")
        }
    }

    private func pumpVideo() async {
        let minInterval = targetFPS < 60 ? (1.0 / Double(max(1, targetFPS))) * 0.92 : 0.0

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let alreadyDone: Bool = cancelLock.withLock {
                if _isCancelled || videoFinished {
                    videoFinished = true
                    return true
                }
                videoContinuation = continuation
                return false
            }
            if alreadyDone {
                continuation.resume()
                return
            }

            videoInput.requestMediaDataWhenReady(on: videoQueue) { [weak self] in
                guard let self else { return }
                let done = self.cancelLock.withLock { self.videoFinished }
                guard !done else { return }

                if self.isCancelled || self.writer.status != .writing || self.reader.status == .failed || self.reader.status == .cancelled {
                    self.finishVideo(markInputFinished: !self.isCancelled)
                    return
                }

                while self.videoInput.isReadyForMoreMediaData {
                    if self.isCancelled || self.writer.status != .writing || self.reader.status == .failed || self.reader.status == .cancelled {
                        self.finishVideo(markInputFinished: !self.isCancelled)
                        return
                    }
                    guard let sample = self.videoOutput.copyNextSampleBuffer() else {
                        self.finishVideo(markInputFinished: true)
                        return
                    }

                    let pts = CMSampleBufferGetPresentationTimeStamp(sample)
                    let sec = pts.seconds
                    if minInterval > 0, (sec - self.lastEmittedSeconds) < minInterval {
                        continue
                    }

                    guard let srcBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
                    let srcW = CVPixelBufferGetWidth(srcBuffer)
                    let srcH = CVPixelBufferGetHeight(srcBuffer)
                    let needsTransform = self.beautify.isEnabled
                        || srcW != Int(self.outputSize.width)
                        || srcH != Int(self.outputSize.height)

                    if needsTransform {
                        if let pool = self.pixelBufferAdaptor.pixelBufferPool {
                            var outPB: CVPixelBuffer?
                            if CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &outPB) == kCVReturnSuccess,
                               let dst = outPB {
                                FrameBeautifier.render(
                                    sourcePixelBuffer: srcBuffer,
                                    into: dst,
                                    options: self.beautify
                                )
                                if self.pixelBufferAdaptor.append(dst, withPresentationTime: pts) {
                                    self.lastEmittedSeconds = sec
                                }
                            }
                        }
                    } else {
                        if self.pixelBufferAdaptor.append(srcBuffer, withPresentationTime: pts) {
                            self.lastEmittedSeconds = sec
                        }
                    }

                    let pct = min(0.95, max(0.05, sec / self.totalDuration))
                    self.onProgress?(pct)

                    if self.isCancelled {
                        self.finishVideo(markInputFinished: false)
                        return
                    }
                }
            }
        }
    }

    private func pumpAudio() async {
        guard let audioInput else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let alreadyDone: Bool = cancelLock.withLock {
                if _isCancelled || audioFinished {
                    audioFinished = true
                    return true
                }
                audioContinuation = continuation
                return false
            }
            if alreadyDone {
                continuation.resume()
                return
            }

            audioInput.requestMediaDataWhenReady(on: audioQueue) { [weak self] in
                guard let self,
                      let aIn = self.audioInput,
                      let aOut = self.audioOutput else { return }
                let done = self.cancelLock.withLock { self.audioFinished }
                guard !done else { return }

                if self.isCancelled || self.writer.status != .writing || self.reader.status == .failed || self.reader.status == .cancelled {
                    self.finishAudio(markInputFinished: !self.isCancelled)
                    return
                }

                while aIn.isReadyForMoreMediaData {
                    if self.isCancelled || self.writer.status != .writing || self.reader.status == .failed || self.reader.status == .cancelled {
                        self.finishAudio(markInputFinished: !self.isCancelled)
                        return
                    }
                    guard let sample = aOut.copyNextSampleBuffer() else {
                        self.finishAudio(markInputFinished: true)
                        return
                    }
                    aIn.append(sample)
                }
            }
        }
    }
}
