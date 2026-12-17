import AIEngine
import ScreenMindCore
import SwiftUI

/// Right column bilingual / multi-language Translation mode (`FR-03.2`):
/// 38pt equal-height toolbar (engine, source <-> target swap, translation style, TTS, copy, re-translate)
/// and full-height streaming Markdown/paragraph comparison pane.
struct RightTranslationPaneView: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    @ObservedObject var settingsStore: SettingsStore

    private let sourceLanguages = ["自动检测", "简体中文", "繁體中文", "English", "日本語", "한국어"]
    private let targetLanguages = ["简体中文", "English", "日本語", "한국어", "繁體中文"]

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var lang: AppLanguage {
        settingsStore.settings.language
    }

    private func localizedLanguageOptionTitle(_ canonical: String) -> String {
        switch canonical {
        case "自动检测": L10n.text("自动检测", "Auto", language: lang)
        case "简体中文": L10n.text("简体中文", "Chinese", language: lang)
        case "繁體中文": L10n.text("繁體中文", "Trad. ZH", language: lang)
        case "English": "English"
        case "日本語": L10n.text("日本語", "Japanese", language: lang)
        case "한국어": L10n.text("한국어", "Korean", language: lang)
        default: canonical
        }
    }

    private func localizedLanguageLongTitle(_ canonical: String) -> String {
        switch canonical {
        case "自动检测": L10n.text("自动检测", "Auto-detect", language: lang)
        case "简体中文": L10n.text("简体中文", "Simplified Chinese", language: lang)
        case "繁體中文": L10n.text("繁體中文", "Traditional Chinese", language: lang)
        case "English": "English"
        case "日本語": L10n.text("日本語", "Japanese", language: lang)
        case "한국어": L10n.text("한국어", "Korean", language: lang)
        default: canonical
        }
    }

    private func localizedEnginePickerTitle(_ engine: TranslationEngineOption) -> String {
        switch engine {
        case .llmAccurate: L10n.text("大模型精译", "AI Pro", language: lang)
        case .fastLite: L10n.text("轻量直译", "Fast Lite", language: lang)
        }
    }

    private func localizedEngineTitle(_ engine: TranslationEngineOption) -> String {
        switch engine {
        case .llmAccurate: L10n.text("大模型精译", "AI Translate", language: lang)
        case .fastLite: L10n.text("轻量直译", "Fast Lite", language: lang)
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            translationToolbar
            translationContentCard
        }
        .padding(.top, 10)
        .padding(.bottom, 12)
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .background(palette.isGlass ? Color.clear : Color(hex: palette.bgPaneAltHex))
    }

    // MARK: - Single-Row 38pt Rounded Toolbar (Equal Height to Left OCR Toolbar)

    private var translationToolbar: some View {
        HStack(spacing: lang == .en ? 3 : 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: lang == .en ? 3 : 5) {
                    Picker("", selection: $viewModel.translationEngine) {
                        ForEach(TranslationEngineOption.allCases) { engine in
                            Text(localizedEnginePickerTitle(engine)).tag(engine)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: lang == .en ? 76 : 88)
                    .darkTooltip(L10n.text("切换翻译引擎模式", "Switch Translation Engine", language: lang), edge: .bottom)

                    Rectangle()
                        .fill(palette.subtleBorderColor)
                        .frame(width: 1, height: 16)

                    Picker("", selection: $viewModel.translationSourceLanguage) {
                        ForEach(sourceLanguages, id: \.self) { option in
                            Text(localizedLanguageOptionTitle(option)).tag(option)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: lang == .en ? 74 : 82)

                    ThemedToolbarIconButton(
                        symbol: "arrow.left.arrow.right",
                        palette: palette,
                        size: lang == .en ? 22 : 24,
                        iconFontSize: 11,
                        cornerRadius: 6
                    ) {
                        viewModel.swapTranslationLanguages()
                    }
                    .darkTooltip(L10n.text("互换源语种与目标语种", "Swap Source & Target Languages", language: lang), edge: .bottom)

                    Picker("", selection: $viewModel.translationTargetLanguage) {
                        ForEach(targetLanguages, id: \.self) { option in
                            Text(localizedLanguageOptionTitle(option)).tag(option)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: lang == .en ? 74 : 82)

                    Rectangle()
                        .fill(palette.subtleBorderColor)
                        .frame(width: 1, height: 16)

                    Picker("", selection: $viewModel.translationStyle) {
                        ForEach(TranslationStyle.allCases) { style in
                            Text(shortStyleTitle(style)).tag(style)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: lang == .en ? 80 : 86)
                    .darkTooltip(
                        L10n.text("翻译风格：\(viewModel.translationStyle.localizedDisplayName(for: lang))", "Style: \(viewModel.translationStyle.localizedDisplayName(for: lang))", language: lang),
                        edge: .bottom
                    )
                }
                .padding(.vertical, 2)
            }

            HStack(spacing: lang == .en ? 2 : 3) {
                ThemedToolbarIconButton(
                    symbol: viewModel.isSpeakingTranslation ? "speaker.slash.fill" : "speaker.wave.2",
                    palette: palette,
                    isActive: viewModel.isSpeakingTranslation,
                    isDisabled: viewModel.translatedText.isEmpty,
                    size: 24,
                    iconFontSize: 12.2
                ) {
                    viewModel.toggleSpeakTranslation()
                }
                .darkTooltip(
                    viewModel.isSpeakingTranslation
                        ? L10n.text("停止朗读译文", "Stop Speaking", language: lang)
                        : L10n.text("朗读译文", "Speak Translation", language: lang),
                    edge: .bottom
                )

                ThemedToolbarIconButton(
                    symbol: "doc.on.doc",
                    palette: palette,
                    isDisabled: viewModel.translatedText.isEmpty,
                    size: 24,
                    iconFontSize: 12.2
                ) {
                    viewModel.copyTranslation()
                }
                .darkTooltip(L10n.text("复制译文", "Copy Translation", language: lang), edge: .bottom)

                if viewModel.isTranslating {
                    Button {
                        viewModel.stopTranslation()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(palette.accentForegroundColor)
                            .frame(width: 26, height: 26)
                            .background(palette.accentPrimaryColor)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .darkTooltip(L10n.text("停止翻译", "Stop Translation", language: settingsStore.settings.language), edge: .bottom)
                } else {
                    Button {
                        viewModel.triggerTranslation()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.8, weight: .semibold))
                            .foregroundStyle(palette.accentForegroundColor)
                            .frame(width: 26, height: 26)
                            .background(palette.accentPrimaryColor)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .darkTooltip(L10n.text("立即同步翻译左侧原文", "Translate Left Text Now", language: settingsStore.settings.language), edge: .bottom)
                }
            }
        }
        .padding(.horizontal, lang == .en ? 6 : 8)
        .frame(height: 38)
        .background(palette.cardSurfaceColor)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
    }

    private func shortStyleTitle(_ style: TranslationStyle) -> String {
        switch style {
        case .technical: L10n.text("技术文档", "Technical", language: lang)
        case .natural: L10n.text("地道润色", "Natural", language: lang)
        case .academic: L10n.text("学术严谨", "Academic", language: lang)
        }
    }

    // MARK: - Full-Height Streaming Translation Card

    private var translationContentCard: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let error = viewModel.translationError {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(palette.readStatusDangerColor)
                            Text(error)
                                .font(.system(size: 12))
                                .foregroundStyle(palette.readTextPrimaryColor)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.readStatusDangerColor.opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    if !viewModel.translatedText.isEmpty {
                        NativeMarkdownView(
                            markdown: viewModel.translatedText,
                            palette: palette,
                            baseFontSize: viewModel.fontSize,
                            language: lang
                        )
                    } else if viewModel.isTranslating {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text(L10n.text("正在流式翻译为 \(viewModel.translationTargetLanguage)…", "Translating to \(localizedLanguageLongTitle(viewModel.translationTargetLanguage))…", language: lang))
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.readTextSecondaryColor)
                        }
                        .padding(.top, 12)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "character.book.closed")
                                .font(.system(size: 24))
                                .foregroundStyle(palette.readTextSecondaryColor.opacity(0.55))
                            Text(L10n.text("点击下方按钮将左侧原文流式翻译为「\(viewModel.translationTargetLanguage)」", "Click below to translate the left text into \(localizedLanguageLongTitle(viewModel.translationTargetLanguage))", language: lang))
                                .font(.system(size: 12.2))
                                .foregroundStyle(palette.readTextSecondaryColor)
                                .multilineTextAlignment(.center)
                            SettingsPrimaryButton(title: L10n.text("立即翻译左侧原文", "Translate Text Now", language: lang), palette: palette) {
                                viewModel.triggerTranslation()
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 64)
                    }
                }
                .padding(14)
            }
            .themedReadingSlimScrollbar(palette: palette)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(palette.readSubtleBorderColor)
                .frame(height: 1)

            HStack {
                let modelLabel = viewModel.activeModelName.isEmpty
                    ? L10n.text("未配置模型", "No model", language: lang)
                    : viewModel.activeModelName
                Text("\(localizedEngineTitle(viewModel.translationEngine)) · \(modelLabel) · \(viewModel.translationStyle.localizedDisplayName(for: lang))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.readTextSecondaryColor)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if viewModel.isTranslating {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.65)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(palette.isGlass ? (palette.isReadSurfaceDark ? Color.white.opacity(0.04) : Color.black.opacity(0.03)) : Color(hex: palette.bgPaneAltHex))
        }
        .background(palette.surfaceReadColor)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(palette.surfaceReadBorderColor, lineWidth: 1)
        )
        .environment(\.colorScheme, palette.isReadSurfaceDark ? .dark : .light)
    }
}
