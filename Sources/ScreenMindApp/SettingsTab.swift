import ScreenMindCore
import SwiftUI

public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    // Exact 10-item finalized order per Sub-PRD 01
    case appearance
    case models
    case mcp
    case ocr
    case search
    case voice
    case capture
    case clipboard
    case hotkeys
    case about
    case permissions

    public var id: String { rawValue }

    public var title: String {
        localizedTitle(for: .zhHans)
    }

    public func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .appearance: L10n.text("外观与主题", "Appearance", language: language)
        case .models: L10n.text("大模型", "AI Models", language: language)
        case .mcp: L10n.text("MCP 扩展", "MCP Tools", language: language)
        case .ocr: L10n.text("OCR 与翻译", "OCR & Translate", language: language)
        case .search: L10n.text("搜索与联网", "Web Search", language: language)
        case .voice: L10n.text("语音输入", "Voice Input", language: language)
        case .capture: L10n.text("截图与录制", "Capture & Record", language: language)
        case .clipboard: L10n.text("剪贴板", "Clipboard", language: language)
        case .hotkeys: L10n.text("快捷键", "Shortcuts", language: language)
        case .about: L10n.text("关于", "About", language: language)
        case .permissions: L10n.text("系统权限", "Permissions", language: language)
        }
    }

    public var symbolName: String {
        switch self {
        case .appearance: "sun.max"
        case .models: "cpu"
        case .mcp: "point.3.connected.trianglepath.dotted"
        case .ocr: "text.viewfinder"
        case .search: "magnifyingglass"
        case .voice: "waveform.and.mic"
        case .capture: "record.circle"
        case .clipboard: "clipboard"
        case .hotkeys: "keyboard"
        case .about: "info.circle"
        case .permissions: "checkmark.shield"
        }
    }

    public var sectionHeader: String? {
        localizedSectionHeader(for: .zhHans)
    }

    public func localizedSectionHeader(for language: AppLanguage) -> String? {
        switch self {
        case .appearance: L10n.text("基础", "General", language: language)
        case .models: L10n.text("智能与检索", "AI & Search", language: language)
        case .capture: L10n.text("捕获与效率", "Capture & Tools", language: language)
        case .about: L10n.text("系统", "System", language: language)
        default: nil
        }
    }
}

struct ModuleStubSheetView: View {
    let title: String
    let subtitle: String
    let palette: ThemePalette
    var language: AppLanguage = .zhHans
    let onOpenSettings: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
            }

            Text(subtitle)
                .font(.system(size: 12.5))
                .foregroundStyle(palette.textSecondaryColor)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            HStack {
                SettingsSecondaryButton(palette: palette, action: onOpenSettings) {
                    Text(L10n.text("打开偏好设置…", "Open Preferences…", language: language))
                }
                Spacer()
                SettingsPrimaryButton(
                    title: L10n.text("知道了", "OK", language: language),
                    palette: palette,
                    action: onClose
                )
            }
        }
        .padding(20)
        .frame(width: 420, height: 186)
        .background(palette.isGlass ? palette.windowTintColor : Color(hex: palette.bgWindowHex))
        .preferredColorScheme(palette.isDarkSurface ? .dark : .light)
    }
}
