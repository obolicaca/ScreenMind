import CoreGraphics
import Foundation

/// Global visual tokens for all floating popovers and dropdown menus across ScreenMind.
/// Replaces macOS system `NSPopover`'s oversized 14–16pt rounded shells with a crisp, restrained 8pt system.
public enum CompactPopoverTokens {
    public static let cornerRadius: CGFloat = 10.0
    public static let itemCornerRadius: CGFloat = 6.5
    public static let anchorGap: CGFloat = 6.0
    public static let screenMargin: CGFloat = 10.0
}

public enum CompactPopoverEdge: Equatable, Sendable {
    case top
    case bottom
    case leading
    case trailing
}

/// Pure screen-space placement math for `CompactPopover` panels (AppKit coordinates: y grows upward).
/// Handles automatic edge flipping when space on the preferred edge is insufficient,
/// and clamps cleanly within `visibleScreenFrame` across single and multi-display setups.
public enum CompactPopoverLayoutMath {
    public static func frame(
        anchorScreenRect: CGRect,
        contentSize: CGSize,
        preferredEdge: CompactPopoverEdge,
        visibleScreenFrame: CGRect,
        gap: CGFloat = CompactPopoverTokens.anchorGap,
        screenMargin: CGFloat = CompactPopoverTokens.screenMargin
    ) -> CGRect {
        let w = max(1, ceil(contentSize.width))
        let h = max(1, ceil(contentSize.height))

        let minXBound = visibleScreenFrame.minX + screenMargin
        let maxXBound = max(minXBound, visibleScreenFrame.maxX - screenMargin - w)
        let minYBound = visibleScreenFrame.minY + screenMargin
        let maxYBound = max(minYBound, visibleScreenFrame.maxY - screenMargin - h)

        let resolvedEdge = resolveEdge(
            preferred: preferredEdge,
            anchor: anchorScreenRect,
            contentSize: CGSize(width: w, height: h),
            visibleScreenFrame: visibleScreenFrame,
            gap: gap,
            screenMargin: screenMargin
        )

        var x: CGFloat
        var y: CGFloat

        switch resolvedEdge {
        case .bottom:
            x = anchorScreenRect.midX - w / 2.0
            y = anchorScreenRect.minY - gap - h
        case .top:
            x = anchorScreenRect.midX - w / 2.0
            y = anchorScreenRect.maxY + gap
        case .leading:
            x = anchorScreenRect.minX - gap - w
            y = anchorScreenRect.midY - h / 2.0
        case .trailing:
            x = anchorScreenRect.maxX + gap
            y = anchorScreenRect.midY - h / 2.0
        }

        x = min(max(x, minXBound), maxXBound)
        y = min(max(y, minYBound), maxYBound)

        return CGRect(x: round(x), y: round(y), width: w, height: h)
    }

    private static func resolveEdge(
        preferred: CompactPopoverEdge,
        anchor: CGRect,
        contentSize: CGSize,
        visibleScreenFrame: CGRect,
        gap: CGFloat,
        screenMargin: CGFloat
    ) -> CompactPopoverEdge {
        let spaceBelow = anchor.minY - (visibleScreenFrame.minY + screenMargin) - gap
        let spaceAbove = (visibleScreenFrame.maxY - screenMargin) - anchor.maxY - gap
        let spaceLeft = anchor.minX - (visibleScreenFrame.minX + screenMargin) - gap
        let spaceRight = (visibleScreenFrame.maxX - screenMargin) - anchor.maxX - gap

        switch preferred {
        case .bottom:
            if spaceBelow >= contentSize.height { return .bottom }
            return spaceAbove > spaceBelow ? .top : .bottom
        case .top:
            if spaceAbove >= contentSize.height { return .top }
            return spaceBelow > spaceAbove ? .bottom : .top
        case .leading:
            if spaceLeft >= contentSize.width { return .leading }
            return spaceRight > spaceLeft ? .trailing : .leading
        case .trailing:
            if spaceRight >= contentSize.width { return .trailing }
            return spaceLeft > spaceRight ? .leading : .trailing
        }
    }
}
