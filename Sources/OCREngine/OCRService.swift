import Foundation
import ScreenMindCore

public struct OCRResult: Equatable, Sendable {
    public let text: String
    public let usedAIEnhancement: Bool

    public init(text: String, usedAIEnhancement: Bool = false) {
        self.text = text
        self.usedAIEnhancement = usedAIEnhancement
    }
}

public final class OCRService: Sendable {
    public let preferredLanguages: [String]

    public init(preferredLanguages: [String] = ["zh-Hans", "zh-Hant", "en-US", "ja-JP"]) {
        self.preferredLanguages = preferredLanguages
    }
}
