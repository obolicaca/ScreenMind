import AIEngine
import ScreenMindCore
import SwiftUI

/// Upgraded Search & Web Retrieval settings pane supporting SearXNG, Keychain-backed search keys,
/// and editable custom selection search engine templates (`{query}`).
struct SettingsSearchPaneView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var searchKeyInput = ""
    @State private var searchKeyStatus: String?
    @State private var isSearchKeyError = false
    @State private var newEngineName = ""
    @State private var newEngineTemplate = ""

    private var palette: ThemePalette {
        settingsStore.settings.theme.palette
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("搜索与联网检索")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                Text("左栏划词一键直达常用与自定义搜索引擎，右栏结合实时网页检索输出带来源角标的 AI 回答。")
                    .font(.system(size: 11.8))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("AI 联网检索后端").font(.system(size: 12.8))
                    Spacer()
                    Picker("", selection: $settingsStore.settings.defaultAISearchBackend) {
                        ForEach(WebSearchBackend.allCases) { backend in
                            Text(backend.displayName).tag(backend.displayName)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                    .onChange(of: settingsStore.settings.defaultAISearchBackend) { _, _ in
                        loadSearchKey()
                    }
                }
                .padding(.vertical, 6)

                if WebSearchBackend.from(settingValue: settingsStore.settings.defaultAISearchBackend) == .searxng {
                    Divider()
                    HStack {
                        Text("SearXNG 实例地址").font(.system(size: 12.8))
                        Spacer()
                        TextField("http://127.0.0.1:8080", text: $settingsStore.settings.searxngBaseURL)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 220)
                    }
                    .padding(.vertical, 6)
                }

                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("搜索 API Key（钥匙串存储）").font(.system(size: 12.8))
                        if let searchKeyStatus {
                            Text(searchKeyStatus)
                                .font(.system(size: 10.5))
                                .foregroundStyle(
                                    isSearchKeyError
                                        ? Color(hex: palette.statusDangerHex)
                                        : Color(hex: palette.statusSuccessHex)
                                )
                        }
                    }
                    Spacer()
                    SecureField("可选（SearXNG / MCP 无需）", text: $searchKeyInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 170)
                    Button("保存") {
                        saveSearchKey()
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.vertical, 6)

                Divider()
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("回答末尾附上来源引用角标 [1][2]").font(.system(size: 12.8))
                        Text("便于一键溯源查证原始文档与网页").font(.system(size: 11.2)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $settingsStore.settings.includeSearchCitations)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(Color(hex: palette.accentPrimaryHex))
                }
                .padding(.vertical, 5)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 8)
            .background(Color(hex: palette.bgWindowHex))
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 1))

            // Custom Selection Search Engine Templates
            VStack(alignment: .leading, spacing: 8) {
                Text("左栏划词自定义搜索引擎模板（使用 {query} 占位）")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .padding(.leading, 4)

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(settingsStore.settings.customSearchEngines) { engine in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(engine.name).font(.system(size: 12.2, weight: .semibold))
                                Text(engine.urlTemplate)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                settingsStore.settings.customSearchEngines.removeAll { $0.id == engine.id }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color(hex: palette.statusDangerHex))
                            }
                            .buttonStyle(.plain)
                        }
                        Divider()
                    }

                    HStack(spacing: 8) {
                        TextField("名称（如 Apple Docs）", text: $newEngineName)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 120)
                        TextField("https://developer.apple.com/search/?q={query}", text: $newEngineTemplate)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                        Button("添加") {
                            let name = newEngineName.trimmingCharacters(in: .whitespacesAndNewlines)
                            let tpl = newEngineTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !name.isEmpty, tpl.contains("{query}") else { return }
                            settingsStore.settings.customSearchEngines.append(
                                CustomSearchEngineTemplate(name: name, urlTemplate: tpl)
                            )
                            newEngineName = ""
                            newEngineTemplate = ""
                        }
                        .buttonStyle(.bordered)
                        .disabled(
                            newEngineName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || !newEngineTemplate.contains("{query}")
                        )
                    }
                }
                .padding(14)
                .background(Color(hex: palette.bgWindowHex))
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 1))
            }
        }
        .onAppear(perform: loadSearchKey)
    }

    private func loadSearchKey() {
        let backend = WebSearchBackend.from(settingValue: settingsStore.settings.defaultAISearchBackend)
        do {
            searchKeyInput = try coordinator.keychainStore.read(for: .searchAPIKey(backendID: backend.rawValue))
                ?? coordinator.keychainStore.read(for: .searchAPIKey(backendID: settingsStore.settings.defaultAISearchBackend))
                ?? ""
        } catch {
            AppLogger.core.error("Failed reading search API key from Keychain: \(error.localizedDescription, privacy: .public)")
            searchKeyInput = ""
        }
        searchKeyStatus = nil
        isSearchKeyError = false
    }

    private func saveSearchKey() {
        let backend = WebSearchBackend.from(settingValue: settingsStore.settings.defaultAISearchBackend)
        let trimmed = searchKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if trimmed.isEmpty {
                try coordinator.keychainStore.delete(for: .searchAPIKey(backendID: backend.rawValue))
                try coordinator.keychainStore.delete(for: .searchAPIKey(backendID: settingsStore.settings.defaultAISearchBackend))
                isSearchKeyError = false
                searchKeyStatus = "已清空搜索 API Key"
            } else {
                try coordinator.keychainStore.save(trimmed, for: .searchAPIKey(backendID: backend.rawValue))
                try coordinator.keychainStore.save(trimmed, for: .searchAPIKey(backendID: settingsStore.settings.defaultAISearchBackend))
                isSearchKeyError = false
                searchKeyStatus = "已加密保存至 Keychain"
            }
        } catch {
            AppLogger.core.error("Failed saving search API key to Keychain: \(error.localizedDescription, privacy: .public)")
            isSearchKeyError = true
            searchKeyStatus = "钥匙串保存失败：\(error.localizedDescription)"
        }
    }
}
