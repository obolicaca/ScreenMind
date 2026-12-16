import Foundation
import ScreenMindCore

/// High-precision streaming VLM OCR service converting complex screenshots (LaTeX formulas, tables,
/// multi-column documents, code snippets) into clean Markdown without conversational filler.
public struct VLMOCRService: Sendable {
    public static let systemPrompt = """
    You are a high-precision OCR transcription engine.
    Transcribe ALL visible text and structure from the image into clean GitHub-Flavored Markdown:
    - Render mathematical formulas with LaTeX (`$...$` inline, `$$...$$` display).
    - Render tables as clean Markdown tables preserving every cell.
    - Wrap source code or terminal logs in fenced code blocks with the appropriate language tag.
    - Preserve original language, punctuation, and logical reading order.
    - Output ONLY the transcribed Markdown content. Do NOT add introductions, explanations, or commentary.
    """

    private let streamer: any AIModelStreaming

    public init(streamer: any AIModelStreaming) {
        self.streamer = streamer
    }

    public init(gateway: ProviderGateway) {
        self.streamer = gateway
    }

    public func streamRecognizeMarkdown(
        imagePNGData: Data,
        config: AIProviderConfig
    ) -> AsyncThrowingStream<ProviderStreamEvent, Error> {
        guard !imagePNGData.isEmpty else {
            return AsyncThrowingStream { continuation in
                continuation.finish(throwing: ScreenMindError.invalidImageData)
            }
        }

        let messages = [
            AIMessage(role: .system, content: Self.systemPrompt),
            AIMessage(
                role: .user,
                content: "请精准识别并还原这张图片中的所有文字、公式、表格与代码为干净的 Markdown。",
                imagePNGData: imagePNGData
            )
        ]

        return streamer.streamChat(config: config, messages: messages, tools: [])
    }
}
