import AppKit
import ScreenMindCore
import SwiftUI

/// AppKit-backed editable text view for the Left OCR Workbench supporting:
/// - exact text selection tracking (powers multi-engine selection search),
/// - live `⌘F` find-in-page highlights and active match scrolling,
/// - clean monospace code mode with horizontal scrolling and non-zero container sizing,
/// - 100% localized Chinese/English right-click context menu synced to `AppLanguage` (Image 5).
struct OCRPlainTextEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var selectedText: String
    var fontSize: CGFloat
    var isMonospace: Bool
    var palette: ThemePalette
    var language: AppLanguage
    var findQuery: String
    var activeMatchIndex: Int
    var onMergeLineBreaks: () -> Void = {}
    var onCleanWhitespace: () -> Void = {}
    var onSpeakText: () -> Void = {}
    var onSendToTranslation: () -> Void = {}
    var onSendToAI: () -> Void = {}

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
        SlimScrollbarStyler.apply(to: scrollView, palette: palette, useReadingSurfacePolarity: true)

        let initialSpec = OCRTextContainerSpec.compute(viewportSize: scrollView.contentSize, isMonospace: isMonospace)
        let textView = LocalizedOCRTextView(frame: NSRect(origin: .zero, size: initialSpec.minimumTextViewSize))
        textView.delegate = context.coordinator
        textView.actionCoordinator = context.coordinator
        textView.appLanguage = language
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
        guard let textView = scrollView.documentView as? LocalizedOCRTextView else { return }

        textView.appLanguage = language
        textView.actionCoordinator = context.coordinator
        scrollView.isMonospaceMode = isMonospace
        scrollView.hasHorizontalScroller = isMonospace
        SlimScrollbarStyler.apply(to: scrollView, palette: palette, useReadingSurfacePolarity: true)
        scrollView.syncTextContainerLayout()

        // IME safety: never overwrite string or mutate textStorage while an input method is composing marked text.
        guard !textView.hasMarkedText() else { return }

        var textReplaced = false
        if textView.string != text {
            let previousSelection = textView.selectedRange()
            textView.string = text
            let maxLoc = (text as NSString).length
            let safeLoc = min(previousSelection.location, maxLoc)
            let safeLen = min(previousSelection.length, max(0, maxLoc - safeLoc))
            textView.setSelectedRange(NSRange(location: safeLoc, length: safeLen))
            textReplaced = true
        }

        let styleChanged =
            context.coordinator.lastFontSize != fontSize ||
            context.coordinator.lastIsMonospace != isMonospace ||
            context.coordinator.lastReadTextPrimaryHex != palette.readTextPrimaryHex ||
            context.coordinator.lastIsReadSurfaceDark != palette.isReadSurfaceDark ||
            context.coordinator.lastAccentPrimaryHex != palette.accentPrimaryHex

        if textReplaced || styleChanged {
            applyStyling(to: textView)
            context.coordinator.lastFontSize = fontSize
            context.coordinator.lastIsMonospace = isMonospace
            context.coordinator.lastReadTextPrimaryHex = palette.readTextPrimaryHex
            context.coordinator.lastIsReadSurfaceDark = palette.isReadSurfaceDark
            context.coordinator.lastAccentPrimaryHex = palette.accentPrimaryHex
        }

        let findChanged =
            textReplaced ||
            context.coordinator.lastFindQuery != findQuery ||
            context.coordinator.lastActiveMatchIndex != activeMatchIndex ||
            context.coordinator.lastHighlightHex != palette.highlightMatchHex

        if findChanged {
            applyFindHighlights(to: textView)
            context.coordinator.lastFindQuery = findQuery
            context.coordinator.lastActiveMatchIndex = activeMatchIndex
            context.coordinator.lastHighlightHex = palette.highlightMatchHex
        }

        if (textReplaced || styleChanged), let container = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: container)
        }
    }

    private func applyStyling(to textView: NSTextView) {
        let font: NSFont = isMonospace
            ? .monospacedSystemFont(ofSize: max(11.5, fontSize - 0.8), weight: .regular)
            : .systemFont(ofSize: fontSize, weight: .regular)
        let color = NSColor(hex: palette.readTextPrimaryHex)

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = isMonospace ? 3.5 : 5.0

        textView.font = font
        textView.textColor = color
        textView.insertionPointColor = NSColor(hex: palette.isReadSurfaceDark ? palette.accentPrimaryHex : palette.readTextPrimaryHex)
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

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: OCRPlainTextEditor
        var lastFontSize: CGFloat
        var lastIsMonospace: Bool
        var lastReadTextPrimaryHex: UInt32
        var lastIsReadSurfaceDark: Bool
        var lastAccentPrimaryHex: UInt32
        var lastFindQuery: String
        var lastActiveMatchIndex: Int
        var lastHighlightHex: UInt32

        init(_ parent: OCRPlainTextEditor) {
            self.parent = parent
            self.lastFontSize = parent.fontSize
            self.lastIsMonospace = parent.isMonospace
            self.lastReadTextPrimaryHex = parent.palette.readTextPrimaryHex
            self.lastIsReadSurfaceDark = parent.palette.isReadSurfaceDark
            self.lastAccentPrimaryHex = parent.palette.accentPrimaryHex
            self.lastFindQuery = parent.findQuery
            self.lastActiveMatchIndex = parent.activeMatchIndex
            self.lastHighlightHex = parent.palette.highlightMatchHex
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

        @objc func handleMergeLineBreaks() { parent.onMergeLineBreaks() }
        @objc func handleCleanWhitespace() { parent.onCleanWhitespace() }
        @objc func handleSpeakText() { parent.onSpeakText() }
        @objc func handleSendToTranslation() { parent.onSendToTranslation() }
        @objc func handleSendToAI() { parent.onSendToAI() }
    }
}

/// Custom `NSTextView` replacing macOS's verbose English default context menu with a crisp,
/// 100% localized Simplified Chinese / English menu synced live to `AppLanguage`.
@MainActor
private final class LocalizedOCRTextView: NSTextView {
    var appLanguage: AppLanguage = .zhHans
    weak var actionCoordinator: OCRPlainTextEditor.Coordinator?

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let lang = appLanguage
        let hasSelection = selectedRange().length > 0
        let hasText = !string.isEmpty
        let canPaste = NSPasteboard.general.string(forType: .string)?.isEmpty == false
        let canUndo = undoManager?.canUndo ?? false
        let canRedo = undoManager?.canRedo ?? false

        func addItem(
            zh: String,
            en: String,
            action: Selector,
            target: AnyObject?,
            key: String = "",
            enabled: Bool
        ) {
            let item = NSMenuItem(
                title: L10n.text(zh, en, language: lang),
                action: action,
                keyEquivalent: key
            )
            item.target = target
            item.isEnabled = enabled
            menu.addItem(item)
        }

        addItem(zh: "剪切", en: "Cut", action: #selector(NSText.cut(_:)), target: self, key: "x", enabled: hasSelection)
        addItem(zh: "复制", en: "Copy", action: #selector(NSText.copy(_:)), target: self, key: "c", enabled: hasSelection)
        addItem(zh: "复制全部文本", en: "Copy All Text", action: #selector(copyAllText(_:)), target: self, enabled: hasText)
        addItem(zh: "粘贴", en: "Paste", action: #selector(NSTextView.pasteAsPlainText(_:)), target: self, key: "v", enabled: canPaste)
        addItem(zh: "全选", en: "Select All", action: #selector(NSText.selectAll(_:)), target: self, key: "a", enabled: hasText)

        menu.addItem(.separator())

        addItem(zh: "撤销", en: "Undo", action: #selector(performUndo(_:)), target: self, key: "z", enabled: canUndo)
        addItem(zh: "重做", en: "Redo", action: #selector(performRedo(_:)), target: self, key: "Z", enabled: canRedo)

        menu.addItem(.separator())

        addItem(
            zh: "智能合并段落断行",
            en: "Merge Paragraph Line Breaks",
            action: #selector(OCRPlainTextEditor.Coordinator.handleMergeLineBreaks),
            target: actionCoordinator,
            enabled: hasText
        )
        addItem(
            zh: "清理多余空格",
            en: "Clean Extra Whitespace",
            action: #selector(OCRPlainTextEditor.Coordinator.handleCleanWhitespace),
            target: actionCoordinator,
            enabled: hasText
        )
        addItem(
            zh: "系统语音朗读",
            en: "Speak Text",
            action: #selector(OCRPlainTextEditor.Coordinator.handleSpeakText),
            target: actionCoordinator,
            enabled: hasText
        )

        menu.addItem(.separator())

        addItem(
            zh: "送去右侧翻译对照",
            en: "Send to Right Translation",
            action: #selector(OCRPlainTextEditor.Coordinator.handleSendToTranslation),
            target: actionCoordinator,
            enabled: hasText
        )
        addItem(
            zh: "送去右侧 AI 问答",
            en: "Send to Right AI Chat",
            action: #selector(OCRPlainTextEditor.Coordinator.handleSendToAI),
            target: actionCoordinator,
            enabled: hasText
        )

        return menu
    }

    @objc private func performUndo(_ sender: Any?) {
        undoManager?.undo()
    }

    @objc private func performRedo(_ sender: Any?) {
        undoManager?.redo()
    }

    @objc private func copyAllText(_ sender: Any?) {
        guard !string.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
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
