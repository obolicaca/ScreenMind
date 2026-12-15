import AIEngine
import AppKit
import CaptureEngine
import OCREngine
import ScreenMindCore
import ScreenMindStorage
import SwiftUI

/// Compact floating `NSPanel` for `⌥⌘A` "Capture Frontmost Window & Ask AI" (`FR-04.2`).
/// Displays source app badge + thumbnail, 4 quick prompts, streaming multimodal reasoning/Markdown answers,
/// and a one-click "展开至双栏问答 ↗" handoff that transfers full context & messages losslessly into `OCRAISplitWindowController`.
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
    }

    func present(asset: CapturedImageAsset, ocrResult: OCRResult?, sourceAppName: String) {
        viewModel.load(asset: asset, ocrResult: ocrResult, sourceAppName: sourceAppName)
        let targetPanel = ensurePanel()
        positionNearMouseOrCenter(targetPanel)
        targetPanel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        viewModel.stopStreaming()
        panel?.orderOut(nil)
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel {
            return existing
        }
        let view = ActiveWindowAIPanelView(
            viewModel: viewModel,
            settingsStore: coordinator.settingsStore
        )
        let hosting = NSHostingController(rootView: view)
        let created = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 470),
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
        created.minSize = NSSize(width: 400, height: 360)
        created.maxSize = NSSize(width: 540, height: 640)
        created.isReleasedWhenClosed = false
        created.contentViewController = hosting
        created.delegate = self
        self.panel = created
        return created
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
    @Published var isStreaming: Bool = false
    @Published var statusHint: String?
    @Published var pendingApproval: PendingMCPApproval?

    private var streamTask: Task<Void, Never>?

    var onClose: (() -> Void)?
    var onExpandToSplit: ((CapturedImageAsset, OCRResult?, [ChatDisplayMessage]) -> Void)?

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    func load(asset: CapturedImageAsset, ocrResult: OCRResult?, sourceAppName: String) {
        stopStreaming()
        self.asset = asset
        self.pngData = asset.pngData()
        self.ocrResult = ocrResult
        self.sourceAppName = sourceAppName.isEmpty ? (asset.sourceTitle ?? "当前活动窗口") : sourceAppName
        self.messages = []
        self.inputText = ""
        self.statusHint = nil

        Task {
            quickPrompts = (try? await coordinator.storage.listPrompts()) ?? []
        }
    }

    func sendQuickPrompt(_ prompt: AIPromptTemplate) {
        inputText = prompt.promptBody
        sendCurrentInput()
    }

    func sendCurrentInput() {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        inputText = ""
        runTurn(prompt: trimmed)
    }

    func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
        if let pending = pendingApproval {
            pendingApproval = nil
            pending.resolve(false)
        }
        isStreaming = false
        statusHint = nil
    }

    func expandToSplitWindow() {
        guard let asset else { return }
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

    private func runTurn(prompt: String) {
        streamTask?.cancel()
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
                    errorMessage: "请先在「偏好设置 → 大模型」配置默认模型与 Base URL。"
                )
            )
            return
        }

        let assistantID = UUID()
        messages.append(ChatDisplayMessage(id: assistantID, role: .assistant, content: "", isStreaming: true))

        let history: [AIMessage] = messages
            .filter { $0.id != assistantID && ($0.role == .user || $0.role == .assistant) && !$0.content.isEmpty }
            .map { AIMessage(role: $0.role, content: $0.content) }

        let config = AIProviderConfig(kind: providerKind, baseURL: baseURL, modelName: model)
        let context = AgentContextInput(
            ocrText: ocrResult?.text.isEmpty == false ? ocrResult?.text : nil,
            imagePNGData: pngData,
            webSearchEnabled: settings.aiWebSearchEnabledByDefault,
            webSearchBackend: WebSearchBackend.fromSettingLabel(settings.defaultAISearchBackend),
            searxngBaseURL: settings.searxngBaseURL,
            includeCitations: settings.includeSearchCitations,
            enabledMCPServers: settings.enabledMCPServerNames,
            confirmBeforeWriteMCPTool: settings.confirmBeforeWriteMCPTool
        )

        isStreaming = true
        statusHint = "正在分析「\(sourceAppName)」画面…"

        streamTask = Task { [weak self] in
            guard let self else { return }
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
                    switch event {
                    case let .reasoningDelta(delta):
                        self.statusHint = "模型深度思考中…"
                        self.mutateAssistant(id: assistantID) { $0.reasoningContent += delta }
                    case let .textDelta(delta):
                        self.statusHint = nil
                        self.mutateAssistant(id: assistantID) { $0.content += delta }
                    case let .webSearchCompleted(citations):
                        self.mutateAssistant(id: assistantID) { $0.citations = citations }
                    case let .agentEnd(finalText, _, citations):
                        self.mutateAssistant(id: assistantID) { msg in
                            if msg.content.isEmpty && !finalText.isEmpty { msg.content = finalText }
                            if !citations.isEmpty { msg.citations = citations }
                        }
                    default:
                        break
                    }
                }
                self.mutateAssistant(id: assistantID) { $0.isStreaming = false }
                self.isStreaming = false
                self.statusHint = nil
            } catch is CancellationError {
                self.mutateAssistant(id: assistantID) { $0.isStreaming = false }
                self.isStreaming = false
                self.statusHint = nil
            } catch {
                self.mutateAssistant(id: assistantID) { msg in
                    msg.isStreaming = false
                    msg.errorMessage = error.localizedDescription
                }
                self.isStreaming = false
                self.statusHint = nil
            }
        }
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
    @ObservedObject var settingsStore: SettingsStore

    private var palette: ThemePalette {
        settingsStore.settings.theme.palette
    }

    var body: some View {
        VStack(spacing: 0) {
            // Compact floating titlebar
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
                .help("无损携带当前窗口截图、OCR 与全部历史消息进入 1080pt 双栏工作台")
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(Color(hex: palette.bgWindowHex))

            Divider()

            // Captured thumbnail & quick prompts header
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
                                        Image(systemName: prompt.icon)
                                            .font(.system(size: 10.5))
                                        Text(prompt.name)
                                            .font(.system(size: 11.2, weight: .medium))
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
                                .disabled(viewModel.isStreaming)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color(hex: palette.bgPaneAltHex))

            Divider()

            // Streaming chat messages
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if viewModel.messages.isEmpty {
                        Text("点击上方快捷指令或在下方直接提问关于「\(viewModel.sourceAppName)」的任何问题。")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            .padding(.top, 16)
                    } else {
                        ForEach(viewModel.messages) { msg in
                            if msg.role == .user {
                                HStack {
                                    Spacer(minLength: 32)
                                    Text(msg.content)
                                        .font(.system(size: 12.5))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .background(Color(hex: palette.bgCanvasHex))
                                        .clipShape(RoundedRectangle(cornerRadius: 9))
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 6) {
                                    if !msg.content.isEmpty {
                                        NativeMarkdownView(markdown: msg.content, palette: palette, baseFontSize: 12.5)
                                    } else if msg.isStreaming && msg.errorMessage == nil {
                                        HStack(spacing: 6) {
                                            ProgressView().controlSize(.small).scaleEffect(0.7)
                                            Text(viewModel.statusHint ?? "正在生成回答…")
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                                        }
                                    }
                                    if let err = msg.errorMessage {
                                        Text(err)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(Color(hex: palette.statusDangerHex))
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(hex: palette.bgPaneAltHex))
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                            }
                        }
                    }
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: palette.bgWindowHex))

            Divider()

            // Compact bottom input bar
            HStack(spacing: 7) {
                Button {
                    viewModel.copyLatestAnswer()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("复制最新回答")
                .disabled(viewModel.messages.last(where: { $0.role == .assistant }) == nil)

                TextField("针对当前窗口继续提问…（回车发送）", text: $viewModel.inputText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .onSubmit {
                        if !viewModel.isStreaming {
                            viewModel.sendCurrentInput()
                        }
                    }

                if viewModel.isStreaming {
                    Button {
                        viewModel.stopStreaming()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Color(hex: palette.statusDangerHex))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        viewModel.sendCurrentInput()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Color(hex: palette.accentPrimaryHex))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(hex: palette.bgWindowHex))
        }
        .ignoresSafeArea(.container, edges: .top)
        .sheet(item: $viewModel.pendingApproval) { approval in
            MCPWriteApprovalSheet(approval: approval, palette: palette)
        }
    }
}
