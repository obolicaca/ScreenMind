import AIEngine
import AppKit
import CaptureEngine
import OCREngine
import ScreenMindCore
import ScreenMindStorage
import SwiftUI

/// Compact floating `NSPanel` controller for `⌥⌘A` "Capture Frontmost Window & Ask AI" (`FR-04.2`).
/// Width 440pt, adaptive height from 370pt up to 560pt as streaming responses grow;
/// reuses shared `ChatBubbleView` and `MCPWriteApprovalSheet` with seamless "展开至双栏问答 ↗" handoff.
@MainActor
final class ActiveWindowAIController: NSObject, NSWindowDelegate {
    private unowned let coordinator: AppCoordinator
    let viewModel: ActiveWindowAIViewModel
    private var panel: NSPanel?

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
        adaptPanelHeight(to: 370, animate: false)
        positionNearMouseOrCenter(targetPanel)
        targetPanel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        viewModel.voiceSession.cancel()
        viewModel.stopStreaming()
        panel?.orderOut(nil)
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
            styleMask: [.titled, .closable, .fullSizeContentView, .resizable],
            backing: .buffered,
            defer: false
        )
        created.title = "抓窗口问 AI"
        created.titleVisibility = .hidden
        created.titlebarAppearsTransparent = true
        created.level = .floating
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        created.isMovableByWindowBackground = true
        created.minSize = NSSize(width: 400, height: 340)
        created.maxSize = NSSize(width: 540, height: 560)
        created.isReleasedWhenClosed = false
        created.contentViewController = hosting
        created.delegate = self
        self.panel = created
        return created
    }

    private func adaptPanelHeight(to desiredHeight: CGFloat, animate: Bool = true) {
        guard let panel else { return }
        let clamped = min(max(370, desiredHeight), 560)
        var frame = panel.frame
        guard abs(frame.height - clamped) >= 18 else { return }
        let delta = clamped - frame.height
        frame.origin.y -= delta
        frame.size.height = clamped
        if let visible = panel.screen?.visibleFrame {
            frame.origin.y = max(visible.minY + 12, frame.origin.y)
        }
        panel.setFrame(frame, display: true, animate: animate)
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

    func windowWillClose(_ notification: Notification) {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        viewModel.voiceSession.cancel()
        viewModel.stopStreaming()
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
        self.sourceAppName = sourceAppName.isEmpty ? (asset.sourceTitle ?? "当前活动窗口") : sourceAppName
        self.messages = []
        self.inputText = ""
        self.statusHint = nil

        Task {
            do {
                quickPrompts = try await coordinator.storage.listPrompts()
            } catch {
                AppLogger.storage.error("Failed loading quick prompts for active window AI: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func sendQuickPrompt(_ prompt: AIPromptTemplate) {
        if isStreaming {
            taskQueue.enqueue(prompt: prompt.promptBody)
        } else {
            runTurn(prompt: prompt.promptBody)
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
        guard !trimmed.isEmpty else { return }
        inputText = ""
        if isStreaming {
            taskQueue.enqueue(prompt: trimmed)
        } else {
            runTurn(prompt: trimmed)
        }
    }

    func steerQueuedTask(id: UUID) {
        guard let task = taskQueue.steer(id: id) else { return }
        let wasStreaming = isStreaming
        if wasStreaming {
            freezeActiveAssistant(fallbackText: "（已被引导指令切入）")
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
        freezeActiveAssistant(fallbackText: "（已停止生成）")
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
            "已复制 AI 回答",
            systemImage: "doc.on.doc",
            palette: coordinator.settingsStore.settings.theme.palette
        )
    }

    private func runTurn(prompt: String, isSteering: Bool = false) {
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
                    errorMessage: "请先在「偏好设置 → 大模型」配置默认模型、Base URL 与 Keychain API Key。"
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
            webSearchEnabled: settings.aiWebSearchEnabledByDefault,
            webSearchBackend: WebSearchBackend.from(settingValue: settings.defaultAISearchBackend),
            searxngBaseURL: settings.searxngBaseURL,
            includeCitations: settings.includeSearchCitations,
            enabledMCPServers: settings.enabledMCPServerNames,
            confirmBeforeWriteMCPTool: settings.confirmBeforeWriteMCPTool
        )

        isStreaming = true
        statusHint = isSteering ? "已切入引导指令，正在响应…" : "正在分析「\(sourceAppName)」画面…"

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
                        self.statusHint = "正在通过 \(backend.displayName) 检索…"
                    case let .webSearchCompleted(citations):
                        self.mutateAssistant(id: assistantID) { $0.citations = citations }
                    case let .reasoningDelta(delta):
                        self.statusHint = "模型深度思考中…"
                        self.mutateAssistant(id: assistantID) { $0.reasoningContent += delta }
                    case let .textDelta(delta):
                        self.statusHint = nil
                        self.mutateAssistant(id: assistantID) { $0.content += delta }
                        self.updateAdaptiveHeight()
                    case let .toolCallRequested(serverName, call, isMutating):
                        self.statusHint = "调用 MCP 工具：\(serverName)/\(call.name)…"
                        self.mutateAssistant(id: assistantID) { msg in
                            msg.toolCalls.append(
                                ChatDisplayToolCall(
                                    id: call.id,
                                    serverName: serverName,
                                    toolName: call.name,
                                    isMutating: isMutating,
                                    status: isMutating && context.confirmBeforeWriteMCPTool ? .awaitingApproval : .running
                                )
                            )
                        }
                    case .toolApprovalRequired:
                        self.statusHint = "等待用户确认写入类 MCP 工具…"
                    case let .toolExecutionFinished(_, callID, _, result):
                        self.mutateAssistant(id: assistantID) { msg in
                            if let idx = msg.toolCalls.firstIndex(where: { $0.id == callID }) {
                                if result.isError && result.content.localizedCaseInsensitiveContains("denied") {
                                    msg.toolCalls[idx].status = .denied
                                } else {
                                    msg.toolCalls[idx].status = result.isError ? .failed : .completed
                                }
                                msg.toolCalls[idx].resultSummary = String(result.content.prefix(160))
                            }
                        }
                    case let .agentEnd(finalText, _, citations):
                        self.mutateAssistant(id: assistantID) { msg in
                            if msg.content.isEmpty && !finalText.isEmpty { msg.content = finalText }
                            if !citations.isEmpty { msg.citations = citations }
                        }
                    default:
                        break
                    }
                }
                guard self.turnGeneration == runGen else { return }
                self.mutateAssistant(id: assistantID) { $0.isStreaming = false }
                self.activeAssistantID = nil
                self.updateAdaptiveHeight()
                if let next = self.taskQueue.dequeueNext() {
                    self.runTurn(prompt: next.prompt)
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
        await withCheckedContinuation { cont in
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

    private var palette: ThemePalette {
        settingsStore.settings.theme.palette
    }

    private var language: AppLanguage {
        settingsStore.settings.language
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Spacer().frame(width: 56)

                HStack(spacing: 5) {
                    Image(systemName: "macwindow")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                    Text(viewModel.sourceAppName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    viewModel.expandToSplitWindow()
                } label: {
                    HStack(spacing: 3) {
                        Text("展开至双栏问答")
                            .font(.system(size: 11.2, weight: .medium))
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(hex: palette.bgCanvasHex))
                    .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .stroke(Color.black.opacity(0.08), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .darkTooltip("无损携带当前窗口截图、OCR 与全部历史消息进入双栏工作台", edge: .bottom)
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(Color(hex: palette.bgWindowHex))

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                if let asset = viewModel.asset {
                    HStack(spacing: 10) {
                        Image(nsImage: asset.makeNSImage())
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 78, height: 48)
                            .background(Color(hex: palette.bgCanvasHex))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(Color.black.opacity(0.10), lineWidth: 1)
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text("已静默捕获当前活动窗口（\(Int(asset.pixelSize.width)) × \(Int(asset.pixelSize.height)) px）")
                                .font(.system(size: 11.2, weight: .medium))
                                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                            let ocrLen = viewModel.ocrResult?.text.count ?? 0
                            Text(ocrLen > 0 ? "离线 Vision OCR 已同步提取 \(ocrLen) 字符辅助理解" : "将直接以多模态图像发送给模型分析")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color(hex: palette.textSecondaryHex))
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
                                        Text(prompt.name).font(.system(size: 11.2, weight: .medium))
                                    }
                                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(Color(hex: palette.bgWindowHex))
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .stroke(Color.black.opacity(0.09), lineWidth: 1)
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
            .background(Color(hex: palette.bgPaneAltHex))

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if viewModel.messages.isEmpty {
                            Text("点击上方快捷指令或在下方直接提问关于「\(viewModel.sourceAppName)」的任何问题。")
                                .font(.system(size: 12))
                                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                                .padding(.top, 16)
                        } else {
                            ForEach(viewModel.messages) { msg in
                                ChatBubbleView(
                                    message: msg,
                                    palette: palette,
                                    fontSize: 12.4,
                                    onOpenModelSettings: { coordinator.openSettings(tab: .models) }
                                )
                                .id(msg.id)
                            }
                        }
                        if let statusHint = viewModel.statusHint {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small).scaleEffect(0.68)
                                Text(statusHint)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            }
                        }
                        Color.clear.frame(height: 1).id("active-win-bottom")
                    }
                    .padding(12)
                }
                .onChange(of: viewModel.messages.last?.content) { _, _ in
                    proxy.scrollTo("active-win-bottom", anchor: .bottom)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: palette.bgWindowHex))

            Divider()

            let hasInput = !viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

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
                            ? L10n.text("输入下一条指令…（回车排队，⌘/⇧+回车换行）", "Queue follow-up… (Return to queue, ⌘/⇧+Return for newline)", language: language)
                            : L10n.text("针对当前窗口继续提问…（回车发送，⌘/⇧+回车换行）", "Ask about this window… (Return to send, ⌘/⇧+Return for newline)", language: language),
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
                        Button {
                            viewModel.copyLatestAnswer()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 10.5, weight: .medium))
                                Text(L10n.text("复制回答", "Copy", language: language))
                                    .font(.system(size: 10.6, weight: .medium))
                            }
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(Color(hex: palette.bgCanvasHex))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .darkTooltip("复制最新回答", edge: .top)
                        .disabled(viewModel.messages.last(where: { $0.role == .assistant }) == nil)

                        Spacer(minLength: 4)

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

                        if viewModel.isStreaming {
                            Button {
                                viewModel.stopStreaming()
                            } label: {
                                Image(systemName: "stop.fill")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(hasInput ? Color(hex: palette.statusDangerHex) : .white)
                                    .frame(width: 26, height: 26)
                                    .background(
                                        hasInput
                                            ? Color(hex: palette.statusDangerHex).opacity(0.12)
                                            : Color(hex: palette.statusDangerHex)
                                    )
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .darkTooltip("停止生成（保留队列）", edge: .top)

                            if hasInput {
                                Button {
                                    viewModel.sendCurrentInput()
                                } label: {
                                    Image(systemName: "text.badge.plus")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 26, height: 26)
                                        .background(Color(hex: palette.accentPrimaryHex))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .darkTooltip("加入排队 (↵)", edge: .top)
                            }
                        } else {
                            Button {
                                viewModel.sendCurrentInput()
                            } label: {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 26, height: 26)
                                    .background(
                                        hasInput
                                            ? Color(hex: palette.accentPrimaryHex)
                                            : Color(hex: palette.textSecondaryHex).opacity(0.35)
                                    )
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!hasInput)
                            .darkTooltip("发送提问 (↵，⌘/⇧+↵ 换行)", edge: .top)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                }
            }
            .background(Color(hex: palette.bgWindowHex))
            .onKeyPress(.escape) {
                if viewModel.voiceSession.state.isBusy {
                    viewModel.voiceSession.cancel()
                    return .handled
                }
                return .ignored
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .sheet(
            item: $viewModel.pendingApproval,
            onDismiss: { viewModel.cancelPendingApproval() }
        ) { approval in
            MCPWriteApprovalSheet(approval: approval, palette: palette)
        }
    }
}
