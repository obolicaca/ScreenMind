import AppKit
import CaptureEngine
import OCREngine
import ScreenMindCore
import SwiftUI

/// Left column of the 1:1 equal-split workbench (`FR-02`):
/// 38pt icon toolbar, collapsible original image drawer, `⌘F` find bar,
/// Plain / Markdown / Code views, and bottom status bar with restore-original control.
struct LeftOCRWorkbenchView: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    @ObservedObject var settingsStore: SettingsStore

    @State private var showSearchPopover = false
    @State private var showExportPopover = false
    @State private var showClipboardPopover = false
    @State private var isHoveringOriginalImage = false
    @FocusState private var isFindFieldFocused: Bool

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var lang: AppLanguage {
        settingsStore.settings.language
    }

    private func t(_ zh: String, _ en: String) -> String {
        L10n.text(zh, en, language: lang)
    }

    var body: some View {
        VStack(spacing: 10) {
            leftToolbar

            if let errorBanner = viewModel.ocrErrorBanner {
                errorBannerView(errorBanner)
            }

            if viewModel.showFindDrawer {
                findDrawerBar
            }

            if viewModel.showOriginalImageDrawer, let asset = viewModel.capturedAsset {
                originalImageDrawer(asset: asset)
            }

            mainContentCard
        }
        .padding(.top, 10)
        .padding(.bottom, 12)
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .background(palette.isGlass ? Color.clear : Color(hex: palette.bgPaneAltHex))
    }

    // MARK: - Single-Row 38pt Rounded Icon Toolbar

    private var leftToolbar: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    // 1. View modes
                    toolbarIconButton(
                        symbol: "text.alignleft",
                        tooltip: t("纯文本视图", "Plain Text View"),
                        active: viewModel.textViewMode == .plainText
                    ) {
                        viewModel.textViewMode = .plainText
                    }
                    toolbarIconButton(
                        symbol: "doc.richtext",
                        tooltip: t("Markdown 实时渲染视图", "Live Markdown View"),
                        active: viewModel.textViewMode == .markdown
                    ) {
                        viewModel.textViewMode = .markdown
                    }
                    toolbarIconButton(
                        symbol: "chevron.left.forwardslash.chevron.right",
                        tooltip: t("代码块等宽视图", "Monospace Code View"),
                        active: viewModel.textViewMode == .code
                    ) {
                        viewModel.textViewMode = .code
                    }

                    toolbarDivider

                    // 2. Text cleaning & assist
                    toolbarIconButton(
                        symbol: "text.line.first.and.arrowtriangle.forward",
                        tooltip: viewModel.isLineBreakMerged
                            ? t("恢复原始换行", "Restore Original Line Breaks")
                            : t("智能合并段落断行", "Smart Merge Line Breaks"),
                        active: viewModel.isLineBreakMerged
                    ) {
                        viewModel.toggleMergeLineBreaks()
                    }
                    toolbarIconButton(
                        symbol: "wand.and.rays",
                        tooltip: t("智能清理多余空格", "Clean Extra Whitespace"),
                        active: false
                    ) {
                        viewModel.cleanExtraWhitespace()
                    }
                    toolbarIconButton(
                        symbol: "textformat.size",
                        tooltip: t("循环切换字号（当前 \(Int(viewModel.fontSize))pt）", "Cycle Font Size (\(Int(viewModel.fontSize))pt)"),
                        active: false
                    ) {
                        viewModel.cycleFontSize()
                    }
                    toolbarIconButton(
                        symbol: viewModel.isSpeakingLeft ? "speaker.slash.fill" : "speaker.wave.2",
                        tooltip: viewModel.isSpeakingLeft
                            ? t("停止系统语音朗读", "Stop Speaking")
                            : t("系统 TTS 语音朗读", "Speak Text"),
                        active: viewModel.isSpeakingLeft
                    ) {
                        viewModel.toggleSpeakLeftOCR()
                    }
                    toolbarIconButton(
                        symbol: "doc.text.magnifyingglass",
                        tooltip: t("页内查找 (⌘F)", "Find in Text (⌘F)"),
                        active: viewModel.showFindDrawer
                    ) {
                        let willShow = !viewModel.showFindDrawer
                        withAnimation(.easeInOut(duration: 0.16)) {
                            viewModel.showFindDrawer = willShow
                        }
                        if willShow {
                            viewModel.findFocusTrigger &+= 1
                        } else {
                            isFindFieldFocused = false
                        }
                    }

                    toolbarDivider

                    // 3. Original image & re-capture
                    toolbarIconButton(
                        symbol: "photo",
                        tooltip: t("展开 / 折叠原始截图对照抽屉", "Toggle Original Screenshot Preview"),
                        active: viewModel.showOriginalImageDrawer && viewModel.capturedAsset != nil,
                        disabled: viewModel.capturedAsset == nil
                    ) {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            viewModel.showOriginalImageDrawer.toggle()
                        }
                    }

                    toolbarIconButton(
                        symbol: "viewfinder",
                        tooltip: t("重新框选识别 (⇧⌘O)", "Recapture & OCR (⇧⌘O)"),
                        active: false
                    ) {
                        viewModel.onRequestRecaptureOCR?()
                    }

                    toolbarDivider

                    // 4. Selection multi-engine search
                    toolbarIconButton(
                        symbol: "magnifyingglass",
                        tooltip: t("划词多搜索引擎直达", "Search Selection Across Engines"),
                        active: showSearchPopover
                    ) {
                        showSearchPopover.toggle()
                    }
                    .compactPopover(isPresented: $showSearchPopover, palette: palette, edge: .bottom) {
                        selectionSearchPopover
                    }

                    // 5. Output & handoff
                    toolbarIconButton(
                        symbol: "doc.on.doc",
                        tooltip: t("复制全部文字 (⌘C)", "Copy All Text (⌘C)"),
                        active: false
                    ) {
                        viewModel.copyAllOCRText()
                    }
                    toolbarIconButton(
                        symbol: "character.book.closed",
                        tooltip: t("送去右侧翻译对照", "Translate in Right Pane"),
                        active: false
                    ) {
                        viewModel.sendToRightTranslation()
                    }
                    toolbarIconButton(
                        symbol: "bubble.left.and.text.bubble.right",
                        tooltip: t("送去右侧 AI 问答", "Ask AI in Right Pane"),
                        active: false
                    ) {
                        viewModel.sendToRightAIChat()
                    }
                    toolbarIconButton(
                        symbol: "square.and.arrow.down",
                        tooltip: (viewModel.capturedAsset != nil || viewModel.capturedPNGData != nil)
                            ? L10n.text("导出图片 (.png) 或文本 (.md / .txt)", "Export Image (.png) or Text (.md / .txt)", language: lang)
                            : L10n.text("导出文本 (.md / .txt)", "Export Text (.md / .txt)", language: lang),
                        active: showExportPopover
                    ) {
                        showExportPopover.toggle()
                    }
                    .compactPopover(isPresented: $showExportPopover, palette: palette, edge: .bottom) {
                        exportOptionsPopover
                    }

                    toolbarIconButton(
                        symbol: "clipboard",
                        tooltip: L10n.text("从最近剪贴板载入左侧预览", "Load Recent Clipboard into OCR Preview", language: lang),
                        active: showClipboardPopover
                    ) {
                        Task { await viewModel.refreshRecentClipboardItems() }
                        showClipboardPopover.toggle()
                    }
                    .compactPopover(isPresented: $showClipboardPopover, palette: palette, edge: .bottom) {
                        RightAIChatClipboardPopover(
                            viewModel: viewModel,
                            palette: palette,
                            language: lang,
                            headerTitle: L10n.text("最近剪贴板记录（点击载入左侧预览）", "Recent Clipboard (Click to Preview Left)", language: lang),
                            onSelectSnippet: { snippet in
                                viewModel.loadClipboardSnippetIntoLeftOCR(snippet)
                            },
                            onDismiss: {
                                showClipboardPopover = false
                            }
                        )
                    }
                }
                .padding(.vertical, 2)
            }

            // 6. Primary VLM AI Visual Enhance button pinned at trailing edge
            let vlmDisabled = viewModel.isRunningVLMOCR || viewModel.capturedPNGData == nil
            Button {
                viewModel.runVLMVisualEnhance()
            } label: {
                ZStack {
                    if viewModel.isRunningVLMOCR {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.72)
                            .colorScheme(palette.accentControlColorScheme)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.accentForegroundColor)
                    }
                }
                .frame(width: 28, height: 26)
                .background(palette.accentPrimaryColor.opacity(vlmDisabled && !viewModel.isRunningVLMOCR ? 0.36 : 1.0))
                .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(vlmDisabled)
            .darkTooltip(
                L10n.text(
                    "AI 增强识别（VLM 精准还原公式 / 表格 / 代码块为 Markdown）",
                    "AI Visual OCR (VLM restores formulas, tables & code as Markdown)",
                    language: lang
                ),
                edge: .bottom
            )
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

    private var toolbarDivider: some View {
        Rectangle()
            .fill(palette.subtleBorderColor)
            .frame(width: 1, height: 16)
            .padding(.horizontal, 2)
    }

    private func toolbarIconButton(
        symbol: String,
        tooltip: String,
        active: Bool,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        ThemedToolbarIconButton(
            symbol: symbol,
            palette: palette,
            isActive: active,
            isDisabled: disabled,
            size: 24,
            iconFontSize: 12.5,
            action: action
        )
        .darkTooltip(tooltip, edge: .bottom)
    }

    // MARK: - Popovers

    private var selectionSearchPopover: some View {
        let keyword = viewModel.currentSearchKeyword()
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.textSecondaryColor)
                Text(keyword.isEmpty ? t("暂无关键词", "No keyword") : t("搜索：「\(String(keyword.prefix(26)))」", "Search: \"\(String(keyword.prefix(26)))\""))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimaryColor)
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)

            SettingsCardDivider(palette: palette)

            VStack(alignment: .leading, spacing: 2) {
                ForEach(BuiltInSearchEngine.allCases) { engine in
                    Button {
                        showSearchPopover = false
                        viewModel.openBuiltInSearch(engine)
                    } label: {
                        HStack {
                            Text(engine.displayName)
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.textPrimaryColor)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10))
                                .foregroundStyle(palette.textSecondaryColor)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if !settingsStore.settings.customSearchEngines.isEmpty {
                    Rectangle().fill(palette.subtleBorderColor).frame(height: 1).padding(.vertical, 4)
                    ForEach(settingsStore.settings.customSearchEngines) { custom in
                        Button {
                            showSearchPopover = false
                            viewModel.openCustomSearch(custom)
                        } label: {
                            HStack {
                                Text(custom.name)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.textPrimaryColor)
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 10))
                                    .foregroundStyle(palette.textSecondaryColor)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(10)
        .frame(width: 224)
        .themedPopoverChrome(palette: palette)
    }

    private var exportOptionsPopover: some View {
        let hasImage = viewModel.capturedAsset != nil || viewModel.capturedPNGData != nil
        let defaultPath = settingsStore.settings.displayPath(for: .ocrText)
        return VStack(alignment: .leading, spacing: 6) {
            Text(
                hasImage
                    ? L10n.text("导出图片与 OCR 文本", "Export Image & OCR Text", language: lang)
                    : L10n.text("导出 OCR 文本", "Export OCR Text", language: lang)
            )
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(palette.textPrimaryColor)
            .padding(.horizontal, 6)
            Text(L10n.text("默认目录：\(defaultPath)", "Default: \(defaultPath)", language: lang))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(palette.textSecondaryColor)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 6)

            if hasImage {
                Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

                exportMenuRow(
                    title: L10n.text("一键保存原始图片 (.png)", "Quick Save Image (.png)", language: lang),
                    subtitle: L10n.text("按全局截图目录直接保存", "Uses default screenshot export mode", language: lang),
                    icon: "photo"
                ) {
                    showExportPopover = false
                    viewModel.exportCapturedImage(overrideMode: nil)
                }
                exportMenuRow(
                    title: L10n.text("另存为图片 (.png)…", "Save Image As…", language: lang),
                    subtitle: L10n.text("自由选择本机保存路径", "Choose any folder", language: lang),
                    icon: "photo.on.rectangle.angled"
                ) {
                    showExportPopover = false
                    viewModel.exportCapturedImage(overrideMode: .askEveryTime)
                }
            }

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            exportMenuRow(
                title: L10n.text("一键保存为 Markdown (.md)", "Quick Save as Markdown (.md)", language: lang),
                subtitle: L10n.text("按全局导出方式保存", "Uses default export mode", language: lang),
                icon: "doc.richtext"
            ) {
                showExportPopover = false
                viewModel.exportOCRText(fileExtension: "md", overrideMode: nil)
            }
            exportMenuRow(
                title: L10n.text("一键保存为纯文本 (.txt)", "Quick Save as Plain Text (.txt)", language: lang),
                subtitle: L10n.text("按全局导出方式保存", "Uses default export mode", language: lang),
                icon: "doc.plaintext"
            ) {
                showExportPopover = false
                viewModel.exportOCRText(fileExtension: "txt", overrideMode: nil)
            }
            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)
            exportMenuRow(
                title: L10n.text("另存为 .md…", "Save As .md…", language: lang),
                subtitle: L10n.text("自由选择本机目录", "Choose any folder", language: lang),
                icon: "folder"
            ) {
                showExportPopover = false
                viewModel.exportOCRText(fileExtension: "md", overrideMode: .askEveryTime)
            }
            exportMenuRow(
                title: L10n.text("另存为 .txt…", "Save As .txt…", language: lang),
                subtitle: L10n.text("自由选择本机目录", "Choose any folder", language: lang),
                icon: "folder"
            ) {
                showExportPopover = false
                viewModel.exportOCRText(fileExtension: "txt", overrideMode: .askEveryTime)
            }
        }
        .padding(10)
        .frame(width: 256)
        .themedPopoverChrome(palette: palette)
    }

    private func exportMenuRow(title: String, subtitle: String, icon: String, action: @escaping () -> Void) -> some View {
        ExportPopoverHoverRow(
            title: title,
            subtitle: subtitle,
            icon: icon,
            palette: palette,
            action: action
        )
    }

    // MARK: - Collapsible Drawers

    private func errorBannerView(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(Color(hex: palette.statusDangerHex))
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                .lineLimit(2)
            Spacer()
            Button {
                viewModel.ocrErrorBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.textSecondaryColor)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(hex: palette.statusDangerHex).opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var findDrawerBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textSecondaryColor)
            TextField(t("在识别文本中查找…", "Find in recognized text…"), text: $viewModel.findQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12.2))
                .focused($isFindFieldFocused)
                .onSubmit {
                    viewModel.navigateFindMatch(delta: 1)
                }
                .onAppear {
                    DispatchQueue.main.async {
                        isFindFieldFocused = true
                    }
                }
                .onChange(of: viewModel.findFocusTrigger) { _, _ in
                    DispatchQueue.main.async {
                        isFindFieldFocused = true
                    }
                }

            if !viewModel.findQuery.isEmpty {
                let count = viewModel.findMatchCount
                Text(count == 0 ? t("0 匹配", "0 matches") : "\(viewModel.activeFindMatchIndex + 1) / \(count)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.textSecondaryColor)
                ThemedToolbarIconButton(
                    symbol: "chevron.up",
                    palette: palette,
                    isDisabled: count == 0,
                    size: 22,
                    iconFontSize: 11,
                    cornerRadius: 5
                ) {
                    viewModel.navigateFindMatch(delta: -1)
                }
                ThemedToolbarIconButton(
                    symbol: "chevron.down",
                    palette: palette,
                    isDisabled: count == 0,
                    size: 22,
                    iconFontSize: 11,
                    cornerRadius: 5
                ) {
                    viewModel.navigateFindMatch(delta: 1)
                }
            }

            Button {
                viewModel.findQuery = ""
                withAnimation(.easeInOut(duration: 0.14)) {
                    viewModel.showFindDrawer = false
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.textSecondaryColor)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(palette.cardSurfaceColor)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
    }

    private func originalImageDrawer(asset: CapturedImageAsset) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                let w = Int(asset.pixelSize.width)
                let h = Int(asset.pixelSize.height)
                Label(
                    t(
                        "原始截图对照（\(w) × \(h) px）",
                        "Original Capture (\(w) × \(h) px)"
                    ),
                    systemImage: "photo"
                )
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.textSecondaryColor)
                Spacer()
                Button {
                    viewModel.onRequestPreviewOriginalImage?(asset)
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.textSecondaryColor)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .darkTooltip(t("放大预览原图", "Zoom Original Image"), edge: .bottom)

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        viewModel.showOriginalImageDrawer = false
                    }
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.textSecondaryColor)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .darkTooltip(t("折叠原图", "Collapse Preview"), edge: .bottom)
            }

            Button {
                viewModel.onRequestPreviewOriginalImage?(asset)
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    Image(nsImage: asset.makeNSImage())
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 158)
                        .background(palette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(
                                    isHoveringOriginalImage
                                        ? palette.accentPrimaryColor.opacity(0.65)
                                        : palette.subtleBorderColor.opacity(0.6),
                                    lineWidth: isHoveringOriginalImage ? 1.5 : 1
                                )
                        )

                    if isHoveringOriginalImage {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.magnifyingglass")
                                .font(.system(size: 10, weight: .semibold))
                            Text(t("点击放大预览", "Click to Zoom"))
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(palette.accentForegroundColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(palette.accentPrimaryColor.opacity(0.92))
                        .clipShape(Capsule())
                        .padding(8)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                guard hovering != isHoveringOriginalImage else { return }
                withAnimation(.easeOut(duration: 0.14)) {
                    isHoveringOriginalImage = hovering
                }
                if hovering {
                    NSCursor.pointingHand.push()
                } else {
                    NSCursor.pop()
                }
            }
            .onDisappear {
                if isHoveringOriginalImage {
                    isHoveringOriginalImage = false
                    NSCursor.pop()
                }
            }
            .darkTooltip(t("点击放大查看高清原图", "Click to inspect full-resolution image"), edge: .bottom)
        }
        .padding(9)
        .background(palette.cardSurfaceColor)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
    }

    // MARK: - Main Content Card + Status Bar

    private var mainContentCard: some View {
        VStack(spacing: 0) {
            ZStack {
                switch viewModel.textViewMode {
                case .plainText:
                    OCRPlainTextEditor(
                        text: $viewModel.ocrText,
                        selectedText: $viewModel.selectedOCRText,
                        fontSize: viewModel.fontSize,
                        isMonospace: false,
                        palette: palette,
                        language: lang,
                        findQuery: viewModel.showFindDrawer ? viewModel.findQuery : "",
                        activeMatchIndex: viewModel.activeFindMatchIndex,
                        onMergeLineBreaks: { viewModel.toggleMergeLineBreaks() },
                        onCleanWhitespace: { viewModel.cleanExtraWhitespace() },
                        onSpeakText: { viewModel.toggleSpeakLeftOCR() },
                        onSendToTranslation: { viewModel.sendToRightTranslation() },
                        onSendToAI: { viewModel.sendToRightAIChat() }
                    )

                case .code:
                    OCRPlainTextEditor(
                        text: $viewModel.ocrText,
                        selectedText: $viewModel.selectedOCRText,
                        fontSize: viewModel.fontSize,
                        isMonospace: true,
                        palette: palette,
                        language: lang,
                        findQuery: viewModel.showFindDrawer ? viewModel.findQuery : "",
                        activeMatchIndex: viewModel.activeFindMatchIndex,
                        onMergeLineBreaks: { viewModel.toggleMergeLineBreaks() },
                        onCleanWhitespace: { viewModel.cleanExtraWhitespace() },
                        onSpeakText: { viewModel.toggleSpeakLeftOCR() },
                        onSendToTranslation: { viewModel.sendToRightTranslation() },
                        onSendToAI: { viewModel.sendToRightAIChat() }
                    )
                    .background(palette.codeBlockColor)

                case .markdown:
                    ScrollView {
                        if viewModel.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            emptyTextPlaceholder
                        } else {
                            NativeMarkdownView(
                                markdown: viewModel.ocrText,
                                palette: palette,
                                baseFontSize: viewModel.fontSize,
                                language: lang
                            )
                            .padding(14)
                        }
                    }
                    .themedReadingSlimScrollbar(palette: palette)
                }

                if viewModel.isRunningLocalOCR {
                    VStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.regular)
                        Text(t("Apple Vision 本地离线识别中…", "Running offline Apple Vision OCR…"))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.readTextSecondaryColor)
                    }
                    .padding(16)
                    .background(palette.surfaceReadColor)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(palette.readSubtleBorderColor, lineWidth: 1)
                    )
                } else if viewModel.ocrText.isEmpty && viewModel.textViewMode != .markdown {
                    emptyTextPlaceholder
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(palette.readSubtleBorderColor)
                .frame(height: 1)

            // Bottom Minimal Status Bar (compact 23pt height)
            HStack(spacing: 8) {
                Text(viewModel.statusBarSummary)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(palette.readTextSecondaryColor)
                    .lineLimit(1)
                Spacer()
                Button {
                    viewModel.restoreInitialOCRText()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(
                            viewModel.canRestoreInitialOCRText
                                ? palette.readTextPrimaryColor
                                : palette.readTextSecondaryColor.opacity(0.45)
                        )
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canRestoreInitialOCRText)
                .darkTooltip(t("还原初始识别原文", "Restore Initial OCR Text"), edge: .top)
            }
            .padding(.horizontal, 11)
            .frame(height: 23)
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

    private var emptyTextPlaceholder: some View {
        VStack(spacing: 6) {
            Image(systemName: "text.viewfinder")
                .font(.system(size: 22))
                .foregroundStyle(palette.readTextSecondaryColor.opacity(0.55))
            Text(t("暂未识别到文字，可点击上方 ✨ 使用 VLM 视觉增强或直接键入内容", "No text recognized yet. Click ✨ above for VLM Vision OCR or start typing."))
                .font(.system(size: 12))
                .foregroundStyle(palette.readTextSecondaryColor)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ExportPopoverHoverRow: View {
    let title: String
    let subtitle: String
    let icon: String
    let palette: ThemePalette
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .frame(width: 16)
                    .foregroundStyle(isHovered ? palette.accentInkColor : palette.textSecondaryColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.2, weight: .medium))
                        .foregroundStyle(palette.textPrimaryColor)
                    Text(subtitle)
                        .font(.system(size: 10.2))
                        .foregroundStyle(palette.textSecondaryColor)
                }
                Spacer()
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: CompactPopoverTokens.itemCornerRadius, style: .continuous)
                    .fill(
                        isHovered
                            ? palette.accentPrimaryColor.opacity(palette.isDarkSurface ? 0.22 : 0.14)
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
