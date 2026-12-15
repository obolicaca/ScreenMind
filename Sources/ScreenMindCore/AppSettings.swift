import Foundation

public enum ExportSaveMode: String, CaseIterable, Codable, Sendable {
    case defaultDirectory = "default_directory"
    case askEveryTime = "ask_every_time"

    public var displayName: String {
        switch self {
        case .defaultDirectory: "一键存至默认路径（点 ▾ 可自选）"
        case .askEveryTime: "每次弹出 macOS 路径窗口选择"
        }
    }
}

public enum ExportCategory: String, CaseIterable, Codable, Sendable {
    case screenshot
    case recording
    case ocrText

    public var displayName: String {
        switch self {
        case .screenshot: "截图"
        case .recording: "录屏与 GIF"
        case .ocrText: "OCR 与文本"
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
        switch self {
        case .slimList: "极简单栏列表（480pt）"
        case .splitPreview: "1:1 等宽双栏预览（960pt）"
        }
    }
}

public enum MaskBlurStyle: String, CaseIterable, Codable, Sendable {
    case frostedGaussian = "frosted_gaussian"
    case pixelMosaic = "pixel_mosaic"

    public var displayName: String {
        switch self {
        case .frostedGaussian: "半透明毛玻璃高斯模糊"
        case .pixelMosaic: "精细像素马赛克"
        }
    }
}

/// Non-sensitive application preferences persisted to UserDefaults.
/// Secrets (API keys, MCP tokens) are strictly stored in `KeychainStore` and NEVER placed here.
public struct AppSettings: Equatable, Codable, Sendable {
    // 1. 外观与主题
    public var theme: AppTheme = .appleMonochrome
    public var syncIconWithTheme: Bool = true
    public var launchAtLogin: Bool = true
    public var rememberWindowGeometry: Bool = true

    // 2. 大模型（非敏感配置，API Key 走 KeychainStore）
    public var defaultAIProviderID: String = "openAICompatible"
    public var defaultAIModelName: String = "openai/gpt-4o"
    public var customAIBaseURL: String = "http://127.0.0.1:8000/v1"
    public var activeWindowAIOnlyFrontmost: Bool = true
    public var enableAIStreaming: Bool = true

    // 3. MCP 扩展
    public var confirmBeforeWriteMCPTool: Bool = true

    // 4. OCR 与翻译
    public var autoCopyAfterOCR: Bool = true
    public var mergeOCRLineBreaksByDefault: Bool = false
    public var defaultVLMModelName: String = "openai/gpt-4o"
    public var defaultTranslateTarget: String = "自动（中 ↔ 英）"
    public var defaultTranslateStyle: String = "技术文档 · 精准直白"

    // 5. 搜索与联网
    public var defaultAISearchBackend: String = "Tavily AI Search"
    public var includeSearchCitations: Bool = true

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

    public init() {}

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
