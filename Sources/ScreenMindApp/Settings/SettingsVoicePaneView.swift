import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI

/// Dedicated Preferences pane for dual-engine AI Voice Input (`Apple Speech` live streaming & `Whisper` HTTP),
/// microphone device selection, live pickup level meter, silence auto-stop, auto-send, and Keychain-backed Whisper keys.
struct SettingsVoicePaneView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @StateObject private var micMonitor = MicrophoneLevelMonitor()
    @State private var inputDevices: [AudioInputDeviceInfo] = []
    @State private var voiceAPIKeyInput: String = ""
    @State private var hasStoredVoiceAPIKey: Bool = false
    @State private var hasLoadedVoiceAPIKey: Bool = false
    @State private var showVoiceAPIKey: Bool = false
    @State private var keychainStatusMessage: String?
    @State private var isKeychainError: Bool = false
    @State private var hostWindowRef = WeakWindowRef()

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var lang: AppLanguage {
        settingsStore.settings.language
    }

    private static let silencePresets: [Double] = [0.0, 1.5, 2.5, 4.0]

    private var normalizedLocaleBinding: Binding<String> {
        Binding(
            get: {
                let raw = settingsStore.settings.voiceInputLocaleID
                return VoiceInputLocaleOption.allOptions.contains(where: { $0.id == raw }) ? raw : "zh-CN"
            },
            set: { settingsStore.settings.voiceInputLocaleID = $0 }
        )
    }

    private var normalizedSilenceBinding: Binding<Double> {
        Binding(
            get: {
                let current = settingsStore.settings.voiceAutoStopSilenceSeconds
                return Self.silencePresets.min(by: { abs($0 - current) < abs($1 - current) }) ?? 2.5
            },
            set: { settingsStore.settings.voiceAutoStopSilenceSeconds = $0 }
        )
    }

    private var microphoneSelectionBinding: Binding<String> {
        Binding(
            get: {
                guard let uid = settingsStore.settings.voicePreferredMicrophoneUID,
                      inputDevices.contains(where: { $0.id == uid }) else {
                    return "__system_default__"
                }
                return uid
            },
            set: { newValue in
                let uid: String? = (newValue == "__system_default__") ? nil : newValue
                settingsStore.settings.voicePreferredMicrophoneUID = uid
                if micMonitor.isMonitoring {
                    Task { await micMonitor.start(preferredDeviceUID: uid) }
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneHeader(
                icon: "waveform.and.mic",
                title: L10n.text("语音输入与转写", "Voice Input & Dictation", language: lang),
                subtitle: L10n.text(
                    "在双栏 AI 问答与 ⌥⌘A 抓窗口悬浮窗中直接语音下达指令（窗口内快捷键 ⇧⌘M）。",
                    "Dictate prompts directly in the Split AI workbench and ⌥⌘A floating AI card (in-window shortcut ⇧⌘M).",
                    language: lang
                ),
                palette: palette
            )

            engineSelectionCard

            recognitionBehaviorCard

            microphoneAndTestCard

            if settingsStore.settings.voiceInputEngine == .openAIWhisper {
                whisperConfigurationCard
            }
        }
        .background(HostWindowCaptureView(ref: hostWindowRef))
        .onAppear {
            refreshInputDevices()
            loadVoiceKeyFromKeychain()
        }
        .onDisappear {
            micMonitor.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            guard let closingWindow = notification.object as? NSWindow,
                  let myWindow = hostWindowRef.window,
                  closingWindow === myWindow else {
                return
            }
            micMonitor.stop()
        }
    }

    // MARK: - 1. Engine Selection

    private var engineSelectionCard: some View {
        HStack(spacing: 10) {
            engineChoiceTile(
                kind: .appleSpeech,
                icon: "waveform",
                title: L10n.text("Apple 原生语音识别", "Apple Native Speech", language: lang),
                badge: L10n.text("推荐 · 实时上屏", "Recommended · Live", language: lang),
                subtitle: L10n.text(
                    "零费用、低延迟边说边出字，优先走端侧离线识别，适合日常中文/英文快速追问。",
                    "Free, low-latency live streaming dictation with on-device priority for fast daily prompts.",
                    language: lang
                )
            )
            engineChoiceTile(
                kind: .openAIWhisper,
                icon: "cloud",
                title: L10n.text("云端 Whisper 接口", "Cloud Whisper API", language: lang),
                badge: "/audio/transcriptions",
                subtitle: L10n.text(
                    "兼容 OpenAI、Groq、LocalProxy 及本地 whisper.cpp 端点，复杂专业术语与中英混说准确度更高。",
                    "Compatible with OpenAI, Groq, LocalProxy & local whisper.cpp endpoints for complex terminology.",
                    language: lang
                )
            )
        }
    }

    private func engineChoiceTile(
        kind: VoiceInputEngineKind,
        icon: String,
        title: String,
        badge: String,
        subtitle: String
    ) -> some View {
        let active = settingsStore.settings.voiceInputEngine == kind
        return Button {
            settingsStore.settings.voiceInputEngine = kind
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(active ? Color(hex: palette.accentPrimaryHex) : palette.textSecondaryColor)
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Spacer(minLength: 0)
                    if active {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                    }
                }
                Text(badge)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(active ? palette.accentPrimaryColor : palette.textSecondaryColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(active ? palette.accentSoftColor : palette.controlFillColor)
                    .clipShape(Capsule())
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondaryColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(1.5)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(palette.cardSurfaceColor)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(
                        active ? palette.accentPrimaryColor : palette.cardBorderColor,
                        lineWidth: active ? 1.6 : 1
                    )
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 2. Recognition & Interaction Behavior

    private var recognitionBehaviorCard: some View {
        SettingsGroupedCard(palette: palette) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text("语音识别语种", "Recognition Language", language: lang))
                        .font(.system(size: 12.8))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Text(L10n.text("影响 Apple 原生识别模型及 Whisper 语言提示", "Sets Apple Speech locale and Whisper language hint", language: lang))
                        .font(.system(size: 11.2))
                        .foregroundStyle(palette.textSecondaryColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Picker("", selection: normalizedLocaleBinding) {
                    ForEach(VoiceInputLocaleOption.allOptions) { option in
                        Text(option.localizedTitle(for: lang)).tag(option.id)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
            }
            .padding(.vertical, 5)

            if settingsStore.settings.voiceInputEngine == .appleSpeech {
                SettingsCardDivider(palette: palette)
                SettingsToggleRow(
                    title: L10n.text("优先使用端侧离线识别", "Prefer On-Device Recognition", language: lang),
                    subtitle: L10n.text("若当前 macOS 已下载离线语言包则完全本地转写，更低延迟且不上传音频", "Uses local Apple Speech pack when installed for faster, private dictation", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.voicePreferOnDevice
                )
            }

            SettingsCardDivider(palette: palette)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text("静音自动停止录音", "Auto-Stop on Silence", language: lang))
                        .font(.system(size: 12.8))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Text(L10n.text("检测到说话后，持续静音超过设定时长自动结束录音并落入文本", "Automatically finishes dictation after continuous silence following speech", language: lang))
                        .font(.system(size: 11.2))
                        .foregroundStyle(palette.textSecondaryColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Picker("", selection: normalizedSilenceBinding) {
                    Text(L10n.text("关闭（手动停止）", "Off (Manual Stop)", language: lang)).tag(0.0)
                    Text(L10n.text("1.5 秒（紧凑）", "1.5s (Fast)", language: lang)).tag(1.5)
                    Text(L10n.text("2.5 秒（推荐）", "2.5s (Recommended)", language: lang)).tag(2.5)
                    Text(L10n.text("4.0 秒（思考留白）", "4.0s (Relaxed)", language: lang)).tag(4.0)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
            }
            .padding(.vertical, 5)

            SettingsCardDivider(palette: palette)

            SettingsToggleRow(
                title: L10n.text("识别结束后自动发送给 AI", "Auto-Send After Dictation", language: lang),
                subtitle: L10n.text("关闭时仅追加填入输入框供核对后按回车发送；开启后说完即自动提问", "When off, appends text for review before pressing Enter; when on, sends immediately", language: lang),
                palette: palette,
                isOn: $settingsStore.settings.voiceAutoSendAfterRecognition
            )
        }
    }

    // MARK: - 3. Microphone Input & Live Level Test

    private var microphoneAndTestCard: some View {
        SettingsGroupedCard(palette: palette) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text("麦克风输入设备", "Microphone Input Device", language: lang))
                        .font(.system(size: 12.8))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Text(L10n.text("可固定使用外接 USB 麦、AirPods 或跟随系统默认输入", "Choose a specific microphone or follow macOS default input", language: lang))
                        .font(.system(size: 11.2))
                        .foregroundStyle(palette.textSecondaryColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Picker("", selection: microphoneSelectionBinding) {
                    Text(L10n.text("跟随系统默认麦克风", "System Default Microphone", language: lang))
                        .tag("__system_default__")
                    ForEach(inputDevices) { device in
                        Text(device.isDefault ? "\(device.name) (\(L10n.text("默认", "Default", language: lang)))" : device.name)
                            .tag(device.id)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(maxWidth: 210, alignment: .trailing)

                ThemedToolbarIconButton(
                    symbol: "arrow.clockwise",
                    palette: palette,
                    size: 24,
                    iconFontSize: 11.5,
                    cornerRadius: 6
                ) {
                    refreshInputDevices()
                }
                .darkTooltip(L10n.text("刷新麦克风设备列表", "Refresh Audio Input Devices", language: lang), edge: .bottom)
            }
            .padding(.vertical, 5)

            SettingsCardDivider(palette: palette)

            HStack(spacing: 12) {
                SettingsSecondaryButton(
                    palette: palette,
                    isDestructive: micMonitor.isMonitoring,
                    action: {
                        micMonitor.toggle(preferredDeviceUID: settingsStore.settings.voicePreferredMicrophoneUID)
                    }
                ) {
                    HStack(spacing: 5) {
                        Image(systemName: micMonitor.isMonitoring ? "stop.circle.fill" : "mic.fill")
                            .font(.system(size: 11.5))
                        Text(
                            micMonitor.isMonitoring
                                ? L10n.text("停止试麦", "Stop Test", language: lang)
                                : L10n.text("测试麦克风", "Test Mic", language: lang)
                        )
                    }
                }

                liveLevelMeterBar

                if !coordinator.permissions.microphone || !coordinator.permissions.speechRecognition {
                    SettingsLinkButton(
                        title: L10n.text("检查权限", "Permissions", language: lang),
                        palette: palette
                    ) {
                        coordinator.selectedSettingsTab = .permissions
                        coordinator.refreshRuntimeStatus()
                    }
                }
            }
            .padding(.vertical, 6)

            if let errorMessage = micMonitor.errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: palette.statusDangerHex))
                    Text(errorMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: palette.statusDangerHex))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, 4)
            }
        }
    }

    private var liveLevelMeterBar: some View {
        let barCount = 18
        return HStack(spacing: 3) {
            ForEach(0..<barCount, id: \.self) { index in
                let threshold = Float(index + 1) / Float(barCount)
                let lit = micMonitor.isMonitoring && micMonitor.level >= (threshold * 0.92)
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(
                        lit
                            ? (index >= 14 ? palette.statusDangerColor : palette.accentPrimaryColor)
                            : (palette.isDarkSurface ? Color.white.opacity(0.14) : Color.black.opacity(0.09))
                    )
                    .frame(height: 10)
                    .animation(.easeOut(duration: 0.08), value: lit)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 4. Cloud Whisper Configuration

    private var whisperConfigurationCard: some View {
        SettingsGroupedCard(palette: palette) {
            SettingsToggleRow(
                title: L10n.text("复用「大模型」页的 Base URL 与钥匙串密钥", "Reuse AI Provider Base URL & Keychain Key", language: lang),
                subtitle: L10n.text(
                    "开启后直接向当前大模型端点发送 /audio/transcriptions（当前：\(resolvedPreviewURL)）",
                    "Reuses your active AI provider endpoint and Keychain API key (\(resolvedPreviewURL))",
                    language: lang
                ),
                palette: palette,
                isOn: $settingsStore.settings.voiceWhisperReuseAIProvider
            )

            if !settingsStore.settings.voiceWhisperReuseAIProvider {
                SettingsCardDivider(palette: palette)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("Whisper Base URL", "Whisper Base URL", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("支持 OpenAI、Groq 或本地 whisper.cpp 服务地址", "OpenAI, Groq, or local whisper.cpp base URL", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textSecondaryColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    TextField("https://api.openai.com/v1", text: $settingsStore.settings.voiceWhisperBaseURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        .frame(width: 224)
                }
                .padding(.vertical, 5)

                SettingsCardDivider(palette: palette)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(L10n.text("独立 Whisper API Key", "Dedicated Whisper API Key", language: lang))
                                .font(.system(size: 12.8))
                                .foregroundStyle(palette.textPrimaryColor)
                            if hasStoredVoiceAPIKey {
                                HStack(spacing: 3) {
                                    Circle()
                                        .fill(palette.statusSuccessColor)
                                        .frame(width: 5, height: 5)
                                    Text(L10n.text("已存", "Saved", language: lang))
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(palette.statusSuccessColor)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(palette.statusSuccessColor.opacity(palette.isDarkSurface ? 0.16 : 0.10))
                                .clipShape(Capsule())
                            }
                        }
                        Text(L10n.text("加密存储于 macOS 钥匙串（本地环回端点可留空）", "Stored exclusively in macOS Keychain (optional for localhost)", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textSecondaryColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 6) {
                        let voicePlaceholder = hasStoredVoiceAPIKey
                            ? L10n.text("已存钥匙串（留空不变）", "Saved (blank to keep)", language: lang)
                            : "sk-..."
                        Group {
                            if showVoiceAPIKey {
                                TextField(voicePlaceholder, text: $voiceAPIKeyInput)
                            } else {
                                SecureField(voicePlaceholder, text: $voiceAPIKeyInput)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(palette.textPrimaryColor)
                        .frame(width: hasStoredVoiceAPIKey ? 124 : 150)

                        SettingsSecondaryButton(palette: palette, action: {
                            toggleRevealVoiceAPIKey()
                        }) {
                            Image(systemName: showVoiceAPIKey ? "eye.slash" : "eye")
                                .font(.system(size: 11.5))
                        }
                        .darkTooltip(
                            showVoiceAPIKey
                                ? L10n.text("隐藏密钥", "Hide API Key", language: lang)
                                : L10n.text("显示密钥", "Show API Key", language: lang),
                            edge: .bottom
                        )

                        if hasStoredVoiceAPIKey {
                            ThemedToolbarIconButton(
                                symbol: "trash",
                                palette: palette,
                                isDestructive: true
                            ) {
                                clearVoiceKeyFromKeychain()
                            }
                            .darkTooltip(L10n.text("清除独立语音密钥", "Clear Stored Voice Key", language: lang), edge: .bottom)
                        }

                        SettingsPrimaryButton(
                            title: L10n.text("保存", "Save", language: lang),
                            palette: palette
                        ) {
                            saveVoiceKeyToKeychain()
                        }
                    }
                }
                .padding(.vertical, 5)

                if let keychainStatusMessage {
                    HStack(spacing: 6) {
                        Image(systemName: isKeychainError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(isKeychainError ? Color(hex: palette.statusDangerHex) : Color(hex: palette.statusSuccessHex))
                        Text(keychainStatusMessage)
                            .font(.system(size: 11))
                            .foregroundStyle(isKeychainError ? Color(hex: palette.statusDangerHex) : Color(hex: palette.statusSuccessHex))
                    }
                    .padding(.bottom, 4)
                }
            }

            SettingsCardDivider(palette: palette)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("语音转写模型 ID", "Transcription Model ID", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("常用：whisper-1 / gpt-4o-mini-transcribe / whisper-large-v3-turbo", "Common: whisper-1, gpt-4o-mini-transcribe, whisper-large-v3-turbo", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textSecondaryColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    TextField("whisper-1", text: $settingsStore.settings.voiceWhisperModelName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        .frame(width: 210)
                }

                HStack(spacing: 6) {
                    ForEach(["whisper-1", "gpt-4o-mini-transcribe", "whisper-large-v3-turbo"], id: \.self) { preset in
                        let selected = settingsStore.settings.voiceWhisperModelName == preset
                        Button {
                            settingsStore.settings.voiceWhisperModelName = preset
                        } label: {
                            Text(preset)
                                .font(.system(size: 10.2, weight: .medium, design: .monospaced))
                                .foregroundStyle(selected ? palette.accentForegroundColor : palette.textSecondaryColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(selected ? palette.accentPrimaryColor : palette.controlFillColor)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.vertical, 5)
        }
    }

    private var resolvedPreviewURL: String {
        let providerID = settingsStore.settings.defaultAIProviderID
        let url = settingsStore.settings.resolvedBaseURL(for: providerID)
        return url.isEmpty ? L10n.text("未配置", "Not configured", language: lang) : url
    }

    // MARK: - Helpers

    private func refreshInputDevices() {
        inputDevices = VoiceAudioDeviceManager.listInputDevices()
    }

    private func loadVoiceKeyFromKeychain() {
        showVoiceAPIKey = false
        if let cached = coordinator.keychainStore.readCachedOnly(for: .voiceAPIKey) {
            voiceAPIKeyInput = cached
            hasStoredVoiceAPIKey = !cached.isEmpty
            hasLoadedVoiceAPIKey = true
        } else {
            voiceAPIKeyInput = ""
            hasStoredVoiceAPIKey = coordinator.keychainStore.hasSecret(for: .voiceAPIKey)
            hasLoadedVoiceAPIKey = false
        }
    }

    private func toggleRevealVoiceAPIKey() {
        if showVoiceAPIKey {
            showVoiceAPIKey = false
            return
        }
        if hasStoredVoiceAPIKey && !hasLoadedVoiceAPIKey && voiceAPIKeyInput.isEmpty {
            do {
                voiceAPIKeyInput = try coordinator.keychainStore.read(for: .voiceAPIKey) ?? ""
                hasLoadedVoiceAPIKey = true
                hasStoredVoiceAPIKey = !voiceAPIKeyInput.isEmpty
            } catch {
                AppLogger.core.error("Failed reading dedicated voice API key: \(error.localizedDescription, privacy: .public)")
                isKeychainError = true
                keychainStatusMessage = L10n.text("未能读取钥匙串密钥：\(error.localizedDescription)", "Could not read Keychain key: \(error.localizedDescription)", language: lang)
                return
            }
        }
        showVoiceAPIKey = true
    }

    private func clearVoiceKeyFromKeychain() {
        do {
            try coordinator.keychainStore.delete(for: .voiceAPIKey)
            voiceAPIKeyInput = ""
            hasStoredVoiceAPIKey = false
            hasLoadedVoiceAPIKey = false
            showVoiceAPIKey = false
            isKeychainError = false
            keychainStatusMessage = L10n.text("已清空独立语音转写密钥。", "Cleared dedicated Whisper API key.", language: lang)
        } catch {
            AppLogger.core.error("Failed clearing voice API key: \(error.localizedDescription, privacy: .public)")
            isKeychainError = true
            keychainStatusMessage = L10n.text("钥匙串清除失败：\(error.localizedDescription)", "Keychain clear failed: \(error.localizedDescription)", language: lang)
        }
    }

    private func saveVoiceKeyToKeychain() {
        let trimmed = voiceAPIKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if trimmed.isEmpty {
                if hasStoredVoiceAPIKey && !hasLoadedVoiceAPIKey {
                    isKeychainError = false
                    keychainStatusMessage = L10n.text("当前独立语音密钥保持不变。", "Existing dedicated voice API key kept unchanged.", language: lang)
                    return
                }
                try coordinator.keychainStore.delete(for: .voiceAPIKey)
                hasStoredVoiceAPIKey = false
                hasLoadedVoiceAPIKey = false
                isKeychainError = false
                keychainStatusMessage = L10n.text("已清空独立语音转写密钥。", "Cleared dedicated Whisper API key.", language: lang)
            } else {
                try coordinator.keychainStore.save(trimmed, for: .voiceAPIKey)
                hasStoredVoiceAPIKey = true
                hasLoadedVoiceAPIKey = true
                isKeychainError = false
                keychainStatusMessage = L10n.text("已加密保存至 macOS 钥匙串。", "Saved securely to macOS Keychain.", language: lang)
            }
        } catch {
            AppLogger.core.error("Failed saving voice API key: \(error.localizedDescription, privacy: .public)")
            isKeychainError = true
            keychainStatusMessage = L10n.text("钥匙串保存失败：\(error.localizedDescription)", "Keychain save failed: \(error.localizedDescription)", language: lang)
        }
    }
}

@MainActor
private final class WeakWindowRef {
    weak var window: NSWindow?
}

private struct HostWindowCaptureView: NSViewRepresentable {
    let ref: WeakWindowRef

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async { [weak view] in
            ref.window = view?.window
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let win = nsView.window, ref.window !== win {
            ref.window = win
        }
    }
}
