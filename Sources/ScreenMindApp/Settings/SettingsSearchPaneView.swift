import AIEngine
import OCREngine
import ScreenMindCore
import SwiftUI
import UniformTypeIdentifiers

/// Upgraded Search & Web Retrieval settings pane:
/// - Zero-API-key built-in multi-engine search as default backend (plus Tavily / Perplexity / Brave / SearXNG / MCP)
/// - Unified reorderable search engine list (built-in + custom engines together) with drag-and-drop,
///   Preferred / Custom badges, inline detail & extract-script editor, one-click live test, `…` menu, and inline `+ Add Engine`
/// - Collapsible Chinese vertical intent-routed engines (360 / WeChat / Zhihu / Toutiao)
struct SettingsSearchPaneView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var searchKeyInput = ""
    @State private var hasStoredSearchKey = false
    @State private var hasLoadedSearchKey = false
    @State private var searchKeyStatus: String?
    @State private var isSearchKeyError = false

    @State private var expandedEngineID: String?
    @State private var activeMenuEngineID: String?
    @State private var draggingEngineID: String?
    @State private var showAddEngineForm = false
    @State private var showVerticalEngines = false

    // Inline Add Engine form state
    @State private var draftName = ""
    @State private var draftURLTemplate = ""
    @State private var draftWhenHint = ""
    @State private var draftExtractScript = ""
    @State private var showDraftScriptEditor = false
    @State private var draftValidationHint: String?

    // Per-engine live test status
    @State private var testingEngineIDs: Set<String> = []
    @State private var testResultByEngineID: [String: (ok: Bool, text: String)] = [:]

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var lang: AppLanguage {
        settingsStore.settings.language
    }

    private func t(_ zh: String, _ en: String) -> String {
        L10n.text(zh, en, language: lang)
    }

    private var activeBackend: WebSearchBackend {
        WebSearchBackend.from(settingValue: settingsStore.settings.defaultAISearchBackend)
    }

    private var normalizedBackendBinding: Binding<WebSearchBackend> {
        Binding(
            get: { WebSearchBackend.from(settingValue: settingsStore.settings.defaultAISearchBackend) },
            set: { newBackend in
                settingsStore.settings.defaultAISearchBackend = newBackend.rawValue
                loadSearchKey()
            }
        )
    }

    private var firstEnabledEngineID: String? {
        settingsStore.settings.webSearchEngines.first(where: \.isEnabled)?.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneHeader(
                icon: "magnifyingglass",
                title: t("搜索与联网", "Search & Web"),
                subtitle: t(
                    "内置免密钥多引擎联网搜索与划词搜索。",
                    "Built-in zero-key multi-engine web search and selection search."
                ),
                palette: palette
            )

            // 1. Core AI Web Search Settings Card
            SettingsGroupedCard(palette: palette) {
                HStack(spacing: 12) {
                    Text(t("AI 联网检索后端", "AI Web Search Backend"))
                        .font(.system(size: 12.8))
                        .foregroundStyle(palette.textPrimaryColor)
                    Spacer(minLength: 8)
                    Picker("", selection: normalizedBackendBinding) {
                        ForEach(WebSearchBackend.allCases) { backend in
                            Text(backend.localizedDisplayName(for: lang)).tag(backend)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.vertical, 6)

                if activeBackend == .searxng {
                    SettingsCardDivider(palette: palette)
                    HStack(spacing: 12) {
                        Text(t("SearXNG 实例地址", "SearXNG Instance URL"))
                            .font(.system(size: 12.8))
                            .foregroundStyle(palette.textPrimaryColor)
                        Spacer(minLength: 8)
                        TextField("http://127.0.0.1:8080", text: $settingsStore.settings.searxngBaseURL)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(palette.textPrimaryColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(palette.cardBorderColor, lineWidth: 1)
                            )
                            .frame(width: 224)
                    }
                    .padding(.vertical, 6)
                }

                if activeBackend.requiresAPIKey {
                    SettingsCardDivider(palette: palette)
                    apiKeyRow
                }

                SettingsCardDivider(palette: palette)
                SettingsToggleRow(
                    title: t("默认开启 AI 联网", "Enable Web Search by Default"),
                    subtitle: t("新会话默认启用实时网页检索", "Auto-enable live web search in new AI chats"),
                    palette: palette,
                    isOn: $settingsStore.settings.aiWebSearchEnabledByDefault
                )

                SettingsCardDivider(palette: palette)
                SettingsToggleRow(
                    title: t("附带来源引用角标", "Include Source Citations"),
                    subtitle: t("在回答中标注 [1][2] 原始链接", "Append [1][2] source links to answers"),
                    palette: palette,
                    isOn: $settingsStore.settings.includeSearchCitations
                )

                SettingsCardDivider(palette: palette)
                SettingsToggleRow(
                    title: t("中文垂直意图路由", "Chinese Vertical Intent Routing"),
                    subtitle: t("中文查询自动切 cn.bing，含知乎/微信/头条时优先对应引擎", "Auto-use cn.bing & promote Zhihu/WeChat/Toutiao for Chinese queries"),
                    palette: palette,
                    isOn: $settingsStore.settings.enableChineseVerticalSearchRouting
                )
            }

            // 2. Unified Reorderable Search Engines Section (Built-in + Custom)
            VStack(alignment: .leading, spacing: 4) {
                SettingsSectionLabel(
                    text: t("联网搜索引擎", "Search Engines"),
                    palette: palette
                )
                Text(t(
                    "设置搜索引擎的尝试顺序，第一个启用的引擎为首选。AI 可根据适用场景优先选择其他引擎；搜索被拦截、无结果或失败时自动按顺序回退。",
                    "Set fallback priority order. The first enabled engine is preferred; blocked, empty, or failed engines fall back automatically."
                ))
                .font(.system(size: 11.2))
                .foregroundStyle(palette.textSecondaryColor)
                .fixedSize(horizontal: false, vertical: true)
            }

            SettingsGroupedCard(palette: palette) {
                VStack(spacing: 0) {
                    ForEach(Array(settingsStore.settings.webSearchEngines.enumerated()), id: \.element.id) { index, engine in
                        engineRow(engine: engine, index: index)
                            .onDrag {
                                draggingEngineID = engine.id
                                return NSItemProvider(object: engine.id as NSString)
                            }
                            .onDrop(
                                of: [.text],
                                delegate: SearchEngineReorderDropDelegate(
                                    targetID: engine.id,
                                    draggingID: $draggingEngineID,
                                    engines: $settingsStore.settings.webSearchEngines
                                )
                            )

                        if index < settingsStore.settings.webSearchEngines.count - 1 {
                            SettingsCardDivider(palette: palette)
                        }
                    }
                }
            }

            // Inline "+ Add Engine" Button or Expanded Form
            if showAddEngineForm {
                addEngineInlineCard
            } else {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showAddEngineForm = true
                        draftValidationHint = nil
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(t("添加引擎", "Add Engine"))
                            .font(.system(size: 12.4, weight: .medium))
                    }
                    .foregroundStyle(palette.textPrimaryColor)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(palette.cardSurfaceColor)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(palette.cardBorderColor, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }

            // 3. Collapsible Chinese Vertical Extension Engines (4)
            SettingsGroupedCard(palette: palette) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showVerticalEngines.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: showVerticalEngines ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.textSecondaryColor)
                            .frame(width: 14)
                        Text(t("中文垂直扩展引擎（\(settingsStore.settings.verticalSearchEngines.count)）", "Chinese Vertical Engines (\(settingsStore.settings.verticalSearchEngines.count))"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.textPrimaryColor)
                        Spacer()
                        let enabledCount = settingsStore.settings.verticalSearchEngines.filter(\.isEnabled).count
                        Text(t("已启用 \(enabledCount) 个", "\(enabledCount) enabled"))
                            .font(.system(size: 11))
                            .foregroundStyle(palette.textSecondaryColor)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showVerticalEngines {
                    ForEach(Array(settingsStore.settings.verticalSearchEngines.enumerated()), id: \.element.id) { idx, engine in
                        SettingsCardDivider(palette: palette)
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(engine.name)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(palette.textPrimaryColor)
                                    if let test = testResultByEngineID[engine.id] {
                                        Text(test.text)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(test.ok ? palette.statusSuccessColor : palette.statusDangerColor)
                                    }
                                }
                                Text("\(engine.displayDomain)  ·  \(engine.whenHint)")
                                    .font(.system(size: 10.8))
                                    .foregroundStyle(palette.textSecondaryColor)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Button {
                                runSingleEngineTest(engine)
                            } label: {
                                if testingEngineIDs.contains(engine.id) {
                                    ProgressView().controlSize(.small).scaleEffect(0.65)
                                        .frame(width: 24, height: 22)
                                } else {
                                    Text(t("测试", "Test"))
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(palette.accentInkColor)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(palette.accentSoftColor)
                                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(testingEngineIDs.contains(engine.id))

                            Toggle("", isOn: Binding(
                                get: { settingsStore.settings.verticalSearchEngines[idx].isEnabled },
                                set: { settingsStore.settings.verticalSearchEngines[idx].isEnabled = $0 }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .tint(palette.accentPrimaryColor)
                            .controlSize(.small)
                        }
                        .padding(.vertical, 5)
                    }
                }
            }
        }
        .onAppear(perform: loadSearchKey)
    }

    // MARK: - Unified Engine Row

    private func engineRow(engine: WebSearchEngineItem, index: Int) -> some View {
        let isPreferred = engine.id == firstEnabledEngineID
        let isExpanded = expandedEngineID == engine.id
        let isMenuPresented = Binding<Bool>(
            get: { activeMenuEngineID == engine.id },
            set: { activeMenuEngineID = $0 ? engine.id : nil }
        )

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                // Drag grip + 1-based priority index
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(palette.textSecondaryColor.opacity(0.75))
                    .frame(width: 14)

                Text("\(index + 1)")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(palette.textSecondaryColor)
                    .frame(width: 16, alignment: .center)

                // Title + Badges + Domain / When hint
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        expandedEngineID = isExpanded ? nil : engine.id
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 6) {
                            Text(engine.name)
                                .font(.system(size: 12.8, weight: .semibold))
                                .foregroundStyle(palette.textPrimaryColor)
                                .lineLimit(1)

                            if isPreferred {
                                Text(t("首选", "Preferred"))
                                    .font(.system(size: 9.8, weight: .semibold))
                                    .foregroundStyle(palette.accentInkColor)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(palette.accentSoftColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                            }

                            if !engine.isBuiltIn {
                                Text(t("自定义", "Custom"))
                                    .font(.system(size: 9.8, weight: .medium))
                                    .foregroundStyle(palette.textSecondaryColor)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(palette.controlFillColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                            .stroke(palette.subtleBorderColor, lineWidth: 0.8)
                                    )
                            }

                            if testingEngineIDs.contains(engine.id) {
                                ProgressView().controlSize(.mini).scaleEffect(0.65)
                            } else if let test = testResultByEngineID[engine.id] {
                                Text(test.text)
                                    .font(.system(size: 10.2, weight: .medium))
                                    .foregroundStyle(test.ok ? palette.statusSuccessColor : palette.statusDangerColor)
                                    .lineLimit(1)
                            }
                        }

                        HStack(spacing: 4) {
                            Text(engine.displayDomain)
                                .font(.system(size: 10.8, design: .monospaced))
                                .foregroundStyle(palette.textSecondaryColor)
                            if !engine.whenHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text("·")
                                    .font(.system(size: 10.8))
                                    .foregroundStyle(palette.textSecondaryColor)
                                Text(engine.whenHint)
                                    .font(.system(size: 10.8))
                                    .foregroundStyle(palette.textSecondaryColor)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                // Expand chevron
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        expandedEngineID = isExpanded ? nil : engine.id
                    }
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.textSecondaryColor)
                        .frame(width: 20, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .darkTooltip(t("查看或编辑引擎配置", "Inspect or edit engine"), edge: .bottom)

                // Enable switch
                Toggle("", isOn: Binding(
                    get: {
                        guard index < settingsStore.settings.webSearchEngines.count else { return false }
                        return settingsStore.settings.webSearchEngines[index].isEnabled
                    },
                    set: { next in
                        guard index < settingsStore.settings.webSearchEngines.count else { return }
                        settingsStore.settings.webSearchEngines[index].isEnabled = next
                    }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(palette.accentPrimaryColor)
                .controlSize(.small)

                // More actions `...` menu
                ThemedToolbarIconButton(
                    symbol: "ellipsis",
                    palette: palette,
                    isActive: activeMenuEngineID == engine.id,
                    size: 24,
                    iconFontSize: 11.5,
                    cornerRadius: 6
                ) {
                    activeMenuEngineID = (activeMenuEngineID == engine.id) ? nil : engine.id
                }
                .darkTooltip(t("更多操作", "More actions"), edge: .bottom)
                .compactPopover(isPresented: isMenuPresented, palette: palette, edge: .bottom) {
                    engineMoreMenu(engine: engine, index: index)
                }
            }
            .padding(.vertical, 7)

            if isExpanded {
                engineInlineEditor(index: index)
                    .padding(.bottom, 8)
            }
        }
    }

    private func engineMoreMenu(engine: WebSearchEngineItem, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if index > 0 {
                menuItem(icon: "arrow.up.to.line", title: t("设为首选", "Set as Preferred")) {
                    activeMenuEngineID = nil
                    moveEngine(from: index, to: 0)
                    settingsStore.settings.webSearchEngines[0].isEnabled = true
                }
                menuItem(icon: "arrow.up", title: t("上移一位", "Move Up")) {
                    activeMenuEngineID = nil
                    moveEngine(from: index, to: index - 1)
                }
            }
            if index < settingsStore.settings.webSearchEngines.count - 1 {
                menuItem(icon: "arrow.down", title: t("下移一位", "Move Down")) {
                    activeMenuEngineID = nil
                    moveEngine(from: index, to: index + 1)
                }
            }
            menuItem(icon: "bolt", title: t("测试此引擎", "Test Engine")) {
                activeMenuEngineID = nil
                runSingleEngineTest(engine)
            }
            menuItem(icon: "pencil", title: t("编辑配置", "Edit Config")) {
                activeMenuEngineID = nil
                withAnimation(.easeInOut(duration: 0.15)) {
                    expandedEngineID = engine.id
                }
            }

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1).padding(.vertical, 3)

            if engine.isBuiltIn {
                menuItem(icon: "arrow.counterclockwise", title: t("恢复默认配置", "Reset to Default")) {
                    activeMenuEngineID = nil
                    resetBuiltInEngine(id: engine.id)
                }
            } else {
                menuItem(icon: "trash", title: t("删除引擎", "Delete Engine"), isDestructive: true) {
                    activeMenuEngineID = nil
                    if expandedEngineID == engine.id { expandedEngineID = nil }
                    settingsStore.settings.webSearchEngines.removeAll { $0.id == engine.id }
                }
            }
        }
        .padding(6)
        .frame(width: 158)
        .themedPopoverChrome(palette: palette)
    }

    private func menuItem(
        icon: String,
        title: String,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .frame(width: 14)
                Text(title)
                    .font(.system(size: 11.8))
                Spacer()
            }
            .foregroundStyle(isDestructive ? palette.statusDangerColor : palette.textPrimaryColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func engineInlineEditor(index: Int) -> some View {
        if index < settingsStore.settings.webSearchEngines.count {
            let engine = settingsStore.settings.webSearchEngines[index]
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(t("名称", "Name"))
                        .font(.system(size: 11.2, weight: .medium))
                        .foregroundStyle(palette.textSecondaryColor)
                        .frame(width: 64, alignment: .leading)
                    themedTextField(
                        placeholder: "",
                        text: Binding(
                            get: { settingsStore.settings.webSearchEngines[index].name },
                            set: { settingsStore.settings.webSearchEngines[index].name = $0 }
                        )
                    )
                }

                HStack(spacing: 8) {
                    Text(t("URL 模板", "URL"))
                        .font(.system(size: 11.2, weight: .medium))
                        .foregroundStyle(palette.textSecondaryColor)
                        .frame(width: 64, alignment: .leading)
                    themedTextField(
                        placeholder: "https://example.com/search?q={query}",
                        text: Binding(
                            get: { settingsStore.settings.webSearchEngines[index].urlTemplate },
                            set: { settingsStore.settings.webSearchEngines[index].urlTemplate = $0 }
                        ),
                        monospaced: true
                    )
                }

                HStack(spacing: 8) {
                    Text(t("适用场景", "When"))
                        .font(.system(size: 11.2, weight: .medium))
                        .foregroundStyle(palette.textSecondaryColor)
                        .frame(width: 64, alignment: .leading)
                    themedTextField(
                        placeholder: t("可选，如：中文查询、技术文档（会传给 AI 选引擎）", "Optional hint for AI engine selection"),
                        text: Binding(
                            get: { settingsStore.settings.webSearchEngines[index].whenHint },
                            set: { settingsStore.settings.webSearchEngines[index].whenHint = $0 }
                        )
                    )
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(t("DOM 抽取脚本（留空使用默认内置脚本）", "DOM Extract Script (empty uses built-in default)"))
                            .font(.system(size: 10.8, weight: .medium))
                            .foregroundStyle(palette.textSecondaryColor)
                        Spacer()
                        if engine.isBuiltIn && !engine.extractScript.isEmpty {
                            Button(t("恢复内置脚本", "Restore Default")) {
                                settingsStore.settings.webSearchEngines[index].extractScript = ""
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.8, weight: .medium))
                            .foregroundStyle(palette.accentInkColor)
                        }
                    }

                    TextEditor(text: Binding(
                        get: { settingsStore.settings.webSearchEngines[index].extractScript },
                        set: { settingsStore.settings.webSearchEngines[index].extractScript = $0 }
                    ))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.textPrimaryColor)
                    .scrollContentBackground(.hidden)
                    .frame(height: 82)
                    .padding(6)
                    .background(palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .stroke(palette.cardBorderColor, lineWidth: 1)
                    )
                }

                HStack(spacing: 8) {
                    SettingsSecondaryButton(palette: palette, action: {
                        runSingleEngineTest(settingsStore.settings.webSearchEngines[index])
                    }) {
                        Text(t("测试搜索", "Test Search"))
                    }
                    Spacer()
                    SettingsSecondaryButton(palette: palette, action: {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            expandedEngineID = nil
                        }
                    }) {
                        Text(t("收起", "Done"))
                    }
                }
            }
            .padding(10)
            .background(palette.controlFillColor.opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.subtleBorderColor, lineWidth: 1)
            )
            .padding(.leading, 36)
        }
    }

    // MARK: - Inline "+ Add Engine" Form Card

    private var addEngineInlineCard: some View {
        SettingsGroupedCard(palette: palette) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(t("添加自定义搜索引擎", "Add Custom Search Engine"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)
                    Spacer()
                    Text(t("同时可用于 AI 联网与划词搜索", "Works in both AI Web Search & Selection Search"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.textSecondaryColor)
                }

                VStack(alignment: .leading, spacing: 6) {
                    themedTextField(
                        placeholder: t("名称（如：搜狗、Apple Docs）", "Name (e.g. Sogou, Apple Docs)"),
                        text: $draftName
                    )

                    themedTextField(
                        placeholder: "https://www.sogou.com/web?query={query}",
                        text: $draftURLTemplate,
                        monospaced: true
                    )

                    themedTextField(
                        placeholder: t("适用场景（可选，如：中文网页与技术资料）", "When hint (optional, shown to AI for engine selection)"),
                        text: $draftWhenHint
                    )
                }

                DisclosureGroup(isExpanded: $showDraftScriptEditor) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t("声明 function extract({ document, query }) 返回 { status, results }；留空使用通用链接提取。", "Declare function extract({ document, query }) returning { status, results }; leave blank for generic extraction."))
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.textSecondaryColor)
                        TextEditor(text: $draftExtractScript)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(palette.textPrimaryColor)
                            .scrollContentBackground(.hidden)
                            .frame(height: 92)
                            .padding(6)
                            .background(palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .stroke(palette.cardBorderColor, lineWidth: 1)
                            )
                    }
                    .padding(.top, 4)
                } label: {
                    Text(t("高级：自定义 DOM 抽取脚本（可选）", "Advanced: Custom DOM Extract Script (Optional)"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.textSecondaryColor)
                }
                .onChange(of: showDraftScriptEditor) { _, open in
                    if open && draftExtractScript.isEmpty {
                        draftExtractScript = BuiltInSearchScripts.customTemplateSkeleton
                    }
                }

                if let draftValidationHint {
                    Text(draftValidationHint)
                        .font(.system(size: 11))
                        .foregroundStyle(palette.statusDangerColor)
                }

                HStack {
                    Spacer()
                    SettingsSecondaryButton(palette: palette, action: {
                        resetAddForm()
                    }) {
                        Text(t("取消", "Cancel"))
                    }
                    SettingsPrimaryButton(title: t("保存引擎", "Save Engine"), palette: palette) {
                        saveNewCustomEngine()
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - API Key Row (Only Shown for Key-Requiring Backends)

    private var apiKeyRow: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(t("搜索 API Key（钥匙串存储）", "Search API Key (Keychain)"))
                        .font(.system(size: 12.8))
                        .foregroundStyle(palette.textPrimaryColor)
                    if hasStoredSearchKey {
                        HStack(spacing: 3) {
                            Circle()
                                .fill(palette.statusSuccessColor)
                                .frame(width: 5, height: 5)
                            Text(t("已存", "Saved"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.statusSuccessColor)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(palette.statusSuccessColor.opacity(palette.isDarkSurface ? 0.16 : 0.10))
                        .clipShape(Capsule())
                    }
                }
                if let searchKeyStatus {
                    Text(searchKeyStatus)
                        .font(.system(size: 10.5))
                        .foregroundStyle(isSearchKeyError ? palette.statusDangerColor : palette.statusSuccessColor)
                }
            }
            Spacer(minLength: 8)
            SecureField(
                hasStoredSearchKey ? t("已存（留空不变）", "Saved (optional)") : t("输入 API Key", "Enter API Key"),
                text: $searchKeyInput
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(palette.textPrimaryColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(palette.controlFillColor)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(palette.cardBorderColor, lineWidth: 1)
            )
            .frame(width: hasStoredSearchKey ? 158 : 192)

            if hasStoredSearchKey {
                ThemedToolbarIconButton(
                    symbol: "trash",
                    palette: palette,
                    isDestructive: true
                ) {
                    clearSearchKey()
                }
                .darkTooltip(t("清除已存搜索密钥", "Clear Stored Search Key"), edge: .bottom)
            }

            SettingsSecondaryButton(palette: palette, action: {
                saveSearchKey()
            }) {
                Text(t("保存", "Save"))
            }
        }
        .padding(.vertical, 6)
    }

    // MARK: - Themed Input Helper

    private func themedTextField(
        placeholder: String,
        text: Binding<String>,
        monospaced: Bool = false
    ) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: monospaced ? 11.5 : 12, design: monospaced ? .monospaced : .default))
            .foregroundStyle(palette.textPrimaryColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background(palette.controlFillColor)
            .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .stroke(palette.cardBorderColor, lineWidth: 1)
            )
    }

    // MARK: - Actions

    private func moveEngine(from: Int, to: Int) {
        var list = settingsStore.settings.webSearchEngines
        guard list.indices.contains(from), to >= 0, to < list.count, from != to else { return }
        let item = list.remove(at: from)
        list.insert(item, at: to)
        withAnimation(.easeInOut(duration: 0.15)) {
            settingsStore.settings.webSearchEngines = list
        }
    }

    private func resetBuiltInEngine(id: String) {
        guard let original = WebSearchEngineItem.defaultGeneralEngines.first(where: { $0.id == id }),
              let idx = settingsStore.settings.webSearchEngines.firstIndex(where: { $0.id == id }) else {
            return
        }
        settingsStore.settings.webSearchEngines[idx] = original
    }

    private func saveNewCustomEngine() {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        let tpl = draftURLTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            draftValidationHint = t("请输入搜索引擎名称。", "Please enter an engine name.")
            return
        }
        guard tpl.contains("{query}") else {
            draftValidationHint = t("URL 模板必须包含 {query} 占位符。", "URL template must include the {query} placeholder.")
            return
        }
        guard BuiltInSearchRouter.buildURL(template: tpl, query: "ScreenMind", preferCNBing: false) != nil else {
            draftValidationHint = t("请输入有效的 http(s):// 搜索 URL 模板。", "Enter a valid http(s):// URL template.")
            return
        }
        let newID = "custom-\(UUID().uuidString.prefix(8).lowercased())"
        let newItem = WebSearchEngineItem(
            id: newID,
            name: name,
            urlTemplate: tpl,
            whenHint: draftWhenHint.trimmingCharacters(in: .whitespacesAndNewlines),
            extractScript: showDraftScriptEditor ? draftExtractScript.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            isEnabled: true,
            isBuiltIn: false,
            isVertical: false
        )
        settingsStore.settings.webSearchEngines.append(newItem)
        resetAddForm()
    }

    private func resetAddForm() {
        withAnimation(.easeInOut(duration: 0.16)) {
            showAddEngineForm = false
            draftName = ""
            draftURLTemplate = ""
            draftWhenHint = ""
            draftExtractScript = ""
            showDraftScriptEditor = false
            draftValidationHint = nil
        }
    }

    private func runSingleEngineTest(_ engine: WebSearchEngineItem) {
        testingEngineIDs.insert(engine.id)
        testResultByEngineID.removeValue(forKey: engine.id)
        let query = BuiltInSearchRouter.containsChinese(engine.name) || engine.id == "baidu" || engine.isVertical
            ? "Swift 6 新特性"
            : "Swift 6 concurrency"
        Task { @MainActor in
            defer { testingEngineIDs.remove(engine.id) }
            do {
                let outcome = try await coordinator.aiService.webSearch.testSingleEngine(engine, sampleQuery: query)
                if let attempt = outcome.attempts.first {
                    if !outcome.results.isEmpty {
                        testResultByEngineID[engine.id] = (
                            true,
                            t("✓ \(outcome.results.count) 条 · \(attempt.durationMs)ms", "✓ \(outcome.results.count) · \(attempt.durationMs)ms")
                        )
                    } else {
                        testResultByEngineID[engine.id] = (
                            false,
                            t("✗ \(attempt.outcome)（\(attempt.durationMs)ms）", "✗ \(attempt.outcome) (\(attempt.durationMs)ms)")
                        )
                    }
                }
            } catch {
                testResultByEngineID[engine.id] = (false, "✗ \(error.localizedDescription)")
            }
        }
    }

    private func loadSearchKey() {
        searchKeyInput = ""
        searchKeyStatus = nil
        isSearchKeyError = false
        let backend = activeBackend
        guard backend.requiresAPIKey else {
            hasStoredSearchKey = false
            hasLoadedSearchKey = false
            return
        }
        let exists = coordinator.keychainStore.hasSecret(for: .searchAPIKey(backendID: backend.rawValue))
            || coordinator.keychainStore.hasSecret(for: .searchAPIKey(backendID: backend.displayName))
        hasStoredSearchKey = exists
        hasLoadedSearchKey = false
    }

    private func saveSearchKey() {
        let backend = activeBackend
        let trimmed = searchKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            if hasStoredSearchKey {
                searchKeyStatus = t("保留已存密钥未改动。", "Existing key preserved.")
                isSearchKeyError = false
            } else {
                searchKeyStatus = t("请输入有效的 API Key。", "Enter a valid API key.")
                isSearchKeyError = true
            }
            return
        }
        do {
            try coordinator.keychainStore.save(trimmed, for: .searchAPIKey(backendID: backend.rawValue))
            try? coordinator.keychainStore.delete(for: .searchAPIKey(backendID: backend.displayName))
            hasStoredSearchKey = true
            hasLoadedSearchKey = true
            searchKeyInput = ""
            searchKeyStatus = t("已安全保存至 macOS 钥匙串。", "Saved to macOS Keychain.")
            isSearchKeyError = false
        } catch {
            searchKeyStatus = t("保存失败：\(error.localizedDescription)", "Save failed: \(error.localizedDescription)")
            isSearchKeyError = true
        }
    }

    private func clearSearchKey() {
        let backend = activeBackend
        do {
            try coordinator.keychainStore.delete(for: .searchAPIKey(backendID: backend.rawValue))
            try? coordinator.keychainStore.delete(for: .searchAPIKey(backendID: backend.displayName))
            searchKeyInput = ""
            hasStoredSearchKey = false
            hasLoadedSearchKey = false
            searchKeyStatus = t("已从钥匙串清除。", "Removed from Keychain.")
            isSearchKeyError = false
        } catch {
            searchKeyStatus = t("清除失败：\(error.localizedDescription)", "Clear failed: \(error.localizedDescription)")
            isSearchKeyError = true
        }
    }
}

private struct SearchEngineReorderDropDelegate: DropDelegate {
    let targetID: String
    @Binding var draggingID: String?
    @Binding var engines: [WebSearchEngineItem]

    func dropEntered(info: DropInfo) {
        guard let draggingID,
              draggingID != targetID,
              let fromIndex = engines.firstIndex(where: { $0.id == draggingID }),
              let toIndex = engines.firstIndex(where: { $0.id == targetID }) else {
            return
        }
        withAnimation(.easeInOut(duration: 0.14)) {
            let item = engines.remove(at: fromIndex)
            engines.insert(item, at: toIndex)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingID = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}
