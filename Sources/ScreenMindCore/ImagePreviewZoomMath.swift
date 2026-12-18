import CoreGraphics
import Foundation

/// Pure geometry and zoom math for the original-screenshot preview lightbox.
public enum ImagePreviewZoomMath {
    public static let minScale: CGFloat = 0.25
    public static let maxScale: CGFloat = 5.0
    public static let zoomStepFactor: CGFloat = 1.25
    public static let chromeTopHeight: CGFloat = 48.0
    public static let canvasPadding: CGFloat = 24.0
    public static let minWindowSize = CGSize(width: 540, height: 380)

    /// Computes a comfortable initial window frame centered on `visibleScreenFrame`
    /// (or relative to `anchorFrame` if provided) that fits the image cleanly without
    /// exceeding 86% of the visible screen width or 84% of the visible screen height.
    public static func initialWindowFrame(
        imagePixelSize: CGSize,
        backingScale: CGFloat = 2.0,
        visibleScreenFrame: CGRect,
        anchorFrame: CGRect? = nil
    ) -> CGRect {
        let safeScale = max(1.0, backingScale)
        let logicalWidth = max(1.0, imagePixelSize.width / safeScale)
        let logicalHeight = max(1.0, imagePixelSize.height / safeScale)

        let maxW = max(minWindowSize.width, floor(visibleScreenFrame.width * 0.86))
        let maxH = max(minWindowSize.height, floor(visibleScreenFrame.height * 0.84))

        // Prefer showing at least 1x logical size (up to screen cap) with comfortable breathing room.
        let desiredCanvasW = logicalWidth + canvasPadding * 2
        let desiredCanvasH = logicalHeight + canvasPadding * 2

        let aspect = logicalWidth / logicalHeight
        var windowW = min(maxW, max(minWindowSize.width, desiredCanvasW))
        var windowH = min(maxH, max(minWindowSize.height, desiredCanvasH + chromeTopHeight))

        // If the image is very large, preserve aspect ratio inside the max bounds so there is no awkward empty strip.
        let availCanvasW = max(1.0, maxW - canvasPadding * 2)
        let availCanvasH = max(1.0, maxH - chromeTopHeight - canvasPadding * 2)
        if desiredCanvasW > maxW || desiredCanvasH + chromeTopHeight > maxH {
            if availCanvasW / availCanvasH > aspect {
                let fittedH = availCanvasH
                let fittedW = fittedH * aspect
                windowW = min(maxW, max(minWindowSize.width, ceil(fittedW + canvasPadding * 2)))
                windowH = maxH
            } else {
                let fittedW = availCanvasW
                let fittedH = fittedW / aspect
                windowW = maxW
                windowH = min(maxH, max(minWindowSize.height, ceil(fittedH + chromeTopHeight + canvasPadding * 2)))
            }
        }

        let centerX = anchorFrame?.midX ?? visibleScreenFrame.midX
        let centerY = anchorFrame?.midY ?? visibleScreenFrame.midY

        let rawX = round(centerX - windowW / 2.0)
        let rawY = round(centerY - windowH / 2.0)

        let clampedX = min(
            max(rawX, visibleScreenFrame.minX + 12),
            max(visibleScreenFrame.minX + 12, visibleScreenFrame.maxX - windowW - 12)
        )
        let clampedY = min(
            max(rawY, visibleScreenFrame.minY + 12),
            max(visibleScreenFrame.minY + 12, visibleScreenFrame.maxY - windowH - 12)
        )

        return CGRect(x: clampedX, y: clampedY, width: windowW, height: windowH)
    }

    /// Clamps any zoom scale to the supported `[minScale, maxScale]` range.
    public static func clampScale(_ scale: CGFloat) -> CGFloat {
        min(maxScale, max(minScale, scale))
    }

    /// Computes the scale factor so an image of `imageSize` fits within `viewportSize`.
    /// Small images default to `1.0` (never upscaled blurrily on initial fit).
    public static func fitScale(imageSize: CGSize, viewportSize: CGSize) -> CGFloat {
        guard imageSize.width > 0, imageSize.height > 0,
              viewportSize.width > 0, viewportSize.height > 0 else {
            return 1.0
        }
        let scaleX = viewportSize.width / imageSize.width
        let scaleY = viewportSize.height / imageSize.height
        return clampScale(min(1.0, min(scaleX, scaleY)))
    }

    /// Steps zoom in or out smoothly using `zoomStepFactor`.
    public static func steppedScale(from current: CGFloat, zoomIn: Bool) -> CGFloat {
        let next = zoomIn ? (current * zoomStepFactor) : (current / zoomStepFactor)
        return clampScale(next)
    }

    /// Clamps pan translation so the zoomed image cannot be dragged completely off-screen.
    /// When the scaled image fits within the viewport on an axis, offset snaps to `0`.
    public static func clampPanOffset(
        _ proposed: CGSize,
        scaledImageSize: CGSize,
        viewportSize: CGSize
    ) -> CGSize {
        let maxOffsetX = max(0, (scaledImageSize.width - viewportSize.width) / 2.0)
        let maxOffsetY = max(0, (scaledImageSize.height - viewportSize.height) / 2.0)
        let clampedX = min(maxOffsetX, max(-maxOffsetX, proposed.width))
        let clampedY = min(maxOffsetY, max(-maxOffsetY, proposed.height))
        return CGSize(width: clampedX, height: clampedY)
    }
}
