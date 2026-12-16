import CoreGraphics
import Foundation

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

/// Deterministic key handling contract for multi-line AI chat composers:
/// - Plain Return / Keypad Enter submits the message
/// - `⌘+Return`, `⇧+Return`, and `⌥+Return` insert a newline
/// - Active IME composition (`hasMarkedText == true`) always passes through to the input method
public enum ComposerReturnKeyAction: Equatable, Sendable {
    case submit
    case insertNewline
    case passthrough
}

public enum ComposerReturnKeyBehavior {
    public static let returnKeyCode: UInt16 = 36
    public static let keypadEnterKeyCode: UInt16 = 76

    public static func action(
        keyCode: UInt16,
        hasShift: Bool,
        hasCommand: Bool,
        hasOption: Bool,
        hasControl: Bool,
        hasMarkedText: Bool
    ) -> ComposerReturnKeyAction {
        guard keyCode == returnKeyCode || keyCode == keypadEnterKeyCode else {
            return .passthrough
        }
        guard !hasMarkedText else {
            return .passthrough
        }
        if hasShift || hasCommand || hasOption {
            return .insertNewline
        }
        if hasControl {
            return .passthrough
        }
        return .submit
    }
}
