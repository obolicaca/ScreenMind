import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import Testing
@testable import RecorderEngine

@Suite("ClipExporter, FrameBeautifier & GIFEncoder Integration")
struct ClipExporterIntegrationTests {
    /// Generates a real 3.0-second 320x180@15fps synthetic `.mov` file in a temp directory:
    /// - [0.0..1.0s]: moving red bar on dark navy (dynamic motion)
    /// - [1.0..2.0s]: solid static green (for testing exclude & static-frame deduplication)
    /// - [2.0..3.0s]: moving orange bar on light gray (dynamic motion)
    private static func makeSyntheticMovie(in directory: URL) async throws -> URL {
        let url = directory.appendingPathComponent("synthetic-source.mov")
        let width = 320
        let height = 180
        let fps = 15
        let totalFrames = 45 // 3.0 seconds

        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 1_500_000,
                AVVideoAllowFrameReorderingKey: false
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )
        writer.add(input)
        #expect(writer.startWriting() == true)
        writer.startSession(atSourceTime: .zero)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        for frameIdx in 0 ..< totalFrames {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            var pixelBuffer: CVPixelBuffer?
            let status = CVPixelBufferCreate(
                kCFAllocatorDefault,
                width,
                height,
                kCVPixelFormatType_32BGRA,
                [
                    kCVPixelBufferCGImageCompatibilityKey as String: true,
                    kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
                ] as CFDictionary,
                &pixelBuffer
            )
            #expect(status == kCVReturnSuccess)
            guard let pb = pixelBuffer else { continue }

            CVPixelBufferLockBaseAddress(pb, [])
            if let ctx = CGContext(
                data: CVPixelBufferGetBaseAddress(pb),
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                space: colorSpace,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            ) {
                if frameIdx < 15 {
                    // Segment 1: moving red bar
                    ctx.setFillColor(CGColor(red: 0.1, green: 0.14, blue: 0.24, alpha: 1))
                    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
                    ctx.setFillColor(CGColor(red: 0.92, green: 0.25, blue: 0.2, alpha: 1))
                    ctx.fill(CGRect(x: CGFloat(frameIdx * 18), y: 40, width: 40, height: 100))
                } else if frameIdx < 30 {
                    // Segment 2: completely static solid green
                    ctx.setFillColor(CGColor(red: 0.15, green: 0.65, blue: 0.35, alpha: 1))
                    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
                } else {
                    // Segment 3: moving orange bar
                    let local = frameIdx - 30
                    ctx.setFillColor(CGColor(red: 0.94, green: 0.95, blue: 0.97, alpha: 1))
                    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
                    ctx.setFillColor(CGColor(red: 0.95, green: 0.45, blue: 0.12, alpha: 1))
                    ctx.fill(CGRect(x: CGFloat(local * 18), y: 20, width: 50, height: 140))
                }
            }
            CVPixelBufferUnlockBaseAddress(pb, [])

            let pts = CMTime(value: CMTimeValue(frameIdx), timescale: CMTimeScale(fps))
            adaptor.append(pb, withPresentationTime: pts)
        }

        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
        return url
    }

    @Test("Multi-segment stitched MP4 H.264, MP4 HEVC, and MOV export exclude middle segment accurately and apply beautify padding")
    func multiSegmentVideoExportsAndBeautify() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScreenMindClipExportTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sourceURL = try await Self.makeSyntheticMovie(in: tempDir)
        let service = RecorderService()

        // Split into [0..1], [1..2], [2..3] and exclude middle segment -> expected stitched duration ~2.0s
        var timeline = TimelineDocument(totalDuration: 3.0)
        #expect(timeline.split(at: 1.0) == true)
        #expect(timeline.split(at: 2.0) == true)
        #expect(timeline.excludeSegment(id: timeline.segments[1].id) == true)
        #expect(abs(timeline.stitchedDuration - 2.0) < 0.001)

        // 1. Export MP4 H.264 with Soft Gray beautification (+24px padding -> 368x228)
        let mp4URL = tempDir.appendingPathComponent("stitched-h264.mp4")
        let mp4Req = ClipExportRequest(
            sourceURL: sourceURL,
            timeline: timeline,
            mode: .video(VideoExportOptions(
                format: .mp4H264,
                quality: .standard,
                framesPerSecond: 30,
                includeAudio: false,
                beautify: FrameBeautifyOptions(backdrop: .softGray, padding: 24)
            )),
            destinationURL: mp4URL
        )
        let mp4Result = try await service.exportClip(request: mp4Req, onProgress: nil)
        #expect(FileManager.default.fileExists(atPath: mp4Result.outputURL.path))
        #expect(mp4Result.fileSizeBytes > 500)
        #expect(mp4Result.pixelSize == CGSize(width: 368, height: 228))

        // Verify real AVAsset container readability & stitched duration (~2.0s, NOT 3.0s)
        let outAsset = AVURLAsset(url: mp4Result.outputURL)
        let outDuration = try await outAsset.load(.duration).seconds
        #expect(outDuration > 1.75 && outDuration < 2.25)
        let tracks = try await outAsset.loadTracks(withMediaType: .video)
        #expect(tracks.count == 1)
        let naturalSize = try await tracks[0].load(.naturalSize)
        #expect(Int(naturalSize.width) == 368)
        #expect(Int(naturalSize.height) == 228)

        // 2. Export MP4 HEVC (no beautify -> 320x180)
        let hevcURL = tempDir.appendingPathComponent("stitched-hevc.mp4")
        let hevcReq = ClipExportRequest(
            sourceURL: sourceURL,
            timeline: timeline,
            mode: .video(VideoExportOptions(
                format: .mp4HEVC,
                quality: .compact,
                framesPerSecond: 30,
                includeAudio: false,
                beautify: FrameBeautifyOptions(backdrop: .none, padding: 0)
            )),
            destinationURL: hevcURL
        )
        let hevcResult = try await service.exportClip(request: hevcReq, onProgress: nil)
        #expect(FileManager.default.fileExists(atPath: hevcResult.outputURL.path))
        #expect(hevcResult.fileSizeBytes > 500)
        #expect(hevcResult.pixelSize == CGSize(width: 320, height: 180))

        // 3. Export MOV
        let movURL = tempDir.appendingPathComponent("stitched.mov")
        let movReq = ClipExportRequest(
            sourceURL: sourceURL,
            timeline: timeline,
            mode: .video(VideoExportOptions(
                format: .mov,
                quality: .standard,
                framesPerSecond: 30,
                includeAudio: false
            )),
            destinationURL: movURL
        )
        let movResult = try await service.exportClip(request: movReq, onProgress: nil)
        #expect(FileManager.default.fileExists(atPath: movResult.outputURL.path))
        #expect(movResult.fileSizeBytes > 500)
    }

    @Test("GIFEncoder produces valid animated GIF, scales cleanly, and deduplicates static frames to shrink output")
    func gifExportAndStaticFrameDeduplication() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScreenMindGIFExportTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sourceURL = try await Self.makeSyntheticMovie(in: tempDir)
        let service = RecorderService()

        // Keep ONLY the static green middle segment [1.0..2.0] + slight motion head [0.8..2.0] so dedup has clear static run
        var timeline = TimelineDocument(totalDuration: 3.0)
        #expect(timeline.trimStart(to: 0.8) == true)
        #expect(timeline.trimEnd(to: 2.0) == true)

        let rawGifURL = tempDir.appendingPathComponent("no-dedup.gif")
        let rawReq = ClipExportRequest(
            sourceURL: sourceURL,
            timeline: timeline,
            mode: .gif(GIFExportOptions(
                framesPerSecond: 10,
                scalePercent: 75,
                maxColors: 256,
                loopMode: .forever,
                deduplicateStaticFrames: false
            )),
            destinationURL: rawGifURL
        )
        let rawResult = try await service.exportClip(request: rawReq, onProgress: nil)

        let dedupGifURL = tempDir.appendingPathComponent("with-dedup.gif")
        let dedupReq = ClipExportRequest(
            sourceURL: sourceURL,
            timeline: timeline,
            mode: .gif(GIFExportOptions(
                framesPerSecond: 10,
                scalePercent: 75,
                maxColors: 128,
                loopMode: .forever,
                deduplicateStaticFrames: true
            )),
            destinationURL: dedupGifURL
        )
        let dedupResult = try await service.exportClip(request: dedupReq, onProgress: nil)

        // Inspect real GIF containers via ImageIO
        guard let rawSrc = CGImageSourceCreateWithURL(rawResult.outputURL as CFURL, nil),
              let dedupSrc = CGImageSourceCreateWithURL(dedupResult.outputURL as CFURL, nil) else {
            Issue.record("Failed to open exported GIF via CGImageSource")
            return
        }

        let rawCount = CGImageSourceGetCount(rawSrc)
        let dedupCount = CGImageSourceGetCount(dedupSrc)
        #expect(rawCount >= 10)
        #expect(dedupCount > 0)
        #expect(dedupCount < rawCount)
        #expect(dedupResult.fileSizeBytes < rawResult.fileSizeBytes)

        // Verify 75% scaled dimensions (320 * 0.75 = 240, 180 * 0.75 = 135 -> even 134)
        if let firstFrame = CGImageSourceCreateImageAtIndex(dedupSrc, 0, nil) {
            #expect(firstFrame.width == 240)
            #expect(firstFrame.height == 134 || firstFrame.height == 136)
        } else {
            Issue.record("Missing first GIF frame")
        }
    }

    @Test("extractFrame captures crisp still frame with optional beautification")
    func extractFrameWithBeautify() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScreenMindExtractFrameTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sourceURL = try await Self.makeSyntheticMovie(in: tempDir)
        let service = RecorderService()

        let rawFrame = try await service.extractFrame(from: sourceURL, atSeconds: 1.5, beautify: nil)
        #expect(rawFrame.width == 320)
        #expect(rawFrame.height == 180)

        let beautified = try await service.extractFrame(
            from: sourceURL,
            atSeconds: 1.5,
            beautify: FrameBeautifyOptions(backdrop: .warmApricot, padding: 20)
        )
        #expect(beautified.width == 360)
        #expect(beautified.height == 220)
    }

    @Test("ClipExporter and GIFEncoder cancel cooperatively and remove partial destination files")
    func videoAndGIFExportCooperativeCancellation() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScreenMindExportCancelTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sourceURL = try await Self.makeSyntheticMovie(in: tempDir)
        let service = RecorderService()
        let timeline = TimelineDocument(totalDuration: 3.0)

        // 1. Pre-cancelled video export throws CancellationError and leaves no partial .mp4 file
        let cancelledVideoURL = tempDir.appendingPathComponent("cancelled.mp4")
        let videoReq = ClipExportRequest(
            sourceURL: sourceURL,
            timeline: timeline,
            mode: .video(VideoExportOptions(format: .mp4H264, quality: .standard, framesPerSecond: 30, includeAudio: false)),
            destinationURL: cancelledVideoURL
        )
        let videoTask = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await service.exportClip(request: videoReq, onProgress: nil)
        }
        await #expect(throws: CancellationError.self) {
            _ = try await videoTask.value
        }
        #expect(!FileManager.default.fileExists(atPath: cancelledVideoURL.path))

        // 2. Mid-flight video export cancellation (triggered on first encoding progress callback) cleans up partial file
        let midFlightVideoURL = tempDir.appendingPathComponent("midflight-cancelled.mp4")
        let midFlightReq = ClipExportRequest(
            sourceURL: sourceURL,
            timeline: timeline,
            mode: .video(VideoExportOptions(
                format: .mp4H264,
                quality: .standard,
                framesPerSecond: 30,
                includeAudio: false,
                beautify: FrameBeautifyOptions(backdrop: .softGray, padding: 24)
            )),
            destinationURL: midFlightVideoURL
        )
        let cancelBox = TaskHandleBox()
        let midFlightTask = Task<ClipExportResult, Error> {
            try await service.exportClip(request: midFlightReq) { progress in
                if progress >= 0.05 {
                    cancelBox.cancel()
                }
            }
        }
        cancelBox.store { midFlightTask.cancel() }
        do {
            _ = try await midFlightTask.value
            // If hardware encoder beat the callback on a tiny synthetic clip, still fine; otherwise must throw CancellationError
        } catch is CancellationError {
            #expect(!FileManager.default.fileExists(atPath: midFlightVideoURL.path))
        }

        // 3. Pre-cancelled GIF export throws CancellationError and leaves no partial .gif file
        let cancelledGifURL = tempDir.appendingPathComponent("cancelled.gif")
        let gifReq = ClipExportRequest(
            sourceURL: sourceURL,
            timeline: timeline,
            mode: .gif(GIFExportOptions(framesPerSecond: 12, scalePercent: 100, maxColors: 256, loopMode: .forever, deduplicateStaticFrames: false)),
            destinationURL: cancelledGifURL
        )
        let gifTask = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await service.exportClip(request: gifReq, onProgress: nil)
        }
        await #expect(throws: CancellationError.self) {
            _ = try await gifTask.value
        }
        #expect(!FileManager.default.fileExists(atPath: cancelledGifURL.path))

        // 4. discardCurrentRecording() when idle is safe and leaves state idle
        await service.discardCurrentRecording()
        #expect(await service.currentState() == .idle)
    }
}

private final class TaskHandleBox: @unchecked Sendable {
    private let lock = NSLock()
    private var action: (() -> Void)?
    private var pendingCancel = false

    func store(_ action: @escaping () -> Void) {
        let shouldFire: Bool = lock.withLock {
            self.action = action
            if pendingCancel {
                pendingCancel = false
                return true
            }
            return false
        }
        if shouldFire { action() }
    }

    func cancel() {
        let actionToRun: (() -> Void)? = lock.withLock {
            if let action {
                return action
            }
            pendingCancel = true
            return nil
        }
        actionToRun?()
    }
}
