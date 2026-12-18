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

    public static let collapsedLeftMinWidth: CGFloat = 460
    public static let expandedMinWidth: CGFloat = 920
    public static let screenEdgeMargin: CGFloat = 12

    /// Computes the exact target window frame when collapsing or re-expanding the right pane of the split workbench,
    /// keeping the left pane anchored with zero horizontal jump and clamping safely inside `visibleScreenFrame`.
    public static func frameForRightPaneToggle(
        currentFrame: CGRect,
        expanding: Bool,
        splitRatio: Double,
        savedExpandedWidth: CGFloat,
        visibleScreenFrame: CGRect
    ) -> CGRect {
        let targetWidth: CGFloat
        if expanding {
            let maxAllowed = max(expandedMinWidth, visibleScreenFrame.width - screenEdgeMargin * 2)
            targetWidth = min(max(expandedMinWidth, savedExpandedWidth), maxAllowed)
        } else {
            let leftWidth = leftPaneWidth(totalWidth: currentFrame.width, ratio: splitRatio)
            let maxAllowed = max(collapsedLeftMinWidth, visibleScreenFrame.width - screenEdgeMargin * 2)
            targetWidth = min(max(collapsedLeftMinWidth, leftWidth), maxAllowed)
        }

        let minX = visibleScreenFrame.minX + screenEdgeMargin
        let maxX = max(minX, visibleScreenFrame.maxX - screenEdgeMargin - targetWidth)
        let clampedX = min(max(currentFrame.origin.x, minX), maxX).rounded()

        return CGRect(
            x: clampedX,
            y: currentFrame.origin.y.rounded(),
            width: targetWidth.rounded(),
            height: currentFrame.height.rounded()
        )
    }

    /// Normalizes legacy persisted translation source language strings into canonical dropdown tags.
    public static func normalizedTranslationSource(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let canonical = ["自动检测", "简体中文", "English", "日本語", "한국어", "繁體中文"]
        if canonical.contains(trimmed) {
            return trimmed
        }
        let lower = trimmed.lowercased()
        if trimmed.isEmpty || trimmed.contains("自动") || lower.contains("auto") || lower.contains("detect") {
            return "自动检测"
        }
        return normalizedTranslationTarget(trimmed)
    }

    /// Normalizes legacy persisted translation target strings into canonical dropdown tags.
    public static func normalizedTranslationTarget(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let canonical = ["简体中文", "English", "日本語", "한국어", "繁體中文"]
        if canonical.contains(trimmed) {
            return trimmed
        }
        let lower = trimmed.lowercased()
        if trimmed.contains("自动") || lower.contains("auto") {
            return "简体中文"
        }
        if trimmed.contains("繁") || lower.contains("traditional") {
            return "繁體中文"
        }
        if trimmed.contains("日") || lower.contains("japanese") {
            return "日本語"
        }
        if trimmed.contains("韩") || trimmed.contains("韓") || lower.contains("korean") {
            return "한국어"
        }
        if trimmed.contains("英") || lower.contains("english") {
            return "English"
        }
        return "简体中文"
    }

    /// Returns a localized display name for canonical translation language tags
    /// (`"自动检测"`, `"简体中文"`, `"繁體中文"`, `"English"`, `"日本語"`, `"한국어"`).
    public static func localizedTranslationLanguageName(
        _ canonical: String,
        language: AppLanguage,
        compact: Bool = false
    ) -> String {
        switch canonical {
        case "自动检测":
            return compact
                ? L10n.text("自动检测", "Auto", language: language)
                : L10n.text("自动检测", "Auto-detect", language: language)
        case "简体中文":
            return compact
                ? L10n.text("简体中文", "Chinese", language: language)
                : L10n.text("简体中文", "Simplified Chinese", language: language)
        case "繁體中文":
            return compact
                ? L10n.text("繁體中文", "Trad. ZH", language: language)
                : L10n.text("繁體中文", "Traditional Chinese", language: language)
        case "English":
            return "English"
        case "日本語":
            return L10n.text("日本語", "Japanese", language: language)
        case "한국어":
            return L10n.text("한국어", "Korean", language: language)
        default:
            return canonical
        }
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
