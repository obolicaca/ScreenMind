import Foundation
import ScreenMindCore

public enum TranslationStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case technical
    case natural
    case academic

    public var id: String { rawValue }

    public var displayName: String {
        localizedDisplayName(for: .zhHans)
    }

    public func localizedDisplayName(for language: AppLanguage) -> String {
        switch self {
        case .technical: L10n.text("技术文档 · 精准直白", "Technical · Accurate & Direct", language: language)
        case .natural: L10n.text("地道润色 · 自然流畅", "Natural · Idiomatic & Smooth", language: language)
        case .academic: L10n.text("学术严谨 · 专业规范", "Academic · Formal & Precise", language: language)
        }
    }

    public var promptGuidance: String {
        switch self {
        case .technical:
            "保持技术术语准确、语句简洁直白；保留代码标识符、命令、API 名称、文件路径与 Markdown/代码块格式不做多余改写。"
        case .natural:
            "译文表达地道自然、流畅易读，贴合目标语言的母语习惯，同时完整传达原文信息与语气。"
        case .academic:
            "措辞严谨、正式、客观，遵循学术论文与专业文献规范，保留公式、引用标记与专业术语一致性。"
        }
    }

    public static func from(settingValue: String) -> TranslationStyle {
        if let direct = TranslationStyle(rawValue: settingValue) {
            return direct
        }
        if settingValue.contains("学术") || settingValue.lowercased().contains("academic") {
            return .academic
        }
        if settingValue.contains("地道") || settingValue.contains("自然") || settingValue.lowercased().contains("natural") {
            return .natural
        }
        return .technical
    }
}

/// Streaming bilingual & multi-language translation service built on Layer-1 `AIModelStreaming`.
public struct TranslationService: Sendable {
    private let streamer: any AIModelStreaming

    public init(streamer: any AIModelStreaming) {
        self.streamer = streamer
    }

    public init(gateway: ProviderGateway) {
        self.streamer = gateway
    }

    public func streamTranslate(
        text: String,
        sourceLanguage: String = "自动检测",
        targetLanguage: String = "简体中文",
        style: TranslationStyle = .technical,
        config: AIProviderConfig
    ) -> AsyncThrowingStream<ProviderStreamEvent, Error> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return AsyncThrowingStream { continuation in
                continuation.finish()
            }
        }

        let messages = Self.buildMessages(
            text: text,
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage,
            style: style
        )
        return streamer.streamChat(config: config, messages: messages, tools: [])
    }

    public static func buildMessages(
        text: String,
        sourceLanguage: String,
        targetLanguage: String,
        style: TranslationStyle
    ) -> [AIMessage] {
        let sourceClause: String
        let trimmedSource = sourceLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedSource.isEmpty || trimmedSource == "自动检测" || trimmedSource.lowercased() == "auto" {
            sourceClause = "自动识别源语言"
        } else {
            sourceClause = "将 \(trimmedSource) 翻译"
        }

        let systemPrompt = """
        你是一名专业翻译助手。请\(sourceClause)为「\(targetLanguage)」。
        翻译风格：\(style.displayName) — \(style.promptGuidance)
        要求：
        1. 保留原文的段落层级、列表、表格、公式与 Markdown 代码块结构；
        2. 仅输出译文本身，不要添加任何寒暄、解释或多余前缀。
        """

        return [
            AIMessage(role: .system, content: systemPrompt),
            AIMessage(role: .user, content: text)
        ]
    }

    public static func swappedLanguages(
        source: String,
        target: String
    ) -> (source: String, target: String) {
        let trimmedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTarget = target.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedSource.isEmpty || trimmedSource == "自动检测" || trimmedSource.lowercased() == "auto" {
            let nextTarget = (trimmedTarget == "English" || trimmedTarget == "英文") ? "简体中文" : "English"
            return (source: trimmedTarget.isEmpty ? "简体中文" : trimmedTarget, target: nextTarget)
        }
        return (source: trimmedTarget, target: trimmedSource)
    }
}
