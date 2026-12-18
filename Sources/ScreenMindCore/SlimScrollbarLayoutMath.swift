import CoreGraphics
import Foundation

/// Pure coordinate-mapping math for `SlimThemedScroller` thumb capsules.
///
/// `NSScroller.rect(for: .knob)` is always expressed in `NSScroller`'s flipped
/// (top-down) view coordinate system where `y = 0` is the top of the track and
/// `y = bounds.height` is the bottom. The backing `CALayer` of a scroller may
/// inherit top-down geometry from an ancestor layer (for example SwiftUI's
/// `NSHostingView`), so callers must pass `hostLayer.contentsAreFlipped()`
/// rather than `hostLayer.isGeometryFlipped`.
public enum SlimScrollbarLayoutMath {
    public static let minimumThumbLength: CGFloat = 26.0

    public static func verticalThumbFrame(
        bounds: CGRect,
        rawKnob: CGRect,
        thickness: CGFloat,
        edgeMargin: CGFloat,
        endInset: CGFloat,
        isLayerTopDown: Bool
    ) -> CGRect? {
        let maxAvail = max(0, bounds.height - endInset * 2)
        let height = min(maxAvail, max(minimumThumbLength, rawKnob.height - endInset * 2))
        guard height > 2.0 else { return nil }

        let clampedTopY = min(
            max(rawKnob.minY + endInset, endInset),
            max(endInset, bounds.height - height - endInset)
        )
        let finalY = isLayerTopDown
            ? clampedTopY
            : (bounds.height - clampedTopY - height)
        let x = max(0, bounds.maxX - edgeMargin - thickness)
        return CGRect(x: x, y: finalY, width: thickness, height: height)
    }

    public static func horizontalThumbFrame(
        bounds: CGRect,
        rawKnob: CGRect,
        thickness: CGFloat,
        edgeMargin: CGFloat,
        endInset: CGFloat,
        isLayerTopDown: Bool
    ) -> CGRect? {
        let maxAvail = max(0, bounds.width - endInset * 2)
        let width = min(maxAvail, max(minimumThumbLength, rawKnob.width - endInset * 2))
        guard width > 2.0 else { return nil }

        let clampedX = min(
            max(rawKnob.minX + endInset, endInset),
            max(endInset, bounds.width - width - endInset)
        )
        let bottomAlignedTopDownY = max(0, bounds.maxY - edgeMargin - thickness)
        let finalY = isLayerTopDown ? bottomAlignedTopDownY : edgeMargin
        return CGRect(x: clampedX, y: finalY, width: width, height: thickness)
    }
}
