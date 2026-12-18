import AppKit
import ScreenMindCore
import SwiftUI

struct UnifiedExportOption: Identifiable {
    let id: String
    let symbol: String
    let title: String
    let extensionBadge: String
    let action: (ExportSaveMode) -> Void
}

/// Unified Scheme-3 export popover used across Screenshot/Pin toolbar, OCR workbench,
/// Screen Recorder studio, and Super Clipboard detail pane.
struct UnifiedExportPopoverView: View {
    let defaultDirectoryDisplay: String
    let options: [UnifiedExportOption]
    let palette: ThemePalette
    let language: AppLanguage
    let onDismiss: () -> Void

    @State private var saveMode: ExportSaveMode

    init(
        initialMode: ExportSaveMode,
        defaultDirectoryDisplay: String,
        options: [UnifiedExportOption],
        palette: ThemePalette,
        language: AppLanguage,
        onDismiss: @escaping () -> Void
    ) {
        self._saveMode = State(initialValue: initialMode)
        self.defaultDirectoryDisplay = defaultDirectoryDisplay
        self.options = options
        self.palette = palette
        self.language = language
        self.onDismiss = onDismiss
    }

    static func abbreviatedDirectoryPath(_ url: URL) -> String {
        let home = NSHomeDirectory()
        var path = url.path
        if path.hasPrefix(home) {
            path = "~" + path.dropFirst(home.count)
        }
        if !path.hasSuffix("/") {
            path += "/"
        }
        return path
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            modeSegmentedToggle

            Rectangle()
                .fill(palette.subtleBorderColor)
                .frame(height: 1)

            VStack(alignment: .leading, spacing: 2) {
                ForEach(options) { option in
                    UnifiedExportOptionRow(option: option, palette: palette) {
                        let chosenMode = saveMode
                        onDismiss()
                        option.action(chosenMode)
                    }
                }
            }

            Rectangle()
                .fill(palette.subtleBorderColor)
                .frame(height: 1)

            Text(footerPathText)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(palette.textSecondaryColor)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 4)
        }
        .padding(8)
        .frame(width: 218)
        .themedPopoverChrome(palette: palette)
    }

    private var footerPathText: String {
        switch saveMode {
        case .defaultDirectory:
            return defaultDirectoryDisplay
        case .askEveryTime:
            return L10n.text("选择保存位置", "Choose folder", language: language)
        }
    }

    private var modeSegmentedToggle: some View {
        HStack(spacing: 3) {
            modeSegmentButton(
                title: L10n.text("一键保存", "Quick Save", language: language),
                mode: .defaultDirectory
            )
            modeSegmentButton(
                title: L10n.text("另存为…", "Save As…", language: language),
                mode: .askEveryTime
            )
        }
        .padding(2.5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(palette.isDarkSurface ? Color.white.opacity(0.07) : Color.black.opacity(0.055))
        )
    }

    private func modeSegmentButton(title: String, mode: ExportSaveMode) -> some View {
        let active = saveMode == mode
        return Button {
            withAnimation(.easeOut(duration: 0.12)) {
                saveMode = mode
            }
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? palette.accentForegroundColor : palette.textSecondaryColor)
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(active ? palette.accentPrimaryColor : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct UnifiedExportOptionRow: View {
    let option: UnifiedExportOption
    let palette: ThemePalette
    let onTap: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Image(systemName: option.symbol)
                    .font(.system(size: 12.2, weight: .regular))
                    .frame(width: 16, alignment: .center)
                    .foregroundStyle(isHovered ? palette.accentInkColor : palette.textSecondaryColor)

                Text(option.title)
                    .font(.system(size: 12.2, weight: .medium))
                    .foregroundStyle(palette.textPrimaryColor)
                    .lineLimit(1)

                Spacer(minLength: 8)

                if !option.extensionBadge.isEmpty {
                    Text(option.extensionBadge)
                        .font(.system(size: 10.8, design: .monospaced))
                        .foregroundStyle(isHovered ? palette.accentInkColor : palette.textSecondaryColor.opacity(0.85))
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: CompactPopoverTokens.itemCornerRadius, style: .continuous)
                    .fill(
                        isHovered
                            ? palette.accentPrimaryColor.opacity(palette.isDarkSurface ? 0.22 : 0.13)
                            : Color.clear
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.10)) {
                isHovered = hovering
            }
        }
    }
}
