import AIEngine
import AppKit
import AVFoundation
import CaptureEngine
import Foundation
import OCREngine
import ScreenMindCore
import ScreenMindStorage
import SwiftUI
import UniformTypeIdentifiers

enum OCRTextViewMode: String, CaseIterable, Identifiable {
    case plainText
    case markdown
    case code

    var id: String { rawValue }
}

enum SplitRightPaneMode: String, CaseIterable, Identifiable {
    case aiChat
    case translation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aiChat: "AI 问答"
        case .translation: "翻译对照"
        }
    }

    var symbolName: String {
        switch self {
        case .aiChat: "sparkles"
        case .translation: "character.book.closed"
        }
    }
}

struct ChatDisplayToolCall: Identifiable, Equatable {
    let id: String
    let serverName: String
    let toolName: String
    let isMutating: Bool
    var status: Status
    var resultSummary: String?

    enum Status: Equatable {
        case running
        case awaitingApproval
        case completed
        case denied
        case failed
    }
}

struct ChatDisplayMessage: Identifiable, Equatable {
    let id: UUID
    let role: AIMessageRole
    var content: String
    var reasoningContent: String
    var citations: [SearchCitation]
    var toolCalls: [ChatDisplayToolCall]
    var isStreaming: Bool
    var errorMessage: String?
    let createdAt: Date

    init(
        id: UUID = UUID(),
        role: AIMessageRole,
        content: String,
        reasoningContent: String = "",
        citations: [SearchCitation] = [],
        toolCalls: [ChatDisplayToolCall] = [],
        isStreaming: Bool = false,
        errorMessage: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.reasoningContent = reasoningContent
        self.citations = citations
        self.toolCalls = toolCalls
        self.isStreaming = isStreaming
        self.errorMessage = errorMessage
        self.createdAt = createdAt
    }
}

struct ClipboardReferenceSnippet: Identifiable, Equatable {
    let id: UUID
    let sourceAppName: String
    let contentType: String
    let previewText: String
    let fullText: String
    let metaSummary: String
}

struct PendingMCPApproval: Identifiable {
    let id = UUID()
    let request: MCPToolApprovalRequest
    let resolve: (Bool) -> Void
}

/// Unified `@MainActor` state & orchestration view-model for the 1:1 equal-split OCR / AI / Translation workbench.
@MainActor
final class OCRAISplitViewModel: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    private unowned let coordinator: AppCoordinator

    // MARK: - Window & Layout State
    @Published var splitRatio: Double = SplitPaneLayoutMath.defaultRatio
    @Published var rightMode: SplitRightPaneMode = .aiChat
    @Published var isWindowPinned: Bool = false
    @Published var isShowingInlineSettings: Bool = false

    // MARK: - Left OCR Workbench State
    @Published var ocrText: String = ""
    @Published var initialRawOCRText: String = ""
    @Published var selectedOCRText: String = ""
    @Published var textViewMode: OCRTextViewMode = .plainText
    @Published var isLineBreakMerged: Bool = false
    private var preMergeTextSnapshot: String?
    @Published var fontSize: CGFloat = 13.5
    @Published var showFindDrawer: Bool = false
    @Published var findQuery: String = "" {
        didSet { activeFindMatchIndex = 0 }
    }
    @Published var activeFindMatchIndex: Int = 0
    @Published var showOriginalImageDrawer: Bool = false
    @Published var capturedAsset: CapturedImageAsset?
    @Published var capturedPNGData: Data?
    @Published var ocrEngineLabel: String = "Vision"
    @Published var ocrDurationMs: Int = 0
    @Published var detectedLanguageTags: [String] = []
    @Published var isRunningLocalOCR: Bool = false
    @Published var isRunningVLMOCR: Bool = false
    @Published var ocrErrorBanner: String?

    // MARK: - TTS State
    @Published var isSpeakingLeft: Bool = false
    @Published var isSpeakingTranslation: Bool = false
    private let speechSynthesizer = AVSpeechSynthesizer()

    // MARK: - Right AI Chat State
    @Published var activeProviderKind: AIProviderKind = .openAICompatible
    @Published var activeModelName: String = ""
    @Published var availableModels: [String] = []
    @Published var isFetchingModels: Bool = false
    @Published var webSearchEnabled: Bool = false
    @Published var webSearchBackend: WebSearchBackend = .tavily
    @Published var mcpEnabledServers: Set<String> = []
    @Published var mcpConfigs: [MCPServerConfig] = []
    @Published var mcpConnectionStates: [String: MCPServerConnectionState] = [:]

    @Published var currentConversationID: UUID?
    @Published var conversations: [AIConversationRecord] = []
    @Published var messages: [ChatDisplayMessage] = []
    @Published var composerText: String = ""
    @Published var attachedClipboardSnippets: [ClipboardReferenceSnippet] = []
    @Published var recentClipboardItems: [ClipboardReferenceSnippet] = []
    @Published var quickPrompts: [AIPromptTemplate] = []
    @Published var isStreamingChat: Bool = false
    @Published var activeStatusHint: String?
    @Published var pendingApproval: PendingMCPApproval?

    // MARK: - Right Translation State
    @Published var translationSourceLanguage: String = "自动检测"
    @Published var translationTargetLanguage: String = "简体中文"
    @Published var translationStyle: TranslationStyle = .technical
    @Published var translatedText: String = ""
    @Published var isTranslating: Bool = false
    @Published var translationError: String?

    // MARK: - Active Streaming Tasks
    private var chatTask: Task<Void, Never>?
    private var vlmTask: Task<Void, Never>?
    private var translationTask: Task<Void, Never>?

    var onRequestRecaptureOCR: (() -> Void)?
    var onRequestOpenSuperClipboard: (() -> Void)?
    var onPinnedStateChanged: ((Bool) -> Void)?
    var onInlineSettingsToggled: ((Bool) -> Void)?

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        super.init()
        self.speechSynthesizer.delegate = self
        syncDefaultsFromSettings()
        Task {
            await bootstrapStoredMetadata()
        }
    }

    var settings: AppSettings {
        coordinator.settingsStore.settings
    }

    var palette: ThemePalette {
        settings.theme.palette
    }

    var findMatchCount: Int {
        SplitPaneLayoutMath.findMatchNSRanges(in: ocrText, query: findQuery).count
    }

    var canRestoreInitialOCRText: Bool {
        !initialRawOCRText.isEmpty && ocrText != initialRawOCRText
    }

    var ocrCharacterCount: Int {
        ocrText.count
    }

    var ocrLineCount: Int {
        ocrText.isEmpty ? 0 : ocrText.split(separator: "\n", omittingEmptySubsequences: false).count
    }

    var statusBarSummary: String {
        var parts: [String] = []
        if ocrDurationMs > 0 {
            let durationText = ocrDurationMs >= 1000
                ? String(format: "%.1fs", Double(ocrDurationMs) / 1000.0)
                : "\(ocrDurationMs)ms"
            parts.append("\(ocrEngineLabel) · \(durationText)")
        } else {
            parts.append(ocrEngineLabel)
        }
        if !detectedLanguageTags.isEmpty {
            parts.append(detectedLanguageTags.joined(separator: " / "))
        }
        parts.append("\(ocrCharacterCount) 字符 · \(ocrLineCount) 行")
        return parts.joined(separator: "  ·  ")
    }

    // MARK: - Initialization & Session Loading

    func syncDefaultsFromSettings() {
        let s = settings
        if s.rememberWindowGeometry {
            splitRatio = SplitPaneLayoutMath.clampedRatio(s.splitWindowRatio, totalWidth: CGFloat(s.splitWindowWidth))
        }
        activeProviderKind = AIProviderKind(rawValue: s.defaultAIProviderID) ?? .openAICompatible
        activeModelName = s.resolvedModelName(for: activeProviderKind.rawValue)
        if !activeModelName.isEmpty && !availableModels.contains(activeModelName) {
            availableModels = [activeModelName]
        }
        webSearchEnabled = s.aiWebSearchEnabledByDefault
        webSearchBackend = WebSearchBackend.fromSettingLabel(s.defaultAISearchBackend)
        mcpEnabledServers = Set(s.enabledMCPServerNames)
        translationSourceLanguage = s.defaultTranslateSourceLanguage
        translationTargetLanguage = s.defaultTranslateTarget
        translationStyle = TranslationStyle.from(settingValue: s.defaultTranslateStyle)
    }

    func bootstrapStoredMetadata() async {
        do {
            try await coordinator.storage.initializeSchema()
            quickPrompts = try await coordinator.storage.listPrompts()
            conversations = try await coordinator.storage.listConversations(limit: 30)
        } catch {
            AppLogger.storage.error("Failed loading AI metadata: \(error.localizedDescription, privacy: .public)")
        }
        await refreshMCPServers()
        await refreshRecentClipboardItems()
        await refreshAvailableModelsSilently()
    }

    func loadCaptureAndOCR(
        asset: CapturedImageAsset,
        ocrResult: OCRResult?,
        initialRightMode: SplitRightPaneMode = .aiChat,
        autoPrompt: String? = nil,
        prefilledMessages: [ChatDisplayMessage]? = nil
    ) {
        stopAllTasks()
        self.capturedAsset = asset
        self.capturedPNGData = asset.pngData()
        self.rightMode = initialRightMode
        self.isShowingInlineSettings = false
        self.ocrErrorBanner = nil
        self.translationError = nil
        self.translatedText = ""
        self.currentConversationID = nil
        self.messages = prefilledMessages ?? []

        if let ocrResult {
            applyOCRResult(ocrResult)
        } else {
            self.ocrText = ""
            self.initialRawOCRText = ""
            self.isRunningLocalOCR = true
            Task {
                await runLocalOCRForCurrentImage()
            }
        }

        if let autoPrompt, !autoPrompt.isEmpty {
            composerText = autoPrompt
            sendCurrentComposerMessage()
        }
    }

    func applyOCRResult(_ result: OCRResult) {
        ocrEngineLabel = result.usedAIEnhancement ? "VLM 视觉增强" : "Vision"
        ocrDurationMs = result.durationMilliseconds
        detectedLanguageTags = result.detectedLanguageDisplayTags
        initialRawOCRText = result.text
        preMergeTextSnapshot = nil
        isLineBreakMerged = false

        if !result.usedAIEnhancement && settings.mergeOCRLineBreaksByDefault {
            preMergeTextSnapshot = result.text
            ocrText = OCRTextProcessor.mergeParagraphLineBreaks(result.text)
            isLineBreakMerged = true
        } else {
            ocrText = result.text
        }
        isRunningLocalOCR = false
    }

    private func runLocalOCRForCurrentImage() async {
        guard let pngData = capturedPNGData else {
            isRunningLocalOCR = false
            return
        }
        do {
            let result = try await coordinator.ocrService.recognizeLocal(imageData: pngData)
            applyOCRResult(result)
            if settings.autoCopyAfterOCR && !result.text.isEmpty {
                copyTextToSystemPasteboard(ocrText, showToast: false)
                await coordinator.clipboardService.ingestCapturedText(ocrText, sourceAppName: AppConstants.appName)
            }
        } catch {
            isRunningLocalOCR = false
            ocrErrorBanner = error.localizedDescription
        }
    }

    // MARK: - Window Chrome Controls

    func persistSplitRatio(_ ratio: Double, windowWidth: CGFloat) {
        let clamped = SplitPaneLayoutMath.clampedRatio(ratio, totalWidth: windowWidth)
        splitRatio = clamped
        if settings.rememberWindowGeometry {
            coordinator.settingsStore.settings.splitWindowRatio = clamped
        }
    }

    func toggleWindowPinned() {
        isWindowPinned.toggle()
        onPinnedStateChanged?(isWindowPinned)
    }

    func toggleInlineSettings() {
        isShowingInlineSettings.toggle()
        onInlineSettingsToggled?(isShowingInlineSettings)
    }

    // MARK: - Left OCR Toolbar Actions

    func toggleMergeLineBreaks() {
        if isLineBreakMerged, let snapshot = preMergeTextSnapshot {
            ocrText = snapshot
            preMergeTextSnapshot = nil
            isLineBreakMerged = false
            ToastHUD.shared.show("已恢复原始换行", systemImage: "arrow.uturn.backward", palette: palette)
        } else {
            preMergeTextSnapshot = ocrText
            ocrText = OCRTextProcessor.mergeParagraphLineBreaks(ocrText)
            isLineBreakMerged = true
            ToastHUD.shared.show("已智能合并段落断行", systemImage: "text.alignleft", palette: palette)
        }
    }

    func cleanExtraWhitespace() {
        ocrText = OCRTextProcessor.cleanExtraWhitespace(ocrText)
        ToastHUD.shared.show("已清理多余空格", systemImage: "wand.and.rays", palette: palette)
    }

    func cycleFontSize() {
        let sizes: [CGFloat] = [13.5, 15.0, 17.0]
        if let idx = sizes.firstIndex(where: { abs($0 - fontSize) < 0.1 }) {
            fontSize = sizes[(idx + 1) % sizes.count]
        } else {
            fontSize = sizes[0]
        }
    }

    func toggleSpeakLeftOCR() {
        if isSpeakingLeft {
            speechSynthesizer.stopSpeaking(at: .immediate)
            isSpeakingLeft = false
            return
        }
        let textToSpeak = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !textToSpeak.isEmpty else { return }
        speechSynthesizer.stopSpeaking(at: .immediate)
        isSpeakingTranslation = false
        let utterance = AVSpeechUtterance(string: textToSpeak)
        speechSynthesizer.speak(utterance)
        isSpeakingLeft = true
    }

    func toggleSpeakTranslation() {
        if isSpeakingTranslation {
            speechSynthesizer.stopSpeaking(at: .immediate)
            isSpeakingTranslation = false
            return
        }
        let textToSpeak = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !textToSpeak.isEmpty else { return }
        speechSynthesizer.stopSpeaking(at: .immediate)
        isSpeakingLeft = false
        let utterance = AVSpeechUtterance(string: textToSpeak)
        speechSynthesizer.speak(utterance)
        isSpeakingTranslation = true
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.isSpeakingLeft = false
            self?.isSpeakingTranslation = false
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.isSpeakingLeft = false
            self?.isSpeakingTranslation = false
        }
    }

    func navigateFindMatch(delta: Int) {
        let count = findMatchCount
        guard count > 0 else { return }
        activeFindMatchIndex = (activeFindMatchIndex + delta + count) % count
    }

    func currentSearchKeyword() -> String {
        OCRTextProcessor.extractSearchKeyword(selectedText: selectedOCRText, fullText: ocrText)
    }

    func openBuiltInSearch(_ engine: BuiltInSearchEngine) {
        let query = currentSearchKeyword()
        guard let url = OCRTextProcessor.buildSearchURL(query: query, engine: engine) else {
            ToastHUD.shared.show("无可搜索关键词", systemImage: "magnifyingglass", palette: palette)
            return
        }
        NSWorkspace.shared.open(url)
    }

    func openCustomSearch(_ template: CustomSearchEngineTemplate) {
        let query = currentSearchKeyword()
        guard let url = OCRTextProcessor.buildSearchURL(query: query, customEngine: template) else {
            ToastHUD.shared.show("自定义搜索模板格式无效", systemImage: "exclamationmark.triangle", palette: palette)
            return
        }
        NSWorkspace.shared.open(url)
    }

    func copyAllOCRText() {
        copyTextToSystemPasteboard(ocrText, showToast: true)
        Task {
            await coordinator.clipboardService.ingestCapturedText(ocrText, sourceAppName: AppConstants.appName)
            await refreshRecentClipboardItems()
        }
    }

    func restoreInitialOCRText() {
        guard !initialRawOCRText.isEmpty else { return }
        ocrText = initialRawOCRText
        isLineBreakMerged = false
        preMergeTextSnapshot = nil
        ToastHUD.shared.show("已还原初始识别原文", systemImage: "arrow.uturn.backward", palette: palette)
    }

    func sendToRightTranslation() {
        rightMode = .translation
        triggerTranslation()
    }

    func sendToRightAIChat() {
        rightMode = .aiChat
        if composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            composerText = "请帮我梳理并解释左侧这段内容的核心信息。"
        }
    }

    func exportOCRText(fileExtension: String, overrideMode: ExportSaveMode?) {
        let ext = fileExtension == "txt" ? "txt" : "md"
        let utType: UTType = ext == "txt" ? .plainText : (UTType(filenameExtension: "md") ?? .plainText)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let suggested = "ScreenMind-OCR-\(formatter.string(from: Date())).\(ext)"

        do {
            guard let targetURL = try coordinator.exportManager.resolveExportFileURL(
                category: .ocrText,
                suggestedFileName: suggested,
                allowedContentTypes: [utType],
                settings: settings,
                overrideMode: overrideMode
            ) else {
                return
            }
            try ocrText.write(to: targetURL, atomically: true, encoding: .utf8)
            ToastHUD.shared.show("已导出 \(targetURL.lastPathComponent)", systemImage: "square.and.arrow.down", palette: palette)
        } catch {
            ToastHUD.shared.show("导出失败：\(error.localizedDescription)", systemImage: "exclamationmark.triangle", palette: palette)
        }
    }

    // MARK: - VLM Visual Enhancement

    func runVLMVisualEnhance() {
        guard let pngData = capturedPNGData else {
            ToastHUD.shared.show("当前无原始截图可供 VLM 精校", systemImage: "photo", palette: palette)
            return
        }
        vlmTask?.cancel()
        ocrErrorBanner = nil
        isRunningVLMOCR = true
        let start = Date()
        let vlmModel = settings.defaultVLMModelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? activeModelName
            : settings.defaultVLMModelName
        let config = currentProviderConfig(overrideModel: vlmModel)

        vlmTask = Task { [weak self] in
            guard let self else { return }
            var accumulated = ""
            do {
                let stream = coordinator.aiService.streamVLMOCR(imagePNGData: pngData, config: config)
                for try await event in stream {
                    try Task.checkCancellation()
                    if case let .textDelta(delta) = event {
                        accumulated += delta
                        self.ocrText = accumulated
                    }
                }
                let elapsedMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
                self.ocrEngineLabel = "VLM · \(vlmModel)"
                self.ocrDurationMs = elapsedMs
                self.textViewMode = .markdown
                self.isRunningVLMOCR = false
                if self.settings.autoCopyAfterOCR && !accumulated.isEmpty {
                    self.copyTextToSystemPasteboard(accumulated, showToast: false)
                }
                ToastHUD.shared.show("VLM 视觉增强识别完成", systemImage: "sparkles", palette: self.palette)
            } catch is CancellationError {
                self.isRunningVLMOCR = false
            } catch {
                self.isRunningVLMOCR = false
                self.ocrErrorBanner = error.localizedDescription
            }
        }
    }

    // MARK: - Right AI Chat & Pi AgentLoop

    func currentProviderConfig(overrideModel: String? = nil) -> AIProviderConfig {
        let model = (overrideModel ?? activeModelName).trimmingCharacters(in: .whitespacesAndNewlines)
        let baseURL = settings.resolvedBaseURL(for: activeProviderKind.rawValue)
        return AIProviderConfig(
            kind: activeProviderKind,
            baseURL: baseURL,
            modelName: model
        )
    }

    func switchProvider(_ kind: AIProviderKind) {
        activeProviderKind = kind
        activeModelName = settings.resolvedModelName(for: kind.rawValue)
        coordinator.settingsStore.settings.defaultAIProviderID = kind.rawValue
        availableModels = activeModelName.isEmpty ? [] : [activeModelName]
        Task {
            await refreshAvailableModelsSilently()
        }
    }

    func selectModel(_ model: String) {
        activeModelName = model
        coordinator.settingsStore.settings.defaultAIModelName = model
        coordinator.settingsStore.settings.providerDefaultModels[activeProviderKind.rawValue] = model
    }

    func refreshAvailableModelsSilently() async {
        let baseURL = settings.resolvedBaseURL(for: activeProviderKind.rawValue)
        guard !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || activeProviderKind != .openAICompatible else {
            return
        }
        isFetchingModels = true
        defer { isFetchingModels = false }
        do {
            let fetched = try await coordinator.aiService.fetchModels(provider: activeProviderKind, baseURL: baseURL)
            if !fetched.isEmpty {
                availableModels = fetched
                if activeModelName.isEmpty || !fetched.contains(activeModelName) {
                    if activeModelName.isEmpty {
                        activeModelName = fetched[0]
                    } else if !availableModels.contains(activeModelName) {
                        availableModels.insert(activeModelName, at: 0)
                    }
                }
            }
        } catch {
            AppLogger.ai.debug("Model refresh skipped/failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func refreshMCPServers() async {
        do {
            mcpConfigs = try await coordinator.aiService.mcpManager.loadConfigs()
            mcpConnectionStates = await coordinator.aiService.mcpManager.allConnectionStates()
        } catch {
            AppLogger.ai.error("Failed loading MCP configs: \(error.localizedDescription, privacy: .public)")
        }
    }

    func toggleMCPServerForSession(_ serverName: String) {
        if mcpEnabledServers.contains(serverName) {
            mcpEnabledServers.remove(serverName)
        } else {
            mcpEnabledServers.insert(serverName)
            Task {
                do {
                    _ = try await coordinator.aiService.mcpManager.connect(serverName: serverName)
                    mcpConnectionStates = await coordinator.aiService.mcpManager.allConnectionStates()
                } catch {
                    mcpConnectionStates = await coordinator.aiService.mcpManager.allConnectionStates()
                    ToastHUD.shared.show("MCP 连接失败：\(error.localizedDescription)", systemImage: "exclamationmark.triangle", palette: palette)
                }
            }
        }
        coordinator.settingsStore.settings.enabledMCPServerNames = Array(mcpEnabledServers).sorted()
    }

    func refreshRecentClipboardItems() async {
        var snippets: [ClipboardReferenceSnippet] = []
        if let stored = try? await coordinator.storage.recentClipboard(limit: 5) {
            for record in stored {
                let full = record.textContent ?? record.ocrText ?? record.metaSummary
                guard !full.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                snippets.append(
                    ClipboardReferenceSnippet(
                        id: record.id,
                        sourceAppName: record.sourceAppName.isEmpty ? "剪贴板" : record.sourceAppName,
                        contentType: record.contentType,
                        previewText: String(full.replacingOccurrences(of: "\n", with: " ").prefix(84)),
                        fullText: full,
                        metaSummary: record.metaSummary
                    )
                )
            }
        }

        // Also surface current macOS pasteboard text if not already represented (bridges before Sub-PRD 04 poller)
        if let liveString = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !liveString.isEmpty,
           !snippets.contains(where: { $0.fullText.trimmingCharacters(in: .whitespacesAndNewlines) == liveString }) {
            snippets.insert(
                ClipboardReferenceSnippet(
                    id: UUID(),
                    sourceAppName: "当前剪贴板",
                    contentType: "text",
                    previewText: String(liveString.replacingOccurrences(of: "\n", with: " ").prefix(84)),
                    fullText: liveString,
                    metaSummary: "\(liveString.count) 字符"
                ),
                at: 0
            )
        }

        recentClipboardItems = Array(snippets.prefix(5))
    }

    func attachClipboardSnippet(_ snippet: ClipboardReferenceSnippet) {
        guard !attachedClipboardSnippets.contains(where: { $0.id == snippet.id }) else { return }
        attachedClipboardSnippets.append(snippet)
    }

    func removeClipboardSnippet(_ id: UUID) {
        attachedClipboardSnippets.removeAll { $0.id == id }
    }

    func sendQuickPrompt(_ prompt: AIPromptTemplate) {
        rightMode = .aiChat
        composerText = prompt.promptBody
        sendCurrentComposerMessage()
    }

    func sendCurrentComposerMessage() {
        let prompt = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        composerText = ""
        let snippets = attachedClipboardSnippets
        attachedClipboardSnippets.removeAll()
        sendChatTurn(userPrompt: prompt, clipboardSnippets: snippets.map(\.fullText))
    }

    func sendChatTurn(userPrompt: String, clipboardSnippets: [String] = []) {
        chatTask?.cancel()
        let config = currentProviderConfig()
        guard !config.modelName.isEmpty else {
            let errMsg = ChatDisplayMessage(
                role: .assistant,
                content: "",
                errorMessage: "请先在右上角「偏好设置 → 大模型」配置默认模型名称（如 openai/gpt-4o）与 Base URL。"
            )
            messages.append(ChatDisplayMessage(role: .user, content: userPrompt))
            messages.append(errMsg)
            return
        }

        let userDisplay = ChatDisplayMessage(role: .user, content: userPrompt)
        let assistantID = UUID()
        let assistantDisplay = ChatDisplayMessage(id: assistantID, role: .assistant, content: "", isStreaming: true)
        messages.append(userDisplay)
        messages.append(assistantDisplay)

        let historyForModel: [AIMessage] = messages
            .filter { $0.id != assistantID && ($0.role == .user || $0.role == .assistant) && !$0.content.isEmpty }
            .map { AIMessage(role: $0.role, content: $0.content) }

        let contextInput = AgentContextInput(
            ocrText: ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : ocrText,
            imagePNGData: capturedPNGData,
            clipboardSnippets: clipboardSnippets,
            webSearchEnabled: webSearchEnabled,
            webSearchBackend: webSearchBackend,
            searxngBaseURL: settings.searxngBaseURL,
            includeCitations: settings.includeSearchCitations,
            enabledMCPServers: Array(mcpEnabledServers),
            confirmBeforeWriteMCPTool: settings.confirmBeforeWriteMCPTool
        )

        isStreamingChat = true
        activeStatusHint = webSearchEnabled ? "正在联网检索…" : "正在思考…"

        chatTask = Task { [weak self] in
            guard let self else { return }
            let conversationID = await self.ensurePersistedConversation(initialTitle: userPrompt, config: config)
            await self.persistUserMessage(conversationID: conversationID, content: userPrompt, includeImage: self.messages.count <= 2)

            // Auto-connect any enabled MCP servers before running loop
            for serverName in contextInput.enabledMCPServers {
                let state = await self.coordinator.aiService.mcpManager.connectionState(for: serverName)
                if case .connected = state { continue }
                _ = try? await self.coordinator.aiService.mcpManager.connect(serverName: serverName)
            }
            self.mcpConnectionStates = await self.coordinator.aiService.mcpManager.allConnectionStates()

            let approvalGate: ToolApprovalGate = { [weak self] request in
                guard let self else { return false }
                return await self.requestUserToolApproval(request)
            }

            var finalText = ""
            var finalReasoning = ""
            var finalCitations: [SearchCitation] = []

            do {
                let stream = self.coordinator.aiService.runAgentChat(
                    config: config,
                    messages: historyForModel,
                    context: contextInput,
                    approvalGate: approvalGate
                )

                for try await event in stream {
                    try Task.checkCancellation()
                    switch event {
                    case .agentStart:
                        break
                    case let .turnStart(turn):
                        if turn > 1 {
                            self.activeStatusHint = "正在汇总工具结果（第 \(turn) 轮）…"
                        }
                    case let .webSearchStart(_, backend):
                        self.activeStatusHint = "正在通过 \(backend.displayName) 检索…"
                    case let .webSearchCompleted(citations):
                        finalCitations = citations
                        self.updateAssistantMessage(id: assistantID) { msg in
                            msg.citations = citations
                        }
                        self.activeStatusHint = citations.isEmpty ? "正在生成回答…" : "已检索 \(citations.count) 条参考来源…"
                    case let .reasoningDelta(delta):
                        finalReasoning += delta
                        self.activeStatusHint = "模型深度思考中…"
                        self.updateAssistantMessage(id: assistantID) { msg in
                            msg.reasoningContent += delta
                        }
                    case let .textDelta(delta):
                        finalText += delta
                        self.activeStatusHint = nil
                        self.updateAssistantMessage(id: assistantID) { msg in
                            msg.content += delta
                        }
                    case let .toolCallRequested(serverName, toolCall, isMutating):
                        self.activeStatusHint = "调用 MCP 工具：\(serverName)/\(toolCall.name)…"
                        self.updateAssistantMessage(id: assistantID) { msg in
                            msg.toolCalls.append(
                                ChatDisplayToolCall(
                                    id: toolCall.id,
                                    serverName: serverName,
                                    toolName: toolCall.name,
                                    isMutating: isMutating,
                                    status: isMutating && contextInput.confirmBeforeWriteMCPTool ? .awaitingApproval : .running
                                )
                            )
                        }
                    case .toolApprovalRequired:
                        self.activeStatusHint = "等待用户确认写入类 MCP 工具…"
                    case let .toolExecutionFinished(_, toolCallID, _, result):
                        self.updateAssistantMessage(id: assistantID) { msg in
                            if let idx = msg.toolCalls.firstIndex(where: { $0.id == toolCallID }) {
                                if result.isError && result.content.localizedCaseInsensitiveContains("denied") {
                                    msg.toolCalls[idx].status = .denied
                                } else {
                                    msg.toolCalls[idx].status = result.isError ? .failed : .completed
                                }
                                msg.toolCalls[idx].resultSummary = String(result.content.prefix(160))
                            }
                        }
                    case .turnEnd:
                        break
                    case let .agentEnd(endText, endReasoning, endCitations):
                        if !endText.isEmpty { finalText = endText }
                        if !endReasoning.isEmpty { finalReasoning = endReasoning }
                        if !endCitations.isEmpty { finalCitations = endCitations }
                    }
                }

                self.updateAssistantMessage(id: assistantID) { msg in
                    msg.isStreaming = false
                    if msg.content.isEmpty && !finalText.isEmpty {
                        msg.content = finalText
                    }
                    msg.citations = finalCitations
                }
                self.isStreamingChat = false
                self.activeStatusHint = nil

                await self.persistAssistantMessage(
                    conversationID: conversationID,
                    content: finalText,
                    reasoning: finalReasoning.isEmpty ? nil : finalReasoning,
                    citations: finalCitations
                )
            } catch is CancellationError {
                self.updateAssistantMessage(id: assistantID) { msg in
                    msg.isStreaming = false
                    if msg.content.isEmpty {
                        msg.content = "（已停止生成）"
                    }
                }
                self.isStreamingChat = false
                self.activeStatusHint = nil
            } catch {
                self.updateAssistantMessage(id: assistantID) { msg in
                    msg.isStreaming = false
                    msg.errorMessage = error.localizedDescription
                }
                self.isStreamingChat = false
                self.activeStatusHint = nil
            }
        }
    }

    func stopStreamingChat() {
        chatTask?.cancel()
        chatTask = nil
        if let pending = pendingApproval {
            pendingApproval = nil
            pending.resolve(false)
        }
        isStreamingChat = false
        activeStatusHint = nil
    }

    func regenerateLastReply() {
        guard !isStreamingChat else { return }
        guard let lastUserIndex = messages.lastIndex(where: { $0.role == .user }) else { return }
        let lastUserPrompt = messages[lastUserIndex].content
        messages = Array(messages.prefix(lastUserIndex))
        sendChatTurn(userPrompt: lastUserPrompt)
    }

    func clearConversation() {
        stopStreamingChat()
        messages.removeAll()
        currentConversationID = nil
        attachedClipboardSnippets.removeAll()
    }

    func copyLatestAssistantReply() {
        guard let latest = messages.last(where: { $0.role == .assistant && !$0.content.isEmpty }) else {
            ToastHUD.shared.show("暂无可复制的 AI 回答", systemImage: "doc.on.doc", palette: palette)
            return
        }
        copyTextToSystemPasteboard(latest.content, showToast: true)
    }

    func loadSavedConversation(_ conversation: AIConversationRecord) {
        stopStreamingChat()
        currentConversationID = conversation.id
        Task {
            do {
                let stored = try await coordinator.storage.fetchMessages(conversationID: conversation.id)
                self.messages = stored.map { rec in
                    let role = AIMessageRole(rawValue: rec.role) ?? .assistant
                    let citations = rec.citations.map {
                        SearchCitation(index: $0.index, title: $0.title, url: $0.url, snippet: $0.snippet)
                    }
                    return ChatDisplayMessage(
                        id: rec.id,
                        role: role,
                        content: rec.content,
                        reasoningContent: rec.reasoningContent ?? "",
                        citations: citations,
                        isStreaming: false,
                        createdAt: rec.createdAt
                    )
                }
            } catch {
                ToastHUD.shared.show("读取历史会话失败：\(error.localizedDescription)", systemImage: "exclamationmark.triangle", palette: palette)
            }
        }
    }

    func deleteSavedConversation(_ conversation: AIConversationRecord) {
        Task {
            try? await coordinator.storage.deleteConversation(id: conversation.id)
            if currentConversationID == conversation.id {
                clearConversation()
            }
            conversations = (try? await coordinator.storage.listConversations(limit: 30)) ?? []
        }
    }

    func upsertQuickPrompt(_ prompt: AIPromptTemplate) {
        Task {
            try? await coordinator.storage.upsertPrompt(prompt)
            quickPrompts = (try? await coordinator.storage.listPrompts()) ?? quickPrompts
        }
    }

    func deleteQuickPrompt(_ prompt: AIPromptTemplate) {
        Task {
            try? await coordinator.storage.deletePrompt(id: prompt.id)
            quickPrompts = (try? await coordinator.storage.listPrompts()) ?? quickPrompts
        }
    }

    // MARK: - Right Translation Actions

    func swapTranslationLanguages() {
        let swapped = TranslationService.swappedLanguages(
            source: translationSourceLanguage,
            target: translationTargetLanguage
        )
        translationSourceLanguage = swapped.source
        translationTargetLanguage = swapped.target
        coordinator.settingsStore.settings.defaultTranslateSourceLanguage = swapped.source
        coordinator.settingsStore.settings.defaultTranslateTarget = swapped.target
    }

    func triggerTranslation() {
        let source = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else {
            translationError = "左侧暂无可翻译原文。"
            return
        }
        translationTask?.cancel()
        translationError = nil
        translatedText = ""
        isTranslating = true

        let config = currentProviderConfig()
        guard !config.modelName.isEmpty else {
            isTranslating = false
            translationError = "请先在「偏好设置 → 大模型」配置默认模型与 Base URL。"
            return
        }

        let srcLang = translationSourceLanguage
        let dstLang = translationTargetLanguage
        let style = translationStyle

        translationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let stream = self.coordinator.aiService.streamTranslate(
                    text: source,
                    sourceLanguage: srcLang,
                    targetLanguage: dstLang,
                    style: style,
                    config: config
                )
                for try await event in stream {
                    try Task.checkCancellation()
                    if case let .textDelta(delta) = event {
                        self.translatedText += delta
                    }
                }
                self.isTranslating = false
            } catch is CancellationError {
                self.isTranslating = false
            } catch {
                self.isTranslating = false
                self.translationError = error.localizedDescription
            }
        }
    }

    func stopTranslation() {
        translationTask?.cancel()
        translationTask = nil
        isTranslating = false
    }

    func copyTranslation() {
        guard !translatedText.isEmpty else { return }
        copyTextToSystemPasteboard(translatedText, showToast: true)
    }

    // MARK: - Helpers & Persistence

    func stopAllTasks() {
        chatTask?.cancel()
        vlmTask?.cancel()
        translationTask?.cancel()
        speechSynthesizer.stopSpeaking(at: .immediate)
        isSpeakingLeft = false
        isSpeakingTranslation = false
        isStreamingChat = false
        isRunningVLMOCR = false
        isTranslating = false
    }

    private func requestUserToolApproval(_ request: MCPToolApprovalRequest) async -> Bool {
        await withCheckedContinuation { continuation in
            self.pendingApproval = PendingMCPApproval(request: request) { [weak self] allowed in
                self?.pendingApproval = nil
                continuation.resume(returning: allowed)
            }
        }
    }

    private func updateAssistantMessage(id: UUID, mutate: (inout ChatDisplayMessage) -> Void) {
        if let idx = messages.firstIndex(where: { $0.id == id }) {
            mutate(&messages[idx])
        }
    }

    private func ensurePersistedConversation(initialTitle: String, config: AIProviderConfig) async -> UUID {
        if let existing = currentConversationID {
            return existing
        }
        let title = String(initialTitle.replacingOccurrences(of: "\n", with: " ").prefix(42))
        let record = AIConversationRecord(
            title: title.isEmpty ? "新对话" : title,
            providerID: config.kind.rawValue,
            modelName: config.modelName
        )
        currentConversationID = record.id
        do {
            try await coordinator.storage.createConversation(record)
            conversations = try await coordinator.storage.listConversations(limit: 30)
        } catch {
            AppLogger.storage.error("Failed creating AI conversation: \(error.localizedDescription, privacy: .public)")
        }
        return record.id
    }

    private func persistUserMessage(conversationID: UUID, content: String, includeImage: Bool) async {
        var attachments: [AIMessageAttachmentMetadata] = []
        if includeImage, let png = capturedPNGData,
           let relPath = try? await coordinator.storage.saveAIMediaImage(pngData: png) {
            attachments.append(
                AIMessageAttachmentMetadata(
                    kind: "image",
                    mediaRelativePath: relPath,
                    label: capturedAsset?.sourceTitle ?? "截图"
                )
            )
        }
        let rec = AIMessageRecord(
            conversationID: conversationID,
            role: "user",
            content: content,
            attachments: attachments
        )
        try? await coordinator.storage.appendMessage(rec)
    }

    private func persistAssistantMessage(
        conversationID: UUID,
        content: String,
        reasoning: String?,
        citations: [SearchCitation]
    ) async {
        let citationRecords = citations.map {
            AICitationRecord(index: $0.index, title: $0.title, url: $0.url, snippet: $0.snippet)
        }
        let rec = AIMessageRecord(
            conversationID: conversationID,
            role: "assistant",
            content: content,
            reasoningContent: reasoning,
            citations: citationRecords
        )
        try? await coordinator.storage.appendMessage(rec)
        conversations = (try? await coordinator.storage.listConversations(limit: 30)) ?? conversations
    }

    private func copyTextToSystemPasteboard(_ text: String, showToast: Bool) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        if showToast {
            ToastHUD.shared.show("已复制到剪贴板", systemImage: "doc.on.doc", palette: palette)
        }
    }
}

extension WebSearchBackend {
    static func fromSettingLabel(_ label: String) -> WebSearchBackend {
        let lower = label.lowercased()
        if lower.contains("perplexity") { return .perplexitySonar }
        if lower.contains("brave") { return .brave }
        if lower.contains("searx") { return .searxng }
        if lower.contains("mcp") { return .mcpSearch }
        return .tavily
    }
}
