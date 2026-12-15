import CoreGraphics
import Foundation

/// Pure coordinate transformations between Quartz/ScreenCaptureKit (top-left primary origin, Y down),
/// AppKit global screen points (bottom-left primary origin, Y up), display-local points, and CGImage pixels.
public enum CoordinateMapper {
    /// Converts a Quartz global rect (origin top-left of primary display, Y down)
    /// into an AppKit global screen rect (origin bottom-left of primary display, Y up).
    public static func quartzToAppKit(_ quartzRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: quartzRect.origin.x,
            y: primaryScreenHeight - (quartzRect.origin.y + quartzRect.size.height),
            width: quartzRect.size.width,
            height: quartzRect.size.height
        )
    }

    /// Converts an AppKit global screen rect into a Quartz global rect.
    public static func appKitToQuartz(_ appKitRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: appKitRect.origin.x,
            y: primaryScreenHeight - (appKitRect.origin.y + appKitRect.size.height),
            width: appKitRect.size.width,
            height: appKitRect.size.height
        )
    }

    /// Converts a global AppKit rect into display-local AppKit coordinates (origin bottom-left of display).
    public static func globalToDisplayLocal(_ globalRect: CGRect, displayAppKitFrame: CGRect) -> CGRect {
        CGRect(
            x: globalRect.origin.x - displayAppKitFrame.origin.x,
            y: globalRect.origin.y - displayAppKitFrame.origin.y,
            width: globalRect.size.width,
            height: globalRect.size.height
        )
    }

    /// Converts a display-local AppKit rect back into global AppKit screen coordinates.
    public static func displayLocalToGlobal(_ localRect: CGRect, displayAppKitFrame: CGRect) -> CGRect {
        CGRect(
            x: localRect.origin.x + displayAppKitFrame.origin.x,
            y: localRect.origin.y + displayAppKitFrame.origin.y,
            width: localRect.size.width,
            height: localRect.size.height
        )
    }

    /// Converts a display-local AppKit rect (origin bottom-left, points) into a top-left pixel rect
    /// suitable for `CGImage.cropping(to:)`.
    public static func displayLocalToImagePixelRect(
        _ localRect: CGRect,
        displaySize: CGSize,
        imagePixelSize: CGSize
    ) -> CGRect {
        guard displaySize.width > 0, displaySize.height > 0,
              imagePixelSize.width > 0, imagePixelSize.height > 0 else {
            return .zero
        }

        let bounds = CGRect(origin: .zero, size: displaySize)
        let clamped = localRect.standardized.intersection(bounds)
        guard !clamped.isNull, clamped.width > 0, clamped.height > 0 else {
            return .zero
        }

        let scaleX = imagePixelSize.width / displaySize.width
        let scaleY = imagePixelSize.height / displaySize.height

        let minX = (clamped.minX * scaleX).rounded(.down)
        let minY = ((displaySize.height - clamped.maxY) * scaleY).rounded(.down)
        let maxX = (clamped.maxX * scaleX).rounded(.up)
        let maxY = ((displaySize.height - clamped.minY) * scaleY).rounded(.up)

        let clampedMinX = max(0, min(imagePixelSize.width - 1, minX))
        let clampedMinY = max(0, min(imagePixelSize.height - 1, minY))
        let width = max(1, min(imagePixelSize.width - clampedMinX, maxX - clampedMinX))
        let height = max(1, min(imagePixelSize.height - clampedMinY, maxY - clampedMinY))

        return CGRect(x: clampedMinX, y: clampedMinY, width: width, height: height)
    }

    /// Converts a display-local AppKit point (origin bottom-left, points) into an image pixel point (origin top-left).
    public static func displayLocalPointToImagePixel(
        _ localPoint: CGPoint,
        displaySize: CGSize,
        imagePixelSize: CGSize
    ) -> CGPoint {
        guard displaySize.width > 0, displaySize.height > 0,
              imagePixelSize.width > 0, imagePixelSize.height > 0 else {
            return .zero
        }
        let scaleX = imagePixelSize.width / displaySize.width
        let scaleY = imagePixelSize.height / displaySize.height
        let px = floor(localPoint.x * scaleX)
        let py = floor((displaySize.height - localPoint.y) * scaleY)
        return CGPoint(
            x: max(0, min(imagePixelSize.width - 1, px)),
            y: max(0, min(imagePixelSize.height - 1, py))
        )
    }

    /// Clamps a rect inside display bounds while keeping non-negative dimensions.
    public static func clampedRect(_ rect: CGRect, inside bounds: CGRect) -> CGRect {
        let inter = rect.standardized.intersection(bounds)
        return inter.isNull ? .zero : inter
    }
}
