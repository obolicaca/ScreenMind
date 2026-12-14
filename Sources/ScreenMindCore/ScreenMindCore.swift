import ApplicationServices
import AVFoundation
import CoreGraphics
import Foundation

public enum AppConstants {
    public static let appName = "ScreenMind"
    public static let bundleIdentifier = "com.screenmind.app"
    public static let version = "0.1.0"
}

public enum HotkeyAction: String, CaseIterable, Codable, Sendable {
    case captureArea = "capture_area"
    case ocrArea = "ocr_area"
    case clipboardHistory = "clipboard_history"
    case openAI = "open_ai"
    case askActiveWindow = "ask_active_window"
    case recordScreen = "record_screen"

    public var displayTitle: String {
        switch self {
        case .captureArea: "区域/窗口截图"
        case .ocrArea: "框选 OCR"
        case .clipboardHistory: "剪贴板历史"
        case .openAI: "唤出 AI 问答"
        case .askActiveWindow: "抓当前窗口问 AI"
        case .recordScreen: "屏幕录制"
        }
    }

    public var defaultShortcutDescription: String {
        switch self {
        case .captureArea: "⇧⌘A"
        case .ocrArea: "⇧⌘O"
        case .clipboardHistory: "⇧⌘V"
        case .openAI: "⇧⌘Space"
        case .askActiveWindow: "⌥⌘A"
        case .recordScreen: "⇧⌘R"
        }
    }
}

public struct PermissionSnapshot: Equatable, Sendable {
    public let screenRecording: Bool
    public let accessibility: Bool
    public let microphone: Bool

    public init(screenRecording: Bool, accessibility: Bool, microphone: Bool) {
        self.screenRecording = screenRecording
        self.accessibility = accessibility
        self.microphone = microphone
    }
}

public struct PermissionChecker: Sendable {
    public init() {}

    public func currentStatus() -> PermissionSnapshot {
        let screenRecording = CGPreflightScreenCaptureAccess()
        let accessibility = AXIsProcessTrusted()
        let microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        return PermissionSnapshot(
            screenRecording: screenRecording,
            accessibility: accessibility,
            microphone: microphone
        )
    }
}
