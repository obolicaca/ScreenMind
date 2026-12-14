import Foundation
import ScreenMindCore

public enum CaptureMode: String, Sendable {
    case area
    case window
    case fullScreen
}

public final class CaptureService: Sendable {
    public init() {}
}
