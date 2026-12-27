import AppKit
import ApplicationServices
import AVFoundation
import Carbon
import CoreGraphics
import Foundation
import Speech

public enum AppConstants {
    public static let appName = "ScreenMind"
    public static let bundleIdentifier = "com.screenmind.app"
    public static let keychainService = "com.screenmind.secrets"
    public static let version = "0.1.0"
    public static let tagline = "所见即所捕获，所捕获即所问答"

    public static func localizedTagline(for language: AppLanguage) -> String {
        L10n.text("所见即所捕获，所捕获即所问答", "Capture what you see, ask what you capture", language: language)
    }
}

// MARK: - Five-Theme System (2 Classic Solid + 3 Liquid Glass & Frosted Series)

public enum GlassReadingSurfaceMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case pureGlass = "pure_glass"
    case ivoryCard = "ivory_card"

    public var id: String { rawValue }

    public var displayName: String {
        localizedTitle(for: .zhHans)
    }

    public func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .pureGlass:
            L10n.text("毛玻璃", "Frosted Glass", language: language)
        case .ivoryCard:
            L10n.text("柔白卡", "Soft White", language: language)
        }
    }

    public func localizedDescription(for language: AppLanguage) -> String {
        switch self {
        case .pureGlass:
            L10n.text("OCR、翻译与 AI 正文区统一采用通透烟雾毛玻璃配亮白字", "Unified translucent smoked frosted glass with crisp white ink for OCR, translation & AI", language: language)
        case .ivoryCard:
            L10n.text("OCR 与 AI 长文内嵌高对比柔白磨砂阅读卡，任意壁纸清晰护眼", "Soft neutral white reading surface for OCR & AI content on any wallpaper", language: language)
        }
    }
}

public enum AppLogoStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case sFlowFlame = "s_flow_flame"
    case captureFlame = "capture_flame"

    public var id: String { rawValue }

    public var displayName: String {
        localizedTitle(for: .zhHans)
    }

    public func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .sFlowFlame:
            L10n.text("灵流 S 焰", "S-Flow Flame", language: language)
        case .captureFlame:
            L10n.text("取景灵焰", "Capture Flame", language: language)
        }
    }

    public func localizedSubtitle(for language: AppLanguage) -> String {
        switch self {
        case .sFlowFlame:
            L10n.text("焰心 S 光丝 · 菜单栏镂空 S 焰", "Tapered S-wisp · S-cutout bar icon", language: language)
        case .captureFlame:
            L10n.text("对角取景灵焰 · 菜单栏纯净火焰", "Framed flame · Pure flame bar icon", language: language)
        }
    }
}

public enum AppTheme: String, CaseIterable, Codable, Sendable, Identifiable {
    case appleMonochrome = "apple_monochrome"
    case citrusFrost = "citrus_frost"
    case liquidCrystal = "liquid_crystal"
    case mistFrosted = "mist_frosted"
    case obsidianSmoked = "obsidian_smoked"
    case sakuraMist = "sakura_mist"

    public var id: String { rawValue }

    public var isGlass: Bool {
        switch self {
        case .appleMonochrome, .citrusFrost:
            false
        case .liquidCrystal, .mistFrosted, .obsidianSmoked, .sakuraMist:
            true
        }
    }

    public var isDarkSurface: Bool {
        switch self {
        case .appleMonochrome, .citrusFrost, .mistFrosted, .sakuraMist:
            false
        case .liquidCrystal, .obsidianSmoked:
            true
        }
    }

    public var supportsReadingSurfaceToggle: Bool {
        false
    }

    public var displayName: String {
        localizedDisplayName(for: .zhHans)
    }

    public func localizedDisplayName(for language: AppLanguage) -> String {
        switch self {
        case .appleMonochrome: L10n.text("苹果极简黑白灰", "Apple Monochrome", language: language)
        case .citrusFrost: L10n.text("柑橘冰霜", "Citrus Frost", language: language)
        case .liquidCrystal: L10n.text("液态冰晶玻璃", "Liquid Crystal", language: language)
        case .mistFrosted: L10n.text("云雾亮玻璃", "Mist Frosted", language: language)
        case .obsidianSmoked: L10n.text("深邃烟熏玻璃", "Obsidian Smoked", language: language)
        case .sakuraMist: L10n.text("樱雾粉玻璃", "Sakura Mist", language: language)
        }
    }

    public var iconDisplayName: String {
        localizedIconDisplayName(for: .zhHans)
    }

    public func localizedIconDisplayName(for language: AppLanguage) -> String {
        switch self {
        case .appleMonochrome: L10n.text("墨炭灵流焰", "Graphite S-Flame", language: language)
        case .citrusFrost: L10n.text("柑橘灵流焰", "Citrus S-Flame", language: language)
        case .liquidCrystal: L10n.text("冰晶灵流焰", "Crystal S-Flame", language: language)
        case .mistFrosted: L10n.text("云雾灵流焰", "Glacier S-Flame", language: language)
        case .obsidianSmoked: L10n.text("曜石灵流焰", "Obsidian S-Flame", language: language)
        case .sakuraMist: L10n.text("樱雾灵流焰", "Sakura S-Flame", language: language)
        }
    }

    public func localizedKindTag(for language: AppLanguage) -> String {
        switch self {
        case .appleMonochrome, .citrusFrost:
            L10n.text("纯色", "Solid", language: language)
        case .liquidCrystal:
            L10n.text("液态玻璃", "Liquid", language: language)
        case .mistFrosted:
            L10n.text("毛玻璃", "Frosted", language: language)
        case .obsidianSmoked:
            L10n.text("暗玻璃", "Smoked", language: language)
        case .sakuraMist:
            L10n.text("粉玻璃", "Sakura", language: language)
        }
    }

    public func localizedCardSubtitle(for language: AppLanguage) -> String {
        switch self {
        case .appleMonochrome:
            L10n.text("无彩画廊风 · 墨炭灵焰", "Gallery Mono · Graphite", language: language)
        case .citrusFrost:
            L10n.text("浅杏活力橙 · 柑橘灵焰", "Warm Citrus · Flame", language: language)
        case .liquidCrystal:
            L10n.text("烟雾折射亮边 · 冰晶灵焰", "Refractive Rim · Crystal", language: language)
        case .mistFrosted:
            L10n.text("瓷雾亮底 · 冰川蓝", "Porcelain Mist · Blue", language: language)
        case .obsidianSmoked:
            L10n.text("曜石暗透 · 夜间护眼", "Smoked Dark · Night", language: language)
        case .sakuraMist:
            L10n.text("清透淡樱 · 亮面毛玻璃", "Airy Sakura · Frosted", language: language)
        }
    }

    public var summary: String {
        localizedSummary(for: .zhHans)
    }

    public func localizedSummary(for language: AppLanguage) -> String {
        switch self {
        case .appleMonochrome:
            L10n.text("极净无彩色画廊风，视线完全聚焦内容本身。", "Pure monochrome gallery look that keeps full focus on your content.", language: language)
        case .citrusFrost:
            L10n.text("浅杏底托搭配焦糖活力橙，温和明快不刺眼。", "Warm apricot canvas paired with crisp caramel citrus accents.", language: language)
        case .liquidCrystal:
            L10n.text("中性烟雾厚玻璃与双折射亮边，外透内实兼顾全天候可读性。", "Neutral smoky crystal glass with refractive bevel rims and high readability.", language: language)
        case .mistFrosted:
            L10n.text("清透瓷雾亮面毛玻璃，保留柔和桌面环境光透出感。", "Airy porcelain light frosted glass with crisp cool ink contrast.", language: language)
        case .obsidianSmoked:
            L10n.text("深空曜石暗透毛玻璃与冰蓝强调色，适配深色壁纸与夜间办公。", "Deep obsidian smoked glass with aurora sky accents for dark setups.", language: language)
        case .sakuraMist:
            L10n.text("清透明亮的淡樱粉毛玻璃，保留轻盈桌面环境光透出与高对比柔白阅读体验。", "Airy luminous sakura-pink frosted glass with bright translucent depth and crisp readability.", language: language)
        }
    }

    public var palette: ThemePalette {
        palette(readingMode: .pureGlass)
    }

    public func palette(readingMode: GlassReadingSurfaceMode) -> ThemePalette {
        switch self {
        case .appleMonochrome:
            return ThemePalette(
                bgCanvasHex: 0xF5F5F7,
                bgWindowHex: 0xFFFFFF,
                bgPaneAltHex: 0xFBFBFD,
                textPrimaryHex: 0x1D1D1F,
                textSecondaryHex: 0x6E6E73,
                accentPrimaryHex: 0x1D1D1F,
                accentSoftHex: 0xEBEBEF,
                selectionStrokeHex: 0x1D1D1F,
                statusDangerHex: 0xDC2626,
                statusSuccessHex: 0x15733A,
                statusWarningHex: 0xA14607,
                isGlass: false,
                isDarkSurface: false,
                isReadSurfaceDark: false,
                hasLuminousRim: false,
                usesGlassTextShadow: false,
                windowTintAlpha: 1.0,
                paneAltTintAlpha: 1.0,
                chromeTintHex: 0xFFFFFF,
                chromeTintAlpha: 1.0,
                cardSurfaceHex: 0xFFFFFF,
                cardSurfaceAlpha: 1.0,
                cardHoverHex: 0xF5F5F7,
                cardHoverAlpha: 1.0,
                controlFillHex: 0xF2F2F5,
                controlFillAlpha: 1.0,
                controlActiveHex: 0xFFFFFF,
                controlActiveAlpha: 1.0,
                surfaceReadHex: 0xFFFFFF,
                surfaceReadAlpha: 1.0,
                surfaceReadBorderHex: 0x000000,
                surfaceReadBorderAlpha: 0.08,
                readTextPrimaryHex: 0x1D1D1F,
                readTextSecondaryHex: 0x6E6E73,
                readTextSecondaryAlpha: 1.0,
                codeBlockHex: 0xF5F5F7,
                codeBlockAlpha: 1.0,
                bubbleUserHex: 0xF5F5F7,
                bubbleUserAlpha: 1.0,
                bubbleUserTextHex: 0x1D1D1F,
                bubbleAIHex: 0xFBFBFD,
                bubbleAIAlpha: 0.72,
                bubbleAITextHex: 0x1D1D1F,
                accentForegroundHex: 0xFFFFFF,
                accentSoftAlpha: 1.0,
                borderOuterHex: 0x1D1D1F,
                borderOuterAlpha: 0.09,
                borderCardHex: 0x1D1D1F,
                borderCardAlpha: 0.075,
                borderSubtleHex: 0x000000,
                borderSubtleAlpha: 0.08,
                borderStrongHex: 0x000000,
                borderStrongAlpha: 0.14,
                textSecondaryAlpha: 1.0,
                textTertiaryHex: 0x8E8E93,
                textTertiaryAlpha: 1.0
            )
        case .citrusFrost:
            return ThemePalette(
                bgCanvasHex: 0xF5F5F3,
                bgWindowHex: 0xFFFFFF,
                bgPaneAltHex: 0xFAF8F6,
                textPrimaryHex: 0x1C1917,
                textSecondaryHex: 0x6B645C,
                accentPrimaryHex: 0xEA580C,
                accentSoftHex: 0xFDECE2,
                selectionStrokeHex: 0xEA580C,
                statusDangerHex: 0xDC2626,
                statusSuccessHex: 0x15733A,
                statusWarningHex: 0xA14607,
                isGlass: false,
                isDarkSurface: false,
                isReadSurfaceDark: false,
                hasLuminousRim: false,
                usesGlassTextShadow: false,
                windowTintAlpha: 1.0,
                paneAltTintAlpha: 1.0,
                chromeTintHex: 0xFFFFFF,
                chromeTintAlpha: 1.0,
                cardSurfaceHex: 0xFFFFFF,
                cardSurfaceAlpha: 1.0,
                cardHoverHex: 0xFFF7F2,
                cardHoverAlpha: 1.0,
                controlFillHex: 0xF4EFEA,
                controlFillAlpha: 1.0,
                controlActiveHex: 0xFFFFFF,
                controlActiveAlpha: 1.0,
                surfaceReadHex: 0xFFFFFF,
                surfaceReadAlpha: 1.0,
                surfaceReadBorderHex: 0x1C1917,
                surfaceReadBorderAlpha: 0.08,
                readTextPrimaryHex: 0x1C1917,
                readTextSecondaryHex: 0x6B645C,
                readTextSecondaryAlpha: 1.0,
                codeBlockHex: 0xF6F3EF,
                codeBlockAlpha: 1.0,
                bubbleUserHex: 0xF5F5F3,
                bubbleUserAlpha: 1.0,
                bubbleUserTextHex: 0x1C1917,
                bubbleAIHex: 0xFAF8F6,
                bubbleAIAlpha: 0.75,
                bubbleAITextHex: 0x1C1917,
                accentForegroundHex: 0xFFFFFF,
                accentSoftAlpha: 1.0,
                borderOuterHex: 0xB4805C,
                borderOuterAlpha: 0.16,
                borderCardHex: 0x785842,
                borderCardAlpha: 0.10,
                borderSubtleHex: 0x1C1917,
                borderSubtleAlpha: 0.08,
                borderStrongHex: 0x1C1917,
                borderStrongAlpha: 0.14,
                textSecondaryAlpha: 1.0,
                textTertiaryHex: 0x8A8178,
                textTertiaryAlpha: 1.0
            )
        case .liquidCrystal:
            let isPureGlass = readingMode == .pureGlass
            return ThemePalette(
                bgCanvasHex: 0x26302D,
                bgWindowHex: 0x2E3835,
                bgPaneAltHex: 0x1E2725,
                textPrimaryHex: 0xFFFFFF,
                textSecondaryHex: 0xFFFFFF,
                accentPrimaryHex: 0x38BDF8,
                accentSoftHex: 0x38BDF8,
                selectionStrokeHex: 0x38BDF8,
                statusDangerHex: 0xFCA5A5,
                statusSuccessHex: 0x86EFAC,
                statusWarningHex: 0xFDE047,
                highlightMatchHex: 0xFACC15,
                highlightActiveMatchHex: 0x38BDF8,
                tooltipBackgroundHex: 0x111918,
                tooltipForegroundHex: 0xFFFFFF,
                isGlass: true,
                isDarkSurface: true,
                isReadSurfaceDark: isPureGlass,
                hasLuminousRim: true,
                usesGlassTextShadow: true,
                windowTintAlpha: 0.50,
                paneAltTintAlpha: 0.22,
                chromeTintHex: 0x242F2C,
                chromeTintAlpha: 0.58,
                cardSurfaceHex: 0xFFFFFF,
                cardSurfaceAlpha: 0.09,
                cardHoverHex: 0xFFFFFF,
                cardHoverAlpha: 0.17,
                controlFillHex: 0x1A2321,
                controlFillAlpha: 0.30,
                controlActiveHex: 0xFFFFFF,
                controlActiveAlpha: 0.22,
                surfaceReadHex: isPureGlass ? 0x1A2321 : 0xF8FAFC,
                surfaceReadAlpha: isPureGlass ? 0.30 : 0.92,
                surfaceReadBorderHex: 0xFFFFFF,
                surfaceReadBorderAlpha: isPureGlass ? 0.32 : 0.92,
                readTextPrimaryHex: isPureGlass ? 0xFFFFFF : 0x141A1F,
                readTextSecondaryHex: isPureGlass ? 0xFFFFFF : 0x4D5964,
                readTextSecondaryAlpha: isPureGlass ? 0.88 : 1.0,
                codeBlockHex: isPureGlass ? 0x101816 : 0xEEF2F6,
                codeBlockAlpha: isPureGlass ? 0.44 : 0.94,
                bubbleUserHex: 0x38BDF8,
                bubbleUserAlpha: 0.28,
                bubbleUserTextHex: 0xFFFFFF,
                bubbleAIHex: isPureGlass ? 0x1A2321 : 0xF8FAFC,
                bubbleAIAlpha: isPureGlass ? 0.32 : 0.92,
                bubbleAITextHex: isPureGlass ? 0xFFFFFF : 0x141A1F,
                accentForegroundHex: 0x081824,
                accentSoftAlpha: 0.26,
                borderOuterHex: 0x82A29C,
                borderOuterAlpha: 0.22,
                borderCardHex: 0xACCCC6,
                borderCardAlpha: 0.16,
                borderSubtleHex: 0xFFFFFF,
                borderSubtleAlpha: 0.22,
                borderStrongHex: 0xFFFFFF,
                borderStrongAlpha: 0.54,
                textSecondaryAlpha: 0.90,
                textTertiaryHex: 0xFFFFFF,
                textTertiaryAlpha: 0.78
            )
        case .mistFrosted:
            return ThemePalette(
                bgCanvasHex: 0xEBF0F2,
                bgWindowHex: 0xF2F6F5,
                bgPaneAltHex: 0xF6F9F8,
                textPrimaryHex: 0x141A1F,
                textSecondaryHex: 0x4D5964,
                accentPrimaryHex: 0x0A84FF,
                accentSoftHex: 0x0A84FF,
                selectionStrokeHex: 0x0A84FF,
                statusDangerHex: 0xDC2626,
                statusSuccessHex: 0x15733A,
                statusWarningHex: 0xA14607,
                highlightMatchHex: 0xFDE047,
                highlightActiveMatchHex: 0x0A84FF,
                tooltipBackgroundHex: 0x141A1F,
                tooltipForegroundHex: 0xFFFFFF,
                isGlass: true,
                isDarkSurface: false,
                isReadSurfaceDark: false,
                hasLuminousRim: false,
                usesGlassTextShadow: false,
                windowTintAlpha: 0.62,
                paneAltTintAlpha: 0.42,
                chromeTintHex: 0xFFFFFF,
                chromeTintAlpha: 0.74,
                cardSurfaceHex: 0xFFFFFF,
                cardSurfaceAlpha: 0.66,
                cardHoverHex: 0xFFFFFF,
                cardHoverAlpha: 0.86,
                controlFillHex: 0x0F172A,
                controlFillAlpha: 0.065,
                controlActiveHex: 0xFFFFFF,
                controlActiveAlpha: 0.92,
                surfaceReadHex: 0xFFFFFF,
                surfaceReadAlpha: 0.66,
                surfaceReadBorderHex: 0x0F172A,
                surfaceReadBorderAlpha: 0.09,
                readTextPrimaryHex: 0x141A1F,
                readTextSecondaryHex: 0x4D5964,
                readTextSecondaryAlpha: 1.0,
                codeBlockHex: 0xEEF4FA,
                codeBlockAlpha: 0.76,
                bubbleUserHex: 0x0A84FF,
                bubbleUserAlpha: 0.14,
                bubbleUserTextHex: 0x141A1F,
                bubbleAIHex: 0xF5FAFF,
                bubbleAIAlpha: 0.68,
                bubbleAITextHex: 0x141A1F,
                accentForegroundHex: 0xFFFFFF,
                accentSoftAlpha: 0.14,
                borderOuterHex: 0x94ACC0,
                borderOuterAlpha: 0.34,
                borderCardHex: 0x0F172A,
                borderCardAlpha: 0.085,
                borderSubtleHex: 0x0F172A,
                borderSubtleAlpha: 0.09,
                borderStrongHex: 0x0F172A,
                borderStrongAlpha: 0.16,
                textSecondaryAlpha: 1.0,
                textTertiaryHex: 0x6B7885,
                textTertiaryAlpha: 1.0
            )
        case .obsidianSmoked:
            return ThemePalette(
                bgCanvasHex: 0x0F131B,
                bgWindowHex: 0x141922,
                bgPaneAltHex: 0x0F131B,
                textPrimaryHex: 0xF1F5F9,
                textSecondaryHex: 0xA3B1C2,
                accentPrimaryHex: 0x38BDF8,
                accentSoftHex: 0x38BDF8,
                selectionStrokeHex: 0x38BDF8,
                statusDangerHex: 0xF87171,
                statusSuccessHex: 0x4ADE80,
                statusWarningHex: 0xFBBF24,
                highlightMatchHex: 0xFACC15,
                highlightActiveMatchHex: 0x38BDF8,
                tooltipBackgroundHex: 0x0A0E14,
                tooltipForegroundHex: 0xF1F5F9,
                isGlass: true,
                isDarkSurface: true,
                isReadSurfaceDark: true,
                hasLuminousRim: false,
                usesGlassTextShadow: false,
                windowTintAlpha: 0.72,
                paneAltTintAlpha: 0.42,
                chromeTintHex: 0x222936,
                chromeTintAlpha: 0.72,
                cardSurfaceHex: 0xFFFFFF,
                cardSurfaceAlpha: 0.08,
                cardHoverHex: 0xFFFFFF,
                cardHoverAlpha: 0.14,
                controlFillHex: 0xFFFFFF,
                controlFillAlpha: 0.09,
                controlActiveHex: 0xFFFFFF,
                controlActiveAlpha: 0.18,
                surfaceReadHex: 0xFFFFFF,
                surfaceReadAlpha: 0.08,
                surfaceReadBorderHex: 0xFFFFFF,
                surfaceReadBorderAlpha: 0.15,
                readTextPrimaryHex: 0xF1F5F9,
                readTextSecondaryHex: 0xA3B1C2,
                readTextSecondaryAlpha: 1.0,
                codeBlockHex: 0x0B0F17,
                codeBlockAlpha: 0.44,
                bubbleUserHex: 0x38BDF8,
                bubbleUserAlpha: 0.20,
                bubbleUserTextHex: 0xF1F5F9,
                bubbleAIHex: 0xFFFFFF,
                bubbleAIAlpha: 0.09,
                bubbleAITextHex: 0xF1F5F9,
                accentForegroundHex: 0x08131E,
                accentSoftAlpha: 0.18,
                borderOuterHex: 0x647A98,
                borderOuterAlpha: 0.22,
                borderCardHex: 0x94A8C4,
                borderCardAlpha: 0.13,
                borderSubtleHex: 0xFFFFFF,
                borderSubtleAlpha: 0.11,
                borderStrongHex: 0xFFFFFF,
                borderStrongAlpha: 0.24,
                textSecondaryAlpha: 1.0,
                textTertiaryHex: 0x7B899B,
                textTertiaryAlpha: 1.0
            )
        case .sakuraMist:
            return ThemePalette(
                bgCanvasHex: 0xFDEBF2,
                bgWindowHex: 0xFFE6F0,
                bgPaneAltHex: 0xFFF0F6,
                textPrimaryHex: 0x2B1821,
                textSecondaryHex: 0x684857,
                accentPrimaryHex: 0xF28BB0,
                accentSoftHex: 0xF28BB0,
                selectionStrokeHex: 0xF28BB0,
                statusDangerHex: 0xDC2626,
                statusSuccessHex: 0x15733A,
                statusWarningHex: 0xA14607,
                highlightMatchHex: 0xFDE047,
                highlightActiveMatchHex: 0xF28BB0,
                tooltipBackgroundHex: 0x24151C,
                tooltipForegroundHex: 0xFFFFFF,
                isGlass: true,
                isDarkSurface: false,
                isReadSurfaceDark: false,
                hasLuminousRim: false,
                usesGlassTextShadow: false,
                windowTintAlpha: 0.44,
                paneAltTintAlpha: 0.16,
                chromeTintHex: 0xFFECF4,
                chromeTintAlpha: 0.56,
                cardSurfaceHex: 0xFFFFFF,
                cardSurfaceAlpha: 0.48,
                cardHoverHex: 0xFFFFFF,
                cardHoverAlpha: 0.74,
                controlFillHex: 0xE8729E,
                controlFillAlpha: 0.11,
                controlActiveHex: 0xFFFFFF,
                controlActiveAlpha: 0.88,
                surfaceReadHex: 0xFFFFFF,
                surfaceReadAlpha: 0.48,
                surfaceReadBorderHex: 0xDB7098,
                surfaceReadBorderAlpha: 0.14,
                readTextPrimaryHex: 0x2B1821,
                readTextSecondaryHex: 0x684857,
                readTextSecondaryAlpha: 1.0,
                codeBlockHex: 0xFFF2F7,
                codeBlockAlpha: 0.72,
                bubbleUserHex: 0xF28BB0,
                bubbleUserAlpha: 0.24,
                bubbleUserTextHex: 0x2B1821,
                bubbleAIHex: 0xFFF5F9,
                bubbleAIAlpha: 0.56,
                bubbleAITextHex: 0x2B1821,
                accentForegroundHex: 0x3D1627,
                accentSoftAlpha: 0.24,
                borderOuterHex: 0xDB84A8,
                borderOuterAlpha: 0.30,
                borderCardHex: 0xDB7098,
                borderCardAlpha: 0.14,
                borderSubtleHex: 0xDB7098,
                borderSubtleAlpha: 0.14,
                borderStrongHex: 0xDB7098,
                borderStrongAlpha: 0.26,
                textSecondaryAlpha: 1.0,
                textTertiaryHex: 0x8F6B7D,
                textTertiaryAlpha: 1.0
            )
        }
    }
}

public struct ThemePalette: Equatable, Sendable {
    public let bgCanvasHex: UInt32
    public let bgWindowHex: UInt32
    public let bgPaneAltHex: UInt32
    public let textPrimaryHex: UInt32
    public let textSecondaryHex: UInt32
    public let accentPrimaryHex: UInt32
    public let accentSoftHex: UInt32
    public let selectionStrokeHex: UInt32
    public let statusDangerHex: UInt32
    public let statusSuccessHex: UInt32
    public let statusWarningHex: UInt32
    public let highlightMatchHex: UInt32
    public let highlightActiveMatchHex: UInt32
    public let tooltipBackgroundHex: UInt32
    public let tooltipForegroundHex: UInt32

    // Glass & Surface Materiality Tokens
    public let isGlass: Bool
    public let isDarkSurface: Bool
    public let isReadSurfaceDark: Bool
    public let hasLuminousRim: Bool
    public let usesGlassTextShadow: Bool

    public let windowTintAlpha: Double
    public let paneAltTintAlpha: Double
    public let chromeTintHex: UInt32
    public let chromeTintAlpha: Double
    public let cardSurfaceHex: UInt32
    public let cardSurfaceAlpha: Double
    public let cardHoverHex: UInt32
    public let cardHoverAlpha: Double
    public let controlFillHex: UInt32
    public let controlFillAlpha: Double
    public let controlActiveHex: UInt32
    public let controlActiveAlpha: Double

    // Inner High-Contrast Reading Surface Tokens ("外透内实")
    public let surfaceReadHex: UInt32
    public let surfaceReadAlpha: Double
    public let surfaceReadBorderHex: UInt32
    public let surfaceReadBorderAlpha: Double
    public let readTextPrimaryHex: UInt32
    public let readTextSecondaryHex: UInt32
    public let readTextSecondaryAlpha: Double
    public let codeBlockHex: UInt32
    public let codeBlockAlpha: Double
    public let bubbleUserHex: UInt32
    public let bubbleUserAlpha: Double
    public let bubbleUserTextHex: UInt32
    public let bubbleAIHex: UInt32
    public let bubbleAIAlpha: Double
    public let bubbleAITextHex: UInt32

    // Accent & Border Polarity Tokens
    public let accentForegroundHex: UInt32
    public let accentSoftAlpha: Double
    public let borderOuterHex: UInt32
    public let borderOuterAlpha: Double
    public let borderCardHex: UInt32
    public let borderCardAlpha: Double
    public let borderSubtleHex: UInt32
    public let borderSubtleAlpha: Double
    public let borderStrongHex: UInt32
    public let borderStrongAlpha: Double
    public let textSecondaryAlpha: Double
    public let textTertiaryHex: UInt32
    public let textTertiaryAlpha: Double

    /// Guaranteed high-contrast crimson fill for solid destructive/stop buttons paired with white foreground across all 5 themes.
    public var dangerButtonFillHex: UInt32 { 0xDC2626 }

    /// High-contrast accent ink for text, icons, checkmarks, and glyphs rendered directly over chrome,
    /// cards, or soft-accent washes. Prevents faint pastel-on-light contrast for light-pastel themes
    /// (e.g. Sakura Mist `#F28BB0` -> `#B83264`, >= 4.7:1 on frosted blush and 5.45:1 on white cards)
    /// and ensures crisp >= 4.5:1 ice-sky legibility over tinted accent badges on dark glass themes
    /// (e.g. Liquid Crystal / Obsidian Smoked `#38BDF8` -> `#BAE6FD`).
    public var accentInkHex: UInt32 {
        if !isDarkSurface && accentPrimaryHex == 0xF28BB0 {
            return 0xB83264
        }
        if isDarkSurface && accentPrimaryHex == 0x38BDF8 {
            return 0xBAE6FD
        }
        return accentPrimaryHex
    }

    /// Accent & semantic status colors calibrated specifically for rendering inside the reading surface
    /// (`surfaceReadHex` / `bubbleAIHex` / `codeBlockHex`). Prevents unreadable pastel-on-white contrast
    /// when a dark-chrome theme (e.g. Liquid Crystal) uses a light reading card (`ivoryCard`), and ensures
    /// WCAG AA (>= 4.5:1) legibility across all 6 themes and reading-surface modes.
    public var readAccentHex: UInt32 {
        if !isReadSurfaceDark {
            if isDarkSurface { return 0x0369A1 }
            // Keep Mist Frosted, Citrus Frost & Sakura Mist brand hues legible at >= 4.5:1 on white reading sheets
            if accentPrimaryHex == 0x0A84FF { return 0x0066CC }
            if accentPrimaryHex == 0xEA580C { return 0xC2410C }
            if accentPrimaryHex == 0xF28BB0 { return 0xB83264 }
        }
        return accentPrimaryHex
    }

    public var readStatusSuccessHex: UInt32 {
        isReadSurfaceDark ? statusSuccessHex : 0x166534
    }

    public var readStatusWarningHex: UInt32 {
        isReadSurfaceDark ? statusWarningHex : 0x92400E
    }

    public var readStatusDangerHex: UInt32 {
        isReadSurfaceDark ? statusDangerHex : 0xB91C1C
    }

    /// Returns true when `accentForegroundHex` is a dark ink (e.g. `#081824` on bright sky-blue accents),
    /// allowing spinners and controls rendered over `accentPrimaryColor` to pick the matching color scheme.
    public var isAccentForegroundDark: Bool {
        let r = Double((accentForegroundHex >> 16) & 0xFF) / 255.0
        let g = Double((accentForegroundHex >> 8) & 0xFF) / 255.0
        let b = Double(accentForegroundHex & 0xFF) / 255.0
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return luminance < 0.5
    }

    /// Theme-harmonized floating popover/menu surface hex across all 6 built-in themes
    /// (avoids stark pure-white or pure-black popovers that clash with tinted or glass themes).
    public var popoverSurfaceHex: UInt32 {
        if isDarkSurface {
            return hasLuminousRim ? 0x2F3F44 : 0x1E293B
        }
        if accentPrimaryHex == 0xEA580C {
            return 0xFFF6EE // Citrus Frost warm apricot cream
        }
        if accentPrimaryHex == 0x0A84FF {
            return 0xEAF3FC // Mist Frosted cool glacier mist
        }
        if accentPrimaryHex == 0xF28BB0 {
            return 0xFFECF4 // Sakura Mist soft blush pink
        }
        return 0xF5F5F7 // Apple Monochrome soft gallery stone
    }

    public var popoverSurfaceAlpha: Double {
        if !isGlass { return 0.985 }
        return isDarkSurface ? (hasLuminousRim ? 0.84 : 0.88) : 0.90
    }

    public var popoverBorderHex: UInt32 {
        if isDarkSurface {
            return hasLuminousRim ? 0xFFFFFF : 0x94A3B8
        }
        if accentPrimaryHex == 0xEA580C { return 0xEED0B8 }
        if accentPrimaryHex == 0x0A84FF { return 0xB8D4F0 }
        if accentPrimaryHex == 0xF28BB0 { return 0xF0B2CA }
        return 0xD2D2D8
    }

    public var popoverBorderAlpha: Double {
        if isDarkSurface {
            return hasLuminousRim ? 0.26 : 0.30
        }
        return isGlass ? 0.80 : 0.92
    }

    /// Theme-adapted subtle luminous rim color for floating desktop Pins (readable on dark & light screens).
    public var pinRimGlowHex: UInt32 {
        if accentPrimaryHex == 0x1D1D1F { return 0xD2D6DE } // Apple Monochrome pearl-silver rim
        return accentPrimaryHex
    }

    public var pinRimBorderAlpha: Double {
        if accentPrimaryHex == 0x1D1D1F { return 0.56 }
        if accentPrimaryHex == 0xEA580C { return 0.52 }
        if accentPrimaryHex == 0x0A84FF { return 0.48 }
        if accentPrimaryHex == 0xF28BB0 { return 0.56 }
        return isDarkSurface && !hasLuminousRim ? 0.58 : 0.54
    }

    public init(
        bgCanvasHex: UInt32,
        bgWindowHex: UInt32,
        bgPaneAltHex: UInt32,
        textPrimaryHex: UInt32,
        textSecondaryHex: UInt32,
        accentPrimaryHex: UInt32,
        accentSoftHex: UInt32,
        selectionStrokeHex: UInt32,
        statusDangerHex: UInt32,
        statusSuccessHex: UInt32,
        statusWarningHex: UInt32 = 0xD97706,
        highlightMatchHex: UInt32 = 0xFDE047,
        highlightActiveMatchHex: UInt32 = 0xFB923C,
        tooltipBackgroundHex: UInt32 = 0x1A1A1E,
        tooltipForegroundHex: UInt32 = 0xFFFFFF,
        isGlass: Bool = false,
        isDarkSurface: Bool = false,
        isReadSurfaceDark: Bool = false,
        hasLuminousRim: Bool = false,
        usesGlassTextShadow: Bool = false,
        windowTintAlpha: Double = 1.0,
        paneAltTintAlpha: Double = 1.0,
        chromeTintHex: UInt32 = 0xFFFFFF,
        chromeTintAlpha: Double = 1.0,
        cardSurfaceHex: UInt32 = 0xFFFFFF,
        cardSurfaceAlpha: Double = 1.0,
        cardHoverHex: UInt32 = 0xF5F5F7,
        cardHoverAlpha: Double = 1.0,
        controlFillHex: UInt32 = 0xF2F2F5,
        controlFillAlpha: Double = 1.0,
        controlActiveHex: UInt32 = 0xFFFFFF,
        controlActiveAlpha: Double = 1.0,
        surfaceReadHex: UInt32 = 0xFFFFFF,
        surfaceReadAlpha: Double = 1.0,
        surfaceReadBorderHex: UInt32 = 0x000000,
        surfaceReadBorderAlpha: Double = 0.08,
        readTextPrimaryHex: UInt32? = nil,
        readTextSecondaryHex: UInt32? = nil,
        readTextSecondaryAlpha: Double = 1.0,
        codeBlockHex: UInt32 = 0xF5F5F7,
        codeBlockAlpha: Double = 1.0,
        bubbleUserHex: UInt32? = nil,
        bubbleUserAlpha: Double = 1.0,
        bubbleUserTextHex: UInt32 = 0xFFFFFF,
        bubbleAIHex: UInt32? = nil,
        bubbleAIAlpha: Double = 1.0,
        bubbleAITextHex: UInt32? = nil,
        accentForegroundHex: UInt32 = 0xFFFFFF,
        accentSoftAlpha: Double = 1.0,
        borderOuterHex: UInt32 = 0x000000,
        borderOuterAlpha: Double = 0.10,
        borderCardHex: UInt32 = 0x000000,
        borderCardAlpha: Double = 0.08,
        borderSubtleHex: UInt32 = 0x000000,
        borderSubtleAlpha: Double = 0.08,
        borderStrongHex: UInt32 = 0x000000,
        borderStrongAlpha: Double = 0.14,
        textSecondaryAlpha: Double = 1.0,
        textTertiaryHex: UInt32 = 0x8E8E93,
        textTertiaryAlpha: Double = 1.0
    ) {
        self.bgCanvasHex = bgCanvasHex
        self.bgWindowHex = bgWindowHex
        self.bgPaneAltHex = bgPaneAltHex
        self.textPrimaryHex = textPrimaryHex
        self.textSecondaryHex = textSecondaryHex
        self.accentPrimaryHex = accentPrimaryHex
        self.accentSoftHex = accentSoftHex
        self.selectionStrokeHex = selectionStrokeHex
        self.statusDangerHex = statusDangerHex
        self.statusSuccessHex = statusSuccessHex
        self.statusWarningHex = statusWarningHex
        self.highlightMatchHex = highlightMatchHex
        self.highlightActiveMatchHex = highlightActiveMatchHex
        self.tooltipBackgroundHex = tooltipBackgroundHex
        self.tooltipForegroundHex = tooltipForegroundHex
        self.isGlass = isGlass
        self.isDarkSurface = isDarkSurface
        self.isReadSurfaceDark = isReadSurfaceDark
        self.hasLuminousRim = hasLuminousRim
        self.usesGlassTextShadow = usesGlassTextShadow
        self.windowTintAlpha = windowTintAlpha
        self.paneAltTintAlpha = paneAltTintAlpha
        self.chromeTintHex = chromeTintHex
        self.chromeTintAlpha = chromeTintAlpha
        self.cardSurfaceHex = cardSurfaceHex
        self.cardSurfaceAlpha = cardSurfaceAlpha
        self.cardHoverHex = cardHoverHex
        self.cardHoverAlpha = cardHoverAlpha
        self.controlFillHex = controlFillHex
        self.controlFillAlpha = controlFillAlpha
        self.controlActiveHex = controlActiveHex
        self.controlActiveAlpha = controlActiveAlpha
        self.surfaceReadHex = surfaceReadHex
        self.surfaceReadAlpha = surfaceReadAlpha
        self.surfaceReadBorderHex = surfaceReadBorderHex
        self.surfaceReadBorderAlpha = surfaceReadBorderAlpha
        self.readTextPrimaryHex = readTextPrimaryHex ?? textPrimaryHex
        self.readTextSecondaryHex = readTextSecondaryHex ?? textSecondaryHex
        self.readTextSecondaryAlpha = readTextSecondaryAlpha
        self.codeBlockHex = codeBlockHex
        self.codeBlockAlpha = codeBlockAlpha
        self.bubbleUserHex = bubbleUserHex ?? accentPrimaryHex
        self.bubbleUserAlpha = bubbleUserAlpha
        self.bubbleUserTextHex = bubbleUserTextHex
        self.bubbleAIHex = bubbleAIHex ?? bgPaneAltHex
        self.bubbleAIAlpha = bubbleAIAlpha
        self.bubbleAITextHex = bubbleAITextHex ?? textPrimaryHex
        self.accentForegroundHex = accentForegroundHex
        self.accentSoftAlpha = accentSoftAlpha
        self.borderOuterHex = borderOuterHex
        self.borderOuterAlpha = borderOuterAlpha
        self.borderCardHex = borderCardHex
        self.borderCardAlpha = borderCardAlpha
        self.borderSubtleHex = borderSubtleHex
        self.borderSubtleAlpha = borderSubtleAlpha
        self.borderStrongHex = borderStrongHex
        self.borderStrongAlpha = borderStrongAlpha
        self.textSecondaryAlpha = textSecondaryAlpha
        self.textTertiaryHex = textTertiaryHex
        self.textTertiaryAlpha = textTertiaryAlpha
    }
}

// MARK: - Global Hotkeys

public struct KeyCombo: Equatable, Codable, Sendable {
    public let keyCode: UInt32
    public let carbonModifiers: UInt32
    public let displayString: String

    public init(keyCode: UInt32, carbonModifiers: UInt32, displayString: String) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.displayString = displayString
    }

    public init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.displayString = Self.formattedDisplayString(keyCode: keyCode, carbonModifiers: carbonModifiers)
    }

    public static func carbonModifiers(
        command: Bool,
        option: Bool,
        control: Bool,
        shift: Bool
    ) -> UInt32 {
        var mask: UInt32 = 0
        if command { mask |= UInt32(cmdKey) }
        if option { mask |= UInt32(optionKey) }
        if control { mask |= UInt32(controlKey) }
        if shift { mask |= UInt32(shiftKey) }
        return mask
    }

    /// True if `keyCode` and `carbonModifiers` match regardless of display string formatting.
    public func matches(_ other: KeyCombo) -> Bool {
        keyCode == other.keyCode && carbonModifiers == other.carbonModifiers
    }

    /// Requires at least one of Command/Control/Option, or a function key F1–F12,
    /// so users cannot accidentally hijack normal typing keys globally.
    public var isValidGlobalHotkey: Bool {
        let hasPrimaryModifier = (carbonModifiers & UInt32(cmdKey | optionKey | controlKey)) != 0
        return hasPrimaryModifier || Self.isFunctionKeyCode(keyCode)
    }

    public static func isFunctionKeyCode(_ keyCode: UInt32) -> Bool {
        switch Int(keyCode) {
        case kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6,
             kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12:
            return true
        default:
            return false
        }
    }

    public static func isModifierOnlyKeyCode(_ keyCode: UInt32) -> Bool {
        switch Int(keyCode) {
        case kVK_Command, kVK_RightCommand, kVK_Shift, kVK_RightShift,
             kVK_Option, kVK_RightOption, kVK_Control, kVK_RightControl,
             kVK_CapsLock, kVK_Function:
            return true
        default:
            return false
        }
    }

    public static func formattedDisplayString(keyCode: UInt32, carbonModifiers: UInt32) -> String {
        var prefix = ""
        if (carbonModifiers & UInt32(controlKey)) != 0 { prefix += "⌃" }
        if (carbonModifiers & UInt32(optionKey)) != 0 { prefix += "⌥" }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { prefix += "⇧" }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { prefix += "⌘" }
        return prefix + keyName(for: keyCode)
    }

    public static func keyName(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_ANSI_A: "A"
        case kVK_ANSI_B: "B"
        case kVK_ANSI_C: "C"
        case kVK_ANSI_D: "D"
        case kVK_ANSI_E: "E"
        case kVK_ANSI_F: "F"
        case kVK_ANSI_G: "G"
        case kVK_ANSI_H: "H"
        case kVK_ANSI_I: "I"
        case kVK_ANSI_J: "J"
        case kVK_ANSI_K: "K"
        case kVK_ANSI_L: "L"
        case kVK_ANSI_M: "M"
        case kVK_ANSI_N: "N"
        case kVK_ANSI_O: "O"
        case kVK_ANSI_P: "P"
        case kVK_ANSI_Q: "Q"
        case kVK_ANSI_R: "R"
        case kVK_ANSI_S: "S"
        case kVK_ANSI_T: "T"
        case kVK_ANSI_U: "U"
        case kVK_ANSI_V: "V"
        case kVK_ANSI_W: "W"
        case kVK_ANSI_X: "X"
        case kVK_ANSI_Y: "Y"
        case kVK_ANSI_Z: "Z"
        case kVK_ANSI_0: "0"
        case kVK_ANSI_1: "1"
        case kVK_ANSI_2: "2"
        case kVK_ANSI_3: "3"
        case kVK_ANSI_4: "4"
        case kVK_ANSI_5: "5"
        case kVK_ANSI_6: "6"
        case kVK_ANSI_7: "7"
        case kVK_ANSI_8: "8"
        case kVK_ANSI_9: "9"
        case kVK_ANSI_Minus: "-"
        case kVK_ANSI_Equal: "="
        case kVK_ANSI_LeftBracket: "["
        case kVK_ANSI_RightBracket: "]"
        case kVK_ANSI_Backslash: "\\"
        case kVK_ANSI_Semicolon: ";"
        case kVK_ANSI_Quote: "'"
        case kVK_ANSI_Comma: ","
        case kVK_ANSI_Period: "."
        case kVK_ANSI_Slash: "/"
        case kVK_ANSI_Grave: "`"
        case kVK_Space: "Space"
        case kVK_Return: "↩"
        case kVK_Tab: "⇥"
        case kVK_Delete: "⌫"
        case kVK_ForwardDelete: "⌦"
        case kVK_LeftArrow: "←"
        case kVK_RightArrow: "→"
        case kVK_UpArrow: "↑"
        case kVK_DownArrow: "↓"
        case kVK_F1: "F1"
        case kVK_F2: "F2"
        case kVK_F3: "F3"
        case kVK_F4: "F4"
        case kVK_F5: "F5"
        case kVK_F6: "F6"
        case kVK_F7: "F7"
        case kVK_F8: "F8"
        case kVK_F9: "F9"
        case kVK_F10: "F10"
        case kVK_F11: "F11"
        case kVK_F12: "F12"
        default: "Key(\(keyCode))"
        }
    }
}

public enum HotkeyAction: String, CaseIterable, Codable, Sendable, Identifiable {
    case captureArea = "capture_area"
    case ocrArea = "ocr_area"
    case recordScreen = "record_screen"
    case clipboardHistory = "clipboard_history"
    case askActiveWindow = "ask_active_window"
    case togglePins = "toggle_pins"
    case repeatLastCapture = "repeat_last_capture"
    case colorPicker = "color_picker"

    public var id: String { rawValue }

    public var isCoreWorkflow: Bool {
        switch self {
        case .captureArea, .ocrArea, .recordScreen, .clipboardHistory, .askActiveWindow:
            true
        case .togglePins, .repeatLastCapture, .colorPicker:
            false
        }
    }

    public var displayTitle: String {
        localizedTitle(for: .zhHans)
    }

    public func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .captureArea: L10n.text("截图选区与桌面贴图", "Area Screenshot & Desktop Pin", language: language)
        case .ocrArea: L10n.text("截图 OCR 与双栏翻译 / 问答", "OCR Capture & Split Translate / AI", language: language)
        case .recordScreen: L10n.text("区域 / 全屏屏幕录制", "Area / Fullscreen Recording", language: language)
        case .clipboardHistory: L10n.text("唤出超级剪贴板", "Open Super Clipboard", language: language)
        case .askActiveWindow: L10n.text("抓取当前活动窗口并问 AI", "Ask AI About Active Window", language: language)
        case .togglePins: L10n.text("一键显示 / 隐藏全部桌面贴图", "Show / Hide All Desktop Pins", language: language)
        case .repeatLastCapture: L10n.text("重复上次截图区域", "Repeat Last Capture Region", language: language)
        case .colorPicker: L10n.text("屏幕取色器", "Screen Color Picker", language: language)
        }
    }

    public var defaultShortcutDescription: String {
        defaultKeyCombo.displayString
    }

    public var defaultKeyCombo: KeyCombo {
        let cmdShift = UInt32(cmdKey | shiftKey)
        let cmdOpt = UInt32(cmdKey | optionKey)
        let cmdCtrl = UInt32(cmdKey | controlKey)
        let cmdCtrlShift = UInt32(cmdKey | controlKey | shiftKey)

        switch self {
        case .captureArea:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: cmdShift, displayString: "⇧⌘A")
        case .ocrArea:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_O), carbonModifiers: cmdShift, displayString: "⇧⌘O")
        case .recordScreen:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_R), carbonModifiers: cmdShift, displayString: "⇧⌘R")
        case .clipboardHistory:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_V), carbonModifiers: cmdShift, displayString: "⇧⌘V")
        case .askActiveWindow:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: cmdOpt, displayString: "⌥⌘A")
        case .togglePins:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_P), carbonModifiers: cmdOpt, displayString: "⌥⌘P")
        case .repeatLastCapture:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: cmdCtrlShift, displayString: "⌃⇧⌘A")
        case .colorPicker:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_C), carbonModifiers: cmdCtrl, displayString: "⌃⌘C")
        }
    }
}

// MARK: - macOS Permissions

public enum SystemPermissionKind: String, CaseIterable, Sendable {
    case screenRecording
    case accessibility
    case microphone
    case speechRecognition

    public var systemSettingsURL: URL? {
        switch self {
        case .screenRecording:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        case .accessibility:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        case .microphone:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        case .speechRecognition:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")
        }
    }
}

public struct PermissionSnapshot: Equatable, Sendable {
    public let screenRecording: Bool
    public let accessibility: Bool
    public let microphone: Bool
    public let speechRecognition: Bool

    public init(
        screenRecording: Bool,
        accessibility: Bool,
        microphone: Bool,
        speechRecognition: Bool = false
    ) {
        self.screenRecording = screenRecording
        self.accessibility = accessibility
        self.microphone = microphone
        self.speechRecognition = speechRecognition
    }

    /// Core capture/OCR/AI workflows only require Screen Recording; Accessibility is optional (auto-paste).
    public var isCaptureReady: Bool {
        screenRecording
    }

    public var isCoreReady: Bool {
        screenRecording && accessibility
    }
}

public struct PermissionChecker: Sendable {
    public init() {}

    public func currentStatus() -> PermissionSnapshot {
        let screenRecording = CGPreflightScreenCaptureAccess()
        let accessibility = AXIsProcessTrusted()
        let microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let speechRecognition = SFSpeechRecognizer.authorizationStatus() == .authorized
        return PermissionSnapshot(
            screenRecording: screenRecording,
            accessibility: accessibility,
            microphone: microphone,
            speechRecognition: speechRecognition
        )
    }

    @MainActor
    public func openSystemSettings(for kind: SystemPermissionKind) {
        if kind == .screenRecording {
            _ = CGRequestScreenCaptureAccess()
        }
        guard let url = kind.systemSettingsURL else { return }
        NSWorkspace.shared.open(url)
    }
}
