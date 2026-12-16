import AppKit
import ApplicationServices
import AVFoundation
import Carbon
import CoreGraphics
import Foundation
import Speech

public enum AppConstants {
    public static let appName = "ScreenMind"
    public static let bundleIdentifier = "com.screenmind.app"
    public static let keychainService = "com.screenmind.secrets"
    public static let version = "0.1.0"
    public static let tagline = "所见即所捕获，所捕获即所问答"

    public static func localizedTagline(for language: AppLanguage) -> String {
        L10n.text("所见即所捕获，所捕获即所问答", "Capture what you see, ask what you capture", language: language)
    }
}

// MARK: - Dual Theme System (Apple Monochrome Light & Citrus Frost)

public enum AppTheme: String, CaseIterable, Codable, Sendable, Identifiable {
    case appleMonochrome = "apple_monochrome"
    case citrusFrost = "citrus_frost"

    public var id: String { rawValue }

    public var displayName: String {
        localizedDisplayName(for: .zhHans)
    }

    public func localizedDisplayName(for language: AppLanguage) -> String {
        switch self {
        case .appleMonochrome: L10n.text("苹果极简黑白灰", "Apple Monochrome", language: language)
        case .citrusFrost: L10n.text("柑橘冰霜", "Citrus Frost", language: language)
        }
    }

    public var iconDisplayName: String {
        localizedIconDisplayName(for: .zhHans)
    }

    public func localizedIconDisplayName(for language: AppLanguage) -> String {
        switch self {
        case .appleMonochrome: L10n.text("叠层折角（G1）", "Layered Fold (G1)", language: language)
        case .citrusFrost: L10n.text("柑橘双折（S3）", "Citrus Fold (S3)", language: language)
        }
    }

    public var summary: String {
        localizedSummary(for: .zhHans)
    }

    public func localizedSummary(for language: AppLanguage) -> String {
        switch self {
        case .appleMonochrome:
            L10n.text("极净无彩色画廊风，视线完全聚焦内容本身。", "Pure monochrome gallery look that keeps full focus on your content.", language: language)
        case .citrusFrost:
            L10n.text("浅杏底托搭配焦糖活力橙，温和明快不刺眼。", "Warm apricot canvas paired with crisp caramel citrus accents.", language: language)
        }
    }

    public var palette: ThemePalette {
        switch self {
        case .appleMonochrome:
            return ThemePalette(
                bgCanvasHex: 0xF5F5F7,
                bgWindowHex: 0xFFFFFF,
                bgPaneAltHex: 0xFBFBFD,
                textPrimaryHex: 0x1D1D1F,
                textSecondaryHex: 0x6E6E73,
                accentPrimaryHex: 0x1D1D1F,
                accentSoftHex: 0xEBEBEF,
                selectionStrokeHex: 0x1D1D1F,
                statusDangerHex: 0xDC2626,
                statusSuccessHex: 0x248A3D
            )
        case .citrusFrost:
            return ThemePalette(
                bgCanvasHex: 0xF5F5F3,
                bgWindowHex: 0xFFFFFF,
                bgPaneAltHex: 0xFAF8F6,
                textPrimaryHex: 0x1C1917,
                textSecondaryHex: 0x6B645C,
                accentPrimaryHex: 0xEA580C,
                accentSoftHex: 0xFDECE2,
                selectionStrokeHex: 0xF84840,
                statusDangerHex: 0xDC2626,
                statusSuccessHex: 0x248A3D
            )
        }
    }
}

public struct ThemePalette: Equatable, Sendable {
    public let bgCanvasHex: UInt32
    public let bgWindowHex: UInt32
    public let bgPaneAltHex: UInt32
    public let textPrimaryHex: UInt32
    public let textSecondaryHex: UInt32
    public let accentPrimaryHex: UInt32
    public let accentSoftHex: UInt32
    public let selectionStrokeHex: UInt32
    public let statusDangerHex: UInt32
    public let statusSuccessHex: UInt32
    public let statusWarningHex: UInt32
    public let highlightMatchHex: UInt32
    public let highlightActiveMatchHex: UInt32
    public let tooltipBackgroundHex: UInt32
    public let tooltipForegroundHex: UInt32

    public init(
        bgCanvasHex: UInt32,
        bgWindowHex: UInt32,
        bgPaneAltHex: UInt32,
        textPrimaryHex: UInt32,
        textSecondaryHex: UInt32,
        accentPrimaryHex: UInt32,
        accentSoftHex: UInt32,
        selectionStrokeHex: UInt32,
        statusDangerHex: UInt32,
        statusSuccessHex: UInt32,
        statusWarningHex: UInt32 = 0xD97706,
        highlightMatchHex: UInt32 = 0xFDE047,
        highlightActiveMatchHex: UInt32 = 0xFB923C,
        tooltipBackgroundHex: UInt32 = 0x1A1A1E,
        tooltipForegroundHex: UInt32 = 0xFFFFFF
    ) {
        self.bgCanvasHex = bgCanvasHex
        self.bgWindowHex = bgWindowHex
        self.bgPaneAltHex = bgPaneAltHex
        self.textPrimaryHex = textPrimaryHex
        self.textSecondaryHex = textSecondaryHex
        self.accentPrimaryHex = accentPrimaryHex
        self.accentSoftHex = accentSoftHex
        self.selectionStrokeHex = selectionStrokeHex
        self.statusDangerHex = statusDangerHex
        self.statusSuccessHex = statusSuccessHex
        self.statusWarningHex = statusWarningHex
        self.highlightMatchHex = highlightMatchHex
        self.highlightActiveMatchHex = highlightActiveMatchHex
        self.tooltipBackgroundHex = tooltipBackgroundHex
        self.tooltipForegroundHex = tooltipForegroundHex
    }
}

// MARK: - Global Hotkeys

public struct KeyCombo: Equatable, Codable, Sendable {
    public let keyCode: UInt32
    public let carbonModifiers: UInt32
    public let displayString: String

    public init(keyCode: UInt32, carbonModifiers: UInt32, displayString: String) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.displayString = displayString
    }
}

public enum HotkeyAction: String, CaseIterable, Codable, Sendable, Identifiable {
    case captureArea = "capture_area"
    case ocrArea = "ocr_area"
    case recordScreen = "record_screen"
    case clipboardHistory = "clipboard_history"
    case askActiveWindow = "ask_active_window"
    case togglePins = "toggle_pins"
    case repeatLastCapture = "repeat_last_capture"
    case colorPicker = "color_picker"

    public var id: String { rawValue }

    public var isCoreWorkflow: Bool {
        switch self {
        case .captureArea, .ocrArea, .recordScreen, .clipboardHistory, .askActiveWindow:
            true
        case .togglePins, .repeatLastCapture, .colorPicker:
            false
        }
    }

    public var displayTitle: String {
        localizedTitle(for: .zhHans)
    }

    public func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .captureArea: L10n.text("截图选区与桌面贴图", "Area Screenshot & Desktop Pin", language: language)
        case .ocrArea: L10n.text("截图 OCR 与双栏翻译 / 问答", "OCR Capture & Split Translate / AI", language: language)
        case .recordScreen: L10n.text("区域 / 全屏屏幕录制", "Area / Fullscreen Recording", language: language)
        case .clipboardHistory: L10n.text("唤出超级剪贴板", "Open Super Clipboard", language: language)
        case .askActiveWindow: L10n.text("抓取当前活动窗口并问 AI", "Ask AI About Active Window", language: language)
        case .togglePins: L10n.text("一键显示 / 隐藏全部桌面贴图", "Show / Hide All Desktop Pins", language: language)
        case .repeatLastCapture: L10n.text("重复上次截图区域", "Repeat Last Capture Region", language: language)
        case .colorPicker: L10n.text("屏幕取色器", "Screen Color Picker", language: language)
        }
    }

    public var defaultShortcutDescription: String {
        defaultKeyCombo.displayString
    }

    public var defaultKeyCombo: KeyCombo {
        let cmdShift = UInt32(cmdKey | shiftKey)
        let cmdOpt = UInt32(cmdKey | optionKey)
        let cmdCtrl = UInt32(cmdKey | controlKey)
        let cmdCtrlShift = UInt32(cmdKey | controlKey | shiftKey)

        switch self {
        case .captureArea:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: cmdShift, displayString: "⇧⌘A")
        case .ocrArea:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_O), carbonModifiers: cmdShift, displayString: "⇧⌘O")
        case .recordScreen:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_R), carbonModifiers: cmdShift, displayString: "⇧⌘R")
        case .clipboardHistory:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_V), carbonModifiers: cmdShift, displayString: "⇧⌘V")
        case .askActiveWindow:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: cmdOpt, displayString: "⌥⌘A")
        case .togglePins:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_P), carbonModifiers: cmdOpt, displayString: "⌥⌘P")
        case .repeatLastCapture:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: cmdCtrlShift, displayString: "⌃⇧⌘A")
        case .colorPicker:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_C), carbonModifiers: cmdCtrl, displayString: "⌃⌘C")
        }
    }
}

// MARK: - macOS Permissions

public enum SystemPermissionKind: String, CaseIterable, Sendable {
    case screenRecording
    case accessibility
    case microphone
    case speechRecognition

    public var systemSettingsURL: URL? {
        switch self {
        case .screenRecording:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        case .accessibility:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        case .microphone:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        case .speechRecognition:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")
        }
    }
}

public struct PermissionSnapshot: Equatable, Sendable {
    public let screenRecording: Bool
    public let accessibility: Bool
    public let microphone: Bool
    public let speechRecognition: Bool

    public init(
        screenRecording: Bool,
        accessibility: Bool,
        microphone: Bool,
        speechRecognition: Bool = false
    ) {
        self.screenRecording = screenRecording
        self.accessibility = accessibility
        self.microphone = microphone
        self.speechRecognition = speechRecognition
    }

    /// Core capture/OCR/AI workflows only require Screen Recording; Accessibility is optional (auto-paste).
    public var isCaptureReady: Bool {
        screenRecording
    }

    public var isCoreReady: Bool {
        screenRecording && accessibility
    }
}

public struct PermissionChecker: Sendable {
    public init() {}

    public func currentStatus() -> PermissionSnapshot {
        let screenRecording = CGPreflightScreenCaptureAccess()
        let accessibility = AXIsProcessTrusted()
        let microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let speechRecognition = SFSpeechRecognizer.authorizationStatus() == .authorized
        return PermissionSnapshot(
            screenRecording: screenRecording,
            accessibility: accessibility,
            microphone: microphone,
            speechRecognition: speechRecognition
        )
    }

    @MainActor
    public func openSystemSettings(for kind: SystemPermissionKind) {
        if kind == .screenRecording {
            _ = CGRequestScreenCaptureAccess()
        }
        guard let url = kind.systemSettingsURL else { return }
        NSWorkspace.shared.open(url)
    }
}
