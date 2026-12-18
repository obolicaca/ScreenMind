import AIEngine
import ScreenMindCore
import SwiftUI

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
    @State private var showPromptManagerPopover = false
    @State private var showHistoryPopover = false
    @State private var showClipboardPopover = false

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
            if viewModel.voiceSession.state.isBusy {
                viewModel.voiceSession.cancel()
                return .handled
            }
            return .ignored
        }
        .sheet(
            item: $viewModel.pendingApproval,
            onDismiss: { viewModel.cancelPendingApproval() }
        ) { approval in
            MCPWriteApprovalSheet(approval: approval, palette: palette, language: language)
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
                    tooltip: t("清空当前对话", "Clear Conversation"),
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
                "MCP 工具挂载（已启用 \(viewModel.mcpEnabledServers.count) 个服务）",
                "MCP Tools (\(viewModel.mcpEnabledServers.count) enabled)",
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
        .darkTooltip(L10n.text("搜索与切换 AI 模型 / 提供商", "Search & Switch AI Model / Provider", language: language), edge: .bottom)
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
                    viewModel.selectModel(modelID)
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
                                onOpenModelSettings: { viewModel.openInlineSettings(tab: .models) }
                            )
                            .id(msg.id)
                        }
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
                }
                .padding(14)
            }
            .onChange(of: viewModel.messages.last?.content) { _, _ in
                proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
            }
            .onChange(of: viewModel.messages.count) { _, _ in
                proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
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
                        "提问将自动携带左侧最新 OCR 原文与多模态截图（若模型支持视觉），支持流式思考、联网引用与 MCP 工具。",
                        "Questions automatically include your OCR text and screenshot (for vision models), with streaming reasoning, web citations, and MCP tools."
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

        return VStack(spacing: 0) {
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
                    placeholder: L10n.text("继续提问…（回车发送，⌘/⇧+回车换行）", "Ask a follow-up… (Return to send, ⌘/⇧+Return for newline)", language: language),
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
                    onSubmit: {
                        viewModel.sendCurrentComposerMessage()
                    }
                )
                .padding(.horizontal, 12)
                .padding(.top, 9)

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
                    .darkTooltip(L10n.text("引用剪贴板历史（点击插入行内标签）", "Insert clipboard reference inline", language: language), edge: .top)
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
                    .stroke(palette.cardBorderColor, lineWidth: 1)
            )
            .shadow(color: palette.isDarkSurface ? Color.clear : Color.black.opacity(0.035), radius: 5, x: 0, y: 1)
            .zIndex(2)
        }
        .animation(.easeInOut(duration: 0.16), value: viewModel.taskQueue.count)
    }
}
