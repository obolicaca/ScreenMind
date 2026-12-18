import CoreGraphics
import Foundation

public enum FloatingTooltipEdge: String, Equatable, Sendable {
    case top
    case bottom
}

public enum FloatingTooltipAlignment: String, Equatable, Sendable {
    case center
    case trailing
}

public struct FloatingTooltipPlacement: Equatable, Sendable {
    public let frame: CGRect
    public let resolvedEdge: FloatingTooltipEdge

    public init(frame: CGRect, resolvedEdge: FloatingTooltipEdge) {
        self.frame = frame
        self.resolvedEdge = resolvedEdge
    }
}

/// Pure global-screen coordinate placement math for ScreenMind's dark floating tooltips.
/// Uses macOS AppKit bottom-left screen coordinates (`minY` = bottom, `maxY` = top).
public enum FloatingTooltipLayoutMath {
    public static let gap: CGFloat = 6
    public static let screenMargin: CGFloat = 8

    public static func placement(
        anchorScreenRect: CGRect,
        tooltipSize: CGSize,
        preferredEdge: FloatingTooltipEdge,
        alignment: FloatingTooltipAlignment = .center,
        visibleScreenFrame: CGRect
    ) -> FloatingTooltipPlacement {
        let minX = visibleScreenFrame.minX + screenMargin
        let maxX = max(minX, visibleScreenFrame.maxX - screenMargin - tooltipSize.width)
        let idealX: CGFloat = {
            switch alignment {
            case .center:
                return anchorScreenRect.midX - tooltipSize.width / 2.0
            case .trailing:
                return anchorScreenRect.maxX - tooltipSize.width
            }
        }()
        let originX = min(max(idealX, minX), maxX).rounded()

        let minY = visibleScreenFrame.minY + screenMargin
        let maxY = max(minY, visibleScreenFrame.maxY - screenMargin - tooltipSize.height)

        let topCandidateY = anchorScreenRect.maxY + gap
        let bottomCandidateY = anchorScreenRect.minY - gap - tooltipSize.height

        let resolvedEdge: FloatingTooltipEdge
        let rawY: CGFloat

        switch preferredEdge {
        case .bottom:
            if bottomCandidateY >= minY {
                resolvedEdge = .bottom
                rawY = bottomCandidateY
            } else {
                resolvedEdge = .top
                rawY = topCandidateY
            }
        case .top:
            if topCandidateY + tooltipSize.height <= visibleScreenFrame.maxY - screenMargin {
                resolvedEdge = .top
                rawY = topCandidateY
            } else {
                resolvedEdge = .bottom
                rawY = bottomCandidateY
            }
        }

        let originY = min(max(rawY, minY), maxY).rounded()
        let frame = CGRect(x: originX, y: originY, width: tooltipSize.width, height: tooltipSize.height)
        return FloatingTooltipPlacement(frame: frame, resolvedEdge: resolvedEdge)
    }

    /// Returns `true` when the pointer is still over (or within `tolerance` pt of) `anchorScreenRect`.
    /// Prevents orphaned tooltips floating in mid-air after a window collapses, resizes, or slides away.
    public static func isPointerInsideAnchor(
        pointerPoint: CGPoint,
        anchorScreenRect: CGRect,
        tolerance: CGFloat = 4
    ) -> Bool {
        guard !anchorScreenRect.isNull,
              anchorScreenRect.width > 0,
              anchorScreenRect.height > 0 else {
            return false
        }
        return anchorScreenRect.insetBy(dx: -tolerance, dy: -tolerance).contains(pointerPoint)
    }
}
