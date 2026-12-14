import Foundation
import OCREngine
import ScreenMindCore
import ScreenMindStorage

public enum ClipboardContentType: String, Codable, Sendable {
    case text
    case image
    case file
    case rtf
}

public final class ClipboardService: Sendable {
    public let pollingIntervalSeconds: TimeInterval

    public init(pollingIntervalSeconds: TimeInterval = 0.35) {
        self.pollingIntervalSeconds = pollingIntervalSeconds
    }
}
