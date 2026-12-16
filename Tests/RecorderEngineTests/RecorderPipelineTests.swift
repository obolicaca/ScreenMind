import AVFoundation
import CoreGraphics
import CoreMedia
import Foundation
import Testing
@testable import RecorderEngine

@Suite("RecorderEngine PTS Retiming, Crop Geometry & Session State")
struct RecorderPipelineTests {
    @Test("RecordingTimestampRetimer removes multi-pause gaps cleanly while keeping video and audio in sync")
    func multiPausePTSRetiming() {
        var retimer = RecordingTimestampRetimer()

        // First video frame at t=100.0s -> adjusted 0.0s
        let v0 = retimer.adjustedPTS(forRawPTS: CMTime(seconds: 100.0, preferredTimescale: 600), isVideo: true)
        #expect(v0 != nil)
        #expect(abs((v0?.seconds ?? -1) - 0.0) < 0.0001)

        // Audio frame at t=100.5s -> adjusted 0.5s
        let a0 = retimer.adjustedPTS(forRawPTS: CMTime(seconds: 100.5, preferredTimescale: 600), isVideo: false)
        #expect(a0 != nil)
        #expect(abs((a0?.seconds ?? -1) - 0.5) < 0.0001)

        // Video frame at t=102.0s -> adjusted 2.0s
        let v1 = retimer.adjustedPTS(forRawPTS: CMTime(seconds: 102.0, preferredTimescale: 600), isVideo: true)
        #expect(abs((v1?.seconds ?? -1) - 2.0) < 0.0001)

        // Pause at t=102.0s
        retimer.setPaused(true, atRawPTS: CMTime(seconds: 102.0, preferredTimescale: 600))
        // Frames during pause are dropped
        #expect(retimer.adjustedPTS(forRawPTS: CMTime(seconds: 105.0, preferredTimescale: 600), isVideo: true) == nil)
        #expect(retimer.adjustedPTS(forRawPTS: CMTime(seconds: 106.0, preferredTimescale: 600), isVideo: false) == nil)

        // Resume at t=107.0s (5.0s pause gap)
        retimer.setPaused(false, atRawPTS: CMTime(seconds: 107.0, preferredTimescale: 600))

        // Next video frame at t=107.05s -> adjusted 2.05s (no 5s jump!)
        let v2 = retimer.adjustedPTS(forRawPTS: CMTime(seconds: 107.05, preferredTimescale: 600), isVideo: true)
        #expect(v2 != nil)
        #expect(abs((v2?.seconds ?? -1) - 2.05) < 0.0001)

        // Audio frame at t=107.05s -> adjusted 2.05s (zero A/V drift!)
        let a1 = retimer.adjustedPTS(forRawPTS: CMTime(seconds: 107.05, preferredTimescale: 600), isVideo: false)
        #expect(a1 != nil)
        #expect(abs((a1?.seconds ?? -1) - 2.05) < 0.0001)

        // Second pause from t=109.0s to t=112.0s (3.0s gap, total paused = 8.0s)
        retimer.setPaused(true, atRawPTS: CMTime(seconds: 109.0, preferredTimescale: 600))
        retimer.setPaused(false, atRawPTS: CMTime(seconds: 112.0, preferredTimescale: 600))

        let v3 = retimer.adjustedPTS(forRawPTS: CMTime(seconds: 113.0, preferredTimescale: 600), isVideo: true)
        #expect(v3 != nil)
        #expect(abs((v3?.seconds ?? -1) - 5.0) < 0.0001) // 113 - 100 - 8 = 5.0s
        #expect(abs(retimer.elapsedSeconds - 5.0) < 0.0001)
    }

    @Test("Simultaneous system audio and microphone tracks keep independent monotonic PTS without cross-track clamping")
    func dualAudioTracksStayIndependent() {
        var retimer = RecordingTimestampRetimer()
        _ = retimer.adjustedPTS(forRawPTS: CMTime(seconds: 50.0, preferredTimescale: 600), track: .video)

        // System audio arrives slightly ahead (50.6s), then mic arrives slightly earlier (50.4s)
        let sys1 = retimer.adjustedPTS(forRawPTS: CMTime(seconds: 50.6, preferredTimescale: 600), track: .systemAudio)
        let mic1 = retimer.adjustedPTS(forRawPTS: CMTime(seconds: 50.4, preferredTimescale: 600), track: .microphone)
        let mic2 = retimer.adjustedPTS(forRawPTS: CMTime(seconds: 50.5, preferredTimescale: 600), track: .microphone)

        #expect(abs((sys1?.seconds ?? -1) - 0.6) < 0.0001)
        // Must NOT be clamped to 0.6s by system audio!
        #expect(abs((mic1?.seconds ?? -1) - 0.4) < 0.0001)
        #expect(abs((mic2?.seconds ?? -1) - 0.5) < 0.0001)
    }

    @Test("RecordingRegionGeometry converts AppKit bottom-left rect to top-left display-local crop with even Retina pixels")
    func cropGeometryEvenPixelAlignment() {
        // 1512x982 Retina 2x display positioned at origin (0, 0)
        let displayFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        // AppKit rect near top-left: x=100, y=500 (from bottom), width=641 (odd!), height=361 (odd!)
        let appKitRect = CGRect(x: 100, y: 500, width: 641, height: 361)

        let resolved = RecordingRegionGeometry.resolveCrop(
            appKitRect: appKitRect,
            displayAppKitFrame: displayFrame,
            backingScaleFactor: 2.0
        )

        // Top-left local Y = 982 - (500 + 361) = 121
        #expect(abs(resolved.sourceRectPoints.origin.x - 100) < 0.01)
        #expect(abs(resolved.sourceRectPoints.origin.y - 121) < 0.01)
        #expect(resolved.pixelWidth % 2 == 0)
        #expect(resolved.pixelHeight % 2 == 0)
        #expect(resolved.pixelWidth == 1282)
        #expect(resolved.pixelHeight == 722)
    }

    @Test("RecordingRegionGeometry handles secondary display with negative coordinates and clamps out-of-bounds rects")
    func secondaryDisplayCropClamping() {
        let displayFrame = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let appKitRect = CGRect(x: -1950, y: 100, width: 500, height: 400)

        let resolved = RecordingRegionGeometry.resolveCrop(
            appKitRect: appKitRect,
            displayAppKitFrame: displayFrame,
            backingScaleFactor: 1.0
        )

        #expect(resolved.sourceRectPoints.origin.x == 0)
        #expect(resolved.pixelWidth % 2 == 0)
        #expect(resolved.pixelHeight % 2 == 0)
        #expect(resolved.pixelWidth <= 1920)
        #expect(resolved.pixelHeight <= 1080)
    }

    @Test("RecorderMicTapFactory builds nonisolated audio callback safe on background queues without Swift 6 @MainActor trap")
    func micTapFactoryBackgroundQueueSafety() async {
        final class Counter: @unchecked Sendable {
            var level: Float = -1
        }
        struct UncheckedTapRunner: @unchecked Sendable {
            let block: AVAudioNodeTapBlock
            let pcm: AVAudioPCMBuffer
            let time: AVAudioTime
            func run() { block(pcm, time) }
        }
        let counter = Counter()
        let block = RecorderMicTapFactory.makeTapBlock { _, peak in
            counter.level = peak
        }

        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 256)!
        pcm.frameLength = 256
        if let channel = pcm.floatChannelData?[0] {
            for i in 0 ..< 256 {
                channel[i] = 0.5
            }
        }
        let audioTime = AVAudioTime(sampleTime: 0, atRate: 48_000)
        let runner = UncheckedTapRunner(block: block, pcm: pcm, time: audioTime)

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                runner.run()
                continuation.resume()
            }
        }

        #expect(counter.level > 0.4 && counter.level <= 1.0)
    }

    @Test("RecorderService state transitions stay safe when idle and trashExportedFile moves file to Trash")
    func recorderServiceIdleAndTrash() async throws {
        let service = RecorderService()
        #expect(await service.currentState() == .idle)

        // Calling pause/resume/discard/stop while idle must not crash or throw
        await service.pauseRecording()
        #expect(await service.currentState() == .idle)
        await service.resumeRecording()
        #expect(await service.currentState() == .idle)
        let stopped = try await service.stopRecording()
        #expect(stopped == nil)

        // Verify trashExportedFile actually removes target file from disk (moves to macOS Trash)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScreenMindRecorderTrashTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dummy = tempDir.appendingPathComponent("sample-export.gif")
        try Data([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]).write(to: dummy)
        #expect(FileManager.default.fileExists(atPath: dummy.path) == true)

        try await service.trashExportedFile(at: dummy)
        #expect(FileManager.default.fileExists(atPath: dummy.path) == false)
    }
}
