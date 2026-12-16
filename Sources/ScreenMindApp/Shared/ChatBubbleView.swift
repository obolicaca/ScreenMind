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
    var onOpenModelSettings: (() -> Void)?

    @State private var showReasoning = false

    var body: some View {
        if message.role == .user {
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
        } else {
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
                            Text("思考过程（\(message.reasoningContent.count) 字）")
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
                            HStack(spacing: 6) {
                                toolStatusIcon(call.status)
                                Text("\(call.serverName) / \(call.toolName)")
                                    .font(.system(size: 11.2, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.readTextPrimaryColor)
                                if call.isMutating {
                                    Text("写入")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(palette.statusDangerColor)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(palette.statusDangerColor.opacity(0.12))
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                }
                                Spacer()
                                Text(toolStatusText(call.status))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(palette.readTextSecondaryColor)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(palette.codeBlockColor)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                    }
                }

                if !message.content.isEmpty {
                    NativeMarkdownView(markdown: message.content, palette: palette, baseFontSize: fontSize)
                } else if message.isStreaming && message.errorMessage == nil {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.72)
                        Text("正在生成回答…")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.readTextSecondaryColor)
                    }
                }

                if let err = message.errorMessage {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(palette.statusDangerColor)
                            Text(err)
                                .font(.system(size: 12))
                                .foregroundStyle(palette.readTextPrimaryColor)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let onOpenModelSettings {
                            Button("前往偏好设置检查大模型 / 密钥配置") {
                                onOpenModelSettings()
                            }
                            .buttonStyle(.link)
                            .font(.system(size: 11.5))
                        }
                    }
                    .padding(9)
                    .background(palette.statusDangerColor.opacity(0.10))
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
                                        .foregroundStyle(palette.isReadSurfaceDark ? palette.accentPrimaryColor : Color(hex: 0x0284C7))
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
        }
    }

    @ViewBuilder
    private func toolStatusIcon(_ status: ChatDisplayToolCall.Status) -> some View {
        switch status {
        case .running:
            ProgressView().controlSize(.small).scaleEffect(0.6)
        case .awaitingApproval:
            Image(systemName: "hand.raised.fill").font(.system(size: 11)).foregroundStyle(Color(hex: palette.statusWarningHex))
        case .completed:
            Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(Color(hex: palette.statusSuccessHex))
        case .denied:
            Image(systemName: "xmark.shield.fill").font(.system(size: 11)).foregroundStyle(Color(hex: palette.statusWarningHex))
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

/// Shared native macOS confirmation modal before executing any mutating MCP tool (`Spec #28`).
/// Marked `interactiveDismissDisabled(true)` so pressing Esc cannot silently orphan the continuation.
struct MCPWriteApprovalSheet: View {
    let approval: PendingMCPApproval
    let palette: ThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color(hex: palette.statusWarningHex))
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
            .background(palette.cardSurfaceColor)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.cardBorderColor, lineWidth: 1))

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
                .background(palette.controlFillColor)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            HStack {
                Spacer()
                SettingsSecondaryButton(palette: palette, action: {
                    approval.resolveOnce(false)
                }) {
                    Text("拒绝执行")
                }
                .keyboardShortcut(.cancelAction)

                SettingsPrimaryButton(title: "允许执行", palette: palette) {
                    approval.resolveOnce(true)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 460)
        .preferredColorScheme(palette.isDarkSurface ? .dark : .light)
        .interactiveDismissDisabled(true)
    }
}
