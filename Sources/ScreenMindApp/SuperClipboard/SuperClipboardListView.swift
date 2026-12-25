import AppKit
import ClipboardEngine
import ScreenMindCore
import ScreenMindStorage
import SwiftUI

/// Fixed `480pt` left pane of the Super Clipboard window (`FR-01.3` & `FR-02.5`–`FR-02.6`):
/// Pure full-width FTS5 search bar, 5-icon filter strip + batch clear controls,
/// pinned / regular history list, and multi-select footer.
struct SuperClipboardListView: View {
    @ObservedObject var viewModel: SuperClipboardViewModel
    @ObservedObject var settingsStore: SettingsStore

    @State private var showClearAllPopover = false
    @State private var showSortOrderPopover = false
    @FocusState private var isSearchFocused: Bool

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
        VStack(spacing: 0) {
            compactHeader
            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)
            historyList
            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)
            footerBar
        }
        .frame(minWidth: SuperClipboardLayoutMath.collapsedWidth, maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.isGlass ? Color.clear : Color(hex: palette.bgPaneAltHex))
    }

    // MARK: - Two-Row Compact Header

    private var compactHeader: some View {
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textSecondaryColor)

                ZStack(alignment: .leading) {
                    if viewModel.searchQuery.isEmpty {
                        Text(t("搜索剪贴板历史或图内 OCR 文字…", "Search clipboard history or image OCR…"))
                            .font(.system(size: 12.6))
                            .foregroundStyle(palette.textTertiaryColor)
                            .allowsHitTesting(false)
                    }
                    TextField("", text: $viewModel.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.6))
                        .focused($isSearchFocused)
                }

                if !viewModel.searchQuery.isEmpty {
                    Button {
                        viewModel.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.textSecondaryColor.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .darkTooltip(t("清空搜索词 (Esc)", "Clear Search (Esc)"), edge: .bottom)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(palette.isGlass ? palette.controlFillColor : palette.cardSurfaceColor)
            .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .stroke(palette.cardBorderColor, lineWidth: 1)
            )

            HStack(spacing: 4) {
                filterIconButton(.all, symbol: "tray.full", tooltip: t("全部历史", "All History"))
                filterIconButton(.image, symbol: "photo", tooltip: t("图片与截图", "Images & Screenshots"))
                filterIconButton(.text, symbol: "doc.plaintext", tooltip: t("纯文本", "Plain Text"))
                filterIconButton(.codeAndLink, symbol: "chevron.left.forwardslash.chevron.right", tooltip: t("代码与链接", "Code & Links"))
                filterIconButton(.pinned, symbol: "pin", tooltip: t("已置顶收藏", "Pinned"))

                Rectangle()
                    .fill(palette.subtleBorderColor)
                    .frame(width: 1, height: 15)
                    .padding(.horizontal, 2)

                sortOrderButton

                Spacer()

                let hasMultiSelected = !viewModel.multiSelectedIDs.isEmpty
                Button {
                    viewModel.handleMultiSelectClearButton()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.square")
                            .font(.system(size: 11, weight: .medium))
                        Text(hasMultiSelected ? t("多选清空 (\(viewModel.multiSelectedIDs.count))", "Delete (\(viewModel.multiSelectedIDs.count))") : t("多选清空", "Select"))
                            .font(.system(size: 11.2, weight: .medium))
                    }
                    .foregroundStyle(
                        hasMultiSelected
                            ? palette.accentForegroundColor
                            : (viewModel.isMultiSelectMode
                                ? palette.accentInkColor
                                : palette.textPrimaryColor)
                    )
                    .padding(.horizontal, 7.5)
                    .frame(height: 25)
                    .background(
                        hasMultiSelected
                            ? palette.accentPrimaryColor
                            : (viewModel.isMultiSelectMode
                                ? palette.accentSoftColor
                                : palette.cardSurfaceColor)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(
                                hasMultiSelected
                                    ? Color.clear
                                    : (viewModel.isMultiSelectMode
                                        ? palette.accentPrimaryColor.opacity(0.45)
                                        : palette.strongBorderColor),
                                lineWidth: 0.9
                            )
                    )
                }
                .buttonStyle(.plain)
                .disabled(viewModel.items.isEmpty)
                .opacity(viewModel.items.isEmpty ? 0.42 : 1.0)
                .darkTooltip(
                    hasMultiSelected
                        ? t("删除已选 \(viewModel.multiSelectedIDs.count) 项", "Delete \(viewModel.multiSelectedIDs.count) items")
                        : (viewModel.isMultiSelectMode
                            ? t("退出多选", "Exit Multi-Select")
                            : t("多选清理", "Batch Delete")),
                    edge: .bottom
                )

                Button {
                    showClearAllPopover.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "trash")
                            .font(.system(size: 11, weight: .medium))
                        Text(t("一键清空", "Clear"))
                            .font(.system(size: 11.2, weight: .medium))
                    }
                    .foregroundStyle(palette.statusDangerColor)
                    .padding(.horizontal, 7.5)
                    .frame(height: 25)
                    .background(palette.cardSurfaceColor)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(palette.statusDangerColor.opacity(0.42), lineWidth: 0.9)
                    )
                }
                .buttonStyle(.plain)
                .disabled(viewModel.items.isEmpty)
                .opacity(viewModel.items.isEmpty ? 0.42 : 1.0)
                .darkTooltip(t("清空历史", "Clear History"), edge: .bottom, alignment: .trailing)
                .compactPopover(isPresented: $showClearAllPopover, palette: palette, edge: .bottom) {
                    clearAllConfirmationPopover
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(palette.isGlass ? Color.clear : Color(hex: palette.bgPaneAltHex))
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
                .foregroundStyle(active ? palette.accentForegroundColor : palette.textPrimaryColor.opacity(0.84))
                .frame(width: 28, height: 24)
                .background(active ? palette.accentPrimaryColor : palette.cardSurfaceColor)
                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .stroke(active ? Color.clear : palette.cardBorderColor, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .darkTooltip(tooltip, edge: .bottom)
    }

    private var sortOrderButton: some View {
        let isLive = viewModel.sortOrder == .recentUsed
        return Button {
            showSortOrderPopover.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isLive ? "clock.arrow.circlepath" : "clock")
                    .font(.system(size: 11, weight: .medium))
                Text(viewModel.sortOrder.shortLabel(for: lang))
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .opacity(0.7)
            }
            .foregroundStyle(isLive ? palette.accentInkColor : palette.textPrimaryColor.opacity(0.86))
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(isLive ? palette.accentSoftColor : palette.cardSurfaceColor)
            .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .stroke(
                        isLive ? palette.accentPrimaryColor.opacity(0.45) : palette.cardBorderColor,
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .darkTooltip(t("切换时间排序方式", "Switch time sort order"), edge: .bottom)
        .compactPopover(isPresented: $showSortOrderPopover, palette: palette, edge: .bottom) {
            sortOrderPopover
        }
    }

    private var sortOrderPopover: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t("时间排序", "Sort by Time"))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.textSecondaryColor)
                .padding(.horizontal, 4)

            ForEach(ClipboardSortOrder.allCases, id: \.self) { order in
                let active = viewModel.sortOrder == order
                Button {
                    viewModel.sortOrder = order
                    showSortOrderPopover = false
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: order == .recentUsed ? "clock.arrow.circlepath" : "clock")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(active ? palette.accentInkColor : palette.textSecondaryColor)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(order.localizedTitle(for: lang))
                                .font(.system(size: 12, weight: active ? .semibold : .medium))
                                .foregroundStyle(palette.textPrimaryColor)
                            Text(order.localizedSubtitle(for: lang))
                                .font(.system(size: 10.2))
                                .foregroundStyle(palette.textSecondaryColor)
                        }
                        Spacer(minLength: 6)
                        if active {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(palette.accentInkColor)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(active ? palette.accentSoftColor : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .frame(width: 242)
        .themedPopoverChrome(palette: palette)
    }

    private var clearAllConfirmationPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t("选择清空范围", "Choose Clear Scope"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.textPrimaryColor)
            Text(t("置顶收藏记录默认免受普通清理影响，同步清理磁盘截图缓存。", "Pinned items are protected by default. Cached screenshot files are pruned too."))
                .font(.system(size: 10.8))
                .foregroundStyle(palette.textSecondaryColor)

            SettingsCardDivider(palette: palette)

            Button {
                showClearAllPopover = false
                viewModel.clearHistory(includePinned: false)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "pin.slash")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textPrimaryColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t("清空全部非置顶记录（保留收藏）", "Clear Unpinned Items (Keep Pinned)"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textPrimaryColor)
                        Text(t("推荐 · 保留你固定置顶的常用片段", "Recommended · Keeps your pinned favorites"))
                            .font(.system(size: 10.2))
                            .foregroundStyle(palette.textSecondaryColor)
                    }
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(palette.controlFillColor)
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
                        .foregroundStyle(palette.statusDangerColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t("彻底清空全部历史（含置顶）", "Erase All History (Including Pinned)"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.statusDangerColor)
                        Text(t("不可撤销 · 删除全部历史记录与缓存图", "Cannot be undone · Removes all items & caches"))
                            .font(.system(size: 10.2))
                            .foregroundStyle(palette.textSecondaryColor)
                    }
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(palette.statusDangerColor.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(width: 268)
        .themedPopoverChrome(palette: palette)
    }

    // MARK: - History List (Pinned Section + 1px Divider + Regular History)

    private var historyList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if viewModel.items.isEmpty && !viewModel.isLoading {
                        emptyStateView
                    } else {
                        let sorted = viewModel.orderedItems
                        ForEach(Array(sorted.enumerated()), id: \.element.id) { idx, item in
                            rowView(for: item, shortcutLabel: idx < 9 ? "⌥\(idx + 1)" : nil)
                                .id(item.id)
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

    private func rowView(for item: ClipboardRecord, shortcutLabel: String?) -> some View {
        SuperClipboardRowView(
            record: item,
            isSelected: viewModel.selectedID == item.id,
            isChecked: viewModel.multiSelectedIDs.contains(item.id),
            hasAnyMultiSelection: viewModel.isMultiSelectMode || !viewModel.multiSelectedIDs.isEmpty,
            isCopiedFlash: viewModel.copiedFlashItemID == item.id,
            isPastedFlash: viewModel.copiedFlashWasPasted,
            sortOrder: viewModel.sortOrder,
            shortcutLabel: shortcutLabel,
            searchQuery: viewModel.searchQuery,
            didMatchOCR: viewModel.didSearchMatchOCR(for: item),
            sourceAppIcon: viewModel.sourceAppIcon(for: item),
            thumbnail: viewModel.thumbnailImage(for: item),
            palette: palette,
            language: settingsStore.settings.language,
            onSingleClick: { cmdHeld in
                viewModel.handleRowSingleClick(item, commandHeld: cmdHeld)
            },
            onDoubleClick: {
                viewModel.handleRowDoubleClick(item)
            },
            onCopy: {
                viewModel.selectItem(item)
                viewModel.copyItem(item, plainTextOnly: false)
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
            defaultExportMode: settingsStore.settings.exportSaveMode,
            onExport: { format, mode in
                viewModel.exportRecord(item, format: format, overrideMode: mode)
            },
            onDelete: {
                viewModel.deleteItems([item.id])
            }
        )
    }

    private func sectionTitle(_ title: String, count: Int) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(palette.textSecondaryColor)
            Text("\(count)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(palette.textTertiaryColor)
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
                .foregroundStyle(palette.textSecondaryColor.opacity(0.5))
            Text(
                viewModel.searchQuery.isEmpty
                    ? t("暂无剪贴板历史记录", "No Clipboard History Yet")
                    : t("未找到包含「\(viewModel.searchQuery)」的记录", "No matches for \"\(viewModel.searchQuery)\"")
            )
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimaryColor)
            Text(
                viewModel.searchQuery.isEmpty
                    ? t("在任意软件中按 ⌘C 复制文字、代码、链接或截图后将自动收录，密码管理器已受隐私保护。", "Copy text, code, links, or images with ⌘C in any app to record automatically. Password managers are protected.")
                    : t("可切换上方类型筛选，或等待新复制的截图完成后台离线 OCR 索引。", "Try switching filter tabs above or wait for background offline OCR indexing.")
            )
            .font(.system(size: 11.2))
            .foregroundStyle(palette.textSecondaryColor)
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
                                ? palette.accentInkColor
                                : palette.textSecondaryColor
                        )
                    Text(viewModel.allVisibleSelected ? t("取消全选", "Deselect") : t("全选", "Select All"))
                        .font(.system(size: 11.2, weight: .medium))
                        .foregroundStyle(palette.textPrimaryColor)
                }
            }
            .buttonStyle(.plain)
            .disabled(viewModel.items.isEmpty)
            .opacity(viewModel.items.isEmpty ? 0.42 : 1.0)
            .darkTooltip(t("全选或取消全选当前列表条目", "Select or deselect all visible items"), edge: .top)

            Text(
                viewModel.multiSelectedIDs.isEmpty
                    ? t("共 \(viewModel.items.count) 条", "\(viewModel.items.count) items")
                    : t("已勾选 \(viewModel.multiSelectedIDs.count) / \(viewModel.items.count) 条", "\(viewModel.multiSelectedIDs.count) / \(viewModel.items.count) selected")
            )
            .font(.system(size: 10.8, design: .monospaced))
            .foregroundStyle(palette.textSecondaryColor)

            Spacer()

            if !viewModel.multiSelectedIDs.isEmpty {
                Button {
                    viewModel.sendSelectionToAI()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(t("多选送入 AI (\(viewModel.multiSelectedIDs.count))", "Ask AI (\(viewModel.multiSelectedIDs.count))"))
                            .font(.system(size: 11.2, weight: .semibold))
                    }
                    .foregroundStyle(palette.accentForegroundColor)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(palette.accentPrimaryColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                }
                .buttonStyle(.plain)
                .darkTooltip(
                    t(
                        "将勾选的 \(viewModel.multiSelectedIDs.count) 条记录合并为结构化上下文送入双栏 AI 问答",
                        "Send \(viewModel.multiSelectedIDs.count) selected items as structured context to Split AI"
                    ),
                    edge: .top,
                    alignment: .trailing
                )
            } else {
                Text(
                    settingsStore.settings.clipboardSingleClickCopies
                        ? (viewModel.isDetailExpanded
                            ? t("单击直贴 · ⌘I 收起", "Click Paste · ⌘I Collapse")
                            : t("单击直贴 · 双击详情 · ⌘I 展开", "Click Paste · Double-Click Preview · ⌘I"))
                        : (viewModel.isDetailExpanded
                            ? t("单击选中 · 双击粘贴 · ⌘I 收起", "Click Select · Double-Click Paste · ⌘I")
                            : t("单击选中 · 双击详情 · ⌘I 展开", "Click Select · Double-Click Preview · ⌘I"))
                )
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.textSecondaryColor.opacity(0.85))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(palette.isGlass ? palette.paneAltTintColor : Color(hex: palette.bgWindowHex))
    }
}
