import AIEngine
import ScreenMindCore
import SwiftUI

/// Upgraded Models settings pane with live `/v1/models` fetching, real connection testing,
/// per-provider Base URL & Keychain secret switching.
struct SettingsModelsPaneView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var apiKeyInput = ""
    @State private var showAPIKey = false
    @State private var fetchedModels: [String] = []
    @State private var isFetchingModels = false
    @State private var isTestingConnection = false
    @State private var statusMessage: String?
    @State private var isErrorStatus = false

    private var palette: ThemePalette {
        settingsStore.settings.theme.palette
    }

    private var currentProviderKind: AIProviderKind {
        AIProviderKind(rawValue: settingsStore.settings.defaultAIProviderID) ?? .openAICompatible
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("大模型与安全密钥")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                Text("自由连接云端或本地多模态模型；API Key 仅加密存放于本机 macOS 钥匙串，绝不写入明文文件。")
                    .font(.system(size: 11.8))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .fixedSize(horizontal: false, vertical: true)
            }

            groupedCard {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("默认服务提供商").font(.system(size: 12.8, weight: .semibold))
                        Text("支持官方接口、OpenAI 兼容代理（含本机 LocalProxy）及 Ollama").font(.system(size: 11.2)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: $settingsStore.settings.defaultAIProviderID) {
                        ForEach(AIProviderKind.allCases) { kind in
                            Text(kind.displayName).tag(kind.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 224)
                    .onChange(of: settingsStore.settings.defaultAIProviderID) { _, newProvider in
                        loadProviderFields(providerID: newProvider)
                    }
                }
                .padding(.vertical, 6)

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("默认对话模型").font(.system(size: 12.8))
                        Text("可手填模型 ID 或点击下方「自动获取模型」从端点选择").font(.system(size: 11.2)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        TextField("模型名称（如 openai/gpt-4o）", text: $settingsStore.settings.defaultAIModelName)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 192)
                            .onChange(of: settingsStore.settings.defaultAIModelName) { _, newVal in
                                settingsStore.settings.providerDefaultModels[currentProviderKind.rawValue] = newVal
                            }

                        if !fetchedModels.isEmpty {
                            Menu {
                                ForEach(fetchedModels, id: \.self) { model in
                                    Button(model) {
                                        settingsStore.settings.defaultAIModelName = model
                                        settingsStore.settings.providerDefaultModels[currentProviderKind.rawValue] = model
                                    }
                                }
                            } label: {
                                Image(systemName: "chevron.down")
                                    .frame(width: 22, height: 22)
                            }
                            .menuStyle(.borderedButton)
                            .frame(width: 28)
                            .help("从已拉取的模型列表选择")
                        }
                    }
                }
                .padding(.vertical, 6)

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("API Key").font(.system(size: 12.8))
                        Text("仅加密存储于 macOS 钥匙串（本地 LocalProxy / Ollama 可留空）")
                            .font(.system(size: 11.2))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Group {
                            if showAPIKey {
                                TextField("输入 API Key", text: $apiKeyInput)
                            } else {
                                SecureField("输入 API Key", text: $apiKeyInput)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 186)

                        Button {
                            showAPIKey.toggle()
                        } label: {
                            Image(systemName: showAPIKey ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 6)

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("自定义 Base URL").font(.system(size: 12.8))
                        Text("例：http://127.0.0.1:8000/v1 或 https://api.openai.com/v1")
                            .font(.system(size: 11.2))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    TextField("https://api.openai.com/v1", text: $settingsStore.settings.customAIBaseURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 224)
                        .onChange(of: settingsStore.settings.customAIBaseURL) { _, newURL in
                            settingsStore.settings.providerBaseURLs[currentProviderKind.rawValue] = newURL
                        }
                }
                .padding(.vertical, 6)

                if let statusMessage {
                    Divider()
                    HStack(spacing: 6) {
                        Image(systemName: isErrorStatus ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(isErrorStatus ? Color(hex: palette.statusDangerHex) : Color(hex: palette.statusSuccessHex))
                        Text(statusMessage)
                            .font(.system(size: 11.2))
                            .foregroundStyle(isErrorStatus ? Color(hex: palette.statusDangerHex) : Color(hex: palette.statusSuccessHex))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                }

                Divider()

                HStack(spacing: 8) {
                    Button {
                        fetchModelsNow()
                    } label: {
                        HStack(spacing: 4) {
                            if isFetchingModels {
                                ProgressView().controlSize(.small).scaleEffect(0.65)
                            }
                            Text("自动获取模型")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isFetchingModels)

                    Spacer()

                    Button {
                        testConnectionNow()
                    } label: {
                        HStack(spacing: 4) {
                            if isTestingConnection {
                                ProgressView().controlSize(.small).scaleEffect(0.65)
                            }
                            Text("测试连通性")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isTestingConnection)

                    Button("保存至钥匙串") {
                        saveKeyToKeychain()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: palette.accentPrimaryHex))
                }
                .padding(.vertical, 6)
            }

            groupedCard {
                toggleRow(
                    title: "抓窗口问 AI（⌥⌘A）仅发送当前活动窗口",
                    subtitle: "避免将整块桌面无关内容上传至模型端点",
                    isOn: $settingsStore.settings.activeWindowAIOnlyFrontmost
                )
                Divider()
                toggleRow(
                    title: "开启流式逐字输出（SSE）",
                    subtitle: "实时呈现思考过程与正文进度，支持随时中断生成",
                    isOn: $settingsStore.settings.enableAIStreaming
                )
            }
        }
        .onAppear {
            loadProviderFields(providerID: settingsStore.settings.defaultAIProviderID)
        }
    }

    private func loadProviderFields(providerID: String) {
        apiKeyInput = (try? coordinator.keychainStore.read(for: .aiProviderAPIKey(providerID: providerID))) ?? ""
        let resolvedURL = settingsStore.settings.resolvedBaseURL(for: providerID)
        if settingsStore.settings.customAIBaseURL != resolvedURL {
            settingsStore.settings.customAIBaseURL = resolvedURL
        }
        let resolvedModel = settingsStore.settings.resolvedModelName(for: providerID)
        if !resolvedModel.isEmpty && settingsStore.settings.defaultAIModelName != resolvedModel {
            settingsStore.settings.defaultAIModelName = resolvedModel
        }
        fetchedModels = []
        statusMessage = nil
    }

    private func saveKeyToKeychain() {
        let providerID = settingsStore.settings.defaultAIProviderID
        do {
            if apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                try coordinator.keychainStore.delete(for: .aiProviderAPIKey(providerID: providerID))
                isErrorStatus = false
                statusMessage = "已清空该服务商的钥匙串密钥（本地端点可留空）。"
            } else {
                try coordinator.keychainStore.save(apiKeyInput, for: .aiProviderAPIKey(providerID: providerID))
                isErrorStatus = false
                statusMessage = "已加密保存至 macOS 钥匙串（Security.framework）。"
            }
        } catch {
            isErrorStatus = true
            statusMessage = error.localizedDescription
        }
    }

    private func fetchModelsNow() {
        saveKeyToKeychainIfNonEmpty()
        isFetchingModels = true
        statusMessage = nil
        let kind = currentProviderKind
        let baseURL = settingsStore.settings.customAIBaseURL

        Task {
            defer { isFetchingModels = false }
            do {
                let models = try await coordinator.aiService.fetchModels(provider: kind, baseURL: baseURL)
                fetchedModels = models
                if settingsStore.settings.defaultAIModelName.isEmpty, let first = models.first {
                    settingsStore.settings.defaultAIModelName = first
                }
                isErrorStatus = false
                statusMessage = "成功拉取 \(models.count) 个可用模型（可在上方下拉菜单中选择）。"
            } catch {
                isErrorStatus = true
                statusMessage = "拉取模型失败：\(error.localizedDescription)"
            }
        }
    }

    private func testConnectionNow() {
        saveKeyToKeychainIfNonEmpty()
        isTestingConnection = true
        statusMessage = nil
        let kind = currentProviderKind
        let baseURL = settingsStore.settings.customAIBaseURL
        let model = settingsStore.settings.defaultAIModelName

        Task {
            defer { isTestingConnection = false }
            do {
                let msg = try await coordinator.aiService.testConnection(
                    provider: kind,
                    baseURL: baseURL,
                    modelName: model
                )
                isErrorStatus = false
                statusMessage = msg
            } catch {
                isErrorStatus = true
                statusMessage = error.localizedDescription
            }
        }
    }

    private func saveKeyToKeychainIfNonEmpty() {
        let trimmed = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try? coordinator.keychainStore.save(trimmed, for: .aiProviderAPIKey(providerID: settingsStore.settings.defaultAIProviderID))
    }

    private func groupedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            content()
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 8)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 1))
    }

    private func toggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.8))
                Text(subtitle).font(.system(size: 11.2)).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Color(hex: palette.accentPrimaryHex))
        }
        .padding(.vertical, 5)
    }
}

/// Upgraded Search & Web Retrieval settings pane adding SearXNG Base URL and custom selection search engine templates.
struct SettingsSearchPaneView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var searchKeyInput = ""
    @State private var searchKeyStatus: String?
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

                if settingsStore.settings.defaultAISearchBackend.lowercased().contains("searx") {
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
                                .foregroundStyle(Color(hex: palette.statusSuccessHex))
                        }
                    }
                    Spacer()
                    SecureField("可选（SearXNG / MCP 无需）", text: $searchKeyInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 170)
                    Button("保存") {
                        let backend = WebSearchBackend.fromSettingLabel(settingsStore.settings.defaultAISearchBackend)
                        try? coordinator.keychainStore.save(searchKeyInput, for: .searchAPIKey(backendID: backend.rawValue))
                        try? coordinator.keychainStore.save(searchKeyInput, for: .searchAPIKey(backendID: settingsStore.settings.defaultAISearchBackend))
                        searchKeyStatus = "已保存至 Keychain"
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
                        .disabled(newEngineName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !newEngineTemplate.contains("{query}"))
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
        let backend = WebSearchBackend.fromSettingLabel(settingsStore.settings.defaultAISearchBackend)
        searchKeyInput = (try? coordinator.keychainStore.read(for: .searchAPIKey(backendID: backend.rawValue)))
            ?? (try? coordinator.keychainStore.read(for: .searchAPIKey(backendID: settingsStore.settings.defaultAISearchBackend)))
            ?? ""
        searchKeyStatus = nil
    }
}
