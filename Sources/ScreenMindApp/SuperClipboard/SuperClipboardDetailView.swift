import AppKit
import ClipboardEngine
import ScreenMindCore
import ScreenMindStorage
import SwiftUI

/// Fixed `480pt` right detail preview pane (`FR-02.7`–`FR-02.10`):
/// Source header + image `原图 / 图内 OCR 文字` toggle, pure white preview card,
/// fixed 4-row Maccy-style structured metadata card, and bottom 1-second handoff action bar.
struct SuperClipboardDetailView: View {
    @ObservedObject var viewModel: SuperClipboardViewModel
    @ObservedObject var settingsStore: SettingsStore

    @State private var isHoveringPreviewImage = false
    @State private var showExportPopover = false

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var lang: AppLanguage {
        settingsStore.settings.language
    }

    private func localizedKindLabel(_ kind: ClipboardContentType) -> String {
        switch kind {
        case .text: L10n.text("文本", "Text", language: lang)
        case .rtf: L10n.text("富文本", "Rich Text", language: lang)
        case .image: L10n.text("图片", "Image", language: lang)
        case .code: L10n.text("代码", "Code", language: lang)
        case .link: L10n.text("链接", "Link", language: lang)
        case .file: L10n.text("文件", "File", language: lang)
        }
    }

    private func localizedImageTabTitle(_ tab: SuperClipboardImageTab) -> String {
        switch tab {
        case .original: L10n.text("原图", "Image", language: lang)
        case .ocrText: L10n.text("图内 OCR 文字", "Image OCR", language: lang)
        }
    }

    var body: some View {
        Group {
            if let record = viewModel.selectedRecord {
                VStack(spacing: 0) {
                    detailHeader(record)
                    Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

                    VStack(spacing: 10) {
                        previewCard(record)
                        maccyMetadataCard(record)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Rectangle().fill(palette.subtleBorderColor).frame(height: 1)
                    bottomActionBar(record)
                }
            } else {
                emptySelectionView
            }
        }
        .frame(minWidth: SuperClipboardLayoutMath.collapsedWidth, maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.isGlass ? Color.clear : Color(hex: palette.bgPaneAltHex))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(palette.subtleBorderColor)
                .frame(width: 1)
        }
        .onChange(of: viewModel.selectedID) { _, _ in
            showExportPopover = false
        }
    }

    private func clipboardExportPopover(for record: ClipboardRecord) -> some View {
        let category: ExportCategory = record.isImageRecord ? .screenshot : .ocrText
        var options: [UnifiedExportOption] = []

        if record.isImageRecord {
            options.append(
                UnifiedExportOption(
                    id: "clip-png",
                    symbol: "photo",
                    title: L10n.text("原始图片", "Image", language: lang),
                    extensionBadge: ".png"
                ) { mode in
                    viewModel.exportRecord(record, format: .imagePNG, overrideMode: mode)
                }
            )
            options.append(
                UnifiedExportOption(
                    id: "clip-jpg",
                    symbol: "photo.stack",
                    title: L10n.text("压缩图片", "JPEG", language: lang),
                    extensionBadge: ".jpg"
                ) { mode in
                    viewModel.exportRecord(record, format: .imageJPEG, overrideMode: mode)
                }
            )
            if let ocr = record.ocrText, !ocr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                options.append(
                    UnifiedExportOption(
                        id: "clip-ocr-md",
                        symbol: "doc.richtext",
                        title: L10n.text("图内 OCR", "OCR", language: lang),
                        extensionBadge: ".md"
                    ) { mode in
                        viewModel.exportRecord(record, format: .ocrMarkdown, overrideMode: mode)
                    }
                )
                options.append(
                    UnifiedExportOption(
                        id: "clip-ocr-txt",
                        symbol: "doc.plaintext",
                        title: L10n.text("图内 OCR", "OCR", language: lang),
                        extensionBadge: ".txt"
                    ) { mode in
                        viewModel.exportRecord(record, format: .ocrPlainText, overrideMode: mode)
                    }
                )
            }
        } else if record.contentKind == .file {
            let firstPath = (record.textContent ?? "")
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            let ext = firstPath.map { URL(fileURLWithPath: $0).pathExtension }.flatMap { $0.isEmpty ? nil : ".\($0)" } ?? ""
            options.append(
                UnifiedExportOption(
                    id: "clip-file",
                    symbol: "doc",
                    title: L10n.text("保存文件", "Save File", language: lang),
                    extensionBadge: ext
                ) { mode in
                    viewModel.exportRecord(record, format: .fileCopy, overrideMode: mode)
                }
            )
            options.append(
                UnifiedExportOption(
                    id: "clip-file-txt",
                    symbol: "doc.plaintext",
                    title: L10n.text("路径文本", "Path List", language: lang),
                    extensionBadge: ".txt"
                ) { mode in
                    viewModel.exportRecord(record, format: .textPlainText, overrideMode: mode)
                }
            )
        } else {
            options.append(
                UnifiedExportOption(
                    id: "clip-md",
                    symbol: "doc.richtext",
                    title: "Markdown",
                    extensionBadge: ".md"
                ) { mode in
                    viewModel.exportRecord(record, format: .textMarkdown, overrideMode: mode)
                }
            )
            options.append(
                UnifiedExportOption(
                    id: "clip-txt",
                    symbol: "doc.plaintext",
                    title: L10n.text("纯文本", "Plain Text", language: lang),
                    extensionBadge: ".txt"
                ) { mode in
                    viewModel.exportRecord(record, format: .textPlainText, overrideMode: mode)
                }
            )
        }

        return UnifiedExportPopoverView(
            initialMode: settingsStore.settings.exportSaveMode,
            defaultDirectoryDisplay: settingsStore.settings.displayPath(for: category),
            options: options,
            palette: palette,
            language: lang
        ) {
            showExportPopover = false
        }
    }

    // MARK: - Detail Header

    private func detailHeader(_ record: ClipboardRecord) -> some View {
        let isImage = record.isImageRecord
        return HStack(spacing: 8) {
            if let icon = viewModel.sourceAppIcon(for: record) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 18, height: 18)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }

            Text(record.sourceAppName.isEmpty ? L10n.text("系统", "System", language: lang) : record.sourceAppName)
                .font(.system(size: 12.2, weight: .semibold))
                .foregroundStyle(palette.textPrimaryColor)
                .lineLimit(1)

            Text(localizedKindLabel(record.contentKind))
                .font(.system(size: 10.2, weight: .medium))
                .foregroundStyle(palette.textSecondaryColor)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(palette.controlFillColor)
                .clipShape(Capsule())
                .fixedSize(horizontal: true, vertical: false)

            Spacer()

            if isImage {
                HStack(spacing: 2) {
                    ForEach(SuperClipboardImageTab.allCases) { tab in
                        let selected = viewModel.imageDetailTab == tab
                        Button {
                            viewModel.imageDetailTab = tab
                        } label: {
                            Text(localizedImageTabTitle(tab))
                                .font(.system(size: 10.8, weight: selected ? .semibold : .medium))
                                .foregroundStyle(
                                    selected ? palette.textPrimaryColor : palette.textSecondaryColor
                                )
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .frame(height: 22)
                                .background(selected ? palette.controlActiveColor : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(palette.controlFillColor)
                .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                .fixedSize(horizontal: true, vertical: false)
            }

            ThemedToolbarIconButton(
                symbol: "square.and.arrow.down",
                palette: palette,
                isActive: showExportPopover,
                size: 24,
                iconFontSize: 11.8,
                cornerRadius: 6
            ) {
                showExportPopover.toggle()
            }
            .darkTooltip(L10n.text("保存 / 导出", "Save / Export", language: lang), edge: .bottom)
            .compactPopover(isPresented: $showExportPopover, palette: palette, edge: .bottom) {
                clipboardExportPopover(for: record)
            }

            ThemedToolbarIconButton(
                symbol: record.isPinned ? "pin.fill" : "pin",
                palette: palette,
                isActive: record.isPinned,
                size: 24,
                iconFontSize: 11.8,
                cornerRadius: 6
            ) {
                viewModel.togglePin(record)
            }
            .darkTooltip(
                record.isPinned ? AppCopy.unpinItem(lang) : AppCopy.pinItem(lang),
                edge: .bottom
            )

            ThemedToolbarIconButton(
                symbol: "trash",
                palette: palette,
                isDestructive: true,
                size: 24,
                iconFontSize: 11.8,
                cornerRadius: 6
            ) {
                viewModel.deleteItems([record.id])
            }
            .darkTooltip(AppCopy.delete(lang), edge: .bottom)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(palette.isGlass ? palette.paneAltTintColor : Color(hex: palette.bgWindowHex))
    }

    // MARK: - High-Contrast Reading Preview Card

    private func previewCard(_ record: ClipboardRecord) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            switch record.contentKind {
            case .image:
                imagePreviewBody(record)
            case .link:
                linkPreviewBody(record)
            case .file:
                filePreviewBody(record)
            case .code:
                textPreviewBody(record, isMonospace: true)
            case .text, .rtf:
                textPreviewBody(record, isMonospace: false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.surfaceReadColor)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(palette.surfaceReadBorderColor, lineWidth: 1)
        )
        .themedReadingSlimScrollbar(palette: palette)
        .environment(\.colorScheme, palette.isReadSurfaceDark ? .dark : .light)
    }

    @ViewBuilder
    private func imagePreviewBody(_ record: ClipboardRecord) -> some View {
        if viewModel.imageDetailTab == .original {
            VStack(spacing: 0) {
                Button {
                    viewModel.onRequestPreviewFullImage?(record)
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        ZStack {
                            palette.codeBlockColor.opacity(0.65)
                            if let full = viewModel.selectedFullImage ?? viewModel.thumbnailImage(for: record) {
                                Image(nsImage: full)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .padding(10)
                            } else {
                                VStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text(L10n.text("正在加载原图…", "Loading image…", language: lang))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(palette.readTextSecondaryColor)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(
                                    isHoveringPreviewImage ? palette.accentPrimaryColor.opacity(0.65) : Color.clear,
                                    lineWidth: 1.5
                                )
                                .padding(4)
                        )

                        if isHoveringPreviewImage {
                            HStack(spacing: 4) {
                                Image(systemName: "plus.magnifyingglass")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(L10n.text("点击放大预览", "Click to Zoom", language: lang))
                                    .font(.system(size: 10.5, weight: .medium))
                            }
                            .foregroundStyle(palette.accentForegroundColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(palette.accentPrimaryColor.opacity(0.92))
                            .clipShape(Capsule())
                            .padding(10)
                            .transition(.opacity.combined(with: .scale(scale: 0.94)))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    guard hovering != isHoveringPreviewImage else { return }
                    withAnimation(.easeOut(duration: 0.14)) {
                        isHoveringPreviewImage = hovering
                    }
                    if hovering {
                        NSCursor.pointingHand.push()
                    } else {
                        NSCursor.pop()
                    }
                }
                .onDisappear {
                    if isHoveringPreviewImage {
                        isHoveringPreviewImage = false
                        NSCursor.pop()
                    }
                }
                .darkTooltip(L10n.text("点击放大预览", "Click to Zoom", language: lang), edge: .bottom)

                Rectangle().fill(palette.readSubtleBorderColor).frame(height: 1)

                // Compact OCR summary strip beneath the original screenshot
                HStack(spacing: 8) {
                    Image(systemName: "text.viewfinder")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.readAccentColor)

                    if let ocr = record.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !ocr.isEmpty {
                        Text(ocr.replacingOccurrences(of: "\n", with: " "))
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.readTextSecondaryColor)
                            .lineLimit(2)
                        Spacer()
                        Button(L10n.text("查看完整 OCR", "Full OCR", language: lang)) {
                            viewModel.imageDetailTab = .ocrText
                        }
                        .font(.system(size: 10.8, weight: .semibold))
                        .foregroundStyle(palette.readAccentColor)
                        .buttonStyle(.plain)
                    } else {
                        Text(
                            settingsStore.settings.clipboardBackgroundImageOCR
                                ? L10n.text("未检测到图内文字（或正在识别）", "No text detected (or OCR pending)", language: settingsStore.settings.language)
                                : L10n.text("后台图片 OCR 已关闭", "Background image OCR is off", language: settingsStore.settings.language)
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(palette.readTextSecondaryColor)
                        Spacer()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(palette.isGlass ? palette.codeBlockColor.opacity(0.55) : Color(hex: palette.bgPaneAltHex))
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    let ocrText = record.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if ocrText.isEmpty {
                        Text(L10n.text(
                            "此图片暂无后台 Vision OCR 文本，可点击下方「OCR / 翻译」执行高精度识别。",
                            "No background Vision OCR text yet. Click “OCR / Translate” below for full recognition.",
                            language: settingsStore.settings.language
                        ))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.readTextSecondaryColor)
                            .padding(14)
                    } else {
                        Text(
                            SuperClipboardViewModel.highlightedAttributedString(
                                ocrText,
                                query: viewModel.searchQuery,
                                palette: palette,
                                useReadingSurfaceColors: true
                            )
                        )
                        .font(.system(size: 12.6))
                        .lineSpacing(4)
                        .foregroundStyle(palette.readTextPrimaryColor)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                    }
                }
                .themedReadingSlimScrollbar(palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !(record.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                    Rectangle().fill(palette.readSubtleBorderColor).frame(height: 1)
                    HStack {
                        Text(L10n.text("离线 Apple Vision 识别结果 · 支持自由划选", "Offline Apple Vision OCR · Selectable", language: settingsStore.settings.language))
                            .font(.system(size: 10.8))
                            .foregroundStyle(palette.readTextSecondaryColor)
                        Spacer()
                        Button {
                            viewModel.copyOCRText(of: record)
                        } label: {
                            HStack(spacing: 5) {
                                CopySquaresIcon()
                                    .stroke(
                                        palette.readTextPrimaryColor,
                                        style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round)
                                    )
                                    .frame(width: 12, height: 12)
                                Text(L10n.text("复制 OCR 全文", "Copy OCR Text", language: settingsStore.settings.language))
                            }
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.readTextPrimaryColor)
                                .padding(.horizontal, 9)
                                .frame(height: 24)
                                .background(palette.isReadSurfaceDark ? Color.white.opacity(0.10) : Color.black.opacity(0.055))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(palette.readSubtleBorderColor, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(palette.isGlass ? palette.codeBlockColor.opacity(0.55) : Color(hex: palette.bgPaneAltHex))
                }
            }
        }
    }

    private func textPreviewBody(_ record: ClipboardRecord, isMonospace: Bool) -> some View {
        ScrollView(isMonospace ? [.vertical, .horizontal] : .vertical) {
            let content = record.textContent ?? record.ocrText ?? ""
            Text(
                SuperClipboardViewModel.highlightedAttributedString(
                    content,
                    query: viewModel.searchQuery,
                    palette: palette,
                    useReadingSurfaceColors: true
                )
            )
            .font(
                isMonospace
                    ? .system(size: 12, design: .monospaced)
                    : .system(size: 12.8)
            )
            .lineSpacing(isMonospace ? 3.5 : 4.5)
            .foregroundStyle(palette.readTextPrimaryColor)
            .textSelection(.enabled)
            .frame(maxWidth: isMonospace ? nil : 428, alignment: .leading)
            .padding(14)
            .themedReadingSlimScrollbar(palette: palette)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func linkPreviewBody(_ record: ClipboardRecord) -> some View {
        let raw = (record.textContent ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let linkAccent = palette.readAccentColor
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "link.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(linkAccent)
                Text(L10n.text("网页链接", "Web Link", language: lang))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.readTextPrimaryColor)
                Spacer()
                if let url = URL(string: raw) {
                    SettingsPrimaryButton(title: L10n.text("在浏览器打开", "Open in Browser", language: lang), palette: palette) {
                        NSWorkspace.shared.open(url)
                    }
                }
            }

            ScrollView {
                Text(
                    SuperClipboardViewModel.highlightedAttributedString(
                        raw,
                        query: viewModel.searchQuery,
                        palette: palette,
                        useReadingSurfaceColors: true
                    )
                )
                    .font(.system(size: 12.4, design: .monospaced))
                    .foregroundStyle(linkAccent)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .themedReadingSlimScrollbar(palette: palette)
            }
        }
        .padding(14)
    }

    private func filePreviewBody(_ record: ClipboardRecord) -> some View {
        let lang = settingsStore.settings.language
        let paths = (record.textContent ?? "")
            .split(separator: "\n")
            .map(String.init)
            .filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(L10n.text("本地文件引用（\(paths.count) 项）", "Local Files (\(paths.count))", language: lang), systemImage: "folder")
                    .font(.system(size: 12.2, weight: .semibold))
                    .foregroundStyle(palette.readTextPrimaryColor)
                Spacer()
                if let first = paths.first {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: first)])
                    } label: {
                        Text(L10n.text("在访达中显示", "Reveal in Finder", language: lang))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.readTextPrimaryColor)
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .background(palette.isReadSurfaceDark ? Color.white.opacity(0.10) : Color.black.opacity(0.055))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(palette.readSubtleBorderColor, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            Rectangle().fill(palette.readSubtleBorderColor).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(paths, id: \.self) { path in
                        HStack(spacing: 7) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                                .resizable()
                                .frame(width: 16, height: 16)
                            Text(path)
                                .font(.system(size: 11.4, design: .monospaced))
                                .foregroundStyle(palette.readTextPrimaryColor)
                                .textSelection(.enabled)
                                .lineLimit(2)
                        }
                    }
                }
                .themedReadingSlimScrollbar(palette: palette)
            }
        }
        .padding(14)
    }

    // MARK: - Fixed 4-Row Maccy-Style Structured Metadata Card (FR-02.9)

    private func maccyMetadataCard(_ record: ClipboardRecord) -> some View {
        VStack(spacing: 0) {
            metadataRow(label: L10n.text("应用", "Source App", language: lang)) {
                HStack(spacing: 5) {
                    if let icon = viewModel.sourceAppIcon(for: record) {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 14, height: 14)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    }
                    Text(record.sourceAppName.isEmpty ? L10n.text("系统", "System", language: lang) : record.sourceAppName)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.textPrimaryColor)
                    if !record.metaSummary.isEmpty {
                        Text("· \(record.metaSummary)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(palette.textSecondaryColor)
                            .lineLimit(1)
                    }
                }
            }
            SettingsCardDivider(palette: palette)
            metadataRow(label: L10n.text("首次复制时间", "First Copied", language: lang)) {
                Text(SuperClipboardViewModel.formatMaccyTimestamp(record.firstCopiedAt, language: lang))
                    .font(.system(size: 11.4, design: .monospaced))
                    .foregroundStyle(palette.textPrimaryColor)
            }
            SettingsCardDivider(palette: palette)
            metadataRow(label: L10n.text("上次复制时间", "Last Copied", language: lang)) {
                Text(SuperClipboardViewModel.formatMaccyTimestamp(record.lastCopiedAt, language: lang))
                    .font(.system(size: 11.4, design: .monospaced))
                    .foregroundStyle(palette.textPrimaryColor)
            }
            SettingsCardDivider(palette: palette)
            metadataRow(label: L10n.text("复制次数", "Copy Count", language: lang)) {
                Text(L10n.text("\(record.copyCount) 次", "\(record.copyCount)x", language: lang))
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.accentInkColor)
            }
        }
        .background(palette.cardSurfaceColor)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
    }

    private func metadataRow<ValueContent: View>(
        label: String,
        @ViewBuilder value: () -> ValueContent
    ) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11.2))
                .foregroundStyle(palette.textSecondaryColor)
            Spacer()
            value()
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
    }

    // MARK: - Bottom 1-Second Action Bar (FR-02.10)

    private func bottomActionBar(_ record: ClipboardRecord) -> some View {
        let isImage = record.isImageRecord
        let multiCount = viewModel.multiSelectedIDs.count
        let isCompactEnglish = isImage && lang == .en

        return HStack(spacing: isCompactEnglish ? 4.5 : 6) {
            if isImage {
                compactActionButton(
                    symbol: "pin",
                    title: AppCopy.pin(lang),
                    tooltip: L10n.text("贴图到桌面", "Pin to Desktop", language: lang),
                    compactPadding: isCompactEnglish
                ) {
                    viewModel.sendSelectedToPin()
                }
            }

            compactActionButton(
                symbol: "character.book.closed",
                title: isImage ? AppCopy.ocrAndTranslate(lang) : L10n.text("翻译", "Translate", language: lang),
                tooltip: isImage
                    ? L10n.text("送入 OCR 与翻译", "Send to OCR & Translate", language: lang)
                    : L10n.text("送入翻译对照", "Send to Translate", language: lang),
                compactPadding: isCompactEnglish
            ) {
                viewModel.sendSelectedToOCRorTranslate()
            }

            compactActionButton(
                symbol: "textformat",
                title: L10n.text("纯文本", "Plain Text", language: lang),
                tooltip: L10n.text("去格式纯文本粘贴 (⇧↵)", "Paste as Plain Text (⇧↵)", language: lang),
                compactPadding: isCompactEnglish
            ) {
                viewModel.pasteItem(record, plainTextOnly: true)
            }

            compactActionButton(
                symbol: "sparkles",
                title: multiCount > 1 ? L10n.text("送入 AI (\(multiCount))", "Ask AI (\(multiCount))", language: lang) : L10n.text("送入 AI", "Ask AI", language: lang),
                tooltip: multiCount > 1
                    ? L10n.text("将勾选的 \(multiCount) 条记录合并为上下文送入双栏 AI 问答", "Send \(multiCount) selected items as context to Split AI", language: lang)
                    : L10n.text("携带此条内容直接进入双栏 AI 问答", "Send this item as context to Split AI", language: lang),
                compactPadding: isCompactEnglish
            ) {
                viewModel.sendSelectionToAI()
            }

            Spacer(minLength: 2)

            Button {
                viewModel.pasteItem(record, plainTextOnly: false)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "return")
                        .font(.system(size: 10.5, weight: .bold))
                    Text(L10n.text("直接粘贴", "Paste", language: lang))
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(palette.accentForegroundColor)
                .padding(.horizontal, isCompactEnglish ? 9.5 : 11)
                .frame(height: 26)
                .background(palette.accentPrimaryColor)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .darkTooltip(L10n.text("立即粘贴至前一个活跃应用 (↵)", "Paste into previous active app (↵)", language: lang), edge: .top)
        }
        .padding(.horizontal, isCompactEnglish ? 10 : 12)
        .frame(height: 42)
        .background(palette.isGlass ? palette.paneAltTintColor : Color(hex: palette.bgWindowHex))
    }

    private func compactActionButton(
        symbol: String,
        title: String,
        tooltip: String,
        compactPadding: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: compactPadding ? 3.5 : 4) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .medium))
                Text(title)
                    .font(.system(size: compactPadding ? 10.6 : 11, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(palette.textPrimaryColor)
            .padding(.horizontal, compactPadding ? 6.5 : 8)
            .frame(height: 26)
            .background(palette.controlFillColor)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(palette.cardBorderColor, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .darkTooltip(tooltip, edge: .top)
    }

    private var emptySelectionView: some View {
        VStack(spacing: 8) {
            Image(systemName: "sidebar.right")
                .font(.system(size: 24))
                .foregroundStyle(palette.textSecondaryColor.opacity(0.45))
            Text(L10n.text("选择左侧任意一条剪贴板记录以预览详情", "Select any clipboard item on the left to preview", language: lang))
                .font(.system(size: 12.2))
                .foregroundStyle(palette.textSecondaryColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
