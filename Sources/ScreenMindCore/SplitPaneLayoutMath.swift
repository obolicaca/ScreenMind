import CoreGraphics
import Foundation

/// Pure layout math shared by 1:1 equal-split workbenches (OCR/AI split in Sub-PRD 03
/// and Recording Playback/Export split in Sub-PRD 05), ensuring pixel-locked alignment
/// between the titlebar segmented control's center seam and the draggable vertical split divider.
public enum SplitPaneLayoutMath: Sendable {
    public static let minRatio: Double = 0.32
    public static let maxRatio: Double = 0.68
    public static let defaultRatio: Double = 0.50
    public static let dividerWidth: CGFloat = 5.0

    public static func clampedRatio(_ ratio: Double, totalWidth: CGFloat, minPaneWidth: CGFloat = 340) -> Double {
        let hardClamped = min(max(ratio, minRatio), maxRatio)
        let usable = max(1, totalWidth - dividerWidth)
        let dynamicMin = Double(min(minPaneWidth / usable, 0.48))
        let dynamicMax = 1.0 - dynamicMin
        return min(max(hardClamped, max(minRatio, dynamicMin)), min(maxRatio, dynamicMax))
    }

    public static func leftPaneWidth(totalWidth: CGFloat, ratio: Double) -> CGFloat {
        let clamped = clampedRatio(ratio, totalWidth: totalWidth)
        let usable = max(0, totalWidth - dividerWidth)
        return (usable * CGFloat(clamped)).rounded()
    }

    /// Exact X coordinate of the vertical split divider's center seam.
    public static func dividerCenterX(totalWidth: CGFloat, ratio: Double) -> CGFloat {
        leftPaneWidth(totalWidth: totalWidth, ratio: ratio) + dividerWidth / 2.0
    }

    /// Clamps the segmented control's center X so its seam stays locked to `dividerCenterX`
    /// while never colliding with the left titlebar chrome or right action buttons.
    public static func segmentedCenterX(
        totalWidth: CGFloat,
        ratio: Double,
        segmentedWidth: CGFloat,
        leftReservedWidth: CGFloat = 170,
        rightReservedWidth: CGFloat = 110
    ) -> CGFloat {
        let target = dividerCenterX(totalWidth: totalWidth, ratio: ratio)
        let half = segmentedWidth / 2.0
        let minCenter = leftReservedWidth + half
        let maxCenter = max(minCenter, totalWidth - rightReservedWidth - half)
        return min(max(target, minCenter), maxCenter)
    }

    /// Finds all case-insensitive substring match ranges in UTF-16 coordinates (for `NSTextView` highlighting).
    public static func findMatchNSRanges(in text: String, query: String) -> [NSRange] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !text.isEmpty else { return [] }
        let nsText = text as NSString
        var ranges: [NSRange] = []
        var searchStart = 0
        let length = nsText.length
        while searchStart < length {
            let searchRange = NSRange(location: searchStart, length: length - searchStart)
            let found = nsText.range(of: trimmed, options: [.caseInsensitive], range: searchRange)
            if found.location == NSNotFound || found.length == 0 {
                break
            }
            ranges.append(found)
            searchStart = found.location + found.length
        }
        return ranges
    }
}
