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
    @FocusState private var isComposerFocused: Bool

    private var palette: ThemePalette {
        settingsStore.settings.theme.palette
    }

    private var language: AppLanguage {
        settingsStore.settings.language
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
        .background(Color(hex: palette.bgPaneAltHex))
        .onChange(of: viewModel.composerFocusTrigger) { _, _ in
            isComposerFocused = true
        }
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
            MCPWriteApprovalSheet(approval: approval, palette: palette)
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
                            ? "AI 联网融合搜索：已开启（\(viewModel.webSearchBackend.displayName)）"
                            : "AI 联网融合搜索（点击配置与开关）",
                        active: viewModel.webSearchEnabled
                    ) {
                        showWebSearchPopover.toggle()
                    }
                    .popover(isPresented: $showWebSearchPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                        RightAIChatWebSearchPopover(viewModel: viewModel, settingsStore: settingsStore, palette: palette)
                    }

                    mcpToolbarButton

                    toolbarDivider

                    ForEach(viewModel.quickPrompts.prefix(4)) { prompt in
                        toolbarIconButton(
                            symbol: prompt.icon,
                            tooltip: "快捷指令：\(prompt.name)",
                            active: false
                        ) {
                            viewModel.sendQuickPrompt(prompt)
                        }
                        .disabled(viewModel.isStreamingChat)
                    }

                    toolbarIconButton(
                        symbol: "plus.circle",
                        tooltip: "管理自定义快捷指令",
                        active: showPromptManagerPopover
                    ) {
                        showPromptManagerPopover.toggle()
                    }
                    .popover(isPresented: $showPromptManagerPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                        RightAIChatPromptManagerPopover(viewModel: viewModel, palette: palette)
                    }
                }
                .padding(.vertical, 2)
            }

            toolbarDivider

            HStack(spacing: 2) {
                toolbarIconButton(
                    symbol: "clock.arrow.circlepath",
                    tooltip: "历史 AI 会话（SQLite 本地持久化）",
                    active: showHistoryPopover
                ) {
                    showHistoryPopover.toggle()
                }
                .popover(isPresented: $showHistoryPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                    RightAIChatHistoryPopover(viewModel: viewModel, palette: palette) {
                        showHistoryPopover = false
                    }
                }

                toolbarIconButton(symbol: "doc.on.doc", tooltip: "复制最新回答", active: false) {
                    viewModel.copyLatestAssistantReply()
                }

                toolbarIconButton(symbol: "arrow.clockwise", tooltip: "重新生成最新回答", active: false) {
                    viewModel.regenerateLastReply()
                }
                .disabled(viewModel.isStreamingChat || viewModel.messages.isEmpty)

                toolbarIconButton(symbol: "trash", tooltip: "清空当前对话", active: false) {
                    viewModel.clearConversation()
                }
                .disabled(viewModel.messages.isEmpty)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 38)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    private var mcpToolbarButton: some View {
        Button {
            Task { await viewModel.refreshMCPServers() }
            showMCPPopover.toggle()
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 12.2, weight: !viewModel.mcpEnabledServers.isEmpty ? .semibold : .regular))
                    .foregroundStyle(
                        !viewModel.mcpEnabledServers.isEmpty
                            ? Color(hex: palette.accentPrimaryHex)
                            : Color(hex: palette.textPrimaryHex).opacity(0.84)
                    )
                    .frame(width: 24, height: 24)
                    .background(!viewModel.mcpEnabledServers.isEmpty ? Color(hex: palette.accentSoftHex) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))

                if !viewModel.mcpEnabledServers.isEmpty {
                    Text("\(viewModel.mcpEnabledServers.count)")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3)
                        .background(Color(hex: palette.accentPrimaryHex))
                        .clipShape(Capsule())
                        .offset(x: 3, y: -2)
                }
            }
        }
        .buttonStyle(.plain)
        .darkTooltip("MCP 工具挂载（已启用 \(viewModel.mcpEnabledServers.count) 个服务）", edge: .bottom)
        .popover(isPresented: $showMCPPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
            RightAIChatMCPPopover(viewModel: viewModel, palette: palette) {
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
                                ? Color(hex: palette.accentPrimaryHex)
                                : Color(hex: palette.textSecondaryHex)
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
                    ? Color(hex: palette.accentSoftHex).opacity(0.68)
                    : Color(hex: palette.bgCanvasHex)
            )
            .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .stroke(
                        showModelPopover
                            ? Color(hex: palette.accentPrimaryHex).opacity(0.45)
                            : Color.black.opacity(0.09),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .darkTooltip(L10n.text("搜索与切换 AI 模型 / 提供商", "Search & Switch AI Model / Provider", language: language), edge: .bottom)
        .popover(isPresented: $showModelPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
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
                    Task { await viewModel.refreshAvailableModelsSilently() }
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
            .fill(Color.black.opacity(0.08))
            .frame(width: 1, height: 16)
            .padding(.horizontal, 1)
    }

    private func toolbarIconButton(
        symbol: String,
        tooltip: String,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.2, weight: active ? .semibold : .regular))
                .foregroundStyle(
                    active ? Color(hex: palette.accentPrimaryHex) : Color(hex: palette.textPrimaryHex).opacity(0.84)
                )
                .frame(width: 24, height: 24)
                .background(active ? Color(hex: palette.accentSoftHex) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
        }
        .buttonStyle(.plain)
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
                                .foregroundStyle(Color(hex: palette.textSecondaryHex))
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
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    private var emptyConversationPlaceholder: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                    .frame(width: 28, height: 28)
                    .background(Color(hex: palette.accentSoftHex))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("所捕获即所问答")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Text("提问将自动携带左侧最新 OCR 原文与多模态截图（若模型支持视觉），支持流式思考、联网引用与 MCP 工具。")
                        .font(.system(size: 11.2))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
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
                                    .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                                Text(prompt.name)
                                    .font(.system(size: 12.2, weight: .medium))
                                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color(hex: palette.bgPaneAltHex))
                            .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                    .stroke(Color.black.opacity(0.08), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(4)
    }

    // MARK: - Bottom Composer Card

    private var composerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            VoiceRecordingBannerView(
                session: viewModel.voiceSession,
                palette: palette,
                language: language,
                onOpenSettings: { tab in
                    viewModel.openInlineSettings(tab: tab)
                }
            )

            if !viewModel.attachedClipboardSnippets.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(viewModel.attachedClipboardSnippets) { snippet in
                            HStack(spacing: 4) {
                                Image(systemName: "clipboard").font(.system(size: 10))
                                Text("\(snippet.sourceAppName): \(String(snippet.previewText.prefix(20)))")
                                    .font(.system(size: 10.8))
                                    .lineLimit(1)
                                Button {
                                    viewModel.removeClipboardSnippet(snippet.id)
                                } label: {
                                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                }
                                .buttonStyle(.plain)
                            }
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Color(hex: palette.accentSoftHex))
                            .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 7)
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                Button {
                    Task { await viewModel.refreshRecentClipboardItems() }
                    showClipboardPopover.toggle()
                } label: {
                    Image(systemName: "clipboard")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(
                            showClipboardPopover
                                ? Color(hex: palette.accentPrimaryHex)
                                : Color(hex: palette.textSecondaryHex)
                        )
                        .frame(width: 26, height: 26)
                        .background(showClipboardPopover ? Color(hex: palette.accentSoftHex) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                }
                .buttonStyle(.plain)
                .darkTooltip("引用剪贴板历史（最近 5 条）", edge: .top)
                .popover(isPresented: $showClipboardPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
                    RightAIChatClipboardPopover(viewModel: viewModel, palette: palette) {
                        showClipboardPopover = false
                    }
                }

                TextField("基于左侧原文继续追问…（回车发送）", text: $viewModel.composerText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.8))
                    .lineLimit(1...4)
                    .focused($isComposerFocused)
                    .onSubmit {
                        if !viewModel.isStreamingChat {
                            viewModel.sendCurrentComposerMessage()
                        }
                    }
                    .padding(.vertical, 4)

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

                if viewModel.isStreamingChat {
                    Button {
                        viewModel.stopStreamingChat()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Color(hex: palette.statusDangerHex))
                            .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .darkTooltip("停止生成", edge: .top)
                } else {
                    Button {
                        viewModel.sendCurrentComposerMessage()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(
                                viewModel.composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    ? Color(hex: palette.textSecondaryHex).opacity(0.35)
                                    : Color(hex: palette.accentPrimaryHex)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .darkTooltip("发送追问 (↵)", edge: .top)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
        }
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Color.black.opacity(0.09), lineWidth: 1)
        )
    }
}
