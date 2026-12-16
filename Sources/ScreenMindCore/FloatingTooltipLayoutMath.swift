import CoreGraphics
import Foundation

public enum FloatingTooltipEdge: String, Equatable, Sendable {
    case top
    case bottom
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
        visibleScreenFrame: CGRect
    ) -> FloatingTooltipPlacement {
        let minX = visibleScreenFrame.minX + screenMargin
        let maxX = max(minX, visibleScreenFrame.maxX - screenMargin - tooltipSize.width)
        let idealX = anchorScreenRect.midX - tooltipSize.width / 2.0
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
}

public enum AnnotationToolbarMode: String, Equatable, Sendable {
    case selectionOverlay
    case pinInlineEdit
}

public enum AnnotationToolbarActionID: String, CaseIterable, Equatable, Sendable {
    case pin
    case scrollCapture
    case startRecording
    case ocr
    case askAI
    case cancel
    case save
    case copyOnly
    case complete
}

/// Shared contract enforcing exact toolbar parity between screenshot selection and Pin `Space` inline editing,
/// as well as zero window/card drop shadow policy (`Bug 1` & `Bug 2`).
public enum AnnotationToolbarContract {
    public static let usesWindowShadow: Bool = false
    public static let usesCardDropShadow: Bool = false

    public static func actionIDs(for mode: AnnotationToolbarMode) -> [AnnotationToolbarActionID] {
        switch mode {
        case .selectionOverlay, .pinInlineEdit:
            return [.pin, .scrollCapture, .startRecording, .ocr, .askAI, .cancel, .save, .copyOnly, .complete]
        }
    }
}

/// Pure container sizing spec preventing `NSTextView` from collapsing to zero width in horizontal-scroll monospace mode.
public struct OCRTextContainerSpec: Equatable, Sendable {
    public static let unboundedExtent: CGFloat = 10_000_000
    public static let fallbackMinimumWidth: CGFloat = 220
    public static let fallbackMinimumHeight: CGFloat = 120

    public let containerSize: CGSize
    public let widthTracksTextView: Bool
    public let horizontallyResizable: Bool
    public let minimumTextViewSize: CGSize

    public static func compute(viewportSize: CGSize, isMonospace: Bool) -> OCRTextContainerSpec {
        let minWidth = max(fallbackMinimumWidth, viewportSize.width)
        let minHeight = max(fallbackMinimumHeight, viewportSize.height)
        let minimumSize = CGSize(width: minWidth, height: minHeight)

        if isMonospace {
            return OCRTextContainerSpec(
                containerSize: CGSize(width: unboundedExtent, height: unboundedExtent),
                widthTracksTextView: false,
                horizontallyResizable: true,
                minimumTextViewSize: minimumSize
            )
        } else {
            return OCRTextContainerSpec(
                containerSize: CGSize(width: minWidth, height: unboundedExtent),
                widthTracksTextView: true,
                horizontallyResizable: false,
                minimumTextViewSize: minimumSize
            )
        }
    }
}
