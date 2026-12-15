import Foundation
import OSLog

/// Unified privacy-aware logger partitioned by subsystem module.
/// NEVER log API keys, MCP tokens, or sensitive clipboard contents in plaintext.
public enum AppLogger {
    public static let core = Logger(subsystem: AppConstants.bundleIdentifier, category: "Core")
    public static let storage = Logger(subsystem: AppConstants.bundleIdentifier, category: "Storage")
    public static let capture = Logger(subsystem: AppConstants.bundleIdentifier, category: "Capture")
    public static let ocr = Logger(subsystem: AppConstants.bundleIdentifier, category: "OCR")
    public static let clipboard = Logger(subsystem: AppConstants.bundleIdentifier, category: "Clipboard")
    public static let ai = Logger(subsystem: AppConstants.bundleIdentifier, category: "AI")
    public static let recorder = Logger(subsystem: AppConstants.bundleIdentifier, category: "Recorder")
    public static let app = Logger(subsystem: AppConstants.bundleIdentifier, category: "App")
}
