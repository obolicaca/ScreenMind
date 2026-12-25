import AppKit
import ScreenMindCore
import SwiftUI
import UniformTypeIdentifiers

/// Lightweight payload stored inside an inline `NSTextAttachment` reference chip in the AI composer.
struct ComposerInlineReference: Identifiable, Equatable {
    let id: UUID
    let title: String
    let fullText: String
    let sourceAppBundleID: String?
    let sourceAppName: String
    let contentType: String
    let metaSummary: String
    let mediaRelativePath: String?
    var imagePNGData: Data?

    init(
        id: UUID = UUID(),
        title: String,
        fullText: String,
        sourceAppBundleID: String? = nil,
        sourceAppName: String = "剪贴板",
        contentType: String = "text",
        metaSummary: String = "",
        mediaRelativePath: String? = nil,
        imagePNGData: Data? = nil
    ) {
        self.id = id
        self.title = title
        self.fullText = fullText
        self.sourceAppBundleID = sourceAppBundleID
        self.sourceAppName = sourceAppName
        self.contentType = contentType
        self.metaSummary = metaSummary
        self.mediaRelativePath = mediaRelativePath
        self.imagePNGData = imagePNGData
    }
}

/// Request token pushed from ViewModel → `ComposerMultilineTextView` to insert an inline reference chip
/// at the current caret position (or replace the entire editor content when editing a queued task).
struct ComposerInsertionRequest: Equatable {
    let token: UUID
    let reference: ComposerInlineReference

    init(token: UUID = UUID(), reference: ComposerInlineReference) {
        self.token = token
        self.reference = reference
    }
}

/// Native AppKit-backed multi-line AI chat composer supporting:
/// - True inline `NSTextAttachment` reference chips that flow seamlessly anywhere in multi-line text
///   (soft mint `#EBF6F1` pill, `#117A54` text, hover turns leading doc icon into `×` to click-remove,
///   also deletable via Backspace!)
/// - Plain `Return` / `Enter` → submit (or enqueue when streaming)
/// - `⌘ + Return`, `⇧ + Return`, `⌥ + Return` → insert newline at cursor
/// - Full Chinese/CJK IME composition (`hasMarkedText()` is never hijacked)
/// - Auto-growing height from 1 line up to `maxHeight`, then smooth vertical scroll
struct ComposerMultilineTextView: View {
    @Binding var text: String
    @Binding var inlineReferences: [ComposerInlineReference]
    let pendingInsertion: ComposerInsertionRequest?
    let placeholder: String
    let fontSize: CGFloat
    let minHeight: CGFloat
    let maxHeight: CGFloat
    let palette: ThemePalette
    let focusTrigger: Int
    let onConsumeInsertion: () -> Void
    let onPasteImage: ((Data, CGSize, String?) -> Void)?
    let onPreviewReference: ((ComposerInlineReference) -> Void)?
    let onSpecialKeyDown: ((UInt16) -> Bool)?
    let onSubmit: () -> Void

    @State private var measuredHeight: CGFloat = 24

    init(
        text: Binding<String>,
        inlineReferences: Binding<[ComposerInlineReference]> = .constant([]),
        pendingInsertion: ComposerInsertionRequest? = nil,
        placeholder: String,
        fontSize: CGFloat = 12.8,
        minHeight: CGFloat = 24,
        maxHeight: CGFloat = 104,
        palette: ThemePalette,
        focusTrigger: Int = 0,
        onConsumeInsertion: @escaping () -> Void = {},
        onPasteImage: ((Data, CGSize, String?) -> Void)? = nil,
        onPreviewReference: ((ComposerInlineReference) -> Void)? = nil,
        onSpecialKeyDown: ((UInt16) -> Bool)? = nil,
        onSubmit: @escaping () -> Void
    ) {
        self._text = text
        self._inlineReferences = inlineReferences
        self.pendingInsertion = pendingInsertion
        self.placeholder = placeholder
        self.fontSize = fontSize
        self.minHeight = minHeight
        self.maxHeight = maxHeight
        self.palette = palette
        self.focusTrigger = focusTrigger
        self.onConsumeInsertion = onConsumeInsertion
        self.onPasteImage = onPasteImage
        self.onPreviewReference = onPreviewReference
        self.onSpecialKeyDown = onSpecialKeyDown
        self.onSubmit = onSubmit
        self._measuredHeight = State(initialValue: minHeight)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty && inlineReferences.isEmpty {
                Text(placeholder)
                    .font(.system(size: fontSize))
                    .foregroundStyle(palette.textSecondaryColor.opacity(0.62))
                    .lineLimit(1)
                    .padding(.top, 4)
                    .padding(.leading, 2)
                    .allowsHitTesting(false)
            }

            ComposerNSTextViewRepresentable(
                text: $text,
                inlineReferences: $inlineReferences,
                pendingInsertion: pendingInsertion,
                measuredHeight: $measuredHeight,
                fontSize: fontSize,
                minHeight: minHeight,
                maxHeight: maxHeight,
                palette: palette,
                focusTrigger: focusTrigger,
                onConsumeInsertion: onConsumeInsertion,
                onPasteImage: onPasteImage,
                onPreviewReference: onPreviewReference,
                onSpecialKeyDown: onSpecialKeyDown,
                onSubmit: onSubmit
            )
            .frame(height: min(max(minHeight, measuredHeight), maxHeight))
        }
    }
}

// MARK: - Inline Reference NSTextAttachment & Custom Soft-Mint Cell (Fig 6 & Fig 7)

private enum InlineChipMetrics {
    static let pillHeight: CGFloat = 22
    static let maxTextWidth: CGFloat = 216
    static let horizontalPaddingLeft: CGFloat = 6
    static let horizontalPaddingRight: CGFloat = 8
    static let iconSize: CGFloat = 12.5
    static let iconTextGap: CGFloat = 4.5
    static let outerGap: CGFloat = 2

    static func bgNormal(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(calibratedRed: 0x34 / 255.0, green: 0xD3 / 255.0, blue: 0x99 / 255.0, alpha: 0.20)
            : NSColor(calibratedRed: 0xEB / 255.0, green: 0xF6 / 255.0, blue: 0xF1 / 255.0, alpha: 1.0)
    }

    static func bgHover(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(calibratedRed: 0x34 / 255.0, green: 0xD3 / 255.0, blue: 0x99 / 255.0, alpha: 0.30)
            : NSColor(calibratedRed: 0xDD / 255.0, green: 0xF0 / 255.0, blue: 0xE7 / 255.0, alpha: 1.0)
    }

    static func fgMint(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(calibratedRed: 0x6E / 255.0, green: 0xE7 / 255.0, blue: 0xB7 / 255.0, alpha: 1.0)
            : NSColor(calibratedRed: 0x11 / 255.0, green: 0x7A / 255.0, blue: 0x54 / 255.0, alpha: 1.0)
    }

    static func titleAttributes(isDark: Bool = false) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: fgMint(isDark: isDark),
            .paragraphStyle: style
        ]
    }
}

private final class InlineReferenceAttachment: NSTextAttachment, @unchecked Sendable {
    let reference: ComposerInlineReference
    var isHovered: Bool = false
    var isHoveringRemoveZone: Bool = false
    var isDarkSurface: Bool = false

    @MainActor
    init(reference: ComposerInlineReference, isDarkSurface: Bool = false) {
        self.reference = reference
        self.isDarkSurface = isDarkSurface
        super.init(data: nil, ofType: nil)
        self.attachmentCell = InlineReferenceAttachmentCell(attachment: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private final class InlineReferenceAttachmentCell: NSTextAttachmentCell {
    nonisolated(unsafe) private weak var ownerAttachment: InlineReferenceAttachment?

    @MainActor
    init(attachment: InlineReferenceAttachment) {
        self.ownerAttachment = attachment
        super.init(textCell: attachment.reference.title)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    nonisolated override func cellSize() -> NSSize {
        let title = ownerAttachment?.reference.title ?? ""
        let measured = (title as NSString).size(withAttributes: InlineChipMetrics.titleAttributes())
        let textW = min(InlineChipMetrics.maxTextWidth, ceil(measured.width))
        let pillW = InlineChipMetrics.horizontalPaddingLeft
            + InlineChipMetrics.iconSize
            + InlineChipMetrics.iconTextGap
            + textW
            + InlineChipMetrics.horizontalPaddingRight
        return NSSize(width: pillW + InlineChipMetrics.outerGap * 2, height: InlineChipMetrics.pillHeight)
    }

    nonisolated override func cellBaselineOffset() -> NSPoint {
        // Align chip vertically centered with 12.8pt Chinese/Latin body text baseline
        NSPoint(x: 0, y: -5.5)
    }

    nonisolated override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        guard let ownerAttachment else { return }
        let isDark = ownerAttachment.isDarkSurface

        let pillRect = cellFrame.insetBy(dx: InlineChipMetrics.outerGap, dy: 0.5)
        let path = NSBezierPath(roundedRect: pillRect, xRadius: 6, yRadius: 6)
        (ownerAttachment.isHovered ? InlineChipMetrics.bgHover(isDark: isDark) : InlineChipMetrics.bgNormal(isDark: isDark)).setFill()
        path.fill()

        // Leading icon: for image chips, only turns into `×` when hovering the leading icon zone
        // (clicking the chip body opens the full-size lightbox preview); for text chips, hovering anywhere shows `×`.
        let showRemoveIcon = ownerAttachment.reference.contentType == "image"
            ? ownerAttachment.isHoveringRemoveZone
            : ownerAttachment.isHovered
        let symbolName: String
        if showRemoveIcon {
            symbolName = "xmark"
        } else {
            switch ownerAttachment.reference.contentType {
            case "image": symbolName = "photo"
            case "code": symbolName = "chevron.left.forwardslash.chevron.right"
            case "link": symbolName = "link"
            case "file": symbolName = "doc"
            default: symbolName = "doc.text"
            }
        }
        let weight: NSFont.Weight = showRemoveIcon ? .semibold : .regular
        let pointSize: CGFloat = showRemoveIcon ? 10.5 : 11.5
        if let baseSymbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
                .applying(.init(paletteColors: [InlineChipMetrics.fgMint(isDark: isDark)]))
            let configured = baseSymbol.withSymbolConfiguration(config) ?? baseSymbol
            let imgSize = configured.size
            let iconRect = NSRect(
                x: pillRect.minX + InlineChipMetrics.horizontalPaddingLeft + (InlineChipMetrics.iconSize - imgSize.width) / 2.0,
                y: pillRect.midY - imgSize.height / 2.0,
                width: imgSize.width,
                height: imgSize.height
            )
            configured.draw(in: iconRect)
        }

        // Title text
        let textX = pillRect.minX + InlineChipMetrics.horizontalPaddingLeft + InlineChipMetrics.iconSize + InlineChipMetrics.iconTextGap
        let textW = max(12, pillRect.maxX - InlineChipMetrics.horizontalPaddingRight - textX)
        let title = ownerAttachment.reference.title as NSString
        let attrs = InlineChipMetrics.titleAttributes(isDark: isDark)
        let textHeight = title.size(withAttributes: attrs).height
        let textRect = NSRect(
            x: textX,
            y: pillRect.midY - textHeight / 2.0 - 0.5,
            width: textW,
            height: textHeight + 1
        )
        title.draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs)
    }
}

// MARK: - NSViewRepresentable Bridge

private struct ComposerNSTextViewRepresentable: NSViewRepresentable {
    @Binding var text: String
    @Binding var inlineReferences: [ComposerInlineReference]
    let pendingInsertion: ComposerInsertionRequest?
    @Binding var measuredHeight: CGFloat
    let fontSize: CGFloat
    let minHeight: CGFloat
    let maxHeight: CGFloat
    let palette: ThemePalette
    let focusTrigger: Int
    let onConsumeInsertion: () -> Void
    let onPasteImage: ((Data, CGSize, String?) -> Void)?
    let onPreviewReference: ((ComposerInlineReference) -> Void)?
    let onSpecialKeyDown: ((UInt16) -> Bool)?
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        SlimScrollbarStyler.apply(to: scrollView, palette: palette)

        let textView = MultilineComposerNSTextView()
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = true
        textView.importsGraphics = false
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.textContainerInset = NSSize(width: 0, height: 4)
        textView.textContainer?.lineFragmentPadding = 2
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.minSize = NSSize(width: 0, height: minHeight)
        textView.baseFont = NSFont.systemFont(ofSize: fontSize)
        textView.baseTextColor = NSColor(Color(hex: palette.textPrimaryHex))
        textView.font = textView.baseFont
        textView.textColor = textView.baseTextColor
        textView.insertionPointColor = NSColor(hex: palette.accentInkHex)
        textView.typingAttributes = textView.defaultTypingAttributes()
        textView.onSubmitAction = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onSubmit()
        }
        textView.onAttachmentsMutated = { [weak coordinator = context.coordinator] in
            coordinator?.syncFromTextView()
        }
        textView.onPasteImageAction = { [weak coordinator = context.coordinator] data, size, fileName in
            coordinator?.parent.onPasteImage?(data, size, fileName)
        }
        textView.onPreviewReferenceAction = { [weak coordinator = context.coordinator] reference in
            coordinator?.parent.onPreviewReference?(reference)
        }
        textView.onSpecialKeyDownAction = { [weak coordinator = context.coordinator] keyCode in
            coordinator?.parent.onSpecialKeyDown?(keyCode) ?? false
        }

        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.lastFocusTrigger = focusTrigger
        context.coordinator.rebuildStorageIfNeeded(text: text, references: inlineReferences)

        scrollView.documentView = textView

        DispatchQueue.main.async {
            context.coordinator.recalculateHeight()
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        SlimScrollbarStyler.apply(to: scrollView, palette: palette)

        let nextTextColor = NSColor(hex: palette.textPrimaryHex)
        let appearanceChanged =
            context.coordinator.lastTextPrimaryHex != palette.textPrimaryHex ||
            context.coordinator.lastIsDarkSurface != palette.isDarkSurface ||
            context.coordinator.lastFontSize != fontSize
        textView.baseFont = NSFont.systemFont(ofSize: fontSize)
        textView.baseTextColor = nextTextColor
        textView.insertionPointColor = NSColor(hex: palette.accentInkHex)
        textView.typingAttributes = textView.defaultTypingAttributes()
        // Never mutate textStorage while CJK IME has marked text, and only re-style when theme/font actually changed.
        if appearanceChanged, !textView.hasMarkedText(), let storage = textView.textStorage, storage.length > 0 {
            let fullRange = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.addAttribute(.foregroundColor, value: nextTextColor, range: fullRange)
            storage.enumerateAttribute(.attachment, in: fullRange, options: []) { value, _, _ in
                if let att = value as? InlineReferenceAttachment {
                    att.isDarkSurface = palette.isDarkSurface
                }
            }
            storage.endEditing()
            textView.needsDisplay = true
        }
        if appearanceChanged && !textView.hasMarkedText() {
            context.coordinator.lastTextPrimaryHex = palette.textPrimaryHex
            context.coordinator.lastIsDarkSurface = palette.isDarkSurface
            context.coordinator.lastFontSize = fontSize
        }
        textView.onSubmitAction = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onSubmit()
        }
        textView.onAttachmentsMutated = { [weak coordinator = context.coordinator] in
            coordinator?.syncFromTextView()
        }
        textView.onPasteImageAction = { [weak coordinator = context.coordinator] data, size, fileName in
            coordinator?.parent.onPasteImage?(data, size, fileName)
        }
        textView.onPreviewReferenceAction = { [weak coordinator = context.coordinator] reference in
            coordinator?.parent.onPreviewReference?(reference)
        }
        textView.onSpecialKeyDownAction = { [weak coordinator = context.coordinator] keyCode in
            coordinator?.parent.onSpecialKeyDown?(keyCode) ?? false
        }

        // 1. Handle explicit inline insertion request at current cursor position
        if let pendingInsertion, pendingInsertion.token != context.coordinator.lastConsumedInsertionToken {
            context.coordinator.lastConsumedInsertionToken = pendingInsertion.token
            context.coordinator.insertInlineReferenceAtCursor(pendingInsertion.reference)
            DispatchQueue.main.async {
                self.onConsumeInsertion()
            }
        }

        // 2. Sync external SwiftUI mutations (e.g. clear after send, voice dictation updates, edit queued task)
        if !textView.hasMarkedText() {
            context.coordinator.syncExternalChangesIfNeeded(targetText: text, targetReferences: inlineReferences)
        }

        if context.coordinator.lastFocusTrigger != focusTrigger {
            context.coordinator.lastFocusTrigger = focusTrigger
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
                let endPos = textView.textStorage?.length ?? 0
                textView.setSelectedRange(NSRange(location: endPos, length: 0))
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerNSTextViewRepresentable
        weak var textView: MultilineComposerNSTextView?
        weak var scrollView: NSScrollView?
        var isUpdatingFromSwiftUI = false
        var lastFocusTrigger = 0
        var lastConsumedInsertionToken: UUID?
        var lastTextPrimaryHex: UInt32
        var lastIsDarkSurface: Bool
        var lastFontSize: CGFloat

        init(_ parent: ComposerNSTextViewRepresentable) {
            self.parent = parent
            self.lastTextPrimaryHex = parent.palette.textPrimaryHex
            self.lastIsDarkSurface = parent.palette.isDarkSurface
            self.lastFontSize = parent.fontSize
        }

        func textDidChange(_ notification: Notification) {
            guard !isUpdatingFromSwiftUI else { return }
            syncFromTextView()
        }

        func syncFromTextView() {
            guard let textView, let storage = textView.textStorage else { return }
            let (plainText, refs) = extractContent(from: storage)
            if parent.text != plainText {
                parent.text = plainText
            }
            if parent.inlineReferences != refs {
                parent.inlineReferences = refs
            }
            textView.typingAttributes = textView.defaultTypingAttributes()
            recalculateHeight()
        }

        func insertInlineReferenceAtCursor(_ reference: ComposerInlineReference) {
            guard let textView, let storage = textView.textStorage else { return }
            let existingRefs = extractContent(from: storage).1
            guard !existingRefs.contains(where: { $0.id == reference.id }) else { return }

            let attrs = textView.defaultTypingAttributes()
            let insertion = NSMutableAttributedString()
            let sel = textView.selectedRange()
            let fullNS = storage.string as NSString

            // Add a leading space if immediately preceded by non-whitespace text
            if sel.location > 0 && sel.location <= fullNS.length {
                let prevChar = fullNS.substring(with: NSRange(location: sel.location - 1, length: 1))
                if prevChar.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                    insertion.append(NSAttributedString(string: " ", attributes: attrs))
                }
            }

            let attachment = InlineReferenceAttachment(reference: reference, isDarkSurface: parent.palette.isDarkSurface)
            let chipAttr = NSMutableAttributedString(attachment: attachment)
            chipAttr.addAttributes(attrs, range: NSRange(location: 0, length: chipAttr.length))
            insertion.append(chipAttr)
            insertion.append(NSAttributedString(string: " ", attributes: attrs))

            isUpdatingFromSwiftUI = true
            storage.replaceCharacters(in: sel, with: insertion)
            let newCaret = sel.location + insertion.length
            textView.setSelectedRange(NSRange(location: newCaret, length: 0))
            textView.typingAttributes = attrs
            textView.scrollRangeToVisible(NSRange(location: newCaret, length: 0))
            isUpdatingFromSwiftUI = false

            syncFromTextView()
            textView.window?.makeFirstResponder(textView)
        }

        func syncExternalChangesIfNeeded(targetText: String, targetReferences: [ComposerInlineReference]) {
            guard let textView, let storage = textView.textStorage else { return }
            let (currentText, currentRefs) = extractContent(from: storage)

            // Case A: Everything cleared externally (e.g. after sending/queuing)
            if targetText.isEmpty && targetReferences.isEmpty {
                if storage.length > 0 {
                    rebuildStorageIfNeeded(text: "", references: [])
                }
                return
            }

            // Case B: References changed externally (e.g. popping a queued task with attachments back into composer)
            if currentRefs.map(\.id) != targetReferences.map(\.id) {
                rebuildStorageIfNeeded(text: targetText, references: targetReferences)
                return
            }

            // Case C: Text updated externally (e.g. voice dictation live streaming) while keeping existing inline chips intact!
            if currentText != targetText {
                if currentRefs.isEmpty {
                    rebuildStorageIfNeeded(text: targetText, references: [])
                } else if targetText.hasPrefix(currentText) {
                    // Append incremental suffix directly at end so mid-sentence inline chips stay in exact position
                    let delta = String(targetText.dropFirst(currentText.count))
                    let attrs = textView.defaultTypingAttributes()
                    isUpdatingFromSwiftUI = true
                    storage.append(NSAttributedString(string: delta, attributes: attrs))
                    let endPos = storage.length
                    textView.setSelectedRange(NSRange(location: endPos, length: 0))
                    textView.scrollRangeToVisible(NSRange(location: endPos, length: 0))
                    isUpdatingFromSwiftUI = false
                    DispatchQueue.main.async {
                        self.recalculateHeight()
                    }
                } else {
                    rebuildStorageIfNeeded(text: targetText, references: currentRefs)
                }
            }
        }

        func rebuildStorageIfNeeded(text: String, references: [ComposerInlineReference]) {
            guard let textView, let storage = textView.textStorage else { return }
            let attrs = textView.defaultTypingAttributes()
            let built = NSMutableAttributedString()

            for ref in references {
                let attachment = InlineReferenceAttachment(reference: ref, isDarkSurface: parent.palette.isDarkSurface)
                let chip = NSMutableAttributedString(attachment: attachment)
                chip.addAttributes(attrs, range: NSRange(location: 0, length: chip.length))
                built.append(chip)
                built.append(NSAttributedString(string: " ", attributes: attrs))
            }
            if !text.isEmpty {
                built.append(NSAttributedString(string: text, attributes: attrs))
            }

            isUpdatingFromSwiftUI = true
            storage.setAttributedString(built)
            let endPos = storage.length
            textView.setSelectedRange(NSRange(location: endPos, length: 0))
            textView.typingAttributes = attrs
            textView.scrollRangeToVisible(NSRange(location: endPos, length: 0))
            isUpdatingFromSwiftUI = false

            DispatchQueue.main.async {
                self.recalculateHeight()
            }
        }

        private func extractContent(from storage: NSTextStorage) -> (String, [ComposerInlineReference]) {
            var refs: [ComposerInlineReference] = []
            var plainParts: [String] = []
            let fullRange = NSRange(location: 0, length: storage.length)
            let nsString = storage.string as NSString

            storage.enumerateAttribute(.attachment, in: fullRange, options: []) { value, range, _ in
                if let inlineAttachment = value as? InlineReferenceAttachment {
                    refs.append(inlineAttachment.reference)
                } else {
                    let chunk = nsString.substring(with: range)
                    plainParts.append(chunk)
                }
            }

            let joined = plainParts.joined()
            // Trim only stray single leading/trailing space generated right around removed chips when text is otherwise empty
            let cleaned = joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : joined
            return (cleaned, refs)
        }

        func recalculateHeight() {
            guard let textView, let layoutManager = textView.layoutManager, let container = textView.textContainer else {
                return
            }
            let viewportWidth = max(120, scrollView?.contentSize.width ?? textView.bounds.width)
            if abs(container.containerSize.width - viewportWidth) > 0.5 {
                container.containerSize = NSSize(width: viewportWidth, height: CGFloat.greatestFiniteMagnitude)
            }
            layoutManager.ensureLayout(for: container)
            let usedRect = layoutManager.usedRect(for: container)
            let insetY = textView.textContainerInset.height * 2
            let contentHeight = ceil(usedRect.height + insetY)
            let clamped = min(max(parent.minHeight, contentHeight), parent.maxHeight)

            if let scrollView {
                let needsScroller = contentHeight > parent.maxHeight + 1
                if scrollView.hasVerticalScroller != needsScroller {
                    scrollView.hasVerticalScroller = needsScroller
                    if needsScroller {
                        SlimScrollbarStyler.apply(to: scrollView, palette: parent.palette)
                    }
                }
            }
            if abs(parent.measuredHeight - clamped) > 0.5 {
                parent.measuredHeight = clamped
            }
        }
    }
}

// MARK: - Custom NSTextView with Inline Chip Hover/Click-Remove & Return/Newline Handling

private final class MultilineComposerNSTextView: NSTextView {
    var baseFont: NSFont = .systemFont(ofSize: 12.8)
    var baseTextColor: NSColor = .labelColor
    var onSubmitAction: (() -> Void)?
    var onAttachmentsMutated: (() -> Void)?
    var onPasteImageAction: ((Data, CGSize, String?) -> Void)?
    var onPreviewReferenceAction: ((ComposerInlineReference) -> Void)?
    var onSpecialKeyDownAction: ((UInt16) -> Bool)?

    private weak var hoveredAttachment: InlineReferenceAttachment?
    private var hoverTrackingArea: NSTrackingArea?

    func defaultTypingAttributes() -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        return [
            .font: baseFont,
            .foregroundColor: baseTextColor,
            .paragraphStyle: paragraph
        ]
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = hoverTrackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let point = convert(event.locationInWindow, from: nil)
        let hit = inlineAttachment(at: point)
        let hitAttachment = hit?.attachment
        let inRemoveZone = (hit?.localX ?? .greatestFiniteMagnitude) <= 22

        if hitAttachment !== hoveredAttachment || (hitAttachment?.isHoveringRemoveZone ?? false) != inRemoveZone {
            hoveredAttachment?.isHovered = false
            hoveredAttachment?.isHoveringRemoveZone = false
            hoveredAttachment = hitAttachment
            hitAttachment?.isHovered = true
            hitAttachment?.isHoveringRemoveZone = inRemoveZone
            needsDisplay = true
        }
        if hitAttachment != nil {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.iBeam.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if hoveredAttachment != nil {
            hoveredAttachment?.isHovered = false
            hoveredAttachment?.isHoveringRemoveZone = false
            hoveredAttachment = nil
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let hit = inlineAttachment(at: point), let storage = textStorage {
            // For image chips: clicking the chip body opens the zoomable lightbox preview;
            // clicking the leading `×` icon zone (left 22pt) removes the chip.
            if hit.attachment.reference.contentType == "image",
               hit.localX > 22,
               let onPreviewReferenceAction {
                onPreviewReferenceAction(hit.attachment.reference)
                return
            }

            hit.attachment.isHovered = false
            hit.attachment.isHoveringRemoveZone = false
            if hoveredAttachment === hit.attachment {
                hoveredAttachment = nil
            }
            var deleteRange = NSRange(location: hit.charIndex, length: 1)
            let fullNS = storage.string as NSString
            if deleteRange.location + 1 < fullNS.length,
               fullNS.substring(with: NSRange(location: deleteRange.location + 1, length: 1)) == " " {
                deleteRange.length = 2
            }
            if shouldChangeText(in: deleteRange, replacementString: "") {
                storage.deleteCharacters(in: deleteRange)
                didChangeText()
                onAttachmentsMutated?()
            }
            NSCursor.iBeam.set()
            return
        }
        super.mouseDown(with: event)
    }

    override func paste(_ sender: Any?) {
        if let onPasteImageAction, let pasted = Self.extractImageFromPasteboard(.general) {
            onPasteImageAction(pasted.pngData, pasted.pixelSize, pasted.fileName)
            return
        }
        // Force plain-text paste so styled HTML/RTF never pollutes the composer font/colors
        pasteAsPlainText(sender)
    }

    private static func extractImageFromPasteboard(_ pasteboard: NSPasteboard) -> (pngData: Data, pixelSize: CGSize, fileName: String?)? {
        // 1. Direct PNG data (screenshots, ScreenMind copy, browser copy image)
        if let pngData = pasteboard.data(forType: .png),
           let rep = NSBitmapImageRep(data: pngData),
           rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return (pngData, CGSize(width: rep.pixelsWide, height: rep.pixelsHigh), nil)
        }

        // 2. Direct TIFF image data (Preview, macOS apps) -> encode to PNG
        if let tiffData = pasteboard.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiffData),
           rep.pixelsWide > 0, rep.pixelsHigh > 0,
           let pngData = rep.representation(using: .png, properties: [:]) {
            return (pngData, CGSize(width: rep.pixelsWide, height: rep.pixelsHigh), nil)
        }

        // 3. Copied image file URL from Finder (.png, .jpg, .webp, .heic, etc.)
        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] {
            for url in urls {
                let ext = url.pathExtension
                guard !ext.isEmpty,
                      let utType = UTType(filenameExtension: ext),
                      utType.conforms(to: .image),
                      let image = NSImage(contentsOf: url),
                      let tiff = image.tiffRepresentation,
                      let rep = NSBitmapImageRep(data: tiff),
                      rep.pixelsWide > 0, rep.pixelsHigh > 0,
                      let pngData = rep.representation(using: .png, properties: [:]) else {
                    continue
                }
                return (pngData, CGSize(width: rep.pixelsWide, height: rep.pixelsHigh), url.lastPathComponent)
            }
        }

        return nil
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
        }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods == .command, event.charactersIgnoringModifiers?.lowercased() == "v" {
            paste(nil)
            return true
        }
        let action = classify(event: event)
        switch action {
        case .insertNewline:
            insertNewlineIgnoringFieldEditor(nil)
            scrollRangeToVisible(selectedRange())
            return true
        case .submit:
            onSubmitAction?()
            return true
        case .passthrough:
            return super.performKeyEquivalent(with: event)
        }
    }

    override func keyDown(with event: NSEvent) {
        if !hasMarkedText(),
           let onSpecialKeyDownAction,
           onSpecialKeyDownAction(event.keyCode) {
            return
        }
        let action = classify(event: event)
        switch action {
        case .insertNewline:
            insertNewlineIgnoringFieldEditor(nil)
            scrollRangeToVisible(selectedRange())
            return
        case .submit:
            onSubmitAction?()
            return
        case .passthrough:
            super.keyDown(with: event)
        }
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        if let delegate = delegate as? ComposerNSTextViewRepresentable.Coordinator {
            delegate.recalculateHeight()
        }
    }

    private func inlineAttachment(at viewPoint: NSPoint) -> (charIndex: Int, attachment: InlineReferenceAttachment, localX: CGFloat)? {
        guard let layoutManager, let textContainer, let storage = textStorage, storage.length > 0 else {
            return nil
        }
        let containerPoint = NSPoint(
            x: viewPoint.x - textContainerOrigin.x,
            y: viewPoint.y - textContainerOrigin.y
        )
        var fraction: CGFloat = 0
        let charIndex = layoutManager.characterIndex(
            for: containerPoint,
            in: textContainer,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        guard charIndex < storage.length else { return nil }
        guard let attachment = storage.attribute(.attachment, at: charIndex, effectiveRange: nil) as? InlineReferenceAttachment else {
            return nil
        }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: charIndex, length: 1), actualCharacterRange: nil)
        let glyphRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        guard glyphRect.insetBy(dx: -2, dy: -2).contains(containerPoint) else {
            return nil
        }
        return (charIndex, attachment, containerPoint.x - glyphRect.minX)
    }

    private func classify(event: NSEvent) -> ComposerReturnKeyAction {
        let flags = event.modifierFlags
        return ComposerReturnKeyBehavior.action(
            keyCode: event.keyCode,
            hasShift: flags.contains(.shift),
            hasCommand: flags.contains(.command),
            hasOption: flags.contains(.option),
            hasControl: flags.contains(.control),
            hasMarkedText: hasMarkedText()
        )
    }
}
