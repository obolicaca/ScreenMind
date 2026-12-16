import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI

/// Compact microphone toggle button designed to sit cleanly beside the AI composer send button.
/// Supports click-to-toggle dictation and the in-window `⇧⌘M` keyboard shortcut.
struct VoiceMicButton: View {
    @ObservedObject var session: VoiceInputSession
    let palette: ThemePalette
    let language: AppLanguage
    let buttonSize: CGFloat
    let isDisabled: Bool
    let onToggle: () -> Void

    @State private var isHovered: Bool = false

    private var isListening: Bool {
        session.state.isListening
    }

    private var isBusyNonListening: Bool {
        session.state == .requestingPermission || session.state == .transcribing
    }

    var body: some View {
        Button(action: onToggle) {
            ZStack {
                if isBusyNonListening {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.66)
                } else {
                    Image(systemName: isListening ? "waveform" : "mic")
                        .font(.system(size: isListening ? 12.2 : 12.6, weight: isListening ? .semibold : .medium))
                        .foregroundStyle(iconForegroundColor)
                        .symbolEffect(.variableColor.iterative, isActive: isListening)
                }
            }
            .frame(width: buttonSize, height: buttonSize)
            .background(buttonBackground)
            .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .stroke(borderStrokeColor, lineWidth: isListening ? 1.2 : 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .keyboardShortcut("m", modifiers: [.command, .shift])
        .onHover { isHovered = $0 }
        .darkTooltip(tooltipText, edge: .top)
    }

    private var iconForegroundColor: Color {
        if isListening {
            return Color(hex: palette.statusDangerHex)
        }
        if isHovered {
            return Color(hex: palette.accentPrimaryHex)
        }
        return Color(hex: palette.textSecondaryHex)
    }

    private var buttonBackground: Color {
        if isListening {
            return Color(hex: palette.statusDangerHex).opacity(0.12)
        }
        if isHovered {
            return Color(hex: palette.accentSoftHex).opacity(0.75)
        }
        return Color(hex: palette.bgCanvasHex)
    }

    private var borderStrokeColor: Color {
        if isListening {
            return Color(hex: palette.statusDangerHex).opacity(0.42)
        }
        if isHovered {
            return Color(hex: palette.accentPrimaryHex).opacity(0.28)
        }
        return Color.black.opacity(0.07)
    }

    private var tooltipText: String {
        switch session.state {
        case .listening:
            L10n.text("点击结束语音并填入（⇧⌘M）", "Stop Voice Input & Insert (⇧⌘M)", language: language)
        case .transcribing:
            L10n.text("正在转写语音，点击可取消", "Transcribing voice… click to cancel", language: language)
        case .requestingPermission:
            L10n.text("正在请求系统权限…", "Requesting permission…", language: language)
        case .idle, .error:
            L10n.text("语音输入指令（⇧⌘M）", "Voice Input (⇧⌘M)", language: language)
        }
    }
}

/// Live recording waveform / transcribing / error strip rendered right above the composer text input.
struct VoiceRecordingBannerView: View {
    @ObservedObject var session: VoiceInputSession
    let palette: ThemePalette
    let language: AppLanguage
    let onOpenSettings: (SettingsTab) -> Void

    var body: some View {
        switch session.state {
        case .idle:
            EmptyView()

        case .requestingPermission:
            bannerShell(tint: Color(hex: palette.bgPaneAltHex), border: Color.black.opacity(0.08)) {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.72)
                Text(L10n.text("正在请求麦克风 / 语音识别权限…", "Requesting microphone / speech permission…", language: language))
                    .font(.system(size: 11.2))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                Spacer()
                cancelIconButton
            }

        case .listening:
            bannerShell(
                tint: Color(hex: palette.statusDangerHex).opacity(0.06),
                border: Color(hex: palette.statusDangerHex).opacity(0.24)
            ) {
                Circle()
                    .fill(Color(hex: palette.statusDangerHex))
                    .frame(width: 6.5, height: 6.5)

                VoiceWaveformBars(level: session.audioLevel, color: Color(hex: palette.statusDangerHex))

                Text(formattedDuration(session.elapsedSeconds))
                    .font(.system(size: 10.8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))

                Button {
                    session.cancel()
                    onOpenSettings(.voice)
                } label: {
                    Text(session.activeEngine.localizedBadge(for: language))
                        .font(.system(size: 9.8, weight: .medium))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(hex: palette.bgWindowHex).opacity(0.9))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.black.opacity(0.08), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .darkTooltip(L10n.text("打开语音输入设置", "Open Voice Input Settings", language: language), edge: .top)

                Spacer(minLength: 4)

                cancelIconButton

                Button {
                    session.stopAndFinalize()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                        Text(L10n.text("完成", "Done", language: language))
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Color(hex: palette.accentPrimaryHex))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .darkTooltip(L10n.text("结束录音并确认文字（⇧⌘M）", "Finish Dictation (⇧⌘M)", language: language), edge: .top)
            }

        case .transcribing:
            bannerShell(
                tint: Color(hex: palette.accentSoftHex).opacity(0.55),
                border: Color(hex: palette.accentPrimaryHex).opacity(0.24)
            ) {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.72)
                Text(L10n.text("正在通过 Whisper 转写语音…", "Transcribing audio with Whisper…", language: language))
                    .font(.system(size: 11.2, weight: .medium))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                Spacer()
                cancelIconButton
            }

        case let .error(message):
            bannerShell(
                tint: Color(hex: palette.statusDangerHex).opacity(0.07),
                border: Color(hex: palette.statusDangerHex).opacity(0.24)
            ) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: palette.statusDangerHex))
                Text(message)
                    .font(.system(size: 10.8))
                    .foregroundStyle(Color(hex: palette.statusDangerHex))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button(L10n.text("前往设置", "Settings", language: language)) {
                    let targetTab: SettingsTab = session.errorPermissionKind != nil ? .permissions : .voice
                    session.clearError()
                    onOpenSettings(targetTab)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.6, weight: .semibold))
                .foregroundStyle(Color(hex: palette.accentPrimaryHex))

                Button {
                    session.clearError()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var cancelIconButton: some View {
        Button {
            session.cancel()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                .frame(width: 20, height: 20)
                .background(Color.black.opacity(0.05))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .darkTooltip(L10n.text("取消录音（Esc）", "Cancel Dictation (Esc)", language: language), edge: .top)
    }

    private func bannerShell<Content: View>(
        tint: Color,
        border: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 7) {
            content()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(tint)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(border, lineWidth: 1)
        )
        .padding(.horizontal, 9)
        .padding(.top, 7)
    }

    private func formattedDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

private struct VoiceWaveformBars: View {
    let level: Float
    let color: Color

    private let weights: [CGFloat] = [0.42, 0.72, 1.0, 0.84, 0.96, 0.65, 0.45]

    var body: some View {
        HStack(spacing: 2.2) {
            ForEach(weights.indices, id: \.self) { idx in
                let activeLevel = CGFloat(min(1.0, max(0.08, level)))
                let barHeight = max(3.5, 3.5 + activeLevel * 12.5 * weights[idx])
                Capsule()
                    .fill(color.opacity(0.75 + Double(activeLevel) * 0.25))
                    .frame(width: 2.4, height: barHeight)
                    .animation(.easeOut(duration: 0.09), value: barHeight)
            }
        }
        .frame(height: 16)
    }
}
