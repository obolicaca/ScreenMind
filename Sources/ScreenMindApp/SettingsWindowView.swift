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
            .themedSlimScrollbar(palette: palette)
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
                case .hotkeys: SettingsHotkeysPaneView(coordinator: coordinator, settingsStore: settingsStore)
                case .about: aboutPane
                case .permissions: permissionsPane
                }
            }
            .frame(maxWidth: 540, alignment: .leading)
            .themedSlimScrollbar(palette: palette)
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
                title: L10n.text("外观与主题", "Appearance", language: lang),
                subtitle: L10n.text(
                    "6 套内置主题与界面语言实时切换。",
                    "6 built-in themes and live language switching.",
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
                        activePalette: palette,
                        language: lang
                    ) {
                        coordinator.setTheme(candidate)
                    }
                }
            }

            SettingsSectionLabel(
                text: L10n.text("应用 Logo", "App Logo", language: lang),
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
                text: L10n.text("界面语言", "Language", language: lang),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("显示语言", "Display Language", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(palette.textPrimaryColor)
                        Text(L10n.text("实时切换界面与右键菜单语言", "Applies immediately across windows and menus", language: lang))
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
                text: L10n.text("窗口与启动", "Window & Startup", language: lang),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                SettingsToggleRow(
                    title: L10n.text("图标跟随主题切换", "Sync Icon with Theme", language: lang),
                    subtitle: L10n.text("同步更新应用与菜单栏图标配色", "Matches app and menu bar icon to active theme", language: lang),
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
                    title: L10n.text("开机自启并常驻菜单栏", "Launch at Login", language: lang),
                    subtitle: L10n.text("后台轻量运行，不占程序坞", "Runs quietly in the menu bar without a Dock icon", language: lang),
                    palette: palette,
                    isOn: Binding(
                        get: { settingsStore.settings.launchAtLogin },
                        set: { coordinator.setLaunchAtLogin($0) }
                    )
                )
                SettingsCardDivider(palette: palette)
                SettingsToggleRow(
                    title: L10n.text("记住窗口尺寸与分栏位置", "Remember Window Geometry", language: lang),
                    subtitle: L10n.text("恢复 OCR/AI 与超级剪贴板上次布局", "Restores layout for Split OCR/AI and Super Clipboard", language: lang),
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
                title: L10n.text("OCR 与翻译", "OCR & Translation", language: lang),
                subtitle: L10n.text(
                    "离线 Apple Vision 识字与双栏翻译配置。",
                    "Offline Apple Vision OCR and translation settings.",
                    language: lang
                ),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                SettingsToggleRow(
                    title: L10n.text("识别后自动复制", "Auto-Copy OCR Text", language: lang),
                    subtitle: L10n.text("同步写入系统剪贴板与历史记录", "Copies text and saves to clipboard history", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.autoCopyAfterOCR
                )
                SettingsCardDivider(palette: palette)
                SettingsToggleRow(
                    title: L10n.text("默认合并段落断行", "Merge Paragraph Line Breaks", language: lang),
                    subtitle: L10n.text("清理 PDF 与论文截图中的多余换行", "Removes hard line wraps from PDFs and documents", language: lang),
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
                title: L10n.text("截图与录制", "Capture & Recording", language: lang),
                subtitle: L10n.text(
                    "导出路径、贴图行为与录屏默认参数。",
                    "Export folders, pin behavior, and recording defaults.",
                    language: lang
                ),
                palette: palette
            )

            SettingsSectionLabel(
                text: L10n.text("导出与保存路径", "Export & Folders", language: lang),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("默认保存方式", "Default Save Mode", language: lang))
                            .font(.system(size: 12.8, weight: .semibold))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("一键存至默认目录，或每次手动选择位置", "Save directly or choose a folder each time", language: lang))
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
                text: L10n.text("默认参数", "Defaults", language: lang),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                SettingsToggleRow(
                    title: L10n.text("完成截图时同时贴图并复制", "Pin & Copy on Complete", language: lang),
                    subtitle: L10n.text("点击 ✓ 一步贴图并写入剪贴板", "Pins to desktop and copies in one step", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.completeActionPinAndCopy
                )
                SettingsCardDivider(palette: palette)
                SettingsToggleRow(
                    title: L10n.text("贴图按 Space 原地标注", "Press Space on Pin to Annotate", language: lang),
                    subtitle: L10n.text("无遮罩直接编辑桌面贴图标注", "Edit pin annotations directly without dimming screen", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.enablePinSpaceInlineEdit
                )
                SettingsCardDivider(palette: palette)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("默认打码样式", "Default Blur Style", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("模糊打码工具的默认效果", "Default effect for the blur tool", language: lang))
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
                    title: L10n.text("录屏默认录制系统音频", "Record System Audio", language: lang),
                    subtitle: L10n.text("原生内录，无需虚拟声卡", "Native capture with no virtual driver", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.captureSystemAudioByDefault
                )
                SettingsCardDivider(palette: palette)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("默认录屏帧率", "Default Frame Rate", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("录前准备栏默认帧率", "Initial frame rate for screen recording", language: lang))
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
                        Text(L10n.text("默认导出格式", "Default Export Format", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("剪辑工作台默认编码封装", "Initial codec in Recording Studio", language: lang))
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
                    title: L10n.text("系统权限", "Permissions", language: lang),
                    subtitle: L10n.text(
                        "按需授权；未开辅助功能时剪贴板自动降级为复制模式。",
                        "Requested on demand. Clipboard falls back to copy-only without Accessibility.",
                        language: lang
                    ),
                    palette: palette
                )
                Spacer(minLength: 8)
                SettingsSecondaryButton(palette: palette, action: {
                    coordinator.refreshRuntimeStatus()
                }) {
                    Text(L10n.text("刷新", "Refresh", language: lang))
                }
            }

            SettingsGroupedCard(palette: palette) {
                permissionRow(
                    title: L10n.text("屏幕录制", "Screen Recording", language: lang),
                    subtitle: L10n.text("截图、录屏、内录音频与抓窗口问 AI", "Capture, recording, system audio & Ask Window", language: lang),
                    granted: coordinator.permissions.screenRecording,
                    kind: .screenRecording
                )
                SettingsCardDivider(palette: palette)
                permissionRow(
                    title: L10n.text("辅助功能", "Accessibility", language: lang),
                    subtitle: L10n.text("剪贴板回车直接粘贴到前一个应用（可选）", "Auto-paste from Super Clipboard (optional)", language: lang),
                    granted: coordinator.permissions.accessibility,
                    kind: .accessibility
                )
                SettingsCardDivider(palette: palette)
                permissionRow(
                    title: L10n.text("麦克风", "Microphone", language: lang),
                    subtitle: L10n.text("AI 语音输入与录屏麦克风解说", "Voice dictation & recording microphone", language: lang),
                    granted: coordinator.permissions.microphone,
                    kind: .microphone
                )
                SettingsCardDivider(palette: palette)
                permissionRow(
                    title: L10n.text("语音识别", "Speech Recognition", language: lang),
                    subtitle: L10n.text("Apple 离线语音转文字（云端 Whisper 可选）", "Apple offline dictation (optional for Whisper)", language: lang),
                    granted: coordinator.permissions.speechRecognition,
                    kind: .speechRecognition
                )
            }

            SettingsGroupedCard(palette: palette) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.text("更新后权限未生效？", "Permissions Stuck After Update?", language: lang))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Text(
                        L10n.text(
                            "在系统设置中先点「−」移除旧条目，重新拖入下方路径的 App 并重启即可。",
                            "Remove the old entry with \"−\" in System Settings, re-add the app below, and relaunch.",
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
                            Text(AppCopy.revealInFinder(lang))
                        }
                        SettingsPrimaryButton(
                            title: L10n.text("重启生效", "Relaunch", language: lang),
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
                    .fill(Color(hex: 0x1A2321, opacity: 0.34))
                    .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).stroke(Color.white.opacity(0.36), lineWidth: 0.8))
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

// MARK: - Custom Hotkeys Pane & Live Shortcut Recorder

@MainActor
private final class HotkeyRecorderMonitor: ObservableObject {
    private nonisolated(unsafe) var localMonitor: Any?

    func start(handler: @escaping @MainActor (_ keyCode: UInt32, _ carbonModifiers: UInt32) -> Bool) {
        stop()
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let keyCode = UInt32(event.keyCode)
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let carbonMods = KeyCombo.carbonModifiers(
                command: flags.contains(.command),
                option: flags.contains(.option),
                control: flags.contains(.control),
                shift: flags.contains(.shift)
            )
            let consumed = MainActor.assumeIsolated {
                handler(keyCode, carbonMods)
            }
            return consumed ? nil : event
        }
    }

    func stop() {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
    }

    deinit {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

private struct SettingsHotkeysPaneView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @StateObject private var recorderMonitor = HotkeyRecorderMonitor()
    @State private var recordingAction: HotkeyAction?
    @State private var validationMessage: String?

    private var palette: ThemePalette { settingsStore.settings.resolvedPalette }
    private var lang: AppLanguage { settingsStore.settings.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                SettingsPaneHeader(
                    icon: "keyboard",
                    title: L10n.text("快捷键", "Shortcuts", language: lang),
                    subtitle: L10n.text(
                        "点击右侧按键自定义全局热键，Esc 取消，⌫ 恢复默认。",
                        "Click a shortcut to record. Esc cancels, ⌫ resets to default.",
                        language: lang
                    ),
                    palette: palette
                )
                Spacer(minLength: 8)
                if settingsStore.settings.hasAnyCustomHotkeys {
                    SettingsSecondaryButton(palette: palette) {
                        stopRecording()
                        coordinator.resetAllHotkeys()
                    } label: {
                        Text(L10n.text("恢复默认", "Reset All", language: lang))
                    }
                    .padding(.top, 2)
                }
            }

            if let validationMessage {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.statusWarningColor)
                    Text(validationMessage)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.textPrimaryColor)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button {
                        self.validationMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondaryColor)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(palette.statusWarningColor.opacity(palette.isDarkSurface ? 0.18 : 0.10))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(palette.statusWarningColor.opacity(0.35), lineWidth: 1)
                )
            }

            SettingsSectionLabel(
                text: L10n.text("核心工作流", "Core Workflows", language: lang),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                let core = HotkeyAction.allCases.filter(\.isCoreWorkflow)
                ForEach(Array(core.enumerated()), id: \.element.id) { idx, action in
                    if idx > 0 { SettingsCardDivider(palette: palette) }
                    HotkeyRecorderRow(
                        action: action,
                        displayShortcut: settingsStore.settings.shortcutDisplay(for: action),
                        isCustom: settingsStore.settings.hasCustomHotkey(for: action),
                        isRecording: recordingAction == action,
                        palette: palette,
                        language: lang,
                        onToggleRecord: { toggleRecording(for: action) },
                        onReset: {
                            if recordingAction == action {
                                stopRecording()
                            } else {
                                validationMessage = nil
                            }
                            coordinator.resetHotkey(for: action)
                        }
                    )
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
                    HotkeyRecorderRow(
                        action: action,
                        displayShortcut: settingsStore.settings.shortcutDisplay(for: action),
                        isCustom: settingsStore.settings.hasCustomHotkey(for: action),
                        isRecording: recordingAction == action,
                        palette: palette,
                        language: lang,
                        onToggleRecord: { toggleRecording(for: action) },
                        onReset: {
                            if recordingAction == action {
                                stopRecording()
                            } else {
                                validationMessage = nil
                            }
                            coordinator.resetHotkey(for: action)
                        }
                    )
                }
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func toggleRecording(for action: HotkeyAction) {
        if recordingAction == action {
            stopRecording()
            return
        }
        validationMessage = nil
        recordingAction = action
        coordinator.setHotkeysSuspendedForRecording(true)
        recorderMonitor.start { keyCode, carbonMods in
            handleRecordedKeyDown(keyCode: keyCode, carbonModifiers: carbonMods, for: action)
        }
    }

    private func stopRecording() {
        recorderMonitor.stop()
        if recordingAction != nil {
            recordingAction = nil
        }
        validationMessage = nil
        coordinator.setHotkeysSuspendedForRecording(false)
    }

    private func handleRecordedKeyDown(keyCode: UInt32, carbonModifiers carbonMods: UInt32, for action: HotkeyAction) -> Bool {
        if KeyCombo.isModifierOnlyKeyCode(keyCode) {
            return true
        }

        // Esc cancels recording
        if keyCode == 53 && carbonMods == 0 {
            stopRecording()
            return true
        }

        // Delete / Forward Delete with no modifiers resets to default
        if (keyCode == 51 || keyCode == 117) && carbonMods == 0 {
            coordinator.resetHotkey(for: action)
            stopRecording()
            return true
        }

        let combo = KeyCombo(keyCode: keyCode, carbonModifiers: carbonMods)
        guard combo.isValidGlobalHotkey else {
            validationMessage = L10n.text(
                "请搭配 ⌘ / ⌥ / ⌃ 修饰键，或使用 F1–F12。",
                "Combine with ⌘ / ⌥ / ⌃, or use F1–F12.",
                language: lang
            )
            return true
        }

        if let conflict = settingsStore.settings.conflictingAction(for: combo, excluding: action) {
            validationMessage = L10n.text(
                "与「\(conflict.localizedTitle(for: lang))」冲突，请换一个组合。",
                "Conflicts with \"\(conflict.localizedTitle(for: lang))\". Try another combo.",
                language: lang
            )
            return true
        }

        coordinator.setCustomHotkey(combo, for: action)
        stopRecording()
        return true
    }
}

private struct HotkeyRecorderRow: View {
    let action: HotkeyAction
    let displayShortcut: String
    let isCustom: Bool
    let isRecording: Bool
    let palette: ThemePalette
    let language: AppLanguage
    let onToggleRecord: () -> Void
    let onReset: () -> Void

    @State private var isPillHovered = false
    @State private var isResetHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Text(action.localizedTitle(for: language))
                .font(.system(size: 12.8))
                .foregroundStyle(palette.textPrimaryColor)
                .lineLimit(1)

            Spacer(minLength: 8)

            if isCustom && !isRecording {
                Button(action: onReset) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(isResetHovered ? palette.textPrimaryColor : palette.textTertiaryColor)
                        .frame(width: 22, height: 22)
                        .background(isResetHovered ? palette.cardHoverColor : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { isResetHovered = $0 }
                .darkTooltip(
                    L10n.text(
                        "恢复默认 (\(action.defaultShortcutDescription))",
                        "Reset to default (\(action.defaultShortcutDescription))",
                        language: language
                    ),
                    edge: .top
                )
            }

            Button(action: onToggleRecord) {
                Text(
                    isRecording
                        ? L10n.text("按下快捷键…", "Press keys…", language: language)
                        : displayShortcut
                )
                .font(
                    isRecording
                        ? .system(size: 11.2, weight: .medium)
                        : .system(size: 12, weight: .medium, design: .monospaced)
                )
                .foregroundStyle(isRecording ? palette.accentInkColor : palette.textPrimaryColor)
                .frame(minWidth: 68)
                .padding(.horizontal, 10)
                .padding(.vertical, 3.5)
                .background(
                    isRecording
                        ? palette.accentSoftColor
                        : (isPillHovered ? palette.cardHoverColor : palette.controlFillColor)
                )
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(
                            isRecording
                                ? palette.accentPrimaryColor
                                : (isPillHovered ? palette.accentPrimaryColor.opacity(0.6) : palette.cardBorderColor),
                            lineWidth: isRecording ? 1.5 : 1
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { isPillHovered = $0 }
            .darkTooltip(
                isRecording
                    ? L10n.text("按下新组合键，Esc 取消", "Press new shortcut, Esc to cancel", language: language)
                    : L10n.text("点击自定义快捷键", "Click to customize shortcut", language: language),
                edge: .top
            )
        }
        .padding(.vertical, 5)
    }
}
