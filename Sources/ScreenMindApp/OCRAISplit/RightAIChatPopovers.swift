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

    var body: some View {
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
}

struct RightAIChatMCPPopover: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    let palette: ThemePalette
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("挂载 MCP 工具服务器")
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Button("管理 MCP…") {
                    onDismiss()
                    viewModel.openInlineSettings(tab: .mcp)
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5))
            }

            Divider()

            if viewModel.mcpConfigs.isEmpty {
                Text("尚未添加 MCP 服务器，点击右上角「管理 MCP…」前往配置或一键导入 mcp.json。")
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
                                .background(palette.controlFillColor)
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
        .themedWindowSlimScrollbars(palette: palette)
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

struct RightAIChatPromptManagerPopover: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    let palette: ThemePalette

    @State private var editingPrompt: AIPromptTemplate?
    @State private var draftName = ""
    @State private var draftBody = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("快捷指令管理（SQLite 持久化）")
                .font(.system(size: 12.5, weight: .semibold))

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(viewModel.quickPrompts) { prompt in
                        HStack(spacing: 6) {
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
                            Button {
                                editingPrompt = prompt
                                draftName = prompt.name
                                draftBody = prompt.promptBody
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            }
                            .buttonStyle(.plain)
                            .darkTooltip("编辑指令", edge: .bottom)

                            if !prompt.isBuiltin {
                                Button {
                                    if editingPrompt?.id == prompt.id {
                                        clearDraft()
                                    }
                                    viewModel.deleteQuickPrompt(prompt)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Color(hex: palette.statusDangerHex))
                                }
                                .buttonStyle(.plain)
                                .darkTooltip("删除指令", edge: .bottom)
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 150)

            Divider()

            Text(editingPrompt == nil ? "新增快捷指令" : "编辑「\(editingPrompt?.name ?? "")」")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            TextField("指令名称（如：生成单元测试）", text: $draftName)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
            TextField("提示词正文…", text: $draftBody)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))

            HStack {
                if editingPrompt != nil {
                    Button("取消编辑") { clearDraft() }
                        .buttonStyle(.bordered)
                }
                Spacer()
                Button(editingPrompt == nil ? "添加指令" : "保存修改") {
                    saveDraft()
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: palette.accentPrimaryHex))
                .disabled(
                    draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || draftBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }
        }
        .padding(12)
        .frame(width: 296)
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

struct RightAIChatHistoryPopover: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    let palette: ThemePalette
    let onDismiss: () -> Void

    var body: some View {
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
                                    onDismiss()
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
        .themedWindowSlimScrollbars(palette: palette)
    }
}

struct RightAIChatClipboardPopover: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    let palette: ThemePalette
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("最近剪贴板记录（点击插入提问）", systemImage: "clipboard")
                .font(.system(size: 12, weight: .semibold))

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
                            onDismiss()
                        } label: {
                            HStack(spacing: 8) {
                                sourceAppIconView(for: item)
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
                onDismiss()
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

    @ViewBuilder
    private func sourceAppIconView(for item: ClipboardReferenceSnippet) -> some View {
        if let bundleID = item.sourceAppBundleID,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                .resizable()
                .frame(width: 20, height: 20)
                .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
        } else {
            Image(systemName: item.contentType == "image" ? "photo" : "doc.text")
                .font(.system(size: 11.5))
                .frame(width: 20, height: 20)
                .background(palette.controlFillColor)
                .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
        }
    }
}
