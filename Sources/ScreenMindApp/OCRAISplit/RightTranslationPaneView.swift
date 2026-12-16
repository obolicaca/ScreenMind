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
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    Picker("", selection: $viewModel.translationEngine) {
                        ForEach(TranslationEngineOption.allCases) { engine in
                            Text(engine.displayName).tag(engine)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 88)
                    .darkTooltip("切换翻译引擎模式", edge: .bottom)

                    Rectangle()
                        .fill(palette.subtleBorderColor)
                        .frame(width: 1, height: 16)

                    Picker("", selection: $viewModel.translationSourceLanguage) {
                        ForEach(sourceLanguages, id: \.self) { lang in
                            Text(lang).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 82)

                    Button {
                        viewModel.swapTranslationLanguages()
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.textPrimaryColor.opacity(0.86))
                            .frame(width: 24, height: 24)
                            .background(palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .darkTooltip("互换源语种与目标语种", edge: .bottom)

                    Picker("", selection: $viewModel.translationTargetLanguage) {
                        ForEach(targetLanguages, id: \.self) { lang in
                            Text(lang).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 82)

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
                    .frame(width: 86)
                    .darkTooltip("翻译风格：\(viewModel.translationStyle.displayName)", edge: .bottom)
                }
                .padding(.vertical, 2)
            }

            HStack(spacing: 3) {
                Button {
                    viewModel.toggleSpeakTranslation()
                } label: {
                    Image(systemName: viewModel.isSpeakingTranslation ? "speaker.slash.fill" : "speaker.wave.2")
                        .font(.system(size: 12.2))
                        .foregroundStyle(
                            viewModel.isSpeakingTranslation
                                ? Color(hex: palette.accentPrimaryHex)
                                : Color(hex: palette.textPrimaryHex).opacity(0.84)
                        )
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.translatedText.isEmpty)
                .darkTooltip(viewModel.isSpeakingTranslation ? "停止朗读译文" : "朗读译文", edge: .bottom)

                Button {
                    viewModel.copyTranslation()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 12.2))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex).opacity(0.84))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.translatedText.isEmpty)
                .darkTooltip("复制译文", edge: .bottom)

                if viewModel.isTranslating {
                    Button {
                        viewModel.stopTranslation()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(palette.dangerButtonFillColor)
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
        .padding(.horizontal, 8)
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
        case .technical: "技术文档"
        case .natural: "地道润色"
        case .academic: "学术严谨"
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
                                .foregroundStyle(palette.statusDangerColor)
                            Text(error)
                                .font(.system(size: 12))
                                .foregroundStyle(palette.readTextPrimaryColor)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.statusDangerColor.opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    if !viewModel.translatedText.isEmpty {
                        NativeMarkdownView(
                            markdown: viewModel.translatedText,
                            palette: palette,
                            baseFontSize: viewModel.fontSize
                        )
                    } else if viewModel.isTranslating {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("正在流式翻译为 \(viewModel.translationTargetLanguage)…")
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.readTextSecondaryColor)
                        }
                        .padding(.top, 12)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "character.book.closed")
                                .font(.system(size: 24))
                                .foregroundStyle(palette.readTextSecondaryColor.opacity(0.55))
                            Text("点击下方按钮将左侧原文流式翻译为「\(viewModel.translationTargetLanguage)」")
                                .font(.system(size: 12.2))
                                .foregroundStyle(palette.readTextSecondaryColor)
                                .multilineTextAlignment(.center)
                            SettingsPrimaryButton(title: "立即翻译左侧原文", palette: palette) {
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
                Text("\(viewModel.translationEngine.displayName) · \(viewModel.activeModelName.isEmpty ? "未配置模型" : viewModel.activeModelName) · \(viewModel.translationStyle.displayName)")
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
