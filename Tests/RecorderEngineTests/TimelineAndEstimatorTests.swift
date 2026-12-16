import CoreGraphics
import Foundation
import Testing
@testable import RecorderEngine

@Suite("TimelineDocument & RecordingSizeEstimator")
struct TimelineAndEstimatorTests {
    // MARK: - TimelineDocument

    @Test("Fresh timeline starts with a single kept segment spanning full duration")
    func initialTimelineState() {
        let doc = TimelineDocument(totalDuration: 12.0)
        #expect(doc.segments.count == 1)
        #expect(doc.keptSegments.count == 1)
        #expect(doc.segments[0].startSeconds == 0.0)
        #expect(doc.segments[0].endSeconds == 12.0)
        #expect(doc.segments[0].isKept == true)
        #expect(abs(doc.stitchedDuration - 12.0) < 0.0001)
        #expect(doc.stitchOrderSummary() == "拼接：①")
    }

    @Test("Splitting at playhead divides segment cleanly and enforces 0.15s minimum segment duration")
    func splitAndMinimumDurationGuard() {
        var doc = TimelineDocument(totalDuration: 10.0)

        // Too close to start (< 0.15s) -> rejected
        #expect(doc.split(at: 0.10) == false)
        #expect(doc.segments.count == 1)

        // Too close to end (< 0.15s) -> rejected
        #expect(doc.split(at: 9.90) == false)
        #expect(doc.segments.count == 1)

        // Valid splits at 3.0s and 7.0s -> [0..3], [3..7], [7..10]
        #expect(doc.split(at: 3.0) == true)
        #expect(doc.split(at: 7.0) == true)
        #expect(doc.segments.count == 3)
        #expect(abs(doc.segments[0].duration - 3.0) < 0.0001)
        #expect(abs(doc.segments[1].duration - 4.0) < 0.0001)
        #expect(abs(doc.segments[2].duration - 3.0) < 0.0001)
        #expect(doc.stitchOrderSummary() == "拼接：① → ② → ③")

        // Splitting too close to an internal boundary -> rejected
        #expect(doc.split(at: 3.08) == false)
        #expect(doc.segments.count == 3)
    }

    @Test("Non-destructive exclude/restore skips excluded segments and protects last remaining kept segment")
    func excludeRestoreAndLastSegmentProtection() {
        var doc = TimelineDocument(totalDuration: 15.0)
        #expect(doc.split(at: 3.0) == true)
        #expect(doc.split(at: 6.0) == true)
        #expect(doc.split(at: 10.0) == true)
        #expect(doc.split(at: 12.0) == true)
        // Segments: ①[0..3], ②[3..6], ③[6..10], ④[10..12], ⑤[12..15]

        let seg2 = doc.segments[1].id
        let seg4 = doc.segments[3].id
        #expect(doc.toggleKeep(segmentID: seg2) == true)
        #expect(doc.toggleKeep(segmentID: seg4) == true)

        #expect(doc.keptSegments.count == 3)
        #expect(abs(doc.stitchedDuration - 10.0) < 0.0001) // 3 + 4 + 3 = 10s
        #expect(doc.stitchOrderSummary() == "拼接：① → ③ → ⑤")

        // Exclude ① and ③ so only ⑤ remains
        #expect(doc.excludeSegment(id: doc.segments[0].id) == true)
        #expect(doc.excludeSegment(id: doc.segments[2].id) == true)
        #expect(doc.keptSegments.count == 1)

        // Attempting to exclude the last kept segment ⑤ MUST be refused
        #expect(doc.toggleKeep(segmentID: doc.segments[4].id) == false)
        #expect(doc.excludeSegment(id: doc.segments[4].id) == false)
        #expect(doc.keptSegments.count == 1)

        // Restoring ② works immediately
        #expect(doc.restoreSegment(id: seg2) == true)
        #expect(doc.keptSegments.count == 2)
        #expect(doc.stitchOrderSummary() == "拼接：② → ⑤")

        // Reset restores single full segment
        doc.reset()
        #expect(doc.segments.count == 1)
        #expect(doc.segments[0].isKept == true)
        #expect(abs(doc.stitchedDuration - 15.0) < 0.0001)
    }

    @Test("Playback skip and bidirectional source<->stitched time mapping stay exact")
    func playbackSkipAndTimeMapping() {
        var doc = TimelineDocument(totalDuration: 10.0)
        #expect(doc.split(at: 2.0) == true)
        #expect(doc.split(at: 5.0) == true)
        #expect(doc.split(at: 8.0) == true)
        // ①[0..2] kept, ②[2..5] excluded, ③[5..8] kept, ④[8..10] excluded
        #expect(doc.excludeSegment(id: doc.segments[1].id) == true)
        #expect(doc.excludeSegment(id: doc.segments[3].id) == true)
        // Kept: [0..2] (2s) + [5..8] (3s) = 5s stitched

        #expect(abs(doc.stitchedDuration - 5.0) < 0.0001)

        // Inside kept segment ①
        #expect(doc.nextPlayableTime(from: 1.25) == 1.25)
        // Inside excluded segment ② -> jumps straight to start of ③ (5.0s)
        #expect(doc.nextPlayableTime(from: 3.4) == 5.0)
        // Inside excluded tail ④ -> nil (end of playback)
        #expect(doc.nextPlayableTime(from: 8.5) == nil)

        // Source -> Stitched
        #expect(abs(doc.stitchedTime(forSourceTime: 1.5) - 1.5) < 0.0001)
        #expect(abs(doc.stitchedTime(forSourceTime: 3.5) - 2.0) < 0.0001)
        #expect(abs(doc.stitchedTime(forSourceTime: 6.5) - 3.5) < 0.0001)

        // Stitched -> Source
        #expect(abs(doc.sourceTime(forStitchedTime: 1.0) - 1.0) < 0.0001)
        #expect(abs(doc.sourceTime(forStitchedTime: 2.5) - 5.5) < 0.0001)
        #expect(abs(doc.sourceTime(forStitchedTime: 5.0) - 8.0) < 0.0001)
    }

    @Test("Trim handles and internal boundary dragging clamp safely to minimumSegmentDuration")
    func boundaryTrimmingAndClamping() {
        var doc = TimelineDocument(totalDuration: 10.0)
        #expect(doc.split(at: 4.0) == true)

        // Trim leading handle to 1.0s
        #expect(doc.trimStart(to: 1.0) == true)
        #expect(abs(doc.segments[0].startSeconds - 1.0) < 0.0001)

        // Try dragging leading handle past segment end -> clamped to 4.0 - 0.15 = 3.85
        #expect(doc.trimStart(to: 9.0) == true)
        #expect(abs(doc.segments[0].startSeconds - 3.85) < 0.0001)

        // Reset and move internal boundary between [0..4] and [4..10]
        doc.reset()
        #expect(doc.split(at: 4.0) == true)
        #expect(doc.moveBoundary(betweenLeftIndex: 0, to: 6.0) == true)
        #expect(abs(doc.segments[0].endSeconds - 6.0) < 0.0001)
        #expect(abs(doc.segments[1].startSeconds - 6.0) < 0.0001)

        // Attempt to drag past totalDuration -> clamped to 10.0 - 0.15 = 9.85
        #expect(doc.moveBoundary(betweenLeftIndex: 0, to: 15.0) == true)
        #expect(abs(doc.segments[0].endSeconds - 9.85) < 0.0001)
        #expect(abs(doc.segments[1].duration - 0.15) < 0.0001)

        // Move boundary back to 6.0 and test trailing handle trim + minimum duration clamp
        #expect(doc.moveBoundary(betweenLeftIndex: 0, to: 6.0) == true)
        #expect(doc.trimEnd(to: 8.5) == true)
        #expect(abs(doc.segments[1].endSeconds - 8.5) < 0.0001)
        // Can't shrink below 0.15s (6.0 + 0.15 = 6.15)
        #expect(doc.trimEnd(to: 5.0) == true)
        #expect(abs(doc.segments[1].endSeconds - 6.15) < 0.0001)
        #expect(abs(doc.segments[1].duration - 0.15) < 0.0001)
    }

    // MARK: - RecordingSizeEstimator

    @Test("GIF size estimator responds monotonically to FPS, scale, colors, deduplication, and flags large files")
    func gifSizeEstimatorMonotonicity() {
        let base = GIFExportOptions(
            framesPerSecond: 15,
            scalePercent: 75,
            maxColors: 128,
            loopMode: .forever,
            deduplicateStaticFrames: true
        )
        let highFPS = GIFExportOptions(
            framesPerSecond: 30,
            scalePercent: 100,
            maxColors: 256,
            loopMode: .forever,
            deduplicateStaticFrames: false
        )
        let lowScale = GIFExportOptions(
            framesPerSecond: 10,
            scalePercent: 50,
            maxColors: 64,
            loopMode: .forever,
            deduplicateStaticFrames: true
        )

        let pixelSize = CGSize(width: 1920, height: 1080)
        let estBase = RecordingSizeEstimator.estimateGIF(durationSeconds: 10.0, sourcePixelSize: pixelSize, options: base)
        let estHigh = RecordingSizeEstimator.estimateGIF(durationSeconds: 10.0, sourcePixelSize: pixelSize, options: highFPS)
        let estLow = RecordingSizeEstimator.estimateGIF(durationSeconds: 10.0, sourcePixelSize: pixelSize, options: lowScale)

        #expect(estLow.bytes > 0)
        #expect(estLow.bytes < estBase.bytes)
        #expect(estBase.bytes < estHigh.bytes)

        // Large 30s 1080p 30fps full-scale GIF triggers warning hint
        let huge = RecordingSizeEstimator.estimateGIF(durationSeconds: 30.0, sourcePixelSize: pixelSize, options: highFPS)
        #expect(huge.isLargeWarning == true)
        #expect(huge.hintZh != nil)
    }

    @Test("Video size estimator differentiates quality tiers, HEVC vs H.264, and audio inclusion")
    func videoSizeEstimatorComparisons() {
        let pixelSize = CGSize(width: 1920, height: 1080)
        let compact = RecordingSizeEstimator.estimateVideo(
            durationSeconds: 15.0,
            sourcePixelSize: pixelSize,
            hasAudio: false,
            options: VideoExportOptions(format: .mp4H264, quality: .compact, framesPerSecond: 30, includeAudio: false)
        )
        let standardH264 = RecordingSizeEstimator.estimateVideo(
            durationSeconds: 15.0,
            sourcePixelSize: pixelSize,
            hasAudio: true,
            options: VideoExportOptions(format: .mp4H264, quality: .standard, framesPerSecond: 60, includeAudio: true)
        )
        let standardHEVC = RecordingSizeEstimator.estimateVideo(
            durationSeconds: 15.0,
            sourcePixelSize: pixelSize,
            hasAudio: true,
            options: VideoExportOptions(format: .mp4HEVC, quality: .standard, framesPerSecond: 60, includeAudio: true)
        )
        let original = RecordingSizeEstimator.estimateVideo(
            durationSeconds: 15.0,
            sourcePixelSize: pixelSize,
            hasAudio: true,
            options: VideoExportOptions(format: .mp4H264, quality: .original, framesPerSecond: 60, includeAudio: true)
        )

        #expect(compact.bytes < standardH264.bytes)
        #expect(standardHEVC.bytes < standardH264.bytes)
        #expect(standardH264.bytes < original.bytes)
    }

    @Test("Beautification padding enlarges output canvas dimensions cleanly to even pixels")
    func beautifyCanvasSizing() {
        let opts = FrameBeautifyOptions(backdrop: .softGray, padding: 24)
        let out = opts.outputPixelSize(for: CGSize(width: 1200, height: 800))
        #expect(out.width == 1248)
        #expect(out.height == 848)

        let none = FrameBeautifyOptions(backdrop: .none, padding: 24)
        let outNone = none.outputPixelSize(for: CGSize(width: 1201, height: 801))
        // Even-aligned when no backdrop
        #expect(Int(outNone.width) % 2 == 0)
        #expect(Int(outNone.height) % 2 == 0)
    }
}
