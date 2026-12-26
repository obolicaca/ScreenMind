import AppKit
import ScreenMindCore
import SwiftUI

/// ScreenMind's original macOS Control Center-style Menu Bar NSPopover (312pt wide).
/// Zero duplicate menu clutter: 2x2 core pillars + active-window AI hero + 3 atomic tools + minimal footer.
struct MenuBarPopoverView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.settingsStore = coordinator.settingsStore
    }

    private var theme: AppTheme {
        settingsStore.settings.theme
    }

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var lang: AppLanguage {
        settingsStore.settings.language
    }

    var body: some View {
        VStack(spacing: 9) {
            // 1. Minimal brand header + live permission pill
            HStack {
                HStack(spacing: 7) {
                    let iconTheme: AppTheme = settingsStore.settings.syncIconWithTheme ? theme : .appleMonochrome
                    Image(nsImage: BrandIcons.appIconImage(for: iconTheme, style: settingsStore.settings.logoStyle, size: 40))
                        .resizable()
                        .frame(width: 20, height: 20)
                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                    Text(AppConstants.appName)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.textPrimaryColor)
                        .glassTextShadow(palette)
                }

                Spacer()

                Button {
                    coordinator.openSettings(tab: .permissions)
                } label: {
                    let dotColor: Color = coordinator.permissions.isCoreReady
                        ? palette.statusSuccessColor
                        : (coordinator.permissions.isCaptureReady
                            ? palette.statusSuccessColor
                            : palette.statusDangerColor)
                    let pillText: String = coordinator.permissions.isCoreReady
                        ? L10n.text("权限已就绪", "Ready", language: lang)
                        : (coordinator.permissions.isCaptureReady
                            ? L10n.text("录屏已就绪", "Capture Ready", language: lang)
                            : L10n.text("待授权", "Setup Needed", language: lang))
                    HStack(spacing: 5) {
                        Circle()
                            .fill(dotColor)
                            .frame(width: 6.5, height: 6.5)
                        Text(pillText)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(palette.textSecondaryColor)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Capsule().fill(palette.cardSurfaceColor))
                    .overlay(Capsule().strokeBorder(palette.cardBorderColor, lineWidth: 1))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            // 1B. Live active recording status banner (when recording/paused)
            if coordinator.isRecordingActive {
                HStack(spacing: 8) {
                    Circle()
                        .fill(coordinator.isRecordingPaused ? palette.statusWarningColor : palette.accentPrimaryColor)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(
                            coordinator.isRecordingPaused
                                ? L10n.text("已暂停", "Paused", language: lang)
                                : L10n.text("录屏中", "Recording", language: lang)
                        )
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)
                        Text(coordinator.recordingElapsedText)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(palette.textSecondaryColor)
                    }
                    Spacer()
                    Button {
                        coordinator.toggleActiveRecordingPause()
                    } label: {
                        Image(systemName: coordinator.isRecordingPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.textPrimaryColor)
                            .frame(width: 24, height: 24)
                            .background(palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .darkTooltip(
                        coordinator.isRecordingPaused
                            ? L10n.text("继续", "Resume", language: lang)
                            : L10n.text("暂停", "Pause", language: lang),
                        edge: .top
                    )

                    let recordShortcut = settingsStore.settings.shortcutDisplay(for: .recordScreen)
                    Button {
                        coordinator.onClosePopover?()
                        coordinator.stopActiveRecordingAndOpenStudio()
                    } label: {
                        Text(AppCopy.stop(lang))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.accentForegroundColor)
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .background(palette.accentPrimaryColor)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .darkTooltip(
                        L10n.text(
                            "停止并打开工作台 (\(recordShortcut))",
                            "Stop & Open Studio (\(recordShortcut))",
                            language: lang
                        ),
                        edge: .top,
                        alignment: .trailing
                    )
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(palette.cardSurfaceColor)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(
                            coordinator.isRecordingPaused
                                ? palette.statusWarningColor.opacity(0.45)
                                : palette.accentPrimaryColor.opacity(0.48),
                            lineWidth: 1
                        )
                )
            }

            // 2. 2x2 Core Workflow Tiles (strict 1:1 mapping to Sub-PRDs 02–05)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                workflowTile(
                    icon: "crop",
                    title: L10n.text("截图与贴图", "Capture & Pin", language: lang),
                    subtitle: L10n.text("选区 · 窗口吸附 · Pin", "Area · Snap · Pin", language: lang),
                    shortcut: settingsStore.settings.shortcutDisplay(for: .captureArea),
                    action: .captureArea
                )
                workflowTile(
                    icon: "text.viewfinder",
                    title: L10n.text("OCR 与翻译", "OCR & Translate", language: lang),
                    subtitle: L10n.text("本地识字 · 双栏问答", "Offline OCR · Split AI", language: lang),
                    shortcut: settingsStore.settings.shortcutDisplay(for: .ocrArea),
                    action: .ocrArea
                )
                workflowTile(
                    icon: "record.circle",
                    title: L10n.text("屏幕录制", "Screen Record", language: lang),
                    subtitle: L10n.text("区域 / 全屏 · 剪辑导出", "Region · Trim · GIF/MP4", language: lang),
                    shortcut: settingsStore.settings.shortcutDisplay(for: .recordScreen),
                    action: .recordScreen
                )
                workflowTile(
                    icon: "clipboard",
                    title: L10n.text("超级剪贴板", "Super Clipboard", language: lang),
                    subtitle: L10n.text("历史记忆 · 图内 OCR", "FTS5 · Image OCR", language: lang),
                    shortcut: settingsStore.settings.shortcutDisplay(for: .clipboardHistory),
                    action: .clipboardHistory
                )
            }

            // 3. Signature ScreenMind hero strip: capture frontmost active window -> AI
            let displayFrontmostApp = coordinator.frontmostAppName == "桌面"
                ? L10n.text("桌面", "Desktop", language: lang)
                : coordinator.frontmostAppName
            MenuBarHeroStripButton(
                title: L10n.text("抓当前窗口问 AI", "Ask AI on Window", language: lang),
                subtitle: displayFrontmostApp,
                shortcut: settingsStore.settings.shortcutDisplay(for: .askActiveWindow),
                palette: palette
            ) {
                coordinator.trigger(.askActiveWindow)
            }

            // 4. Three independent atomic utility pills
            HStack(spacing: 6) {
                utilityPill(
                    icon: coordinator.pinsVisible ? "pin" : "pin.slash",
                    label: coordinator.pinsVisible
                        ? L10n.text("贴图 (\(coordinator.activePinCount))", "Pins (\(coordinator.activePinCount))", language: lang)
                        : L10n.text("已隐藏 (\(coordinator.activePinCount))", "Hidden (\(coordinator.activePinCount))", language: lang),
                    isHighlighted: coordinator.activePinCount > 0 && coordinator.pinsVisible
                ) {
                    coordinator.trigger(.togglePins)
                }

                utilityPill(
                    icon: "arrow.counterclockwise",
                    label: L10n.text("重复选区", "Repeat", language: lang),
                    isHighlighted: false
                ) {
                    coordinator.trigger(.repeatLastCapture)
                }

                utilityPill(
                    icon: "eyedropper",
                    label: L10n.text("屏幕取色", "Color", language: lang),
                    isHighlighted: false
                ) {
                    coordinator.trigger(.colorPicker)
                }
            }

            if coordinator.clickThroughPinCount > 0 {
                Button {
                    coordinator.restoreClickThroughPins()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "cursorarrow.click")
                            .font(.system(size: 11, weight: .semibold))
                        Text(L10n.text("穿透贴图 (\(coordinator.clickThroughPinCount))", "Click-Through (\(coordinator.clickThroughPinCount))", language: lang))
                            .font(.system(size: 11.2, weight: .medium))
                        Spacer()
                        Text(L10n.text("退出穿透", "Exit", language: lang))
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.textSecondaryColor)
                    }
                    .foregroundStyle(palette.textPrimaryColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(palette.cardSurfaceColor)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(palette.cardBorderColor, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }

            Rectangle()
                .fill(palette.subtleBorderColor)
                .frame(height: 1)

            // 5. Minimal footer
            HStack {
                Button {
                    coordinator.openSettings()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 11.5))
                        Text(L10n.text("偏好设置…", "Settings…", language: lang))
                            .font(.system(size: 11.8, weight: .medium))
                        Text("⌘,")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(palette.textTertiaryColor)
                    }
                    .foregroundStyle(palette.textSecondaryColor)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    NSApp.terminate(nil)
                } label: {
                    HStack(spacing: 4) {
                        Text(L10n.text("退出", "Quit", language: lang))
                            .font(.system(size: 11.8, weight: .medium))
                        Text("⌘Q")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(palette.textTertiaryColor)
                    }
                    .foregroundStyle(palette.textSecondaryColor)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 2)
        }
        .padding(11)
        .frame(width: 312)
        .background(popoverBackground)
        .preferredColorScheme(theme.swiftUIColorScheme)
        .environment(\.locale, lang.locale)
        .tint(palette.accentPrimaryColor)
    }

    @ViewBuilder
    private var popoverBackground: some View {
        if palette.isGlass {
            // Single unified glass backdrop is rendered inside `NSPopoverFrame` by `ThemeWindowStyler`
            // so the top pointing arrow and popover body share one continuous layer without double-stacking.
            Color.clear
        } else {
            Color(hex: palette.bgCanvasHex)
        }
    }

    private func workflowTile(
        icon: String,
        title: String,
        subtitle: String,
        shortcut: String,
        action: HotkeyAction
    ) -> some View {
        MenuBarWorkflowTileButton(
            icon: icon,
            title: title,
            subtitle: subtitle,
            shortcut: shortcut,
            palette: palette
        ) {
            coordinator.trigger(action)
        }
    }

    private func utilityPill(
        icon: String,
        label: String,
        isHighlighted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        MenuBarUtilityPillButton(
            icon: icon,
            label: label,
            isHighlighted: isHighlighted,
            palette: palette,
            action: action
        )
    }
}

private extension ThemePalette {
    /// Unified full-card accent wash when hovering (or actively highlighting) Control Center tiles
    /// across all 6 built-in themes (2 solid + 4 glass).
    @ViewBuilder
    func popoverTileFill(isHovered: Bool, isHighlighted: Bool = false) -> some View {
        if isHovered || isHighlighted {
            ZStack {
                cardSurfaceColor
                accentSoftColor
                if isHovered && isHighlighted {
                    accentPrimaryColor.opacity(isGlass ? 0.10 : 0.06)
                }
            }
        } else {
            cardSurfaceColor
        }
    }

    func popoverTileBorder(isHovered: Bool, isHighlighted: Bool = false) -> Color {
        if isHovered || isHighlighted {
            return accentPrimaryColor.opacity(isGlass ? 0.54 : 0.36)
        }
        return cardBorderColor
    }

    func popoverIconChipFill(isHovered: Bool) -> Color {
        guard isHovered else { return controlFillColor }
        return isDarkSurface ? Color.white.opacity(0.14) : Color.white.opacity(0.76)
    }
}

private struct MenuBarHeroStripButton: View {
    let title: String
    let subtitle: String
    let shortcut: String
    let palette: ThemePalette
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button {
            isHovered = false
            action()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "macwindow")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isHovered ? palette.accentInkColor : palette.textPrimaryColor)
                    .frame(width: 26, height: 26)
                    .background(palette.popoverIconChipFill(isHovered: isHovered))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 12.2, weight: .semibold))
                        .foregroundStyle(isHovered ? palette.accentInkColor : palette.textPrimaryColor)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.textSecondaryColor)
                        .lineLimit(1)
                }

                Spacer()

                Text(shortcut)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(isHovered ? palette.accentInkColor.opacity(0.82) : palette.textTertiaryColor)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(palette.popoverTileFill(isHovered: isHovered))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(palette.popoverTileBorder(isHovered: isHovered), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .animation(.easeOut(duration: 0.12), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .onDisappear { isHovered = false }
    }
}

private struct MenuBarWorkflowTileButton: View {
    let icon: String
    let title: String
    let subtitle: String
    let shortcut: String
    let palette: ThemePalette
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button {
            isHovered = false
            action()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isHovered ? palette.accentInkColor : palette.textPrimaryColor)
                        .frame(width: 24, height: 24)
                        .background(palette.popoverIconChipFill(isHovered: isHovered))
                        .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    Spacer()
                    Text(shortcut)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(isHovered ? palette.accentInkColor.opacity(0.82) : palette.textTertiaryColor)
                }

                Text(title)
                    .font(.system(size: 12.2, weight: .semibold))
                    .foregroundStyle(isHovered ? palette.accentInkColor : palette.textPrimaryColor)
                Text(subtitle)
                    .font(.system(size: 10.2))
                    .foregroundStyle(palette.textSecondaryColor)
                    .lineLimit(1)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.popoverTileFill(isHovered: isHovered))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(palette.popoverTileBorder(isHovered: isHovered), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .animation(.easeOut(duration: 0.12), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .onDisappear { isHovered = false }
    }
}

private struct MenuBarUtilityPillButton: View {
    let icon: String
    let label: String
    let isHighlighted: Bool
    let palette: ThemePalette
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let isEmphasized = isHovered || isHighlighted
        return Button {
            isHovered = false
            action()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: isEmphasized ? .semibold : .medium))
                    .foregroundStyle(isEmphasized ? palette.accentInkColor : palette.textPrimaryColor)
                    .frame(width: 22, height: 22)
                Text(label)
                    .font(.system(size: 10.5, weight: isEmphasized ? .semibold : .medium))
                    .foregroundStyle(isEmphasized ? palette.accentInkColor : palette.textPrimaryColor)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(palette.popoverTileFill(isHovered: isHovered, isHighlighted: isHighlighted))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.popoverTileBorder(isHovered: isHovered, isHighlighted: isHighlighted), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .animation(.easeOut(duration: 0.12), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .onDisappear { isHovered = false }
    }
}
