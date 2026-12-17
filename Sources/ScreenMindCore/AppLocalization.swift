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
