import AVFoundation
import CoreGraphics
import CoreMedia
import Foundation
import ImageIO
import ScreenMindCore
import UniformTypeIdentifiers

/// Native ImageIO animated GIF encoder supporting multi-segment stitching, resolution scaling,
/// palette compression (`256 / 128 / 64`), optional frame beautification, and inter-frame
/// static-frame deduplication (merging consecutive identical frames and accumulating frame delay).
enum GIFEncoder {
    private struct EncodedFrame {
        let image: CGImage
        var delaySeconds: Double
    }

    static func exportGIF(
        request: ClipExportRequest,
        options: GIFExportOptions,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> ClipExportResult {
        try Task.checkCancellation()
        onProgress?(0.02)
        let stitched = try await ClipExporter.buildStitchedComposition(
            sourceURL: request.sourceURL,
            timeline: request.timeline,
            includeAudio: false
        )
        try Task.checkCancellation()

        let targetSize = options.scaledOutputSize(for: stitched.sourcePixelSize)
        let fps = max(5, min(30, options.framesPerSecond))
        let frameDelay = 1.0 / Double(fps)
        let totalFrames = max(1, Int((stitched.stitchedDuration * Double(fps)).rounded(.up)))

        let generator = AVAssetImageGenerator(asset: stitched.composition)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(seconds: frameDelay * 0.45, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: frameDelay * 0.45, preferredTimescale: 600)

        var frames: [EncodedFrame] = []
        frames.reserveCapacity(totalFrames)
        var lastSignature: [UInt8]?

        for index in 0 ..< totalFrames {
            try Task.checkCancellation()
            let t = min(Double(index) * frameDelay, max(0, stitched.stitchedDuration - 0.005))
            let cmTime = CMTime(seconds: t, preferredTimescale: 600)

            let rawCG: CGImage
            do {
                rawCG = try await generator.image(at: cmTime).image
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Task.isCancelled { throw CancellationError() }
                AppLogger.recorder.warning("GIF frame decode skipped at \(t, privacy: .public)s: \(error.localizedDescription, privacy: .public)")
                continue
            }

            let beautified = options.beautify.isEnabled
                ? (FrameBeautifier.beautify(cgImage: rawCG, options: options.beautify) ?? rawCG)
                : rawCG

            guard let prepared = FrameBeautifier.scaleAndPrepareForGIF(
                cgImage: beautified,
                targetSize: targetSize,
                maxColors: options.maxColors
            ) else {
                continue
            }

            if options.deduplicateStaticFrames {
                let sig = computeThumbnailSignature(for: prepared)
                if let prev = lastSignature, framesAreStaticMatch(prev, sig), !frames.isEmpty {
                    frames[frames.count - 1].delaySeconds += frameDelay
                } else {
                    frames.append(EncodedFrame(image: prepared, delaySeconds: frameDelay))
                    lastSignature = sig
                }
            } else {
                frames.append(EncodedFrame(image: prepared, delaySeconds: frameDelay))
            }

            let pct = 0.05 + 0.75 * (Double(index + 1) / Double(totalFrames))
            onProgress?(pct)
        }

        try Task.checkCancellation()
        guard !frames.isEmpty else {
            throw ScreenMindError.exportFailed("未能从录屏中采样到有效 GIF 画面帧")
        }

        let destinationURL = request.destinationURL
        try FileManager.default.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }

        guard let destination = CGImageDestinationCreateWithURL(
            destinationURL as CFURL,
            UTType.gif.identifier as CFString,
            frames.count,
            nil
        ) else {
            throw ScreenMindError.exportFailed("无法创建 GIF 写入目标文件")
        }

        let fileProperties: CFDictionary = [
            kCGImagePropertyGIFDictionary as String: [
                kCGImagePropertyGIFLoopCount as String: options.loopMode.gifLoopCountValue
            ]
        ] as CFDictionary
        CGImageDestinationSetProperties(destination, fileProperties)

        for (idx, frame) in frames.enumerated() {
            if Task.isCancelled {
                try? FileManager.default.removeItem(at: destinationURL)
                throw CancellationError()
            }
            let clampedDelay = max(0.02, frame.delaySeconds)
            let frameProperties: CFDictionary = [
                kCGImagePropertyGIFDictionary as String: [
                    kCGImagePropertyGIFDelayTime as String: clampedDelay,
                    kCGImagePropertyGIFUnclampedDelayTime as String: clampedDelay
                ]
            ] as CFDictionary
            CGImageDestinationAddImage(destination, frame.image, frameProperties)

            let pct = 0.80 + 0.18 * (Double(idx + 1) / Double(frames.count))
            onProgress?(pct)
        }

        if Task.isCancelled {
            try? FileManager.default.removeItem(at: destinationURL)
            throw CancellationError()
        }

        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: destinationURL)
            throw ScreenMindError.exportFailed("GIF 编码封装失败")
        }

        let fileSize = (try? FileManager.default.attributesOfItem(atPath: destinationURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        let finalSize = CGSize(width: frames[0].image.width, height: frames[0].image.height)
        onProgress?(1.0)

        return ClipExportResult(
            outputURL: destinationURL,
            format: .gif,
            fileSizeBytes: fileSize,
            durationSeconds: stitched.stitchedDuration,
            pixelSize: finalSize,
            frameCount: frames.count
        )
    }

    // MARK: - Fast 24x24 RGB Static Frame Signature

    private static func computeThumbnailSignature(for image: CGImage) -> [UInt8] {
        let side = 24
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        bytes.withUnsafeMutableBytes { rawBuf in
            guard let ptr = rawBuf.baseAddress,
                  let ctx = CGContext(
                      data: ptr,
                      width: side,
                      height: side,
                      bitsPerComponent: 8,
                      bytesPerRow: side * 4,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return bytes
    }

    private static func framesAreStaticMatch(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count, !a.isEmpty else { return false }
        var totalDiff: Int = 0
        var maxChannelDiff: Int = 0
        let pixelCount = a.count / 4
        for p in 0 ..< pixelCount {
            let offset = p * 4
            let dr = abs(Int(a[offset]) - Int(b[offset]))
            let dg = abs(Int(a[offset + 1]) - Int(b[offset + 1]))
            let db = abs(Int(a[offset + 2]) - Int(b[offset + 2]))
            let m = max(dr, max(dg, db))
            if m > maxChannelDiff { maxChannelDiff = m }
            totalDiff += dr + dg + db
        }
        let meanDiff = Double(totalDiff) / Double(pixelCount * 3)
        // Treat frames as static when average RGB change < 2.2 / 255 and no major localized spike
        return meanDiff < 2.2 && maxChannelDiff < 18
    }
}
