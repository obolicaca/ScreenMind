import CoreGraphics
import Foundation
import ScreenMindCore

public struct OCRResult: Equatable, Sendable {
    public let text: String
    public let durationMilliseconds: Int
    public let detectedLanguages: [String]
    public let usedAIEnhancement: Bool

    public init(
        text: String,
        durationMilliseconds: Int = 0,
        detectedLanguages: [String] = [],
        usedAIEnhancement: Bool = false
    ) {
        self.text = text
        self.durationMilliseconds = durationMilliseconds
        self.detectedLanguages = detectedLanguages
        self.usedAIEnhancement = usedAIEnhancement
    }
}

public protocol OCRRecognizing: Sendable {
    func recognizeLocal(imageData: Data) async throws -> OCRResult
    func recognizeWithVLM(imageData: Data, modelName: String) async throws -> OCRResult
}

/// Skeleton adapter for Sub-PRD 03 (`OCREngine`).
/// Apple Vision offline recognition (M1-B) and VLM enhancement (M3) will be filled behind this seam.
public final class OCRService: OCRRecognizing, Sendable {
    public let preferredLanguages: [String]

    public init(preferredLanguages: [String] = ["zh-Hans", "zh-Hant", "en-US", "ja-JP"]) {
        self.preferredLanguages = preferredLanguages
    }

    public func recognizeLocal(imageData: Data) async throws -> OCRResult {
        OCRResult(text: "", durationMilliseconds: 0, detectedLanguages: preferredLanguages, usedAIEnhancement: false)
    }

    public func recognizeWithVLM(imageData: Data, modelName: String) async throws -> OCRResult {
        OCRResult(text: "", durationMilliseconds: 0, detectedLanguages: preferredLanguages, usedAIEnhancement: true)
    }
}
