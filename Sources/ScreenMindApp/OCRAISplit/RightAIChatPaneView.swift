import AIEngine
import AppKit
import ScreenMindCore
import ScreenMindStorage
import SwiftUI

/// Right column AI Q&A mode (`FR-03.1` & `FR-03.2`):
/// 38pt equal-height toolbar, streaming Markdown + collapsible thinking chain,
/// `[1][2]` clickable search citations, MCP tool pills + native write-tool confirmation sheet,
/// and bottom composer with upward recent-5 clipboard reference popover.
struct RightAIChatPaneView: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    @ObservedObject var settingsStore: SettingsStore

    @State private var showWebSearchPopover = false
    @State private var showMCPPopover = false
    @State private var showPromptManagerPopover = false
    @State private var showHistoryPopover = false
    @State private var showClipboardPopover = false

    @State private var newPromptName = ""
    @State private var newPromptBody = ""

    private var palette: ThemePalette {
        settingsStore.settings.theme.palette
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
        .sheet(item: $viewModel.pendingApproval) { approval in
            MCPWriteApprovalSheet(approval: approval, palette: palette)
        }
    }

    // MARK: - Single-Row 38pt Rounded Toolbar (Equal Height to Left OCR Toolbar)

    private var rightToolbar: some View {
        HStack(spacing: 4) {
            // Model & Provider selector dropdown
            modelSelectorMenu

            toolbarDivider

            // AI Web Search toggle + popover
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
                webSearchPopover
            }

            // MCP tools mount toggle + popover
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
            .help("MCP 工具挂载（已启用 \(viewModel.mcpEnabledServers.count) 个服务）")
            .popover(isPresented: $showMCPPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                mcpServersPopover
            }

            toolbarDivider

            // Quick prompts icon strip (top 4 from SQLite)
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
                promptManagerPopover
            }

            Spacer(minLength: 4)

            // Session controls: History / Copy / Regenerate / Clear
            toolbarIconButton(
                symbol: "clock.arrow.circlepath",
                tooltip: "历史 AI 会话（SQLite 本地持久化）",
                active: showHistoryPopover
            ) {
                showHistoryPopover.toggle()
            }
            .popover(isPresented: $showHistoryPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                conversationHistoryPopover
            }

            toolbarIconButton(
                symbol: "doc.on.doc",
                tooltip: "复制最新回答",
                active: false
            ) {
                viewModel.copyLatestAssistantReply()
            }

            toolbarIconButton(
                symbol: "arrow.clockwise",
                tooltip: "重新生成最新回答",
                active: false
            ) {
                viewModel.regenerateLastReply()
            }
            .disabled(viewModel.isStreamingChat || viewModel.messages.isEmpty)

            toolbarIconButton(
                symbol: "trash",
                tooltip: "清空当前对话",
                active: false
            ) {
                viewModel.clearConversation()
            }
            .disabled(viewModel.messages.isEmpty)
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

    private var modelSelectorMenu: some View {
        Menu {
            Section("当前提供商：\(viewModel.activeProviderKind.displayName)") {
                if viewModel.availableModels.isEmpty {
                    Text("尚未获取模型列表（请先在偏好设置配置）")
                } else {
                    ForEach(viewModel.availableModels, id: \.self) { model in
                        Button {
                            viewModel.selectModel(model)
                        } label: {
                            HStack {
                                Text(model)
                                if model == viewModel.activeModelName {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            }

            Divider()

            Menu("切换模型提供商") {
                ForEach(AIProviderKind.allCases) { kind in
                    Button {
                        viewModel.switchProvider(kind)
                    } label: {
                        HStack {
                            Text(kind.displayName)
                            if kind == viewModel.activeProviderKind {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }

            Button("刷新模型列表 (/v1/models)") {
                Task { await viewModel.refreshAvailableModelsSilently() }
            }
        } label: {
            HStack(spacing: 4) {
                Text(compactModelTitle)
                    .font(.system(size: 11.8, weight: .medium))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .frame(maxWidth: 152, alignment: .leading)
            .background(Color(hex: palette.bgCanvasHex))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.black.opacity(0.09), lineWidth: 1)
            )
        }
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: true, vertical: false)
        .help("切换 AI 提供商与模型")
    }

    private var compactModelTitle: String {
        let model = viewModel.activeModelName.trimmingCharacters(in: .whitespacesAndNewlines)
        if model.isEmpty { return "未选择模型" }
        return model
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
        .help(tooltip)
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
                                onOpenSettings: { viewModel.toggleInlineSettings() }
                            )
                            .id(msg.id)
                        }
                    }

                    if let statusHint = viewModel.activeStatusHint {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.7)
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
                    Text("提问将自动携带左侧最新 OCR 原文与当前截图，支持流式思考、联网引用与 MCP 工具。")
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

    // MARK: - Bottom Composer Card (with Recent-5 Clipboard Popover)

    private var composerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !viewModel.attachedClipboardSnippets.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(viewModel.attachedClipboardSnippets) { snippet in
                            HStack(spacing: 4) {
                                Image(systemName: "clipboard")
                                    .font(.system(size: 10))
                                Text("\(snippet.sourceAppName): \(String(snippet.previewText.prefix(20)))")
                                    .font(.system(size: 10.8))
                                    .lineLimit(1)
                                Button {
                                    viewModel.removeClipboardSnippet(snippet.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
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
                // Upward Recent-5 Clipboard Reference Popover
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
                .help("引用剪贴板历史（最近 5 条）")
                .popover(isPresented: $showClipboardPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
                    recentClipboardPopover
                }

                TextField("基于左侧原文继续追问…（回车发送）", text: $viewModel.composerText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.8))
                    .lineLimit(1...4)
                    .onSubmit {
                        if !viewModel.isStreamingChat {
                            viewModel.sendCurrentComposerMessage()
                        }
                    }
                    .padding(.vertical, 4)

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
                    .help("停止生成")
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
                    .help("发送追问 (↵)")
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

    // MARK: - Popovers (Right-Edge Safe)

    private var webSearchPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $viewModel.webSearchEnabled) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("启用 AI 联网融合检索")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("自动检索实时资料并附带 [1][2] 引用角标")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .tint(Color(hex: palette.accentPrimaryHex))

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("检索后端")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                ForEach(WebSearchBackend.allCases) { backend in
                    Button {
                        viewModel.webSearchBackend = backend
                        settingsStore.settings.defaultAISearchBackend = backend.displayName
                    } label: {
                        HStack {
                            Text(backend.displayName)
                                .font(.system(size: 12.2))
                            Spacer()
                            if viewModel.webSearchBackend == backend {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .frame(width: 256)
    }

    private var mcpServersPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("挂载 MCP 工具服务器")
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Button("管理…") {
                    showMCPPopover = false
                    viewModel.toggleInlineSettings()
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5))
            }

            Divider()

            if viewModel.mcpConfigs.isEmpty {
                Text("尚未添加 MCP 服务器，可在「偏好设置 → MCP 扩展」添加或导入 mcp.json。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(viewModel.mcpConfigs) { cfg in
                    let enabled = viewModel.mcpEnabledServers.contains(cfg.name)
                    let state = viewModel.mcpConnectionStates[cfg.name] ?? .disconnected
                    Button {
                        viewModel.toggleMCPServerForSession(cfg.name)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: enabled ? "checkmark.square.fill" : "square")
                                .foregroundStyle(
                                    enabled ? Color(hex: palette.accentPrimaryHex) : Color(hex: palette.textSecondaryHex)
                                )
                            VStack(alignment: .leading, spacing: 1) {
                                Text(cfg.name)
                                    .font(.system(size: 12.2, weight: .medium))
                                Text(mcpStateLabel(state))
                                    .font(.system(size: 10.2))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(cfg.transport == .stdio ? "STDIO" : "HTTP")
                                .font(.system(size: 9.5, design: .monospaced))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color(hex: palette.bgCanvasHex))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .frame(width: 274)
    }

    private var promptManagerPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("快捷指令管理（SQLite 持久化）")
                .font(.system(size: 12.5, weight: .semibold))

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(viewModel.quickPrompts) { prompt in
                        HStack {
                            Image(systemName: prompt.icon)
                                .frame(width: 16)
                                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(prompt.name)
                                    .font(.system(size: 12, weight: .medium))
                                Text(prompt.promptBody)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if !prompt.isBuiltin {
                                Button {
                                    viewModel.deleteQuickPrompt(prompt)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Color(hex: palette.statusDangerHex))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 140)

            Divider()

            TextField("指令名称（如：生成单元测试）", text: $newPromptName)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
            TextField("提示词正文…", text: $newPromptBody)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))

            HStack {
                Spacer()
                Button("添加指令") {
                    let name = newPromptName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let body = newPromptBody.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty, !body.isEmpty else { return }
                    let template = AIPromptTemplate(
                        name: name,
                        icon: "sparkles",
                        promptBody: body,
                        sortOrder: viewModel.quickPrompts.count + 1,
                        isBuiltin: false
                    )
                    viewModel.upsertQuickPrompt(template)
                    newPromptName = ""
                    newPromptBody = ""
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: palette.accentPrimaryHex))
            }
        }
        .padding(12)
        .frame(width: 288)
    }

    private var conversationHistoryPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("历史对话记录")
                .font(.system(size: 12.5, weight: .semibold))
            Divider()

            if viewModel.conversations.isEmpty {
                Text("暂无本地保存的历史对话。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(viewModel.conversations) { conv in
                            HStack(spacing: 6) {
                                Button {
                                    showHistoryPopover = false
                                    viewModel.loadSavedConversation(conv)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(conv.title)
                                            .font(.system(size: 12, weight: conv.id == viewModel.currentConversationID ? .semibold : .regular))
                                            .lineLimit(1)
                                        Text(conv.modelName)
                                            .font(.system(size: 10.2, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    viewModel.deleteSavedConversation(conv)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
        .padding(12)
        .frame(width: 274)
    }

    private var recentClipboardPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("最近剪贴板记录（点击插入提问）", systemImage: "clipboard")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
            }

            Divider()

            if viewModel.recentClipboardItems.isEmpty {
                Text("暂无近期剪贴板文本记录。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(viewModel.recentClipboardItems) { item in
                        Button {
                            viewModel.attachClipboardSnippet(item)
                            showClipboardPopover = false
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: item.contentType == "image" ? "photo" : "doc.text")
                                    .font(.system(size: 12))
                                    .frame(width: 20, height: 20)
                                    .background(Color(hex: palette.bgCanvasHex))
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack {
                                        Text(item.sourceAppName)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                                        Spacer()
                                        Text(item.metaSummary)
                                            .font(.system(size: 9.8, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(item.previewText)
                                        .font(.system(size: 11.8))
                                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            Button {
                showClipboardPopover = false
                viewModel.onRequestOpenSuperClipboard?()
            } label: {
                HStack {
                    Text("打开完整超级剪贴板 (⇧⌘V)")
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10))
                }
                .foregroundStyle(Color(hex: palette.accentPrimaryHex))
            }
            .buttonStyle(.plain)
        }
        .padding(11)
        .frame(width: 296)
    }

    private func mcpStateLabel(_ state: MCPServerConnectionState) -> String {
        switch state {
        case .disconnected: "未连接（勾选后自动连接）"
        case .connecting: "连接中…"
        case let .connected(toolCount): "● 已连接 · \(toolCount) 个工具"
        case let .failed(reason): "连接失败：\(reason)"
        }
    }
}

// MARK: - Message Bubble + Collapsible Thinking + Citations + Tool Cards

private struct ChatBubbleView: View {
    let message: ChatDisplayMessage
    let palette: ThemePalette
    let onOpenSettings: () -> Void

    @State private var showReasoning = false

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 44)
                Text(message.content)
                    .font(.system(size: 13))
                    .lineSpacing(3.5)
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color(hex: palette.bgCanvasHex))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                // Collapsible Thinking / Reasoning chain
                if !message.reasoningContent.isEmpty {
                    DisclosureGroup(isExpanded: $showReasoning) {
                        Text(message.reasoningContent)
                            .font(.system(size: 11.8))
                            .lineSpacing(3)
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "brain")
                                .font(.system(size: 11))
                            Text("思考过程（\(message.reasoningContent.count) 字）")
                                .font(.system(size: 11.2, weight: .medium))
                        }
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(Color(hex: palette.bgPaneAltHex))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                // Inline MCP Tool Call status pills
                if !message.toolCalls.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(message.toolCalls) { call in
                            HStack(spacing: 6) {
                                toolStatusIcon(call.status)
                                Text("\(call.serverName) / \(call.toolName)")
                                    .font(.system(size: 11.2, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                                if call.isMutating {
                                    Text("写入")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(Color(hex: palette.statusDangerHex))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(Color(hex: palette.statusDangerHex).opacity(0.10))
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                }
                                Spacer()
                                Text(toolStatusText(call.status))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color(hex: palette.bgPaneAltHex))
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                    }
                }

                // Streaming Markdown Body
                if !message.content.isEmpty {
                    NativeMarkdownView(markdown: message.content, palette: palette, baseFontSize: 13.2)
                } else if message.isStreaming && message.errorMessage == nil {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.72)
                        Text("正在生成回答…")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    }
                }

                // Error callout
                if let err = message.errorMessage {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(Color(hex: palette.statusDangerHex))
                            Text(err)
                                .font(.system(size: 12))
                                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Button("前往偏好设置检查大模型 / 密钥配置") {
                            onOpenSettings()
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11.5))
                    }
                    .padding(9)
                    .background(Color(hex: palette.statusDangerHex).opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                // Clickable [1][2] Web Search Citation chips
                if !message.citations.isEmpty {
                    Divider()
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(message.citations) { citation in
                            Button {
                                if let url = URL(string: citation.url), url.scheme?.hasPrefix("http") == true {
                                    NSWorkspace.shared.open(url)
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Text("[\(citation.index)]")
                                        .font(.system(size: 10.8, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                                    Text(citation.title)
                                        .font(.system(size: 11.2))
                                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 9))
                                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3.5)
                                .background(Color(hex: palette.bgCanvasHex))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help(citation.url)
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: palette.bgPaneAltHex).opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.black.opacity(0.07), lineWidth: 1)
            )
        }
    }

    @ViewBuilder
    private func toolStatusIcon(_ status: ChatDisplayToolCall.Status) -> some View {
        switch status {
        case .running:
            ProgressView().controlSize(.small).scaleEffect(0.6)
        case .awaitingApproval:
            Image(systemName: "hand.raised.fill").font(.system(size: 11)).foregroundStyle(.orange)
        case .completed:
            Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(Color(hex: palette.statusSuccessHex))
        case .denied:
            Image(systemName: "xmark.shield.fill").font(.system(size: 11)).foregroundStyle(.orange)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 11)).foregroundStyle(Color(hex: palette.statusDangerHex))
        }
    }

    private func toolStatusText(_ status: ChatDisplayToolCall.Status) -> String {
        switch status {
        case .running: "执行中"
        case .awaitingApproval: "待确认"
        case .completed: "已完成"
        case .denied: "已拒绝"
        case .failed: "执行失败"
        }
    }
}

// MARK: - Native MCP Write-Tool Confirmation Modal

struct MCPWriteApprovalSheet: View {
    let approval: PendingMCPApproval
    let palette: ThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("确认执行写入 / 副作用 MCP 工具")
                        .font(.system(size: 14.5, weight: .semibold))
                    Text("该工具可能修改外部文件、笔记或远端状态，请核对参数后确认。")
                        .font(.system(size: 11.8))
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("服务器：").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    Text(approval.request.serverName).font(.system(size: 12, design: .monospaced))
                    Spacer()
                    Text("工具名：").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    Text(approval.request.toolName).font(.system(size: 12, weight: .semibold, design: .monospaced))
                }
                if !approval.request.description.isEmpty {
                    Text(approval.request.description)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .background(Color(hex: palette.bgPaneAltHex))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 4) {
                Text("调用参数（JSON）")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                ScrollView {
                    Text(approval.request.argumentsJSON)
                        .font(.system(size: 11.5, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(8)
                }
                .frame(height: 120)
                .background(Color(hex: palette.bgCanvasHex))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            HStack {
                Spacer()
                Button("拒绝执行") {
                    approval.resolve(false)
                }
                .buttonStyle(.bordered)

                Button("允许执行") {
                    approval.resolve(true)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: palette.accentPrimaryHex))
            }
        }
        .padding(18)
        .frame(width: 460)
    }
}
