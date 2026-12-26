import AIEngine
import AppKit
import AVFoundation
import CaptureEngine
import ClipboardEngine
import Combine
import Foundation
import OCREngine
import ScreenMindCore
import ScreenMindStorage
import SwiftUI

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
        localizedTitle(for: .zhHans)
    }

    func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .aiChat: L10n.text("AI 问答", "AI Chat", language: language)
        case .translation: L10n.text("翻译对照", "Translate", language: language)
        }
    }

    var symbolName: String {
        switch self {
        case .aiChat: "sparkles"
        case .translation: "character.book.closed"
        }
    }
}

enum TranslationEngineOption: String, CaseIterable, Identifiable {
    case llmAccurate
    case fastLite

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .llmAccurate: "大模型精译"
        case .fastLite: "轻量直译"
        }
    }
}

struct ChatDisplayToolCall: Identifiable, Equatable {
    let id: String
    let serverName: String
    let toolName: String
    let isMutating: Bool
    var status: Status
    var argumentsJSON: String = ""
    var resultSummary: String?
    var resultFullContent: String?
    var startedAt: Date = Date()
    var durationMs: Int?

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
    var reasoningStartedAt: Date?
    var reasoningDurationSeconds: TimeInterval?
    var citations: [SearchCitation]
    var toolCalls: [ChatDisplayToolCall]
    var isStreaming: Bool
    var errorMessage: String?
    var usage: AIResponseUsage?
    var completedAt: Date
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
        usage: AIResponseUsage? = nil,
        completedAt: Date? = nil,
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
        self.usage = usage
        self.completedAt = completedAt ?? createdAt
        self.createdAt = createdAt
    }
}

struct ClipboardReferenceSnippet: Identifiable, Equatable {
    let id: UUID
    let sourceAppBundleID: String?
    let sourceAppName: String
    let contentType: String
    let previewText: String
    let fullText: String
    let metaSummary: String
    let thumbnailData: Data?
    let mediaRelativePath: String?
    let isPinned: Bool
    let hasOCRText: Bool

    init(
        id: UUID,
        sourceAppBundleID: String?,
        sourceAppName: String,
        contentType: String,
        previewText: String,
        fullText: String,
        metaSummary: String,
        thumbnailData: Data? = nil,
        mediaRelativePath: String? = nil,
        isPinned: Bool = false,
        hasOCRText: Bool = false
    ) {
        self.id = id
        self.sourceAppBundleID = sourceAppBundleID
        self.sourceAppName = sourceAppName
        self.contentType = contentType
        self.previewText = previewText
        self.fullText = fullText
        self.metaSummary = metaSummary
        self.thumbnailData = thumbnailData
        self.mediaRelativePath = mediaRelativePath
        self.isPinned = isPinned
        self.hasOCRText = hasOCRText
    }

    var isImage: Bool {
        contentType == "image"
    }
}

struct AIDroppedFileAttachment: Identifiable, Equatable {
    let id: UUID
    let fileName: String
    let content: String
    let wasTruncated: Bool

    init(id: UUID = UUID(), fileName: String, content: String, wasTruncated: Bool = false) {
        self.id = id
        self.fileName = fileName
        self.content = content
        self.wasTruncated = wasTruncated
    }
}

/// Idempotent continuation guard for MCP write-tool approval so dismissal/cancellation can never
/// double-resume or leak a `CheckedContinuation`.
@MainActor
final class PendingMCPApproval: Identifiable {
    let id = UUID()
    let request: MCPToolApprovalRequest
    private var resolver: ((Bool) -> Void)?

    init(request: MCPToolApprovalRequest, resolve: @escaping (Bool) -> Void) {
        self.request = request
        self.resolver = resolve
    }

    func resolveOnce(_ allowed: Bool) {
        guard let handler = resolver else { return }
        resolver = nil
        handler(allowed)
    }
}

/// Unified `@MainActor` view-model for the 1:1 equal-split OCR / AI / Translation workbench.
/// Split across `OCRAISplitViewModel.swift` (state & window lifecycle), `+OCR.swift`, and `+AI.swift`.
@MainActor
final class OCRAISplitViewModel: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    unowned let coordinator: AppCoordinator

    // MARK: - Window & Layout State
    @Published var splitRatio: Double = SplitPaneLayoutMath.defaultRatio
    @Published var rightMode: SplitRightPaneMode = .aiChat
    @Published var isRightPaneVisible: Bool = true
    @Published var isWindowPinned: Bool = false
    @Published var isShowingInlineSettings: Bool = false
    @Published var composerFocusTrigger: Int = 0
    @Published var findFocusTrigger: Int = 0

    // MARK: - Left OCR Workbench State
    @Published var ocrText: String = ""
    @Published var initialRawOCRText: String = ""
    @Published var selectedOCRText: String = ""
    @Published var textViewMode: OCRTextViewMode = .plainText
    @Published var isLineBreakMerged: Bool = false
    var preMergeTextSnapshot: String?
    @Published var fontSize: CGFloat = 13.5
    @Published var showFindDrawer: Bool = false
    @Published var findQuery: String = "" {
        didSet { activeFindMatchIndex = 0 }
    }
    @Published var activeFindMatchIndex: Int = 0
    @Published var showOriginalImageDrawer: Bool = true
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
    @Published var speakingMessageID: UUID?
    let speechSynthesizer = AVSpeechSynthesizer()

    // MARK: - Right AI Chat State
    @Published var activeProviderKind: AIProviderKind = .openAICompatible
    @Published var activeModelName: String = ""
    @Published var availableModelInfos: [AIModelInfo] = []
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
    @Published var inlineComposerReferences: [ComposerInlineReference] = []
    @Published var pendingInlineInsertion: ComposerInsertionRequest?
    @Published var recentClipboardItems: [ClipboardReferenceSnippet] = []
    @Published var quickPrompts: [AIPromptTemplate] = []
    @Published var taskQueue = AITaskQueue()
    @Published var isStreamingChat: Bool = false
    @Published var activeStatusHint: String?
    @Published var pendingApproval: PendingMCPApproval?

    // MARK: - AI UX Upgrade State (Context Chips, Persona, Smart Scroll, Pins)
    @Published var includeScreenshotInContext: Bool = true
    @Published var includeOCRTextInContext: Bool = true
    @Published var droppedTextFiles: [AIDroppedFileAttachment] = []
    @Published var sessionPersona: AISessionPersona = .defaultAssistant
    @Published var customSessionSystemPrompt: String = ""
    @Published var sessionApprovedMCPTools: Set<String> = []
    @Published var smartAutoScroll = AIChatSmartAutoScrollState()
    @Published var pinnedConversationIDs: Set<UUID> = []

    static let pinnedConversationsDefaultsKey = "screenmind.ai.pinnedConversations"

    var queuedReferencesByTaskID: [UUID: [ComposerInlineReference]] = [:]
    var chatTurnGeneration: UInt64 = 0
    var localOCRGeneration: UInt64 = 0
    var vlmGeneration: UInt64 = 0
    var translationGeneration: UInt64 = 0
    var modelRefreshGeneration: UInt64 = 0
    var conversationLoadGeneration: UInt64 = 0
    var activeStreamingAssistantID: UUID?

    // MARK: - Right Translation State
    @Published var translationEngine: TranslationEngineOption = .llmAccurate
    @Published var translationSourceLanguage: String = "自动检测"
    @Published var translationTargetLanguage: String = "简体中文"
    @Published var translationStyle: TranslationStyle = .technical
    @Published var translatedText: String = ""
    @Published var isTranslating: Bool = false
    @Published var translationError: String?

    // MARK: - Active Streaming Tasks
    let voiceSession = VoiceInputSession()
    var localOCRTask: Task<Void, Never>?
    var chatTask: Task<Void, Never>?
    var vlmTask: Task<Void, Never>?
    var translationTask: Task<Void, Never>?
    private var settingsSyncCancellable: AnyCancellable?

    var onRequestRecaptureOCR: (() -> Void)?
    var onRequestOpenSuperClipboard: (() -> Void)?
    var onRequestPreviewOriginalImage: ((CapturedImageAsset) -> Void)?
    var onPinnedStateChanged: ((Bool) -> Void)?
    var onInlineSettingsToggled: ((Bool) -> Void)?
    var onRightPaneVisibilityChanged: ((Bool) -> Void)?

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        super.init()
        self.speechSynthesizer.delegate = self
        if let savedIDs = UserDefaults.standard.stringArray(forKey: Self.pinnedConversationsDefaultsKey) {
            self.pinnedConversationIDs = Set(savedIDs.compactMap(UUID.init(uuidString:)))
        }
        syncDefaultsFromSettings()
        observeSettingsSync()
        Task {
            await bootstrapStoredMetadata()
        }
    }

    private struct SyncedSettingsSignature: Equatable {
        let providerID: String
        let modelName: String
        let webSearchEnabledByDefault: Bool
        let searchBackend: String
        let translateSource: String
        let translateTarget: String
        let translateStyle: String
        let enabledMCPServers: [String]
    }

    private func observeSettingsSync() {
        var lastSignature = SyncedSettingsSignature(
            providerID: settings.defaultAIProviderID,
            modelName: settings.resolvedModelName(for: settings.defaultAIProviderID),
            webSearchEnabledByDefault: settings.aiWebSearchEnabledByDefault,
            searchBackend: settings.defaultAISearchBackend,
            translateSource: settings.defaultTranslateSourceLanguage,
            translateTarget: settings.defaultTranslateTarget,
            translateStyle: settings.defaultTranslateStyle,
            enabledMCPServers: settings.enabledMCPServerNames
        )
        settingsSyncCancellable = coordinator.settingsStore.$settings
            .dropFirst()
            .sink { [weak self] updated in
                guard let self else { return }
                let sig = SyncedSettingsSignature(
                    providerID: updated.defaultAIProviderID,
                    modelName: updated.resolvedModelName(for: updated.defaultAIProviderID),
                    webSearchEnabledByDefault: updated.aiWebSearchEnabledByDefault,
                    searchBackend: updated.defaultAISearchBackend,
                    translateSource: updated.defaultTranslateSourceLanguage,
                    translateTarget: updated.defaultTranslateTarget,
                    translateStyle: updated.defaultTranslateStyle,
                    enabledMCPServers: updated.enabledMCPServerNames
                )
                guard sig != lastSignature else { return }
                let providerChanged = sig.providerID != lastSignature.providerID
                let webSearchDefaultChanged = sig.webSearchEnabledByDefault != lastSignature.webSearchEnabledByDefault
                lastSignature = sig

                if let provider = AIProviderKind(rawValue: sig.providerID), self.activeProviderKind != provider {
                    self.activeProviderKind = provider
                    self.availableModelInfos = []
                }
                if !sig.modelName.isEmpty && self.activeModelName != sig.modelName {
                    self.activeModelName = sig.modelName
                }
                if webSearchDefaultChanged {
                    self.webSearchEnabled = sig.webSearchEnabledByDefault
                }
                self.webSearchBackend = WebSearchBackend.from(settingValue: sig.searchBackend)
                self.translationSourceLanguage = SplitPaneLayoutMath.normalizedTranslationSource(sig.translateSource)
                self.translationTargetLanguage = SplitPaneLayoutMath.normalizedTranslationTarget(sig.translateTarget)
                self.translationStyle = TranslationStyle.from(settingValue: sig.translateStyle)
                self.mcpEnabledServers = Set(sig.enabledMCPServers)

                if providerChanged {
                    self.availableModelInfos = []
                    Task { [weak self] in
                        await self?.refreshAvailableModelsSilently(allowInteractiveKeychainRead: false)
                    }
                }
            }
    }

    var settings: AppSettings {
        coordinator.settingsStore.settings
    }

    var palette: ThemePalette {
        settings.resolvedPalette
    }

    var availableModels: [String] {
        let ids = availableModelInfos.map(\.id)
        if !activeModelName.isEmpty && !ids.contains(activeModelName) {
            return [activeModelName] + ids
        }
        return ids
    }

    var selectedModelSupportsVision: Bool {
        if let info = availableModelInfos.first(where: { $0.id == activeModelName }) {
            return info.capabilities.supportsVision
        }
        return true
    }

    var findMatchCount: Int {
        SplitPaneLayoutMath.findMatchNSRanges(in: ocrText, query: findQuery).count
    }

    var canRestoreInitialOCRText: Bool {
        !initialRawOCRText.isEmpty && ocrText != initialRawOCRText
    }

    var ocrCharacterCount: Int { ocrText.count }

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
        let charUnit = ocrCharacterCount == 1 ? "char" : "chars"
        let lineUnit = ocrLineCount == 1 ? "line" : "lines"
        parts.append(L10n.text(
            "\(ocrCharacterCount) 字符 · \(ocrLineCount) 行",
            "\(ocrCharacterCount) \(charUnit) · \(ocrLineCount) \(lineUnit)",
            language: settings.language
        ))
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
        webSearchEnabled = s.aiWebSearchEnabledByDefault
        webSearchBackend = WebSearchBackend.from(settingValue: s.defaultAISearchBackend)
        mcpEnabledServers = Set(s.enabledMCPServerNames)
        translationSourceLanguage = SplitPaneLayoutMath.normalizedTranslationSource(s.defaultTranslateSourceLanguage)
        translationTargetLanguage = SplitPaneLayoutMath.normalizedTranslationTarget(s.defaultTranslateTarget)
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
        // Never trigger unsolicited Keychain reads on OCR/Split window open; silent background refresh
        // only uses RAM-cached credentials or unauthenticated localhost endpoints.
        await refreshAvailableModelsSilently(allowInteractiveKeychainRead: false)
    }

    func loadCaptureAndOCR(
        asset: CapturedImageAsset,
        ocrResult: OCRResult?,
        initialRightMode: SplitRightPaneMode = .aiChat,
        autoPrompt: String? = nil,
        focusComposer: Bool = false,
        prefilledMessages: [ChatDisplayMessage]? = nil
    ) {
        stopAllTasks()
        if isShowingInlineSettings {
            setInlineSettings(false)
        }
        self.capturedAsset = asset
        self.capturedPNGData = asset.pngData()
        // Always show Original Screenshot above OCR text by default on capture/OCR open (Image 2)
        self.showOriginalImageDrawer = true
        self.rightMode = initialRightMode
        if initialRightMode == .translation || focusComposer || !(autoPrompt?.isEmpty ?? true) {
            setRightPaneVisible(true)
        }
        self.ocrErrorBanner = nil
        self.translationError = nil
        self.translatedText = ""
        self.currentConversationID = nil
        self.messages = prefilledMessages ?? []
        self.selectedOCRText = ""
        self.findQuery = ""
        self.activeStatusHint = nil
        self.inlineComposerReferences.removeAll()
        self.pendingInlineInsertion = nil
        self.includeScreenshotInContext = true
        self.includeOCRTextInContext = true
        self.droppedTextFiles.removeAll()
        self.smartAutoScroll.jumpToBottom()

        if let ocrResult {
            applyOCRResult(ocrResult)
        } else {
            self.ocrText = ""
            self.initialRawOCRText = ""
            self.isRunningLocalOCR = true
            localOCRGeneration &+= 1
            let ocrGen = localOCRGeneration
            localOCRTask?.cancel()
            localOCRTask = Task { [weak self] in
                await self?.runLocalOCRForCurrentImage(generation: ocrGen)
            }
        }

        if let autoPrompt, !autoPrompt.isEmpty {
            composerText = autoPrompt
            sendCurrentComposerMessage()
        } else if focusComposer {
            composerFocusTrigger += 1
        }
    }

    func loadTextContext(
        text: String,
        sourceLabel: String,
        initialRightMode: SplitRightPaneMode = .aiChat,
        autoTriggerTranslation: Bool = false,
        focusComposer: Bool = false
    ) {
        stopAllTasks()
        if isShowingInlineSettings {
            setInlineSettings(false)
        }
        self.capturedAsset = nil
        self.capturedPNGData = nil
        self.showOriginalImageDrawer = false
        self.rightMode = initialRightMode
        if initialRightMode == .translation || focusComposer || autoTriggerTranslation {
            setRightPaneVisible(true)
        }
        self.ocrErrorBanner = nil
        self.translationError = nil
        self.translatedText = ""
        self.currentConversationID = nil
        self.messages = []
        self.selectedOCRText = ""
        self.findQuery = ""
        self.activeStatusHint = nil
        self.inlineComposerReferences.removeAll()
        self.pendingInlineInsertion = nil
        self.includeScreenshotInContext = true
        self.includeOCRTextInContext = true
        self.droppedTextFiles.removeAll()
        self.smartAutoScroll.jumpToBottom()
        self.ocrEngineLabel = sourceLabel
        self.ocrDurationMs = 0
        self.detectedLanguageTags = []
        self.initialRawOCRText = text
        self.ocrText = text
        self.preMergeTextSnapshot = nil
        self.isLineBreakMerged = false
        self.isRunningLocalOCR = false

        if autoTriggerTranslation && initialRightMode == .translation {
            triggerTranslation()
        } else if focusComposer {
            composerFocusTrigger += 1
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

    func toggleRightPaneVisible() {
        setRightPaneVisible(!isRightPaneVisible)
    }

    func setRightPaneVisible(_ visible: Bool) {
        guard isRightPaneVisible != visible else { return }
        isRightPaneVisible = visible
        onRightPaneVisibilityChanged?(visible)
    }

    func toggleInlineSettings() {
        setInlineSettings(!isShowingInlineSettings)
    }

    func openInlineSettings(tab: SettingsTab) {
        coordinator.selectedSettingsTab = tab
        setInlineSettings(true)
    }

    func setInlineSettings(_ showing: Bool) {
        guard isShowingInlineSettings != showing else { return }
        isShowingInlineSettings = showing
        onInlineSettingsToggled?(showing)
        if !showing {
            syncDefaultsFromSettings()
            Task {
                await refreshMCPServers()
                await refreshAvailableModelsSilently(allowInteractiveKeychainRead: false)
            }
        }
    }

    func cancelPendingApproval() {
        guard let pending = pendingApproval else { return }
        pendingApproval = nil
        pending.resolveOnce(false)
    }

    func toggleVoiceInput() {
        let config = VoiceTranscriptionConfig.resolve(
            settings: coordinator.settingsStore.settings,
            keychain: coordinator.keychainStore
        )
        voiceSession.toggle(
            existingDraft: composerText,
            config: config,
            onDraftUpdate: { [weak self] merged in
                self?.composerText = merged
            },
            onFinalCommit: { [weak self] merged, shouldAutoSend in
                guard let self else { return }
                self.composerText = merged
                self.composerFocusTrigger &+= 1
                if shouldAutoSend {
                    self.sendCurrentComposerMessage()
                }
            },
            onCancelRestore: { [weak self] originalDraft in
                self?.composerText = originalDraft
            }
        )
    }

    func stopAllTasks() {
        voiceSession.cancel()
        localOCRGeneration &+= 1
        localOCRTask?.cancel()
        localOCRTask = nil
        chatTurnGeneration &+= 1
        chatTask?.cancel()
        chatTask = nil
        activeStreamingAssistantID = nil
        taskQueue.clear()
        queuedReferencesByTaskID.removeAll()
        vlmGeneration &+= 1
        vlmTask?.cancel()
        vlmTask = nil
        translationGeneration &+= 1
        translationTask?.cancel()
        translationTask = nil
        conversationLoadGeneration &+= 1
        cancelPendingApproval()
        speechSynthesizer.stopSpeaking(at: .immediate)
        isSpeakingLeft = false
        isSpeakingTranslation = false
        speakingMessageID = nil
        isRunningLocalOCR = false
        isStreamingChat = false
        isRunningVLMOCR = false
        isTranslating = false
    }

    func copyTextToSystemPasteboard(_ text: String, showToast: Bool) {
        Task { [clipboardService = coordinator.clipboardService] in
            await clipboardService.copyTextMarkedInternal(text)
        }
        if showToast {
            ToastHUD.shared.show(
                L10n.text("已复制到剪贴板", "Copied to clipboard", language: settings.language),
                systemImage: "doc.on.doc",
                palette: palette
            )
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.isSpeakingLeft = false
            self?.isSpeakingTranslation = false
            self?.speakingMessageID = nil
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.isSpeakingLeft = false
            self?.isSpeakingTranslation = false
            self?.speakingMessageID = nil
        }
    }
}
