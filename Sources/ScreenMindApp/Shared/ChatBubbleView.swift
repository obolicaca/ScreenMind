import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI

/// Shared message bubble component used by both `RightAIChatPaneView` and `ActiveWindowAIController`.
/// Renders collapsible thinking/reasoning chains, inline MCP tool status pills, streaming `NativeMarkdownView`,
/// clickable `[1][2]` web search citations, and actionable error callouts using semantic `ThemePalette` tokens.
struct ChatBubbleView: View {
    let message: ChatDisplayMessage
    let palette: ThemePalette
    var fontSize: CGFloat = 13.2
    var language: AppLanguage = .zhHans
    var isSpeaking: Bool = false
    var actions: ChatMessageActionHandlers?
    var onOpenModelSettings: (() -> Void)?

    @State private var showReasoning = false
    @State private var expandedToolCallIDs: Set<String> = []

    var body: some View {
        if message.role == .user {
            VStack(alignment: .trailing, spacing: 3) {
                HStack {
                    Spacer(minLength: 40)
                    Text(message.content)
                        .font(.system(size: fontSize - 0.2))
                        .lineSpacing(3.5)
                        .foregroundStyle(palette.bubbleUserTextColor)
                        .textSelection(.enabled)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8.5)
                        .background(palette.bubbleUserColor)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(palette.isGlass ? palette.accentPrimaryColor.opacity(0.32) : Color.clear, lineWidth: 1)
                        )
                }

                if let actions, !message.content.isEmpty {
                    ChatMessageActionBar(
                        role: .user,
                        usage: nil,
                        completedAt: message.completedAt,
                        isSpeaking: false,
                        palette: palette,
                        language: language,
                        handlers: actions
                    )
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                VStack(alignment: .leading, spacing: 8) {
                if !message.reasoningContent.isEmpty {
                    DisclosureGroup(isExpanded: $showReasoning) {
                        Text(message.reasoningContent)
                            .font(.system(size: max(11, fontSize - 1.4)))
                            .lineSpacing(3)
                            .foregroundStyle(palette.readTextSecondaryColor)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "brain")
                                .font(.system(size: 11))
                            Text(L10n.text("思考过程（\(message.reasoningContent.count) 字）", "Reasoning (\(message.reasoningContent.count) chars)", language: language))
                                .font(.system(size: 11.2, weight: .medium))
                        }
                        .foregroundStyle(palette.readTextSecondaryColor)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(palette.codeBlockColor)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                if !message.toolCalls.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(message.toolCalls) { call in
                            toolCallRow(call)
                        }
                    }
                }

                if !message.content.isEmpty {
                    NativeMarkdownView(markdown: message.content, palette: palette, baseFontSize: fontSize, language: language)
                } else if message.isStreaming && message.errorMessage == nil {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.72)
                        Text(L10n.text("正在生成回答…", "Generating response…", language: language))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.readTextSecondaryColor)
                    }
                }

                if let err = message.errorMessage {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(palette.readStatusDangerColor)
                            Text(err)
                                .font(.system(size: 12))
                                .foregroundStyle(palette.readTextPrimaryColor)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let onOpenModelSettings {
                            Button {
                                onOpenModelSettings()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "slider.horizontal.3")
                                        .font(.system(size: 10.5, weight: .medium))
                                    Text(L10n.text("前往偏好设置检查大模型 / 密钥配置", "Check AI Provider / API Key in Settings", language: language))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .underline()
                                }
                                .foregroundStyle(palette.readAccentColor)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(9)
                    .background(palette.readStatusDangerColor.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                if !message.citations.isEmpty {
                    Rectangle()
                        .fill(palette.readSubtleBorderColor)
                        .frame(height: 1)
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
                                        .foregroundStyle(palette.readAccentColor)
                                    Text(citation.title)
                                        .font(.system(size: 11.2))
                                        .foregroundStyle(palette.readTextSecondaryColor)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 9))
                                        .foregroundStyle(palette.readTextSecondaryColor)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3.5)
                                .background(palette.codeBlockColor)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .darkTooltip(citation.url, edge: .bottom)
                        }
                    }
                }
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bubbleAIColor)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(palette.surfaceReadBorderColor, lineWidth: 1)
                )
                .environment(\.colorScheme, palette.isReadSurfaceDark ? .dark : .light)

                if let actions, !message.isStreaming, (!message.content.isEmpty || message.errorMessage != nil) {
                    ChatMessageActionBar(
                        role: .assistant,
                        usage: message.usage,
                        completedAt: message.completedAt,
                        isSpeaking: isSpeaking,
                        palette: palette,
                        language: language,
                        handlers: actions
                    )
                }
            }
        }
    }

    private func toolCallRow(_ call: ChatDisplayToolCall) -> some View {
        let isExpanded = expandedToolCallIDs.contains(call.id)
        let args = call.argumentsJSON.trimmingCharacters(in: .whitespacesAndNewlines)
        let output = (call.resultFullContent ?? call.resultSummary ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let hasDetails = !args.isEmpty || !output.isEmpty

        return VStack(alignment: .leading, spacing: 5) {
            Button {
                guard hasDetails else { return }
                withAnimation(.easeInOut(duration: 0.14)) {
                    if isExpanded {
                        expandedToolCallIDs.remove(call.id)
                    } else {
                        expandedToolCallIDs.insert(call.id)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    toolStatusIcon(call.status)
                    Text("\(call.serverName) / \(call.toolName)")
                        .font(.system(size: 11.2, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.readTextPrimaryColor)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if call.isMutating {
                        Text(L10n.text("写入", "Write", language: language))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.readStatusDangerColor)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(palette.readStatusDangerColor.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    Spacer(minLength: 4)
                    if let ms = call.durationMs {
                        Text(ms >= 1000 ? String(format: "%.1fs", Double(ms) / 1000.0) : "\(ms)ms")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(palette.readTextSecondaryColor.opacity(0.78))
                    }
                    Text(toolStatusText(call.status))
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.readTextSecondaryColor)
                    if hasDetails {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(palette.readTextSecondaryColor.opacity(0.78))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    if !args.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.text("输入参数", "Arguments", language: language))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.readTextSecondaryColor.opacity(0.78))
                            Text(args)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(palette.readTextSecondaryColor)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if !output.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.text("返回结果", "Result", language: language))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.readTextSecondaryColor.opacity(0.78))
                            ScrollView {
                                Text(String(output.prefix(2400)))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(call.status == .failed ? palette.readStatusDangerColor : palette.readTextSecondaryColor)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                            .frame(maxHeight: 130)
                        }
                    }
                }
                .padding(.top, 4)
                .overlay(alignment: .top) {
                    Rectangle().fill(palette.readSubtleBorderColor).frame(height: 1)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(palette.codeBlockColor)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    @ViewBuilder
    private func toolStatusIcon(_ status: ChatDisplayToolCall.Status) -> some View {
        switch status {
        case .running:
            ProgressView().controlSize(.small).scaleEffect(0.6)
        case .awaitingApproval:
            Image(systemName: "hand.raised.fill").font(.system(size: 11)).foregroundStyle(palette.readStatusWarningColor)
        case .completed:
            Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(palette.readStatusSuccessColor)
        case .denied:
            Image(systemName: "xmark.shield.fill").font(.system(size: 11)).foregroundStyle(palette.readStatusWarningColor)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 11)).foregroundStyle(palette.readStatusDangerColor)
        }
    }

    private func toolStatusText(_ status: ChatDisplayToolCall.Status) -> String {
        switch status {
        case .running: L10n.text("执行中", "Running", language: language)
        case .awaitingApproval: L10n.text("待确认", "Pending", language: language)
        case .completed: L10n.text("已完成", "Done", language: language)
        case .denied: L10n.text("已拒绝", "Denied", language: language)
        case .failed: L10n.text("执行失败", "Failed", language: language)
        }
    }
}

/// Shared native macOS confirmation modal before executing any mutating MCP tool (`Spec #28`).
/// Marked `interactiveDismissDisabled(true)` so pressing Esc cannot silently orphan the continuation.
struct MCPWriteApprovalSheet: View {
    let approval: PendingMCPApproval
    let palette: ThemePalette
    var language: AppLanguage = .zhHans

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(palette.statusWarningColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text("确认执行写入 / 副作用 MCP 工具", "Confirm Mutating MCP Tool Call", language: language))
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)
                    Text(L10n.text("该工具可能修改外部文件、笔记或远端状态，请核对参数后确认。", "This tool may modify files, notes, or external state. Review arguments before approving.", language: language))
                        .font(.system(size: 11.8))
                        .foregroundStyle(palette.textSecondaryColor)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.text("服务器：", "Server: ", language: language))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.textSecondaryColor)
                    Text(approval.request.serverName)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(palette.textPrimaryColor)
                    Spacer()
                    Text(L10n.text("工具名：", "Tool: ", language: language))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.textSecondaryColor)
                    Text(approval.request.toolName)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.textPrimaryColor)
                }
                if !approval.request.description.isEmpty {
                    Text(approval.request.description)
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.textSecondaryColor)
                }
            }
            .padding(10)
            .background(palette.cardSurfaceColor)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))

            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.text("调用参数（JSON）", "Arguments (JSON)", language: language))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.textSecondaryColor)
                ScrollView {
                    Text(approval.request.argumentsJSON)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(palette.textPrimaryColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(8)
                        .themedSlimScrollbar(palette: palette)
                }
                .frame(height: 120)
                .background(palette.controlFillColor)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
            }

            HStack {
                Spacer()
                SettingsSecondaryButton(palette: palette, action: {
                    approval.resolveOnce(false)
                }) {
                    Text(L10n.text("拒绝执行", "Deny", language: language))
                }
                .keyboardShortcut(.cancelAction)

                SettingsPrimaryButton(title: L10n.text("允许执行", "Approve", language: language), palette: palette) {
                    approval.resolveOnce(true)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 460)
        .themedPopoverChrome(palette: palette)
        .environment(\.locale, language.locale)
        .interactiveDismissDisabled(true)
    }
}
