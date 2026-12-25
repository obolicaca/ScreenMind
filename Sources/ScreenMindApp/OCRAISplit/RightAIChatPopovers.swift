import AIEngine
import AppKit
import ScreenMindCore
import ScreenMindStorage
import SwiftUI

/// Extracted popovers for `RightAIChatPaneView` (Web Search, MCP Servers with direct Settings deep-link,
/// Quick Prompt add/edit/delete manager, Conversation History, and Recent-5 Clipboard items with real macOS app icons).
struct RightAIChatWebSearchPopover: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    @ObservedObject var settingsStore: SettingsStore
    let palette: ThemePalette

    private var lang: AppLanguage { settingsStore.settings.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $viewModel.webSearchEnabled) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.text("启用 AI 联网融合检索", "Enable AI Web Search", language: lang))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)
                    Text(L10n.text("自动检索实时资料并附带 [1][2] 引用角标", "Ground answers with live sources & [1][2] citations", language: lang))
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.textSecondaryColor)
                }
            }
            .toggleStyle(.switch)
            .tint(palette.accentPrimaryColor)

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.text("搜索引擎顺序（按顺序自动回退）", "Search Engines (Fallback Order)", language: lang))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.textSecondaryColor)
                    Spacer()
                    Button {
                        viewModel.openInlineSettings(tab: .search)
                    } label: {
                        Text(L10n.text("管理引擎…", "Manage…", language: lang))
                            .font(.system(size: 10.8, weight: .medium))
                            .foregroundStyle(palette.accentInkColor)
                    }
                    .buttonStyle(.plain)
                }

                let firstEnabledID = settingsStore.settings.webSearchEngines.first(where: \.isEnabled)?.id
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(settingsStore.settings.webSearchEngines.enumerated()), id: \.element.id) { idx, engine in
                            HStack(spacing: 7) {
                                Button {
                                    settingsStore.settings.webSearchEngines[idx].isEnabled.toggle()
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: engine.isEnabled ? "checkmark.square.fill" : "square")
                                            .font(.system(size: 12))
                                            .foregroundStyle(engine.isEnabled ? palette.accentInkColor : palette.textSecondaryColor)
                                        Text(engine.name)
                                            .font(.system(size: 11.8, weight: engine.isEnabled ? .medium : .regular))
                                            .foregroundStyle(engine.isEnabled ? palette.textPrimaryColor : palette.textSecondaryColor)
                                            .lineLimit(1)
                                        if engine.id == firstEnabledID {
                                            Text(L10n.text("首选", "Preferred", language: lang))
                                                .font(.system(size: 9, weight: .semibold))
                                                .foregroundStyle(palette.accentInkColor)
                                                .padding(.horizontal, 4.5)
                                                .padding(.vertical, 1)
                                                .background(palette.accentSoftColor)
                                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                        }
                                        Spacer(minLength: 4)
                                        Text(engine.kind.badgeLabel(for: lang))
                                            .font(.system(size: 9, weight: .medium))
                                            .foregroundStyle(palette.textSecondaryColor)
                                            .padding(.horizontal, 4.5)
                                            .padding(.vertical, 1)
                                            .background(palette.controlFillColor)
                                            .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                        }
                    }
                }
                .frame(maxHeight: 200)
            }
        }
        .padding(12)
        .frame(width: 286)
        .themedPopoverChrome(palette: palette)
        .themedWindowSlimScrollbars(palette: palette)
    }
}

struct RightAIChatMCPPopover: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    let palette: ThemePalette
    var language: AppLanguage = .zhHans
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.text("挂载 MCP 工具服务器", "MCP Tool Servers", language: language))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimaryColor)
                Spacer()
                Button {
                    onDismiss()
                    viewModel.openInlineSettings(tab: .mcp)
                } label: {
                    Text(L10n.text("管理 MCP…", "Manage MCP…", language: language))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.accentInkColor)
                }
                .buttonStyle(.plain)
            }

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            if viewModel.mcpConfigs.isEmpty {
                Text(L10n.text(
                    "尚未添加 MCP 服务器，点击右上角「管理 MCP…」前往配置或一键导入 mcp.json。",
                    "No MCP servers yet. Click “Manage MCP…” above to configure or import mcp.json.",
                    language: language
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textSecondaryColor)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(viewModel.mcpConfigs) { cfg in
                    let enabled = viewModel.mcpEnabledServers.contains(cfg.name)
                    let state = viewModel.mcpConnectionStates[cfg.name] ?? .disconnected
                    HStack(spacing: 8) {
                        Button {
                            viewModel.toggleMCPServerForSession(cfg.name)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: enabled ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(
                                        enabled ? palette.accentInkColor : palette.textSecondaryColor
                                    )
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(cfg.name)
                                        .font(.system(size: 12.2, weight: .medium))
                                        .foregroundStyle(palette.textPrimaryColor)
                                        .lineLimit(1)
                                    Text(mcpStateLabel(state))
                                        .font(.system(size: 10.2))
                                        .foregroundStyle(state.errorMessage != nil ? palette.statusDangerColor : palette.textSecondaryColor)
                                        .lineLimit(2)
                                }
                                Spacer(minLength: 4)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if state.isAuthRequired {
                            Button {
                                viewModel.authenticateMCPServerInBrowser(cfg.name)
                            } label: {
                                Text(L10n.text("身份验证", "Sign In", language: language))
                                    .font(.system(size: 10.2, weight: .semibold))
                                    .foregroundStyle(palette.accentInkColor)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(palette.accentSoftColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text(cfg.transport.badgeLabel)
                                .font(.system(size: 9.2, design: .monospaced))
                                .foregroundStyle(palette.textSecondaryColor)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(palette.controlFillColor)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(12)
        .frame(width: 292)
        .themedPopoverChrome(palette: palette)
        .themedWindowSlimScrollbars(palette: palette)
    }

    private func mcpStateLabel(_ state: MCPServerConnectionState) -> String {
        switch state {
        case .disconnected:
            L10n.text("未连接（勾选后自动连接）", "Disconnected (checks auto-connect)", language: language)
        case .connecting:
            L10n.text("连接中…", "Connecting…", language: language)
        case .authenticating:
            L10n.text("等待浏览器授权…", "Waiting for browser sign-in…", language: language)
        case let .connected(toolCount):
            L10n.text("● 已连接 · \(toolCount) 个工具", "● Connected · \(toolCount) tools", language: language)
        case let .authRequired(reason):
            reason
        case let .failed(reason):
            L10n.text("连接失败：\(reason)", "Failed: \(reason)", language: language)
        }
    }
}

struct RightAIChatPromptManagerPopover: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    let palette: ThemePalette
    var language: AppLanguage = .zhHans

    @State private var editingPrompt: AIPromptTemplate?
    @State private var draftName = ""
    @State private var draftBody = ""

    private var canSaveDraft: Bool {
        !draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !draftBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text("快捷指令管理", "Quick Prompt Templates", language: language))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(palette.textPrimaryColor)

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(viewModel.quickPrompts) { prompt in
                        HStack(spacing: 6) {
                            Image(systemName: prompt.icon)
                                .frame(width: 16)
                                .foregroundStyle(palette.textSecondaryColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(prompt.localizedDisplayName(for: language))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.textPrimaryColor)
                                Text(prompt.localizedPromptBody(for: language))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(palette.textSecondaryColor)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                editingPrompt = prompt
                                draftName = prompt.localizedDisplayName(for: language)
                                draftBody = prompt.localizedPromptBody(for: language)
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.textSecondaryColor)
                                    .frame(width: 22, height: 22)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .darkTooltip(L10n.text("编辑指令", "Edit Prompt", language: language), edge: .bottom)

                            if !prompt.isBuiltin {
                                Button {
                                    if editingPrompt?.id == prompt.id {
                                        clearDraft()
                                    }
                                    viewModel.deleteQuickPrompt(prompt)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.statusDangerColor)
                                        .frame(width: 22, height: 22)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .darkTooltip(L10n.text("删除指令", "Delete Prompt", language: language), edge: .bottom)
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 150)

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            Text(
                editingPrompt == nil
                    ? L10n.text("新增快捷指令", "New Quick Prompt", language: language)
                    : L10n.text("编辑「\(editingPrompt?.name ?? "")」", "Edit “\(editingPrompt?.name ?? "")”", language: language)
            )
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(palette.textSecondaryColor)

            TextField(L10n.text("指令名称（如：生成单元测试）", "Prompt Name (e.g. Unit Tests)", language: language), text: $draftName)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(palette.textPrimaryColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 5.5)
                .background(palette.controlFillColor)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))

            TextField(L10n.text("提示词正文…", "Prompt content…", language: language), text: $draftBody)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(palette.textPrimaryColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 5.5)
                .background(palette.controlFillColor)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))

            HStack(spacing: 8) {
                if editingPrompt != nil {
                    Button {
                        clearDraft()
                    } label: {
                        Text(L10n.text("取消编辑", "Cancel", language: language))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.textPrimaryColor)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Button {
                    saveDraft()
                } label: {
                    Text(
                        editingPrompt == nil
                            ? L10n.text("添加指令", "Add Prompt", language: language)
                            : L10n.text("保存修改", "Save Changes", language: language)
                    )
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(canSaveDraft ? palette.accentForegroundColor : palette.textSecondaryColor)
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .background(canSaveDraft ? palette.accentPrimaryColor : palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!canSaveDraft)
            }
        }
        .padding(12)
        .frame(width: 296)
        .themedPopoverChrome(palette: palette)
        .themedWindowSlimScrollbars(palette: palette)
    }

    private func saveDraft() {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = draftBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !body.isEmpty else { return }

        if var existing = editingPrompt {
            existing.name = name
            existing.promptBody = body
            viewModel.upsertQuickPrompt(existing)
        } else {
            let template = AIPromptTemplate(
                name: name,
                icon: "sparkles",
                promptBody: body,
                sortOrder: viewModel.quickPrompts.count + 1,
                isBuiltin: false
            )
            viewModel.upsertQuickPrompt(template)
        }
        clearDraft()
    }

    private func clearDraft() {
        editingPrompt = nil
        draftName = ""
        draftBody = ""
    }
}

struct RightAIChatPersonaPopover: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    let palette: ThemePalette
    var language: AppLanguage = .zhHans
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.text("会话角色与风格", "Session Persona", language: language))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimaryColor)
                Spacer()
                if viewModel.sessionPersona != .defaultAssistant {
                    Button {
                        viewModel.sessionPersona = .defaultAssistant
                        onDismiss()
                    } label: {
                        Text(L10n.text("恢复默认", "Reset", language: language))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.accentInkColor)
                    }
                    .buttonStyle(.plain)
                }
            }

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(AISessionPersona.allCases) { persona in
                    let isSelected = viewModel.sessionPersona == persona
                    Button {
                        viewModel.sessionPersona = persona
                        if persona != .custom {
                            onDismiss()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: persona.icon)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(isSelected ? palette.accentInkColor : palette.textSecondaryColor)
                                .frame(width: 16)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(persona.localizedTitle(for: language))
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(palette.textPrimaryColor)
                                Text(persona.localizedSubtitle(for: language))
                                    .font(.system(size: 10.2))
                                    .foregroundStyle(palette.textSecondaryColor)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(palette.accentInkColor)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5.5)
                        .background(
                            RoundedRectangle(cornerRadius: CompactPopoverTokens.itemCornerRadius, style: .continuous)
                                .fill(isSelected ? palette.accentSoftColor : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if viewModel.sessionPersona == .custom {
                Rectangle().fill(palette.subtleBorderColor).frame(height: 1)
                TextField(
                    L10n.text("输入当前会话的系统指令…", "Enter custom system prompt for this session…", language: language),
                    text: $viewModel.customSessionSystemPrompt,
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .font(.system(size: 11.8))
                .foregroundStyle(palette.textPrimaryColor)
                .lineLimit(2...4)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(palette.controlFillColor)
                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .stroke(palette.cardBorderColor, lineWidth: 1)
                )
            }
        }
        .padding(12)
        .frame(width: 286)
        .themedPopoverChrome(palette: palette)
    }
}

struct RightAIChatHistoryPopover: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    let palette: ThemePalette
    var language: AppLanguage = .zhHans
    let onDismiss: () -> Void

    @State private var hoveredID: UUID?
    @State private var searchQuery = ""

    private var filteredConversations: [AIConversationRecord] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = q.isEmpty
            ? viewModel.conversations
            : viewModel.conversations.filter {
                $0.title.lowercased().contains(q) || $0.modelName.lowercased().contains(q)
            }
        return base.sorted { lhs, rhs in
            let lPin = viewModel.pinnedConversationIDs.contains(lhs.id)
            let rPin = viewModel.pinnedConversationIDs.contains(rhs.id)
            if lPin != rPin { return lPin }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.text("历史对话记录", "Conversation History", language: language))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimaryColor)
                Spacer()
                Text("\(filteredConversations.count)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(palette.textSecondaryColor)
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondaryColor)
                TextField(
                    L10n.text("搜索历史标题或模型…", "Search title or model…", language: language),
                    text: $searchQuery
                )
                .textFieldStyle(.plain)
                .font(.system(size: 11.8))
                .foregroundStyle(palette.textPrimaryColor)
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.textSecondaryColor)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(palette.controlFillColor)
            .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .stroke(palette.cardBorderColor, lineWidth: 1)
            )

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            if filteredConversations.isEmpty {
                Text(
                    searchQuery.isEmpty
                        ? L10n.text("暂无本地保存的历史对话。", "No saved conversations yet.", language: language)
                        : L10n.text("未找到匹配的历史对话。", "No matching conversations.", language: language)
                )
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textSecondaryColor)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 12)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(filteredConversations) { conv in
                            let isCurrent = conv.id == viewModel.currentConversationID
                            let isPinned = viewModel.pinnedConversationIDs.contains(conv.id)
                            HStack(spacing: 5) {
                                Button {
                                    onDismiss()
                                    viewModel.loadSavedConversation(conv)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 4) {
                                            if isPinned {
                                                Image(systemName: "pin.fill")
                                                    .font(.system(size: 9))
                                                    .foregroundStyle(palette.accentInkColor)
                                            }
                                            Text(conv.title)
                                                .font(.system(size: 12, weight: isCurrent ? .semibold : .regular))
                                                .foregroundStyle(palette.textPrimaryColor)
                                                .lineLimit(1)
                                        }
                                        Text(conv.modelName)
                                            .font(.system(size: 10.2, design: .monospaced))
                                            .foregroundStyle(palette.textSecondaryColor)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    viewModel.togglePinConversation(conv)
                                } label: {
                                    Image(systemName: isPinned ? "pin.fill" : "pin")
                                        .font(.system(size: 10))
                                        .foregroundStyle(isPinned ? palette.accentInkColor : palette.textSecondaryColor)
                                        .frame(width: 20, height: 20)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .darkTooltip(L10n.text(isPinned ? "取消置顶" : "置顶对话", isPinned ? "Unpin" : "Pin", language: language), edge: .bottom)

                                Button {
                                    onDismiss()
                                    viewModel.exportConversationMarkdown(conv)
                                } label: {
                                    Image(systemName: "arrow.down.doc")
                                        .font(.system(size: 10.2))
                                        .foregroundStyle(palette.textSecondaryColor)
                                        .frame(width: 20, height: 20)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .darkTooltip(L10n.text("导出为 Markdown", "Export Markdown", language: language), edge: .bottom)

                                Button {
                                    viewModel.deleteSavedConversation(conv)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10.2))
                                        .foregroundStyle(palette.textSecondaryColor)
                                        .frame(width: 20, height: 20)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .darkTooltip(L10n.text("删除对话", "Delete", language: language), edge: .bottom)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(
                                isCurrent
                                    ? palette.accentPrimaryColor.opacity(palette.isDarkSurface ? 0.24 : 0.16)
                                    : (hoveredID == conv.id
                                        ? palette.accentPrimaryColor.opacity(palette.isDarkSurface ? 0.16 : 0.10)
                                        : Color.clear)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: CompactPopoverTokens.itemCornerRadius, style: .continuous))
                            .onHover { hovering in
                                withAnimation(.easeOut(duration: 0.10)) {
                                    hoveredID = hovering ? conv.id : (hoveredID == conv.id ? nil : hoveredID)
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
        }
        .padding(12)
        .frame(width: 304)
        .themedPopoverChrome(palette: palette)
        .themedWindowSlimScrollbars(palette: palette)
    }
}

struct RightAIChatClipboardPopover: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    let palette: ThemePalette
    var language: AppLanguage = .zhHans
    var headerTitle: String? = nil
    var onSelectSnippet: ((ClipboardReferenceSnippet) -> Void)? = nil
    let onDismiss: () -> Void

    @State private var selectedFilter: String = "all"
    @State private var hoveredItemID: UUID?
    @State private var isHoveringFooter = false

    private var filterOptions: [(id: String, title: String)] {
        [
            ("all", L10n.text("全部", "All", language: language)),
            ("image", L10n.text("图片", "Images", language: language)),
            ("text", L10n.text("文本", "Text", language: language)),
            ("code", L10n.text("代码", "Code", language: language)),
            ("link", L10n.text("链接", "Links", language: language)),
            ("file", L10n.text("文件", "Files", language: language))
        ]
    }

    private var filteredItems: [ClipboardReferenceSnippet] {
        guard selectedFilter != "all" else { return viewModel.recentClipboardItems }
        return viewModel.recentClipboardItems.filter { $0.contentType == selectedFilter }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(
                    headerTitle ?? L10n.text("最近剪贴板记录（点击插入提问）", "Recent Clipboard (Click to Attach)", language: language),
                    systemImage: "clipboard"
                )
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.textPrimaryColor)
                Spacer()
            }

            // Compact format filter pills (All / Image / Text / Code / Link / File)
            HStack(spacing: 4) {
                ForEach(filterOptions, id: \.id) { opt in
                    let active = selectedFilter == opt.id
                    Button {
                        selectedFilter = opt.id
                    } label: {
                        Text(opt.title)
                            .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? palette.accentForegroundColor : palette.textSecondaryColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(active ? palette.accentPrimaryColor : palette.controlFillColor)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            if filteredItems.isEmpty {
                Text(
                    selectedFilter == "all"
                        ? L10n.text("暂无近期剪贴板记录。", "No recent clipboard entries.", language: language)
                        : L10n.text("当前分类下暂无近期记录。", "No recent entries in this category.", language: language)
                )
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textSecondaryColor)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 14)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(filteredItems) { item in
                            let isHovered = hoveredItemID == item.id
                            Button {
                                if let onSelectSnippet {
                                    onSelectSnippet(item)
                                } else {
                                    viewModel.attachClipboardSnippet(item)
                                }
                                onDismiss()
                            } label: {
                                HStack(spacing: 8) {
                                    leadingPreviewView(for: item)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            Text(item.sourceAppName)
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(isHovered ? palette.accentInkColor : palette.textSecondaryColor)
                                                .lineLimit(1)

                                            if let badge = formatBadgeLabel(for: item) {
                                                Text(badge)
                                                    .font(.system(size: 9, weight: .semibold))
                                                    .foregroundStyle(palette.accentInkColor)
                                                    .padding(.horizontal, 4)
                                                    .padding(.vertical, 1)
                                                    .background(palette.accentPrimaryColor.opacity(palette.isDarkSurface ? 0.22 : 0.14))
                                                    .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                                            }

                                            Spacer(minLength: 4)

                                            Text(item.metaSummary)
                                                .font(.system(size: 9.6, design: .monospaced))
                                                .foregroundStyle(palette.textSecondaryColor)
                                                .lineLimit(1)
                                                .fixedSize(horizontal: true, vertical: false)
                                        }

                                        Text(item.previewText)
                                            .font(.system(size: 11.6))
                                            .foregroundStyle(palette.textPrimaryColor)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5.5)
                                .background(
                                    RoundedRectangle(cornerRadius: CompactPopoverTokens.itemCornerRadius, style: .continuous)
                                        .fill(
                                            isHovered
                                                ? palette.accentPrimaryColor.opacity(palette.isDarkSurface ? 0.22 : 0.14)
                                                : Color.clear
                                        )
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: CompactPopoverTokens.itemCornerRadius, style: .continuous)
                                        .stroke(
                                            isHovered ? palette.accentPrimaryColor.opacity(palette.isDarkSurface ? 0.34 : 0.28) : Color.clear,
                                            lineWidth: 0.9
                                        )
                                )
                                .shadow(
                                    color: isHovered ? Color.black.opacity(palette.isDarkSurface ? 0.22 : 0.06) : Color.clear,
                                    radius: isHovered ? 3 : 0,
                                    y: isHovered ? 1 : 0
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                withAnimation(.easeOut(duration: 0.10)) {
                                    hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 1)
                }
                .frame(maxHeight: 276)
                .themedWindowSlimScrollbars(palette: palette)
            }

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            Button {
                onDismiss()
                viewModel.onRequestOpenSuperClipboard?()
            } label: {
                HStack {
                    Text(L10n.text("打开完整超级剪贴板 (⇧⌘V)", "Open Super Clipboard (⇧⌘V)", language: language))
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10))
                }
                .foregroundStyle(palette.accentInkColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: CompactPopoverTokens.itemCornerRadius, style: .continuous)
                        .fill(
                            isHoveringFooter
                                ? palette.accentPrimaryColor.opacity(palette.isDarkSurface ? 0.20 : 0.12)
                                : Color.clear
                        )
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.10)) {
                    isHoveringFooter = hovering
                }
            }
        }
        .padding(11)
        .frame(width: 332)
        .themedPopoverChrome(palette: palette)
    }

    @ViewBuilder
    private func leadingPreviewView(for item: ClipboardReferenceSnippet) -> some View {
        if item.isImage {
            if let data = item.thumbnailData, let nsImage = NSImage(data: data) {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 44, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(palette.cardBorderColor, lineWidth: 0.8)
                    )
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(palette.controlFillColor)
                    Image(systemName: "photo")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.textSecondaryColor)
                }
                .frame(width: 44, height: 30)
            }
        } else {
            sourceAppIconView(for: item)
        }
    }

    private func formatBadgeLabel(for item: ClipboardReferenceSnippet) -> String? {
        switch item.contentType {
        case "image":
            return item.hasOCRText ? "OCR" : L10n.text("图片", "IMG", language: language)
        case "code":
            return L10n.text("代码", "CODE", language: language)
        case "link":
            return L10n.text("链接", "LINK", language: language)
        case "file":
            return L10n.text("文件", "FILE", language: language)
        default:
            return nil
        }
    }

    @ViewBuilder
    private func sourceAppIconView(for item: ClipboardReferenceSnippet) -> some View {
        if let bundleID = item.sourceAppBundleID,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                .resizable()
                .frame(width: 22, height: 22)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        } else {
            let symbol: String = switch item.contentType {
            case "code": "chevron.left.forwardslash.chevron.right"
            case "link": "link"
            case "file": "doc"
            default: "doc.text"
            }
            Image(systemName: symbol)
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textSecondaryColor)
                .frame(width: 22, height: 22)
                .background(palette.controlFillColor)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
    }
}
