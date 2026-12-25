import Foundation
import ScreenMindCore

// MARK: - 1. Slash Command Filtering (`/`)

public struct AISlashCommandItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let slashKey: String
    public let titleZH: String
    public let titleEN: String
    public let icon: String
    public let prompt: String
    public let isCustom: Bool

    public init(
        id: String,
        slashKey: String,
        titleZH: String,
        titleEN: String,
        icon: String,
        prompt: String,
        isCustom: Bool = false
    ) {
        self.id = id
        self.slashKey = slashKey
        self.titleZH = titleZH
        self.titleEN = titleEN
        self.icon = icon
        self.prompt = prompt
        self.isCustom = isCustom
    }

    public func localizedTitle(for language: AppLanguage) -> String {
        L10n.text(titleZH, titleEN, language: language)
    }
}

public enum AISlashCommandFilter: Sendable {
    /// Extracts the active `/` query only when the composer text starts with `/` and has no newline.
    public static func activeQuery(from composerText: String) -> String? {
        guard composerText.hasPrefix("/"), !composerText.contains("\n") else {
            return nil
        }
        return String(composerText.dropFirst()).trimmingCharacters(in: .whitespaces)
    }

    public static func filter(_ items: [AISlashCommandItem], query: String) -> [AISlashCommandItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return items }
        return items.filter { item in
            item.slashKey.lowercased().contains(q)
                || item.titleZH.lowercased().contains(q)
                || item.titleEN.lowercased().contains(q)
                || item.prompt.lowercased().contains(q)
        }
    }
}

// MARK: - 2. Session-Level AI Persona / System Prompt Presets

public enum AISessionPersona: String, CaseIterable, Identifiable, Codable, Sendable {
    case defaultAssistant = "default"
    case codeExpert = "code_expert"
    case conciseSummary = "concise_summary"
    case translatePolish = "translate_polish"
    case custom = "custom"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .defaultAssistant: "sparkles"
        case .codeExpert: "chevron.left.forwardslash.chevron.right"
        case .conciseSummary: "list.bullet.rectangle"
        case .translatePolish: "character.book.closed"
        case .custom: "slider.horizontal.3"
        }
    }

    public func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .defaultAssistant: L10n.text("默认助手", "Default", language: language)
        case .codeExpert: L10n.text("代码专家", "Code Expert", language: language)
        case .conciseSummary: L10n.text("精炼总结", "Concise", language: language)
        case .translatePolish: L10n.text("翻译润色", "Translate & Polish", language: language)
        case .custom: L10n.text("自定义指令", "Custom", language: language)
        }
    }

    public func localizedSubtitle(for language: AppLanguage) -> String {
        switch self {
        case .defaultAssistant: L10n.text("通用清晰回答，自动结合上下文", "Balanced answers grounded in context", language: language)
        case .codeExpert: L10n.text("直接定位根因，给出可运行代码与边界说明", "Root-cause focused with runnable code", language: language)
        case .conciseSummary: L10n.text("结论先行，用结构化要点提炼关键信息", "Bottom-line first, structured bullets", language: language)
        case .translatePolish: L10n.text("准确直译并润色为自然地道表达", "Accurate translation & natural polishing", language: language)
        case .custom: L10n.text("为当前会话指定专属系统提示词", "Custom system instruction for this chat", language: language)
        }
    }

    public func resolvedSystemInstruction(customPrompt: String) -> String? {
        switch self {
        case .defaultAssistant:
            return nil
        case .codeExpert:
            return "你是一名资深软件工程师。请直接给出根因分析、最简可运行代码与关键边界注意事项，避免冗长客套。"
        case .conciseSummary:
            return "请坚持结论先行，用精炼的结构化要点提炼核心信息、关键数据与可执行下一步，控制在最短清晰篇幅内。"
        case .translatePolish:
            return "你是一名专业双语编辑。请准确传达原意，同时将译文或原文润色为自然、地道、专业的表达，保留专有名词与代码格式。"
        case .custom:
            let trimmed = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
    }
}

// MARK: - 3. Markdown Table Exporter (TSV for Excel/Feishu + Markdown)

public enum MarkdownTableExporter: Sendable {
    public static func toTSV(headers: [String], rows: [[String]]) -> String {
        func sanitizeCell(_ cell: String) -> String {
            cell
                .replacingOccurrences(of: "\t", with: " ")
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespaces)
        }
        var lines: [String] = []
        if !headers.isEmpty {
            lines.append(headers.map(sanitizeCell).joined(separator: "\t"))
        }
        for row in rows {
            let padded = (0..<max(headers.count, row.count)).map { col in
                col < row.count ? sanitizeCell(row[col]) : ""
            }
            lines.append(padded.joined(separator: "\t"))
        }
        return lines.joined(separator: "\n")
    }

    public static func toMarkdown(headers: [String], rows: [[String]]) -> String {
        func escapeCell(_ cell: String) -> String {
            cell
                .replacingOccurrences(of: "|", with: "\\|")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespaces)
        }
        let colCount = max(headers.count, rows.map(\.count).max() ?? 0)
        guard colCount > 0 else { return "" }
        let headerCells = (0..<colCount).map { $0 < headers.count ? escapeCell(headers[$0]) : "" }
        let dividerCells = Array(repeating: "---", count: colCount)
        var lines: [String] = [
            "| " + headerCells.joined(separator: " | ") + " |",
            "| " + dividerCells.joined(separator: " | ") + " |"
        ]
        for row in rows {
            let cells = (0..<colCount).map { $0 < row.count ? escapeCell(row[$0]) : "" }
            lines.append("| " + cells.joined(separator: " | ") + " |")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - 4. Smart Auto-Scroll State Machine

public struct AIChatSmartAutoScrollState: Equatable, Sendable {
    public private(set) var isFollowingBottom: Bool = true
    public private(set) var hasUnreadBelow: Bool = false

    public init(isFollowingBottom: Bool = true, hasUnreadBelow: Bool = false) {
        self.isFollowingBottom = isFollowingBottom
        self.hasUnreadBelow = hasUnreadBelow
    }

    /// Call when the user manually scrolls up away from the bottom of the conversation.
    public mutating func userScrolledAway() {
        isFollowingBottom = false
    }

    /// Call when the viewport reaches the bottom again.
    public mutating func reachedBottom() {
        isFollowingBottom = true
        hasUnreadBelow = false
    }

    /// Call when the user taps the floating `↓ 回到最新` pill or sends a new message.
    public mutating func jumpToBottom() {
        isFollowingBottom = true
        hasUnreadBelow = false
    }

    /// Returns `true` if the UI should scroll to the bottom anchor when new streaming tokens arrive.
    @discardableResult
    public mutating func shouldAutoScrollOnNewDelta() -> Bool {
        if isFollowingBottom {
            hasUnreadBelow = false
            return true
        } else {
            hasUnreadBelow = true
            return false
        }
    }
}

// MARK: - 5. Actionable AI Error Classifier

public enum AIErrorCategory: Equatable, Sendable {
    case authInvalid
    case rateLimited
    case networkOrTimeout
    case contextTooLong
    case imageUnsupported
    case generic
}

public struct AIActionableError: Equatable, Sendable {
    public let category: AIErrorCategory
    public let message: String
    public let canRetry: Bool
    public let canSwitchModel: Bool
    public let canOpenSettings: Bool

    public init(
        category: AIErrorCategory,
        message: String,
        canRetry: Bool,
        canSwitchModel: Bool,
        canOpenSettings: Bool
    ) {
        self.category = category
        self.message = message
        self.canRetry = canRetry
        self.canSwitchModel = canSwitchModel
        self.canOpenSettings = canOpenSettings
    }
}

public enum AIChatErrorClassifier: Sendable {
    public static func classify(_ rawMessage: String, language: AppLanguage = .zhHans) -> AIActionableError {
        let lower = rawMessage.lowercased()

        if lower.contains("tavily") || lower.contains("brave") || lower.contains("searxng")
            || rawMessage.contains("搜索与联网") || rawMessage.contains("联网搜索") {
            return AIActionableError(
                category: .generic,
                message: rawMessage,
                canRetry: true,
                canSwitchModel: false,
                canOpenSettings: true
            )
        }

        if lower.contains("401") || lower.contains("403") || lower.contains("invalid api key")
            || lower.contains("unauthorized") || lower.contains("api key") || rawMessage.contains("密钥") {
            return AIActionableError(
                category: .authInvalid,
                message: L10n.text(
                    "鉴权失败或未配置 API Key，请前往模型设置检查密钥与权限。",
                    "Authentication failed or API key missing. Check your provider key in Settings.",
                    language: language
                ),
                canRetry: false,
                canSwitchModel: true,
                canOpenSettings: true
            )
        }

        if lower.contains("429") || lower.contains("rate limit") || lower.contains("throttl")
            || lower.contains("quota") || rawMessage.contains("限流") {
            return AIActionableError(
                category: .rateLimited,
                message: L10n.text(
                    "触发接口限流 (429) 或额度受限，可稍后重试或切换其他模型。",
                    "Rate limited (429) or quota exceeded. Retry shortly or switch models.",
                    language: language
                ),
                canRetry: true,
                canSwitchModel: true,
                canOpenSettings: false
            )
        }

        if lower.contains("context length") || lower.contains("maximum context") || lower.contains("too many tokens")
            || lower.contains("token limit") || rawMessage.contains("上下文") {
            return AIActionableError(
                category: .contextTooLong,
                message: L10n.text(
                    "上下文超出当前模型长度上限，可移除部分附件或切换更大上下文模型。",
                    "Context exceeds this model's limit. Remove some context chips or switch to a larger-context model.",
                    language: language
                ),
                canRetry: false,
                canSwitchModel: true,
                canOpenSettings: false
            )
        }

        if lower.contains("image") && (lower.contains("not support") || lower.contains("unsupported") || lower.contains("vision") || lower.contains("multimodal")) {
            return AIActionableError(
                category: .imageUnsupported,
                message: L10n.text(
                    "当前模型不支持图片输入，请移除截图芯片或切换多模态视觉模型。",
                    "This model does not support image input. Remove the screenshot chip or switch to a vision model.",
                    language: language
                ),
                canRetry: false,
                canSwitchModel: true,
                canOpenSettings: false
            )
        }

        if lower.contains("timed out") || lower.contains("timeout") || lower.contains("network")
            || lower.contains("connection") || lower.contains("offline") || rawMessage.contains("超时") {
            return AIActionableError(
                category: .networkOrTimeout,
                message: L10n.text(
                    "网络连接异常或请求超时，请检查网络或代理后重试。",
                    "Network error or request timed out. Check your connection and retry.",
                    language: language
                ),
                canRetry: true,
                canSwitchModel: false,
                canOpenSettings: true
            )
        }

        return AIActionableError(
            category: .generic,
            message: rawMessage,
            canRetry: true,
            canSwitchModel: true,
            canOpenSettings: true
        )
    }
}

// MARK: - 6. History Search, Markdown Export & Edit-Resend Truncation

public struct AIHistoryMessageExportItem: Equatable, Sendable {
    public let role: AIMessageRole
    public let content: String
    public let createdAt: Date

    public init(role: AIMessageRole, content: String, createdAt: Date = Date()) {
        self.role = role
        self.content = content
        self.createdAt = createdAt
    }
}

public enum AIChatHistoryExporter: Sendable {
    public static func exportMarkdown(
        title: String,
        messages: [AIHistoryMessageExportItem],
        language: AppLanguage = .zhHans
    ) -> String {
        let heading = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? L10n.text("ScreenMind AI 对话记录", "ScreenMind AI Conversation", language: language)
            : title.trimmingCharacters(in: .whitespacesAndNewlines)

        var sections: [String] = ["# \(heading)"]
        for msg in messages {
            let roleHeader: String
            switch msg.role {
            case .user:
                roleHeader = L10n.text("## 用户", "## User", language: language)
            case .assistant:
                roleHeader = L10n.text("## AI 助手", "## Assistant", language: language)
            case .system:
                roleHeader = L10n.text("## 系统", "## System", language: language)
            case .tool:
                roleHeader = L10n.text("## 工具", "## Tool", language: language)
            }
            sections.append("\(roleHeader)\n\n\(msg.content)")
        }
        return sections.joined(separator: "\n\n---\n\n") + "\n"
    }

    /// Truncates a message list to everything strictly BEFORE `targetID` for Edit & Resend.
    public static func prefixBefore<T: Identifiable>(messages: [T], targetID: T.ID) -> [T]? {
        guard let idx = messages.firstIndex(where: { $0.id == targetID }) else {
            return nil
        }
        return Array(messages.prefix(idx))
    }
}

// MARK: - 7. Safe Dropped Text/Code File Reader

public enum AIDroppedFilePayload: Equatable, Sendable {
    case image(fileName: String, data: Data)
    case textFile(fileName: String, content: String, wasTruncated: Bool)
}

public enum AIDroppedFileLoader: Sendable {
    public static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "gif", "heic", "tiff", "tif", "bmp"
    ]
    public static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "json", "yaml", "yml", "toml", "xml", "csv", "tsv", "log",
        "swift", "py", "js", "ts", "tsx", "jsx", "go", "rs", "java", "kt", "c", "cpp", "h", "hpp",
        "rb", "php", "sh", "zsh", "bash", "sql", "html", "css", "scss", "env", "ini", "conf", "diff"
    ]

    public static func load(url: URL, maxTextChars: Int = 12_000) -> AIDroppedFilePayload? {
        let ext = url.pathExtension.lowercased()
        let name = url.lastPathComponent

        if imageExtensions.contains(ext) {
            guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
            return .image(fileName: name, data: data)
        }

        if textExtensions.contains(ext) || ext.isEmpty {
            guard let rawData = try? Data(contentsOf: url), rawData.count <= 2_000_000 else { return nil }
            guard let rawText = String(data: rawData, encoding: .utf8) else { return nil }
            if rawText.count > maxTextChars {
                let head = String(rawText.prefix(maxTextChars))
                let omitted = rawText.count - maxTextChars
                return .textFile(
                    fileName: name,
                    content: "\(head)\n\n… [已截断 \(omitted) 字符]",
                    wasTruncated: true
                )
            }
            return .textFile(fileName: name, content: rawText, wasTruncated: false)
        }
        return nil
    }
}

// MARK: - 8. Inline XML / JSON `<tool_call>` Fallback Parser (Qwen3 / Hermes / Ollama)

public struct InlineToolCallParseResult: Equatable, Sendable {
    public let cleanedText: String
    public let toolCalls: [AIToolCallRequest]

    public init(cleanedText: String, toolCalls: [AIToolCallRequest]) {
        self.cleanedText = cleanedText
        self.toolCalls = toolCalls
    }
}

public enum InlineToolCallParser: Sendable {
    /// Extracts `<tool_call>...</tool_call>` blocks emitted as plain text by Qwen3 XML or Hermes JSON models,
    /// returning both the cleaned user-facing text and structured `AIToolCallRequest` values.
    public static func extract(from text: String) -> InlineToolCallParseResult {
        guard text.contains("<tool_call>") else {
            return InlineToolCallParseResult(cleanedText: text, toolCalls: [])
        }
        guard let blockRegex = try? NSRegularExpression(
            pattern: "<tool_call>([\\s\\S]*?)</tool_call>",
            options: [.caseInsensitive]
        ) else {
            return InlineToolCallParseResult(cleanedText: text, toolCalls: [])
        }

        let nsText = text as NSString
        let matches = blockRegex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else {
            return InlineToolCallParseResult(cleanedText: text, toolCalls: [])
        }

        var calls: [AIToolCallRequest] = []
        for (idx, match) in matches.enumerated() {
            guard match.numberOfRanges >= 2 else { continue }
            let inner = nsText.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if let call = parseSingleBlock(inner, index: idx) {
                calls.append(call)
            }
        }

        guard !calls.isEmpty else {
            return InlineToolCallParseResult(cleanedText: text, toolCalls: [])
        }

        let cleaned = blockRegex.stringByReplacingMatches(
            in: text,
            range: NSRange(location: 0, length: nsText.length),
            withTemplate: ""
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)

        return InlineToolCallParseResult(cleanedText: cleaned, toolCalls: calls)
    }

    private static func parseSingleBlock(_ inner: String, index: Int) -> AIToolCallRequest? {
        let callID = "inline_call_\(index + 1)_\(UUID().uuidString.prefix(6))"

        // Format A: Qwen3 XML `<function=NAME> <parameter=KEY>VALUE</parameter> ... </function>`
        if let fnRegex = try? NSRegularExpression(
            pattern: "<function\\s*=\\s*([^>\\s]+)\\s*>([\\s\\S]*?)</function>",
            options: [.caseInsensitive]
        ) {
            let nsInner = inner as NSString
            if let fnMatch = fnRegex.firstMatch(in: inner, range: NSRange(location: 0, length: nsInner.length)),
               fnMatch.numberOfRanges >= 3 {
                let fnName = nsInner.substring(with: fnMatch.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                let fnBody = nsInner.substring(with: fnMatch.range(at: 2))
                var args: [String: Any] = [:]

                if let paramRegex = try? NSRegularExpression(
                    pattern: "<parameter\\s*=\\s*([^>\\s]+)\\s*>([\\s\\S]*?)</parameter>",
                    options: [.caseInsensitive]
                ) {
                    let nsBody = fnBody as NSString
                    let paramMatches = paramRegex.matches(in: fnBody, range: NSRange(location: 0, length: nsBody.length))
                    for p in paramMatches where p.numberOfRanges >= 3 {
                        let key = nsBody.substring(with: p.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                        let rawVal = nsBody.substring(with: p.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
                        if let valData = rawVal.data(using: .utf8),
                           let parsedJSON = try? JSONSerialization.jsonObject(with: valData, options: [.fragmentsAllowed]) {
                            args[key] = parsedJSON
                        } else {
                            args[key] = rawVal
                        }
                    }
                }

                let argsJSON: String
                if let data = try? JSONSerialization.data(withJSONObject: args, options: [.sortedKeys]),
                   let str = String(data: data, encoding: .utf8) {
                    argsJSON = str
                } else {
                    argsJSON = "{}"
                }
                return AIToolCallRequest(id: callID, name: fnName, argumentsJSON: argsJSON)
            }
        }

        // Format B: Hermes / Qwen2.5 JSON `{"name": "...", "arguments": {...}}`
        if let data = inner.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let name = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !name.isEmpty {
            let argsJSON: String
            if let argsStr = obj["arguments"] as? String {
                argsJSON = argsStr
            } else if let argsObj = obj["arguments"],
                      let argsData = try? JSONSerialization.data(withJSONObject: argsObj, options: [.sortedKeys]),
                      let str = String(data: argsData, encoding: .utf8) {
                argsJSON = str
            } else {
                argsJSON = "{}"
            }
            return AIToolCallRequest(id: callID, name: name, argumentsJSON: argsJSON)
        }

        return nil
    }
}
