import AppKit
import ClipboardEngine
import ScreenMindCore
import ScreenMindStorage
import SwiftUI

/// Fixed `480pt` left pane of the Super Clipboard window (`FR-01.3` & `FR-02.5`–`FR-02.6`):
/// Pure full-width FTS5 search bar, 5-icon filter strip + batch clear controls,
/// pinned / regular history list with real source app icons, inline image thumbnails & OCR badges,
/// single-click instant copy feedback, and multi-select footer.
struct SuperClipboardListView: View {
    @ObservedObject var viewModel: SuperClipboardViewModel
    @ObservedObject var settingsStore: SettingsStore

    @State private var showClearAllPopover = false
    @FocusState private var isSearchFocused: Bool

    private var palette: ThemePalette {
        settingsStore.settings.theme.palette
    }

    var body: some View {
        VStack(spacing: 0) {
            compactHeader
            Divider()
            historyList
            Divider()
            footerBar
        }
        .frame(width: SuperClipboardLayoutMath.collapsedWidth)
        .background(Color(hex: palette.bgPaneAltHex))
    }

    // MARK: - Two-Row Compact Header

    private var compactHeader: some View {
        VStack(spacing: 8) {
            // Row 1: Full-width pure FTS5 search input
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))

                TextField("搜索文本、图片 OCR 关键词或来源应用…", text: $viewModel.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.6))
                    .focused($isSearchFocused)

                if !viewModel.searchQuery.isEmpty {
                    Button {
                        viewModel.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.75))
                    }
                    .buttonStyle(.plain)
                    .darkTooltip("清空搜索词 (Esc)", edge: .bottom)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Color(hex: palette.bgWindowHex))
            .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .stroke(Color.black.opacity(0.10), lineWidth: 1)
            )

            // Row 2: 5 icon filters + multi-select clear + red clear-all popover
            HStack(spacing: 4) {
                filterIconButton(.all, symbol: "tray.full", tooltip: "全部历史")
                filterIconButton(.image, symbol: "photo", tooltip: "图片与截图")
                filterIconButton(.text, symbol: "doc.plaintext", tooltip: "纯文本")
                filterIconButton(.codeAndLink, symbol: "chevron.left.forwardslash.chevron.right", tooltip: "代码与链接")
                filterIconButton(.pinned, symbol: "pin", tooltip: "已置顶收藏")

                Spacer()

                if !viewModel.multiSelectedIDs.isEmpty {
                    Button {
                        viewModel.deleteMultiSelected()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "trash")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("多选清空 (\(viewModel.multiSelectedIDs.count))")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(Color(hex: palette.statusDangerHex))
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(Color(hex: palette.statusDangerHex).opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .darkTooltip("删除已勾选的 \(viewModel.multiSelectedIDs.count) 条记录", edge: .bottom)
                }

                Button {
                    showClearAllPopover.toggle()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "trash.slash")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("一键清空")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(Color(hex: palette.statusDangerHex))
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(Color(hex: palette.statusDangerHex).opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .stroke(Color(hex: palette.statusDangerHex).opacity(0.22), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .disabled(viewModel.items.isEmpty)
                .darkTooltip("一键清空历史（可选保留置顶收藏或彻底清空）", edge: .bottom)
                .popover(isPresented: $showClearAllPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                    clearAllConfirmationPopover
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(hex: palette.bgPaneAltHex))
    }

    private func filterIconButton(
        _ filter: ClipboardFilterKind,
        symbol: String,
        tooltip: String
    ) -> some View {
        let active = viewModel.activeFilter == filter
        return Button {
            viewModel.activeFilter = filter
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? .white : Color(hex: palette.textPrimaryHex).opacity(0.82))
                .frame(width: 28, height: 24)
                .background(active ? Color(hex: palette.accentPrimaryHex) : Color(hex: palette.bgWindowHex))
                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .stroke(active ? Color.clear : Color.black.opacity(0.08), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .darkTooltip(tooltip, edge: .bottom)
    }

    private var clearAllConfirmationPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("选择清空范围")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
            Text("置顶收藏记录默认免受普通清理影响，同步清理磁盘截图缓存。")
                .font(.system(size: 10.8))
                .foregroundStyle(Color(hex: palette.textSecondaryHex))

            Divider()

            Button {
                showClearAllPopover = false
                viewModel.clearHistory(includePinned: false)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "pin.slash")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("清空全部非置顶记录（保留收藏）")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text("推荐 · 保留你固定置顶的常用片段")
                            .font(.system(size: 10.2))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    }
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(hex: palette.bgCanvasHex))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                showClearAllPopover = false
                viewModel.clearHistory(includePinned: true)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: palette.statusDangerHex))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("彻底清空全部历史（含置顶）")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(hex: palette.statusDangerHex))
                        Text("不可撤销 · 删除全部历史记录与缓存图")
                            .font(.system(size: 10.2))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    }
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(hex: palette.statusDangerHex).opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(width: 268)
    }

    // MARK: - History List (Pinned Section + 1px Divider + Regular History)

    private var historyList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if viewModel.items.isEmpty && !viewModel.isLoading {
                        emptyStateView
                    } else {
                        let pinned = viewModel.pinnedItems
                        let regular = viewModel.regularItems

                        if !pinned.isEmpty {
                            sectionTitle("置顶收藏", count: pinned.count)
                            ForEach(Array(pinned.enumerated()), id: \.element.id) { idx, item in
                                SuperClipboardRowView(
                                    record: item,
                                    isSelected: viewModel.selectedID == item.id,
                                    isChecked: viewModel.multiSelectedIDs.contains(item.id),
                                    hasAnyMultiSelection: !viewModel.multiSelectedIDs.isEmpty,
                                    isCopiedFlash: viewModel.copiedFlashItemID == item.id,
                                    shortcutLabel: idx == 0 ? "⌥P" : nil,
                                    searchQuery: viewModel.searchQuery,
                                    didMatchOCR: viewModel.didSearchMatchOCR(for: item),
                                    sourceAppIcon: viewModel.sourceAppIcon(for: item),
                                    thumbnail: viewModel.thumbnailImage(for: item),
                                    palette: palette,
                                    onSingleClick: { cmdHeld in
                                        viewModel.handleRowSingleClick(item, commandHeld: cmdHeld)
                                    },
                                    onDoubleClick: {
                                        viewModel.handleRowDoubleClick(item)
                                    },
                                    onToggleCheck: {
                                        viewModel.toggleMultiSelect(item.id)
                                    },
                                    onTogglePin: {
                                        viewModel.togglePin(item)
                                    },
                                    onCopyPlainText: {
                                        viewModel.copyItem(item, plainTextOnly: true)
                                    },
                                    onPaste: {
                                        viewModel.pasteItem(item, plainTextOnly: false)
                                    },
                                    onPinImage: {
                                        viewModel.selectItem(item)
                                        viewModel.sendSelectedToPin()
                                    },
                                    onOCRorTranslate: {
                                        viewModel.selectItem(item)
                                        viewModel.sendSelectedToOCRorTranslate()
                                    },
                                    onSendToAI: {
                                        viewModel.selectItem(item)
                                        viewModel.sendSelectionToAI()
                                    },
                                    onDelete: {
                                        viewModel.deleteItems([item.id])
                                    }
                                )
                                .id(item.id)
                            }
                        }

                        if !pinned.isEmpty && !regular.isEmpty {
                            Rectangle()
                                .fill(Color.black.opacity(0.08))
                                .frame(height: 1)
                                .padding(.vertical, 5)
                                .padding(.horizontal, 4)
                        }

                        if !regular.isEmpty {
                            if !pinned.isEmpty {
                                sectionTitle("最近历史", count: regular.count)
                            }
                            ForEach(Array(regular.enumerated()), id: \.element.id) { idx, item in
                                SuperClipboardRowView(
                                    record: item,
                                    isSelected: viewModel.selectedID == item.id,
                                    isChecked: viewModel.multiSelectedIDs.contains(item.id),
                                    hasAnyMultiSelection: !viewModel.multiSelectedIDs.isEmpty,
                                    isCopiedFlash: viewModel.copiedFlashItemID == item.id,
                                    shortcutLabel: idx < 9 ? "⌥\(idx + 1)" : nil,
                                    searchQuery: viewModel.searchQuery,
                                    didMatchOCR: viewModel.didSearchMatchOCR(for: item),
                                    sourceAppIcon: viewModel.sourceAppIcon(for: item),
                                    thumbnail: viewModel.thumbnailImage(for: item),
                                    palette: palette,
                                    onSingleClick: { cmdHeld in
                                        viewModel.handleRowSingleClick(item, commandHeld: cmdHeld)
                                    },
                                    onDoubleClick: {
                                        viewModel.handleRowDoubleClick(item)
                                    },
                                    onToggleCheck: {
                                        viewModel.toggleMultiSelect(item.id)
                                    },
                                    onTogglePin: {
                                        viewModel.togglePin(item)
                                    },
                                    onCopyPlainText: {
                                        viewModel.copyItem(item, plainTextOnly: true)
                                    },
                                    onPaste: {
                                        viewModel.pasteItem(item, plainTextOnly: false)
                                    },
                                    onPinImage: {
                                        viewModel.selectItem(item)
                                        viewModel.sendSelectedToPin()
                                    },
                                    onOCRorTranslate: {
                                        viewModel.selectItem(item)
                                        viewModel.sendSelectedToOCRorTranslate()
                                    },
                                    onSendToAI: {
                                        viewModel.selectItem(item)
                                        viewModel.sendSelectionToAI()
                                    },
                                    onDelete: {
                                        viewModel.deleteItems([item.id])
                                    }
                                )
                                .id(item.id)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .onChange(of: viewModel.selectedID) { _, nextID in
                if let nextID {
                    withAnimation(.easeInOut(duration: 0.12)) {
                        proxy.scrollTo(nextID, anchor: .center)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sectionTitle(_ title: String, count: Int) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Color(hex: palette.textSecondaryHex))
            Text("\(count)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.75))
            Spacer()
        }
        .padding(.horizontal, 6)
        .padding(.top, 2)
        .padding(.bottom, 1)
    }

    private var emptyStateView: some View {
        VStack(spacing: 8) {
            Image(systemName: viewModel.searchQuery.isEmpty ? "clipboard" : "magnifyingglass")
                .font(.system(size: 24))
                .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.5))
            Text(viewModel.searchQuery.isEmpty ? "暂无剪贴板历史记录" : "未找到包含「\(viewModel.searchQuery)」的记录")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
            Text(
                viewModel.searchQuery.isEmpty
                    ? "在任意软件中按 ⌘C 复制文字、代码、链接或截图后将自动收录，密码管理器已受隐私保护。"
                    : "可切换上方类型筛选，或等待新复制的截图完成后台离线 OCR 索引。"
            )
            .font(.system(size: 11.2))
            .foregroundStyle(Color(hex: palette.textSecondaryHex))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 28)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 96)
    }

    // MARK: - Bottom Multi-Select & Status Footer

    private var footerBar: some View {
        HStack(spacing: 8) {
            Button {
                viewModel.toggleSelectAll()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: viewModel.allVisibleSelected ? "checkmark.square.fill" : "square")
                        .font(.system(size: 11.5))
                        .foregroundStyle(
                            viewModel.allVisibleSelected
                                ? Color(hex: palette.accentPrimaryHex)
                                : Color(hex: palette.textSecondaryHex)
                        )
                    Text(viewModel.allVisibleSelected ? "取消全选" : "全选")
                        .font(.system(size: 11.2, weight: .medium))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                }
            }
            .buttonStyle(.plain)
            .disabled(viewModel.items.isEmpty)
            .darkTooltip("全选或取消全选当前列表条目", edge: .top)

            Text(
                viewModel.multiSelectedIDs.isEmpty
                    ? "共 \(viewModel.items.count) 条"
                    : "已勾选 \(viewModel.multiSelectedIDs.count) / \(viewModel.items.count) 条"
            )
            .font(.system(size: 10.8, design: .monospaced))
            .foregroundStyle(Color(hex: palette.textSecondaryHex))

            Spacer()

            if !viewModel.multiSelectedIDs.isEmpty {
                Button {
                    viewModel.sendSelectionToAI()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("多选送入 AI (\(viewModel.multiSelectedIDs.count))")
                            .font(.system(size: 11.2, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Color(hex: palette.accentPrimaryHex))
                    .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                }
                .buttonStyle(.plain)
                .darkTooltip("将勾选的 \(viewModel.multiSelectedIDs.count) 条记录合并为结构化上下文送入双栏 AI 问答", edge: .top)
            } else {
                Text("单击复制 · 双击\(viewModel.isDetailExpanded ? "粘贴" : "详情") · ⌘I 展开")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.85))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(Color(hex: palette.bgWindowHex))
    }
}

// MARK: - Single History Row

private struct SuperClipboardRowView: View {
    let record: ClipboardRecord
    let isSelected: Bool
    let isChecked: Bool
    let hasAnyMultiSelection: Bool
    let isCopiedFlash: Bool
    let shortcutLabel: String?
    let searchQuery: String
    let didMatchOCR: Bool
    let sourceAppIcon: NSImage?
    let thumbnail: NSImage?
    let palette: ThemePalette

    let onSingleClick: (Bool) -> Void
    let onDoubleClick: () -> Void
    let onToggleCheck: () -> Void
    let onTogglePin: () -> Void
    let onCopyPlainText: () -> Void
    let onPaste: () -> Void
    let onPinImage: () -> Void
    let onOCRorTranslate: () -> Void
    let onSendToAI: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    private var isImage: Bool {
        record.contentType == ClipboardContentType.image.rawValue
    }

    var body: some View {
        HStack(spacing: 8) {
            // Optional multi-select checkbox
            if isHovered || isChecked || hasAnyMultiSelection {
                Button(action: onToggleCheck) {
                    Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                        .font(.system(size: 12.5))
                        .foregroundStyle(
                            isChecked ? Color(hex: palette.accentPrimaryHex) : Color(hex: palette.textSecondaryHex)
                        )
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain)
            }

            // Real source app icon on leading column for EVERY entry (FR-02.5)
            sourceAppIconView

            // Inline image thumbnail strip for image clips
            if isImage {
                inlineThumbnailView
            }

            // Primary title / snippet + source metadata subline
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 5) {
                    contentTitleView
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if isImage {
                        if didMatchOCR {
                            ocrBadge(text: "OCR 命中", highlighted: true)
                        } else if !(record.ocrText?.isEmpty ?? true) {
                            ocrBadge(text: "OCR", highlighted: false)
                        }
                    }
                }

                HStack(spacing: 5) {
                    Text(record.sourceAppName.isEmpty ? "系统" : record.sourceAppName)
                        .font(.system(size: 10.4, weight: .medium))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    if !record.metaSummary.isEmpty {
                        Text("· \(record.metaSummary)")
                            .font(.system(size: 10.2, design: .monospaced))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.85))
                            .lineLimit(1)
                    }
                    Text("· \(SuperClipboardViewModel.formatRelativeTime(record.lastCopiedAt))")
                        .font(.system(size: 10.2))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.75))
                        .lineLimit(1)
                    if record.copyCount > 1 {
                        Text("×\(record.copyCount)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                    }
                }
            }

            Spacer(minLength: 4)

            // Trailing instant green copied feedback OR hover pin / shortcut hint
            if isCopiedFlash {
                HStack(spacing: 3) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                    Text("已复制")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(Color(hex: palette.statusSuccessHex))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color(hex: palette.statusSuccessHex).opacity(0.12))
                .clipShape(Capsule())
            } else {
                HStack(spacing: 4) {
                    if isHovered || record.isPinned {
                        Button(action: onTogglePin) {
                            Image(systemName: record.isPinned ? "pin.fill" : "pin")
                                .font(.system(size: 10.5))
                                .foregroundStyle(
                                    record.isPinned
                                        ? Color(hex: palette.accentPrimaryHex)
                                        : Color(hex: palette.textSecondaryHex).opacity(0.75)
                                )
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.plain)
                        .darkTooltip(record.isPinned ? "取消置顶收藏" : "置顶收藏（免受自动清理）", edge: .top)
                    }

                    if let shortcutLabel {
                        Text(shortcutLabel)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.8))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color(hex: palette.bgCanvasHex))
                            .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    }
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(rowBackgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(
                    isSelected ? Color(hex: palette.accentPrimaryHex).opacity(0.55) : Color.black.opacity(isHovered ? 0.08 : 0.04),
                    lineWidth: isSelected ? 1.2 : 0.8
                )
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture(count: 2) {
            onDoubleClick()
        }
        .simultaneousGesture(
            TapGesture(count: 1).onEnded {
                let cmdHeld = NSEvent.modifierFlags.contains(.command)
                onSingleClick(cmdHeld)
            }
        )
        .contextMenu {
            Button("复制到剪贴板") { onSingleClick(false) }
            Button("复制纯文本") { onCopyPlainText() }
            Button("直接粘贴至前一个应用 (↵)") { onPaste() }
            Divider()
            Button(record.isPinned ? "取消置顶收藏" : "置顶收藏") { onTogglePin() }
            if isImage {
                Button("贴图置顶到桌面 (Pin)") { onPinImage() }
            }
            Button("送入双栏 OCR / 翻译") { onOCRorTranslate() }
            Button("送入双栏 AI 问答") { onSendToAI() }
            Divider()
            Button("删除此条记录", role: .destructive) { onDelete() }
        }
    }

    private var rowBackgroundColor: Color {
        if isSelected {
            return Color(hex: palette.accentSoftHex).opacity(0.75)
        }
        return isHovered ? Color(hex: palette.bgWindowHex) : Color(hex: palette.bgWindowHex).opacity(0.72)
    }

    private var sourceAppIconView: some View {
        Group {
            if let sourceAppIcon {
                Image(nsImage: sourceAppIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 20, height: 20)
                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            } else {
                Image(systemName: fallbackTypeSymbol)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .frame(width: 20, height: 20)
                    .background(Color(hex: palette.bgCanvasHex))
                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            }
        }
    }

    private var inlineThumbnailView: some View {
        Group {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 44, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(Color.black.opacity(0.10), lineWidth: 0.7)
                    )
            } else {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(hex: palette.bgCanvasHex))
                    .frame(width: 44, height: 28)
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.6))
                    )
            }
        }
    }

    private var contentTitleView: some View {
        let rawLine: String = {
            if isImage {
                if let ocr = record.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !ocr.isEmpty {
                    return ocr.replacingOccurrences(of: "\n", with: " ")
                }
                return "图片截图 · \(record.metaSummary)"
            }
            let raw = (record.textContent ?? record.ocrText ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
            return raw.isEmpty ? "（空内容）" : raw
        }()

        let font: Font = record.contentType == ClipboardContentType.code.rawValue
            ? .system(size: 11.8, weight: .medium, design: .monospaced)
            : .system(size: 12.2, weight: .medium)

        return Text(SuperClipboardViewModel.highlightedAttributedString(rawLine, query: searchQuery, palette: palette))
            .font(font)
            .foregroundStyle(Color(hex: palette.textPrimaryHex))
    }

    private func ocrBadge(text: String, highlighted: Bool) -> some View {
        Text(text)
            .font(.system(size: 9.2, weight: .semibold))
            .foregroundStyle(highlighted ? .white : Color(hex: palette.accentPrimaryHex))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(highlighted ? Color(hex: palette.accentPrimaryHex) : Color(hex: palette.accentSoftHex))
            .clipShape(Capsule())
    }

    private var fallbackTypeSymbol: String {
        switch record.contentType {
        case ClipboardContentType.image.rawValue: "photo"
        case ClipboardContentType.code.rawValue: "chevron.left.forwardslash.chevron.right"
        case ClipboardContentType.link.rawValue: "link"
        case ClipboardContentType.file.rawValue: "doc"
        default: "doc.plaintext"
        }
    }
}
