import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI
import UniformTypeIdentifiers

/// Full MCP Server management tab in Settings (`FR-04.1`):
/// STDIO & Streamable HTTP add/edit/toggle/delete, live connect/tool count probe,
/// `mcp.json` import with Keychain secret stripping, global write-tool confirmation toggle,
/// unified theme chrome, and full bilingual (`简体中文` / `English`) support.
struct SettingsMCPPaneView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var servers: [MCPServerConfig] = []
    @State private var states: [String: MCPServerConnectionState] = [:]
    @State private var statusBanner: String?
    @State private var isErrorBanner: Bool = false

    // Add / Edit Server Sheet State
    @State private var showServerSheet = false
    @State private var editingServerOriginal: MCPServerConfig?
    @State private var draftName = ""
    @State private var draftTransport: MCPTransportKind = .stdio
    @State private var draftCommandOrURL = ""
    @State private var draftArgs = ""
    @State private var draftSecretKeyName = ""
    @State private var draftSecretValue = ""
    @State private var draftValidationError: String?

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var lang: AppLanguage {
        settingsStore.settings.language
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                SettingsPaneHeader(
                    icon: "point.3.connected.trianglepath.dotted",
                    title: L10n.text("MCP 工具扩展", "MCP Tool Extensions", language: lang),
                    subtitle: L10n.text(
                        "零依赖原生 JSON-RPC 2.0 客户端，支持 STDIO 与 Streamable HTTP / SSE，Token 自动托管 macOS Keychain。",
                        "Zero-dependency native JSON-RPC 2.0 client for STDIO & Streamable HTTP/SSE with automatic Keychain token storage.",
                        language: lang
                    ),
                    palette: palette
                )
                Spacer(minLength: 6)
                HStack(spacing: 6) {
                    SettingsSecondaryButton(palette: palette, action: {
                        importMCPJSONFile()
                    }) {
                        Text(L10n.text("导入 mcp.json…", "Import mcp.json…", language: lang))
                    }

                    SettingsPrimaryButton(
                        title: L10n.text("添加服务", "Add Server", language: lang),
                        palette: palette
                    ) {
                        openAddSheet()
                    }
                }
            }

            if let banner = statusBanner {
                HStack(spacing: 6) {
                    Image(systemName: isErrorBanner ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(isErrorBanner ? Color(hex: palette.statusDangerHex) : Color(hex: palette.statusSuccessHex))
                    Text(banner)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background((isErrorBanner ? Color(hex: palette.statusDangerHex) : Color(hex: palette.statusSuccessHex)).opacity(0.09))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            SettingsGroupedCard(palette: palette) {
                SettingsToggleRow(
                    title: L10n.text("执行写入 / 修改类 MCP 工具前弹窗确认", "Confirm Before Running Write / Mutating MCP Tools", language: lang),
                    subtitle: L10n.text("只读检索自动执行；写文件、发请求、改状态等副作用操作须经用户确认", "Read-only queries run automatically; file writes, mutations, and side effects ask first", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.confirmBeforeWriteMCPTool
                )
            }

            VStack(alignment: .leading, spacing: 8) {
                SettingsSectionLabel(
                    text: L10n.text("已配置服务器（\(servers.count)）", "Configured Servers (\(servers.count))", language: lang),
                    palette: palette
                )
                .padding(.bottom, 4)

                if servers.isEmpty {
                    VStack(spacing: 6) {
                        Text(L10n.text("尚未配置任何 MCP 服务器", "No MCP Servers Configured", language: lang))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(
                            L10n.text(
                                "点击右上角「导入 mcp.json…」直接兼容导入 Claude Desktop / Cursor 配置，或手动添加 STDIO / HTTP 服务。",
                                "Click \"Import mcp.json…\" to import Claude Desktop / Cursor configs, or click \"Add Server\" for STDIO / HTTP.",
                                language: lang
                            )
                        )
                        .font(.system(size: 11.2))
                        .foregroundStyle(palette.textSecondaryColor)
                        .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    .background(palette.cardSurfaceColor)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
                } else {
                    SettingsGroupedCard(palette: palette) {
                        ForEach(Array(servers.enumerated()), id: \.element.id) { idx, server in
                            if idx > 0 { SettingsCardDivider(palette: palette) }
                            serverRow(server)
                        }
                    }
                }
            }
        }
        .task {
            await reloadServers()
        }
        .sheet(isPresented: $showServerSheet) {
            serverEditorSheet
        }
    }

    private func serverRow(_ server: MCPServerConfig) -> some View {
        let state = states[server.name] ?? .disconnected
        return HStack(spacing: 9) {
            Toggle(
                "",
                isOn: Binding(
                    get: { server.isEnabled },
                    set: { enabled in toggleServerEnabled(server, isEnabled: enabled) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .tint(Color(hex: palette.accentPrimaryHex))
            .darkTooltip(
                server.isEnabled
                    ? L10n.text("停用该 MCP 服务", "Disable MCP server", language: lang)
                    : L10n.text("启用该 MCP 服务", "Enable MCP server", language: lang),
                edge: .bottom
            )

            Circle()
                .fill(stateColor(state))
                .frame(width: 7, height: 7)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(server.name)
                        .font(.system(size: 12.6, weight: .semibold))
                        .foregroundStyle(server.isEnabled ? Color(hex: palette.textPrimaryHex) : palette.textSecondaryColor)
                    Text(server.transport == .stdio ? "STDIO" : "HTTP")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.textSecondaryColor)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(palette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    if !server.secretEnvKeys.isEmpty || !server.secretHeaderKeys.isEmpty {
                        Label("Keychain", systemImage: "lock.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color(hex: palette.statusSuccessHex))
                    }
                }
                Text(serverCommandSummary(server))
                    .font(.system(size: 10.6, design: .monospaced))
                    .foregroundStyle(palette.textSecondaryColor)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(stateDescription(state))
                    .font(.system(size: 10.2))
                    .foregroundStyle(stateColor(state))
            }

            Spacer(minLength: 8)

            let isConnecting: Bool = {
                if case .connecting = state { return true }
                return false
            }()
            SettingsSecondaryButton(palette: palette, disabled: isConnecting, action: {
                toggleConnection(for: server, currentlyConnected: isConnected(state))
            }) {
                Text(
                    isConnecting
                        ? L10n.text("连接中…", "Connecting…", language: lang)
                        : (isConnected(state) ? L10n.text("断开", "Disconnect", language: lang) : L10n.text("连接", "Connect", language: lang))
                )
                .font(.system(size: 11.2, weight: .medium))
            }

            ThemedToolbarIconButton(
                symbol: "pencil",
                palette: palette,
                size: 24,
                iconFontSize: 11.5,
                cornerRadius: 6
            ) {
                openEditSheet(for: server)
            }
            .darkTooltip(L10n.text("编辑此 MCP 服务器", "Edit MCP Server", language: lang), edge: .bottom)

            ThemedToolbarIconButton(
                symbol: "trash",
                palette: palette,
                isDestructive: true,
                size: 24,
                iconFontSize: 11.5,
                cornerRadius: 6
            ) {
                deleteServer(server)
            }
            .darkTooltip(L10n.text("删除此 MCP 服务器", "Delete MCP Server", language: lang), edge: .bottom)
        }
        .padding(.vertical, 6)
    }

    private var serverEditorSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(
                editingServerOriginal == nil
                    ? L10n.text("添加 MCP 工具服务器", "Add MCP Tool Server", language: lang)
                    : L10n.text("编辑 MCP 工具服务器", "Edit MCP Tool Server", language: lang)
            )
            .font(.system(size: 14.5, weight: .semibold))
            .foregroundStyle(Color(hex: palette.textPrimaryHex))

            SettingsSegmentedControl(
                options: [
                    .init(value: MCPTransportKind.stdio, title: L10n.text("本地子进程 (STDIO)", "Local Process (STDIO)", language: lang)),
                    .init(value: MCPTransportKind.streamableHTTP, title: L10n.text("远程 HTTP / SSE", "Remote HTTP / SSE", language: lang))
                ],
                selection: $draftTransport,
                palette: palette,
                expandsFullWidth: true
            )

            TextField(L10n.text("服务器名称（如 filesystem / github）", "Server name (e.g. filesystem / github)", language: lang), text: $draftName)
                .textFieldStyle(.roundedBorder)
                .foregroundStyle(Color(hex: palette.textPrimaryHex))

            if draftTransport == .stdio {
                TextField(L10n.text("可执行命令（如 npx / python3 / /usr/local/bin/...）", "Executable command (e.g. npx / python3)", language: lang), text: $draftCommandOrURL)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                TextField(L10n.text("命令参数（空格分隔）", "Arguments (space-separated)", language: lang), text: $draftArgs)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                TextField(L10n.text("可选敏感环境变量名（如 GITHUB_TOKEN）", "Optional secret env var name (e.g. GITHUB_TOKEN)", language: lang), text: $draftSecretKeyName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                SecureField(
                    editingServerOriginal == nil
                        ? L10n.text("可选敏感环境变量值（存入 Keychain）", "Optional secret env value (stored in Keychain)", language: lang)
                        : L10n.text("留空保留现有 Keychain 凭据，输入则覆盖", "Leave blank to keep existing Keychain secret", language: lang),
                    text: $draftSecretValue
                )
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
            } else {
                TextField(L10n.text("服务 Endpoint URL（如 https://mcp.example.com/mcp）", "Endpoint URL (e.g. https://mcp.example.com/mcp)", language: lang), text: $draftCommandOrURL)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                TextField(L10n.text("可选鉴权 Header 名（默认 Authorization）", "Optional auth header name (default Authorization)", language: lang), text: $draftSecretKeyName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                SecureField(
                    editingServerOriginal == nil
                        ? L10n.text("可选鉴权 Token / Header 值（存入 Keychain）", "Optional auth token / header value (stored in Keychain)", language: lang)
                        : L10n.text("留空保留现有 Keychain 凭据，输入则覆盖", "Leave blank to keep existing Keychain secret", language: lang),
                    text: $draftSecretValue
                )
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
            }

            if let draftValidationError {
                Text(draftValidationError)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.statusDangerColor)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Spacer()
                SettingsSecondaryButton(palette: palette, action: {
                    showServerSheet = false
                }) {
                    Text(L10n.text("取消", "Cancel", language: lang))
                }
                SettingsPrimaryButton(
                    title: editingServerOriginal == nil
                        ? L10n.text("保存服务器", "Save Server", language: lang)
                        : L10n.text("更新服务器", "Update Server", language: lang),
                    palette: palette,
                    disabled: draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || draftCommandOrURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ) {
                    saveServerFromDraft()
                }
            }
        }
        .padding(18)
        .frame(width: 440)
        .background(ThemeWindowBackdrop(theme: settingsStore.settings.theme, palette: palette))
        .preferredColorScheme(settingsStore.settings.theme.swiftUIColorScheme)
        .environment(\.locale, lang.locale)
        .tint(palette.accentPrimaryColor)
    }

    // MARK: - Actions

    private func reloadServers() async {
        do {
            servers = try await coordinator.aiService.mcpManager.loadConfigs()
            states = await coordinator.aiService.mcpManager.allConnectionStates()
        } catch {
            AppLogger.ai.error("Failed reloading MCP servers: \(error.localizedDescription, privacy: .public)")
            isErrorBanner = true
            statusBanner = L10n.text("加载 MCP 配置失败：\(error.localizedDescription)", "Failed loading MCP config: \(error.localizedDescription)", language: lang)
        }
    }

    private func openAddSheet() {
        editingServerOriginal = nil
        draftName = ""
        draftTransport = .stdio
        draftCommandOrURL = ""
        draftArgs = ""
        draftSecretKeyName = ""
        draftSecretValue = ""
        draftValidationError = nil
        showServerSheet = true
    }

    private func openEditSheet(for server: MCPServerConfig) {
        editingServerOriginal = server
        draftName = server.name
        draftTransport = server.transport
        draftCommandOrURL = server.commandOrURL
        draftArgs = server.args.joined(separator: " ")
        draftSecretKeyName = server.transport == .stdio
            ? (server.secretEnvKeys.first ?? "")
            : (server.secretHeaderKeys.first ?? "")
        draftSecretValue = ""
        draftValidationError = nil
        showServerSheet = true
    }

    private func toggleServerEnabled(_ server: MCPServerConfig, isEnabled: Bool) {
        var updated = server
        updated.isEnabled = isEnabled
        let currentLang = lang
        Task {
            do {
                try await coordinator.aiService.mcpManager.upsertServer(updated)
                if !isEnabled {
                    await coordinator.aiService.mcpManager.disconnect(serverName: server.name)
                    settingsStore.settings.enabledMCPServerNames.removeAll { $0 == server.name }
                } else if !settingsStore.settings.enabledMCPServerNames.contains(server.name) {
                    settingsStore.settings.enabledMCPServerNames.append(server.name)
                }
                await reloadServers()
            } catch {
                AppLogger.ai.error("Failed toggling MCP server \(server.name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                isErrorBanner = true
                statusBanner = L10n.text("切换服务器状态失败：\(error.localizedDescription)", "Failed toggling server: \(error.localizedDescription)", language: currentLang)
            }
        }
    }

    private func toggleConnection(for server: MCPServerConfig, currentlyConnected: Bool) {
        let currentLang = lang
        if case .connecting = states[server.name] {
            return
        }
        Task {
            if currentlyConnected {
                await coordinator.aiService.mcpManager.disconnect(serverName: server.name)
            } else {
                states[server.name] = .connecting
                do {
                    let tools = try await coordinator.aiService.mcpManager.connect(serverName: server.name)
                    if servers.contains(where: { $0.name == server.name }) {
                        isErrorBanner = false
                        statusBanner = L10n.text(
                            "「\(server.name)」连接成功，发现 \(tools.count) 个工具。",
                            "Connected to \"\(server.name)\" — discovered \(tools.count) tools.",
                            language: currentLang
                        )
                    }
                } catch is CancellationError {
                    // Disconnected or superseded while connecting; ignore silently
                } catch {
                    if servers.contains(where: { $0.name == server.name }) {
                        isErrorBanner = true
                        statusBanner = L10n.text(
                            "「\(server.name)」连接失败：\(error.localizedDescription)",
                            "Connection to \"\(server.name)\" failed: \(error.localizedDescription)",
                            language: currentLang
                        )
                    }
                }
            }
            states = await coordinator.aiService.mcpManager.allConnectionStates()
        }
    }

    private func deleteServer(_ server: MCPServerConfig) {
        let currentLang = lang
        Task {
            do {
                try await coordinator.aiService.mcpManager.removeServer(named: server.name)
                settingsStore.settings.enabledMCPServerNames.removeAll { $0 == server.name }
                await reloadServers()
                isErrorBanner = false
                statusBanner = L10n.text("已删除 MCP 服务器「\(server.name)」。", "Removed MCP server \"\(server.name)\".", language: currentLang)
            } catch {
                AppLogger.ai.error("Failed deleting MCP server \(server.name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                isErrorBanner = true
                statusBanner = L10n.text("删除失败：\(error.localizedDescription)", "Delete failed: \(error.localizedDescription)", language: currentLang)
            }
        }
    }

    private func saveServerFromDraft() {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cmdOrURL = draftCommandOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedArgs = draftArgs.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let original = editingServerOriginal
        let currentLang = lang

        if draftTransport == .streamableHTTP {
            guard let parsedURL = URL(string: cmdOrURL),
                  let scheme = parsedURL.scheme?.lowercased(),
                  (scheme == "http" || scheme == "https"),
                  !(parsedURL.host ?? "").isEmpty else {
                draftValidationError = L10n.text(
                    "请输入有效的 http:// 或 https:// MCP 服务地址。",
                    "Please enter a valid http:// or https:// MCP endpoint URL.",
                    language: currentLang
                )
                return
            }
        }
        draftValidationError = nil

        var secretEnvKeys = original?.secretEnvKeys ?? []
        var secretHeaderKeys = original?.secretHeaderKeys ?? []
        var secretEnvValues: [String: String] = [:]
        var secretHeaderValues: [String: String] = [:]
        let secretVal = draftSecretValue.trimmingCharacters(in: .whitespacesAndNewlines)

        if !secretVal.isEmpty {
            if draftTransport == .stdio {
                let keyName = draftSecretKeyName.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedKey = keyName.isEmpty ? "API_KEY" : keyName
                secretEnvValues[resolvedKey] = secretVal
                if !secretEnvKeys.contains(resolvedKey) { secretEnvKeys.append(resolvedKey) }
            } else {
                let headerName = draftSecretKeyName.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedHeader = headerName.isEmpty ? "Authorization" : headerName
                let formatted = (resolvedHeader.lowercased() == "authorization" && !secretVal.lowercased().hasPrefix("bearer "))
                    ? "Bearer \(secretVal)"
                    : secretVal
                secretHeaderValues[resolvedHeader] = formatted
                if !secretHeaderKeys.contains(resolvedHeader) { secretHeaderKeys.append(resolvedHeader) }
            }
        }

        let config = MCPServerConfig(
            id: original?.id ?? UUID(),
            name: name,
            transport: draftTransport,
            commandOrURL: cmdOrURL,
            args: draftTransport == .stdio ? parsedArgs : [],
            nonSecretEnv: original?.nonSecretEnv ?? [:],
            secretEnvKeys: draftTransport == .stdio ? secretEnvKeys : [],
            headers: original?.headers ?? [:],
            secretHeaderKeys: draftTransport == .streamableHTTP ? secretHeaderKeys : [],
            isEnabled: original?.isEnabled ?? true,
            requiresWriteConfirmation: original?.requiresWriteConfirmation ?? true
        )

        showServerSheet = false
        Task {
            do {
                if let original, original.name != name {
                    try await coordinator.aiService.mcpManager.renameServer(
                        from: original.name,
                        to: config,
                        secretEnvValues: secretEnvValues,
                        secretHeaderValues: secretHeaderValues
                    )
                    if let idx = settingsStore.settings.enabledMCPServerNames.firstIndex(of: original.name) {
                        settingsStore.settings.enabledMCPServerNames[idx] = name
                    }
                } else {
                    try await coordinator.aiService.mcpManager.upsertServer(
                        config,
                        secretEnvValues: secretEnvValues,
                        secretHeaderValues: secretHeaderValues
                    )
                    if original == nil, config.isEnabled, !settingsStore.settings.enabledMCPServerNames.contains(name) {
                        settingsStore.settings.enabledMCPServerNames.append(name)
                    }
                }
                await reloadServers()
                isErrorBanner = false
                statusBanner = original == nil
                    ? L10n.text("已保存 MCP 服务器「\(name)」。", "Saved MCP server \"\(name)\".", language: currentLang)
                    : L10n.text("已更新 MCP 服务器「\(name)」。", "Updated MCP server \"\(name)\".", language: currentLang)
            } catch {
                AppLogger.ai.error("Failed saving MCP server \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                isErrorBanner = true
                statusBanner = L10n.text("保存失败（含 Keychain 写入检查）：\(error.localizedDescription)", "Save failed (including Keychain check): \(error.localizedDescription)", language: currentLang)
            }
        }
    }

    private func importMCPJSONFile() {
        let currentLang = lang
        let panel = NSOpenPanel()
        panel.title = L10n.text("选择标准 mcp.json 配置文件", "Choose Standard mcp.json File", language: currentLang)
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        Task {
            do {
                let data = try Data(contentsOf: url)
                let imported = try await coordinator.aiService.mcpManager.importMCPJSON(data: data)
                let secretCount = imported.reduce(0) { $0 + $1.secretEnvKeys.count + $1.secretHeaderKeys.count }
                await reloadServers()
                isErrorBanner = false
                statusBanner = L10n.text(
                    "已导入 \(imported.count) 个 MCP 服务器（\(secretCount) 项敏感凭据已自动剥离并转存至 Keychain）。",
                    "Imported \(imported.count) MCP servers (\(secretCount) secrets moved into macOS Keychain).",
                    language: currentLang
                )
            } catch {
                AppLogger.ai.error("Failed importing mcp.json: \(error.localizedDescription, privacy: .public)")
                isErrorBanner = true
                statusBanner = L10n.text("导入失败：\(error.localizedDescription)", "Import failed: \(error.localizedDescription)", language: currentLang)
            }
        }
    }

    private func serverCommandSummary(_ server: MCPServerConfig) -> String {
        server.transport == .stdio
            ? ([server.commandOrURL] + server.args).joined(separator: " ")
            : server.commandOrURL
    }

    private func isConnected(_ state: MCPServerConnectionState) -> Bool {
        if case .connected = state { return true }
        return false
    }

    private func stateColor(_ state: MCPServerConnectionState) -> Color {
        switch state {
        case .disconnected: palette.textSecondaryColor.opacity(0.6)
        case .connecting: Color(hex: palette.statusWarningHex)
        case .connected: Color(hex: palette.statusSuccessHex)
        case .failed: Color(hex: palette.statusDangerHex)
        }
    }

    private func stateDescription(_ state: MCPServerConnectionState) -> String {
        switch state {
        case .disconnected: L10n.text("未连接", "Disconnected", language: lang)
        case .connecting: L10n.text("正在连接…", "Connecting…", language: lang)
        case let .connected(count): L10n.text("已连接 · \(count) 个工具", "Connected · \(count) tools", language: lang)
        case let .failed(msg): L10n.text("失败：\(msg)", "Failed: \(msg)", language: lang)
        }
    }
}
