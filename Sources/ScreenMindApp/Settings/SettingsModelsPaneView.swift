import AIEngine
import ScreenMindCore
import SwiftUI

/// Upgraded Models settings pane with per-provider Base URL & model isolation,
/// live `/v1/models` fetching, real connection testing, explicit Keychain error handling,
/// unified theme chrome, and complete bilingual (`简体中文` / `English`) support.
struct SettingsModelsPaneView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var apiKeyInput = ""
    @State private var hasStoredAPIKey = false
    @State private var hasLoadedPlaintextKey = false
    @State private var showAPIKey = false
    @State private var fetchedModelInfos: [AIModelInfo] = []
    @State private var showModelPopover = false
    @State private var isFetchingModels = false
    @State private var isTestingConnection = false
    @State private var statusMessage: String?
    @State private var isErrorStatus = false
    @State private var fetchGeneration: UInt64 = 0
    @State private var testGeneration: UInt64 = 0

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var lang: AppLanguage {
        settingsStore.settings.language
    }

    private var currentProviderKind: AIProviderKind {
        AIProviderKind(rawValue: settingsStore.settings.defaultAIProviderID) ?? .openAICompatible
    }

    private var providerPickerBinding: Binding<AIProviderKind> {
        Binding(
            get: { currentProviderKind },
            set: { newKind in
                fetchGeneration &+= 1
                testGeneration &+= 1
                isFetchingModels = false
                isTestingConnection = false
                settingsStore.settings.switchActiveProvider(to: newKind.rawValue)
                loadKeychainForCurrentProvider()
                fetchedModelInfos = []
                showModelPopover = false
                statusMessage = nil
            }
        )
    }

    private var modelPlaceholder: String {
        #if DEBUG
        return L10n.text("例如 openai/gpt-4o 或 gpt-4o", "e.g. openai/gpt-4o or gpt-4o", language: lang)
        #else
        return L10n.text("输入模型 ID（如 gpt-4o / claude-3-7-sonnet）", "Model ID (e.g. gpt-4o / claude-3-7-sonnet)", language: lang)
        #endif
    }

    private var baseURLHint: String {
        #if DEBUG
        return L10n.text("例：http://127.0.0.1:8000/v1 或 https://api.openai.com/v1", "e.g. http://127.0.0.1:8000/v1 or https://api.openai.com/v1", language: lang)
        #else
        return L10n.text("例：https://api.openai.com/v1 或本地 Ollama/LM Studio 地址", "e.g. https://api.openai.com/v1 or local Ollama/LM Studio URL", language: lang)
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneHeader(
                icon: "cpu",
                title: L10n.text("大模型与安全密钥", "AI Models & Keychain Secrets", language: lang),
                subtitle: L10n.text(
                    "自由连接云端或本地多模态模型；API Key 仅加密存放于本机 macOS 钥匙串，绝不写入明文文件。",
                    "Connect cloud or local multimodal models freely. API keys are encrypted exclusively in macOS Keychain.",
                    language: lang
                ),
                palette: palette
            )

            SettingsGroupedCard(palette: palette) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("默认服务提供商", "Default AI Provider", language: lang))
                            .font(.system(size: 12.8, weight: .semibold))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("各服务商独立记住各自的 Base URL、模型与 Keychain 密钥", "Each provider remembers its own Base URL, model, and Keychain key", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textSecondaryColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Picker("", selection: providerPickerBinding) {
                        ForEach(AIProviderKind.allCases) { kind in
                            Text(kind.localizedDisplayName(for: lang)).tag(kind)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.vertical, 6)

                SettingsCardDivider(palette: palette)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("默认对话模型", "Default Chat Model", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("可手填模型 ID 或点击下方「自动获取模型」从端点选择", "Type a model ID or click \"Fetch Models\" below to search live", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textSecondaryColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 6) {
                        TextField(modelPlaceholder, text: $settingsStore.settings.defaultAIModelName)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                            .frame(width: fetchedModelInfos.isEmpty ? 224 : 192)
                            .onChange(of: settingsStore.settings.defaultAIModelName) { _, newVal in
                                settingsStore.settings.providerDefaultModels[currentProviderKind.rawValue] = newVal
                            }

                        if !fetchedModelInfos.isEmpty {
                            Button {
                                showModelPopover.toggle()
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(
                                        showModelPopover
                                            ? Color(hex: palette.accentPrimaryHex)
                                            : palette.textSecondaryColor
                                    )
                                    .rotationEffect(.degrees(showModelPopover ? 180 : 0))
                                    .animation(.easeInOut(duration: 0.16), value: showModelPopover)
                                    .frame(width: 26, height: 22)
                                    .background(
                                        showModelPopover
                                            ? palette.accentSoftColor
                                            : palette.controlFillColor
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(
                                                showModelPopover
                                                    ? palette.accentPrimaryColor.opacity(0.55)
                                                    : palette.cardBorderColor,
                                                lineWidth: 1
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .darkTooltip(L10n.text("搜索并选择已拉取的模型", "Search & Select Fetched Model", language: lang), edge: .bottom)
                            .popover(isPresented: $showModelPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                                ModelSelectorPopoverView(
                                    models: fetchedModelInfos,
                                    activeModelID: settingsStore.settings.defaultAIModelName,
                                    activeProviderKind: currentProviderKind,
                                    isFetchingModels: isFetchingModels,
                                    palette: palette,
                                    language: lang,
                                    allowCustomModelApply: true,
                                    onSelectModel: { model in
                                        settingsStore.settings.defaultAIModelName = model
                                        settingsStore.settings.providerDefaultModels[currentProviderKind.rawValue] = model
                                    },
                                    onSwitchProvider: nil,
                                    onRefreshModels: {
                                        fetchModelsNow()
                                    },
                                    onOpenModelSettings: nil,
                                    onDismiss: {
                                        showModelPopover = false
                                    }
                                )
                            }
                        }
                    }
                }
                .padding(.vertical, 6)

                SettingsCardDivider(palette: palette)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("API Key")
                                .font(.system(size: 12.8))
                                .foregroundStyle(palette.textPrimaryColor)
                            if hasStoredAPIKey {
                                HStack(spacing: 3) {
                                    Circle()
                                        .fill(palette.statusSuccessColor)
                                        .frame(width: 5, height: 5)
                                    Text(L10n.text("已存钥匙串", "Saved", language: lang))
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(palette.statusSuccessColor)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(palette.statusSuccessColor.opacity(palette.isDarkSurface ? 0.16 : 0.10))
                                .clipShape(Capsule())
                            }
                        }
                        Text(
                            hasStoredAPIKey && apiKeyInput.isEmpty
                                ? L10n.text("已安全存放在 macOS 钥匙串（留空保持不变，输入新密钥可覆盖）", "Stored securely in Keychain (leave blank to keep, or enter new key)", language: lang)
                                : L10n.text("仅加密存储于 macOS 钥匙串（本地环回端点可留空）", "Stored encrypted in macOS Keychain (optional for localhost endpoints)", language: lang)
                        )
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textSecondaryColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 5) {
                        let placeholder = hasStoredAPIKey
                            ? L10n.text("已存钥匙串（留空不变）", "Saved (blank to keep)", language: lang)
                            : L10n.text("输入 API Key", "Enter API Key", language: lang)
                        Group {
                            if showAPIKey {
                                TextField(placeholder, text: $apiKeyInput)
                            } else {
                                SecureField(placeholder, text: $apiKeyInput)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(palette.textPrimaryColor)
                        .frame(width: hasStoredAPIKey ? 156 : 188)

                        SettingsSecondaryButton(palette: palette, action: {
                            toggleRevealAPIKey()
                        }) {
                            Image(systemName: showAPIKey ? "eye.slash" : "eye")
                                .font(.system(size: 11.5))
                        }
                        .darkTooltip(showAPIKey ? L10n.text("隐藏密钥", "Hide Key", language: lang) : L10n.text("显示密钥", "Show Key", language: lang), edge: .bottom)

                        if hasStoredAPIKey {
                            ThemedToolbarIconButton(
                                symbol: "trash",
                                palette: palette,
                                isDestructive: true
                            ) {
                                clearStoredAPIKey()
                            }
                            .darkTooltip(L10n.text("清除已存钥匙串密钥", "Clear Stored Keychain Key", language: lang), edge: .bottom)
                        }
                    }
                }
                .padding(.vertical, 6)

                SettingsCardDivider(palette: palette)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("自定义 Base URL", "Custom Base URL", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(baseURLHint)
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textSecondaryColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    TextField("https://api.openai.com/v1", text: $settingsStore.settings.customAIBaseURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        .frame(width: 224)
                        .onChange(of: settingsStore.settings.customAIBaseURL) { _, newURL in
                            settingsStore.settings.providerBaseURLs[currentProviderKind.rawValue] = newURL
                        }
                }
                .padding(.vertical, 6)

                if let statusMessage {
                    SettingsCardDivider(palette: palette)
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

                SettingsCardDivider(palette: palette)

                HStack(spacing: 8) {
                    SettingsSecondaryButton(palette: palette, disabled: isFetchingModels, action: {
                        fetchModelsNow()
                    }) {
                        HStack(spacing: 4) {
                            if isFetchingModels {
                                ProgressView().controlSize(.small).scaleEffect(0.65)
                            }
                            Text(L10n.text("自动获取模型", "Fetch Models", language: lang))
                        }
                    }

                    Spacer(minLength: 8)

                    SettingsSecondaryButton(palette: palette, disabled: isTestingConnection, action: {
                        testConnectionNow()
                    }) {
                        HStack(spacing: 4) {
                            if isTestingConnection {
                                ProgressView().controlSize(.small).scaleEffect(0.65)
                            }
                            Text(L10n.text("测试连通性", "Test Connection", language: lang))
                        }
                    }

                    SettingsPrimaryButton(
                        title: L10n.text("保存至钥匙串", "Save to Keychain", language: lang),
                        palette: palette
                    ) {
                        _ = saveKeyToKeychain(showStatus: true)
                    }
                }
                .padding(.vertical, 6)
            }

            SettingsGroupedCard(palette: palette) {
                SettingsToggleRow(
                    title: L10n.text("抓窗口问 AI（⌥⌘A）仅发送当前活动窗口", "Ask Active Window (⌥⌘A) Captures Frontmost Only", language: lang),
                    subtitle: L10n.text("避免将整块桌面无关内容上传至模型端点", "Prevents unrelated desktop background windows from being sent to AI", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.activeWindowAIOnlyFrontmost
                )
                SettingsCardDivider(palette: palette)
                SettingsToggleRow(
                    title: L10n.text("开启流式逐字输出（SSE）", "Enable Streaming Output (SSE)", language: lang),
                    subtitle: L10n.text("实时呈现思考过程与正文进度，支持随时中断生成", "Streams reasoning and reply tokens live with instant stop control", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.enableAIStreaming
                )
            }
        }
        .onAppear {
            loadKeychainForCurrentProvider()
        }
    }

    private func loadKeychainForCurrentProvider() {
        let providerID = settingsStore.settings.defaultAIProviderID
        let secretKey = SecretKey.aiProviderAPIKey(providerID: providerID)
        showAPIKey = false
        if let cached = coordinator.keychainStore.readCachedOnly(for: secretKey) {
            apiKeyInput = cached
            hasStoredAPIKey = !cached.isEmpty
            hasLoadedPlaintextKey = true
        } else {
            apiKeyInput = ""
            hasStoredAPIKey = coordinator.keychainStore.hasSecret(for: secretKey)
            hasLoadedPlaintextKey = false
        }
    }

    private func toggleRevealAPIKey() {
        if showAPIKey {
            showAPIKey = false
            return
        }
        if hasStoredAPIKey && !hasLoadedPlaintextKey && apiKeyInput.isEmpty {
            let providerID = settingsStore.settings.defaultAIProviderID
            do {
                apiKeyInput = try coordinator.keychainStore.read(for: .aiProviderAPIKey(providerID: providerID)) ?? ""
                hasLoadedPlaintextKey = true
                hasStoredAPIKey = !apiKeyInput.isEmpty
            } catch {
                AppLogger.core.error("Failed reading AI API key from Keychain: \(error.localizedDescription, privacy: .public)")
                isErrorStatus = true
                statusMessage = L10n.text("未能读取钥匙串密钥：\(error.localizedDescription)", "Could not read Keychain key: \(error.localizedDescription)", language: lang)
                return
            }
        }
        showAPIKey = true
    }

    private func clearStoredAPIKey() {
        let providerID = settingsStore.settings.defaultAIProviderID
        do {
            try coordinator.keychainStore.delete(for: .aiProviderAPIKey(providerID: providerID))
            apiKeyInput = ""
            hasStoredAPIKey = false
            hasLoadedPlaintextKey = false
            showAPIKey = false
            isErrorStatus = false
            statusMessage = L10n.text(
                "已清空该服务商的钥匙串密钥（本地端点可留空）。",
                "Cleared Keychain key for this provider (optional for local endpoints).",
                language: lang
            )
        } catch {
            AppLogger.core.error("Failed clearing AI API key from Keychain: \(error.localizedDescription, privacy: .public)")
            isErrorStatus = true
            statusMessage = L10n.text("钥匙串清除失败：\(error.localizedDescription)", "Keychain clear failed: \(error.localizedDescription)", language: lang)
        }
    }

    @discardableResult
    private func saveKeyToKeychain(showStatus: Bool) -> Bool {
        let providerID = settingsStore.settings.defaultAIProviderID
        let trimmed = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if trimmed.isEmpty {
                if hasStoredAPIKey && !hasLoadedPlaintextKey {
                    if showStatus {
                        isErrorStatus = false
                        statusMessage = L10n.text(
                            "当前钥匙串密钥保持不变（如需删除请点击输入框右侧清除按钮）。",
                            "Existing Keychain key kept unchanged (use the trash button to remove it).",
                            language: lang
                        )
                    }
                    return true
                }
                try coordinator.keychainStore.delete(for: .aiProviderAPIKey(providerID: providerID))
                hasStoredAPIKey = false
                hasLoadedPlaintextKey = false
                if showStatus {
                    isErrorStatus = false
                    statusMessage = L10n.text(
                        "已清空该服务商的钥匙串密钥（本地端点可留空）。",
                        "Cleared Keychain key for this provider (optional for local endpoints).",
                        language: lang
                    )
                }
            } else {
                try coordinator.keychainStore.save(trimmed, for: .aiProviderAPIKey(providerID: providerID))
                hasStoredAPIKey = true
                hasLoadedPlaintextKey = true
                if showStatus {
                    isErrorStatus = false
                    statusMessage = L10n.text(
                        "已加密保存至 macOS 钥匙串（Security.framework）。",
                        "Saved securely to macOS Keychain (Security.framework).",
                        language: lang
                    )
                }
            }
            return true
        } catch {
            AppLogger.core.error("Failed saving AI API key to Keychain: \(error.localizedDescription, privacy: .public)")
            isErrorStatus = true
            statusMessage = L10n.text("钥匙串保存失败：\(error.localizedDescription)", "Keychain save failed: \(error.localizedDescription)", language: lang)
            return false
        }
    }

    private func fetchModelsNow() {
        if !apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard saveKeyToKeychain(showStatus: false) else { return }
        }
        fetchGeneration &+= 1
        let runGen = fetchGeneration
        isFetchingModels = true
        statusMessage = nil
        let kind = currentProviderKind
        let baseURL = settingsStore.settings.customAIBaseURL
        let currentLang = lang

        Task {
            defer {
                if fetchGeneration == runGen {
                    isFetchingModels = false
                }
            }
            do {
                let modelInfos = try await coordinator.aiService.fetchModelInfos(provider: kind, baseURL: baseURL)
                guard fetchGeneration == runGen, currentProviderKind == kind else { return }
                fetchedModelInfos = modelInfos
                if settingsStore.settings.defaultAIModelName.isEmpty, let first = modelInfos.first?.id {
                    settingsStore.settings.defaultAIModelName = first
                    settingsStore.settings.providerDefaultModels[kind.rawValue] = first
                }
                isErrorStatus = false
                statusMessage = L10n.text(
                    "成功拉取 \(modelInfos.count) 个可用模型（点击右侧下拉按钮可搜索选择）。",
                    "Fetched \(modelInfos.count) models (click the dropdown button to search and pick).",
                    language: currentLang
                )
            } catch {
                guard fetchGeneration == runGen, currentProviderKind == kind else { return }
                isErrorStatus = true
                statusMessage = L10n.text("拉取模型失败：\(error.localizedDescription)", "Failed to fetch models: \(error.localizedDescription)", language: currentLang)
            }
        }
    }

    private func testConnectionNow() {
        if !apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard saveKeyToKeychain(showStatus: false) else { return }
        }
        testGeneration &+= 1
        let runGen = testGeneration
        isTestingConnection = true
        statusMessage = nil
        let kind = currentProviderKind
        let baseURL = settingsStore.settings.customAIBaseURL
        let model = settingsStore.settings.defaultAIModelName

        Task {
            defer {
                if testGeneration == runGen {
                    isTestingConnection = false
                }
            }
            do {
                let msg = try await coordinator.aiService.testConnection(
                    provider: kind,
                    baseURL: baseURL,
                    modelName: model
                )
                guard testGeneration == runGen, currentProviderKind == kind else { return }
                isErrorStatus = false
                statusMessage = msg
            } catch {
                guard testGeneration == runGen, currentProviderKind == kind else { return }
                isErrorStatus = true
                statusMessage = error.localizedDescription
            }
        }
    }
}
