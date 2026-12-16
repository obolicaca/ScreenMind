import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI

/// Reusable, searchable, keyboard-navigable AI model selector popover shared across
/// `RightAIChatPaneView` and `SettingsModelsPaneView`.
struct ModelSelectorPopoverView: View {
    let models: [AIModelInfo]
    let activeModelID: String
    let activeProviderKind: AIProviderKind?
    let isFetchingModels: Bool
    let palette: ThemePalette
    let language: AppLanguage
    let allowCustomModelApply: Bool
    let onSelectModel: (String) -> Void
    let onSwitchProvider: ((AIProviderKind) -> Void)?
    let onRefreshModels: (() -> Void)?
    let onOpenModelSettings: (() -> Void)?
    let onDismiss: () -> Void

    @State private var searchQuery: String = ""
    @State private var highlightedModelID: String?
    @State private var hoveredModelID: String?
    @FocusState private var isSearchFocused: Bool

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !trimmedQuery.isEmpty
    }

    private var totalModelCount: Int {
        AIModelSearchFilter.normalizedModels(models, activeModelID: activeModelID).count
    }

    private var filteredResults: [AIModelSearchResult] {
        AIModelSearchFilter.filter(
            models: models,
            query: searchQuery,
            activeModelID: activeModelID
        )
    }

    private var groupedSections: [AIModelSearchSection] {
        AIModelSearchFilter.groupedSections(from: filteredResults)
    }

    var body: some View {
        VStack(spacing: 0) {
            searchHeader
            if activeProviderKind != nil || onRefreshModels != nil {
                providerAndActionBar
            }

            Rectangle()
                .fill(palette.subtleBorderColor)
                .frame(height: 1)

            modelListArea

            Rectangle()
                .fill(palette.subtleBorderColor)
                .frame(height: 1)

            footerBar
        }
        .frame(width: 356)
        .background(palette.isGlass ? palette.windowTintColor : Color(hex: palette.bgWindowHex))
        .preferredColorScheme(palette.isDarkSurface ? .dark : .light)
        .themedWindowSlimScrollbars(palette: palette, trigger: filteredResults.count)
        .onAppear {
            highlightedModelID = activeModelID.isEmpty ? filteredResults.first?.id : activeModelID
            DispatchQueue.main.async {
                isSearchFocused = true
            }
        }
        .onChange(of: searchQuery) { _, _ in
            if isSearching {
                highlightedModelID = filteredResults.first?.id
            } else {
                highlightedModelID = activeModelID.isEmpty ? filteredResults.first?.id : activeModelID
            }
        }
        .onKeyPress(.downArrow) {
            guard !isIMEComposing() else { return .ignored }
            highlightedModelID = AIModelSearchFilter.stepHighlightedID(
                current: highlightedModelID,
                results: filteredResults,
                delta: 1
            )
            return .handled
        }
        .onKeyPress(.upArrow) {
            guard !isIMEComposing() else { return .ignored }
            highlightedModelID = AIModelSearchFilter.stepHighlightedID(
                current: highlightedModelID,
                results: filteredResults,
                delta: -1
            )
            return .handled
        }
        .onKeyPress(.escape) {
            guard !isIMEComposing() else { return .ignored }
            if !searchQuery.isEmpty {
                searchQuery = ""
            } else {
                onDismiss()
            }
            return .handled
        }
    }

    // MARK: - Top Search Field

    private var searchHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12.2, weight: .medium))
                .foregroundStyle(
                    isSearchFocused
                        ? Color(hex: palette.accentPrimaryHex)
                        : Color(hex: palette.textSecondaryHex)
                )

            TextField(
                L10n.text("搜索模型（如 qwen、gpt、claude）…", "Search models (e.g. qwen, gpt, claude)…", language: language),
                text: $searchQuery
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(Color(hex: palette.textPrimaryHex))
            .focused($isSearchFocused)
            .onSubmit {
                confirmHighlightedOrCustomSelection()
            }

            if isSearching {
                Text("\(filteredResults.count)/\(totalModelCount)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(palette.controlFillColor)
                    .clipShape(Capsule())

                Button {
                    searchQuery = ""
                    isSearchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textSecondaryColor.opacity(0.75))
                }
                .buttonStyle(.plain)
            } else if totalModelCount > 0 {
                Text("\(totalModelCount)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textSecondaryColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(palette.controlFillColor)
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(palette.controlFillColor)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(
                    isSearchFocused
                        ? palette.accentPrimaryColor.opacity(0.65)
                        : palette.cardBorderColor,
                    lineWidth: isSearchFocused ? 1.2 : 1
                )
        )
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, activeProviderKind != nil || onRefreshModels != nil ? 8 : 10)
    }

    // MARK: - Provider & Refresh Strip

    private var providerAndActionBar: some View {
        HStack(spacing: 8) {
            if let activeProviderKind, let onSwitchProvider {
                Menu {
                    ForEach(AIProviderKind.allCases) { kind in
                        Button {
                            searchQuery = ""
                            onSwitchProvider(kind)
                        } label: {
                            HStack {
                                Text(kind.displayName)
                                if kind == activeProviderKind {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "cpu")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                        Text(activeProviderKind.displayName)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(palette.cardSurfaceColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .stroke(palette.cardBorderColor, lineWidth: 1)
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .darkTooltip(L10n.text("切换模型提供商", "Switch AI Provider", language: language), edge: .bottom)
            } else if let activeProviderKind {
                HStack(spacing: 5) {
                    Image(systemName: "cpu")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                    Text(activeProviderKind.displayName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if let onRefreshModels {
                Button {
                    onRefreshModels()
                } label: {
                    Group {
                        if isFetchingModels {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.68)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        }
                    }
                    .frame(width: 24, height: 24)
                    .background(palette.cardSurfaceColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .stroke(palette.cardBorderColor, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isFetchingModels)
                .darkTooltip(L10n.text("刷新模型列表 (/v1/models)", "Refresh Model List (/v1/models)", language: language), edge: .bottom)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 9)
    }

    // MARK: - Scrollable Model Catalog

    private var modelListArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if filteredResults.isEmpty {
                    emptyStateView
                } else if isSearching {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(filteredResults) { result in
                            modelRow(result, showGroupBadge: true)
                                .id(result.id)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                } else {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(groupedSections) { section in
                            VStack(alignment: .leading, spacing: 2) {
                                if let groupName = section.groupName {
                                    sectionHeader(name: groupName, count: section.items.count)
                                }
                                ForEach(section.items) { result in
                                    modelRow(result, showGroupBadge: false)
                                        .id(result.id)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                }
            }
            .frame(minHeight: 170, maxHeight: 316)
            .onAppear {
                if !activeModelID.isEmpty {
                    DispatchQueue.main.async {
                        proxy.scrollTo(activeModelID, anchor: .center)
                    }
                }
            }
            .onChange(of: highlightedModelID) { _, newID in
                if let newID {
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(newID, anchor: .center)
                    }
                }
            }
        }
    }

    private func sectionHeader(name: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(name)
                .font(.system(size: 10.2, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color(hex: palette.textSecondaryHex))
            Spacer()
            Text("\(count)")
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.72))
        }
        .padding(.horizontal, 9)
        .padding(.top, 2)
        .padding(.bottom, 2)
    }

    private func modelRow(_ result: AIModelSearchResult, showGroupBadge: Bool) -> some View {
        let isSelected = result.id == activeModelID
        let isHighlighted = result.id == highlightedModelID
        let isHovered = result.id == hoveredModelID

        return Button {
            selectAndClose(result.id)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(highlightedShortName(result, isSelected: isSelected))
                        .font(.system(size: 12.2, weight: isSelected ? .semibold : .regular))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 6)

                if showGroupBadge, let groupName = result.groupName {
                    Text(groupName)
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.textSecondaryColor)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2)
                        .background(palette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                }

                capabilityIndicators(result.model.capabilities)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.accentPrimaryColor)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .background(
                rowBackground(
                    isSelected: isSelected,
                    isHighlighted: isHighlighted,
                    isHovered: isHovered
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        isSelected
                            ? palette.accentPrimaryColor.opacity(0.35)
                            : (isHighlighted ? palette.cardBorderColor : Color.clear),
                        lineWidth: 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredModelID = result.id
                highlightedModelID = result.id
            } else if hoveredModelID == result.id {
                hoveredModelID = nil
            }
        }
    }

    @ViewBuilder
    private func capabilityIndicators(_ capabilities: AIModelCapabilities) -> some View {
        if capabilities.supportsVision || capabilities.supportsReasoning {
            HStack(spacing: 4) {
                if capabilities.supportsVision {
                    Image(systemName: "eye")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.72))
                }
                if capabilities.supportsReasoning {
                    Image(systemName: "sparkles")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.72))
                }
            }
        }
    }

    private func rowBackground(isSelected: Bool, isHighlighted: Bool, isHovered: Bool) -> Color {
        if isSelected {
            return palette.accentSoftColor
        }
        if isHovered || isHighlighted {
            return palette.cardHoverColor
        }
        return Color.clear
    }

    private func highlightedShortName(_ result: AIModelSearchResult, isSelected: Bool) -> AttributedString {
        var attributed = AttributedString(result.shortName)
        attributed.foregroundColor = isSelected
            ? Color(hex: palette.accentPrimaryHex)
            : Color(hex: palette.textPrimaryHex)

        guard !result.matchedShortRanges.isEmpty else {
            return attributed
        }

        for range in result.matchedShortRanges {
            if let attrRange = Range(range, in: attributed) {
                attributed[attrRange].foregroundColor = Color(hex: palette.accentPrimaryHex)
                attributed[attrRange].font = .system(size: 12.2, weight: .bold)
            }
        }
        return attributed
    }

    // MARK: - Empty States

    private var emptyStateView: some View {
        VStack(spacing: 10) {
            Image(systemName: isSearching ? "magnifyingglass" : "cube.transparent")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.6))

            if isSearching {
                Text(L10n.text("未找到匹配「\(trimmedQuery)」的模型", "No models matching \"\(trimmedQuery)\"", language: language))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .multilineTextAlignment(.center)

                HStack(spacing: 8) {
                    if allowCustomModelApply {
                        Button {
                            selectAndClose(trimmedQuery)
                        } label: {
                            Text(L10n.text("直接使用「\(trimmedQuery)」", "Use \"\(trimmedQuery)\"", language: language))
                                .font(.system(size: 11.2, weight: .medium))
                                .foregroundStyle(palette.accentForegroundColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(palette.accentPrimaryColor)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        searchQuery = ""
                        isSearchFocused = true
                    } label: {
                        Text(L10n.text("清空搜索", "Clear Search", language: language))
                            .font(.system(size: 11.2, weight: .medium))
                            .foregroundStyle(palette.textPrimaryColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text(L10n.text("尚未获取到可用模型列表", "No models fetched yet", language: language))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textSecondaryColor)

                HStack(spacing: 8) {
                    if let onRefreshModels {
                        Button {
                            onRefreshModels()
                        } label: {
                            Text(L10n.text("刷新模型列表", "Refresh Models", language: language))
                                .font(.system(size: 11.2, weight: .medium))
                                .foregroundStyle(palette.accentForegroundColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(palette.accentPrimaryColor)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isFetchingModels)
                    }

                    if let onOpenModelSettings {
                        Button {
                            onDismiss()
                            onOpenModelSettings()
                        } label: {
                            Text(L10n.text("模型设置…", "Model Settings…", language: language))
                                .font(.system(size: 11.2, weight: .medium))
                                .foregroundStyle(palette.textPrimaryColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(palette.controlFillColor)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 16)
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 8) {
            Text(L10n.text("↑↓ 切换 · ↵ 选用 · Esc 关闭", "↑↓ Move · ↵ Select · Esc Close", language: language))
                .font(.system(size: 10.2))
                .foregroundStyle(palette.textSecondaryColor.opacity(0.85))

            Spacer()

            if let onOpenModelSettings {
                Button {
                    onDismiss()
                    onOpenModelSettings()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 9.8, weight: .medium))
                        Text(L10n.text("模型设置", "Settings", language: language))
                            .font(.system(size: 10.8, weight: .medium))
                    }
                    .foregroundStyle(palette.accentPrimaryColor)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(palette.paneAltTintColor)
    }

    // MARK: - Actions

    private func confirmHighlightedOrCustomSelection() {
        if let highlightedModelID, filteredResults.contains(where: { $0.id == highlightedModelID }) {
            selectAndClose(highlightedModelID)
        } else if let first = filteredResults.first {
            selectAndClose(first.id)
        } else if allowCustomModelApply, !trimmedQuery.isEmpty {
            selectAndClose(trimmedQuery)
        }
    }

    private func selectAndClose(_ modelID: String) {
        onSelectModel(modelID)
        onDismiss()
    }

    private func isIMEComposing() -> Bool {
        if let textView = NSApp.keyWindow?.firstResponder as? NSTextView {
            return textView.hasMarkedText()
        }
        return false
    }
}
