import AIEngine
import AppKit
import CaptureEngine
import OCREngine
import ScreenMindCore
import ScreenMindStorage
import SwiftUI
import UniformTypeIdentifiers

/// Compact floating `NSPanel` controller for `⌥⌘A` "Capture Frontmost Window & Ask AI" (`FR-04.2`).
/// Width 440pt, adaptive height from 370pt up to 560pt as streaming responses grow;
/// reuses shared `ChatBubbleView` and `MCPWriteApprovalSheet` with seamless "展开至双栏问答 ↗" handoff.
@MainActor
final class ActiveWindowAIController: NSObject, NSWindowDelegate {
    private unowned let coordinator: AppCoordinator
    let viewModel: ActiveWindowAIViewModel
    private var panel: NSPanel?
    private var keyEventMonitor: Any?

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.viewModel = ActiveWindowAIViewModel(coordinator: coordinator)
        super.init()

        viewModel.onClose = { [weak self] in
            self?.close()
        }
        viewModel.onExpandToSplit = { [weak self] asset, ocrResult, messages in
            guard let self else { return }
            self.close()
            self.coordinator.expandActiveWindowToSplitWindow(
                asset: asset,
                ocrResult: ocrResult,
                messages: messages
            )
        }
        viewModel.onPreferredHeightChanged = { [weak self] desiredHeight in
            self?.adaptPanelHeight(to: desiredHeight)
        }
    }

    func present(asset: CapturedImageAsset, ocrResult: OCRResult?, sourceAppName: String) {
        viewModel.load(asset: asset, ocrResult: ocrResult, sourceAppName: sourceAppName)
        let targetPanel = ensurePanel()
        installLocalKeyboardShortcuts(for: targetPanel)
        adaptPanelHeight(to: 370, animate: false)
        positionNearMouseOrCenter(targetPanel)
        targetPanel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        removeKeyEventMonitor()
        viewModel.voiceSession.cancel()
        viewModel.stopStreaming()
        panel?.orderOut(nil)
    }

    private func installLocalKeyboardShortcuts(for targetPanel: NSPanel) {
        guard keyEventMonitor == nil else { return }
        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak targetPanel] event in
            guard let self, let targetPanel, NSApp.keyWindow === targetPanel else { return event }
            if let textView = targetPanel.firstResponder as? NSTextView, textView.hasMarkedText() {
                return event
            }
            if event.keyCode == AppKeyCode.escape {
                if CompactPopoverRegistry.shared.isAnyPresented {
                    CompactPopoverRegistry.shared.dismissTopmost()
                    return nil
                }
                if self.viewModel.voiceSession.state.isBusy {
                    self.viewModel.voiceSession.cancel()
                } else {
                    self.close()
                }
                return nil
            }
            return event
        }
    }

    private func removeKeyEventMonitor() {
        if let monitor = keyEventMonitor {
            NSEvent.removeMonitor(monitor)
            keyEventMonitor = nil
        }
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel {
            return existing
        }
        let view = ActiveWindowAIPanelView(
            viewModel: viewModel,
            coordinator: coordinator,
            settingsStore: coordinator.settingsStore
        )
        let hosting = NSHostingController(rootView: view)
        let created = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 370),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView, .resizable],
            backing: .buffered,
            defer: false
        )
        let settings = coordinator.settingsStore.settings
        created.title = L10n.text("抓窗口问 AI", "Active Window AI", language: settings.language)
        created.titleVisibility = .hidden
        ThemeWindowStyler.apply(theme: settings.theme, palette: settings.resolvedPalette, to: created, customTitlebar: true)
        created.level = .floating
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        created.hidesOnDeactivate = false
        created.isMovableByWindowBackground = true
        created.minSize = NSSize(width: 400, height: 340)
        created.maxSize = NSSize(width: 540, height: 560)
        created.isReleasedWhenClosed = false
        created.contentViewController = hosting
        created.delegate = self
        self.panel = created
        return created
    }

    func applyThemeAppearance(_ theme: AppTheme, palette: ThemePalette? = nil) {
        if let panel {
            ThemeWindowStyler.apply(theme: theme, palette: palette ?? coordinator.settingsStore.settings.resolvedPalette, to: panel, customTitlebar: true)
        }
    }

    func applyLanguage(_ language: AppLanguage) {
        panel?.title = L10n.text("抓窗口问 AI", "Active Window AI", language: language)
    }

    private func adaptPanelHeight(to desiredHeight: CGFloat, animate: Bool = true) {
        guard let panel else { return }
        let clamped = min(max(370, desiredHeight), 560)
        var frame = panel.frame
        let threshold: CGFloat = viewModel.isStreaming ? 36 : 18
        guard abs(frame.height - clamped) >= threshold else { return }
        let delta = clamped - frame.height
        frame.origin.y -= delta
        frame.size.height = clamped
        if let visible = panel.screen?.visibleFrame {
            frame.origin.y = max(visible.minY + 12, frame.origin.y)
        }
        panel.setFrame(frame, display: true, animate: animate && !viewModel.isStreaming)
    }

    private func positionNearMouseOrCenter(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            panel.center()
            return
        }
        let size = panel.frame.size
        var originX = mouse.x - size.width / 2.0
        var originY = mouse.y - size.height * 0.65
        originX = max(visible.minX + 16, min(visible.maxX - size.width - 16, originX))
        originY = max(visible.minY + 16, min(visible.maxY - size.height - 16, originY))
        panel.setFrameOrigin(NSPoint(x: originX, y: originY))
    }

    func windowWillMiniaturize(_ notification: Notification) {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        if let panel {
            coordinator.registerWindowMinimizedToDock(panel)
        }
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        if let panel {
            coordinator.registerWindowRestoredFromDock(panel)
        }
    }

    func windowWillClose(_ notification: Notification) {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        removeKeyEventMonitor()
        viewModel.voiceSession.cancel()
        viewModel.stopStreaming()
        if let panel {
            coordinator.registerWindowClosed(panel)
        }
    }
}

@MainActor
final class ActiveWindowAIViewModel: ObservableObject {
    private unowned let coordinator: AppCoordinator

    @Published var asset: CapturedImageAsset?
    @Published var pngData: Data?
    @Published var ocrResult: OCRResult?
    @Published var sourceAppName: String = ""
    @Published var quickPrompts: [AIPromptTemplate] = []
    @Published var messages: [ChatDisplayMessage] = []
    @Published var inputText: String = ""
    @Published var inputFocusTrigger: Int = 0
    @Published var taskQueue = AITaskQueue()
    @Published var isStreaming: Bool = false
    @Published var statusHint: String?
    @Published var pendingApproval: PendingMCPApproval?
    @Published var droppedTextFiles: [AIDroppedFileAttachment] = []
    @Published var smartAutoScroll = AIChatSmartAutoScrollState()
    @Published var sessionApprovedMCPTools: Set<String> = []

    let voiceSession = VoiceInputSession()
    private var streamTask: Task<Void, Never>?
    private var turnGeneration: UInt64 = 0
    private var activeAssistantID: UUID?

    var onClose: (() -> Void)?
    var onExpandToSplit: ((CapturedImageAsset, OCRResult?, [ChatDisplayMessage]) -> Void)?
    var onPreferredHeightChanged: ((CGFloat) -> Void)?

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    func load(asset: CapturedImageAsset, ocrResult: OCRResult?, sourceAppName: String) {
        voiceSession.cancel()
        taskQueue.clear()
        stopStreaming()
        self.asset = asset
        self.pngData = asset.pngData()
        self.ocrResult = ocrResult
        let lang = coordinator.settingsStore.settings.language
        self.sourceAppName = sourceAppName.isEmpty
            ? (asset.sourceTitle ?? L10n.text("当前活动窗口", "Active Window", language: lang))
            : sourceAppName
        self.messages = []
        self.inputText = ""
        self.statusHint = nil
        self.droppedTextFiles.removeAll()
        self.smartAutoScroll.jumpToBottom()

        Task {
            do {
                quickPrompts = try await coordinator.storage.listPrompts()
            } catch {
                AppLogger.storage.error("Failed loading quick prompts for active window AI: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func sendQuickPrompt(_ prompt: AIPromptTemplate) {
        let body = prompt.localizedPromptBody(for: coordinator.settingsStore.settings.language)
        if isStreaming {
            taskQueue.enqueue(prompt: body)
        } else {
            runTurn(prompt: body)
        }
    }

    func toggleVoiceInput() {
        let config = VoiceTranscriptionConfig.resolve(
            settings: coordinator.settingsStore.settings,
            keychain: coordinator.keychainStore
        )
        voiceSession.toggle(
            existingDraft: inputText,
            config: config,
            onDraftUpdate: { [weak self] merged in
                self?.inputText = merged
            },
            onFinalCommit: { [weak self] merged, shouldAutoSend in
                guard let self else { return }
                self.inputText = merged
                self.inputFocusTrigger &+= 1
                if shouldAutoSend {
                    self.sendCurrentInput()
                }
            },
            onCancelRestore: { [weak self] originalDraft in
                self?.inputText = originalDraft
            }
        )
    }

    func sendCurrentInput() {
        voiceSession.stopSilentlyWithoutRestoring()
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = droppedTextFiles
        guard !trimmed.isEmpty || !files.isEmpty else { return }
        let lang = coordinator.settingsStore.settings.language
        let prompt = trimmed.isEmpty
            ? L10n.text("请结合拖入的文件进行分析说明。", "Please analyze the attached file(s).", language: lang)
            : trimmed
        let fileSnippets = files.map { file -> String in
            let suffix = file.wasTruncated ? "\n[... truncated]" : ""
            return "[\(L10n.text("拖入文件", "Dropped File", language: lang)): \(file.fileName)]\n\(file.content)\(suffix)"
        }
        inputText = ""
        droppedTextFiles.removeAll()
        smartAutoScroll.jumpToBottom()
        if isStreaming {
            taskQueue.enqueue(prompt: prompt, clipboardSnippetTexts: fileSnippets, attachmentCount: files.count)
        } else {
            runTurn(prompt: prompt, extraSnippets: fileSnippets)
        }
    }

    func handleDroppedFileURLs(_ urls: [URL]) {
        let lang = coordinator.settingsStore.settings.language
        var added = 0
        for url in urls {
            guard let payload = AIDroppedFileLoader.load(url: url) else { continue }
            switch payload {
            case let .image(_, data):
                if let image = NSImage(data: data),
                   let tiff = image.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    self.pngData = png
                    added += 1
                }
            case let .textFile(fileName, content, wasTruncated):
                if !droppedTextFiles.contains(where: { $0.fileName == fileName }) {
                    droppedTextFiles.append(AIDroppedFileAttachment(fileName: fileName, content: content, wasTruncated: wasTruncated))
                    added += 1
                }
            }
        }
        if added > 0 {
            ToastHUD.shared.show(
                L10n.text("已挂载 \(added) 个文件", "Attached \(added) file(s)", language: lang),
                systemImage: "paperclip",
                palette: coordinator.settingsStore.settings.resolvedPalette
            )
        }
    }

    func removeDroppedTextFile(_ id: UUID) {
        droppedTextFiles.removeAll { $0.id == id }
    }

    func approvePendingToolForSession() {
        guard let pending = pendingApproval else { return }
        let key = "\(pending.request.serverName)::\(pending.request.toolName)"
        sessionApprovedMCPTools.insert(key)
        pendingApproval = nil
        pending.resolveOnce(true)
    }

    func retryAssistantMessage(_ message: ChatDisplayMessage) {
        if isStreaming { stopStreaming() }
        guard let targetIdx = messages.firstIndex(where: { $0.id == message.id }),
              let promptIdx = messages[..<targetIdx].lastIndex(where: { $0.role == .user }) else { return }
        let prompt = messages[promptIdx].content
        messages = Array(messages.prefix(promptIdx))
        runTurn(prompt: prompt)
    }

    func steerQueuedTask(id: UUID) {
        guard let task = taskQueue.steer(id: id) else { return }
        let wasStreaming = isStreaming
        if wasStreaming {
            freezeActiveAssistant(
                fallbackText: L10n.text("（已被引导指令切入）", "(Steered to follow-up instruction)", language: coordinator.settingsStore.settings.language)
            )
            turnGeneration &+= 1
            streamTask?.cancel()
            streamTask = nil
            cancelPendingApproval()
            isStreaming = false
            statusHint = nil
        }
        runTurn(prompt: task.prompt, isSteering: wasStreaming)
    }

    func editQueuedTask(id: UUID) {
        guard let task = taskQueue.remove(id: id) else { return }
        let existing = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        inputText = existing.isEmpty ? task.prompt : "\(inputText)\n\(task.prompt)"
        inputFocusTrigger &+= 1
    }

    func removeQueuedTask(id: UUID) {
        _ = taskQueue.remove(id: id)
    }

    func clearQueuedTasks() {
        taskQueue.clear()
    }

    private func freezeActiveAssistant(fallbackText: String) {
        guard let activeAssistantID else { return }
        mutateAssistant(id: activeAssistantID) { msg in
            msg.isStreaming = false
            if msg.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                msg.content = fallbackText
            }
        }
        self.activeAssistantID = nil
    }

    func cancelPendingApproval() {
        guard let pending = pendingApproval else { return }
        pendingApproval = nil
        pending.resolveOnce(false)
    }

    func stopStreaming() {
        turnGeneration &+= 1
        streamTask?.cancel()
        streamTask = nil
        cancelPendingApproval()
        freezeActiveAssistant(
            fallbackText: L10n.text("（已停止生成）", "(Generation stopped)", language: coordinator.settingsStore.settings.language)
        )
        isStreaming = false
        statusHint = nil
    }

    func expandToSplitWindow() {
        guard let asset else { return }
        voiceSession.cancel()
        taskQueue.clear()
        stopStreaming()
        let finalized = messages.map { msg -> ChatDisplayMessage in
            var copy = msg
            copy.isStreaming = false
            return copy
        }
        onExpandToSplit?(asset, ocrResult, finalized)
    }

    func copyLatestAnswer() {
        guard let latest = messages.last(where: { $0.role == .assistant && !$0.content.isEmpty }) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(latest.content, forType: .string)
        ToastHUD.shared.show(
            L10n.text("已复制 AI 回答", "Copied AI response", language: coordinator.settingsStore.settings.language),
            systemImage: "doc.on.doc",
            palette: coordinator.settingsStore.settings.resolvedPalette
        )
    }

    private func runTurn(prompt: String, extraSnippets: [String] = [], isSteering: Bool = false) {
        turnGeneration &+= 1
        let runGen = turnGeneration
        streamTask?.cancel()
        cancelPendingApproval()

        let settings = coordinator.settingsStore.settings
        let providerKind = AIProviderKind(rawValue: settings.defaultAIProviderID) ?? .openAICompatible
        let model = settings.resolvedModelName(for: providerKind.rawValue).trimmingCharacters(in: .whitespacesAndNewlines)
        let baseURL = settings.resolvedBaseURL(for: providerKind.rawValue)

        messages.append(ChatDisplayMessage(role: .user, content: prompt))
        guard !model.isEmpty else {
            messages.append(
                ChatDisplayMessage(
                    role: .assistant,
                    content: "",
                    errorMessage: L10n.text(
                        "请先在「偏好设置 → 大模型」配置默认模型、Base URL 与 Keychain API Key。",
                        "Please configure a default model, Base URL, and Keychain API key in Settings → AI Models.",
                        language: settings.language
                    )
                )
            )
            isStreaming = false
            statusHint = nil
            updateAdaptiveHeight()
            return
        }

        let assistantID = UUID()
        activeAssistantID = assistantID
        messages.append(ChatDisplayMessage(id: assistantID, role: .assistant, content: "", isStreaming: true))
        updateAdaptiveHeight()

        var history: [AIMessage] = messages
            .filter { $0.id != assistantID && ($0.role == .user || $0.role == .assistant) && !$0.content.isEmpty }
            .map { AIMessage(role: $0.role, content: $0.content) }
        if isSteering, let lastIdx = history.indices.last, history[lastIdx].role == .user {
            history[lastIdx] = AIMessage(
                role: .user,
                content: "【用户实时引导插话】请优先响应以下最新指令：\n\(prompt)"
            )
        }

        let config = AIProviderConfig(kind: providerKind, baseURL: baseURL, modelName: model)
        let context = AgentContextInput(
            ocrText: ocrResult?.text.isEmpty == false ? ocrResult?.text : nil,
            imagePNGData: pngData,
            clipboardSnippets: extraSnippets,
            webSearchEnabled: settings.aiWebSearchEnabledByDefault,
            webSearchBackend: .builtInBrowser,
            searxngBaseURL: settings.searxngBaseURL,
            includeCitations: settings.includeSearchCitations,
            webSearchEngines: settings.webSearchEngines,
            verticalSearchEngines: settings.verticalSearchEngines,
            enableChineseVerticalSearchRouting: settings.enableChineseVerticalSearchRouting,
            enabledMCPServers: settings.enabledMCPServerNames,
            confirmBeforeWriteMCPTool: settings.confirmBeforeWriteMCPTool
        )

        let shouldStream = settings.enableAIStreaming
        let lang = settings.language
        isStreaming = true
        statusHint = isSteering
            ? L10n.text("已切入引导指令，正在响应…", "Steering applied, generating…", language: lang)
            : L10n.text("正在分析「\(sourceAppName)」画面…", "Analyzing “\(sourceAppName)”…", language: lang)

        streamTask = Task { [weak self] in
            guard let self else { return }

            for serverName in context.enabledMCPServers {
                guard self.turnGeneration == runGen else { return }
                let state = await self.coordinator.aiService.mcpManager.connectionState(for: serverName)
                if case .connected = state { continue }
                do {
                    _ = try await self.coordinator.aiService.mcpManager.connect(serverName: serverName)
                } catch {
                    AppLogger.ai.warning("Auto-connect MCP server \(serverName, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                }
            }
            guard self.turnGeneration == runGen else { return }

            let gate: ToolApprovalGate = { [weak self] req in
                guard let self else { return false }
                return await self.requestUserToolApproval(req)
            }

            let turnStartedAt = Date()
            var accumulatedText = ""
            var accumulatedReasoning = ""
            var accumulatedUsage = AIResponseUsage(modelName: config.modelName)

            do {
                let stream = self.coordinator.aiService.runAgentChat(
                    config: config,
                    messages: history,
                    context: context,
                    approvalGate: gate
                )
                for try await event in stream {
                    try Task.checkCancellation()
                    guard self.turnGeneration == runGen else { return }
                    switch event {
                    case let .webSearchStart(_, backend):
                        self.statusHint = L10n.text("正在通过 \(backend.displayName) 检索…", "Searching via \(backend.displayName)…", language: lang)
                    case let .webSearchCompleted(citations):
                        self.mutateAssistant(id: assistantID) { $0.citations = citations }
                    case let .webSearchFailed(reason):
                        self.statusHint = L10n.text("联网搜索已跳过，正在由模型直接回答…", "Web search skipped, answering directly…", language: lang)
                        ToastHUD.shared.show(
                            L10n.text("联网搜索跳过：\(reason)", "Web search skipped: \(reason)", language: lang),
                            systemImage: "globe",
                            palette: self.coordinator.settingsStore.settings.resolvedPalette
                        )
                    case let .reasoningDelta(delta):
                        accumulatedReasoning += delta
                        self.statusHint = L10n.text("模型深度思考中…", "Reasoning…", language: lang)
                        if shouldStream {
                            self.mutateAssistant(id: assistantID) { msg in
                                if msg.reasoningStartedAt == nil {
                                    msg.reasoningStartedAt = Date()
                                }
                                msg.reasoningContent += delta
                            }
                        }
                    case let .textDelta(delta):
                        accumulatedText += delta
                        if shouldStream {
                            self.statusHint = nil
                            self.mutateAssistant(id: assistantID) { msg in
                                if let startedAt = msg.reasoningStartedAt, msg.reasoningDurationSeconds == nil {
                                    msg.reasoningDurationSeconds = max(0.1, Date().timeIntervalSince(startedAt))
                                }
                                msg.content += delta
                            }
                            self.updateAdaptiveHeight()
                        } else {
                            self.statusHint = L10n.text("正在生成完整回答…", "Generating complete reply…", language: lang)
                        }
                    case let .replaceText(cleaned):
                        accumulatedText = cleaned
                        self.mutateAssistant(id: assistantID) { msg in
                            msg.content = cleaned
                        }
                    case let .toolCallRequested(serverName, call, isMutating):
                        self.statusHint = L10n.text("调用 MCP 工具：\(serverName)/\(call.name)…", "Calling MCP tool: \(serverName)/\(call.name)…", language: lang)
                        self.mutateAssistant(id: assistantID) { msg in
                            msg.toolCalls.append(
                                ChatDisplayToolCall(
                                    id: call.id,
                                    serverName: serverName,
                                    toolName: call.name,
                                    isMutating: isMutating,
                                    status: isMutating && context.confirmBeforeWriteMCPTool ? .awaitingApproval : .running,
                                    argumentsJSON: call.argumentsJSON,
                                    startedAt: Date()
                                )
                            )
                        }
                    case .toolApprovalRequired:
                        self.statusHint = L10n.text("等待用户确认写入类 MCP 工具…", "Awaiting approval for mutating MCP tool…", language: lang)
                    case let .toolExecutionFinished(_, callID, _, result):
                        self.mutateAssistant(id: assistantID) { msg in
                            if let idx = msg.toolCalls.firstIndex(where: { $0.id == callID }) {
                                if result.isError && result.content.localizedCaseInsensitiveContains("denied") {
                                    msg.toolCalls[idx].status = .denied
                                } else {
                                    msg.toolCalls[idx].status = result.isError ? .failed : .completed
                                }
                                msg.toolCalls[idx].durationMs = max(1, Int(Date().timeIntervalSince(msg.toolCalls[idx].startedAt) * 1000))
                                msg.toolCalls[idx].resultSummary = String(result.content.prefix(160))
                                msg.toolCalls[idx].resultFullContent = result.content
                            }
                        }
                    case let .usage(incoming):
                        if !incoming.modelName.isEmpty {
                            accumulatedUsage.modelName = incoming.modelName
                        }
                        if let incIn = incoming.inputTokens {
                            accumulatedUsage.inputTokens = (accumulatedUsage.inputTokens ?? 0) + incIn
                        }
                        if let incOut = incoming.outputTokens {
                            accumulatedUsage.outputTokens = (accumulatedUsage.outputTokens ?? 0) + incOut
                        }
                        if let incCached = incoming.cachedInputTokens {
                            accumulatedUsage.cachedInputTokens = (accumulatedUsage.cachedInputTokens ?? 0) + incCached
                        }
                        if let incWrite = incoming.cacheWriteTokens {
                            accumulatedUsage.cacheWriteTokens = (accumulatedUsage.cacheWriteTokens ?? 0) + incWrite
                        }
                    case let .agentEnd(finalText, reasoningText, citations):
                        self.mutateAssistant(id: assistantID) { msg in
                            if !shouldStream {
                                msg.content = finalText.isEmpty ? accumulatedText : finalText
                                msg.reasoningContent = reasoningText.isEmpty ? accumulatedReasoning : reasoningText
                            } else if msg.content.isEmpty && !finalText.isEmpty {
                                msg.content = finalText
                            }
                            if !citations.isEmpty { msg.citations = citations }
                        }
                    default:
                        break
                    }
                }
                guard self.turnGeneration == runGen else { return }
                let completedAt = Date()
                accumulatedUsage.durationSeconds = max(0.05, completedAt.timeIntervalSince(turnStartedAt))
                if accumulatedUsage.modelName.isEmpty {
                    accumulatedUsage.modelName = config.modelName
                }
                let finalUsage = accumulatedUsage
                self.mutateAssistant(id: assistantID) { msg in
                    msg.isStreaming = false
                    if let startedAt = msg.reasoningStartedAt, msg.reasoningDurationSeconds == nil {
                        msg.reasoningDurationSeconds = max(0.1, completedAt.timeIntervalSince(startedAt))
                    }
                    if !shouldStream && msg.content.isEmpty && !accumulatedText.isEmpty {
                        msg.content = accumulatedText
                    }
                    if !shouldStream && msg.reasoningContent.isEmpty && !accumulatedReasoning.isEmpty {
                        msg.reasoningContent = accumulatedReasoning
                    }
                    msg.usage = finalUsage
                    msg.completedAt = completedAt
                }
                self.activeAssistantID = nil
                self.updateAdaptiveHeight()
                if let next = self.taskQueue.dequeueNext() {
                    self.runTurn(prompt: next.prompt, extraSnippets: next.clipboardSnippetTexts)
                } else {
                    self.isStreaming = false
                    self.statusHint = nil
                }
            } catch is CancellationError {
                guard self.turnGeneration == runGen else { return }
                self.mutateAssistant(id: assistantID) { $0.isStreaming = false }
                self.activeAssistantID = nil
                self.isStreaming = false
                self.statusHint = nil
            } catch {
                guard self.turnGeneration == runGen else { return }
                self.mutateAssistant(id: assistantID) { msg in
                    msg.isStreaming = false
                    msg.errorMessage = error.localizedDescription
                }
                self.activeAssistantID = nil
                self.isStreaming = false
                self.statusHint = nil
                self.updateAdaptiveHeight()
            }
        }
    }

    private func updateAdaptiveHeight() {
        let totalChars = messages.reduce(0) { $0 + $1.content.count + ($1.reasoningContent.isEmpty ? 0 : 40) }
        let estimatedLines = CGFloat(max(2, totalChars / 28))
        let desired = min(560, max(370, 260 + estimatedLines * 18))
        onPreferredHeightChanged?(desired)
    }

    private func requestUserToolApproval(_ req: MCPToolApprovalRequest) async -> Bool {
        if Task.isCancelled { return false }
        let key = "\(req.serverName)::\(req.toolName)"
        if sessionApprovedMCPTools.contains(key) {
            return true
        }
        cancelPendingApproval()
        return await withCheckedContinuation { cont in
            self.pendingApproval = PendingMCPApproval(request: req) { [weak self] ok in
                self?.pendingApproval = nil
                cont.resume(returning: ok)
            }
        }
    }

    private func mutateAssistant(id: UUID, _ mutate: (inout ChatDisplayMessage) -> Void) {
        if let idx = messages.firstIndex(where: { $0.id == id }) {
            mutate(&messages[idx])
        }
    }
}

private struct ActiveWindowAIPanelView: View {
    @ObservedObject var viewModel: ActiveWindowAIViewModel
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore
    @State private var isDropTargeted = false

    private var theme: AppTheme {
        settingsStore.settings.theme
    }

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var language: AppLanguage {
        settingsStore.settings.language
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Spacer().frame(width: 70)

                HStack(spacing: 6) {
                    let iconTheme: AppTheme = settingsStore.settings.syncIconWithTheme ? theme : .appleMonochrome
                    Image(nsImage: BrandIcons.appIconImage(for: iconTheme, style: settingsStore.settings.logoStyle, size: 36))
                        .resizable()
                        .frame(width: 18, height: 18)
                        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    Text(viewModel.sourceAppName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    viewModel.expandToSplitWindow()
                } label: {
                    HStack(spacing: 3) {
                        Text(L10n.text("展开至双栏问答", "Split View", language: language))
                            .font(.system(size: 11.2, weight: .medium))
                            .lineLimit(1)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(palette.textPrimaryColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .stroke(palette.cardBorderColor, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .darkTooltip(
                    L10n.text(
                        "无损携带当前窗口截图、OCR 与全部历史消息进入双栏工作台",
                        "Carry screenshot, OCR text, and conversation into the Split Workbench",
                        language: language
                    ),
                    edge: .bottom
                )
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(palette.isGlass ? palette.paneAltTintColor : Color(hex: palette.bgWindowHex))

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            VStack(alignment: .leading, spacing: 8) {
                if let asset = viewModel.asset {
                    HStack(spacing: 10) {
                        Image(nsImage: asset.makeNSImage())
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 78, height: 48)
                            .background(palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(palette.cardBorderColor, lineWidth: 1)
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            let w = Int(asset.pixelSize.width)
                            let h = Int(asset.pixelSize.height)
                            Text(verbatim: L10n.text(
                                "已静默捕获当前活动窗口（\(w) × \(h) px）",
                                "Captured active window (\(w) × \(h) px)",
                                language: language
                            ))
                                .font(.system(size: 11.2, weight: .medium))
                                .foregroundStyle(palette.textPrimaryColor)
                                .lineLimit(1)
                            let ocrLen = viewModel.ocrResult?.text.count ?? 0
                            Text(
                                ocrLen > 0
                                    ? L10n.text("离线 Vision OCR 已同步提取 \(ocrLen) 字符辅助理解", "Offline Vision OCR extracted \(ocrLen) chars for context", language: language)
                                    : L10n.text("将直接以多模态图像发送给模型分析", "Sending image directly for multimodal analysis", language: language)
                            )
                                .font(.system(size: 10.5))
                                .foregroundStyle(palette.textSecondaryColor)
                        }
                        Spacer()
                    }
                }

                if !viewModel.quickPrompts.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(viewModel.quickPrompts.prefix(4)) { prompt in
                                Button {
                                    viewModel.sendQuickPrompt(prompt)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: prompt.icon).font(.system(size: 10.5))
                                        Text(prompt.localizedDisplayName(for: language))
                                            .font(.system(size: 11.2, weight: .medium))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(palette.textPrimaryColor)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(palette.cardSurfaceColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .stroke(palette.cardBorderColor, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(palette.isGlass ? Color.clear : Color(hex: palette.bgPaneAltHex))

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if viewModel.messages.isEmpty {
                            Text(L10n.text(
                                "点击上方快捷指令或在下方直接提问关于「\(viewModel.sourceAppName)」的任何问题。",
                                "Pick a quick prompt above or ask anything about “\(viewModel.sourceAppName)” below.",
                                language: language
                            ))
                                .font(.system(size: 12))
                                .foregroundStyle(palette.textSecondaryColor)
                                .padding(.top, 16)
                        } else {
                            ForEach(viewModel.messages) { msg in
                                ChatBubbleView(
                                    message: msg,
                                    palette: palette,
                                    fontSize: 12.4,
                                    language: language,
                                    actions: ChatMessageActionHandlers(
                                        onCopyPlainText: {
                                            let plain = msg.role == .assistant
                                                ? MarkdownPlainTextStripper.strip(msg.content)
                                                : msg.content
                                            coordinator.copyTextToPasteboardAndSave(plain, pinned: false)
                                            ToastHUD.shared.show(
                                                L10n.text("已复制纯文本", "Copied text", language: language),
                                                systemImage: "doc.on.doc",
                                                palette: palette
                                            )
                                        },
                                        onCopyMarkdown: msg.role == .assistant ? {
                                            coordinator.copyTextToPasteboardAndSave(msg.content, pinned: false)
                                            ToastHUD.shared.show(
                                                L10n.text("已复制 Markdown", "Copied Markdown", language: language),
                                                systemImage: "doc.richtext",
                                                palette: palette
                                            )
                                        } : nil,
                                        onPinToClipboard: {
                                            coordinator.copyTextToPasteboardAndSave(msg.content, pinned: true)
                                            ToastHUD.shared.show(
                                                L10n.text("已置顶收藏", "Pinned to Clipboard", language: language),
                                                systemImage: "bookmark.fill",
                                                palette: palette
                                            )
                                        },
                                        onDelete: {
                                            viewModel.messages.removeAll { $0.id == msg.id }
                                        }
                                    ),
                                    onOpenModelSettings: { coordinator.openSettings(tab: .models) },
                                    onRetryError: { viewModel.retryAssistantMessage(msg) }
                                )
                                .id(msg.id)
                            }
                        }
                        if let approval = viewModel.pendingApproval {
                            InlineMCPWriteApprovalCard(
                                approval: approval,
                                palette: palette,
                                language: language,
                                onApproveOnce: {
                                    viewModel.pendingApproval = nil
                                    approval.resolveOnce(true)
                                },
                                onApproveForSession: {
                                    viewModel.approvePendingToolForSession()
                                },
                                onDeny: {
                                    viewModel.cancelPendingApproval()
                                }
                            )
                        }
                        if let statusHint = viewModel.statusHint {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small).scaleEffect(0.68)
                                Text(statusHint)
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.textSecondaryColor)
                            }
                        }
                        Color.clear
                            .frame(height: 1)
                            .id("active-win-bottom")
                            .onAppear {
                                viewModel.smartAutoScroll.reachedBottom()
                            }
                            .onDisappear {
                                if !viewModel.messages.isEmpty {
                                    viewModel.smartAutoScroll.userScrolledAway()
                                }
                            }
                    }
                    .padding(12)
                }
                .onChange(of: viewModel.messages.last?.content) { _, _ in
                    if viewModel.smartAutoScroll.shouldAutoScrollOnNewDelta() {
                        proxy.scrollTo("active-win-bottom", anchor: .bottom)
                    }
                }
                .onChange(of: viewModel.pendingApproval?.id) { _, newID in
                    if newID != nil {
                        proxy.scrollTo("active-win-bottom", anchor: .bottom)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if !viewModel.smartAutoScroll.isFollowingBottom && !viewModel.messages.isEmpty {
                        Button {
                            viewModel.smartAutoScroll.jumpToBottom()
                            withAnimation(.easeOut(duration: 0.16)) {
                                proxy.scrollTo("active-win-bottom", anchor: .bottom)
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "arrow.down")
                                    .font(.system(size: 9.5, weight: .semibold))
                                Text(L10n.text("回到最新", "Latest", language: language))
                                    .font(.system(size: 10.5, weight: .medium))
                            }
                            .foregroundStyle(palette.accentForegroundColor)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(palette.accentPrimaryColor)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(10)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.isGlass ? Color.clear : Color(hex: palette.bgWindowHex))

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            let hasInput = !viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !viewModel.droppedTextFiles.isEmpty

            VStack(spacing: 0) {
                QueuedTasksTrayView(
                    queue: viewModel.taskQueue,
                    isStreaming: viewModel.isStreaming,
                    palette: palette,
                    language: language,
                    onSteer: { id in viewModel.steerQueuedTask(id: id) },
                    onEdit: { id in viewModel.editQueuedTask(id: id) },
                    onRemove: { id in viewModel.removeQueuedTask(id: id) },
                    onClearAll: { viewModel.clearQueuedTasks() }
                )
                .padding(.top, viewModel.taskQueue.isEmpty ? 0 : 6)

                VStack(alignment: .leading, spacing: 5) {
                    if !viewModel.droppedTextFiles.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(viewModel.droppedTextFiles) { file in
                                    HStack(spacing: 4) {
                                        Image(systemName: "doc.text")
                                            .font(.system(size: 10))
                                        Text(file.fileName)
                                            .font(.system(size: 10.5, weight: .medium))
                                            .lineLimit(1)
                                        Button {
                                            viewModel.removeDroppedTextFile(file.id)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 8.5, weight: .bold))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .foregroundStyle(palette.accentInkColor)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(palette.accentSoftColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.top, 6)
                        }
                    }

                    VoiceErrorNoticeView(
                        session: viewModel.voiceSession,
                        palette: palette,
                        language: language,
                        onOpenSettings: { tab in
                            coordinator.openSettings(tab: tab)
                        }
                    )

                    ComposerMultilineTextView(
                        text: $viewModel.inputText,
                        placeholder: viewModel.isStreaming
                            ? L10n.text("继续输入…（↵ 排队，⇧↵ 换行）", "Queue follow-up… (↵ queue, ⇧↵ newline)", language: language)
                            : L10n.text("针对当前窗口提问…（↵ 发送，⇧↵ 换行）", "Ask about this window… (↵ send, ⇧↵ newline)", language: language),
                        fontSize: 12.5,
                        minHeight: 24,
                        maxHeight: 92,
                        palette: palette,
                        focusTrigger: viewModel.inputFocusTrigger,
                        onSubmit: {
                            viewModel.sendCurrentInput()
                        }
                    )
                    .padding(.horizontal, 10)
                    .padding(.top, 7)

                    HStack(spacing: 6) {
                        Spacer(minLength: 4)

                        let hasAssistantReply = viewModel.messages.last(where: { $0.role == .assistant && !$0.content.isEmpty }) != nil
                        ThemedToolbarIconButton(
                            symbol: "doc.on.doc",
                            palette: palette,
                            isActive: false,
                            isDisabled: !hasAssistantReply,
                            size: 26,
                            iconFontSize: 12.5,
                            cornerRadius: 6
                        ) {
                            viewModel.copyLatestAnswer()
                        }
                        .darkTooltip(L10n.text("复制回复", "Copy Reply", language: language), edge: .top)

                        VoiceMicButton(
                            session: viewModel.voiceSession,
                            palette: palette,
                            language: language,
                            buttonSize: 26,
                            isDisabled: false,
                            onToggle: {
                                viewModel.toggleVoiceInput()
                            }
                        )

                        ComposerPrimaryActionButton(
                            hasInput: hasInput,
                            isStreaming: viewModel.isStreaming,
                            palette: palette,
                            language: language,
                            buttonSize: 26,
                            onSendOrQueue: {
                                viewModel.sendCurrentInput()
                            },
                            onStop: {
                                viewModel.stopStreaming()
                            }
                        )
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                }
            }
            .background(palette.isGlass ? palette.paneAltTintColor : Color(hex: palette.bgWindowHex))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isDropTargeted ? palette.accentPrimaryColor : Color.clear, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                    .padding(2)
            )
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
                guard !fileProviders.isEmpty else { return false }
                for provider in fileProviders {
                    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                        let url: URL? = (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                            ?? (item as? URL)
                            ?? (item as? String).flatMap(URL.init(string:))
                        guard let url else { return }
                        Task { @MainActor in
                            viewModel.handleDroppedFileURLs([url])
                        }
                    }
                }
                return true
            }
            .onKeyPress(.escape) {
                if viewModel.voiceSession.state.isBusy {
                    viewModel.voiceSession.cancel()
                    return .handled
                }
                return .ignored
            }
        }
        .background(ThemeWindowBackdrop(theme: theme, palette: palette).ignoresSafeArea())
        .preferredColorScheme(theme.swiftUIColorScheme)
        .environment(\.locale, language.locale)
        .tint(palette.accentPrimaryColor)
        .themedWindowSlimScrollbars(palette: palette)
        .ignoresSafeArea(.container, edges: .top)
    }
}
