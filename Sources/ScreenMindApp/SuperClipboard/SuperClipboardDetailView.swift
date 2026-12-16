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

    private var palette: ThemePalette {
        settingsStore.settings.theme.palette
    }

    var body: some View {
        Group {
            if let record = viewModel.selectedRecord {
                VStack(spacing: 0) {
                    detailHeader(record)
                    Divider()

                    VStack(spacing: 10) {
                        previewCard(record)
                        maccyMetadataCard(record)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Divider()
                    bottomActionBar(record)
                }
            } else {
                emptySelectionView
            }
        }
        .frame(width: SuperClipboardLayoutMath.collapsedWidth)
        .background(Color(hex: palette.bgPaneAltHex))
    }

    // MARK: - Detail Header

    private func detailHeader(_ record: ClipboardRecord) -> some View {
        let isImage = record.contentType == ClipboardContentType.image.rawValue
        return HStack(spacing: 8) {
            if let icon = viewModel.sourceAppIcon(for: record) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 18, height: 18)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }

            Text(record.sourceAppName.isEmpty ? "系统" : record.sourceAppName)
                .font(.system(size: 12.2, weight: .semibold))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                .lineLimit(1)

            Text(typeDisplayLabel(for: record.contentType))
                .font(.system(size: 10.2, weight: .medium))
                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color(hex: palette.bgCanvasHex))
                .clipShape(Capsule())

            Spacer()

            if isImage {
                HStack(spacing: 2) {
                    ForEach(SuperClipboardImageTab.allCases) { tab in
                        let selected = viewModel.imageDetailTab == tab
                        Button {
                            viewModel.imageDetailTab = tab
                        } label: {
                            Text(tab.title)
                                .font(.system(size: 10.8, weight: selected ? .semibold : .medium))
                                .foregroundStyle(
                                    selected ? Color(hex: palette.textPrimaryHex) : Color(hex: palette.textSecondaryHex)
                                )
                                .padding(.horizontal, 8)
                                .frame(height: 22)
                                .background(selected ? Color(hex: palette.bgWindowHex) : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(Color(hex: palette.bgCanvasHex))
                .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            }

            Button {
                viewModel.togglePin(record)
            } label: {
                Image(systemName: record.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11.8, weight: .medium))
                    .foregroundStyle(
                        record.isPinned ? Color(hex: palette.accentPrimaryHex) : Color(hex: palette.textSecondaryHex)
                    )
                    .frame(width: 24, height: 24)
                    .background(record.isPinned ? Color(hex: palette.accentSoftHex) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(record.isPinned ? "取消置顶收藏" : "置顶收藏此条", edge: .bottom)

            Button {
                viewModel.deleteItems([record.id])
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11.8, weight: .medium))
                    .foregroundStyle(Color(hex: palette.statusDangerHex).opacity(0.85))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .darkTooltip("删除此条历史记录", edge: .bottom)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Color(hex: palette.bgWindowHex))
    }

    // MARK: - Pure White Main Preview Card

    private func previewCard(_ record: ClipboardRecord) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            switch record.contentType {
            case ClipboardContentType.image.rawValue:
                imagePreviewBody(record)
            case ClipboardContentType.link.rawValue:
                linkPreviewBody(record)
            case ClipboardContentType.file.rawValue:
                filePreviewBody(record)
            case ClipboardContentType.code.rawValue:
                textPreviewBody(record, isMonospace: true)
            default:
                textPreviewBody(record, isMonospace: false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func imagePreviewBody(_ record: ClipboardRecord) -> some View {
        if viewModel.imageDetailTab == .original {
            VStack(spacing: 0) {
                ZStack {
                    Color(hex: palette.bgCanvasHex).opacity(0.55)
                    if let full = viewModel.selectedFullImage ?? viewModel.thumbnailImage(for: record) {
                        Image(nsImage: full)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .padding(10)
                    } else {
                        VStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("正在加载原图…")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                // Compact OCR summary strip beneath the original screenshot
                HStack(spacing: 8) {
                    Image(systemName: "text.viewfinder")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(hex: palette.accentPrimaryHex))

                    if let ocr = record.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !ocr.isEmpty {
                        Text(ocr.replacingOccurrences(of: "\n", with: " "))
                            .font(.system(size: 11.2))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            .lineLimit(2)
                        Spacer()
                        Button("查看完整 OCR") {
                            viewModel.imageDetailTab = .ocrText
                        }
                        .font(.system(size: 10.8, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                        .buttonStyle(.plain)
                    } else {
                        Text(
                            settingsStore.settings.clipboardBackgroundImageOCR
                                ? "暂未检测到图内文字（或后台离线 Vision OCR 正在队列中）"
                                : "后台图片自动 OCR 已关闭（可在设置开启）"
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        Spacer()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(hex: palette.bgPaneAltHex))
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    let ocrText = record.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if ocrText.isEmpty {
                        Text("此图片暂无后台 Vision OCR 文本，可点击下方「OCR / 翻译」执行高精度识别。")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            .padding(14)
                    } else {
                        Text(
                            SuperClipboardViewModel.highlightedAttributedString(
                                ocrText,
                                query: viewModel.searchQuery,
                                palette: palette
                            )
                        )
                        .font(.system(size: 12.6))
                        .lineSpacing(4)
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !(record.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                    Divider()
                    HStack {
                        Text("离线 Apple Vision 识别结果 · 支持自由划选")
                            .font(.system(size: 10.8))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        Spacer()
                        Button {
                            viewModel.copyOCRText(of: record)
                        } label: {
                            Label("复制 OCR 全文", systemImage: "doc.on.doc")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color(hex: palette.bgPaneAltHex))
                }
            }
        }
    }

    private func textPreviewBody(_ record: ClipboardRecord, isMonospace: Bool) -> some View {
        ScrollView([.vertical, .horizontal]) {
            let content = record.textContent ?? record.ocrText ?? ""
            Text(
                SuperClipboardViewModel.highlightedAttributedString(
                    content,
                    query: viewModel.searchQuery,
                    palette: palette
                )
            )
            .font(
                isMonospace
                    ? .system(size: 12, design: .monospaced)
                    : .system(size: 12.8)
            )
            .lineSpacing(isMonospace ? 3.5 : 4.5)
            .foregroundStyle(Color(hex: palette.textPrimaryHex))
            .textSelection(.enabled)
            .frame(maxWidth: isMonospace ? nil : 428, alignment: .leading)
            .padding(14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func linkPreviewBody(_ record: ClipboardRecord) -> some View {
        let raw = (record.textContent ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "link.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                Text("网页链接")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                Spacer()
                if let url = URL(string: raw) {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("在浏览器打开", systemImage: "safari")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: palette.accentPrimaryHex))
                    .controlSize(.small)
                }
            }

            ScrollView {
                Text(SuperClipboardViewModel.highlightedAttributedString(raw, query: viewModel.searchQuery, palette: palette))
                    .font(.system(size: 12.4, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
    }

    private func filePreviewBody(_ record: ClipboardRecord) -> some View {
        let paths = (record.textContent ?? "")
            .split(separator: "\n")
            .map(String.init)
            .filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("本地文件引用（\(paths.count) 项）", systemImage: "folder")
                    .font(.system(size: 12.2, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                Spacer()
                if let first = paths.first {
                    Button("在 Finder 中显示") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: first)])
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(paths, id: \.self) { path in
                        HStack(spacing: 7) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                                .resizable()
                                .frame(width: 16, height: 16)
                            Text(path)
                                .font(.system(size: 11.4, design: .monospaced))
                                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                                .textSelection(.enabled)
                                .lineLimit(2)
                        }
                    }
                }
            }
        }
        .padding(14)
    }

    // MARK: - Fixed 4-Row Maccy-Style Structured Metadata Card (FR-02.9)

    private func maccyMetadataCard(_ record: ClipboardRecord) -> some View {
        VStack(spacing: 0) {
            metadataRow(label: "应用") {
                HStack(spacing: 5) {
                    if let icon = viewModel.sourceAppIcon(for: record) {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 14, height: 14)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    }
                    Text(record.sourceAppName.isEmpty ? "系统" : record.sourceAppName)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    if !record.metaSummary.isEmpty {
                        Text("· \(record.metaSummary)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            .lineLimit(1)
                    }
                }
            }
            Divider()
            metadataRow(label: "首次复制时间") {
                Text(SuperClipboardViewModel.formatMaccyTimestamp(record.firstCopiedAt))
                    .font(.system(size: 11.4, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
            }
            Divider()
            metadataRow(label: "上次复制时间") {
                Text(SuperClipboardViewModel.formatMaccyTimestamp(record.lastCopiedAt))
                    .font(.system(size: 11.4, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
            }
            Divider()
            metadataRow(label: "复制次数") {
                Text("\(record.copyCount) 次")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.accentPrimaryHex))
            }
        }
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    private func metadataRow<ValueContent: View>(
        label: String,
        @ViewBuilder value: () -> ValueContent
    ) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11.2))
                .foregroundStyle(Color(hex: palette.textSecondaryHex))
            Spacer()
            value()
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
    }

    // MARK: - Bottom 1-Second Action Bar (FR-02.10)

    private func bottomActionBar(_ record: ClipboardRecord) -> some View {
        let isImage = record.contentType == ClipboardContentType.image.rawValue
        let multiCount = viewModel.multiSelectedIDs.count

        return HStack(spacing: 6) {
            if isImage {
                compactActionButton(
                    symbol: "pin",
                    title: "贴图 Pin",
                    tooltip: "将此历史截图作为无边框贴图置顶到桌面"
                ) {
                    viewModel.sendSelectedToPin()
                }
            }

            compactActionButton(
                symbol: "character.book.closed",
                title: isImage ? "OCR / 翻译" : "翻译",
                tooltip: isImage ? "送入双栏工作台执行 OCR 与翻译对照" : "送入双栏翻译对照"
            ) {
                viewModel.sendSelectedToOCRorTranslate()
            }

            compactActionButton(
                symbol: "textformat",
                title: "纯文本",
                tooltip: "去格式纯文本粘贴 (⇧↵)"
            ) {
                viewModel.pasteItem(record, plainTextOnly: true)
            }

            compactActionButton(
                symbol: "sparkles",
                title: multiCount > 1 ? "送入 AI (\(multiCount))" : "送入 AI",
                tooltip: multiCount > 1
                    ? "将勾选的 \(multiCount) 条记录合并为上下文送入双栏 AI 问答"
                    : "携带此条内容直接进入双栏 AI 问答"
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
                    Text("直接粘贴")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .frame(height: 26)
                .background(Color(hex: palette.accentPrimaryHex))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip("立即粘贴至前一个活跃应用 (↵)", edge: .top)
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(Color(hex: palette.bgWindowHex))
    }

    private func compactActionButton(
        symbol: String,
        title: String,
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(Color(hex: palette.textPrimaryHex))
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(Color(hex: palette.bgCanvasHex))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.black.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .darkTooltip(tooltip, edge: .top)
    }

    private var emptySelectionView: some View {
        VStack(spacing: 8) {
            Image(systemName: "sidebar.right")
                .font(.system(size: 24))
                .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.45))
            Text("选择左侧任意一条剪贴板记录以预览详情")
                .font(.system(size: 12.2))
                .foregroundStyle(Color(hex: palette.textSecondaryHex))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func typeDisplayLabel(for contentType: String) -> String {
        switch contentType {
        case ClipboardContentType.image.rawValue: "图片截图"
        case ClipboardContentType.code.rawValue: "代码片段"
        case ClipboardContentType.link.rawValue: "网页链接"
        case ClipboardContentType.file.rawValue: "文件"
        case ClipboardContentType.rtf.rawValue: "富文本"
        default: "纯文本"
        }
    }
}
