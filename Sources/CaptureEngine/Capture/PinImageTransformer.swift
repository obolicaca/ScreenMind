import CoreGraphics
import CoreImage
import Foundation

/// Non-destructive transform and display state of a borderless desktop Pin (`FR-03`).
public struct PinTransformState: Equatable, Sendable {
    public static let defaultGroupName = "默认分组"

    public var scale: CGFloat = 1.0
    public var opacity: CGFloat = 1.0
    /// Number of 90-degree clockwise rotations (`0, 1, 2, 3`).
    public var rotationSteps: Int = 0
    public var flippedHorizontal: Bool = false
    public var flippedVertical: Bool = false
    public var isGrayscale: Bool = false
    public var isThumbnailMode: Bool = false
    public var hasShadow: Bool = true
    public var alwaysOnTop: Bool = true
    public var isClickThrough: Bool = false
    public var isPositionAndScaleLocked: Bool = false
    public var groupName: String = PinTransformState.defaultGroupName
    public var savedFileURL: URL?

    public init() {}

    public mutating func rotateClockwise() {
        rotationSteps = (rotationSteps + 1) % 4
    }

    public mutating func rotateCounterClockwise() {
        rotationSteps = (rotationSteps + 3) % 4
    }

    public mutating func resetImageTransforms() {
        scale = 1.0
        opacity = 1.0
        rotationSteps = 0
        flippedHorizontal = false
        flippedVertical = false
        isGrayscale = false
        isThumbnailMode = false
    }

    public var isQuarterTurnRotated: Bool {
        rotationSteps % 2 == 1
    }

    public var hasPixelTransforms: Bool {
        rotationSteps != 0 || flippedHorizontal || flippedVertical || isGrayscale
    }
}

/// Pure CoreGraphics / CoreImage processor applying rotation, horizontal/vertical flip,
/// grayscale filtering, and logical window sizing for `PinnedImagePanel` (`FR-03.3`).
public enum PinImageTransformer {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Computes the logical on-screen window size accounting for 90°/270° rotation, zoom scale, and thumbnail mode.
    public static func displayedLogicalSize(
        baseLogicalSize: CGSize,
        state: PinTransformState
    ) -> CGSize {
        let oriented = state.isQuarterTurnRotated
            ? CGSize(width: baseLogicalSize.height, height: baseLogicalSize.width)
            : baseLogicalSize

        guard oriented.width > 0, oriented.height > 0 else {
            return CGSize(width: 80, height: 80)
        }

        if state.isThumbnailMode {
            let maxSide: CGFloat = 128
            let factor = min(1.0, maxSide / max(oriented.width, oriented.height))
            return CGSize(
                width: max(44, (oriented.width * factor).rounded()),
                height: max(44, (oriented.height * factor).rounded())
            )
        }

        let clampedScale = min(2.0, max(0.35, state.scale))
        return CGSize(
            width: max(36, (oriented.width * clampedScale).rounded()),
            height: max(36, (oriented.height * clampedScale).rounded())
        )
    }

    /// Convenience seam applying all geometric & grayscale fields from `PinTransformState`.
    public static func applyTransform(to cgImage: CGImage, state: PinTransformState) -> CGImage? {
        applyTransform(
            to: cgImage,
            rotationSteps: state.rotationSteps,
            flippedHorizontal: state.flippedHorizontal,
            flippedVertical: state.flippedVertical,
            isGrayscale: state.isGrayscale
        )
    }

    /// Applies clockwise rotation (90° increments), horizontal/vertical flip, and optional grayscale to `cgImage`.
    public static func applyTransform(
        to cgImage: CGImage,
        rotationSteps: Int,
        flippedHorizontal: Bool,
        flippedVertical: Bool,
        isGrayscale: Bool
    ) -> CGImage? {
        let normSteps = ((rotationSteps % 4) + 4) % 4
        if normSteps == 0 && !flippedHorizontal && !flippedVertical && !isGrayscale {
            return cgImage
        }

        let srcW = cgImage.width
        let srcH = cgImage.height
        let dstW = (normSteps % 2 == 1) ? srcH : srcW
        let dstH = (normSteps % 2 == 1) ? srcW : srcH

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        ctx.translateBy(x: CGFloat(dstW) / 2, y: CGFloat(dstH) / 2)
        if flippedHorizontal {
            ctx.scaleBy(x: -1, y: 1)
        }
        if flippedVertical {
            ctx.scaleBy(x: 1, y: -1)
        }
        // In CGContext (Y up), clockwise rotation is a negative angle
        let radians = -CGFloat(normSteps) * (.pi / 2.0)
        ctx.rotate(by: radians)
        ctx.draw(cgImage, in: CGRect(x: -CGFloat(srcW) / 2, y: -CGFloat(srcH) / 2, width: CGFloat(srcW), height: CGFloat(srcH)))

        guard let geometryImage = ctx.makeImage() else { return nil }
        guard isGrayscale else { return geometryImage }

        let ciInput = CIImage(cgImage: geometryImage)
        guard let filter = CIFilter(name: "CIColorControls") else { return geometryImage }
        filter.setValue(ciInput, forKey: kCIInputImageKey)
        filter.setValue(0.0, forKey: kCIInputSaturationKey)
        guard let ciOut = filter.outputImage,
              let grayImage = ciContext.createCGImage(ciOut, from: ciInput.extent) else {
            return geometryImage
        }
        return grayImage
    }
}
