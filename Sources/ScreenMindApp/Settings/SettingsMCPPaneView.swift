import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI
import UniformTypeIdentifiers

/// Full MCP Server management tab in Settings (`FR-04.1`):
/// STDIO & Streamable HTTP CRUD, live connect/tool count probe, `mcp.json` import with Keychain secret stripping,
/// and global write-tool confirmation toggle.
struct SettingsMCPPaneView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var servers: [MCPServerConfig] = []
    @State private var states: [String: MCPServerConnectionState] = [:]
    @State private var statusBanner: String?
    @State private var isErrorBanner: Bool = false

    // Add Server Sheet State
    @State private var showAddSheet = false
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
                        resetDraft()
                        showAddSheet = true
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

            // Security policy card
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

            // Configured servers list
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
        .sheet(isPresented: $showAddSheet) {
            addServerSheet
        }
    }

    private func serverRow(_ server: MCPServerConfig) -> some View {
        let state = states[server.name] ?? .disconnected
        return HStack(spacing: 10) {
            Circle()
                .fill(stateColor(state))
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(server.name)
                        .font(.system(size: 12.8, weight: .semibold))
                    Text(server.transport == .stdio ? "STDIO" : "HTTP")
                        .font(.system(size: 9.8, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color(hex: palette.bgCanvasHex))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    if !server.secretEnvKeys.isEmpty || !server.secretHeaderKeys.isEmpty {
                        Label("Keychain", systemImage: "lock.fill")
                            .font(.system(size: 9.8))
                            .foregroundStyle(Color(hex: palette.statusSuccessHex))
                    }
                }
                Text(serverCommandSummary(server))
                    .font(.system(size: 10.8, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(stateDescription(state))
                    .font(.system(size: 10.5))
                    .foregroundStyle(stateColor(state))
            }

            Spacer()

            Button(isConnected(state) ? "断开" : "连接测试") {
                Task {
                    if isConnected(state) {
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
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                Task {
                    try? await coordinator.aiService.mcpManager.removeServer(named: server.name)
                    settingsStore.settings.enabledMCPServerNames.removeAll { $0 == server.name }
                    await reloadServers()
                }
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

    private var addServerSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("添加 MCP 工具服务器")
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
                TextField("命令参数（空格分隔，如 -y @modelcontextprotocol/server-filesystem /path）", text: $draftArgs)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                TextField("可选敏感环境变量名（如 GITHUB_TOKEN，值将存入 Keychain）", text: $draftSecretKeyName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                SecureField("可选敏感环境变量值（绝不写入明文 JSON）", text: $draftSecretValue)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
            } else {
                TextField("服务 Endpoint URL（如 https://mcp.example.com/mcp）", text: $draftCommandOrURL)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                TextField("可选鉴权 Header 名（默认 Authorization）", text: $draftSecretKeyName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                SecureField("可选鉴权 Token / Header 值（存入 Keychain）", text: $draftSecretValue)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
            }

            HStack {
                Spacer()
                Button("取消") { showAddSheet = false }
                    .buttonStyle(.bordered)
                Button("保存服务器") {
                    saveNewServer()
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: palette.accentPrimaryHex))
                .disabled(draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draftCommandOrURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 440)
    }

    private func reloadServers() async {
        servers = (try? await coordinator.aiService.mcpManager.loadConfigs()) ?? []
        states = await coordinator.aiService.mcpManager.allConnectionStates()
    }

    private func resetDraft() {
        draftName = ""
        draftTransport = .stdio
        draftCommandOrURL = ""
        draftArgs = ""
        draftSecretKeyName = ""
        draftSecretValue = ""
    }

    private func saveNewServer() {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cmdOrURL = draftCommandOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedArgs = draftArgs
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        var secretEnvKeys: [String] = []
        var secretHeaderKeys: [String] = []
        let secretVal = draftSecretValue.trimmingCharacters(in: .whitespacesAndNewlines)

        if !secretVal.isEmpty {
            if draftTransport == .stdio {
                let keyName = draftSecretKeyName.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedKey = keyName.isEmpty ? "API_KEY" : keyName
                try? coordinator.keychainStore.save(secretVal, for: .mcpEnvSecret(serverName: name, keyName: resolvedKey))
                secretEnvKeys.append(resolvedKey)
            } else {
                let headerName = draftSecretKeyName.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedHeader = headerName.isEmpty ? "Authorization" : headerName
                let formatted = (resolvedHeader.lowercased() == "authorization" && !secretVal.lowercased().hasPrefix("bearer "))
                    ? "Bearer \(secretVal)"
                    : secretVal
                try? coordinator.keychainStore.save(formatted, for: .mcpEnvSecret(serverName: name, keyName: resolvedHeader))
                secretHeaderKeys.append(resolvedHeader)
            }
        }

        let config = MCPServerConfig(
            name: name,
            transport: draftTransport,
            commandOrURL: cmdOrURL,
            args: draftTransport == .stdio ? parsedArgs : [],
            secretEnvKeys: secretEnvKeys,
            secretHeaderKeys: secretHeaderKeys,
            isEnabled: true,
            requiresWriteConfirmation: true
        )

        showAddSheet = false
        Task {
            do {
                try await coordinator.aiService.mcpManager.upsertServer(config)
                await reloadServers()
                isErrorBanner = false
                statusBanner = "已保存 MCP 服务器「\(name)」。"
            } catch {
                isErrorBanner = true
                statusBanner = error.localizedDescription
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
                isErrorBanner = true
                statusBanner = "导入失败：\(error.localizedDescription)"
            }
        }
    }

    private func serverCommandSummary(_ server: MCPServerConfig) -> String {
        if server.transport == .stdio {
            return ([server.commandOrURL] + server.args).joined(separator: " ")
        }
        return server.commandOrURL
    }

    private func isConnected(_ state: MCPServerConnectionState) -> Bool {
        if case .connected = state { return true }
        return false
    }

    private func stateColor(_ state: MCPServerConnectionState) -> Color {
        switch state {
        case .disconnected: Color(hex: palette.textSecondaryHex).opacity(0.6)
        case .connecting: .orange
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
