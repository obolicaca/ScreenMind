import AIEngine
import ScreenMindCore
import SwiftUI
import UniformTypeIdentifiers

/// Right column AI Q&A mode (`FR-03.1` & `FR-03.2`):
/// Overflow-safe 38pt equal-height toolbar, streaming Markdown + collapsible thinking chain,
/// `[1][2]` clickable citations, MCP tool pills + safe approval sheet, and bottom composer
/// with upward recent-5 clipboard reference popover.
struct RightAIChatPaneView: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    @ObservedObject var settingsStore: SettingsStore

    @State private var showModelPopover = false
    @State private var showWebSearchPopover = false
    @State private var showMCPPopover = false
    @State private var showPersonaPopover = false
    @State private var showPromptManagerPopover = false
    @State private var showHistoryPopover = false
    @State private var showClipboardPopover = false
    @State private var modelRetryTargetMessage: ChatDisplayMessage?
    @State private var isDropTargeted = false
    @State private var slashSelectedIndex: Int = 0
    @State private var slashDismissedText: String?

    private var activeSlashItems: [AISlashCommandItem] {
        guard slashDismissedText != viewModel.composerText,
              let query = AISlashCommandFilter.activeQuery(from: viewModel.composerText) else {
            return []
        }
        return AISlashCommandFilter.filter(viewModel.slashCommandItems, query: query)
    }

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var language: AppLanguage {
        settingsStore.settings.language
    }

    private func t(_ zh: String, _ en: String) -> String {
        L10n.text(zh, en, language: language)
    }

    var body: some View {
        VStack(spacing: 10) {
            rightToolbar
            conversationCard
            composerCard
        }
        .padding(.top, 10)
        .padding(.bottom, 12)
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .background(palette.isGlass ? Color.clear : Color(hex: palette.bgPaneAltHex))
        .onDisappear {
            viewModel.voiceSession.cancel()
        }
        .onKeyPress(.escape) {
            if !activeSlashItems.isEmpty {
                slashDismissedText = viewModel.composerText
                return .handled
            }
            if viewModel.voiceSession.state.isBusy {
                viewModel.voiceSession.cancel()
                return .handled
            }
            return .ignored
        }
        .onChange(of: showModelPopover) { _, isOpen in
            if !isOpen {
                modelRetryTargetMessage = nil
            }
        }
        .onChange(of: viewModel.composerText) { _, newValue in
            if slashDismissedText != nil && slashDismissedText != newValue {
                slashDismissedText = nil
            }
            slashSelectedIndex = 0
        }
    }

    // MARK: - Overflow-Safe Single-Row 38pt Rounded Toolbar

    private var rightToolbar: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    modelSelectorButton

                    toolbarDivider

                    toolbarIconButton(
                        symbol: "globe",
                        tooltip: viewModel.webSearchEnabled
                            ? t("AI 联网融合搜索：已开启（\(viewModel.webSearchBackend.localizedDisplayName(for: language))）", "AI Web Search: On (\(viewModel.webSearchBackend.localizedDisplayName(for: language)))")
                            : t("AI 联网融合搜索（点击配置与开关）", "AI Web Search (Click to Toggle & Configure)"),
                        active: viewModel.webSearchEnabled
                    ) {
                        showWebSearchPopover.toggle()
                    }
                    .compactPopover(isPresented: $showWebSearchPopover, palette: palette, edge: .bottom) {
                        RightAIChatWebSearchPopover(viewModel: viewModel, settingsStore: settingsStore, palette: palette)
                    }

                    mcpToolbarButton

                    toolbarIconButton(
                        symbol: viewModel.sessionPersona.icon,
                        tooltip: t(
                            "会话角色：\(viewModel.sessionPersona.localizedTitle(for: language))",
                            "Session Persona: \(viewModel.sessionPersona.localizedTitle(for: language))"
                        ),
                        active: viewModel.sessionPersona != .defaultAssistant || showPersonaPopover
                    ) {
                        showPersonaPopover.toggle()
                    }
                    .compactPopover(isPresented: $showPersonaPopover, palette: palette, edge: .bottom, allowsKeyboardFocus: true) {
                        RightAIChatPersonaPopover(viewModel: viewModel, palette: palette, language: language) {
                            showPersonaPopover = false
                        }
                    }

                    toolbarDivider

                    ForEach(viewModel.quickPrompts.prefix(4)) { prompt in
                        let promptTitle = prompt.localizedDisplayName(for: language)
                        toolbarIconButton(
                            symbol: prompt.icon,
                            tooltip: viewModel.isStreamingChat
                                ? t("快捷指令：\(promptTitle)（点击加入排队）", "Quick Prompt: \(promptTitle) (Queue)")
                                : t("快捷指令：\(promptTitle)", "Quick Prompt: \(promptTitle)"),
                            active: false
                        ) {
                            viewModel.sendQuickPrompt(prompt)
                        }
                    }

                    toolbarIconButton(
                        symbol: "plus.circle",
                        tooltip: t("管理自定义快捷指令", "Manage Quick Prompts"),
                        active: showPromptManagerPopover
                    ) {
                        showPromptManagerPopover.toggle()
                    }
                    .compactPopover(isPresented: $showPromptManagerPopover, palette: palette, edge: .bottom, allowsKeyboardFocus: true) {
                        RightAIChatPromptManagerPopover(viewModel: viewModel, palette: palette, language: language)
                    }
                }
                .padding(.vertical, 2)
            }

            toolbarDivider

            HStack(spacing: 2) {
                toolbarIconButton(
                    symbol: "clock.arrow.circlepath",
                    tooltip: L10n.text("历史 AI 会话（SQLite 本地持久化）", "Conversation History", language: language),
                    active: showHistoryPopover
                ) {
                    showHistoryPopover.toggle()
                }
                .compactPopover(isPresented: $showHistoryPopover, palette: palette, edge: .bottom) {
                    RightAIChatHistoryPopover(viewModel: viewModel, palette: palette, language: language) {
                        showHistoryPopover = false
                    }
                }

                toolbarIconButton(symbol: "doc.on.doc", tooltip: t("复制最新回答", "Copy Latest Reply"), active: false) {
                    viewModel.copyLatestAssistantReply()
                }

                toolbarIconButton(
                    symbol: "arrow.clockwise",
                    tooltip: t("重新生成最新回答", "Regenerate Latest Reply"),
                    active: false,
                    disabled: viewModel.isStreamingChat || viewModel.messages.isEmpty
                ) {
                    viewModel.regenerateLastReply()
                }

                toolbarIconButton(
                    symbol: "trash",
                    tooltip: t("清空对话", "Clear Chat"),
                    active: false,
                    disabled: viewModel.messages.isEmpty
                ) {
                    viewModel.clearConversation()
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 38)
        .background(palette.cardSurfaceColor)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
    }

    private var mcpToolbarButton: some View {
        ZStack(alignment: .topTrailing) {
            ThemedToolbarIconButton(
                symbol: "point.3.connected.trianglepath.dotted",
                palette: palette,
                isActive: !viewModel.mcpEnabledServers.isEmpty,
                size: 24,
                iconFontSize: 12.2
            ) {
                Task { await viewModel.refreshMCPServers() }
                showMCPPopover.toggle()
            }

            if !viewModel.mcpEnabledServers.isEmpty {
                Text("\(viewModel.mcpEnabledServers.count)")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(palette.accentForegroundColor)
                    .padding(.horizontal, 3)
                    .background(palette.accentPrimaryColor)
                    .clipShape(Capsule())
                    .offset(x: 3, y: -2)
                    .allowsHitTesting(false)
            }
        }
        .darkTooltip(
            L10n.text(
                "MCP 工具 (\(viewModel.mcpEnabledServers.count))",
                "MCP Tools (\(viewModel.mcpEnabledServers.count))",
                language: language
            ),
            edge: .bottom
        )
        .compactPopover(isPresented: $showMCPPopover, palette: palette, edge: .bottom) {
            RightAIChatMCPPopover(viewModel: viewModel, palette: palette, language: language) {
                showMCPPopover = false
            }
        }
    }

    private var modelSelectorButton: some View {
        let trimmedModel = viewModel.activeModelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayModelName = trimmedModel.isEmpty
            ? L10n.text("未选择模型", "Select Model", language: language)
            : trimmedModel

        return Button {
            showModelPopover.toggle()
            if showModelPopover && viewModel.availableModelInfos.isEmpty && !viewModel.isFetchingModels {
                Task { await viewModel.refreshAvailableModelsSilently() }
            }
        } label: {
            HStack(spacing: 5) {
                Text(displayModelName)
                    .font(.system(size: 11.8, weight: .medium))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    .lineLimit(1)
                    .truncationMode(.middle)

                if viewModel.isFetchingModels {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.62)
                        .frame(width: 10, height: 10)
                } else {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(
                            showModelPopover
                                ? palette.accentInkColor
                                : palette.textSecondaryColor
                        )
                        .rotationEffect(.degrees(showModelPopover ? 180 : 0))
                        .animation(.easeInOut(duration: 0.16), value: showModelPopover)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .frame(maxWidth: 162, alignment: .leading)
            .background(
                showModelPopover
                    ? palette.accentSoftColor
                    : palette.controlFillColor
            )
            .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .stroke(
                        showModelPopover
                            ? palette.accentPrimaryColor.opacity(0.55)
                            : palette.cardBorderColor,
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .darkTooltip(L10n.text("切换模型", "Switch Model", language: language), edge: .bottom)
        .compactPopover(isPresented: $showModelPopover, palette: palette, edge: .bottom, allowsKeyboardFocus: true) {
            ModelSelectorPopoverView(
                models: viewModel.availableModelInfos,
                activeModelID: viewModel.activeModelName,
                activeProviderKind: viewModel.activeProviderKind,
                isFetchingModels: viewModel.isFetchingModels,
                palette: palette,
                language: language,
                allowCustomModelApply: true,
                onSelectModel: { modelID in
                    if let target = modelRetryTargetMessage {
                        modelRetryTargetMessage = nil
                        viewModel.retryAssistantMessageWithModel(target, modelID: modelID)
                    } else {
                        viewModel.selectModel(modelID)
                    }
                },
                onSwitchProvider: { kind in
                    viewModel.switchProvider(kind)
                },
                onRefreshModels: {
                    Task { await viewModel.refreshAvailableModelsSilently(allowInteractiveKeychainRead: true) }
                },
                onOpenModelSettings: {
                    viewModel.openInlineSettings(tab: .models)
                },
                onDismiss: {
                    showModelPopover = false
                }
            )
        }
    }

    private var toolbarDivider: some View {
        Rectangle()
            .fill(palette.subtleBorderColor)
            .frame(width: 1, height: 16)
            .padding(.horizontal, 1)
    }

    private func toolbarIconButton(
        symbol: String,
        tooltip: String,
        active: Bool,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        ThemedToolbarIconButton(
            symbol: symbol,
            palette: palette,
            isActive: active,
            isDisabled: disabled,
            size: 24,
            iconFontSize: 12.2,
            action: action
        )
        .darkTooltip(tooltip, edge: .bottom)
    }

    // MARK: - Conversation List Card

    private var conversationCard: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if viewModel.messages.isEmpty {
                            emptyConversationPlaceholder
                        } else {
                            ForEach(viewModel.messages) { msg in
                                ChatBubbleView(
                                    message: msg,
                                    palette: palette,
                                    language: language,
                                    isSpeaking: viewModel.speakingMessageID == msg.id,
                                    actions: messageActionHandlers(for: msg),
                                    onOpenModelSettings: { viewModel.openInlineSettings(tab: .models) },
                                    onRetryError: { viewModel.retryAssistantMessage(msg) },
                                    onSwitchModelError: {
                                        modelRetryTargetMessage = msg
                                        showModelPopover = true
                                    }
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
                            .id("mcp-inline-approval")
                        }

                        if let statusHint = viewModel.activeStatusHint {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small).scaleEffect(0.7)
                                Text(statusHint)
                                    .font(.system(size: 11.2))
                                    .foregroundStyle(palette.textSecondaryColor)
                            }
                            .padding(.horizontal, 4)
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("chat-bottom-anchor")
                            .onAppear {
                                viewModel.smartAutoScroll.reachedBottom()
                            }
                            .onDisappear {
                                if !viewModel.messages.isEmpty {
                                    viewModel.smartAutoScroll.userScrolledAway()
                                }
                            }
                    }
                    .padding(14)
                }
                .onChange(of: viewModel.messages.last?.content) { _, _ in
                    if viewModel.smartAutoScroll.shouldAutoScrollOnNewDelta() {
                        proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
                    }
                }
                .onChange(of: viewModel.messages.count) { _, _ in
                    if viewModel.smartAutoScroll.shouldAutoScrollOnNewDelta() {
                        proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
                    }
                }
                .onChange(of: viewModel.pendingApproval?.id) { _, newID in
                    if newID != nil {
                        proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
                    }
                }

                if !viewModel.smartAutoScroll.isFollowingBottom && !viewModel.messages.isEmpty {
                    Button {
                        viewModel.smartAutoScroll.jumpToBottom()
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 10, weight: .semibold))
                            Text(t("回到最新", "Latest"))
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(palette.accentForegroundColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(palette.accentPrimaryColor)
                        .clipShape(Capsule())
                        .shadow(color: Color.black.opacity(0.16), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 14)
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.cardSurfaceColor)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
    }

    private func messageActionHandlers(for msg: ChatDisplayMessage) -> ChatMessageActionHandlers {
        if msg.role == .user {
            return ChatMessageActionHandlers(
                onCopyPlainText: { viewModel.copyMessagePlainText(msg) },
                onQuote: { viewModel.quoteMessageIntoComposer(msg) },
                onPinToClipboard: { viewModel.pinMessageToSuperClipboard(msg) },
                onSendToTranslation: { viewModel.sendUserMessageToTranslation(msg) },
                onEditResend: { viewModel.editAndResendUserMessage(msg) },
                onDelete: { viewModel.deleteChatMessage(msg) }
            )
        } else {
            return ChatMessageActionHandlers(
                onCopyPlainText: { viewModel.copyMessagePlainText(msg) },
                onCopyMarkdown: { viewModel.copyMessageMarkdown(msg) },
                onRetry: { viewModel.retryAssistantMessage(msg) },
                onSwitchModelRetry: {
                    modelRetryTargetMessage = msg
                    showModelPopover = true
                },
                onQuote: { viewModel.quoteMessageIntoComposer(msg) },
                onToggleSpeak: { viewModel.toggleSpeakChatMessage(msg) },
                onPinToClipboard: { viewModel.pinMessageToSuperClipboard(msg) },
                onExportMarkdown: { viewModel.exportAssistantMessageMarkdown(msg) },
                onDelete: { viewModel.deleteChatMessage(msg) }
            )
        }
    }

    private var emptyConversationPlaceholder: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.accentInkColor)
                    .frame(width: 28, height: 28)
                    .background(palette.accentSoftColor)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(t("所捕获即所问答", "Ask Anything You Capture"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)
                    Text(t(
                        "自动携带左侧原文与截图，支持联网与 MCP 工具。",
                        "Includes OCR text & screenshot, with web search and MCP tools."
                    ))
                        .font(.system(size: 11.2))
                        .foregroundStyle(palette.textSecondaryColor)
                }
            }

            if !viewModel.quickPrompts.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(viewModel.quickPrompts.prefix(4)) { prompt in
                        Button {
                            viewModel.sendQuickPrompt(prompt)
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: prompt.icon)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.accentInkColor)
                                Text(prompt.localizedDisplayName(for: language))
                                    .font(.system(size: 12.2, weight: .medium))
                                    .foregroundStyle(palette.textPrimaryColor)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(palette.isGlass ? palette.controlFillColor : Color(hex: palette.bgPaneAltHex))
                            .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                    .stroke(palette.cardBorderColor, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(4)
    }

    // MARK: - Bottom Composer Card (Direction B: Codex Recessed Queue Tray + Inline Chips + Strict 2 Buttons)

    private var composerCard: some View {
        let hasInput = !viewModel.composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !viewModel.inlineComposerReferences.isEmpty
            || !viewModel.droppedTextFiles.isEmpty
        let slashItems = activeSlashItems

        return VStack(spacing: 6) {
            if !slashItems.isEmpty {
                slashCommandMenu(items: slashItems)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            VStack(spacing: 0) {
                QueuedTasksTrayView(
                    queue: viewModel.taskQueue,
                    isStreaming: viewModel.isStreamingChat,
                    palette: palette,
                    language: language,
                    onSteer: { id in viewModel.steerQueuedTask(id: id) },
                    onEdit: { id in viewModel.editQueuedTask(id: id) },
                    onRemove: { id in viewModel.removeQueuedTask(id: id) },
                    onClearAll: { viewModel.clearQueuedTasks() }
                )

                VStack(alignment: .leading, spacing: 6) {
                    contextChipsStrip

                    VoiceErrorNoticeView(
                        session: viewModel.voiceSession,
                        palette: palette,
                        language: language,
                        onOpenSettings: { tab in
                            viewModel.openInlineSettings(tab: tab)
                        }
                    )

                    // Full-width multi-line composer with true inline soft-mint reference chips (Fig 6 & Fig 7)
                    ComposerMultilineTextView(
                        text: $viewModel.composerText,
                        inlineReferences: $viewModel.inlineComposerReferences,
                        pendingInsertion: viewModel.pendingInlineInsertion,
                        placeholder: L10n.text("继续提问或输入 / 唤起指令…（↵ 发送，⇧↵ 换行）", "Ask or type / for commands… (↵ send, ⇧↵ newline)", language: language),
                        fontSize: 12.8,
                        minHeight: 28,
                        maxHeight: 112,
                        palette: palette,
                        focusTrigger: viewModel.composerFocusTrigger,
                        onConsumeInsertion: {
                            viewModel.pendingInlineInsertion = nil
                        },
                        onPasteImage: { pngData, pixelSize, fileName in
                            viewModel.attachPastedImage(pngData: pngData, pixelSize: pixelSize, fileName: fileName)
                        },
                        onPreviewReference: { reference in
                            viewModel.previewInlineImageReference(reference)
                        },
                        onSpecialKeyDown: { keyCode in
                            handleSlashKeyNavigation(keyCode: keyCode)
                        },
                        onSubmit: {
                            viewModel.sendCurrentComposerMessage()
                        }
                    )
                    .padding(.horizontal, 12)
                    .padding(.top, hasAnyContextChip ? 2 : 9)

                    // Clean bottom row: all controls neatly grouped on the right ([Clipboard] [Voice] [Send/Pause])
                    HStack(spacing: 6) {
                        Spacer(minLength: 4)

                        ThemedToolbarIconButton(
                            symbol: "clipboard",
                            palette: palette,
                            isActive: showClipboardPopover,
                            size: 28,
                            iconFontSize: 13.5,
                            cornerRadius: 6
                        ) {
                            Task { await viewModel.refreshRecentClipboardItems() }
                            showClipboardPopover.toggle()
                        }
                        .darkTooltip(L10n.text("引用剪贴板", "Insert Clipboard", language: language), edge: .top)
                        .compactPopover(isPresented: $showClipboardPopover, palette: palette, edge: .top) {
                            RightAIChatClipboardPopover(viewModel: viewModel, palette: palette, language: language) {
                                showClipboardPopover = false
                            }
                        }

                        VoiceMicButton(
                            session: viewModel.voiceSession,
                            palette: palette,
                            language: language,
                            buttonSize: 28,
                            isDisabled: false,
                            onToggle: {
                                viewModel.toggleVoiceInput()
                            }
                        )

                        ComposerPrimaryActionButton(
                            hasInput: hasInput,
                            isStreaming: viewModel.isStreamingChat,
                            palette: palette,
                            language: language,
                            buttonSize: 28,
                            onSendOrQueue: {
                                viewModel.sendCurrentComposerMessage()
                            },
                            onStop: {
                                viewModel.stopStreamingChat()
                            }
                        )
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                }
                .background(palette.cardSurfaceColor)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(
                            isDropTargeted ? palette.accentPrimaryColor : palette.cardBorderColor,
                            style: StrokeStyle(lineWidth: isDropTargeted ? 1.6 : 1, dash: isDropTargeted ? [5, 3] : [])
                        )
                )
                .shadow(color: palette.isDarkSurface ? Color.clear : Color.black.opacity(0.035), radius: 5, x: 0, y: 1)
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    handleFileDrop(providers: providers)
                }
                .zIndex(2)
            }
        }
        .animation(.easeInOut(duration: 0.16), value: viewModel.taskQueue.count)
    }

    private var hasAnyContextChip: Bool {
        viewModel.capturedAsset != nil
            || !viewModel.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !viewModel.droppedTextFiles.isEmpty
    }

    @ViewBuilder
    private var contextChipsStrip: some View {
        if hasAnyContextChip {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    if let asset = viewModel.capturedAsset {
                        if viewModel.includeScreenshotInContext {
                            contextChip(
                                icon: "photo",
                                title: t("原始截图", "Screenshot"),
                                isMuted: false,
                                onTap: { viewModel.onRequestPreviewOriginalImage?(asset) },
                                onRemove: { viewModel.includeScreenshotInContext = false }
                            )
                        } else {
                            restoreContextChip(
                                icon: "photo",
                                title: t("+ 截图", "+ Screenshot")
                            ) {
                                viewModel.includeScreenshotInContext = true
                            }
                        }
                    }

                    if !viewModel.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        if viewModel.includeOCRTextInContext {
                            contextChip(
                                icon: "doc.text.viewfinder",
                                title: t("左侧 OCR（\(viewModel.ocrCharacterCount) 字）", "OCR (\(viewModel.ocrCharacterCount))"),
                                isMuted: false,
                                onTap: nil,
                                onRemove: { viewModel.includeOCRTextInContext = false }
                            )
                        } else {
                            restoreContextChip(
                                icon: "doc.text.viewfinder",
                                title: t("+ OCR 文本", "+ OCR")
                            ) {
                                viewModel.includeOCRTextInContext = true
                            }
                        }
                    }

                    ForEach(viewModel.droppedTextFiles) { file in
                        contextChip(
                            icon: "doc.text",
                            title: file.fileName,
                            isMuted: false,
                            onTap: nil,
                            onRemove: { viewModel.removeDroppedTextFile(file.id) }
                        )
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 7)
            }
        }
    }

    private func contextChip(
        icon: String,
        title: String,
        isMuted: Bool,
        onTap: (() -> Void)?,
        onRemove: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 4) {
            Button {
                onTap?()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: 10.2, weight: .medium))
                    Text(title)
                        .font(.system(size: 10.8, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(isMuted ? palette.textSecondaryColor : palette.accentInkColor)
            }
            .buttonStyle(.plain)

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(palette.textSecondaryColor)
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .darkTooltip(t("本次提问不携带此上下文", "Exclude from next prompt"), edge: .top)
        }
        .padding(.leading, 7)
        .padding(.trailing, 4)
        .padding(.vertical, 3)
        .background(palette.accentSoftColor)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(palette.accentPrimaryColor.opacity(0.24), lineWidth: 0.8)
        )
    }

    private func restoreContextChip(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Image(systemName: icon)
                    .font(.system(size: 9.8))
                Text(title)
                    .font(.system(size: 10.4, weight: .medium))
            }
            .foregroundStyle(palette.textSecondaryColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(palette.controlFillColor)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(palette.subtleBorderColor, style: StrokeStyle(lineWidth: 0.8, dash: [3, 2]))
            )
        }
        .buttonStyle(.plain)
    }

    private func slashCommandMenu(items: [AISlashCommandItem]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(t("斜杠快捷指令（↑↓ 选择，↵ 填充，Esc 关闭）", "Slash Commands (↑↓ select, ↵ fill, Esc close)"))
                    .font(.system(size: 10.2, weight: .medium))
                    .foregroundStyle(palette.textSecondaryColor)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)

            ForEach(Array(items.prefix(6).enumerated()), id: \.element.id) { idx, item in
                let isSelected = idx == min(slashSelectedIndex, max(0, min(items.count, 6) - 1))
                Button {
                    viewModel.applySlashCommand(item, sendImmediately: false)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: item.icon)
                            .font(.system(size: 11.2, weight: .medium))
                            .foregroundStyle(isSelected ? palette.accentInkColor : palette.textSecondaryColor)
                            .frame(width: 16)
                        Text("/\(item.slashKey)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.accentInkColor)
                        Text(item.localizedTitle(for: language))
                            .font(.system(size: 11.6, weight: .medium))
                            .foregroundStyle(palette.textPrimaryColor)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(item.prompt)
                            .font(.system(size: 10.4))
                            .foregroundStyle(palette.textSecondaryColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? palette.accentSoftColor : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(palette.cardSurfaceColor)
        .clipShape(RoundedRectangle(cornerRadius: CompactPopoverTokens.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CompactPopoverTokens.cornerRadius, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(palette.isDarkSurface ? 0.30 : 0.10), radius: 10, y: 3)
    }

    private func handleSlashKeyNavigation(keyCode: UInt16) -> Bool {
        let items = Array(activeSlashItems.prefix(6))
        guard !items.isEmpty else { return false }
        switch keyCode {
        case 125: // Down Arrow
            slashSelectedIndex = (slashSelectedIndex + 1) % items.count
            return true
        case 126: // Up Arrow
            slashSelectedIndex = (slashSelectedIndex - 1 + items.count) % items.count
            return true
        case 36, 76: // Return / Enter
            let idx = min(slashSelectedIndex, items.count - 1)
            viewModel.applySlashCommand(items[idx], sendImmediately: false)
            return true
        case 53: // Escape
            slashDismissedText = viewModel.composerText
            return true
        default:
            return false
        }
    }

    private func handleFileDrop(providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }
        for provider in fileProviders {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let resolvedURL: URL?
                if let data = item as? Data {
                    resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolvedURL = url
                } else if let str = item as? String {
                    resolvedURL = URL(string: str)
                } else {
                    resolvedURL = nil
                }
                guard let resolvedURL else { return }
                Task { @MainActor in
                    viewModel.handleDroppedFileURLs([resolvedURL])
                }
            }
        }
        return true
    }
}
