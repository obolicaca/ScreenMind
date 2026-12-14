import Foundation
import ScreenMindCore
import ScreenMindStorage

public enum AIProviderKind: String, CaseIterable, Codable, Sendable {
    case openAI
    case claude
    case gemini
    case openAICompatible
    case ollama
    case lmStudio
}

public struct AIStreamChunk: Equatable, Sendable {
    public let deltaText: String
    public let isFinished: Bool

    public init(deltaText: String, isFinished: Bool = false) {
        self.deltaText = deltaText
        self.isFinished = isFinished
    }
}

public protocol AIProvider: Sendable {
    var kind: AIProviderKind { get }
    var modelName: String { get }
}
