import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import Foundation

/// Metal-backed `CoreImage` frame beautifier shared by live preview frame extraction,
/// hardware video export (`ClipExporter`), and animated GIF export (`GIFEncoder`).
public enum FrameBeautifier {
    private static let sharedContext = CIContext(options: [
        .cacheIntermediates: false,
        .useSoftwareRenderer: false
    ])

    /// Applies backdrop gradient, `0–48px` padding, rounded frame corners, and soft elevation shadow.
    public static func beautify(
        ciImage source: CIImage,
        sourceSize: CGSize,
        options: FrameBeautifyOptions
    ) -> CIImage {
        let outputSize = options.outputPixelSize(for: sourceSize)
        let canvasRect = CGRect(origin: .zero, size: outputSize)

        // Normalize source origin to (0, 0)
        let normalizedSource = source.transformed(
            by: CGAffineTransform(translationX: -source.extent.origin.x, y: -source.extent.origin.y)
        )

        guard options.isEnabled else {
            return normalizedSource.cropped(to: canvasRect)
        }

        let padX = (outputSize.width - sourceSize.width) / 2.0
        let padY = (outputSize.height - sourceSize.height) / 2.0
        let contentRect = CGRect(x: padX, y: padY, width: sourceSize.width, height: sourceSize.height)

        // 1. Gradient backdrop
        let (startHex, endHex) = options.backdrop.gradientHexPair
        let gradient = CIFilter.linearGradient()
        gradient.point0 = CGPoint(x: 0, y: outputSize.height)
        gradient.point1 = CGPoint(x: outputSize.width, y: 0)
        gradient.color0 = ciColor(hex: startHex)
        gradient.color1 = ciColor(hex: endHex)
        var composed = (gradient.outputImage ?? CIImage(color: .white)).cropped(to: canvasRect)

        // 2. Soft inner drop shadow behind the video frame
        let radius = min(options.cornerRadius, min(sourceSize.width, sourceSize.height) * 0.15)
        if options.showShadow {
            let shadowMaskGen = CIFilter.roundedRectangleGenerator()
            shadowMaskGen.extent = contentRect.offsetBy(dx: 0, dy: -max(3, options.effectivePadding * 0.14))
            shadowMaskGen.radius = Float(radius)
            shadowMaskGen.color = CIColor(red: 0, green: 0, blue: 0, alpha: 0.24)
            if let shadowRect = shadowMaskGen.outputImage {
                let blurred = shadowRect
                    .clampedToExtent()
                    .applyingGaussianBlur(sigma: Double(max(6, options.effectivePadding * 0.45)))
                    .cropped(to: canvasRect)
                composed = blurred.composited(over: composed)
            }
        }

        // 3. Rounded video frame composited over backdrop
        let positionedSource = normalizedSource.transformed(by: CGAffineTransform(translationX: padX, y: padY))
        let maskGen = CIFilter.roundedRectangleGenerator()
        maskGen.extent = contentRect
        maskGen.radius = Float(radius)
        maskGen.color = CIColor(red: 1, green: 1, blue: 1, alpha: 1)

        if let mask = maskGen.outputImage,
           let masked = CIFilter(name: "CISourceInCompositing", parameters: [
               kCIInputImageKey: positionedSource,
               kCIInputBackgroundImageKey: mask
           ])?.outputImage {
            composed = masked.composited(over: composed)
        } else {
            composed = positionedSource.composited(over: composed)
        }

        return composed.cropped(to: canvasRect)
    }

    public static func beautify(cgImage: CGImage, options: FrameBeautifyOptions) -> CGImage? {
        let sourceSize = CGSize(width: cgImage.width, height: cgImage.height)
        let ci = CIImage(cgImage: cgImage)
        let out = beautify(ciImage: ci, sourceSize: sourceSize, options: options)
        let rect = CGRect(origin: .zero, size: options.outputPixelSize(for: sourceSize))
        return sharedContext.createCGImage(out, from: rect)
    }

    /// Renders a beautified `CVPixelBuffer` directly into a target `CVPixelBuffer` for zero-copy hardware video encoding.
    public static func render(
        sourcePixelBuffer: CVPixelBuffer,
        into destinationPixelBuffer: CVPixelBuffer,
        options: FrameBeautifyOptions
    ) {
        let sourceSize = CGSize(
            width: CVPixelBufferGetWidth(sourcePixelBuffer),
            height: CVPixelBufferGetHeight(sourcePixelBuffer)
        )
        let ciSource = CIImage(cvPixelBuffer: sourcePixelBuffer)
        let beautified = beautify(ciImage: ciSource, sourceSize: sourceSize, options: options)
        sharedContext.render(beautified, to: destinationPixelBuffer)
    }

    /// Scales a `CGImage` to `targetSize` and optionally applies subtle color quantization for compact GIF palettes.
    public static func scaleAndPrepareForGIF(
        cgImage: CGImage,
        targetSize: CGSize,
        maxColors: Int
    ) -> CGImage? {
        let targetW = max(2, Int(targetSize.width.rounded()))
        let targetH = max(2, Int(targetSize.height.rounded()))
        var ci = CIImage(cgImage: cgImage)

        if cgImage.width != targetW || cgImage.height != targetH {
            let scaleX = CGFloat(targetW) / CGFloat(max(1, cgImage.width))
            let scaleY = CGFloat(targetH) / CGFloat(max(1, cgImage.height))
            ci = ci.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        }

        if maxColors <= 64 {
            let posterize = CIFilter.colorPosterize()
            posterize.inputImage = ci
            posterize.levels = 7
            if let out = posterize.outputImage {
                ci = out
            }
        } else if maxColors <= 128 {
            let posterize = CIFilter.colorPosterize()
            posterize.inputImage = ci
            posterize.levels = 14
            if let out = posterize.outputImage {
                ci = out
            }
        }

        let rect = CGRect(x: 0, y: 0, width: targetW, height: targetH)
        return sharedContext.createCGImage(ci.cropped(to: rect), from: rect)
    }

    private static func ciColor(hex: String) -> CIColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return CIColor(red: r, green: g, blue: b, alpha: 1.0)
    }
}
