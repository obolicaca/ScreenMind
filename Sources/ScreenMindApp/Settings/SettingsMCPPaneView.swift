import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI
import UniformTypeIdentifiers

private struct DraftKeyValueRow: Identifiable, Equatable {
    let id: UUID
    var key: String
    var value: String

    init(id: UUID = UUID(), key: String = "", value: String = "") {
        self.id = id
        self.key = key
        self.value = value
    }
}

private enum MCPInlinePanelMode: Equatable {
    case form
    case importJSON
}

private enum MCPToolSortMode: Equatable {
    case source
    case name
}

/// Full MCP Server management tab in Settings (`FR-04.1`):
/// Native ScreenMind `SettingsPaneHeader` + equal-width inline Add/Edit & two-step JSON Import panels,
/// collapsible cross-server tool search, per-tool enable/disable toggles, SSE + Streamable-HTTP + STDIO,
/// Browser OAuth 2.1 (PKCE) authentication, Keychain secret stripping, 6-theme & ZH/EN bilingual parity.
struct SettingsMCPPaneView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var servers: [MCPServerConfig] = []
    @State private var states: [String: MCPServerConnectionState] = [:]
    @State private var liveToolsByServer: [String: [MCPToolDefinition]] = [:]
    @State private var statusBanner: String?
    @State private var isErrorBanner: Bool = false

    // Inline Panel State (mutually exclusive: Add/Edit form vs Import JSON)
    @State private var activePanel: MCPInlinePanelMode?
    @State private var editingServerOriginal: MCPServerConfig?
    @State private var draftName: String = ""
    @State private var draftTransport: MCPTransportKind = .streamableHTTP
    @State private var draftURL: String = ""
    @State private var draftCommand: String = ""
    @State private var draftArgs: String = ""
    @State private var draftAuthMode: MCPAuthMode = .none
    @State private var draftBearerToken: String = ""
    @State private var draftHeaders: [DraftKeyValueRow] = []
    @State private var draftEnvRows: [DraftKeyValueRow] = []
    @State private var draftValidationError: String?

    // Two-step JSON Import State
    @State private var importJSONText: String = ""
    @State private var importPreviewItems: [MCPImportPreviewItem]?
    @State private var importPreviewError: String?

    // Cross-server Tool Search & Card Expansion
    @State private var isToolSearchExpanded: Bool = false
    @State private var toolSearchQuery: String = ""
    @State private var toolSourceFilter: String = ""
    @State private var toolSortMode: MCPToolSortMode = .source
    @State private var expandedServerIDs: Set<UUID> = []

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var lang: AppLanguage {
        settingsStore.settings.language
    }

    private func t(_ zh: String, _ en: String) -> String {
        L10n.text(zh, en, language: lang)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 1. Native SettingsPaneHeader + Compact Write-Confirm Safety Toggle
            HStack(alignment: .center, spacing: 12) {
                SettingsPaneHeader(
                    icon: "point.3.connected.trianglepath.dotted",
                    title: t("MCP 扩展", "MCP Extensions"),
                    subtitle: t(
                        "支持 STDIO 与 HTTP / SSE，密钥自动托管钥匙串。",
                        "STDIO & HTTP/SSE servers with Keychain secret storage."
                    ),
                    palette: palette
                )
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    Text(t("写入前确认", "Confirm Writes"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.textSecondaryColor)
                    Toggle("", isOn: $settingsStore.settings.confirmBeforeWriteMCPTool)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .tint(palette.accentPrimaryColor)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(palette.cardSurfaceColor)
                .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .stroke(palette.cardBorderColor, lineWidth: 1)
                )
                .darkTooltip(
                    t("只读工具自动执行，修改/写入类工具先弹窗确认", "Read-only tools run automatically; mutating tools ask first"),
                    edge: .bottom,
                    alignment: .trailing
                )
            }

            // 2. Two Equal-Width Top Action Buttons (Inline Mutually Exclusive Panels)
            HStack(spacing: 10) {
                topActionButton(
                    icon: "plus",
                    title: t("添加 MCP 服务器", "Add MCP Server"),
                    active: activePanel == .form && editingServerOriginal == nil
                ) {
                    if activePanel == .form && editingServerOriginal == nil {
                        activePanel = nil
                    } else {
                        openAddForm()
                    }
                }

                topActionButton(
                    icon: "curlybraces",
                    title: t("导入 JSON", "Import JSON"),
                    active: activePanel == .importJSON
                ) {
                    if activePanel == .importJSON {
                        activePanel = nil
                    } else {
                        editingServerOriginal = nil
                        importPreviewItems = nil
                        importPreviewError = nil
                        activePanel = .importJSON
                    }
                }
            }

            if let banner = statusBanner {
                HStack(spacing: 7) {
                    Image(systemName: isErrorBanner ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(isErrorBanner ? palette.statusDangerColor : Color(hex: palette.statusSuccessHex))
                    Text(banner)
                        .font(.system(size: 11.6))
                        .foregroundStyle(palette.textPrimaryColor)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button {
                        statusBanner = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.textSecondaryColor)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background((isErrorBanner ? palette.statusDangerColor : Color(hex: palette.statusSuccessHex)).opacity(0.09))
                .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            }

            // 3. Inline Expandable Add/Edit or Two-Step JSON Import Card
            if activePanel == .form {
                inlineServerFormCard
            } else if activePanel == .importJSON {
                inlineImportJSONCard
            }

            // 4. Collapsible Cross-Server Tool Search Bar
            if !servers.isEmpty {
                collapsibleToolSearchCard
            }

            // 5. Server Cards List
            if servers.isEmpty {
                SettingsGroupedCard(palette: palette) {
                    VStack(spacing: 5) {
                        Text(t("尚未配置任何 MCP 服务器", "No MCP Servers Configured"))
                            .font(.system(size: 12.2, weight: .medium))
                            .foregroundStyle(palette.textPrimaryColor)
                        Text(
                            t(
                                "点击上方「添加 MCP 服务器」或「导入 JSON」（兼容 Claude / Cursor）即可快速接入。",
                                "Click Add MCP Server or Import JSON (Claude / Cursor compatible) above to get started."
                            )
                        )
                        .font(.system(size: 11.2))
                        .foregroundStyle(palette.textSecondaryColor)
                        .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(servers) { server in
                        serverCard(for: server)
                    }
                }
            }
        }
        .task {
            await reloadAll(autoConnectEnabled: true)
        }
    }

    // MARK: - Top Equal-Width Action Button

    private func topActionButton(
        icon: String,
        title: String,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11.2, weight: .medium))
                Text(title)
                    .font(.system(size: 12, weight: active ? .semibold : .medium))
            }
            .foregroundStyle(active ? palette.accentInkColor : palette.textPrimaryColor)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(active ? palette.accentSoftColor : (palette.isGlass ? palette.controlFillColor : palette.cardSurfaceColor))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(active ? palette.accentPrimaryColor.opacity(0.65) : palette.strongBorderColor, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Inline Add / Edit Server Card (Fig 2)

    private var inlineServerFormCard: some View {
        SettingsGroupedCard(palette: palette) {
            VStack(alignment: .leading, spacing: 12) {
                // Name
                VStack(alignment: .leading, spacing: 5) {
                    Text(t("名称", "Name"))
                        .font(.system(size: 11.8, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)
                    TextField(
                        t("例如：weather、github、my-tools", "e.g. weather, github, my-tools"),
                        text: $draftName
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textPrimaryColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .stroke(palette.cardBorderColor, lineWidth: 1)
                    )
                }

                // Transport Protocol Segmented Pills
                VStack(alignment: .leading, spacing: 5) {
                    Text(t("传输协议", "Transport"))
                        .font(.system(size: 11.8, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)
                    HStack(spacing: 6) {
                        ForEach([MCPTransportKind.streamableHTTP, .sse, .stdio], id: \.self) { kind in
                            let selected = draftTransport == kind
                            Button {
                                draftTransport = kind
                                draftValidationError = nil
                            } label: {
                                Text(kind.protocolChipLabel)
                                    .font(.system(size: 11.6, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? palette.accentForegroundColor : palette.textPrimaryColor)
                                    .padding(.horizontal, 10)
                                    .frame(height: 25)
                                    .background(selected ? palette.accentPrimaryColor : palette.controlFillColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                            .stroke(selected ? Color.clear : palette.cardBorderColor, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if draftTransport == .stdio {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(t("命令（Command）", "Command"))
                            .font(.system(size: 11.8, weight: .semibold))
                            .foregroundStyle(palette.textPrimaryColor)
                        TextField(t("例如：npx、uvx、node", "e.g. npx, uvx, node"), text: $draftCommand)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.2, design: .monospaced))
                            .foregroundStyle(palette.textPrimaryColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7.5, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(t("参数（Args，空格分隔）", "Arguments (space-separated)"))
                            .font(.system(size: 11.8, weight: .semibold))
                            .foregroundStyle(palette.textPrimaryColor)
                        TextField(t("例如：-y @modelcontextprotocol/server-filesystem /Users", "e.g. -y @modelcontextprotocol/server-filesystem /Users"), text: $draftArgs)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.2, design: .monospaced))
                            .foregroundStyle(palette.textPrimaryColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7.5, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
                    }

                    dynamicKeyValueSection(
                        title: t("环境变量（Env）", "Environment Variables"),
                        addTitle: t("+ 添加环境变量", "+ Add Variable"),
                        keyPlaceholder: "API_KEY",
                        rows: $draftEnvRows
                    )
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("URL")
                            .font(.system(size: 11.8, weight: .semibold))
                            .foregroundStyle(palette.textPrimaryColor)
                        TextField("https://example.com/mcp", text: $draftURL)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.2, design: .monospaced))
                            .foregroundStyle(palette.textPrimaryColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7.5, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
                    }

                    // Auth Mode Segmented Pills
                    VStack(alignment: .leading, spacing: 6) {
                        Text(t("认证方式", "Authentication"))
                            .font(.system(size: 11.8, weight: .semibold))
                            .foregroundStyle(palette.textPrimaryColor)
                        HStack(spacing: 6) {
                            authModePill(.none, title: t("无", "None"))
                            authModePill(.bearerToken, title: "Bearer Token")
                            authModePill(.oauth, title: t("OAuth 浏览器登录", "OAuth (Browser)"))
                        }

                        if draftAuthMode == .bearerToken {
                            HStack(spacing: 8) {
                                SecureField(
                                    editingServerOriginal != nil
                                        ? t("留空保留原钥匙串令牌，或输入新令牌", "Leave blank to keep existing Keychain token")
                                        : t("输入访问令牌（自动存入 macOS 钥匙串）", "Enter access token (stored in Keychain)"),
                                    text: $draftBearerToken
                                )
                                .textFieldStyle(.plain)
                                .font(.system(size: 12.2, design: .monospaced))
                                .foregroundStyle(palette.textPrimaryColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(palette.controlFillColor)
                                .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 7.5, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))

                                keychainBadge
                            }
                        } else if draftAuthMode == .oauth {
                            Text(
                                t(
                                    "连接或遇到 401 时将自动拉起默认浏览器完成 OAuth 2.1 (PKCE) 授权，令牌仅存 macOS 钥匙串。",
                                    "Opens your default browser for OAuth 2.1 (PKCE) sign-in on connect or HTTP 401. Tokens live exclusively in Keychain."
                                )
                            )
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textSecondaryColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                    }

                    dynamicKeyValueSection(
                        title: t("自定义 Headers", "Custom Headers"),
                        addTitle: t("+ 添加 Header", "+ Add Header"),
                        keyPlaceholder: "X-Custom-Header",
                        rows: $draftHeaders
                    )
                }

                if let err = draftValidationError {
                    Text(err)
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.statusDangerColor)
                }

                SettingsCardDivider(palette: palette)

                HStack(spacing: 10) {
                    Text(
                        editingServerOriginal == nil
                            ? t("新增服务器在保存后会自动连接并验证。", "New servers connect and verify automatically upon saving.")
                            : t("保存后将自动重新连接并刷新工具清单。", "Reconnects and refreshes tools upon saving.")
                    )
                    .font(.system(size: 11.2))
                    .foregroundStyle(palette.textSecondaryColor)
                    Spacer(minLength: 6)
                    SettingsSecondaryButton(palette: palette, action: {
                        activePanel = nil
                        editingServerOriginal = nil
                        draftValidationError = nil
                    }) {
                        Text(t("取消", "Cancel"))
                    }
                    SettingsPrimaryButton(
                        title: t("保存", "Save"),
                        palette: palette,
                        disabled: !canSubmitForm
                    ) {
                        saveServerForm()
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func authModePill(_ mode: MCPAuthMode, title: String) -> some View {
        let selected = draftAuthMode == mode
        return Button {
            draftAuthMode = mode
        } label: {
            Text(title)
                .font(.system(size: 11.6, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? palette.accentForegroundColor : palette.textPrimaryColor)
                .padding(.horizontal, 10)
                .frame(height: 25)
                .background(selected ? palette.accentPrimaryColor : palette.controlFillColor)
                .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .stroke(selected ? Color.clear : palette.cardBorderColor, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func dynamicKeyValueSection(
        title: String,
        addTitle: String,
        keyPlaceholder: String,
        rows: Binding<[DraftKeyValueRow]>
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 11.8, weight: .semibold))
                    .foregroundStyle(palette.textPrimaryColor)
                Spacer()
                Text(t("敏感键自动转存钥匙串", "Sensitive keys auto-stored in Keychain"))
                    .font(.system(size: 10.6))
                    .foregroundStyle(palette.textTertiaryColor)
            }

            ForEach(rows) { $row in
                let isSecret = MCPConfigStore.isSecretKeyName(row.key)
                HStack(spacing: 6) {
                    TextField(keyPlaceholder, text: $row.key)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.8, design: .monospaced))
                        .foregroundStyle(palette.textPrimaryColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: 170)
                        .background(palette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6.5, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))

                    Group {
                        if isSecret {
                            SecureField(
                                editingServerOriginal != nil ? t("留空保留原值", "Keep existing") : "Value",
                                text: $row.value
                            )
                        } else {
                            TextField("Value", text: $row.value)
                        }
                    }
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.8, design: .monospaced))
                    .foregroundStyle(palette.textPrimaryColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6.5, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))

                    if isSecret {
                        keychainBadge
                    }

                    Button {
                        rows.wrappedValue.removeAll { $0.id == row.id }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.textSecondaryColor)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .darkTooltip(t("移除此项", "Remove row"), edge: .top)
                }
            }

            Button {
                rows.wrappedValue.append(DraftKeyValueRow())
            } label: {
                Text(addTitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textSecondaryColor)
                    .frame(maxWidth: .infinity)
                    .frame(height: 31)
                    .background(Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .foregroundStyle(palette.strongBorderColor)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var keychainBadge: some View {
        HStack(spacing: 3) {
            Image(systemName: "lock.fill")
                .font(.system(size: 8.5))
            Text(t("钥匙串托管", "Keychain"))
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(palette.accentInkColor)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(palette.accentSoftColor)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    private var canSubmitForm: Bool {
        let nameOK = !draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if draftTransport == .stdio {
            return nameOK && !draftCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return nameOK && !draftURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Inline Two-Step Import JSON Card (Fig 3)

    private var inlineImportJSONCard: some View {
        SettingsGroupedCard(palette: palette) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(t("粘贴 MCP 配置 JSON", "Paste MCP Configuration JSON"))
                        .font(.system(size: 12.2, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)
                    Spacer()
                    if importPreviewItems == nil {
                        Button {
                            importJSONText = """
                            {
                              "mcpServers": {
                                "weather": {
                                  "type": "streamable-http",
                                  "url": "https://example.com/mcp"
                                }
                              }
                            }
                            """
                            importPreviewError = nil
                        } label: {
                            Text(t("填入示例", "Load Sample"))
                                .font(.system(size: 11.2, weight: .medium))
                                .foregroundStyle(palette.accentInkColor)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let items = importPreviewItems {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(items) { item in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(item.name)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(palette.textPrimaryColor)
                                        protocolBadge(item.transport)
                                        Text(item.willOverwrite ? t("将覆盖同名项", "Overwrites") : t("新增", "New"))
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(item.willOverwrite ? Color(hex: palette.statusWarningHex) : Color(hex: palette.statusSuccessHex))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background((item.willOverwrite ? Color(hex: palette.statusWarningHex) : Color(hex: palette.statusSuccessHex)).opacity(0.12))
                                            .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                                    }
                                    Text(item.transport == .stdio ? ([item.commandOrURL] + item.args).joined(separator: " ") : item.commandOrURL)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(palette.textSecondaryColor)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer(minLength: 6)
                                if item.secretCount > 0 {
                                    Text(t("\(item.secretCount) 项密钥 → 钥匙串", "\(item.secretCount) secret(s) → Keychain"))
                                        .font(.system(size: 10.2, weight: .semibold))
                                        .foregroundStyle(palette.accentInkColor)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(palette.accentSoftColor)
                                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                } else {
                    TextEditor(text: $importJSONText)
                        .font(.system(size: 11.8, design: .monospaced))
                        .foregroundStyle(palette.textPrimaryColor)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .frame(minHeight: 116, maxHeight: 170)
                        .background(palette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(palette.cardBorderColor, lineWidth: 1)
                        )
                }

                if let err = importPreviewError {
                    Text(err)
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.statusDangerColor)
                        .fixedSize(horizontal: false, vertical: true)
                }

                SettingsCardDivider(palette: palette)

                HStack(spacing: 8) {
                    if importPreviewItems != nil {
                        SettingsSecondaryButton(palette: palette, action: {
                            importPreviewItems = nil
                            importPreviewError = nil
                        }) {
                            Text(t("返回修改", "Back to Edit"))
                        }
                    } else {
                        SettingsSecondaryButton(palette: palette, action: {
                            pickJSONFileIntoEditor()
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 11))
                                Text(t("上传 JSON", "Upload JSON"))
                            }
                        }
                    }

                    Spacer()

                    SettingsSecondaryButton(palette: palette, action: {
                        activePanel = nil
                        importPreviewItems = nil
                        importPreviewError = nil
                    }) {
                        Text(t("取消", "Cancel"))
                    }

                    if let items = importPreviewItems {
                        SettingsPrimaryButton(
                            title: t("确认导入 (\(items.count))", "Confirm Import (\(items.count))"),
                            palette: palette
                        ) {
                            confirmJSONImport()
                        }
                    } else {
                        SettingsPrimaryButton(
                            title: t("预览配置", "Preview Config"),
                            palette: palette,
                            disabled: importJSONText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ) {
                            previewJSONImport()
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Collapsible Cross-Server Tool Search Bar

    private var allVisibleTools: [MCPToolDefinition] {
        var collected: [MCPToolDefinition] = []
        var seen: Set<String> = []
        for server in servers where server.isEnabled {
            let tools = effectiveTools(for: server)
            for tool in tools where seen.insert(tool.id).inserted {
                collected.append(tool)
            }
        }
        if !toolSourceFilter.isEmpty {
            collected = collected.filter { $0.serverName == toolSourceFilter }
        }
        let q = toolSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            collected = collected.filter {
                $0.toolName.lowercased().contains(q)
                    || $0.description.lowercased().contains(q)
                    || $0.serverName.lowercased().contains(q)
            }
        }
        if toolSortMode == .name {
            collected.sort { $0.toolName.localizedCaseInsensitiveCompare($1.toolName) == .orderedAscending }
        }
        return collected
    }

    private var collapsibleToolSearchCard: some View {
        let matched = allVisibleTools
        let sourcesWithTools = servers.filter { $0.isEnabled && !effectiveTools(for: $0).isEmpty }.map(\.name)

        return SettingsGroupedCard(palette: palette) {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        isToolSearchExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: isToolSearchExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.textSecondaryColor)
                            .frame(width: 12)
                        Text(t("搜索工具 · 来源排序", "Search Tools · Sort by Source"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textPrimaryColor)
                        Spacer()
                        Text(t("\(matched.count) 个工具", "\(matched.count) tools"))
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textTertiaryColor)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isToolSearchExpanded {
                    SettingsCardDivider(palette: palette)
                        .padding(.vertical, 6)

                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.textTertiaryColor)
                            TextField(t("搜索工具名称或功能描述…", "Search tool name or description…"), text: $toolSearchQuery)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12))
                                .foregroundStyle(palette.textPrimaryColor)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(palette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                        Button {
                            toolSortMode = (toolSortMode == .source) ? .name : .source
                        } label: {
                            Text(toolSortMode == .source ? t("按来源", "By Source") : t("按名称", "By Name"))
                                .font(.system(size: 11.2, weight: .medium))
                                .foregroundStyle(palette.textPrimaryColor)
                                .padding(.horizontal, 9)
                                .frame(height: 27)
                                .background(palette.controlFillColor)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    if !sourcesWithTools.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                sourceFilterChip(label: t("全部来源", "All Sources"), value: "")
                                ForEach(sourcesWithTools, id: \.self) { src in
                                    sourceFilterChip(label: src, value: src)
                                }
                            }
                            .padding(.top, 8)
                        }
                    }

                    if matched.isEmpty {
                        Text(t("未找到匹配工具", "No matching tools"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.textTertiaryColor)
                            .padding(.top, 10)
                            .padding(.bottom, 4)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(matched) { tool in
                                    HStack(alignment: .center, spacing: 8) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(tool.toolName)
                                                .font(.system(size: 11.6, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(palette.textPrimaryColor)
                                            if !tool.description.isEmpty {
                                                Text(tool.description)
                                                    .font(.system(size: 10.8))
                                                    .foregroundStyle(palette.textSecondaryColor)
                                                    .lineLimit(2)
                                            }
                                        }
                                        Spacer(minLength: 6)
                                        Text(tool.serverName)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(palette.textSecondaryColor)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(palette.cardSurfaceColor)
                                            .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                                        toolSafetyBadge(isMutating: tool.isMutating)
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(palette.controlFillColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                }
                            }
                        }
                        .frame(maxHeight: 200)
                        .padding(.top, 8)
                    }
                }
            }
        }
    }

    private func sourceFilterChip(label: String, value: String) -> some View {
        let active = toolSourceFilter == value
        return Button {
            toolSourceFilter = value
        } label: {
            Text(label)
                .font(.system(size: 10.8, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? palette.accentInkColor : palette.textSecondaryColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(active ? palette.accentSoftColor : palette.controlFillColor)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Server Card (Fig 1 + Browser OAuth + Per-Tool Toggles)

    private func serverCard(for server: MCPServerConfig) -> some View {
        let state = states[server.name] ?? .disconnected
        let tools = effectiveTools(for: server)
        let isExpanded = expandedServerIDs.contains(server.id)
        let disabledSet = Set(server.disabledToolNames)

        return SettingsGroupedCard(palette: palette) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 10) {
                    // Expandable Left Info
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            if isExpanded {
                                expandedServerIDs.remove(server.id)
                            } else {
                                expandedServerIDs.insert(server.id)
                            }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 7) {
                                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(palette.textSecondaryColor)
                                    .frame(width: 11)
                                Circle()
                                    .fill(statusDotColor(state, enabled: server.isEnabled))
                                    .frame(width: 7.5, height: 7.5)
                                Text(server.name)
                                    .font(.system(size: 12.6, weight: .semibold))
                                    .foregroundStyle(palette.textPrimaryColor)
                                    .lineLimit(1)
                                if server.authMode == .oauth && !state.isAuthRequired {
                                    Text("OAuth")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(palette.accentInkColor)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(palette.accentSoftColor)
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                }
                            }

                            if let verified = server.lastVerifiedAt {
                                Text("\(t("上次验证：", "Last verified: "))\(Self.formatVerifiedDate(verified))")
                                    .font(.system(size: 10.8))
                                    .foregroundStyle(palette.textSecondaryColor)
                                    .padding(.leading, 18)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 6)

                    // Right Controls Row
                    HStack(spacing: 8) {
                        protocolBadge(server.transport)

                        if state.isAuthRequired && server.isEnabled {
                            Button {
                                startBrowserOAuth(for: server)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.up.right.square")
                                        .font(.system(size: 10.5, weight: .semibold))
                                    Text(t("进行身份验证", "Authenticate"))
                                        .font(.system(size: 11.2, weight: .semibold))
                                }
                                .foregroundStyle(palette.accentInkColor)
                                .padding(.horizontal, 9)
                                .frame(height: 25)
                                .background(palette.accentSoftColor)
                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                        .stroke(palette.accentPrimaryColor.opacity(0.55), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .darkTooltip(t("跳转系统浏览器完成 OAuth 身份验证", "Open browser for OAuth sign-in"), edge: .top)
                        } else {
                            Text(statusLabel(state, enabled: server.isEnabled))
                                .font(.system(size: 11.2))
                                .foregroundStyle(palette.textSecondaryColor)
                                .lineLimit(1)

                            Text(
                                tools.isEmpty
                                    ? t("暂无清单", "No manifest")
                                    : t("\(tools.count) 个工具", "\(tools.count) tools")
                            )
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textSecondaryColor)
                            .lineLimit(1)
                        }

                        Toggle(
                            "",
                            isOn: Binding(
                                get: { server.isEnabled },
                                set: { enabled in toggleServerEnabled(server, enabled: enabled) }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .tint(palette.accentPrimaryColor)

                        Button {
                            refreshServer(server)
                        } label: {
                            Group {
                                if case .connecting = state {
                                    ProgressView().controlSize(.mini).scaleEffect(0.75)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(palette.textSecondaryColor)
                                }
                            }
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .darkTooltip(t("重新连接并刷新工具", "Reconnect & refresh tools"), edge: .top)

                        Rectangle()
                            .fill(palette.subtleBorderColor)
                            .frame(width: 1, height: 14)

                        Button {
                            openEditForm(for: server)
                        } label: {
                            Image(systemName: "pencil")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(palette.textSecondaryColor)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .darkTooltip(t("编辑服务器", "Edit server"), edge: .top)

                        Button {
                            deleteServer(server)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(palette.statusDangerColor.opacity(0.85))
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .darkTooltip(t("删除服务器并清除钥匙串密钥", "Delete server & Keychain secrets"), edge: .top)
                    }
                }
                .padding(.vertical, 5)

                // Active OAuth Waiting Banner
                if case .authenticating = state {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.mini).scaleEffect(0.8)
                        Text(t("已拉起系统浏览器，等待 OAuth 2.1 (127.0.0.1) 授权回调…", "Opened browser — waiting for OAuth 2.1 (127.0.0.1) callback…"))
                            .font(.system(size: 11.4))
                            .foregroundStyle(palette.textPrimaryColor)
                        Spacer()
                        Button {
                            cancelBrowserOAuth(for: server)
                        } label: {
                            Text(t("取消", "Cancel"))
                                .font(.system(size: 11.2, weight: .medium))
                                .foregroundStyle(palette.accentInkColor)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(palette.accentSoftColor)
                    .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                    .padding(.top, 6)
                }

                // Red Actionable Error Strip
                if server.isEnabled, let errMsg = state.errorMessage, !errMsg.isEmpty {
                    SettingsCardDivider(palette: palette)
                        .padding(.top, 6)
                        .padding(.bottom, 7)
                    Text(errMsg)
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.statusDangerColor)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 2)
                }

                // Expanded Tools Drawer with Per-Tool Enable/Disable Switches
                if isExpanded {
                    SettingsCardDivider(palette: palette)
                        .padding(.top, 6)
                        .padding(.bottom, 8)

                    if tools.isEmpty {
                        Text(t("暂无已缓存的工具清单，请检查连接后点击刷新。", "No cached tools yet. Check connection and click Refresh."))
                            .font(.system(size: 11.4))
                            .foregroundStyle(palette.textTertiaryColor)
                            .padding(.bottom, 4)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(tools) { tool in
                                    let isToolEnabled = !disabledSet.contains(tool.toolName)
                                    HStack(alignment: .center, spacing: 8) {
                                        Toggle(
                                            "",
                                            isOn: Binding(
                                                get: { isToolEnabled },
                                                set: { on in toggleSingleTool(server: server, toolName: tool.toolName, enabled: on) }
                                            )
                                        )
                                        .labelsHidden()
                                        .toggleStyle(.checkbox)
                                        .controlSize(.small)

                                        VStack(alignment: .leading, spacing: 1.5) {
                                            Text(tool.toolName)
                                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(isToolEnabled ? palette.textPrimaryColor : palette.textTertiaryColor)
                                            if !tool.description.isEmpty {
                                                Text(tool.description)
                                                    .font(.system(size: 10.6))
                                                    .foregroundStyle(palette.textSecondaryColor)
                                                    .lineLimit(2)
                                            }
                                        }
                                        Spacer(minLength: 6)
                                        toolSafetyBadge(isMutating: tool.isMutating)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(palette.controlFillColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                                }
                            }
                        }
                        .frame(maxHeight: 210)
                    }
                }
            }
        }
    }

    private func protocolBadge(_ kind: MCPTransportKind) -> some View {
        Text(kind.badgeLabel)
            .font(.system(size: 9.6, weight: .semibold, design: .monospaced))
            .foregroundStyle(palette.textSecondaryColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(palette.controlFillColor)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(palette.cardBorderColor, lineWidth: 0.8)
            )
    }

    private func toolSafetyBadge(isMutating: Bool) -> some View {
        let color = isMutating ? Color(hex: palette.statusWarningHex) : Color(hex: palette.statusSuccessHex)
        return Text(isMutating ? t("写入", "Write") : t("只读", "Read"))
            .font(.system(size: 9.6, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 2)
            .background(color.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
    }

    private func statusDotColor(_ state: MCPServerConnectionState, enabled: Bool) -> Color {
        guard enabled else { return palette.textTertiaryColor.opacity(0.45) }
        switch state {
        case .connected: return Color(hex: palette.statusSuccessHex)
        case .connecting, .authenticating: return palette.accentPrimaryColor
        case .authRequired, .failed: return palette.textTertiaryColor
        case .disconnected: return palette.textTertiaryColor.opacity(0.55)
        }
    }

    private func statusLabel(_ state: MCPServerConnectionState, enabled: Bool) -> String {
        guard enabled else { return t("已停用", "Disabled") }
        switch state {
        case .connected: return t("已连接", "Connected")
        case .connecting: return t("连接中…", "Connecting…")
        case .authenticating: return t("等待授权…", "Authenticating…")
        case .authRequired, .failed: return t("需要处理", "Needs Attention")
        case .disconnected: return t("未连接", "Disconnected")
        }
    }

    private func effectiveTools(for server: MCPServerConfig) -> [MCPToolDefinition] {
        if let live = liveToolsByServer[server.name], !live.isEmpty {
            return live
        }
        return server.cachedTools
    }

    private static let verifiedDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/MM/dd HH:mm:ss"
        return f
    }()

    private static func formatVerifiedDate(_ date: Date) -> String {
        verifiedDateFormatter.string(from: date)
    }

    // MARK: - Actions

    private func openAddForm() {
        editingServerOriginal = nil
        draftName = ""
        draftTransport = .streamableHTTP
        draftURL = ""
        draftCommand = ""
        draftArgs = ""
        draftAuthMode = .none
        draftBearerToken = ""
        draftHeaders = []
        draftEnvRows = []
        draftValidationError = nil
        activePanel = .form
    }

    private func openEditForm(for server: MCPServerConfig) {
        editingServerOriginal = server
        draftName = server.name
        draftTransport = server.transport
        draftURL = server.transport == .stdio ? "" : server.commandOrURL
        draftCommand = server.transport == .stdio ? server.commandOrURL : ""
        draftArgs = server.args.joined(separator: " ")
        draftAuthMode = server.authMode
        draftBearerToken = ""
        var hRows: [DraftKeyValueRow] = server.headers.sorted(by: { $0.key < $1.key }).map {
            DraftKeyValueRow(key: $0.key, value: $0.value)
        }
        for secretKey in server.secretHeaderKeys where secretKey.caseInsensitiveCompare("Authorization") != .orderedSame {
            hRows.append(DraftKeyValueRow(key: secretKey, value: ""))
        }
        draftHeaders = hRows

        var eRows: [DraftKeyValueRow] = server.nonSecretEnv.sorted(by: { $0.key < $1.key }).map {
            DraftKeyValueRow(key: $0.key, value: $0.value)
        }
        for secretKey in server.secretEnvKeys {
            eRows.append(DraftKeyValueRow(key: secretKey, value: ""))
        }
        draftEnvRows = eRows
        draftValidationError = nil
        activePanel = .form
    }

    private func saveServerForm() {
        let trimmedName = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            draftValidationError = t("请输入服务器名称。", "Please enter a server name.")
            return
        }
        let endpoint: String
        if draftTransport == .stdio {
            endpoint = draftCommand.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !endpoint.isEmpty else {
                draftValidationError = t("请输入启动命令。", "Please enter a command.")
                return
            }
        } else {
            endpoint = draftURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: endpoint), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                draftValidationError = t("请输入有效的 http:// 或 https:// 地址。", "Please enter a valid http:// or https:// URL.")
                return
            }
        }

        let parsedArgs = draftArgs.split(whereSeparator: \.isWhitespace).map(String.init)
        var nonSecretEnv: [String: String] = [:]
        var secretEnvKeys: [String] = []
        var secretEnvValues: [String: String] = [:]
        if draftTransport == .stdio {
            for row in draftEnvRows {
                let k = row.key.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !k.isEmpty else { continue }
                if MCPConfigStore.isSecretKeyName(k) {
                    secretEnvKeys.append(k)
                    if !row.value.isEmpty { secretEnvValues[k] = row.value }
                } else {
                    nonSecretEnv[k] = row.value
                }
            }
        }

        var nonSecretHeaders: [String: String] = [:]
        var secretHeaderKeys: [String] = []
        var secretHeaderValues: [String: String] = [:]
        if draftTransport != .stdio {
            for row in draftHeaders {
                let k = row.key.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !k.isEmpty else { continue }
                if MCPConfigStore.isSecretKeyName(k) {
                    secretHeaderKeys.append(k)
                    if !row.value.isEmpty { secretHeaderValues[k] = row.value }
                } else {
                    nonSecretHeaders[k] = row.value
                }
            }
            if draftAuthMode == .bearerToken {
                secretHeaderKeys.append("Authorization")
                let trimmedToken = draftBearerToken.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedToken.isEmpty {
                    secretHeaderValues["Authorization"] = trimmedToken.lowercased().hasPrefix("bearer ")
                        ? trimmedToken
                        : "Bearer \(trimmedToken)"
                }
            }
        }

        let original = editingServerOriginal
        let config = MCPServerConfig(
            id: original?.id ?? UUID(),
            name: trimmedName,
            transport: draftTransport,
            commandOrURL: endpoint,
            args: draftTransport == .stdio ? parsedArgs : [],
            nonSecretEnv: nonSecretEnv,
            secretEnvKeys: Array(Set(secretEnvKeys)).sorted(),
            headers: nonSecretHeaders,
            secretHeaderKeys: Array(Set(secretHeaderKeys)).sorted(),
            authMode: draftTransport == .stdio ? .none : draftAuthMode,
            isEnabled: original?.isEnabled ?? true,
            requiresWriteConfirmation: original?.requiresWriteConfirmation ?? true,
            lastVerifiedAt: original?.lastVerifiedAt,
            cachedTools: original?.cachedTools ?? [],
            disabledToolNames: original?.disabledToolNames ?? []
        )

        Task {
            do {
                if let original, original.name != config.name {
                    try await coordinator.aiService.mcpManager.renameServer(
                        from: original.name,
                        to: config,
                        secretEnvValues: secretEnvValues,
                        secretHeaderValues: secretHeaderValues
                    )
                } else {
                    try await coordinator.aiService.mcpManager.upsertServer(
                        config,
                        secretEnvValues: secretEnvValues,
                        secretHeaderValues: secretHeaderValues
                    )
                }
                activePanel = nil
                editingServerOriginal = nil
                await reloadAll(autoConnectEnabled: false)
                if config.isEnabled {
                    if config.authMode == .oauth {
                        await runConnectAndRefresh(serverName: config.name, autoTriggerBrowserOAuthOn401: true)
                    } else {
                        await runConnectAndRefresh(serverName: config.name, autoTriggerBrowserOAuthOn401: false)
                    }
                }
            } catch {
                draftValidationError = error.localizedDescription
            }
        }
    }

    private func pickJSONFileIntoEditor() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            importJSONText = try String(contentsOf: url, encoding: .utf8)
            importPreviewItems = nil
            importPreviewError = nil
        } catch {
            importPreviewError = error.localizedDescription
        }
    }

    private func previewJSONImport() {
        guard let data = importJSONText.data(using: .utf8) else { return }
        Task {
            do {
                let preview = try await coordinator.aiService.mcpManager.previewImportMCPJSON(data: data)
                importPreviewItems = preview
                importPreviewError = nil
            } catch {
                importPreviewItems = nil
                importPreviewError = error.localizedDescription
            }
        }
    }

    private func confirmJSONImport() {
        guard let data = importJSONText.data(using: .utf8) else { return }
        Task {
            do {
                let imported = try await coordinator.aiService.mcpManager.importMCPJSON(data: data)
                activePanel = nil
                importJSONText = ""
                importPreviewItems = nil
                importPreviewError = nil
                statusBanner = t("已导入 \(imported.count) 台 MCP 服务器，正在自动连接验证…", "Imported \(imported.count) MCP server(s), connecting…")
                isErrorBanner = false
                await reloadAll(autoConnectEnabled: false)
                for cfg in imported where cfg.isEnabled {
                    await runConnectAndRefresh(serverName: cfg.name, autoTriggerBrowserOAuthOn401: false)
                }
            } catch {
                importPreviewError = error.localizedDescription
            }
        }
    }

    private func toggleServerEnabled(_ server: MCPServerConfig, enabled: Bool) {
        var updated = server
        updated.isEnabled = enabled
        Task {
            try? await coordinator.aiService.mcpManager.upsertServer(updated)
            if enabled {
                await runConnectAndRefresh(serverName: updated.name, autoTriggerBrowserOAuthOn401: false)
            } else {
                await coordinator.aiService.mcpManager.disconnect(serverName: updated.name)
                await reloadAll(autoConnectEnabled: false)
            }
        }
    }

    private func toggleSingleTool(server: MCPServerConfig, toolName: String, enabled: Bool) {
        Task {
            try? await coordinator.aiService.mcpManager.setToolEnabled(
                serverName: server.name,
                toolName: toolName,
                enabled: enabled
            )
            await reloadAll(autoConnectEnabled: false)
        }
    }

    private func refreshServer(_ server: MCPServerConfig) {
        Task {
            await runConnectAndRefresh(serverName: server.name, autoTriggerBrowserOAuthOn401: false)
        }
    }

    private func startBrowserOAuth(for server: MCPServerConfig) {
        Task {
            states[server.name] = .authenticating
            do {
                _ = try await coordinator.aiService.mcpManager.authenticateServerInBrowser(
                    serverName: server.name,
                    openURL: { url in
                        await MainActor.run {
                            _ = NSWorkspace.shared.open(url)
                        }
                    }
                )
                statusBanner = t("「\(server.name)」浏览器身份验证成功，已同步工具清单。", "\"\(server.name)\" authenticated via browser and connected.")
                isErrorBanner = false
            } catch is CancellationError {
                statusBanner = nil
            } catch {
                statusBanner = error.localizedDescription
                isErrorBanner = true
            }
            await reloadAll(autoConnectEnabled: false)
        }
    }

    private func cancelBrowserOAuth(for server: MCPServerConfig) {
        Task {
            await coordinator.aiService.mcpManager.cancelBrowserAuthentication(serverName: server.name)
            await reloadAll(autoConnectEnabled: false)
        }
    }

    private func deleteServer(_ server: MCPServerConfig) {
        Task {
            try? await coordinator.aiService.mcpManager.removeServer(named: server.name)
            expandedServerIDs.remove(server.id)
            if editingServerOriginal?.id == server.id {
                activePanel = nil
                editingServerOriginal = nil
            }
            await reloadAll(autoConnectEnabled: false)
        }
    }

    private func runConnectAndRefresh(serverName: String, autoTriggerBrowserOAuthOn401: Bool) async {
        states[serverName] = .connecting
        do {
            _ = try await coordinator.aiService.mcpManager.connect(serverName: serverName)
        } catch {
            if autoTriggerBrowserOAuthOn401, MCPErrorDiagnostics.isAuthRequiredError(error),
               let srv = servers.first(where: { $0.name == serverName }) {
                startBrowserOAuth(for: srv)
                return
            }
        }
        await reloadAll(autoConnectEnabled: false)
    }

    private func reloadAll(autoConnectEnabled: Bool) async {
        let loaded = (try? await coordinator.aiService.mcpManager.loadConfigs()) ?? []
        servers = loaded
        states = await coordinator.aiService.mcpManager.allConnectionStates()
        var toolMap: [String: [MCPToolDefinition]] = [:]
        for cfg in loaded {
            let discovered = await coordinator.aiService.mcpManager.discoveredTools(for: cfg.name)
            toolMap[cfg.name] = discovered.isEmpty ? cfg.cachedTools : discovered
        }
        liveToolsByServer = toolMap
        await coordinator.refreshSplitMCPServersIfLoaded()

        if autoConnectEnabled {
            for cfg in loaded where cfg.isEnabled {
                if case .disconnected = (states[cfg.name] ?? .disconnected) {
                    Task {
                        await runConnectAndRefresh(serverName: cfg.name, autoTriggerBrowserOAuthOn401: false)
                    }
                }
            }
        }
    }
}
