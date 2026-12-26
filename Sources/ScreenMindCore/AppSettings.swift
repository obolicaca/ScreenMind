import Foundation

public enum ExportSaveMode: String, CaseIterable, Codable, Sendable {
    case defaultDirectory = "default_directory"
    case askEveryTime = "ask_every_time"

    public var displayName: String {
        localizedDisplayName(for: .zhHans)
    }

    public func localizedDisplayName(for language: AppLanguage) -> String {
        switch self {
        case .defaultDirectory: L10n.text("一键存至默认路径（点 ▾ 可自选）", "Save to Default Folder (▾ to choose)", language: language)
        case .askEveryTime: L10n.text("每次弹出 macOS 路径窗口选择", "Ask Location Every Time", language: language)
        }
    }
}

public enum ExportCategory: String, CaseIterable, Codable, Sendable {
    case screenshot
    case recording
    case ocrText

    public var displayName: String {
        localizedDisplayName(for: .zhHans)
    }

    public func localizedDisplayName(for language: AppLanguage) -> String {
        switch self {
        case .screenshot: L10n.text("截图", "Screenshots", language: language)
        case .recording: L10n.text("录屏与 GIF", "Recordings & GIF", language: language)
        case .ocrText: L10n.text("OCR 与文本", "OCR & Text", language: language)
        }
    }

    public var initialDefaultDirectoryURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch self {
        case .screenshot:
            return home.appendingPathComponent("Pictures/ScreenMind", isDirectory: true)
        case .recording:
            return home.appendingPathComponent("Movies/ScreenMind", isDirectory: true)
        case .ocrText:
            return home.appendingPathComponent("Documents/ScreenMind", isDirectory: true)
        }
    }

    public var initialDefaultDisplayPath: String {
        switch self {
        case .screenshot: "~/Pictures/ScreenMind/"
        case .recording: "~/Movies/ScreenMind/"
        case .ocrText: "~/Documents/ScreenMind/"
        }
    }
}

public enum ClipboardInitialLayout: String, CaseIterable, Codable, Sendable {
    case slimList = "slim_list"
    case splitPreview = "split_preview"

    public var displayName: String {
        localizedDisplayName(for: .zhHans)
    }

    public func localizedDisplayName(for language: AppLanguage) -> String {
        switch self {
        case .slimList: L10n.text("极简单栏列表（480pt）", "Compact List (480pt)", language: language)
        case .splitPreview: L10n.text("1:1 等宽双栏预览（960pt）", "1:1 Split Preview (960pt)", language: language)
        }
    }
}

public enum ClipboardSortOrder: String, CaseIterable, Codable, Sendable {
    case addedTime = "added_time"
    case recentUsed = "recent_used"

    public func shortLabel(for language: AppLanguage) -> String {
        switch self {
        case .addedTime: L10n.text("加入时间", "Added", language: language)
        case .recentUsed: L10n.text("最近使用", "Recent", language: language)
        }
    }

    public func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .addedTime: L10n.text("按加入时间", "Date Added", language: language)
        case .recentUsed: L10n.text("按最近使用", "Recently Used", language: language)
        }
    }

    public func localizedSubtitle(for language: AppLanguage) -> String {
        switch self {
        case .addedTime: L10n.text("按首次加入时间排列，点击不移动", "Fixed order by time added", language: language)
        case .recentUsed: L10n.text("点击条目后实时置顶到第一位", "Moves clicked item to top live", language: language)
        }
    }
}

public enum MaskBlurStyle: String, CaseIterable, Codable, Sendable {
    case frostedGaussian = "frosted_gaussian"
    case pixelMosaic = "pixel_mosaic"

    public var displayName: String {
        localizedDisplayName(for: .zhHans)
    }

    public func localizedDisplayName(for language: AppLanguage) -> String {
        switch self {
        case .frostedGaussian: L10n.text("高斯模糊", "Gaussian Blur", language: language)
        case .pixelMosaic: L10n.text("像素马赛克", "Pixel Mosaic", language: language)
        }
    }
}

public enum VoiceInputEngineKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case appleSpeech = "apple_speech"
    case openAIWhisper = "openai_whisper"

    public var id: String { rawValue }

    public func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .appleSpeech:
            L10n.text("Apple 原生语音识别（实时流式）", "Apple Speech (Live Streaming)", language: language)
        case .openAIWhisper:
            L10n.text("云端 Whisper / OpenAI 兼容接口", "Cloud Whisper / OpenAI Compatible", language: language)
        }
    }

    public func localizedBadge(for language: AppLanguage) -> String {
        switch self {
        case .appleSpeech:
            L10n.text("Apple 实时", "Apple Live", language: language)
        case .openAIWhisper:
            "Whisper"
        }
    }
}

public struct VoiceInputLocaleOption: Identifiable, Equatable, Sendable {
    public let id: String
    public let titleZh: String
    public let titleEn: String
    /// ISO-639-1 language hint for Whisper `/audio/transcriptions` (`nil` = auto-detect).
    public let whisperLanguageCode: String?

    public func localizedTitle(for language: AppLanguage) -> String {
        L10n.text(titleZh, titleEn, language: language)
    }

    public static let allOptions: [VoiceInputLocaleOption] = [
        VoiceInputLocaleOption(id: "zh-CN", titleZh: "简体中文（普通话）", titleEn: "Chinese (Mandarin)", whisperLanguageCode: "zh"),
        VoiceInputLocaleOption(id: "en-US", titleZh: "English (US)", titleEn: "English (US)", whisperLanguageCode: "en"),
        VoiceInputLocaleOption(id: "zh-HK", titleZh: "中文（粤语）", titleEn: "Chinese (Cantonese)", whisperLanguageCode: "zh"),
        VoiceInputLocaleOption(id: "zh-TW", titleZh: "繁體中文（台灣）", titleEn: "Chinese (Traditional)", whisperLanguageCode: "zh"),
        VoiceInputLocaleOption(id: "ja-JP", titleZh: "日本語", titleEn: "Japanese", whisperLanguageCode: "ja"),
        VoiceInputLocaleOption(id: "ko-KR", titleZh: "한국어", titleEn: "Korean", whisperLanguageCode: "ko"),
        VoiceInputLocaleOption(id: "auto", titleZh: "跟随系统 / 自动检测", titleEn: "System / Auto-Detect", whisperLanguageCode: nil)
    ]

    public static func whisperLanguageCode(for localeID: String) -> String? {
        if let option = allOptions.first(where: { $0.id == localeID }) {
            return option.whisperLanguageCode
        }
        let lower = localeID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty, lower != "auto" else { return nil }
        return lower.split(separator: "-").first.map(String.init)
    }
}

public struct CustomSearchEngineTemplate: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var name: String
    /// URL template containing `{query}`, e.g. `"https://docs.swift.org/search?q={query}"`.
    public var urlTemplate: String

    public init(id: UUID = UUID(), name: String, urlTemplate: String) {
        self.id = id
        self.name = name
        self.urlTemplate = urlTemplate
    }
}

public enum WebSearchEngineKind: String, Codable, Equatable, Sendable {
    case builtInWeb
    case customWeb
    case tavilyAPI
    case perplexityAPI
    case braveAPI
    case searxng
    case mcpSearch

    public var requiresAPIKey: Bool {
        switch self {
        case .tavilyAPI, .perplexityAPI, .braveAPI:
            return true
        case .builtInWeb, .customWeb, .searxng, .mcpSearch:
            return false
        }
    }

    public var keychainBackendID: String? {
        switch self {
        case .tavilyAPI: return "tavily"
        case .perplexityAPI: return "perplexitySonar"
        case .braveAPI: return "brave"
        default: return nil
        }
    }

    public func badgeLabel(for language: AppLanguage) -> String {
        switch self {
        case .builtInWeb: L10n.text("免 Key", "No Key", language: language)
        case .customWeb: L10n.text("自定义", "Custom", language: language)
        case .tavilyAPI, .perplexityAPI, .braveAPI: "API"
        case .searxng: L10n.text("自托管", "Self-Hosted", language: language)
        case .mcpSearch: "MCP"
        }
    }
}

/// Unified search engine configuration shared by both AI multi-engine search
/// and left-pane selection search. Supports reordering, per-engine toggles, custom `when` hints,
/// custom DOM `extract({ document, query })` scripts, as well as API / SearXNG / MCP providers.
public struct WebSearchEngineItem: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public var name: String
    public var urlTemplate: String
    public var whenHint: String
    /// Empty string for built-in engines means "use built-in default extraction script".
    public var extractScript: String
    public var isEnabled: Bool
    public var isBuiltIn: Bool
    public var isVertical: Bool
    public var kind: WebSearchEngineKind

    public init(
        id: String,
        name: String,
        urlTemplate: String,
        whenHint: String = "",
        extractScript: String = "",
        isEnabled: Bool = true,
        isBuiltIn: Bool = false,
        isVertical: Bool = false,
        kind: WebSearchEngineKind? = nil
    ) {
        self.id = id
        self.name = name
        self.urlTemplate = urlTemplate
        self.whenHint = whenHint
        self.extractScript = extractScript
        self.isEnabled = isEnabled
        self.isBuiltIn = isBuiltIn
        self.isVertical = isVertical
        self.kind = kind ?? (isBuiltIn ? .builtInWeb : .customWeb)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, urlTemplate, whenHint, extractScript, isEnabled, isBuiltIn, isVertical, kind
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        urlTemplate = try c.decodeIfPresent(String.self, forKey: .urlTemplate) ?? ""
        whenHint = try c.decodeIfPresent(String.self, forKey: .whenHint) ?? ""
        extractScript = try c.decodeIfPresent(String.self, forKey: .extractScript) ?? ""
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        isBuiltIn = try c.decodeIfPresent(Bool.self, forKey: .isBuiltIn) ?? false
        isVertical = try c.decodeIfPresent(Bool.self, forKey: .isVertical) ?? false
        if let decodedKind = try c.decodeIfPresent(WebSearchEngineKind.self, forKey: .kind) {
            kind = decodedKind
        } else {
            switch id {
            case "tavily": kind = .tavilyAPI
            case "perplexitySonar": kind = .perplexityAPI
            case "braveAPI": kind = .braveAPI
            case "searxng": kind = .searxng
            case "mcpSearch": kind = .mcpSearch
            default: kind = isBuiltIn ? .builtInWeb : .customWeb
            }
        }
    }

    public var displayDomain: String {
        switch kind {
        case .tavilyAPI: return "api.tavily.com"
        case .perplexityAPI: return "api.perplexity.ai"
        case .braveAPI: return "api.search.brave.com"
        case .mcpSearch: return "mcp://enabled-servers"
        case .searxng:
            let trimmed = urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "http://127.0.0.1:8080" : trimmed
        case .builtInWeb, .customWeb:
            let sample = urlTemplate.replacingOccurrences(of: "{query}", with: "test")
            guard let host = URL(string: sample)?.host?.lowercased() else { return urlTemplate }
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
    }

    public static let defaultProviderEngines: [WebSearchEngineItem] = [
        WebSearchEngineItem(
            id: "tavily",
            name: "Tavily AI Search",
            urlTemplate: "https://api.tavily.com/search",
            whenHint: "AI 摘要与高质量网页检索（需 API Key）",
            isEnabled: false,
            isBuiltIn: true,
            isVertical: false,
            kind: .tavilyAPI
        ),
        WebSearchEngineItem(
            id: "perplexitySonar",
            name: "Perplexity Sonar",
            urlTemplate: "https://api.perplexity.ai/chat/completions",
            whenHint: "深度综述检索（需 API Key）",
            isEnabled: false,
            isBuiltIn: true,
            isVertical: false,
            kind: .perplexityAPI
        ),
        WebSearchEngineItem(
            id: "braveAPI",
            name: "Brave Search API",
            urlTemplate: "https://api.search.brave.com/res/v1/web/search",
            whenHint: "官方 API 检索（需 API Key）",
            isEnabled: false,
            isBuiltIn: true,
            isVertical: false,
            kind: .braveAPI
        ),
        WebSearchEngineItem(
            id: "searxng",
            name: "SearXNG",
            urlTemplate: "http://127.0.0.1:8080",
            whenHint: "本地或自建元搜索引擎",
            isEnabled: false,
            isBuiltIn: true,
            isVertical: false,
            kind: .searxng
        ),
        WebSearchEngineItem(
            id: "mcpSearch",
            name: "MCP 搜索工具",
            urlTemplate: "",
            whenHint: "复用已挂载的 MCP 搜索服务",
            isEnabled: false,
            isBuiltIn: true,
            isVertical: false,
            kind: .mcpSearch
        )
    ]

    public static let defaultGeneralEngines: [WebSearchEngineItem] = [
        WebSearchEngineItem(
            id: "bing",
            name: "Bing",
            urlTemplate: "https://www.bing.com/search?q={query}",
            whenHint: "",
            isEnabled: true,
            isBuiltIn: true,
            isVertical: false,
            kind: .builtInWeb
        ),
        WebSearchEngineItem(
            id: "google",
            name: "Google",
            urlTemplate: "https://www.google.com/search?q={query}",
            whenHint: "",
            isEnabled: true,
            isBuiltIn: true,
            isVertical: false,
            kind: .builtInWeb
        ),
        WebSearchEngineItem(
            id: "baidu",
            name: "百度",
            urlTemplate: "https://www.baidu.com/s?wd={query}",
            whenHint: "中文查询",
            isEnabled: true,
            isBuiltIn: true,
            isVertical: false,
            kind: .builtInWeb
        ),
        WebSearchEngineItem(
            id: "duckduckgo",
            name: "DuckDuckGo",
            urlTemplate: "https://html.duckduckgo.com/html/?q={query}",
            whenHint: "",
            isEnabled: true,
            isBuiltIn: true,
            isVertical: false,
            kind: .builtInWeb
        ),
        WebSearchEngineItem(
            id: "brave",
            name: "Brave",
            urlTemplate: "https://search.brave.com/search?q={query}",
            whenHint: "",
            isEnabled: true,
            isBuiltIn: true,
            isVertical: false,
            kind: .builtInWeb
        )
    ] + defaultVerticalEngines + defaultProviderEngines

    public static let defaultVerticalEngines: [WebSearchEngineItem] = [
        WebSearchEngineItem(
            id: "so360",
            name: "360 搜索",
            urlTemplate: "https://www.so.com/s?q={query}",
            whenHint: "中文补充回退",
            isEnabled: true,
            isBuiltIn: true,
            isVertical: true
        ),
        WebSearchEngineItem(
            id: "wechat",
            name: "搜狗微信",
            urlTemplate: "https://weixin.sogou.com/weixin?type=2&query={query}",
            whenHint: "微信公众号文章",
            isEnabled: true,
            isBuiltIn: true,
            isVertical: true
        ),
        WebSearchEngineItem(
            id: "zhihu",
            name: "知乎",
            urlTemplate: "https://www.zhihu.com/search?q={query}&type=content",
            whenHint: "知乎问答与专栏",
            isEnabled: true,
            isBuiltIn: true,
            isVertical: true
        ),
        WebSearchEngineItem(
            id: "toutiao",
            name: "今日头条",
            urlTemplate: "https://so.toutiao.com/search?keyword={query}",
            whenHint: "今日头条资讯",
            isEnabled: true,
            isBuiltIn: true,
            isVertical: true
        )
    ]
}

/// Non-sensitive application preferences persisted to UserDefaults.
/// Secrets (API keys, MCP tokens) are strictly stored in `KeychainStore` and NEVER placed here.
public struct AppSettings: Equatable, Codable, Sendable {
    #if DEBUG
    public static let defaultAIProviderIDForBuild = "openAICompatible"
    public static let defaultAIModelNameForBuild = "openai/gpt-4o"
    public static let defaultCustomAIBaseURLForBuild = "http://127.0.0.1:8000/v1"
    public static let defaultVLMModelNameForBuild = "openai/gpt-4o"
    #else
    public static let defaultAIProviderIDForBuild = "openAICompatible"
    public static let defaultAIModelNameForBuild = ""
    public static let defaultCustomAIBaseURLForBuild = ""
    public static let defaultVLMModelNameForBuild = ""
    #endif

    // 1. 外观与主题
    public var theme: AppTheme = .appleMonochrome
    public var logoStyle: AppLogoStyle = .sFlowFlame
    public var liquidCrystalReadingMode: GlassReadingSurfaceMode = .pureGlass
    public var language: AppLanguage = .zhHans
    public var syncIconWithTheme: Bool = true
    public var launchAtLogin: Bool = true
    public var rememberWindowGeometry: Bool = true

    public var resolvedPalette: ThemePalette {
        // Liquid Crystal always uses unified frosted glass (`.pureGlass`); Soft White Card option has been retired.
        theme.palette(readingMode: .pureGlass)
    }

    // 2. 大模型（非敏感配置，API Key 走 KeychainStore；DEBUG 隔离遵循 ADR-0004）
    public var defaultAIProviderID: String = AppSettings.defaultAIProviderIDForBuild
    public var defaultAIModelName: String = AppSettings.defaultAIModelNameForBuild
    public var customAIBaseURL: String = AppSettings.defaultCustomAIBaseURLForBuild
    public var providerBaseURLs: [String: String] = [:]
    public var providerDefaultModels: [String: String] = [:]
    public var activeWindowAIOnlyFrontmost: Bool = true
    public var enableAIStreaming: Bool = true

    // 3. MCP 扩展
    public var confirmBeforeWriteMCPTool: Bool = true
    public var enabledMCPServerNames: [String] = []

    // 4. OCR 与翻译
    public var autoCopyAfterOCR: Bool = true
    public var mergeOCRLineBreaksByDefault: Bool = false
    public var defaultVLMModelName: String = AppSettings.defaultVLMModelNameForBuild
    public var defaultTranslateSourceLanguage: String = "自动检测"
    public var defaultTranslateTarget: String = "简体中文"
    public var defaultTranslateStyle: String = "技术文档 · 精准直白"

    // 5. 搜索与联网
    public var defaultAISearchBackend: String = "builtInBrowser"
    public var searxngBaseURL: String = "http://127.0.0.1:8080"
    public var aiWebSearchEnabledByDefault: Bool = false
    public var includeSearchCitations: Bool = true
    public var enableChineseVerticalSearchRouting: Bool = true
    public var webSearchEngines: [WebSearchEngineItem] = WebSearchEngineItem.defaultGeneralEngines
    public var verticalSearchEngines: [WebSearchEngineItem] = WebSearchEngineItem.defaultVerticalEngines
    public var customSearchEngines: [CustomSearchEngineTemplate] = []

    // 5B. 语音输入（非敏感配置；独立 Whisper API Key 存 KeychainStore .voiceAPIKey）
    public var voiceInputEngine: VoiceInputEngineKind = .appleSpeech
    public var voiceInputLocaleID: String = "zh-CN"
    public var voicePreferOnDevice: Bool = true
    public var voiceAutoSendAfterRecognition: Bool = false
    public var voiceAutoStopSilenceSeconds: Double = 2.5
    public var voicePreferredMicrophoneUID: String?
    public var voiceWhisperReuseAIProvider: Bool = true
    public var voiceWhisperBaseURL: String = "https://api.openai.com/v1"
    public var voiceWhisperModelName: String = "whisper-1"

    // 6. 截图与录制 + 双模式本地导出路径
    public var completeActionPinAndCopy: Bool = true
    public var defaultMaskStyle: MaskBlurStyle = .frostedGaussian
    public var enablePinSpaceInlineEdit: Bool = true
    public var exportSaveMode: ExportSaveMode = .defaultDirectory
    public var customScreenshotDirectoryPath: String?
    public var customRecordingDirectoryPath: String?
    public var customOCRDirectoryPath: String?
    public var defaultRecordingFormat: String = "MP4 · H.264（全平台兼容）"
    public var defaultRecordingFPS: Int = 60
    public var captureSystemAudioByDefault: Bool = true

    // 7. 剪贴板与隐私
    public var clipboardInitialLayout: ClipboardInitialLayout = .slimList
    public var clipboardSingleClickCopies: Bool = true
    public var clipboardSortOrder: ClipboardSortOrder = .addedTime
    public var clipboardBackgroundImageOCR: Bool = true
    public var clipboardRetentionDays: Int = 30
    public var clipboardMaxItems: Int = 1000
    public var ignoredBundleIDs: [String] = [
        "com.agilebits.onepassword7",
        "com.1password.1password",
        "com.bitwarden.desktop",
        "org.keepassxc.keepassxc",
        "com.apple.keychainaccess"
    ]

    // 8. 自定义全局快捷键（key 为 HotkeyAction.rawValue，缺省则回退默认热键）
    public var customHotkeys: [String: KeyCombo] = [:]

    // 8. 双栏窗口几何记忆
    public var splitWindowRatio: Double = 0.5
    public var splitWindowWidth: Double = 1080
    public var splitWindowHeight: Double = 700

    public init() {}

    public init(from decoder: Decoder) throws {
        let defaults = AppSettings()
        let c = try decoder.container(keyedBy: CodingKeys.self)

        theme = try c.decodeIfPresent(AppTheme.self, forKey: .theme) ?? defaults.theme
        logoStyle = try c.decodeIfPresent(AppLogoStyle.self, forKey: .logoStyle) ?? defaults.logoStyle
        liquidCrystalReadingMode = try c.decodeIfPresent(GlassReadingSurfaceMode.self, forKey: .liquidCrystalReadingMode) ?? defaults.liquidCrystalReadingMode
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? defaults.language
        syncIconWithTheme = try c.decodeIfPresent(Bool.self, forKey: .syncIconWithTheme) ?? defaults.syncIconWithTheme
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? defaults.launchAtLogin
        rememberWindowGeometry = try c.decodeIfPresent(Bool.self, forKey: .rememberWindowGeometry) ?? defaults.rememberWindowGeometry

        defaultAIProviderID = try c.decodeIfPresent(String.self, forKey: .defaultAIProviderID) ?? defaults.defaultAIProviderID
        defaultAIModelName = try c.decodeIfPresent(String.self, forKey: .defaultAIModelName) ?? defaults.defaultAIModelName
        customAIBaseURL = try c.decodeIfPresent(String.self, forKey: .customAIBaseURL) ?? defaults.customAIBaseURL
        providerBaseURLs = try c.decodeIfPresent([String: String].self, forKey: .providerBaseURLs) ?? defaults.providerBaseURLs
        providerDefaultModels = try c.decodeIfPresent([String: String].self, forKey: .providerDefaultModels) ?? defaults.providerDefaultModels
        activeWindowAIOnlyFrontmost = try c.decodeIfPresent(Bool.self, forKey: .activeWindowAIOnlyFrontmost) ?? defaults.activeWindowAIOnlyFrontmost
        enableAIStreaming = try c.decodeIfPresent(Bool.self, forKey: .enableAIStreaming) ?? defaults.enableAIStreaming

        confirmBeforeWriteMCPTool = try c.decodeIfPresent(Bool.self, forKey: .confirmBeforeWriteMCPTool) ?? defaults.confirmBeforeWriteMCPTool
        enabledMCPServerNames = try c.decodeIfPresent([String].self, forKey: .enabledMCPServerNames) ?? defaults.enabledMCPServerNames

        autoCopyAfterOCR = try c.decodeIfPresent(Bool.self, forKey: .autoCopyAfterOCR) ?? defaults.autoCopyAfterOCR
        mergeOCRLineBreaksByDefault = try c.decodeIfPresent(Bool.self, forKey: .mergeOCRLineBreaksByDefault) ?? defaults.mergeOCRLineBreaksByDefault
        defaultVLMModelName = try c.decodeIfPresent(String.self, forKey: .defaultVLMModelName) ?? defaults.defaultVLMModelName
        defaultTranslateSourceLanguage = try c.decodeIfPresent(String.self, forKey: .defaultTranslateSourceLanguage) ?? defaults.defaultTranslateSourceLanguage
        let rawTranslateTarget = try c.decodeIfPresent(String.self, forKey: .defaultTranslateTarget) ?? defaults.defaultTranslateTarget
        defaultTranslateTarget = SplitPaneLayoutMath.normalizedTranslationTarget(rawTranslateTarget)
        defaultTranslateStyle = try c.decodeIfPresent(String.self, forKey: .defaultTranslateStyle) ?? defaults.defaultTranslateStyle

        defaultAISearchBackend = try c.decodeIfPresent(String.self, forKey: .defaultAISearchBackend) ?? defaults.defaultAISearchBackend
        searxngBaseURL = try c.decodeIfPresent(String.self, forKey: .searxngBaseURL) ?? defaults.searxngBaseURL
        aiWebSearchEnabledByDefault = try c.decodeIfPresent(Bool.self, forKey: .aiWebSearchEnabledByDefault) ?? defaults.aiWebSearchEnabledByDefault
        includeSearchCitations = try c.decodeIfPresent(Bool.self, forKey: .includeSearchCitations) ?? defaults.includeSearchCitations
        enableChineseVerticalSearchRouting = try c.decodeIfPresent(Bool.self, forKey: .enableChineseVerticalSearchRouting) ?? defaults.enableChineseVerticalSearchRouting
        customSearchEngines = try c.decodeIfPresent([CustomSearchEngineTemplate].self, forKey: .customSearchEngines) ?? defaults.customSearchEngines
        var decodedEngines = try c.decodeIfPresent([WebSearchEngineItem].self, forKey: .webSearchEngines) ?? defaults.webSearchEngines
        if decodedEngines.isEmpty {
            decodedEngines = defaults.webSearchEngines
        }
        // Ensure all built-in vertical & API / self-hosted / MCP entries exist in the unified list.
        for vertical in WebSearchEngineItem.defaultVerticalEngines {
            if !decodedEngines.contains(where: { $0.id == vertical.id }) {
                decodedEngines.append(vertical)
            }
        }
        for provider in WebSearchEngineItem.defaultProviderEngines {
            if !decodedEngines.contains(where: { $0.id == provider.id }) {
                var item = provider
                if item.id == "searxng", !searxngBaseURL.isEmpty {
                    item.urlTemplate = searxngBaseURL
                }
                decodedEngines.append(item)
            }
        }
        // Migrate any legacy customSearchEngines into the unified webSearchEngines list once.
        for legacy in customSearchEngines {
            let alreadyExists = decodedEngines.contains {
                $0.urlTemplate == legacy.urlTemplate || $0.id == "custom-\(legacy.id.uuidString.prefix(8).lowercased())"
            }
            if !alreadyExists {
                decodedEngines.append(
                    WebSearchEngineItem(
                        id: "custom-\(legacy.id.uuidString.prefix(8).lowercased())",
                        name: legacy.name,
                        urlTemplate: legacy.urlTemplate,
                        isEnabled: true,
                        isBuiltIn: false,
                        isVertical: false
                    )
                )
            }
        }
        webSearchEngines = decodedEngines
        let decodedVertical = try c.decodeIfPresent([WebSearchEngineItem].self, forKey: .verticalSearchEngines) ?? defaults.verticalSearchEngines
        verticalSearchEngines = decodedVertical.isEmpty ? defaults.verticalSearchEngines : decodedVertical

        voiceInputEngine = try c.decodeIfPresent(VoiceInputEngineKind.self, forKey: .voiceInputEngine) ?? defaults.voiceInputEngine
        voiceInputLocaleID = try c.decodeIfPresent(String.self, forKey: .voiceInputLocaleID) ?? defaults.voiceInputLocaleID
        voicePreferOnDevice = try c.decodeIfPresent(Bool.self, forKey: .voicePreferOnDevice) ?? defaults.voicePreferOnDevice
        voiceAutoSendAfterRecognition = try c.decodeIfPresent(Bool.self, forKey: .voiceAutoSendAfterRecognition) ?? defaults.voiceAutoSendAfterRecognition
        voiceAutoStopSilenceSeconds = try c.decodeIfPresent(Double.self, forKey: .voiceAutoStopSilenceSeconds) ?? defaults.voiceAutoStopSilenceSeconds
        voicePreferredMicrophoneUID = try c.decodeIfPresent(String.self, forKey: .voicePreferredMicrophoneUID)
        voiceWhisperReuseAIProvider = try c.decodeIfPresent(Bool.self, forKey: .voiceWhisperReuseAIProvider) ?? defaults.voiceWhisperReuseAIProvider
        voiceWhisperBaseURL = try c.decodeIfPresent(String.self, forKey: .voiceWhisperBaseURL) ?? defaults.voiceWhisperBaseURL
        voiceWhisperModelName = try c.decodeIfPresent(String.self, forKey: .voiceWhisperModelName) ?? defaults.voiceWhisperModelName

        completeActionPinAndCopy = try c.decodeIfPresent(Bool.self, forKey: .completeActionPinAndCopy) ?? defaults.completeActionPinAndCopy
        defaultMaskStyle = try c.decodeIfPresent(MaskBlurStyle.self, forKey: .defaultMaskStyle) ?? defaults.defaultMaskStyle
        enablePinSpaceInlineEdit = try c.decodeIfPresent(Bool.self, forKey: .enablePinSpaceInlineEdit) ?? defaults.enablePinSpaceInlineEdit
        exportSaveMode = try c.decodeIfPresent(ExportSaveMode.self, forKey: .exportSaveMode) ?? defaults.exportSaveMode
        customScreenshotDirectoryPath = try c.decodeIfPresent(String.self, forKey: .customScreenshotDirectoryPath)
        customRecordingDirectoryPath = try c.decodeIfPresent(String.self, forKey: .customRecordingDirectoryPath)
        customOCRDirectoryPath = try c.decodeIfPresent(String.self, forKey: .customOCRDirectoryPath)
        defaultRecordingFormat = try c.decodeIfPresent(String.self, forKey: .defaultRecordingFormat) ?? defaults.defaultRecordingFormat
        let rawFPS = try c.decodeIfPresent(Int.self, forKey: .defaultRecordingFPS) ?? defaults.defaultRecordingFPS
        defaultRecordingFPS = (rawFPS == 30 || rawFPS == 60) ? rawFPS : defaults.defaultRecordingFPS
        captureSystemAudioByDefault = try c.decodeIfPresent(Bool.self, forKey: .captureSystemAudioByDefault) ?? defaults.captureSystemAudioByDefault

        clipboardInitialLayout = try c.decodeIfPresent(ClipboardInitialLayout.self, forKey: .clipboardInitialLayout) ?? defaults.clipboardInitialLayout
        clipboardSingleClickCopies = try c.decodeIfPresent(Bool.self, forKey: .clipboardSingleClickCopies) ?? defaults.clipboardSingleClickCopies
        clipboardSortOrder = try c.decodeIfPresent(ClipboardSortOrder.self, forKey: .clipboardSortOrder) ?? defaults.clipboardSortOrder
        clipboardBackgroundImageOCR = try c.decodeIfPresent(Bool.self, forKey: .clipboardBackgroundImageOCR) ?? defaults.clipboardBackgroundImageOCR
        clipboardRetentionDays = try c.decodeIfPresent(Int.self, forKey: .clipboardRetentionDays) ?? defaults.clipboardRetentionDays
        clipboardMaxItems = try c.decodeIfPresent(Int.self, forKey: .clipboardMaxItems) ?? defaults.clipboardMaxItems
        ignoredBundleIDs = try c.decodeIfPresent([String].self, forKey: .ignoredBundleIDs) ?? defaults.ignoredBundleIDs
        customHotkeys = try c.decodeIfPresent([String: KeyCombo].self, forKey: .customHotkeys) ?? defaults.customHotkeys

        splitWindowRatio = try c.decodeIfPresent(Double.self, forKey: .splitWindowRatio) ?? defaults.splitWindowRatio
        splitWindowWidth = try c.decodeIfPresent(Double.self, forKey: .splitWindowWidth) ?? defaults.splitWindowWidth
        splitWindowHeight = try c.decodeIfPresent(Double.self, forKey: .splitWindowHeight) ?? defaults.splitWindowHeight
    }

    public func directoryURL(for category: ExportCategory) -> URL {
        let customPath: String?
        switch category {
        case .screenshot: customPath = customScreenshotDirectoryPath
        case .recording: customPath = customRecordingDirectoryPath
        case .ocrText: customPath = customOCRDirectoryPath
        }
        if let customPath, !customPath.isEmpty {
            return URL(fileURLWithPath: (customPath as NSString).expandingTildeInPath, isDirectory: true)
        }
        return category.initialDefaultDirectoryURL
    }

    public func displayPath(for category: ExportCategory) -> String {
        let url = directoryURL(for: category)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = url.path
        let compact = path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
        return compact.hasSuffix("/") ? compact : compact + "/"
    }

    public mutating func setCustomDirectory(_ url: URL?, for category: ExportCategory) {
        let value = url?.path
        switch category {
        case .screenshot: customScreenshotDirectoryPath = value
        case .recording: customRecordingDirectoryPath = value
        case .ocrText: customOCRDirectoryPath = value
        }
    }

    public mutating func switchActiveProvider(to newProviderID: String) {
        let previousID = defaultAIProviderID
        if previousID != newProviderID {
            let trimmedPrevURL = customAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedPrevURL.isEmpty {
                providerBaseURLs[previousID] = trimmedPrevURL
            }
            let trimmedPrevModel = defaultAIModelName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedPrevModel.isEmpty {
                providerDefaultModels[previousID] = trimmedPrevModel
            }
        }
        defaultAIProviderID = newProviderID
        customAIBaseURL = resolvedBaseURL(for: newProviderID)
        defaultAIModelName = resolvedModelName(for: newProviderID)
    }

    public func resolvedBaseURL(for providerID: String) -> String {
        if let stored = providerBaseURLs[providerID], !stored.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return stored
        }
        switch providerID {
        case "claude": return "https://api.anthropic.com"
        case "openAI": return "https://api.openai.com/v1"
        case "gemini": return "https://generativelanguage.googleapis.com"
        case "ollama": return "http://127.0.0.1:11434"
        case "lmStudio": return "http://127.0.0.1:1234/v1"
        case "openAICompatible":
            if defaultAIProviderID == "openAICompatible",
               !customAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return customAIBaseURL
            }
            return Self.defaultCustomAIBaseURLForBuild
        default:
            return ""
        }
    }

    public func resolvedModelName(for providerID: String) -> String {
        if let stored = providerDefaultModels[providerID], !stored.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return stored
        }
        switch providerID {
        case "claude": return "claude-3-7-sonnet-latest"
        case "openAI": return "gpt-4o"
        case "gemini": return "gemini-2.5-flash"
        case "ollama": return "qwen2.5:7b"
        case "lmStudio": return "local-model"
        case "openAICompatible":
            if defaultAIProviderID == "openAICompatible",
               !defaultAIModelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return defaultAIModelName
            }
            return Self.defaultAIModelNameForBuild
        default:
            return ""
        }
    }

    // MARK: - Custom Global Hotkeys

    public func keyCombo(for action: HotkeyAction) -> KeyCombo {
        customHotkeys[action.rawValue] ?? action.defaultKeyCombo
    }

    public func shortcutDisplay(for action: HotkeyAction) -> String {
        keyCombo(for: action).displayString
    }

    public func hasCustomHotkey(for action: HotkeyAction) -> Bool {
        guard let custom = customHotkeys[action.rawValue] else { return false }
        return !custom.matches(action.defaultKeyCombo)
    }

    public var hasAnyCustomHotkeys: Bool {
        HotkeyAction.allCases.contains { hasCustomHotkey(for: $0) }
    }

    public var resolvedHotkeyMap: [HotkeyAction: KeyCombo] {
        Dictionary(uniqueKeysWithValues: HotkeyAction.allCases.map { ($0, keyCombo(for: $0)) })
    }

    public func conflictingAction(for combo: KeyCombo, excluding target: HotkeyAction) -> HotkeyAction? {
        for action in HotkeyAction.allCases where action != target {
            if keyCombo(for: action).matches(combo) {
                return action
            }
        }
        return nil
    }

    public mutating func setCustomHotkey(_ combo: KeyCombo, for action: HotkeyAction) {
        if combo.matches(action.defaultKeyCombo) {
            customHotkeys.removeValue(forKey: action.rawValue)
        } else {
            customHotkeys[action.rawValue] = combo
        }
    }

    public mutating func resetHotkey(for action: HotkeyAction) {
        customHotkeys.removeValue(forKey: action.rawValue)
    }

    public mutating func resetAllHotkeys() {
        customHotkeys.removeAll()
    }
}

@MainActor
public final class SettingsStore: ObservableObject {
    @Published public var settings: AppSettings {
        didSet { persist() }
    }

    private let userDefaults: UserDefaults
    private let storageKey: String

    public init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = "com.screenmind.settings.v1"
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        if let data = userDefaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = AppSettings()
        }
    }

    public func resetExportDirectory(for category: ExportCategory) {
        settings.setCustomDirectory(nil, for: category)
    }

    private func persist() {
        if let encoded = try? JSONEncoder().encode(settings) {
            userDefaults.set(encoded, forKey: storageKey)
        }
    }
}
