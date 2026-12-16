import AppKit
import ScreenMindCore
import SwiftUI

/// AppKit-backed editable text view for the Left OCR Workbench supporting:
/// - exact text selection tracking (powers multi-engine selection search),
/// - live `⌘F` find-in-page highlights and active match scrolling,
/// - clean monospace code mode with horizontal scrolling and non-zero container sizing (`Bonus Bug 4`).
struct OCRPlainTextEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var selectedText: String
    var fontSize: CGFloat
    var isMonospace: Bool
    var palette: ThemePalette
    var findQuery: String
    var activeMatchIndex: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> AutoSizingOCRScrollView {
        let scrollView = AutoSizingOCRScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = isMonospace
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let initialSpec = OCRTextContainerSpec.compute(viewportSize: scrollView.contentSize, isMonospace: isMonospace)
        let textView = NSTextView(frame: NSRect(origin: .zero, size: initialSpec.minimumTextViewSize))
        textView.delegate = context.coordinator
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindPanel = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 14, height: 14)
        textView.isVerticallyResizable = true
        textView.maxSize = NSSize(
            width: OCRTextContainerSpec.unboundedExtent,
            height: OCRTextContainerSpec.unboundedExtent
        )

        scrollView.documentView = textView
        scrollView.isMonospaceMode = isMonospace
        scrollView.syncTextContainerLayout()

        applyStyling(to: textView)
        textView.string = text
        applyStyling(to: textView)
        applyFindHighlights(to: textView)
        if let container = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: container)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: AutoSizingOCRScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else { return }

        scrollView.isMonospaceMode = isMonospace
        scrollView.hasHorizontalScroller = isMonospace
        scrollView.syncTextContainerLayout()

        if textView.string != text {
            let previousSelection = textView.selectedRange()
            textView.string = text
            let maxLoc = (text as NSString).length
            let safeLoc = min(previousSelection.location, maxLoc)
            let safeLen = min(previousSelection.length, max(0, maxLoc - safeLoc))
            textView.setSelectedRange(NSRange(location: safeLoc, length: safeLen))
        }

        applyStyling(to: textView)
        applyFindHighlights(to: textView)
        if let container = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: container)
        }
    }

    private func applyStyling(to textView: NSTextView) {
        let font: NSFont = isMonospace
            ? .monospacedSystemFont(ofSize: max(11.5, fontSize - 0.8), weight: .regular)
            : .systemFont(ofSize: fontSize, weight: .regular)
        let color = NSColor(Color(hex: palette.textPrimaryHex))

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = isMonospace ? 3.5 : 5.0

        textView.font = font
        textView.textColor = color
        textView.insertionPointColor = NSColor(Color(hex: palette.accentPrimaryHex))
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]

        if let storage = textView.textStorage, storage.length > 0 {
            let fullRange = NSRange(location: 0, length: storage.length)
            storage.addAttributes(
                [
                    .font: font,
                    .foregroundColor: color,
                    .paragraphStyle: paragraph
                ],
                range: fullRange
            )
        }
    }

    private func applyFindHighlights(to textView: NSTextView) {
        guard let layoutManager = textView.layoutManager,
              let storage = textView.textStorage else { return }
        let fullRange = NSRange(location: 0, length: storage.length)
        layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: fullRange)

        let ranges = SplitPaneLayoutMath.findMatchNSRanges(in: textView.string, query: findQuery)
        guard !ranges.isEmpty else { return }

        let passiveHighlight = NSColor(Color(hex: palette.highlightMatchHex)).withAlphaComponent(0.36)
        let activeHighlight = NSColor(Color(hex: palette.highlightActiveMatchHex)).withAlphaComponent(0.56)
        let clampedActive = min(max(0, activeMatchIndex), ranges.count - 1)

        for (index, range) in ranges.enumerated() {
            layoutManager.addTemporaryAttribute(
                .backgroundColor,
                value: index == clampedActive ? activeHighlight : passiveHighlight,
                forCharacterRange: range
            )
        }

        if clampedActive < ranges.count {
            textView.scrollRangeToVisible(ranges[clampedActive])
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: OCRPlainTextEditor

        init(_ parent: OCRPlainTextEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            if parent.text != textView.string {
                parent.text = textView.string
            }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            let range = textView.selectedRange()
            let nsString = textView.string as NSString
            if range.length > 0, range.location + range.length <= nsString.length {
                let slice = nsString.substring(with: range)
                if parent.selectedText != slice {
                    parent.selectedText = slice
                }
            } else if !parent.selectedText.isEmpty {
                parent.selectedText = ""
            }
        }
    }
}

/// Custom `NSScrollView` ensuring the hosted `NSTextView` and its `NSTextContainer`
/// stay non-zero sized across SwiftUI's initial zero-bounds pass and plain/monospace mode switches.
final class AutoSizingOCRScrollView: NSScrollView {
    var isMonospaceMode: Bool = false

    override func layout() {
        super.layout()
        syncTextContainerLayout()
    }

    func syncTextContainerLayout() {
        guard let textView = documentView as? NSTextView else { return }
        let spec = OCRTextContainerSpec.compute(viewportSize: contentSize, isMonospace: isMonospaceMode)
        textView.minSize = spec.minimumTextViewSize
        textView.maxSize = NSSize(
            width: OCRTextContainerSpec.unboundedExtent,
            height: OCRTextContainerSpec.unboundedExtent
        )
        textView.isHorizontallyResizable = spec.horizontallyResizable
        textView.autoresizingMask = spec.horizontallyResizable ? [] : [.width]
        textView.textContainer?.widthTracksTextView = spec.widthTracksTextView
        textView.textContainer?.containerSize = spec.containerSize

        if textView.frame.width < spec.minimumTextViewSize.width || textView.frame.height < spec.minimumTextViewSize.height {
            let nextWidth = max(textView.frame.width, spec.minimumTextViewSize.width)
            let nextHeight = max(textView.frame.height, spec.minimumTextViewSize.height)
            textView.setFrameSize(NSSize(width: nextWidth, height: nextHeight))
        } else if !spec.horizontallyResizable && abs(textView.frame.width - spec.minimumTextViewSize.width) > 1 {
            textView.setFrameSize(NSSize(width: spec.minimumTextViewSize.width, height: max(textView.frame.height, spec.minimumTextViewSize.height)))
        }
    }
}
