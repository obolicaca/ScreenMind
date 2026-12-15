import CoreGraphics
import Foundation
import ScreenMindCore

public enum RecordingFormat: String, CaseIterable, Codable, Sendable {
    case mp4H264 = "mp4_h264"
    case mp4HEVC = "mp4_hevc"
    case mov
    case webm
    case gif
}

public enum RecordingRegionMode: Equatable, Sendable {
    case fullScreen
    case customRect(CGRect)
}

public struct RecordingOptions: Equatable, Sendable {
    public var region: RecordingRegionMode
    public var framesPerSecond: Int
    public var captureSystemAudio: Bool
    public var captureMicrophone: Bool
    public var showClickRipple: Bool
    public var showKeystrokeHUD: Bool

    public init(
        region: RecordingRegionMode = .fullScreen,
        framesPerSecond: Int = 60,
        captureSystemAudio: Bool = true,
        captureMicrophone: Bool = false,
        showClickRipple: Bool = true,
        showKeystrokeHUD: Bool = true
    ) {
        self.region = region
        self.framesPerSecond = framesPerSecond
        self.captureSystemAudio = captureSystemAudio
        self.captureMicrophone = captureMicrophone
        self.showClickRipple = showClickRipple
        self.showKeystrokeHUD = showKeystrokeHUD
    }
}

public struct TimelineSegment: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var startSeconds: Double
    public var endSeconds: Double
    public var isKept: Bool

    public init(id: UUID = UUID(), startSeconds: Double, endSeconds: Double, isKept: Bool = true) {
        self.id = id
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.isKept = isKept
    }
}

public protocol RecordingManaging: Sendable {
    func startRecording(options: RecordingOptions) async throws
    func pauseRecording() async
    func resumeRecording() async
    func stopRecording() async throws -> URL?
    func exportClip(segments: [TimelineSegment], format: RecordingFormat, destinationURL: URL) async throws -> URL
    func trashExportedFile(at url: URL) async throws
    func discardCurrentRecording() async
}

/// Skeleton adapter for Sub-PRD 05 (`RecorderEngine`).
/// ScreenCaptureKit streaming, VideoToolbox MP4/HEVC, GIF encoding, and multi-segment stitching will be filled in Phase 5 (M4).
public actor RecorderService: RecordingManaging {
    public private(set) var isRecording: Bool = false

    public init() {}

    public func startRecording(options: RecordingOptions) async throws {
        isRecording = true
        NSLog("[ScreenMind][RecorderEngine] Reserved seam: startRecording(fps=%d)", options.framesPerSecond)
    }

    public func pauseRecording() async {}

    public func resumeRecording() async {}

    public func stopRecording() async throws -> URL? {
        isRecording = false
        return nil
    }

    public func exportClip(
        segments: [TimelineSegment],
        format: RecordingFormat,
        destinationURL: URL
    ) async throws -> URL {
        destinationURL
    }

    public func trashExportedFile(at url: URL) async throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
    }

    public func discardCurrentRecording() async {
        isRecording = false
    }
}
