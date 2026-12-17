import AIEngine
import OCREngine
import ScreenMindCore
import SwiftUI

/// Upgraded Search & Web Retrieval settings pane supporting SearXNG, Keychain-backed search keys,
/// editable custom selection search engine templates (`{query}`), unified theme chrome, and full L10n.
struct SettingsSearchPaneView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var searchKeyInput = ""
    @State private var hasStoredSearchKey = false
    @State private var hasLoadedSearchKey = false
    @State private var searchKeyStatus: String?
    @State private var isSearchKeyError = false
    @State private var newEngineName = ""
    @State private var newEngineTemplate = ""
    @State private var templateValidationHint: String?

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var lang: AppLanguage {
        settingsStore.settings.language
    }

    private var normalizedBackendBinding: Binding<WebSearchBackend> {
        Binding(
            get: { WebSearchBackend.from(settingValue: settingsStore.settings.defaultAISearchBackend) },
            set: { newBackend in
                settingsStore.settings.defaultAISearchBackend = newBackend.displayName
                loadSearchKey()
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneHeader(
                icon: "magnifyingglass",
                title: L10n.text("搜索与联网检索", "Search & Web Retrieval", language: lang),
                subtitle: L10n.text(
                    "左栏划词一键直达常用与自定义搜索引擎，右栏结合实时网页检索输出带来源角标的 AI 回答。",
                    "Send selected text to built-in or custom search engines, and enrich AI answers with live web citations.",
                    language: lang
                ),
                palette: palette
            )

            SettingsGroupedCard(palette: palette) {
                HStack(spacing: 12) {
                    Text(L10n.text("AI 联网检索后端", "AI Web Search Backend", language: lang))
                        .font(.system(size: 12.8))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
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

                if normalizedBackendBinding.wrappedValue == .searxng {
                    SettingsCardDivider(palette: palette)
                    HStack(spacing: 12) {
                        Text(L10n.text("SearXNG 实例地址", "SearXNG Instance URL", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Spacer(minLength: 8)
                        TextField("http://127.0.0.1:8080", text: $settingsStore.settings.searxngBaseURL)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                            .frame(width: 224)
                    }
                    .padding(.vertical, 6)
                }

                SettingsCardDivider(palette: palette)
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(L10n.text("搜索 API Key（钥匙串存储）", "Search API Key (Keychain)", language: lang))
                                .font(.system(size: 12.8))
                                .foregroundStyle(palette.textPrimaryColor)
                            if hasStoredSearchKey {
                                HStack(spacing: 3) {
                                    Circle()
                                        .fill(palette.statusSuccessColor)
                                        .frame(width: 5, height: 5)
                                    Text(L10n.text("已存", "Saved", language: lang))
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
                                .foregroundStyle(
                                    isSearchKeyError
                                        ? palette.statusDangerColor
                                        : palette.statusSuccessColor
                                )
                        }
                    }
                    Spacer(minLength: 8)
                    SecureField(
                        hasStoredSearchKey
                            ? L10n.text("已存钥匙串（留空不变）", "Saved (blank to keep)", language: lang)
                            : L10n.text("可选（SearXNG / MCP 无需）", "Optional (SearXNG/MCP)", language: lang),
                        text: $searchKeyInput
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(palette.textPrimaryColor)
                    .frame(width: hasStoredSearchKey ? 154 : 184)

                    if hasStoredSearchKey {
                        ThemedToolbarIconButton(
                            symbol: "trash",
                            palette: palette,
                            isDestructive: true
                        ) {
                            clearSearchKey()
                        }
                        .darkTooltip(L10n.text("清除已存搜索密钥", "Clear Stored Search Key", language: lang), edge: .bottom)
                    }

                    SettingsSecondaryButton(palette: palette, action: {
                        saveSearchKey()
                    }) {
                        Text(L10n.text("保存", "Save", language: lang))
                    }
                }
                .padding(.vertical, 6)

                SettingsCardDivider(palette: palette)
                SettingsToggleRow(
                    title: L10n.text("默认开启 AI 联网检索", "Enable AI Web Search by Default", language: lang),
                    subtitle: L10n.text("新开双栏问答或 ⌥⌘A 抓窗口问答时自动附带实时网页检索", "Automatically enables live web retrieval in new Split AI and ⌥⌘A sessions", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.aiWebSearchEnabledByDefault
                )

                SettingsCardDivider(palette: palette)
                SettingsToggleRow(
                    title: L10n.text("回答末尾附上来源引用角标 [1][2]", "Append Citation Footnotes [1][2]", language: lang),
                    subtitle: L10n.text("便于一键溯源查证原始文档与网页", "Makes it easy to jump back and verify original docs and web sources", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.includeSearchCitations
                )
            }

            // Custom Selection Search Engine Templates
            SettingsSectionLabel(
                text: L10n.text("左栏划词自定义搜索引擎模板（使用 {query} 占位）", "Custom Selection Search Engines (use {query} placeholder)", language: lang),
                palette: palette
            )

            SettingsGroupedCard(palette: palette) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(settingsStore.settings.customSearchEngines) { engine in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(engine.name)
                                    .font(.system(size: 12.2, weight: .semibold))
                                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                                Text(engine.urlTemplate)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(palette.textSecondaryColor)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 8)
                            ThemedToolbarIconButton(
                                symbol: "trash",
                                palette: palette,
                                isDestructive: true,
                                size: 24,
                                iconFontSize: 11.2,
                                cornerRadius: 6
                            ) {
                                settingsStore.settings.customSearchEngines.removeAll { $0.id == engine.id }
                            }
                            .darkTooltip(L10n.text("删除此搜索引擎", "Delete Search Engine", language: lang), edge: .bottom)
                        }
                        SettingsCardDivider(palette: palette)
                    }

                    HStack(spacing: 8) {
                        TextField(L10n.text("名称（如 Docs）", "e.g. Apple Docs", language: lang), text: $newEngineName)
                            .textFieldStyle(.roundedBorder)
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                            .frame(width: 126)
                        TextField("https://example.com/search?q={query}", text: $newEngineTemplate)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                            .onSubmit { addCustomEngine() }
                        SettingsSecondaryButton(
                            palette: palette,
                            disabled: newEngineName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || newEngineTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                            action: { addCustomEngine() }
                        ) {
                            Text(L10n.text("添加", "Add", language: lang))
                        }
                    }

                    if let templateValidationHint {
                        Text(templateValidationHint)
                            .font(.system(size: 10.8))
                            .foregroundStyle(Color(hex: palette.statusDangerHex))
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .onAppear(perform: loadSearchKey)
    }

    private func addCustomEngine() {
        let name = newEngineName.trimmingCharacters(in: .whitespacesAndNewlines)
        let tpl = newEngineTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        guard tpl.contains("{query}") else {
            templateValidationHint = L10n.text("URL 模板必须包含 {query} 占位符。", "URL template must include the {query} placeholder.", language: lang)
            return
        }
        guard let testURL = OCRTextProcessor.buildSearchURL(query: "ScreenMind", template: tpl),
              let scheme = testURL.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              !(testURL.host ?? "").isEmpty else {
            templateValidationHint = L10n.text("请输入有效的 http(s):// 搜索 URL 模板。", "Enter a valid http(s):// URL template.", language: lang)
            return
        }
        templateValidationHint = nil
        settingsStore.settings.customSearchEngines.append(
            CustomSearchEngineTemplate(name: name, urlTemplate: tpl)
        )
        newEngineName = ""
        newEngineTemplate = ""
    }

    private func loadSearchKey() {
        let backend = WebSearchBackend.from(settingValue: settingsStore.settings.defaultAISearchBackend)
        let primaryKey = SecretKey.searchAPIKey(backendID: backend.rawValue)
        let legacyKey = SecretKey.searchAPIKey(backendID: settingsStore.settings.defaultAISearchBackend)

        if let cached = coordinator.keychainStore.readCachedOnly(for: primaryKey)
            ?? coordinator.keychainStore.readCachedOnly(for: legacyKey) {
            searchKeyInput = cached
            hasStoredSearchKey = !cached.isEmpty
            hasLoadedSearchKey = true
        } else {
            searchKeyInput = ""
            hasStoredSearchKey = coordinator.keychainStore.hasSecret(for: primaryKey)
                || coordinator.keychainStore.hasSecret(for: legacyKey)
            hasLoadedSearchKey = false
        }
        searchKeyStatus = nil
        isSearchKeyError = false
    }

    private func clearSearchKey() {
        let backend = WebSearchBackend.from(settingValue: settingsStore.settings.defaultAISearchBackend)
        do {
            try coordinator.keychainStore.delete(for: .searchAPIKey(backendID: backend.rawValue))
            try coordinator.keychainStore.delete(for: .searchAPIKey(backendID: settingsStore.settings.defaultAISearchBackend))
            searchKeyInput = ""
            hasStoredSearchKey = false
            hasLoadedSearchKey = false
            isSearchKeyError = false
            searchKeyStatus = L10n.text("已清空搜索 API Key", "Cleared Search API Key", language: lang)
        } catch {
            AppLogger.core.error("Failed clearing search API key from Keychain: \(error.localizedDescription, privacy: .public)")
            isSearchKeyError = true
            searchKeyStatus = L10n.text("钥匙串清除失败：\(error.localizedDescription)", "Keychain clear failed: \(error.localizedDescription)", language: lang)
        }
    }

    private func saveSearchKey() {
        let backend = WebSearchBackend.from(settingValue: settingsStore.settings.defaultAISearchBackend)
        let trimmed = searchKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if trimmed.isEmpty {
                if hasStoredSearchKey && !hasLoadedSearchKey {
                    isSearchKeyError = false
                    searchKeyStatus = L10n.text("当前搜索密钥保持不变", "Existing Search API Key kept unchanged", language: lang)
                    return
                }
                try coordinator.keychainStore.delete(for: .searchAPIKey(backendID: backend.rawValue))
                try coordinator.keychainStore.delete(for: .searchAPIKey(backendID: settingsStore.settings.defaultAISearchBackend))
                hasStoredSearchKey = false
                hasLoadedSearchKey = false
                isSearchKeyError = false
                searchKeyStatus = L10n.text("已清空搜索 API Key", "Cleared Search API Key", language: lang)
            } else {
                try coordinator.keychainStore.save(trimmed, for: .searchAPIKey(backendID: backend.rawValue))
                try coordinator.keychainStore.save(trimmed, for: .searchAPIKey(backendID: settingsStore.settings.defaultAISearchBackend))
                hasStoredSearchKey = true
                hasLoadedSearchKey = true
                isSearchKeyError = false
                searchKeyStatus = L10n.text("已加密保存至 Keychain", "Saved securely to Keychain", language: lang)
            }
        } catch {
            AppLogger.core.error("Failed saving search API key to Keychain: \(error.localizedDescription, privacy: .public)")
            isSearchKeyError = true
            searchKeyStatus = L10n.text("钥匙串保存失败：\(error.localizedDescription)", "Keychain save failed: \(error.localizedDescription)", language: lang)
        }
    }
}
