import ScreenMindCore
import SwiftUI

public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    // Exact 10-item finalized order per Sub-PRD 01
    case appearance
    case models
    case mcp
    case ocr
    case search
    case capture
    case clipboard
    case hotkeys
    case about
    case permissions

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .appearance: "外观与主题"
        case .models: "大模型"
        case .mcp: "MCP 扩展"
        case .ocr: "OCR 与翻译"
        case .search: "搜索与联网"
        case .capture: "截图与录制"
        case .clipboard: "剪贴板"
        case .hotkeys: "快捷键"
        case .about: "关于"
        case .permissions: "系统权限"
        }
    }

    public var symbolName: String {
        switch self {
        case .appearance: "sun.max"
        case .models: "cpu"
        case .mcp: "point.3.connected.trianglepath.dotted"
        case .ocr: "text.viewfinder"
        case .search: "magnifyingglass"
        case .capture: "record.circle"
        case .clipboard: "clipboard"
        case .hotkeys: "keyboard"
        case .about: "info.circle"
        case .permissions: "checkmark.shield"
        }
    }

    public var sectionHeader: String? {
        switch self {
        case .appearance: "基础"
        case .models: "智能与检索"
        case .capture: "捕获与效率"
        case .about: "系统"
        default: nil
        }
    }
}

struct ModuleStubSheetView: View {
    let title: String
    let subtitle: String
    let palette: ThemePalette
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
                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            HStack {
                Button("打开偏好设置…", action: onOpenSettings)
                    .buttonStyle(.bordered)
                Spacer()
                Button("知道了", action: onClose)
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: palette.accentPrimaryHex))
            }
        }
        .padding(20)
        .frame(width: 420, height: 186)
        .background(Color(hex: palette.bgWindowHex))
    }
}
