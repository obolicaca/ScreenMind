import AppKit
import ScreenMindCore
import SwiftUI

/// Native AppKit-backed multi-line AI chat input supporting:
/// - Plain `Return` / `Enter` → submit
/// - `⌘ + Return`, `⇧ + Return`, `⌥ + Return` → insert newline at cursor
/// - Full Chinese/CJK IME composition (`hasMarkedText()` is never hijacked)
/// - Auto-growing height from 1 line up to `maxHeight`, then smooth scrolling
struct ComposerMultilineTextView: View {
    @Binding var text: String
    let placeholder: String
    let fontSize: CGFloat
    let minHeight: CGFloat
    let maxHeight: CGFloat
    let palette: ThemePalette
    let focusTrigger: Int
    let onSubmit: () -> Void

    @State private var measuredHeight: CGFloat = 24

    init(
        text: Binding<String>,
        placeholder: String,
        fontSize: CGFloat = 12.8,
        minHeight: CGFloat = 24,
        maxHeight: CGFloat = 104,
        palette: ThemePalette,
        focusTrigger: Int = 0,
        onSubmit: @escaping () -> Void
    ) {
        self._text = text
        self.placeholder = placeholder
        self.fontSize = fontSize
        self.minHeight = minHeight
        self.maxHeight = maxHeight
        self.palette = palette
        self.focusTrigger = focusTrigger
        self.onSubmit = onSubmit
        self._measuredHeight = State(initialValue: minHeight)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: fontSize))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.62))
                    .lineLimit(1)
                    .padding(.top, 4)
                    .padding(.leading, 2)
                    .allowsHitTesting(false)
            }

            ComposerNSTextViewRepresentable(
                text: $text,
                measuredHeight: $measuredHeight,
                fontSize: fontSize,
                minHeight: minHeight,
                maxHeight: maxHeight,
                palette: palette,
                focusTrigger: focusTrigger,
                onSubmit: onSubmit
            )
            .frame(height: min(max(minHeight, measuredHeight), maxHeight))
        }
    }
}

private struct ComposerNSTextViewRepresentable: NSViewRepresentable {
    @Binding var text: String
    @Binding var measuredHeight: CGFloat
    let fontSize: CGFloat
    let minHeight: CGFloat
    let maxHeight: CGFloat
    let palette: ThemePalette
    let focusTrigger: Int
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

        let textView = MultilineComposerNSTextView()
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = false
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
        textView.font = NSFont.systemFont(ofSize: fontSize)
        textView.textColor = NSColor(Color(hex: palette.textPrimaryHex))
        textView.insertionPointColor = NSColor(Color(hex: palette.accentPrimaryHex))
        textView.string = text
        textView.onSubmitAction = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onSubmit()
        }

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.lastFocusTrigger = focusTrigger

        DispatchQueue.main.async {
            context.coordinator.recalculateHeight()
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        textView.font = NSFont.systemFont(ofSize: fontSize)
        textView.textColor = NSColor(Color(hex: palette.textPrimaryHex))
        textView.insertionPointColor = NSColor(Color(hex: palette.accentPrimaryHex))
        textView.onSubmitAction = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onSubmit()
        }

        // Only push external text changes (e.g. live dictation, quick prompt, clear) when not mid-IME composition.
        if textView.string != text && !textView.hasMarkedText() {
            context.coordinator.isUpdatingFromSwiftUI = true
            textView.string = text
            let endPos = (text as NSString).length
            textView.setSelectedRange(NSRange(location: endPos, length: 0))
            textView.scrollRangeToVisible(NSRange(location: endPos, length: 0))
            context.coordinator.isUpdatingFromSwiftUI = false
            DispatchQueue.main.async {
                context.coordinator.recalculateHeight()
            }
        }

        if context.coordinator.lastFocusTrigger != focusTrigger {
            context.coordinator.lastFocusTrigger = focusTrigger
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
                let endPos = (textView.string as NSString).length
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

        init(_ parent: ComposerNSTextViewRepresentable) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isUpdatingFromSwiftUI, let textView else { return }
            let latest = textView.string
            if parent.text != latest {
                parent.text = latest
            }
            recalculateHeight()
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

            scrollView?.hasVerticalScroller = contentHeight > parent.maxHeight + 1
            if abs(parent.measuredHeight - clamped) > 0.5 {
                parent.measuredHeight = clamped
            }
        }
    }
}

/// Custom `NSTextView` handling `Return` (submit) vs `⌘+Return` / `⇧+Return` / `⌥+Return` (newline)
/// while always deferring to active IME composition (`hasMarkedText()`).
private final class MultilineComposerNSTextView: NSTextView {
    var onSubmitAction: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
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
