import CoreGraphics
import Foundation

public struct MagnifierPatch: Equatable, Sendable {
    /// Grid side length (`2 * radius + 1`, e.g., 11 for radius 5).
    public let gridSize: Int
    /// Row-major top-to-bottom, left-to-right RGBA pixels (`gridSize * gridSize` entries).
    public let pixels: [SampledColor]
    public let centerColor: SampledColor

    public init(gridSize: Int, pixels: [SampledColor], centerColor: SampledColor) {
        self.gridSize = gridSize
        self.pixels = pixels
        self.centerColor = centerColor
    }
}

/// Format-agnostic pixel color sampler & magnifier patch extractor backed by sRGB RGBA8 offscreen rendering.
/// Safely handles Display P3, 10-bit HDR, BGRA, and arbitrary backing row strides without raw-buffer crashes.
public enum PixelColorSampler {
    private static let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// Samples the sRGB color at a pixel coordinate (origin top-left of `cgImage`).
    public static func sampleColor(in cgImage: CGImage, atPixel point: CGPoint) -> SampledColor? {
        guard let patch = sampleMagnifierPatch(in: cgImage, centerPixel: point, radius: 0) else {
            return nil
        }
        return patch.centerColor
    }

    /// Extracts an `(2*radius + 1) x (2*radius + 1)` pixel grid centered on `centerPixel` (origin top-left).
    public static func sampleMagnifierPatch(
        in cgImage: CGImage,
        centerPixel: CGPoint,
        radius: Int = 5
    ) -> MagnifierPatch? {
        let clampedRadius = max(0, min(12, radius))
        let imgW = cgImage.width
        let imgH = cgImage.height
        guard imgW > 0, imgH > 0 else { return nil }

        let cx = max(0, min(imgW - 1, Int(centerPixel.x.rounded(.down))))
        let cy = max(0, min(imgH - 1, Int(centerPixel.y.rounded(.down))))
        let gridSize = clampedRadius * 2 + 1

        var buffer = [UInt8](repeating: 0, count: gridSize * gridSize * 4)
        let bytesPerRow = gridSize * 4
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let ctx = CGContext(
            data: &buffer,
            width: gridSize,
            height: gridSize,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: srgbSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        // Fill out-of-bounds margins with dark neutral gray so screen edges remain legible in the loupe.
        ctx.setFillColor(CGColor(colorSpace: srgbSpace, components: [0.11, 0.11, 0.12, 1.0])!)
        ctx.fill(CGRect(x: 0, y: 0, width: gridSize, height: gridSize))

        let srcMinX = max(0, cx - clampedRadius)
        let srcMinY = max(0, cy - clampedRadius)
        let srcMaxX = min(imgW, cx + clampedRadius + 1)
        let srcMaxY = min(imgH, cy + clampedRadius + 1)

        let cropRect = CGRect(
            x: srcMinX,
            y: srcMinY,
            width: max(1, srcMaxX - srcMinX),
            height: max(1, srcMaxY - srcMinY)
        )

        if let cropped = cgImage.cropping(to: cropRect) {
            let dstX = srcMinX - (cx - clampedRadius)
            // CGContext origin is bottom-left; flip row placement so row 0 of `buffer` corresponds to top-most pixel.
            let dstYTop = srcMinY - (cy - clampedRadius)
            let dstYBottom = gridSize - dstYTop - cropped.height
            ctx.interpolationQuality = .none
            ctx.draw(cropped, in: CGRect(x: dstX, y: dstYBottom, width: cropped.width, height: cropped.height))
        }

        var pixels: [SampledColor] = []
        pixels.reserveCapacity(gridSize * gridSize)

        for row in 0..<gridSize {
            for col in 0..<gridSize {
                let offset = (row * gridSize + col) * 4
                let r = buffer[offset]
                let g = buffer[offset + 1]
                let b = buffer[offset + 2]
                let a = buffer[offset + 3]
                // Unpremultiply if alpha < 255 and > 0
                let (ur, ug, ub): (UInt8, UInt8, UInt8)
                if a > 0 && a < 255 {
                    let factor = 255.0 / Double(a)
                    ur = UInt8(min(255, Int((Double(r) * factor).rounded())))
                    ug = UInt8(min(255, Int((Double(g) * factor).rounded())))
                    ub = UInt8(min(255, Int((Double(b) * factor).rounded())))
                } else {
                    ur = r
                    ug = g
                    ub = b
                }
                let px = CGPoint(x: cx - clampedRadius + col, y: cy - clampedRadius + row)
                pixels.append(SampledColor(red: ur, green: ug, blue: ub, alpha: a, pixelPoint: px))
            }
        }

        let centerIndex = clampedRadius * gridSize + clampedRadius
        let centerColor = pixels[centerIndex]
        return MagnifierPatch(gridSize: gridSize, pixels: pixels, centerColor: centerColor)
    }
}
