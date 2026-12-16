import CoreGraphics
import Foundation
import ScreenMindCore
import UniformTypeIdentifiers

// MARK: - Formats & Studio Modes

public enum RecordingFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case mp4H264 = "mp4_h264"
    case mp4HEVC = "mp4_hevc"
    case mov
    case gif

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .mp4H264, .mp4HEVC: "mp4"
        case .mov: "mov"
        case .gif: "gif"
        }
    }

    public var contentType: UTType {
        switch self {
        case .mp4H264, .mp4HEVC: .mpeg4Movie
        case .mov: .quickTimeMovie
        case .gif: .gif
        }
    }

    public var isVideo: Bool {
        self != .gif
    }

    public static var videoFormats: [RecordingFormat] {
        [.mp4H264, .mp4HEVC, .mov]
    }

    public func displayTitle(language: AppLanguage) -> String {
        switch self {
        case .mp4H264:
            L10n.text("MP4 · H.264（全平台兼容）", "MP4 · H.264 (Universal)", language: language)
        case .mp4HEVC:
            L10n.text("MP4 · HEVC H.265（高压缩清晰）", "MP4 · HEVC H.265 (Compact)", language: language)
        case .mov:
            L10n.text("MOV · Apple 原生封装", "MOV · Apple QuickTime", language: language)
        case .gif:
            L10n.text("GIF 动图", "Animated GIF", language: language)
        }
    }

    public func shortLabel(language: AppLanguage) -> String {
        switch self {
        case .mp4H264: "MP4 (H.264)"
        case .mp4HEVC: "MP4 (HEVC)"
        case .mov: "MOV"
        case .gif: "GIF"
        }
    }

    public static func fromSettingsString(_ raw: String) -> RecordingFormat {
        let lower = raw.lowercased()
        if lower.contains("hevc") || lower.contains("265") { return .mp4HEVC }
        if lower.contains("mov") { return .mov }
        if lower.contains("gif") { return .gif }
        return .mp4H264
    }
}

public enum RecordingStudioMode: String, CaseIterable, Sendable, Identifiable {
    case gif
    case video

    public var id: String { rawValue }

    public func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .gif:
            L10n.text("转为 GIF 动图", "Export GIF", language: language)
        case .video:
            L10n.text("导出视频 (MP4 / MOV)", "Export Video (MP4 / MOV)", language: language)
        }
    }
}

// MARK: - Pre-Recording Setup Options

public enum RecordingAspectPreset: String, CaseIterable, Sendable, Identifiable {
    case fullScreen
    case freeform
    case ratio16x9
    case ratio9x16
    case ratio4x3
    case ratio3x4
    case ratio1x1
    case ratio21x9

    public var id: String { rawValue }

    /// Target width / height aspect ratio, or `nil` for fullScreen / freeform.
    public var aspectRatio: CGFloat? {
        switch self {
        case .fullScreen, .freeform: nil
        case .ratio16x9: 16.0 / 9.0
        case .ratio9x16: 9.0 / 16.0
        case .ratio4x3: 4.0 / 3.0
        case .ratio3x4: 3.0 / 4.0
        case .ratio1x1: 1.0
        case .ratio21x9: 21.0 / 9.0
        }
    }

    public func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .fullScreen: L10n.text("全屏", "Full Screen", language: language)
        case .freeform: L10n.text("自由框选", "Freeform", language: language)
        case .ratio16x9: "16:9"
        case .ratio9x16: "9:16"
        case .ratio4x3: "4:3"
        case .ratio3x4: "3:4"
        case .ratio1x1: "1:1"
        case .ratio21x9: "21:9"
        }
    }
}

public enum RecordingRegionMode: Equatable, Sendable {
    case fullScreen(displayID: CGDirectDisplayID? = nil)
    case customRect(CGRect, displayID: CGDirectDisplayID? = nil)

    public var displayID: CGDirectDisplayID? {
        switch self {
        case let .fullScreen(id): id
        case let .customRect(_, id): id
        }
    }

    public var customAppKitRect: CGRect? {
        switch self {
        case .fullScreen: nil
        case let .customRect(rect, _): rect
        }
    }
}

public struct RecordingOptions: Equatable, Sendable {
    public var region: RecordingRegionMode
    public var framesPerSecond: Int
    public var captureSystemAudio: Bool
    public var captureMicrophone: Bool
    public var showClickRipple: Bool
    public var showKeystrokeHUD: Bool
    public var countdownSeconds: Int
    public var excludedWindowNumbers: [Int]

    public init(
        region: RecordingRegionMode = .fullScreen(),
        framesPerSecond: Int = 60,
        captureSystemAudio: Bool = true,
        captureMicrophone: Bool = false,
        showClickRipple: Bool = true,
        showKeystrokeHUD: Bool = true,
        countdownSeconds: Int = 3,
        excludedWindowNumbers: [Int] = []
    ) {
        self.region = region
        self.framesPerSecond = framesPerSecond
        self.captureSystemAudio = captureSystemAudio
        self.captureMicrophone = captureMicrophone
        self.showClickRipple = showClickRipple
        self.showKeystrokeHUD = showKeystrokeHUD
        self.countdownSeconds = countdownSeconds
        self.excludedWindowNumbers = excludedWindowNumbers
    }
}

// MARK: - Live Session State & Telemetry

public enum RecordingSessionState: Equatable, Sendable {
    case idle
    case preparing
    case recording
    case paused
    case stopping

    public var isActive: Bool {
        switch self {
        case .recording, .paused: true
        case .idle, .preparing, .stopping: false
        }
    }
}

public struct RecordingTelemetry: Equatable, Sendable {
    public var elapsedSeconds: Double
    public var estimatedFileBytes: Int64
    /// Normalized peak audio level in `0.0 ... 1.0`.
    public var audioLevel: Float
    public var isPaused: Bool
    public var pixelSize: CGSize

    public init(
        elapsedSeconds: Double = 0,
        estimatedFileBytes: Int64 = 0,
        audioLevel: Float = 0,
        isPaused: Bool = false,
        pixelSize: CGSize = .zero
    ) {
        self.elapsedSeconds = elapsedSeconds
        self.estimatedFileBytes = estimatedFileBytes
        self.audioLevel = audioLevel
        self.isPaused = isPaused
        self.pixelSize = pixelSize
    }
}

public struct RecordedClipInfo: Equatable, Sendable {
    public let fileURL: URL
    public let durationSeconds: Double
    public let pixelSize: CGSize
    public let framesPerSecond: Int
    public let hasAudioTrack: Bool
    public let createdAt: Date
    public let showClickRippleHint: Bool
    public let showKeystrokeHUDHint: Bool

    public init(
        fileURL: URL,
        durationSeconds: Double,
        pixelSize: CGSize,
        framesPerSecond: Int,
        hasAudioTrack: Bool,
        createdAt: Date = Date(),
        showClickRippleHint: Bool = true,
        showKeystrokeHUDHint: Bool = true
    ) {
        self.fileURL = fileURL
        self.durationSeconds = durationSeconds
        self.pixelSize = pixelSize
        self.framesPerSecond = framesPerSecond
        self.hasAudioTrack = hasAudioTrack
        self.createdAt = createdAt
        self.showClickRippleHint = showClickRippleHint
        self.showKeystrokeHUDHint = showKeystrokeHUDHint
    }
}

// MARK: - Frame Beautification

public enum FrameBeautifyBackdrop: String, CaseIterable, Codable, Sendable, Identifiable {
    case none
    case softGray = "soft_gray"
    case obsidian
    case warmApricot = "warm_apricot"

    public var id: String { rawValue }

    public func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .none: L10n.text("无底框", "None", language: language)
        case .softGray: L10n.text("柔灰", "Soft Gray", language: language)
        case .obsidian: L10n.text("深曜石", "Obsidian", language: language)
        case .warmApricot: L10n.text("暖杏", "Warm Apricot", language: language)
        }
    }

    /// Top-left and bottom-right sRGB hex endpoints for gradient backdrop rendering (shared by preview & CoreImage).
    public var gradientHexPair: (startHex: String, endHex: String) {
        switch self {
        case .none: ("#FFFFFF", "#FFFFFF")
        case .softGray: ("#F3F4F6", "#E5E7EB")
        case .obsidian: ("#27272A", "#111827")
        case .warmApricot: ("#FFF4EB", "#FDE0CC")
        }
    }
}

public struct FrameBeautifyOptions: Equatable, Codable, Sendable {
    public var backdrop: FrameBeautifyBackdrop
    public var padding: CGFloat
    public var cornerRadius: CGFloat
    public var showShadow: Bool

    public init(
        backdrop: FrameBeautifyBackdrop = .none,
        padding: CGFloat = 24,
        cornerRadius: CGFloat = 12,
        showShadow: Bool = true
    ) {
        self.backdrop = backdrop
        self.padding = min(max(padding, 0), 48)
        self.cornerRadius = cornerRadius
        self.showShadow = showShadow
    }

    public var isEnabled: Bool {
        backdrop != .none && padding > 0
    }

    public var effectivePadding: CGFloat {
        backdrop == .none ? 0 : min(max(padding.rounded(), 0), 48)
    }

    /// Computes even-pixel-aligned output dimensions suitable for VideoToolbox H.264/HEVC encoding.
    public func outputPixelSize(for sourcePixelSize: CGSize) -> CGSize {
        let baseW = max(2, Int(sourcePixelSize.width.rounded()))
        let baseH = max(2, Int(sourcePixelSize.height.rounded()))
        let pad = Int(effectivePadding.rounded())
        let rawW = baseW + pad * 2
        let rawH = baseH + pad * 2
        let evenW = max(2, (rawW / 2) * 2)
        let evenH = max(2, (rawH / 2) * 2)
        return CGSize(width: evenW, height: evenH)
    }
}

// MARK: - Export Options & Results

public enum VideoQualityTier: String, CaseIterable, Codable, Sendable, Identifiable {
    case original
    case standard
    case compact

    public var id: String { rawValue }

    public func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .original: L10n.text("原画", "Original", language: language)
        case .standard: L10n.text("标准", "Standard", language: language)
        case .compact: L10n.text("轻量", "Compact", language: language)
        }
    }

    /// Reference bits-per-pixel-per-second target for H.264 at 1080p.
    public var h264BitsPerPixelPerSecond: Double {
        switch self {
        case .original: 0.145
        case .standard: 0.085
        case .compact: 0.045
        }
    }
}

public enum GIFLoopMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case forever
    case once

    public var id: String { rawValue }

    /// ImageIO `kCGImagePropertyGIFLoopCount`: `0` loops infinitely, `1` plays once.
    public var gifLoopCountValue: Int {
        switch self {
        case .forever: 0
        case .once: 1
        }
    }

    public func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .forever: L10n.text("无限循环", "Loop Forever", language: language)
        case .once: L10n.text("仅播放一次", "Play Once", language: language)
        }
    }
}

public struct GIFExportOptions: Equatable, Codable, Sendable {
    public var framesPerSecond: Int
    public var scalePercent: Int
    public var maxColors: Int
    public var loopMode: GIFLoopMode
    public var deduplicateStaticFrames: Bool
    public var beautify: FrameBeautifyOptions

    public static let availableFPS: [Int] = [10, 15, 24, 30]
    public static let availableScalePercents: [Int] = [100, 75, 50]
    public static let availableColorCounts: [Int] = [256, 128, 64]

    public init(
        framesPerSecond: Int = 15,
        scalePercent: Int = 75,
        maxColors: Int = 256,
        loopMode: GIFLoopMode = .forever,
        deduplicateStaticFrames: Bool = true,
        beautify: FrameBeautifyOptions = FrameBeautifyOptions()
    ) {
        self.framesPerSecond = framesPerSecond
        self.scalePercent = scalePercent
        self.maxColors = maxColors
        self.loopMode = loopMode
        self.deduplicateStaticFrames = deduplicateStaticFrames
        self.beautify = beautify
    }

    public func scaledOutputSize(for sourcePixelSize: CGSize) -> CGSize {
        let beautified = beautify.outputPixelSize(for: sourcePixelSize)
        let factor = CGFloat(max(25, min(scalePercent, 100))) / 100.0
        let w = max(2, (Int((beautified.width * factor).rounded()) / 2) * 2)
        let h = max(2, (Int((beautified.height * factor).rounded()) / 2) * 2)
        return CGSize(width: w, height: h)
    }
}

public struct VideoExportOptions: Equatable, Codable, Sendable {
    public var format: RecordingFormat
    public var quality: VideoQualityTier
    public var framesPerSecond: Int
    public var includeAudio: Bool
    public var beautify: FrameBeautifyOptions

    public static let availableFPS: [Int] = [60, 30]

    public init(
        format: RecordingFormat = .mp4H264,
        quality: VideoQualityTier = .standard,
        framesPerSecond: Int = 60,
        includeAudio: Bool = true,
        beautify: FrameBeautifyOptions = FrameBeautifyOptions()
    ) {
        self.format = format.isVideo ? format : .mp4H264
        self.quality = quality
        self.framesPerSecond = framesPerSecond
        self.includeAudio = includeAudio
        self.beautify = beautify
    }
}

public enum ClipExportMode: Equatable, Sendable {
    case gif(GIFExportOptions)
    case video(VideoExportOptions)

    public var format: RecordingFormat {
        switch self {
        case .gif: .gif
        case let .video(opts): opts.format
        }
    }
}

public struct ClipExportRequest: Equatable, Sendable {
    public let sourceURL: URL
    public let timeline: TimelineDocument
    public let mode: ClipExportMode
    public let destinationURL: URL

    public init(
        sourceURL: URL,
        timeline: TimelineDocument,
        mode: ClipExportMode,
        destinationURL: URL
    ) {
        self.sourceURL = sourceURL
        self.timeline = timeline
        self.mode = mode
        self.destinationURL = destinationURL
    }
}

public struct ClipExportResult: Equatable, Sendable {
    public let outputURL: URL
    public let format: RecordingFormat
    public let fileSizeBytes: Int64
    public let durationSeconds: Double
    public let pixelSize: CGSize
    public let frameCount: Int?

    public init(
        outputURL: URL,
        format: RecordingFormat,
        fileSizeBytes: Int64,
        durationSeconds: Double,
        pixelSize: CGSize,
        frameCount: Int? = nil
    ) {
        self.outputURL = outputURL
        self.format = format
        self.fileSizeBytes = fileSizeBytes
        self.durationSeconds = durationSeconds
        self.pixelSize = pixelSize
        self.frameCount = frameCount
    }
}

// MARK: - RecordingManaging High-Leverage Seam

public protocol RecordingManaging: Sendable {
    func currentState() async -> RecordingSessionState
    func telemetryStream() async -> AsyncStream<RecordingTelemetry>
    func startRecording(options: RecordingOptions) async throws
    func pauseRecording() async
    func resumeRecording() async
    func stopRecording() async throws -> RecordedClipInfo?
    func exportClip(
        request: ClipExportRequest,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> ClipExportResult
    func extractFrame(
        from sourceURL: URL,
        atSeconds seconds: Double,
        beautify: FrameBeautifyOptions?
    ) async throws -> CGImage
    func trashExportedFile(at url: URL) async throws
    func discardCurrentRecording() async
}
