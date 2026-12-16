import CoreGraphics
import Foundation

public struct EstimatedFileSize: Equatable, Sendable {
    public let bytes: Int64
    public let formattedString: String
    public let isLargeWarning: Bool
    public let hintZh: String?
    public let hintEn: String?

    public init(
        bytes: Int64,
        formattedString: String,
        isLargeWarning: Bool,
        hintZh: String? = nil,
        hintEn: String? = nil
    ) {
        self.bytes = bytes
        self.formattedString = formattedString
        self.isLargeWarning = isLargeWarning
        self.hintZh = hintZh
        self.hintEn = hintEn
    }
}

/// Pure, deterministic output file size estimator for GIF and hardware-encoded MP4/HEVC/MOV exports.
public enum RecordingSizeEstimator: Sendable {
    private static let gifLargeWarningThresholdBytes: Int64 = 10 * 1024 * 1024 // 10 MB

    public static func estimateGIF(
        durationSeconds: Double,
        sourcePixelSize: CGSize,
        options: GIFExportOptions
    ) -> EstimatedFileSize {
        let safeDuration = max(0.1, durationSeconds)
        let outSize = options.scaledOutputSize(for: sourcePixelSize)
        let pixelsPerFrame = Double(max(1, outSize.width * outSize.height))
        let fps = Double(max(1, options.framesPerSecond))

        // Screen recordings have high spatial redundancy (UI flat fills), so LZW achieves ~0.075–0.13 bytes/pixel
        // depending on palette size, and inter-frame static deduplication removes ~32% redundant frames on average.
        let colorFactor: Double
        switch options.maxColors {
        case ...64: colorFactor = 0.058
        case ...128: colorFactor = 0.076
        default: colorFactor = 0.098
        }
        let dedupFactor = options.deduplicateStaticFrames ? 0.68 : 1.0
        let rawBytes = safeDuration * fps * pixelsPerFrame * colorFactor * dedupFactor
        let bytes = max(Int64(16_384), Int64(rawBytes.rounded()))
        let formatted = formatByteCount(bytes)

        let isLarge = bytes >= gifLargeWarningThresholdBytes
        let hintZh = isLarge
            ? "预估体积偏大（> 10 MB），建议降至 15 fps / 75% 缩放或改用 MP4 导出"
            : "适合直接粘贴到飞书、微信、GitHub 或文档中播放"
        let hintEn = isLarge
            ? "Large GIF (> 10 MB). Lower FPS/scale or switch to MP4 for smaller size."
            : "Compact enough for chat, docs, and GitHub issues."

        return EstimatedFileSize(
            bytes: bytes,
            formattedString: formatted,
            isLargeWarning: isLarge,
            hintZh: hintZh,
            hintEn: hintEn
        )
    }

    public static func estimateVideo(
        durationSeconds: Double,
        sourcePixelSize: CGSize,
        hasAudio: Bool,
        options: VideoExportOptions
    ) -> EstimatedFileSize {
        let safeDuration = max(0.1, durationSeconds)
        let outSize = options.beautify.outputPixelSize(for: sourcePixelSize)
        let pixels = Double(max(1, outSize.width * outSize.height))
        let fpsFactor = options.framesPerSecond >= 60 ? 1.28 : 1.0

        let codecMultiplier: Double
        switch options.format {
        case .mp4H264: codecMultiplier = 1.0
        case .mp4HEVC: codecMultiplier = 0.68
        case .mov: codecMultiplier = 1.15
        case .gif: codecMultiplier = 1.0
        }

        let targetVideoBitsPerSec = max(
            450_000.0,
            pixels * options.quality.h264BitsPerPixelPerSecond * 28.0 * fpsFactor * codecMultiplier
        )
        let audioBitsPerSec = (hasAudio && options.includeAudio) ? 160_000.0 : 0.0
        let totalBytes = ((targetVideoBitsPerSec + audioBitsPerSec) / 8.0) * safeDuration
        let bytes = max(Int64(32_768), Int64(totalBytes.rounded()))
        let formatted = formatByteCount(bytes)

        let hintZh: String
        let hintEn: String
        switch options.format {
        case .mp4HEVC:
            hintZh = "Apple Silicon 硬件 HEVC 编码，同等清晰度体积更小"
            hintEn = "Hardware HEVC encoding: sharper quality at smaller file size."
        case .mov:
            hintZh = "QuickTime 原生封装，适合 macOS / Keynote / Final Cut 流程"
            hintEn = "Native QuickTime container for macOS, Keynote, and editing workflows."
        default:
            hintZh = "Apple Silicon 硬件 H.264 编码，全平台浏览器与社交工具即播"
            hintEn = "Hardware H.264 encoding for universal playback across platforms."
        }

        return EstimatedFileSize(
            bytes: bytes,
            formattedString: formatted,
            isLargeWarning: false,
            hintZh: hintZh,
            hintEn: hintEn
        )
    }

    /// Computes target average video bitrate (bits/sec) for VideoToolbox `AVAssetWriterInput`.
    public static func targetVideoBitrate(
        outputPixelSize: CGSize,
        options: VideoExportOptions
    ) -> Int {
        let pixels = Double(max(1, outputPixelSize.width * outputPixelSize.height))
        let fpsFactor = options.framesPerSecond >= 60 ? 1.28 : 1.0
        let codecMultiplier: Double
        switch options.format {
        case .mp4H264: codecMultiplier = 1.0
        case .mp4HEVC: codecMultiplier = 0.72
        case .mov: codecMultiplier = 1.15
        case .gif: codecMultiplier = 1.0
        }
        let raw = pixels * options.quality.h264BitsPerPixelPerSecond * 28.0 * fpsFactor * codecMultiplier
        return Int(min(max(raw, 600_000), 35_000_000).rounded())
    }

    public static func formatByteCount(_ bytes: Int64) -> String {
        let safe = max(0, bytes)
        if safe < 1024 {
            return "\(safe) B"
        }
        let kb = Double(safe) / 1024.0
        if kb < 1024.0 {
            return String(format: "%.0f KB", kb)
        }
        let mb = kb / 1024.0
        if mb < 100.0 {
            return String(format: "%.1f MB", mb)
        }
        return String(format: "%.0f MB", mb)
    }
}
