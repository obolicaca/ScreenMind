import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI

/// Compact native macOS Preferences window (760pt default: 192pt grouped sidebar + resizable content).
/// Supports all 6 built-in themes (2 Classic Solid + 4 Liquid Glass & Frosted Series)
/// with compact 2x3 theme mini-cards and 100% live bilingual (`简体中文` / `English`) switching.
struct SettingsWindowView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore
    var isEmbedded: Bool = false

    init(coordinator: AppCoordinator, isEmbedded: Bool = false) {
        self.coordinator = coordinator
        self.settingsStore = coordinator.settingsStore
        self.isEmbedded = isEmbedded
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
        VStack(spacing: 0) {
            if !isEmbedded {
                Rectangle()
                    .fill(palette.subtleBorderColor)
                    .frame(height: 1)
            }
            HStack(spacing: 0) {
                sidebar
                Rectangle()
                    .fill(palette.subtleBorderColor)
                    .frame(width: 1)
                contentArea
            }
            .clipped()
        }
        .frame(minWidth: 720, idealWidth: 760, minHeight: 500, idealHeight: 540)
        .background(
            Group {
                if !isEmbedded {
                    ThemeWindowBackdrop(theme: theme, palette: palette, usePaneAltForSolid: true)
                        .ignoresSafeArea()
                } else if !palette.isGlass {
                    Color(hex: palette.bgPaneAltHex)
                }
            }
        )
        .preferredColorScheme(theme.swiftUIColorScheme)
        .environment(\.locale, lang.locale)
        .tint(palette.accentPrimaryColor)
        .themedWindowSlimScrollbars(palette: palette, trigger: coordinator.selectedSettingsTab.hashValue)
    }

    // MARK: - Left Sidebar (192pt)

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(SettingsTab.allCases) { tab in
                    if let header = tab.localizedSectionHeader(for: lang) {
                        Text(header)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(palette.textTertiaryColor)
                            .padding(.horizontal, 10)
                            .padding(.top, tab == .appearance ? 2 : 10)
                            .padding(.bottom, 2)
                    }

                    SettingsSidebarRowButton(
                        tab: tab,
                        isSelected: coordinator.selectedSettingsTab == tab,
                        palette: palette,
                        language: lang
                    ) {
                        coordinator.selectedSettingsTab = tab
                        if tab == .permissions {
                            coordinator.refreshRuntimeStatus()
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
        }
        .clipped()
        .frame(width: 192)
        .background(palette.isGlass ? palette.paneAltTintColor : Color(hex: palette.bgPaneAltHex))
    }

    // MARK: - Right Content Pane (cards max 540pt)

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
            .frame(maxWidth: 540, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .clipped()
        .background(Color.clear)
    }

    // MARK: - 1. 外观与主题

    private var appearancePane: some View {
        let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 9), count: 3)
        return VStack(alignment: .leading, spacing: 13) {
            SettingsPaneHeader(
                icon: "sun.max",
                title: L10n.text("外观、主题与界面语言", "Appearance & Language", language: lang),
                subtitle: L10n.text(
                    "点击下方小卡片即时切换 6 套内置主题（2 套经典纯色 + 4 套毛玻璃折射），并支持中英文实时切换。",
                    "Click any compact card to switch across 6 built-in themes (2 solid + 4 liquid glass) and live language.",
                    language: lang
                ),
                palette: palette
            )

            // Compact 2 rows x 3 columns mini theme card grid (full 6 themes: 3 per row)
            LazyVGrid(columns: gridColumns, spacing: 9) {
                ForEach(AppTheme.allCases) { candidate in
                    ThemeMiniCard(
                        candidate: candidate,
                        isSelected: settingsStore.settings.theme == candidate,
                        readingMode: settingsStore.settings.liquidCrystalReadingMode,
                        activePalette: palette,
                        language: lang
                    ) {
                        coordinator.setTheme(candidate)
                    }
                }
            }

            if settingsStore.settings.theme == .liquidCrystal {
                SettingsSectionLabel(
                    text: L10n.text("液态冰晶正文阅读托底", "Liquid Crystal Reading Surface", language: lang),
                    palette: palette
                )
                SettingsGroupedCard(palette: palette) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.text("OCR 与 AI 长文阅读底板", "OCR & AI Reading Surface", language: lang))
                                .font(.system(size: 12.8))
                                .foregroundStyle(palette.textPrimaryColor)
                            Text(settingsStore.settings.liquidCrystalReadingMode.localizedDescription(for: lang))
                                .font(.system(size: 11.2))
                                .foregroundStyle(palette.textSecondaryColor)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        SettingsSegmentedControl(
                            options: GlassReadingSurfaceMode.allCases.map {
                                .init(value: $0, title: $0.localizedTitle(for: lang))
                            },
                            selection: Binding(
                                get: { settingsStore.settings.liquidCrystalReadingMode },
                                set: { coordinator.setLiquidCrystalReadingMode($0) }
                            ),
                            palette: palette
                        )
                    }
                    .padding(.vertical, 6)
                }
            }

            SettingsSectionLabel(
                text: L10n.text("应用 Logo 与菜单栏图标", "App Logo & Menu Bar Icon", language: lang),
                palette: palette
            )
            HStack(spacing: 10) {
                let previewTheme: AppTheme = settingsStore.settings.syncIconWithTheme ? settingsStore.settings.theme : .appleMonochrome
                ForEach(AppLogoStyle.allCases) { logoOption in
                    LogoStyleOptionCard(
                        style: logoOption,
                        previewTheme: previewTheme,
                        isSelected: settingsStore.settings.logoStyle == logoOption,
                        activePalette: palette,
                        language: lang
                    ) {
                        coordinator.setLogoStyle(logoOption)
                    }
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
                            .foregroundStyle(palette.textPrimaryColor)
                        Text(L10n.text("立即生效于菜单栏、窗口顶栏、右键菜单与提示文案", "Applies immediately to menu bar, titlebars, menus, and tooltips", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textSecondaryColor)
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
                SettingsCardDivider(palette: palette)
                SettingsToggleRow(
                    title: L10n.text("开机自动启动并常驻顶部菜单栏", "Launch at Login in Menu Bar", language: lang),
                    subtitle: L10n.text("轻量后台运行（LSUIElement），不占用程序坞空间", "Runs quietly in the menu bar without cluttering the macOS Dock", language: lang),
                    palette: palette,
                    isOn: Binding(
                        get: { settingsStore.settings.launchAtLogin },
                        set: { coordinator.setLaunchAtLogin($0) }
                    )
                )
                SettingsCardDivider(palette: palette)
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
                SettingsCardDivider(palette: palette)
                SettingsToggleRow(
                    title: L10n.text("默认智能合并段落断行", "Smart Merge Paragraph Line Breaks", language: lang),
                    subtitle: L10n.text("修复 PDF 或论文截图产生的多余硬换行", "Cleans up unwanted hard line wraps from PDFs and academic papers", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.mergeOCRLineBreaksByDefault
                )
                SettingsCardDivider(palette: palette)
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
                SettingsCardDivider(palette: palette)
                HStack(spacing: 12) {
                    Text(L10n.text("默认翻译目标语言", "Default Target Language", language: lang))
                        .font(.system(size: 12.8))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Spacer(minLength: 8)
                    Picker("", selection: normalizedTranslateTargetBinding) {
                        ForEach(["简体中文", "English", "日本語", "한국어", "繁體中文"], id: \.self) { target in
                            Text(SplitPaneLayoutMath.localizedTranslationLanguageName(target, language: lang)).tag(target)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.vertical, 6)
                SettingsCardDivider(palette: palette)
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
                            .foregroundStyle(palette.textSecondaryColor)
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
                    SettingsCardDivider(palette: palette)
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            let categoryName = category.localizedDisplayName(for: lang)
                            let zhGap = (categoryName.last?.isASCII == true) ? " " : ""
                            Text(
                                L10n.text(
                                    "\(categoryName)\(zhGap)默认保存路径",
                                    "Default \(categoryName) Folder",
                                    language: lang
                                )
                            )
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                            Text(settingsStore.settings.displayPath(for: category))
                                .font(.system(size: 11.2, design: .monospaced))
                                .foregroundStyle(palette.textSecondaryColor)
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
                SettingsCardDivider(palette: palette)
                SettingsToggleRow(
                    title: L10n.text("贴图状态按 Space 键原地二次标注", "Press Space on Pin for Inline Edit", language: lang),
                    subtitle: L10n.text("不出现全屏暗色遮罩，直接在桌面贴图上增删标注", "Edit annotations directly on a pinned image without dimming the desktop", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.enablePinSpaceInlineEdit
                )
                SettingsCardDivider(palette: palette)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("默认隐私打码样式", "Default Privacy Mask Style", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("标注工具栏模糊打码的默认渲染算法", "Default effect used by the blur / mosaic annotation tool", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textSecondaryColor)
                    }
                    Spacer(minLength: 8)
                    SettingsSegmentedControl(
                        options: MaskBlurStyle.allCases.map { .init(value: $0, title: $0.localizedDisplayName(for: lang)) },
                        selection: $settingsStore.settings.defaultMaskStyle,
                        palette: palette
                    )
                }
                .padding(.vertical, 6)
                SettingsCardDivider(palette: palette)
                SettingsToggleRow(
                    title: L10n.text("录屏时默认采集系统音频", "Capture System Audio by Default", language: lang),
                    subtitle: L10n.text("基于 ScreenCaptureKit 原生内录，无需虚拟声卡", "Native ScreenCaptureKit system audio capture with no virtual audio driver needed", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.captureSystemAudioByDefault
                )
                SettingsCardDivider(palette: palette)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("默认录屏帧率", "Default Recording Frame Rate", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("录前选区将默认采用此帧率采集画面", "Initial frame rate used in the pre-recording setup bar", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textSecondaryColor)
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
                SettingsCardDivider(palette: palette)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("默认录屏导出格式", "Default Recording Export Format", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("剪辑工作台默认采用的硬件编码视频或 GIF 封装格式", "Initial codec and container selected in the Recording Export Studio", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textSecondaryColor)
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
                    if idx > 0 { SettingsCardDivider(palette: palette) }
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
                    if idx > 0 { SettingsCardDivider(palette: palette) }
                    hotkeyRow(action)
                }
            }
        }
    }

    private func hotkeyRow(_ action: HotkeyAction) -> some View {
        HStack(spacing: 12) {
            Text(action.localizedTitle(for: lang))
                .font(.system(size: 12.8))
                .foregroundStyle(palette.textPrimaryColor)
            Spacer(minLength: 8)
            Text(action.defaultShortcutDescription)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(palette.textPrimaryColor)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(palette.controlFillColor)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(palette.cardBorderColor, lineWidth: 1)
                )
        }
        .padding(.vertical, 6)
    }

    // MARK: - 10. 关于

    private var aboutPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 15) {
                let iconTheme: AppTheme = settingsStore.settings.syncIconWithTheme ? settingsStore.settings.theme : .appleMonochrome
                Image(nsImage: BrandIcons.appIconImage(for: iconTheme, style: settingsStore.settings.logoStyle, size: 116))
                    .resizable()
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(AppConstants.appName)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(palette.textPrimaryColor)
                        Text("v\(AppConstants.version)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.textSecondaryColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(palette.controlFillColor)
                            .clipShape(Capsule())
                    }
                    Text(AppConstants.localizedTagline(for: lang))
                        .font(.system(size: 12.8, weight: .medium))
                        .foregroundStyle(palette.textPrimaryColor)
                    Text(
                        L10n.text(
                            "macOS 14+ 原生菜单栏效率工具 · Swift 6 / SwiftUI / AppKit",
                            "Native macOS 14+ Menu Bar Productivity Suite · Swift 6 / SwiftUI / AppKit",
                            language: lang
                        )
                    )
                    .font(.system(size: 11.2))
                    .foregroundStyle(palette.textSecondaryColor)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(palette.cardSurfaceColor)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))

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
                .foregroundStyle(palette.textPrimaryColor)
            Text(desc)
                .font(.system(size: 10.8))
                .foregroundStyle(palette.textSecondaryColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.cardSurfaceColor)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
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
                SettingsCardDivider(palette: palette)
                permissionRow(
                    title: L10n.text("辅助功能（Accessibility）", "Accessibility", language: lang),
                    subtitle: L10n.text("用于超级剪贴板回车后直接 ⌘V 粘贴至前一个应用", "Optional: allows Super Clipboard to auto-paste (⌘V) directly into the previous app", language: lang),
                    granted: coordinator.permissions.accessibility,
                    kind: .accessibility
                )
                SettingsCardDivider(palette: palette)
                permissionRow(
                    title: L10n.text("麦克风（Microphone）", "Microphone", language: lang),
                    subtitle: L10n.text("用于 AI 语音输入指令与录屏人声解说", "Used for AI voice dictation and microphone commentary during screen recording", language: lang),
                    granted: coordinator.permissions.microphone,
                    kind: .microphone
                )
                SettingsCardDivider(palette: palette)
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
                    .foregroundStyle(palette.textSecondaryColor)
                    .fixedSize(horizontal: false, vertical: true)
                    Text(Bundle.main.bundlePath)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(palette.textSecondaryColor)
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
                    .foregroundStyle(palette.textSecondaryColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if granted {
                Text(L10n.text("● 已授权", "● Granted", language: lang))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.statusSuccessColor)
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

// MARK: - Compact 2x3 Theme Mini Card

private struct ThemeMiniCard: View {
    let candidate: AppTheme
    let isSelected: Bool
    let readingMode: GlassReadingSurfaceMode
    let activePalette: ThemePalette
    let language: AppLanguage
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11.5, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                miniPreview

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 4) {
                        Text(candidate.localizedDisplayName(for: language))
                            .font(.system(size: 11.8, weight: .semibold))
                            .foregroundStyle(activePalette.textPrimaryColor)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(activePalette.accentForegroundColor)
                                .frame(width: 15, height: 15)
                                .background(activePalette.accentPrimaryColor)
                                .clipShape(Circle())
                        }
                    }
                    Text(candidate.localizedCardSubtitle(for: language))
                        .font(.system(size: 9.8))
                        .foregroundStyle(activePalette.textTertiaryColor)
                        .lineLimit(1)
                }
                .padding(.horizontal, 2)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isHovered ? activePalette.cardHoverColor : activePalette.cardSurfaceColor)
            .clipShape(shape)
            .background(
                shape.stroke(
                    isSelected ? activePalette.accentSoftColor : Color.clear,
                    lineWidth: isSelected ? 4.5 : 0
                )
            )
            .overlay(
                shape.strokeBorder(
                    isSelected ? activePalette.accentPrimaryColor : activePalette.cardBorderColor,
                    lineWidth: isSelected ? 1.8 : 1
                )
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    private var miniPreview: some View {
        let previewShape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 3) {
                    Circle().fill(Color(hex: 0xFF5F57)).frame(width: 5, height: 5)
                    Circle().fill(Color(hex: 0xFEBC2E)).frame(width: 5, height: 5)
                    Circle().fill(Color(hex: 0x28C840)).frame(width: 5, height: 5)
                }
                Spacer(minLength: 4)
                Text(candidate.localizedKindTag(for: language))
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(kindTagForeground)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(kindTagBackground)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule().stroke(kindTagBorder, lineWidth: 0.6)
                    )
            }
            Spacer(minLength: 6)
            previewBottomBlocks
        }
        .padding(6)
        .frame(height: 52)
        .frame(maxWidth: .infinity)
        .background(previewBackground)
        .clipShape(previewShape)
        .overlay(
            previewShape.strokeBorder(previewBorderColor, lineWidth: candidate == .liquidCrystal ? 1.2 : 0.85)
        )
    }

    @ViewBuilder
    private var previewBackground: some View {
        switch candidate {
        case .appleMonochrome:
            Color(hex: 0xF5F5F7)
        case .citrusFrost:
            Color(hex: 0xFAF5F0)
        case .liquidCrystal:
            LinearGradient(
                colors: [Color(hex: 0xB7C6BC), Color(hex: 0x7C9389), Color(hex: 0x5C736B)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .mistFrosted:
            LinearGradient(
                colors: [Color(hex: 0xEDF4F2), Color(hex: 0xDCE8EE)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .obsidianSmoked:
            LinearGradient(
                colors: [Color(hex: 0x1B2838), Color(hex: 0x111827)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .sakuraMist:
            LinearGradient(
                colors: [Color(hex: 0xFFF1F6), Color(hex: 0xFFE0EC), Color(hex: 0xF9C8DC)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var previewBorderColor: Color {
        switch candidate {
        case .appleMonochrome: Color.black.opacity(0.08)
        case .citrusFrost: Color(hex: 0xEA580C, opacity: 0.18)
        case .liquidCrystal: Color.white.opacity(0.84)
        case .mistFrosted: Color.white.opacity(0.90)
        case .obsidianSmoked: Color.white.opacity(0.26)
        case .sakuraMist: Color.white.opacity(0.94)
        }
    }

    private var kindTagForeground: Color {
        switch candidate {
        case .appleMonochrome: Color(hex: 0x1D1D1F)
        case .citrusFrost: Color(hex: 0xEA580C)
        case .liquidCrystal: Color.white
        case .mistFrosted: Color(hex: 0x0A84FF)
        case .obsidianSmoked: Color(hex: 0x38BDF8)
        case .sakuraMist: Color(hex: 0xA83862)
        }
    }

    private var kindTagBackground: Color {
        switch candidate {
        case .appleMonochrome: Color(hex: 0x1D1D1F, opacity: 0.09)
        case .citrusFrost: Color(hex: 0xFDECE2)
        case .liquidCrystal: Color.white.opacity(0.24)
        case .mistFrosted: Color(hex: 0x0A84FF, opacity: 0.14)
        case .obsidianSmoked: Color(hex: 0x38BDF8, opacity: 0.22)
        case .sakuraMist: Color(hex: 0xF28BB0, opacity: 0.28)
        }
    }

    private var kindTagBorder: Color {
        candidate == .liquidCrystal ? Color.white.opacity(0.65) : Color.clear
    }

    @ViewBuilder
    private var previewBottomBlocks: some View {
        switch candidate {
        case .appleMonochrome:
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 0.8))
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color(hex: 0x1D1D1F))
                    .frame(width: 18)
            }
            .frame(height: 18)
        case .citrusFrost:
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).stroke(Color(hex: 0xEA580C, opacity: 0.18), lineWidth: 0.8))
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color(hex: 0xEA580C))
                    .frame(width: 18)
            }
            .frame(height: 18)
        case .liquidCrystal:
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color.white.opacity(0.14))
                    .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).stroke(Color(hex: 0x4CC2FF, opacity: 0.88), lineWidth: 0.9))
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(readingMode == .pureGlass ? Color(hex: 0x1A2321, opacity: 0.34) : Color(hex: 0xF8FAFC, opacity: 0.92))
                    .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).stroke(Color.white.opacity(readingMode == .pureGlass ? 0.36 : 0.88), lineWidth: 0.8))
            }
            .frame(height: 18)
        case .mistFrosted:
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color.white.opacity(0.88))
                    .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).stroke(Color(hex: 0x0F172A, opacity: 0.08), lineWidth: 0.8))
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color(hex: 0x0A84FF))
                    .frame(width: 18)
            }
            .frame(height: 18)
        case .obsidianSmoked:
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color.white.opacity(0.10))
                    .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).stroke(Color.white.opacity(0.18), lineWidth: 0.8))
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color(hex: 0x38BDF8))
                    .frame(width: 18)
            }
            .frame(height: 18)
        case .sakuraMist:
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color.white.opacity(0.82))
                    .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).stroke(Color.white.opacity(0.94), lineWidth: 0.8))
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color(hex: 0xF28BB0))
                    .frame(width: 18)
            }
            .frame(height: 18)
        }
    }
}

private struct SettingsSidebarRowButton: View {
    let tab: SettingsTab
    let isSelected: Bool
    let palette: ThemePalette
    let language: AppLanguage
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: tab.symbolName)
                    .font(.system(size: 12.5, weight: .medium))
                    .frame(width: 16)
                    .foregroundStyle(isSelected ? palette.accentInkColor : (isHovered ? palette.textPrimaryColor : palette.textSecondaryColor))
                Text(tab.localizedTitle(for: language))
                    .font(.system(size: 12.6, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected || isHovered ? palette.textPrimaryColor : palette.textSecondaryColor)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                isSelected
                    ? (palette.isGlass ? palette.cardHoverColor : palette.cardSurfaceColor)
                    : (isHovered ? palette.cardHoverColor.opacity(palette.isGlass ? 0.65 : 0.9) : Color.clear)
            )
            .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .stroke(isSelected ? palette.cardBorderColor : Color.clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            .animation(.easeOut(duration: 0.12), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct LogoStyleOptionCard: View {
    let style: AppLogoStyle
    let previewTheme: AppTheme
    let isSelected: Bool
    let activePalette: ThemePalette
    let language: AppLanguage
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return Button(action: action) {
            HStack(spacing: 11) {
                Image(nsImage: BrandIcons.appIconImage(for: previewTheme, style: style, size: 76))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 38, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .shadow(color: Color.black.opacity(0.08), radius: 3, x: 0, y: 1.5)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(style.localizedTitle(for: language))
                            .font(.system(size: 12.2, weight: .semibold))
                            .foregroundStyle(activePalette.textPrimaryColor)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        // Live 18pt Menu Bar monochrome glyph preview pill
                        HStack(spacing: 3) {
                            Image(nsImage: BrandIcons.menuBarTemplateImage(style: style))
                                .renderingMode(.template)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 13, height: 13)
                                .foregroundStyle(activePalette.textPrimaryColor)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(activePalette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .stroke(activePalette.cardBorderColor, lineWidth: 0.7)
                        )

                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(activePalette.accentForegroundColor)
                                .frame(width: 15, height: 15)
                                .background(activePalette.accentPrimaryColor)
                                .clipShape(Circle())
                        }
                    }

                    Text(style.localizedSubtitle(for: language))
                        .font(.system(size: 10.2))
                        .foregroundStyle(activePalette.textTertiaryColor)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isHovered ? activePalette.cardHoverColor : activePalette.cardSurfaceColor)
            .clipShape(shape)
            .background(
                shape.stroke(
                    isSelected ? activePalette.accentSoftColor : Color.clear,
                    lineWidth: isSelected ? 4.5 : 0
                )
            )
            .overlay(
                shape.strokeBorder(
                    isSelected ? activePalette.accentPrimaryColor : activePalette.cardBorderColor,
                    lineWidth: isSelected ? 1.8 : 1
                )
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
