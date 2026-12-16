import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI

/// Compact native macOS Preferences window (790pt default: 206pt grouped sidebar + resizable content).
/// Strictly implements all 11 tabs with unified theme chrome (`Apple Monochrome` & `Citrus Frost`)
/// and 100% live bilingual (`简体中文` / `English`) switching.
struct SettingsWindowView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.settingsStore = coordinator.settingsStore
    }

    private var palette: ThemePalette {
        settingsStore.settings.theme.palette
    }

    private var lang: AppLanguage {
        settingsStore.settings.language
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            contentArea
        }
        .frame(minWidth: 720, idealWidth: 790, minHeight: 520, idealHeight: 560)
        .background(Color(hex: palette.bgPaneAltHex))
        .preferredColorScheme(.light)
    }

    // MARK: - Left Sidebar (206pt)

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(SettingsTab.allCases) { tab in
                    if let header = tab.localizedSectionHeader(for: lang) {
                        Text(header)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.78))
                            .padding(.horizontal, 10)
                            .padding(.top, tab == .appearance ? 2 : 10)
                            .padding(.bottom, 2)
                    }

                    let isSelected = coordinator.selectedSettingsTab == tab
                    Button {
                        coordinator.selectedSettingsTab = tab
                        if tab == .permissions {
                            coordinator.refreshRuntimeStatus()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: tab.symbolName)
                                .font(.system(size: 12.5, weight: .medium))
                                .frame(width: 16)
                                .foregroundStyle(isSelected ? Color(hex: palette.accentPrimaryHex) : Color(hex: palette.textSecondaryHex))
                            Text(tab.localizedTitle(for: lang))
                                .font(.system(size: 12.8, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? Color(hex: palette.textPrimaryHex) : Color(hex: palette.textSecondaryHex))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6.5)
                        .background(isSelected ? Color(hex: palette.bgWindowHex) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                .stroke(isSelected ? Color.black.opacity(0.10) : Color.clear, lineWidth: 1)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
        }
        .frame(width: 206)
        .background(Color(hex: palette.bgPaneAltHex))
    }

    // MARK: - Right Content Pane (cards max 560pt)

    private var contentArea: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch coordinator.selectedSettingsTab {
                case .appearance: appearancePane
                case .models: SettingsModelsPaneView(coordinator: coordinator, settingsStore: settingsStore)
                case .mcp: SettingsMCPPaneView(coordinator: coordinator, settingsStore: settingsStore)
                case .ocr: ocrPane
                case .search: SettingsSearchPaneView(coordinator: coordinator, settingsStore: settingsStore)
                case .voice: SettingsVoicePaneView(coordinator: coordinator, settingsStore: settingsStore)
                case .capture: captureAndRecordingPane
                case .clipboard: SettingsClipboardPaneView(coordinator: coordinator, settingsStore: settingsStore)
                case .hotkeys: hotkeysPane
                case .about: aboutPane
                case .permissions: permissionsPane
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(hex: palette.bgPaneAltHex))
    }

    // MARK: - 1. 外观与主题

    private var appearancePane: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneHeader(
                icon: "sun.max",
                title: L10n.text("外观、主题与界面语言", "Appearance & Language", language: lang),
                subtitle: L10n.text(
                    "精选两套克制的 macOS 原生亮色主题，并支持简体中文与 English 实时切换。",
                    "Choose between two crisp native macOS light themes and switch UI language live between Chinese & English.",
                    language: lang
                ),
                palette: palette
            )

            HStack(spacing: 12) {
                ForEach(AppTheme.allCases) { theme in
                    let active = settingsStore.settings.theme == theme
                    Button {
                        coordinator.setTheme(theme)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 9) {
                                Image(nsImage: BrandIcons.appIconImage(for: theme, size: 64))
                                    .resizable()
                                    .frame(width: 30, height: 30)
                                    .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(theme.localizedDisplayName(for: lang))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                                    Text(
                                        L10n.text(
                                            "配套图标：\(theme.localizedIconDisplayName(for: lang))",
                                            "Icon: \(theme.localizedIconDisplayName(for: lang))",
                                            language: lang
                                        )
                                    )
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                                    .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            Text(theme.localizedSummary(for: lang))
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(13)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(Color(hex: palette.bgWindowHex))
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(
                                    active ? Color(hex: palette.accentPrimaryHex) : Color.black.opacity(0.10),
                                    lineWidth: active ? 1.8 : 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            SettingsSectionLabel(
                text: L10n.text("界面语言 / Interface Language", "Interface Language / 界面语言", language: lang),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("界面与右键菜单显示语言", "Display & Context Menu Language", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("立即生效于菜单栏、窗口顶栏、右键菜单与提示文案", "Applies immediately to menu bar, titlebars, menus, and tooltips", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    SettingsSegmentedControl(
                        options: AppLanguage.allCases.map { .init(value: $0, title: $0.displayName) },
                        selection: Binding(
                            get: { settingsStore.settings.language },
                            set: { coordinator.setLanguage($0) }
                        ),
                        palette: palette
                    )
                }
                .padding(.vertical, 6)
            }

            SettingsSectionLabel(
                text: L10n.text("窗口与常驻行为", "Window & Launch Behavior", language: lang),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                SettingsToggleRow(
                    title: L10n.text("应用图标跟随主题自动切换", "Sync App Icon with Theme", language: lang),
                    subtitle: L10n.text("切换外观时同步更换应用图标与菜单栏弹出面板图标", "Updates the app icon and menu bar header icon whenever you change theme", language: lang),
                    palette: palette,
                    isOn: Binding(
                        get: { settingsStore.settings.syncIconWithTheme },
                        set: {
                            settingsStore.settings.syncIconWithTheme = $0
                            coordinator.applyAppIconForCurrentTheme()
                        }
                    )
                )
                Divider()
                SettingsToggleRow(
                    title: L10n.text("开机自动启动并常驻顶部菜单栏", "Launch at Login in Menu Bar", language: lang),
                    subtitle: L10n.text("轻量后台运行（LSUIElement），不占用程序坞空间", "Runs quietly in the menu bar without cluttering the macOS Dock", language: lang),
                    palette: palette,
                    isOn: Binding(
                        get: { settingsStore.settings.launchAtLogin },
                        set: { coordinator.setLaunchAtLogin($0) }
                    )
                )
                Divider()
                SettingsToggleRow(
                    title: L10n.text("记住窗口上次尺寸与分栏位置", "Remember Window Size & Split Ratio", language: lang),
                    subtitle: L10n.text("适用于双栏 OCR / 翻译窗口与超级剪贴板浮窗", "Restores your preferred geometry for Split OCR/AI and Super Clipboard", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.rememberWindowGeometry
                )
            }
        }
    }

    // MARK: - 4. OCR 与翻译

    private var normalizedTranslateTargetBinding: Binding<String> {
        Binding(
            get: { SplitPaneLayoutMath.normalizedTranslationTarget(settingsStore.settings.defaultTranslateTarget) },
            set: { settingsStore.settings.defaultTranslateTarget = $0 }
        )
    }

    private var normalizedTranslateStyleBinding: Binding<TranslationStyle> {
        Binding(
            get: { TranslationStyle.from(settingValue: settingsStore.settings.defaultTranslateStyle) },
            set: { settingsStore.settings.defaultTranslateStyle = $0.displayName }
        )
    }

    private var ocrPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneHeader(
                icon: "text.viewfinder",
                title: L10n.text("OCR 识字与双栏翻译", "OCR & Split Translation", language: lang),
                subtitle: L10n.text(
                    "默认离线调用 Apple Vision 毫秒级识字，复杂排版或公式可随时一键升级 AI 视觉精校。",
                    "Fast offline Apple Vision OCR by default, with one-click AI Vision refinement for complex layouts or formulas.",
                    language: lang
                ),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                SettingsToggleRow(
                    title: L10n.text("识别完成后自动复制到剪贴板", "Auto-Copy Recognized Text", language: lang),
                    subtitle: L10n.text("框选即复制，同时记录到超级剪贴板历史", "Copies recognized text immediately and stores it in Super Clipboard history", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.autoCopyAfterOCR
                )
                Divider()
                SettingsToggleRow(
                    title: L10n.text("默认智能合并段落断行", "Smart Merge Paragraph Line Breaks", language: lang),
                    subtitle: L10n.text("修复 PDF 或论文截图产生的多余硬换行", "Cleans up unwanted hard line wraps from PDFs and academic papers", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.mergeOCRLineBreaksByDefault
                )
                Divider()
                HStack(spacing: 12) {
                    Text(L10n.text("AI 增强视觉模型（VLM）", "AI Vision Model (VLM)", language: lang))
                        .font(.system(size: 12.8))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Spacer(minLength: 8)
                    TextField(
                        L10n.text("留空则沿用默认对话模型", "Uses default chat model if blank", language: lang),
                        text: $settingsStore.settings.defaultVLMModelName
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    .frame(width: 220)
                }
                .padding(.vertical, 6)
                Divider()
                HStack(spacing: 12) {
                    Text(L10n.text("默认翻译目标语言", "Default Target Language", language: lang))
                        .font(.system(size: 12.8))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Spacer(minLength: 8)
                    Picker("", selection: normalizedTranslateTargetBinding) {
                        ForEach(["简体中文", "English", "日本語", "한국어", "繁體中文"], id: \.self) { target in
                            Text(target).tag(target)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.vertical, 6)
                Divider()
                HStack(spacing: 12) {
                    Text(L10n.text("默认翻译风格", "Default Translation Style", language: lang))
                        .font(.system(size: 12.8))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Spacer(minLength: 8)
                    Picker("", selection: normalizedTranslateStyleBinding) {
                        ForEach(TranslationStyle.allCases) { style in
                            Text(style.localizedDisplayName(for: lang)).tag(style)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - 7. 截图与录制（含全局双模式本地保存路径管理）

    private static let canonicalRecordingFormats: [String] = [
        "MP4 · H.264（全平台兼容）",
        "MP4 · HEVC H.265（高压缩清晰）",
        "MOV · Apple 原生封装",
        "GIF 动图"
    ]

    private var normalizedRecordingFormatBinding: Binding<String> {
        Binding(
            get: {
                let raw = settingsStore.settings.defaultRecordingFormat
                if Self.canonicalRecordingFormats.contains(raw) {
                    return raw
                }
                let lower = raw.lowercased()
                if lower.contains("gif") { return "GIF 动图" }
                if lower.contains("mov") { return "MOV · Apple 原生封装" }
                if lower.contains("hevc") || lower.contains("265") { return "MP4 · HEVC H.265（高压缩清晰）" }
                return "MP4 · H.264（全平台兼容）"
            },
            set: { settingsStore.settings.defaultRecordingFormat = $0 }
        )
    }

    private var normalizedRecordingFPSBinding: Binding<Int> {
        Binding(
            get: { settingsStore.settings.defaultRecordingFPS == 30 ? 30 : 60 },
            set: { settingsStore.settings.defaultRecordingFPS = $0 }
        )
    }

    private var captureAndRecordingPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneHeader(
                icon: "record.circle",
                title: L10n.text("截图、贴图与屏幕录制", "Capture, Pin & Screen Recording", language: lang),
                subtitle: L10n.text(
                    "统一管理标注贴图、录屏编码以及全局双模式本地导出路径。",
                    "Configure screenshot annotations, desktop pins, screen recording presets, and global save folders.",
                    language: lang
                ),
                palette: palette
            )

            SettingsSectionLabel(
                text: L10n.text("导出方式与默认保存路径（全局生效）", "Export Mode & Default Folders (Global)", language: lang),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("所有导出按钮的默认保存方式", "Default Save Behavior", language: lang))
                            .font(.system(size: 12.8, weight: .semibold))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("支持一键存至默认路径，或每次弹出 macOS 原生路径窗口自选", "Save directly to default folders or prompt with a native save dialog each time", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Picker("", selection: $settingsStore.settings.exportSaveMode) {
                        ForEach(ExportSaveMode.allCases, id: \.self) { mode in
                            Text(mode.localizedDisplayName(for: lang)).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.vertical, 6)

                ForEach(ExportCategory.allCases, id: \.self) { category in
                    Divider()
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(
                                L10n.text(
                                    "\(category.localizedDisplayName(for: lang))默认保存路径",
                                    "Default \(category.localizedDisplayName(for: lang)) Folder",
                                    language: lang
                                )
                            )
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                            Text(settingsStore.settings.displayPath(for: category))
                                .font(.system(size: 11.2, design: .monospaced))
                                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 8)
                        SettingsSecondaryButton(palette: palette, action: {
                            coordinator.pickCustomDirectory(for: category)
                        }) {
                            Text(L10n.text("更改…", "Change…", language: lang))
                        }
                        SettingsSecondaryButton(palette: palette, action: {
                            coordinator.resetDefaultDirectory(for: category)
                        }) {
                            Text(L10n.text("重置", "Reset", language: lang))
                        }
                    }
                    .padding(.vertical, 6)
                }
            }

            SettingsSectionLabel(
                text: L10n.text("截图、贴图与录屏默认参数", "Capture, Pin & Recording Defaults", language: lang),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                SettingsToggleRow(
                    title: L10n.text("点击「✓ 完成」同时贴图到桌面并写入剪贴板", "Pin & Copy on Complete (✓)", language: lang),
                    subtitle: L10n.text("一步完成置顶参照与粘贴分享，并同步后台 OCR", "Pins the screenshot to desktop and copies it to clipboard in one step", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.completeActionPinAndCopy
                )
                Divider()
                SettingsToggleRow(
                    title: L10n.text("贴图状态按 Space 键原地二次标注", "Press Space on Pin for Inline Edit", language: lang),
                    subtitle: L10n.text("不出现全屏暗色遮罩，直接在桌面贴图上增删标注", "Edit annotations directly on a pinned image without dimming the desktop", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.enablePinSpaceInlineEdit
                )
                Divider()
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("默认隐私打码样式", "Default Privacy Mask Style", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("标注工具栏模糊打码的默认渲染算法", "Default effect used by the blur / mosaic annotation tool", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    }
                    Spacer(minLength: 8)
                    SettingsSegmentedControl(
                        options: MaskBlurStyle.allCases.map { .init(value: $0, title: $0.localizedDisplayName(for: lang)) },
                        selection: $settingsStore.settings.defaultMaskStyle,
                        palette: palette
                    )
                }
                .padding(.vertical, 6)
                Divider()
                SettingsToggleRow(
                    title: L10n.text("录屏时默认采集系统音频", "Capture System Audio by Default", language: lang),
                    subtitle: L10n.text("基于 ScreenCaptureKit 原生内录，无需虚拟声卡", "Native ScreenCaptureKit system audio capture with no virtual audio driver needed", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.captureSystemAudioByDefault
                )
                Divider()
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("默认录屏帧率", "Default Recording Frame Rate", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("录前选区将默认采用此帧率采集画面", "Initial frame rate used in the pre-recording setup bar", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    }
                    Spacer(minLength: 8)
                    SettingsSegmentedControl(
                        options: [
                            .init(value: 60, title: "60 fps"),
                            .init(value: 30, title: "30 fps")
                        ],
                        selection: normalizedRecordingFPSBinding,
                        palette: palette
                    )
                }
                .padding(.vertical, 6)
                Divider()
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("默认录屏导出格式", "Default Recording Export Format", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("剪辑工作台默认采用的硬件编码视频或 GIF 封装格式", "Initial codec and container selected in the Recording Export Studio", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Picker("", selection: normalizedRecordingFormatBinding) {
                        Text(L10n.text("MP4 · H.264（全平台兼容）", "MP4 · H.264 (Universal)", language: lang))
                            .tag("MP4 · H.264（全平台兼容）")
                        Text(L10n.text("MP4 · HEVC H.265（高压缩清晰）", "MP4 · HEVC H.265 (Compact)", language: lang))
                            .tag("MP4 · HEVC H.265（高压缩清晰）")
                        Text(L10n.text("MOV · Apple 原生封装", "MOV · Apple QuickTime", language: lang))
                            .tag("MOV · Apple 原生封装")
                        Text(L10n.text("GIF 动图", "Animated GIF", language: lang))
                            .tag("GIF 动图")
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - 9. 快捷键

    private var hotkeysPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneHeader(
                icon: "keyboard",
                title: L10n.text("全局快捷键", "Global Shortcuts", language: lang),
                subtitle: L10n.text(
                    "基于 Carbon 原生全局热键注册，无需辅助功能权限即可在任意软件下直接唤出。",
                    "Registered via native Carbon hotkeys — works instantly in any app without requiring Accessibility permission.",
                    language: lang
                ),
                palette: palette
            )

            SettingsSectionLabel(
                text: L10n.text("核心工作流", "Core Workflows", language: lang),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                let core = HotkeyAction.allCases.filter(\.isCoreWorkflow)
                ForEach(Array(core.enumerated()), id: \.element.id) { idx, action in
                    if idx > 0 { Divider() }
                    hotkeyRow(action)
                }
            }

            SettingsSectionLabel(
                text: L10n.text("高频快捷辅助", "Quick Utilities", language: lang),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                let aux = HotkeyAction.allCases.filter { !$0.isCoreWorkflow }
                ForEach(Array(aux.enumerated()), id: \.element.id) { idx, action in
                    if idx > 0 { Divider() }
                    hotkeyRow(action)
                }
            }
        }
    }

    private func hotkeyRow(_ action: HotkeyAction) -> some View {
        HStack(spacing: 12) {
            Text(action.localizedTitle(for: lang))
                .font(.system(size: 12.8))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
            Spacer(minLength: 8)
            Text(action.defaultShortcutDescription)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Color(hex: palette.bgCanvasHex))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Color.black.opacity(0.08), lineWidth: 1)
                )
        }
        .padding(.vertical, 6)
    }

    // MARK: - 10. 关于

    private var aboutPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 15) {
                Image(nsImage: BrandIcons.appIconImage(for: settingsStore.settings.theme, size: 116))
                    .resizable()
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(AppConstants.appName)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text("v\(AppConstants.version)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color(hex: palette.bgCanvasHex))
                            .clipShape(Capsule())
                    }
                    Text(AppConstants.localizedTagline(for: lang))
                        .font(.system(size: 12.8, weight: .medium))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Text(
                        L10n.text(
                            "macOS 14+ 原生菜单栏效率工具 · Swift 6 / SwiftUI / AppKit",
                            "Native macOS 14+ Menu Bar Productivity Suite · Swift 6 / SwiftUI / AppKit",
                            language: lang
                        )
                    )
                    .font(.system(size: 11.2))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(Color(hex: palette.bgWindowHex))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 1))

            HStack(spacing: 8) {
                featurePill(
                    title: L10n.text("纯原生低占用", "100% Native & Fast", language: lang),
                    desc: L10n.text("ScreenCaptureKit + Vision，零 Electron 负担", "ScreenCaptureKit + Vision with zero Electron overhead", language: lang)
                )
                featurePill(
                    title: L10n.text("钥匙串级安全", "Keychain Security", language: lang),
                    desc: L10n.text("所有 API Key 与 MCP 凭据仅存本机 Keychain", "All API keys and MCP tokens stay encrypted in macOS Keychain", language: lang)
                )
                featurePill(
                    title: L10n.text("数据留在本机", "Local-First Privacy", language: lang),
                    desc: L10n.text("剪贴板 FTS5 与离线 OCR 全程本地完成", "Clipboard FTS5 index and Vision OCR run entirely on your Mac", language: lang)
                )
            }
        }
    }

    private func featurePill(title: String, desc: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
            Text(desc)
                .font(.system(size: 10.8))
                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 1))
    }

    // MARK: - 11. 系统权限

    private var permissionsPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                SettingsPaneHeader(
                    icon: "checkmark.shield",
                    title: L10n.text("macOS 系统权限", "macOS Permissions", language: lang),
                    subtitle: L10n.text(
                        "严格按需申请权限；未授权辅助功能时，剪贴板自动降级为复制模式。",
                        "Requested strictly on demand. Without Accessibility, Super Clipboard safely falls back to copy-only mode.",
                        language: lang
                    ),
                    palette: palette
                )
                Spacer(minLength: 8)
                SettingsSecondaryButton(palette: palette, action: {
                    coordinator.refreshRuntimeStatus()
                }) {
                    Text(L10n.text("刷新状态", "Refresh", language: lang))
                }
            }

            SettingsGroupedCard(palette: palette) {
                permissionRow(
                    title: L10n.text("屏幕录制（Screen Recording）", "Screen Recording", language: lang),
                    subtitle: L10n.text("用于区域截图、窗口吸附、录屏、内录音频与抓窗口问 AI", "Required for area capture, window snapping, screen recording, system audio, and Ask Active Window", language: lang),
                    granted: coordinator.permissions.screenRecording,
                    kind: .screenRecording
                )
                Divider()
                permissionRow(
                    title: L10n.text("辅助功能（Accessibility）", "Accessibility", language: lang),
                    subtitle: L10n.text("用于超级剪贴板回车后直接 ⌘V 粘贴至前一个应用", "Optional: allows Super Clipboard to auto-paste (⌘V) directly into the previous app", language: lang),
                    granted: coordinator.permissions.accessibility,
                    kind: .accessibility
                )
                Divider()
                permissionRow(
                    title: L10n.text("麦克风（Microphone）", "Microphone", language: lang),
                    subtitle: L10n.text("用于 AI 语音输入指令与录屏人声解说", "Used for AI voice dictation and microphone commentary during screen recording", language: lang),
                    granted: coordinator.permissions.microphone,
                    kind: .microphone
                )
                Divider()
                permissionRow(
                    title: L10n.text("语音识别（Speech Recognition）", "Speech Recognition", language: lang),
                    subtitle: L10n.text("用于 Apple 原生实时语音转文字（使用云端 Whisper 模式时可选）", "Used for Apple native live speech dictation (optional when using Cloud Whisper)", language: lang),
                    granted: coordinator.permissions.speechRecognition,
                    kind: .speechRecognition
                )
            }

            SettingsGroupedCard(palette: palette) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.text("更新新版后权限未生效？", "Permissions Not Taking Effect After Update?", language: lang))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Text(
                        L10n.text(
                            "若系统设置中 ScreenMind.app 开关已开启但仍提示无权限，请先选中它点左下角「−」移除，再把下方当前路径的 App 重新拖入列表并点击「重启 ScreenMind」。",
                            "If ScreenMind.app is toggled on in System Settings yet macOS still reports missing access, remove the stale entry with \"−\", drag the app at the path below back in, and click \"Relaunch ScreenMind\".",
                            language: lang
                        )
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .fixedSize(horizontal: false, vertical: true)
                    Text(Bundle.main.bundlePath)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        .textSelection(.enabled)
                        .lineLimit(2)
                    HStack(spacing: 8) {
                        SettingsSecondaryButton(palette: palette, action: {
                            coordinator.revealCurrentAppInFinder()
                        }) {
                            Text(L10n.text("在 Finder 中显示当前 App", "Reveal App in Finder", language: lang))
                        }
                        SettingsPrimaryButton(
                            title: L10n.text("重启 ScreenMind 使权限生效", "Relaunch ScreenMind", language: lang),
                            palette: palette
                        ) {
                            coordinator.relaunchSelf()
                        }
                    }
                    .padding(.top, 2)
                }
                .padding(.vertical, 6)
            }
        }
    }

    private func permissionRow(
        title: String,
        subtitle: String,
        granted: Bool,
        kind: SystemPermissionKind
    ) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.8, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                Text(subtitle)
                    .font(.system(size: 11.2))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if granted {
                Text(L10n.text("● 已授权", "● Granted", language: lang))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.statusSuccessHex))
            } else {
                SettingsSecondaryButton(palette: palette, action: {
                    coordinator.permissionChecker.openSystemSettings(for: kind)
                }) {
                    Text(L10n.text("前往授权", "Grant Access", language: lang))
                }
            }
        }
        .padding(.vertical, 6)
    }
}
