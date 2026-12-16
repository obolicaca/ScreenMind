import CoreGraphics
import Foundation
import ScreenMindStorage

/// Pure window geometry math for the Super Clipboard `480pt` collapsed <-> `960pt` strict 1:1 split panel (`FR-01.1`).
/// Guarantees zero horizontal jump on the left list when toggling and clamps safely inside the display's visible frame.
public enum SuperClipboardLayoutMath {
    public static let collapsedWidth: CGFloat = 480
    public static let expandedWidth: CGFloat = 960
    public static let defaultHeight: CGFloat = 600
    public static let minHeight: CGFloat = 460
    public static let edgeMargin: CGFloat = 12

    public static func initialFrame(
        expanded: Bool,
        visibleScreenFrame: CGRect,
        preferredHeight: CGFloat = defaultHeight
    ) -> CGRect {
        let width = expanded ? expandedWidth : collapsedWidth
        let height = min(
            max(minHeight, preferredHeight),
            max(minHeight, visibleScreenFrame.height - edgeMargin * 2)
        )
        let originX = (visibleScreenFrame.midX - width / 2.0).rounded()
        let originY = (visibleScreenFrame.midY - height / 2.0).rounded()
        return clamp(
            CGRect(x: originX, y: originY, width: width, height: height),
            to: visibleScreenFrame
        )
    }

    public static func frameForToggle(
        currentFrame: CGRect,
        expand: Bool,
        visibleScreenFrame: CGRect
    ) -> CGRect {
        let targetWidth = expand ? expandedWidth : collapsedWidth
        let candidate = CGRect(
            x: currentFrame.origin.x,
            y: currentFrame.origin.y,
            width: targetWidth,
            height: currentFrame.height
        )
        return clamp(candidate, to: visibleScreenFrame)
    }

    public static func clamp(_ frame: CGRect, to visibleScreenFrame: CGRect) -> CGRect {
        let maxW = max(collapsedWidth, visibleScreenFrame.width - edgeMargin * 2)
        let width = min(frame.width, maxW)
        let maxH = max(minHeight, visibleScreenFrame.height - edgeMargin * 2)
        let height = min(max(minHeight, frame.height), maxH)

        let minX = visibleScreenFrame.minX + edgeMargin
        let maxX = max(minX, visibleScreenFrame.maxX - edgeMargin - width)
        let minY = visibleScreenFrame.minY + edgeMargin
        let maxY = max(minY, visibleScreenFrame.maxY - edgeMargin - height)

        let clampedX = min(max(frame.origin.x, minX), maxX)
        let clampedY = min(max(frame.origin.y, minY), maxY)
        return CGRect(x: clampedX.rounded(), y: clampedY.rounded(), width: width, height: height)
    }
}

public struct MergedClipboardAIContext: Equatable, Sendable {
    public let combinedText: String
    public let primaryImageRecord: ClipboardRecord?
    public let itemCount: Int

    public init(combinedText: String, primaryImageRecord: ClipboardRecord?, itemCount: Int) {
        self.combinedText = combinedText
        self.primaryImageRecord = primaryImageRecord
        self.itemCount = itemCount
    }
}

/// Formats 1 or N selected clipboard records into clean, numbered multimodal context for Dual-Pane AI Q&A (`FR-02.10`).
public enum ClipboardAIContextBuilder {
    public static func build(from records: [ClipboardRecord]) -> MergedClipboardAIContext {
        guard !records.isEmpty else {
            return MergedClipboardAIContext(combinedText: "", primaryImageRecord: nil, itemCount: 0)
        }

        let primaryImage = records.first(where: { $0.contentType == ClipboardContentType.image.rawValue })

        if records.count == 1, let single = records.first {
            let body = bestReadableText(for: single)
            return MergedClipboardAIContext(
                combinedText: body,
                primaryImageRecord: primaryImage,
                itemCount: 1
            )
        }

        var sections: [String] = []
        for (idx, record) in records.enumerated() {
            let typeTag = displayTypeLabel(for: record.contentType)
            let appName = record.sourceAppName.isEmpty ? "系统" : record.sourceAppName
            let body = bestReadableText(for: record)
            let header = "[\(idx + 1)] 来源：\(appName) · \(typeTag)" + (record.metaSummary.isEmpty ? "" : "（\(record.metaSummary)）")
            if body.isEmpty {
                sections.append("\(header)\n（无文本内容，已附带原始图像）")
            } else {
                sections.append("\(header)\n\(body)")
            }
        }

        return MergedClipboardAIContext(
            combinedText: sections.joined(separator: "\n\n---\n\n"),
            primaryImageRecord: primaryImage,
            itemCount: records.count
        )
    }

    private static func bestReadableText(for record: ClipboardRecord) -> String {
        if let text = record.textContent?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            return text
        }
        if let ocr = record.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !ocr.isEmpty {
            return ocr
        }
        return ""
    }

    private static func displayTypeLabel(for contentType: String) -> String {
        switch contentType {
        case ClipboardContentType.image.rawValue: "图片截图"
        case ClipboardContentType.code.rawValue: "代码片段"
        case ClipboardContentType.link.rawValue: "网页链接"
        case ClipboardContentType.file.rawValue: "文件路径"
        case ClipboardContentType.rtf.rawValue: "富文本"
        default: "文本"
        }
    }
}
