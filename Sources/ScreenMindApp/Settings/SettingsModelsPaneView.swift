import AIEngine
import ScreenMindCore
import SwiftUI

/// Upgraded Models settings pane with per-provider Base URL & model isolation,
/// live `/v1/models` fetching, real connection testing, and explicit Keychain error handling.
struct SettingsModelsPaneView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var apiKeyInput = ""
    @State private var showAPIKey = false
    @State private var fetchedModelInfos: [AIModelInfo] = []
    @State private var showModelPopover = false
    @State private var isFetchingModels = false
    @State private var isTestingConnection = false
    @State private var statusMessage: String?
    @State private var isErrorStatus = false

    private var palette: ThemePalette {
        settingsStore.settings.theme.palette
    }

    private var language: AppLanguage {
        settingsStore.settings.language
    }

    private var currentProviderKind: AIProviderKind {
        AIProviderKind(rawValue: settingsStore.settings.defaultAIProviderID) ?? .openAICompatible
    }

    private var providerPickerBinding: Binding<String> {
        Binding(
            get: { settingsStore.settings.defaultAIProviderID },
            set: { newProviderID in
                settingsStore.settings.switchActiveProvider(to: newProviderID)
                loadKeychainForCurrentProvider()
                fetchedModelInfos = []
                showModelPopover = false
                statusMessage = nil
            }
        )
    }

    private var modelPlaceholder: String {
        #if DEBUG
        return "例如 openai/gpt-4o 或 gpt-4o"
        #else
        return "输入模型 ID（如 gpt-4o / claude-3-7-sonnet）"
        #endif
    }

    private var baseURLHint: String {
        #if DEBUG
        return "例：http://127.0.0.1:8000/v1 或 https://api.openai.com/v1"
        #else
        return "例：https://api.openai.com/v1 或本地 Ollama/LM Studio 地址"
        #endif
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
                        Text("各服务商独立记住各自的 Base URL、模型与 Keychain 密钥").font(.system(size: 11.2)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: providerPickerBinding) {
                        ForEach(AIProviderKind.allCases) { kind in
                            Text(kind.displayName).tag(kind.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 224)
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
                        TextField(modelPlaceholder, text: $settingsStore.settings.defaultAIModelName)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 192)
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
                                            : Color(hex: palette.textSecondaryHex)
                                    )
                                    .rotationEffect(.degrees(showModelPopover ? 180 : 0))
                                    .animation(.easeInOut(duration: 0.16), value: showModelPopover)
                                    .frame(width: 26, height: 22)
                                    .background(
                                        showModelPopover
                                            ? Color(hex: palette.accentSoftHex).opacity(0.75)
                                            : Color(hex: palette.bgCanvasHex)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(
                                                showModelPopover
                                                    ? Color(hex: palette.accentPrimaryHex).opacity(0.45)
                                                    : Color.black.opacity(0.10),
                                                lineWidth: 1
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .darkTooltip(L10n.text("搜索并选择已拉取的模型", "Search & Select Fetched Model", language: language), edge: .bottom)
                            .popover(isPresented: $showModelPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                                ModelSelectorPopoverView(
                                    models: fetchedModelInfos,
                                    activeModelID: settingsStore.settings.defaultAIModelName,
                                    activeProviderKind: currentProviderKind,
                                    isFetchingModels: isFetchingModels,
                                    palette: palette,
                                    language: language,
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

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("API Key").font(.system(size: 12.8))
                        Text("仅加密存储于 macOS 钥匙串（本地环回端点可留空）")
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
                        Text(baseURLHint)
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
                        _ = saveKeyToKeychain(showStatus: true)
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
            loadKeychainForCurrentProvider()
        }
    }

    private func loadKeychainForCurrentProvider() {
        let providerID = settingsStore.settings.defaultAIProviderID
        do {
            apiKeyInput = try coordinator.keychainStore.read(for: .aiProviderAPIKey(providerID: providerID)) ?? ""
        } catch {
            AppLogger.core.error("Failed reading AI API key from Keychain: \(error.localizedDescription, privacy: .public)")
            apiKeyInput = ""
        }
    }

    @discardableResult
    private func saveKeyToKeychain(showStatus: Bool) -> Bool {
        let providerID = settingsStore.settings.defaultAIProviderID
        let trimmed = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if trimmed.isEmpty {
                try coordinator.keychainStore.delete(for: .aiProviderAPIKey(providerID: providerID))
                if showStatus {
                    isErrorStatus = false
                    statusMessage = "已清空该服务商的钥匙串密钥（本地端点可留空）。"
                }
            } else {
                try coordinator.keychainStore.save(trimmed, for: .aiProviderAPIKey(providerID: providerID))
                if showStatus {
                    isErrorStatus = false
                    statusMessage = "已加密保存至 macOS 钥匙串（Security.framework）。"
                }
            }
            return true
        } catch {
            AppLogger.core.error("Failed saving AI API key to Keychain: \(error.localizedDescription, privacy: .public)")
            isErrorStatus = true
            statusMessage = "钥匙串保存失败：\(error.localizedDescription)"
            return false
        }
    }

    private func fetchModelsNow() {
        if !apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard saveKeyToKeychain(showStatus: false) else { return }
        }
        isFetchingModels = true
        statusMessage = nil
        let kind = currentProviderKind
        let baseURL = settingsStore.settings.customAIBaseURL

        Task {
            defer { isFetchingModels = false }
            do {
                let modelInfos = try await coordinator.aiService.fetchModelInfos(provider: kind, baseURL: baseURL)
                fetchedModelInfos = modelInfos
                if settingsStore.settings.defaultAIModelName.isEmpty, let first = modelInfos.first?.id {
                    settingsStore.settings.defaultAIModelName = first
                    settingsStore.settings.providerDefaultModels[kind.rawValue] = first
                }
                isErrorStatus = false
                statusMessage = "成功拉取 \(modelInfos.count) 个可用模型（点击右侧下拉按钮可搜索选择）。"
            } catch {
                isErrorStatus = true
                statusMessage = "拉取模型失败：\(error.localizedDescription)"
            }
        }
    }

    private func testConnectionNow() {
        if !apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard saveKeyToKeychain(showStatus: false) else { return }
        }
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
