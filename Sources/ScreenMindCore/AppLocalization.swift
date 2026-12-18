import Foundation

/// Supported UI display languages (`简体中文` default, instant live switching to `English`).
public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case zhHans = "zh-Hans"
    case en = "en"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .zhHans: "简体中文"
        case .en: "English"
        }
    }

    /// Matching `Locale` for SwiftUI `.environment(\.locale, ...)` so localized SF Symbols
    /// (e.g. `textformat`, `textformat.size`) and formatters follow the in-app language immediately.
    public var locale: Locale {
        switch self {
        case .zhHans: Locale(identifier: "zh_Hans")
        case .en: Locale(identifier: "en_US")
        }
    }

    /// Updates macOS `AppleLanguages` UserDefault so standard system dialogs (`NSOpenPanel`/`NSSavePanel`)
    /// also align with the selected language on subsequent launches.
    public func syncSystemAppleLanguagesPreference(userDefaults: UserDefaults = .standard) {
        switch self {
        case .zhHans:
            userDefaults.set(["zh-Hans", "en"], forKey: "AppleLanguages")
        case .en:
            userDefaults.set(["en", "zh-Hans"], forKey: "AppleLanguages")
        }
    }
}

/// Lightweight compile-safe bilingual localization helper supporting instant live switching
/// between Simplified Chinese (`zh-Hans`) and English (`en`).
public enum L10n: Sendable {
    public static func text(_ zhHans: String, _ en: String, language: AppLanguage) -> String {
        switch language {
        case .zhHans: zhHans
        case .en: en
        }
    }
}

/// Shared canonical UI terminology reused across toolbars, popovers, context menus,
/// settings panes, and toasts so identical actions never diverge in wording.
public enum AppCopy: Sendable {
    public static func save(_ lang: AppLanguage) -> String { L10n.text("保存", "Save", language: lang) }
    public static func quickSave(_ lang: AppLanguage) -> String { L10n.text("一键保存", "Quick Save", language: lang) }
    public static func saveAs(_ lang: AppLanguage) -> String { L10n.text("另存为…", "Save As…", language: lang) }
    public static func copy(_ lang: AppLanguage) -> String { L10n.text("复制", "Copy", language: lang) }
    public static func copyPlainText(_ lang: AppLanguage) -> String { L10n.text("复制纯文本", "Copy Plain Text", language: lang) }
    public static func copied(_ lang: AppLanguage) -> String { L10n.text("已复制", "Copied", language: lang) }
    public static func paste(_ lang: AppLanguage) -> String { L10n.text("直接粘贴", "Paste", language: lang) }
    public static func pin(_ lang: AppLanguage) -> String { L10n.text("贴图", "Pin", language: lang) }
    public static func pinItem(_ lang: AppLanguage) -> String { L10n.text("置顶", "Pin", language: lang) }
    public static func unpinItem(_ lang: AppLanguage) -> String { L10n.text("取消置顶", "Unpin", language: lang) }
    public static func pinWindow(_ lang: AppLanguage) -> String { L10n.text("窗口置顶", "Pin Window", language: lang) }
    public static func unpinWindow(_ lang: AppLanguage) -> String { L10n.text("取消置顶", "Unpin Window", language: lang) }
    public static func ocrAndTranslate(_ lang: AppLanguage) -> String { L10n.text("OCR / 翻译", "OCR / Translate", language: lang) }
    public static func askAI(_ lang: AppLanguage) -> String { L10n.text("问 AI", "Ask AI", language: lang) }
    public static func settings(_ lang: AppLanguage) -> String { L10n.text("偏好设置", "Settings", language: lang) }
    public static func clear(_ lang: AppLanguage) -> String { L10n.text("清空", "Clear", language: lang) }
    public static func delete(_ lang: AppLanguage) -> String { L10n.text("删除", "Delete", language: lang) }
    public static func cancel(_ lang: AppLanguage) -> String { L10n.text("取消", "Cancel", language: lang) }
    public static func done(_ lang: AppLanguage) -> String { L10n.text("完成", "Done", language: lang) }
    public static func close(_ lang: AppLanguage) -> String { L10n.text("关闭", "Close", language: lang) }
    public static func retry(_ lang: AppLanguage) -> String { L10n.text("重试", "Retry", language: lang) }
    public static func stop(_ lang: AppLanguage) -> String { L10n.text("停止", "Stop", language: lang) }
    public static func download(_ lang: AppLanguage) -> String { L10n.text("下载到本地", "Download", language: lang) }
    public static func revealInFinder(_ lang: AppLanguage) -> String { L10n.text("在访达中显示", "Reveal in Finder", language: lang) }
    public static func chooseFolder(_ lang: AppLanguage) -> String { L10n.text("选择位置", "Choose Folder", language: lang) }
}
