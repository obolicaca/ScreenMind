import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI
import UniformTypeIdentifiers

/// Full MCP Server management tab in Settings (`FR-04.1`):
/// STDIO & Streamable HTTP add/edit/toggle/delete, live connect/tool count probe,
/// `mcp.json` import with Keychain secret stripping, and global write-tool confirmation toggle.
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

    private var palette: ThemePalette {
        settingsStore.settings.theme.palette
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("MCP 工具扩展")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Text("零依赖原生 JSON-RPC 2.0 客户端，支持 STDIO 与 Streamable HTTP / SSE，Token 自动托管 macOS Keychain。")
                        .font(.system(size: 11.8))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                HStack(spacing: 6) {
                    Button("导入 mcp.json…") {
                        importMCPJSONFile()
                    }
                    .buttonStyle(.bordered)

                    Button("添加服务") {
                        openAddSheet()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: palette.accentPrimaryHex))
                }
            }

            if let banner = statusBanner {
                HStack(spacing: 6) {
                    Image(systemName: isErrorBanner ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(isErrorBanner ? Color(hex: palette.statusDangerHex) : Color(hex: palette.statusSuccessHex))
                    Text(banner)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background((isErrorBanner ? Color(hex: palette.statusDangerHex) : Color(hex: palette.statusSuccessHex)).opacity(0.09))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("执行写入 / 修改类 MCP 工具前弹窗确认")
                            .font(.system(size: 12.8))
                        Text("只读检索自动执行；写文件、发请求、改状态等副作用操作须经用户确认")
                            .font(.system(size: 11.2))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $settingsStore.settings.confirmBeforeWriteMCPTool)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(Color(hex: palette.accentPrimaryHex))
                }
                .padding(.vertical, 5)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 8)
            .background(Color(hex: palette.bgWindowHex))
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 1))

            VStack(alignment: .leading, spacing: 8) {
                Text("已配置服务器（\(servers.count)）")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .padding(.leading, 4)

                if servers.isEmpty {
                    VStack(spacing: 6) {
                        Text("尚未配置任何 MCP 服务器")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text("点击右上角「导入 mcp.json…」直接兼容导入 Claude Desktop / Cursor 配置，或手动添加 STDIO / HTTP 服务。")
                            .font(.system(size: 11.2))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    .background(Color(hex: palette.bgWindowHex))
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 1))
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(servers.enumerated()), id: \.element.id) { idx, server in
                            if idx > 0 { Divider() }
                            serverRow(server)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color(hex: palette.bgWindowHex))
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 1))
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
            .help(server.isEnabled ? "停用该 MCP 服务" : "启用该 MCP 服务")

            Circle()
                .fill(stateColor(state))
                .frame(width: 7, height: 7)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(server.name)
                        .font(.system(size: 12.6, weight: .semibold))
                        .foregroundStyle(server.isEnabled ? Color(hex: palette.textPrimaryHex) : Color(hex: palette.textSecondaryHex))
                    Text(server.transport == .stdio ? "STDIO" : "HTTP")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color(hex: palette.bgCanvasHex))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    if !server.secretEnvKeys.isEmpty || !server.secretHeaderKeys.isEmpty {
                        Label("Keychain", systemImage: "lock.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color(hex: palette.statusSuccessHex))
                    }
                }
                Text(serverCommandSummary(server))
                    .font(.system(size: 10.6, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(stateDescription(state))
                    .font(.system(size: 10.2))
                    .foregroundStyle(stateColor(state))
            }

            Spacer()

            Button(isConnected(state) ? "断开" : "连接") {
                toggleConnection(for: server, currentlyConnected: isConnected(state))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                openEditSheet(for: server)
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
            }
            .buttonStyle(.plain)
            .help("编辑此 MCP 服务器")

            Button {
                deleteServer(server)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: palette.statusDangerHex))
            }
            .buttonStyle(.plain)
            .help("删除此 MCP 服务器")
        }
        .padding(.vertical, 8)
    }

    private var serverEditorSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(editingServerOriginal == nil ? "添加 MCP 工具服务器" : "编辑 MCP 工具服务器")
                .font(.system(size: 14.5, weight: .semibold))

            Picker("传输协议", selection: $draftTransport) {
                Text("本地子进程 (STDIO)").tag(MCPTransportKind.stdio)
                Text("远程 HTTP / SSE (Streamable HTTP)").tag(MCPTransportKind.streamableHTTP)
            }
            .pickerStyle(.segmented)

            TextField("服务器名称（如 filesystem / github）", text: $draftName)
                .textFieldStyle(.roundedBorder)

            if draftTransport == .stdio {
                TextField("可执行命令（如 npx / python3 / /usr/local/bin/...）", text: $draftCommandOrURL)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                TextField("命令参数（空格分隔）", text: $draftArgs)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                TextField("可选敏感环境变量名（如 GITHUB_TOKEN）", text: $draftSecretKeyName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                SecureField(
                    editingServerOriginal == nil ? "可选敏感环境变量值（存入 Keychain）" : "留空保留现有 Keychain 凭据，输入则覆盖",
                    text: $draftSecretValue
                )
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
            } else {
                TextField("服务 Endpoint URL（如 https://mcp.example.com/mcp）", text: $draftCommandOrURL)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                TextField("可选鉴权 Header 名（默认 Authorization）", text: $draftSecretKeyName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                SecureField(
                    editingServerOriginal == nil ? "可选鉴权 Token / Header 值（存入 Keychain）" : "留空保留现有 Keychain 凭据，输入则覆盖",
                    text: $draftSecretValue
                )
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
            }

            HStack {
                Spacer()
                Button("取消") { showServerSheet = false }
                    .buttonStyle(.bordered)
                Button(editingServerOriginal == nil ? "保存服务器" : "更新服务器") {
                    saveServerFromDraft()
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: palette.accentPrimaryHex))
                .disabled(
                    draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || draftCommandOrURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }
        }
        .padding(18)
        .frame(width: 440)
    }

    // MARK: - Actions

    private func reloadServers() async {
        do {
            servers = try await coordinator.aiService.mcpManager.loadConfigs()
            states = await coordinator.aiService.mcpManager.allConnectionStates()
        } catch {
            AppLogger.ai.error("Failed reloading MCP servers: \(error.localizedDescription, privacy: .public)")
            isErrorBanner = true
            statusBanner = "加载 MCP 配置失败：\(error.localizedDescription)"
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
        showServerSheet = true
    }

    private func toggleServerEnabled(_ server: MCPServerConfig, isEnabled: Bool) {
        var updated = server
        updated.isEnabled = isEnabled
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
                statusBanner = "切换服务器状态失败：\(error.localizedDescription)"
            }
        }
    }

    private func toggleConnection(for server: MCPServerConfig, currentlyConnected: Bool) {
        Task {
            if currentlyConnected {
                await coordinator.aiService.mcpManager.disconnect(serverName: server.name)
            } else {
                do {
                    let tools = try await coordinator.aiService.mcpManager.connect(serverName: server.name)
                    isErrorBanner = false
                    statusBanner = "「\(server.name)」连接成功，发现 \(tools.count) 个工具。"
                } catch {
                    isErrorBanner = true
                    statusBanner = "「\(server.name)」连接失败：\(error.localizedDescription)"
                }
            }
            states = await coordinator.aiService.mcpManager.allConnectionStates()
        }
    }

    private func deleteServer(_ server: MCPServerConfig) {
        Task {
            do {
                try await coordinator.aiService.mcpManager.removeServer(named: server.name)
                settingsStore.settings.enabledMCPServerNames.removeAll { $0 == server.name }
                await reloadServers()
                isErrorBanner = false
                statusBanner = "已删除 MCP 服务器「\(server.name)」。"
            } catch {
                AppLogger.ai.error("Failed deleting MCP server \(server.name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                isErrorBanner = true
                statusBanner = "删除失败：\(error.localizedDescription)"
            }
        }
    }

    private func saveServerFromDraft() {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cmdOrURL = draftCommandOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedArgs = draftArgs.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let original = editingServerOriginal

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
                    try await coordinator.aiService.mcpManager.removeServer(named: original.name)
                }
                try await coordinator.aiService.mcpManager.upsertServer(
                    config,
                    secretEnvValues: secretEnvValues,
                    secretHeaderValues: secretHeaderValues
                )
                await reloadServers()
                isErrorBanner = false
                statusBanner = original == nil ? "已保存 MCP 服务器「\(name)」。" : "已更新 MCP 服务器「\(name)」。"
            } catch {
                AppLogger.ai.error("Failed saving MCP server \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                isErrorBanner = true
                statusBanner = "保存失败（含 Keychain 写入检查）：\(error.localizedDescription)"
            }
        }
    }

    private func importMCPJSONFile() {
        let panel = NSOpenPanel()
        panel.title = "选择标准 mcp.json 配置文件"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        Task {
            do {
                let data = try Data(contentsOf: url)
                let imported = try await coordinator.aiService.mcpManager.importMCPJSON(data: data)
                let secretCount = imported.reduce(0) { $0 + $1.secretEnvKeys.count + $1.secretHeaderKeys.count }
                await reloadServers()
                isErrorBanner = false
                statusBanner = "已导入 \(imported.count) 个 MCP 服务器（\(secretCount) 项敏感凭据已自动剥离并转存至 Keychain）。"
            } catch {
                AppLogger.ai.error("Failed importing mcp.json: \(error.localizedDescription, privacy: .public)")
                isErrorBanner = true
                statusBanner = "导入失败：\(error.localizedDescription)"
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
        case .disconnected: Color(hex: palette.textSecondaryHex).opacity(0.6)
        case .connecting: Color(hex: palette.statusWarningHex)
        case .connected: Color(hex: palette.statusSuccessHex)
        case .failed: Color(hex: palette.statusDangerHex)
        }
    }

    private func stateDescription(_ state: MCPServerConnectionState) -> String {
        switch state {
        case .disconnected: "未连接"
        case .connecting: "正在连接…"
        case let .connected(count): "已连接 · \(count) 个工具"
        case let .failed(msg): "失败：\(msg)"
        }
    }
}
