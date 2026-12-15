import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI

/// Compact native macOS Preferences window (790pt total: 206pt grouped sidebar + 584pt content).
/// Strictly implements all 10 tabs in the user-approved order per Sub-PRD 01.
struct SettingsWindowView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var apiKeyInput: String = ""
    @State private var showAPIKey: Bool = false
    @State private var searchKeyInput: String = ""
    @State private var keychainStatusMessage: String?

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.settingsStore = coordinator.settingsStore
    }

    private var palette: ThemePalette {
        settingsStore.settings.theme.palette
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            contentArea
        }
        .frame(minWidth: 720, idealWidth: 790, minHeight: 520, idealHeight: 560)
        .background(Color(hex: palette.bgPaneAltHex))
        .onAppear(perform: loadSecretsFromKeychain)
    }

    // MARK: - Left Sidebar (206pt)

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsTab.allCases) { tab in
                if let header = tab.sectionHeader {
                    Text(header)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.75))
                        .padding(.horizontal, 10)
                        .padding(.top, tab == .appearance ? 2 : 10)
                        .padding(.bottom, 2)
                }

                let isSelected = coordinator.selectedSettingsTab == tab
                Button {
                    coordinator.selectedSettingsTab = tab
                    if tab == .permissions {
                        coordinator.refreshRuntimeStatus()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: tab.symbolName)
                            .font(.system(size: 12.5, weight: .medium))
                            .frame(width: 16)
                            .foregroundStyle(isSelected ? Color(hex: palette.accentPrimaryHex) : Color(hex: palette.textSecondaryHex))
                        Text(tab.title)
                            .font(.system(size: 12.8, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? Color(hex: palette.textPrimaryHex) : Color(hex: palette.textSecondaryHex))
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .background(isSelected ? Color(hex: palette.bgWindowHex) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .stroke(isSelected ? Color.black.opacity(0.10) : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .frame(width: 206)
        .background(Color(hex: palette.bgPaneAltHex))
    }

    // MARK: - Right Content Pane (584pt, cards max 536pt)

    private var contentArea: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch coordinator.selectedSettingsTab {
                case .appearance: appearancePane
                case .models: modelsPane
                case .mcp: mcpPane
                case .ocr: ocrPane
                case .search: searchPane
                case .capture: captureAndRecordingPane
                case .clipboard: clipboardPane
                case .hotkeys: hotkeysPane
                case .about: aboutPane
                case .permissions: permissionsPane
                }
            }
            .frame(maxWidth: 536, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(hex: palette.bgPaneAltHex))
    }

    // MARK: - 1. 外观与主题

    private var appearancePane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader(
                icon: "sun.max",
                title: "外观与主题",
                subtitle: "精选两套克制的 macOS 原生亮色主题，切换后界面色彩与应用图标同步联动。"
            )

            HStack(spacing: 12) {
                ForEach(AppTheme.allCases) { theme in
                    let active = settingsStore.settings.theme == theme
                    Button {
                        coordinator.setTheme(theme)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 9) {
                                Image(nsImage: BrandIcons.appIconImage(for: theme, size: 64))
                                    .resizable()
                                    .frame(width: 30, height: 30)
                                    .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(theme.displayName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                                    Text("配套图标：\(theme.iconDisplayName)")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                                }
                                Spacer()
                            }
                            Text(theme.summary)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(13)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: palette.bgWindowHex))
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(
                                    active ? Color(hex: palette.accentPrimaryHex) : Color.black.opacity(0.10),
                                    lineWidth: active ? 1.8 : 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            sectionLabel("窗口与常驻行为")
            groupedCard {
                toggleRow(
                    title: "应用图标跟随主题自动切换",
                    subtitle: "切换外观时同步更换应用图标与菜单栏弹出面板图标",
                    isOn: Binding(
                        get: { settingsStore.settings.syncIconWithTheme },
                        set: {
                            settingsStore.settings.syncIconWithTheme = $0
                            coordinator.applyAppIconForCurrentTheme()
                        }
                    )
                )
                Divider()
                toggleRow(
                    title: "开机自动启动并常驻顶部菜单栏",
                    subtitle: "轻量后台运行（LSUIElement），不占用程序坞空间",
                    isOn: $settingsStore.settings.launchAtLogin
                )
                Divider()
                toggleRow(
                    title: "记住窗口上次尺寸与分栏位置",
                    subtitle: "适用于双栏 OCR / 翻译窗口与超级剪贴板浮窗",
                    isOn: $settingsStore.settings.rememberWindowGeometry
                )
            }
        }
    }

    // MARK: - 2. 大模型

    private var modelsPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader(
                icon: "cpu",
                title: "大模型与安全密钥",
                subtitle: "自由连接云端或本地多模态模型；API Key 仅加密存放于本机 macOS 钥匙串，绝不写入明文文件。"
            )

            sectionLabel("模型接入配置")
            groupedCard {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("默认服务提供商").font(.system(size: 12.8, weight: .semibold))
                        Text("支持官方接口、OpenAI 兼容代理（含本机 LocalProxy）及 Ollama").font(.system(size: 11.2)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: $settingsStore.settings.defaultAIProviderID) {
                        ForEach(AIProviderKind.allCases) { kind in
                            Text(kind.displayName).tag(kind.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                }
                .padding(.vertical, 6)

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("默认对话模型").font(.system(size: 12.8))
                        Text("联调推荐：openai/gpt-4o（推理 + 多模态）").font(.system(size: 11.2)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    TextField("模型名称", text: $settingsStore.settings.defaultAIModelName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 220)
                }
                .padding(.vertical, 6)

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("API Key").font(.system(size: 12.8))
                        Text(keychainStatusMessage ?? "仅加密存储于 macOS 钥匙串（Security.framework）")
                            .font(.system(size: 11.2))
                            .foregroundStyle(Color(hex: palette.statusSuccessHex))
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Group {
                            if showAPIKey {
                                TextField("输入 API Key", text: $apiKeyInput)
                            } else {
                                SecureField("输入 API Key", text: $apiKeyInput)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 186)

                        Button {
                            showAPIKey.toggle()
                        } label: {
                            Image(systemName: showAPIKey ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 6)

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("自定义 Base URL").font(.system(size: 12.8))
                        Text("本机 LocalProxy 联调默认：http://127.0.0.1:8000/v1").font(.system(size: 11.2)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    TextField("https://api.openai.com/v1", text: $settingsStore.settings.customAIBaseURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 220)
                }
                .padding(.vertical, 6)

                Divider()

                HStack {
                    Spacer()
                    Button("测试连通性") {
                        Task {
                            let kind = AIProviderKind(rawValue: settingsStore.settings.defaultAIProviderID) ?? .openAICompatible
                            let msg = (try? await coordinator.aiService.testConnection(
                                provider: kind,
                                baseURL: settingsStore.settings.customAIBaseURL,
                                modelName: settingsStore.settings.defaultAIModelName
                            )) ?? "测试失败"
                            keychainStatusMessage = msg
                        }
                    }
                    .buttonStyle(.bordered)

                    Button("保存至钥匙串") {
                        saveAIKeyToKeychain()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: palette.accentPrimaryHex))
                }
                .padding(.vertical, 6)
            }

            sectionLabel("对话体验")
            groupedCard {
                toggleRow(
                    title: "抓窗口问 AI（⌥⌘A）仅发送当前活动窗口",
                    subtitle: "避免将整块桌面无关内容上传至模型端点",
                    isOn: $settingsStore.settings.activeWindowAIOnlyFrontmost
                )
                Divider()
                toggleRow(
                    title: "开启流式逐字输出（SSE）",
                    subtitle: "实时呈现回答进度，支持随时中断生成",
                    isOn: $settingsStore.settings.enableAIStreaming
                )
            }
        }
    }

    // MARK: - 3. MCP 扩展

    private var mcpPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader(
                icon: "point.3.connected.trianglepath.dotted",
                title: "MCP 工具扩展",
                subtitle: "支持 STDIO 与 Streamable HTTP / SSE 服务器接入，兼容导入 mcp.json，Phase 4 填充完整工具调用链路。"
            )
            groupedCard {
                toggleRow(
                    title: "执行写入 / 修改类 MCP 工具前弹窗确认",
                    subtitle: "只读检索自动执行；写文件、新建笔记等副作用操作须经用户确认",
                    isOn: $settingsStore.settings.confirmBeforeWriteMCPTool
                )
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("MCP 凭据与环境变量安全托管").font(.system(size: 12.8))
                        Text("所有 Token 均通过 KeychainStore 加密读写").font(.system(size: 11.2)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("已启用")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.statusSuccessHex))
                }
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - 4. OCR 与翻译

    private var ocrPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader(
                icon: "text.viewfinder",
                title: "OCR 识字与双栏翻译",
                subtitle: "默认离线调用 Apple Vision 毫秒级识字，复杂排版或公式可随时一键升级 AI 视觉精校。"
            )
            groupedCard {
                toggleRow(
                    title: "识别完成后自动复制到剪贴板",
                    subtitle: "框选即复制，同时记录到超级剪贴板历史",
                    isOn: $settingsStore.settings.autoCopyAfterOCR
                )
                Divider()
                toggleRow(
                    title: "默认智能合并段落断行",
                    subtitle: "修复 PDF 或论文截图产生的多余硬换行",
                    isOn: $settingsStore.settings.mergeOCRLineBreaksByDefault
                )
                Divider()
                HStack {
                    Text("AI 增强视觉模型（VLM）").font(.system(size: 12.8))
                    Spacer()
                    TextField("模型名称", text: $settingsStore.settings.defaultVLMModelName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 220)
                }
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - 5. 搜索与联网

    private var searchPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader(
                icon: "magnifyingglass",
                title: "搜索与联网检索",
                subtitle: "左栏划词一键直达常用搜索引擎，右栏结合实时网页检索输出带来源角标的 AI 回答。"
            )
            groupedCard {
                HStack {
                    Text("AI 联网检索后端").font(.system(size: 12.8))
                    Spacer()
                    Picker("", selection: $settingsStore.settings.defaultAISearchBackend) {
                        Text("Tavily AI Search").tag("Tavily AI Search")
                        Text("Perplexity Sonar").tag("Perplexity Sonar")
                        Text("Brave Search API").tag("Brave Search API")
                        Text("通过已启用的 MCP 搜索").tag("通过已启用的 MCP 搜索")
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }
                .padding(.vertical, 6)
                Divider()
                HStack {
                    Text("搜索 API Key（钥匙串存储）").font(.system(size: 12.8))
                    Spacer()
                    SecureField("可选", text: $searchKeyInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 160)
                    Button("保存") {
                        try? coordinator.keychainStore.save(searchKeyInput, for: .searchAPIKey(backendID: settingsStore.settings.defaultAISearchBackend))
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.vertical, 6)
                Divider()
                toggleRow(
                    title: "回答末尾附上来源引用角标 [1][2]",
                    subtitle: "便于一键溯源查证原始文档与网页",
                    isOn: $settingsStore.settings.includeSearchCitations
                )
            }
        }
    }

    // MARK: - 6. 截图与录制（含全局双模式本地保存路径管理）

    private var captureAndRecordingPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader(
                icon: "record.circle",
                title: "截图、贴图与屏幕录制",
                subtitle: "统一管理标注贴图、录屏编码以及全局双模式本地导出路径。"
            )

            sectionLabel("导出方式与默认保存路径（全局生效）")
            groupedCard {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("所有导出按钮的默认保存方式").font(.system(size: 12.8, weight: .semibold))
                        Text("支持一键存至默认路径，或每次弹出 macOS 原生路径窗口自选").font(.system(size: 11.2)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: $settingsStore.settings.exportSaveMode) {
                        ForEach(ExportSaveMode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 230)
                }
                .padding(.vertical, 6)

                ForEach(ExportCategory.allCases, id: \.self) { category in
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(category.displayName)默认保存路径").font(.system(size: 12.8))
                            Text(settingsStore.settings.displayPath(for: category))
                                .font(.system(size: 11.2, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("更改…") {
                            coordinator.pickCustomDirectory(for: category)
                        }
                        .buttonStyle(.bordered)
                        Button("重置") {
                            coordinator.resetDefaultDirectory(for: category)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.vertical, 6)
                }
            }

            sectionLabel("截图、贴图与录屏默认参数")
            groupedCard {
                toggleRow(
                    title: "点击「✓ 完成」同时贴图到桌面并写入剪贴板",
                    subtitle: "一步完成置顶参照与粘贴分享，并同步后台 OCR",
                    isOn: $settingsStore.settings.completeActionPinAndCopy
                )
                Divider()
                toggleRow(
                    title: "贴图状态按 Space 键原地二次标注",
                    subtitle: "不出现全屏暗色遮罩，直接在桌面贴图上增删标注",
                    isOn: $settingsStore.settings.enablePinSpaceInlineEdit
                )
                Divider()
                toggleRow(
                    title: "录屏时默认采集系统音频",
                    subtitle: "基于 ScreenCaptureKit 原生内录，无需虚拟声卡",
                    isOn: $settingsStore.settings.captureSystemAudioByDefault
                )
            }
        }
    }

    // MARK: - 7. 剪贴板

    private var clipboardPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader(
                icon: "clipboard",
                title: "超级剪贴板与隐私保护",
                subtitle: "本地 SQLite FTS5 全文记忆库，支持检索截图中的文字并自动跳过密码管理器。"
            )
            groupedCard {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("唤出时默认形态").font(.system(size: 12.8))
                        Text("随时可点击顶栏 [◫] 或按 ⌘I 切换等宽双栏").font(.system(size: 11.2)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: $settingsStore.settings.clipboardInitialLayout) {
                        ForEach(ClipboardInitialLayout.allCases, id: \.self) { layout in
                            Text(layout.displayName).tag(layout)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }
                .padding(.vertical, 6)
                Divider()
                toggleRow(
                    title: "左键单击条目即刻复制到剪贴板",
                    subtitle: "实时更新上次复制时间并累加复制次数",
                    isOn: $settingsStore.settings.clipboardSingleClickCopies
                )
                Divider()
                toggleRow(
                    title: "复制图片后后台自动 Vision OCR 索引",
                    subtitle: "搜索栏输入关键词可直接命中历史截图内文字",
                    isOn: $settingsStore.settings.clipboardBackgroundImageOCR
                )
            }
        }
    }

    // MARK: - 8. 快捷键

    private var hotkeysPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader(
                icon: "keyboard",
                title: "全局快捷键",
                subtitle: "基于 Carbon 原生全局热键注册，无需辅助功能权限即可在任意软件下直接唤出。"
            )

            sectionLabel("核心工作流")
            groupedCard {
                let core = HotkeyAction.allCases.filter(\.isCoreWorkflow)
                ForEach(Array(core.enumerated()), id: \.element.id) { idx, action in
                    if idx > 0 { Divider() }
                    HStack {
                        Text(action.displayTitle).font(.system(size: 12.8))
                        Spacer()
                        Text(action.defaultShortcutDescription)
                            .font(.system(size: 12, design: .monospaced))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Color(hex: palette.bgCanvasHex))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .padding(.vertical, 6)
                }
            }

            sectionLabel("高频快捷辅助")
            groupedCard {
                let aux = HotkeyAction.allCases.filter { !$0.isCoreWorkflow }
                ForEach(Array(aux.enumerated()), id: \.element.id) { idx, action in
                    if idx > 0 { Divider() }
                    HStack {
                        Text(action.displayTitle).font(.system(size: 12.8))
                        Spacer()
                        Text(action.defaultShortcutDescription)
                            .font(.system(size: 12, design: .monospaced))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Color(hex: palette.bgCanvasHex))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    // MARK: - 9. 关于

    private var aboutPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 15) {
                Image(nsImage: BrandIcons.appIconImage(for: settingsStore.settings.theme, size: 116))
                    .resizable()
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(AppConstants.appName)
                            .font(.system(size: 16, weight: .bold))
                        Text("v\(AppConstants.version)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color(hex: palette.bgCanvasHex))
                            .clipShape(Capsule())
                    }
                    Text(AppConstants.tagline)
                        .font(.system(size: 12.8, weight: .medium))
                    Text("macOS 14+ 原生菜单栏效率工具 · Swift 6 / SwiftUI / AppKit")
                        .font(.system(size: 11.2))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)
            .background(Color(hex: palette.bgWindowHex))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 1))

            HStack(spacing: 8) {
                featurePill(title: "纯原生低占用", desc: "ScreenCaptureKit + Vision，零 Electron 负担")
                featurePill(title: "钥匙串级安全", desc: "所有 API Key 与 MCP 凭据仅存本机 Keychain")
                featurePill(title: "数据留在本机", desc: "剪贴板 FTS5 与离线 OCR 全程本地完成")
            }
        }
    }

    // MARK: - 10. 系统权限

    private var permissionsPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                paneHeader(
                    icon: "checkmark.shield",
                    title: "macOS 系统权限",
                    subtitle: "严格按需申请权限；未授权辅助功能时，剪贴板自动降级为复制模式。"
                )
                Spacer()
                Button("刷新状态") {
                    coordinator.refreshRuntimeStatus()
                }
                .buttonStyle(.bordered)
            }

            groupedCard {
                permissionRow(
                    title: "屏幕录制（Screen Recording）",
                    subtitle: "用于区域截图、窗口吸附、录屏、内录音频与抓窗口问 AI",
                    granted: coordinator.permissions.screenRecording,
                    kind: .screenRecording
                )
                Divider()
                permissionRow(
                    title: "辅助功能（Accessibility）",
                    subtitle: "用于超级剪贴板回车后直接 ⌘V 粘贴至前一个应用",
                    granted: coordinator.permissions.accessibility,
                    kind: .accessibility
                )
                Divider()
                permissionRow(
                    title: "麦克风（Microphone）",
                    subtitle: "仅在屏幕录制开启人声解说时按需使用",
                    granted: coordinator.permissions.microphone,
                    kind: .microphone
                )
            }
        }
    }

    // MARK: - Reusable Settings Chrome

    private func paneHeader(icon: String, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                .frame(width: 32, height: 32)
                .background(Color(hex: palette.bgWindowHex))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color.black.opacity(0.10), lineWidth: 1))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                Text(subtitle)
                    .font(.system(size: 11.8))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color(hex: palette.textSecondaryHex))
            .padding(.leading, 4)
            .padding(.bottom, -6)
    }

    private func groupedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            content()
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 8)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 1))
    }

    private func toggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.8))
                Text(subtitle).font(.system(size: 11.2)).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Color(hex: palette.accentPrimaryHex))
        }
        .padding(.vertical, 5)
    }

    private func featurePill(title: String, desc: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 12, weight: .semibold))
            Text(desc).font(.system(size: 10.8)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 1))
    }

    private func permissionRow(
        title: String,
        subtitle: String,
        granted: Bool,
        kind: SystemPermissionKind
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.8, weight: .semibold))
                Text(subtitle).font(.system(size: 11.2)).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Text("● 已授权")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.statusSuccessHex))
            } else {
                Button("前往授权") {
                    coordinator.permissionChecker.openSystemSettings(for: kind)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 6)
    }

    private func loadSecretsFromKeychain() {
        let providerID = settingsStore.settings.defaultAIProviderID
        apiKeyInput = (try? coordinator.keychainStore.read(for: .aiProviderAPIKey(providerID: providerID))) ?? ""
        searchKeyInput = (try? coordinator.keychainStore.read(for: .searchAPIKey(backendID: settingsStore.settings.defaultAISearchBackend))) ?? ""
    }

    private func saveAIKeyToKeychain() {
        let providerID = settingsStore.settings.defaultAIProviderID
        do {
            try coordinator.keychainStore.save(apiKeyInput, for: .aiProviderAPIKey(providerID: providerID))
            keychainStatusMessage = "● 已加密保存至 macOS 钥匙串"
        } catch {
            keychainStatusMessage = error.localizedDescription
        }
    }
}
