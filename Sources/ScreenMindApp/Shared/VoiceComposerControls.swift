import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI

/// Minimal native macOS small-radius (`6pt`) voice toggle button sitting directly beside the single primary button.
/// - Idle: understated ghost mic icon
/// - Listening: solid theme accent with 3 live reactive audio bars; click once to stop & keep text
/// - Transcribing: subtle accent with mini spinner; click to cancel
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
                if isListening {
                    InlineWaveformBars(level: session.audioLevel, color: palette.accentForegroundColor)
                } else if isBusyNonListening {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.62)
                        .colorScheme(palette.accentControlColorScheme)
                } else {
                    Image(systemName: "mic")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(
                            isHovered
                                ? palette.textPrimaryColor
                                : palette.textSecondaryColor
                        )
                }
            }
            .frame(width: buttonSize, height: buttonSize)
            .background(buttonBackground)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .animation(.easeOut(duration: 0.14), value: isListening)
            .animation(.easeOut(duration: 0.12), value: isHovered)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .keyboardShortcut("m", modifiers: [.command, .shift])
        .onHover { isHovered = $0 }
        .darkTooltip(tooltipText, edge: .top)
    }

    private var buttonBackground: Color {
        if isListening {
            return palette.accentPrimaryColor
        }
        if isBusyNonListening {
            return palette.accentPrimaryColor.opacity(0.85)
        }
        if isHovered {
            return palette.cardHoverColor
        }
        return Color.clear
    }

    private var tooltipText: String {
        switch session.state {
        case .listening:
            L10n.text("正在聆听… 点击立即暂停（⇧⌘M）", "Listening… Click to Stop (⇧⌘M)", language: language)
        case .transcribing:
            L10n.text("正在转写语音，点击可取消", "Transcribing… Click to Cancel", language: language)
        case .requestingPermission:
            L10n.text("正在请求麦克风 / 语音识别权限…", "Requesting permission…", language: language)
        case .idle, .error:
            L10n.text("语音输入指令（⇧⌘M）", "Voice Input (⇧⌘M)", language: language)
        }
    }
}

/// Strict single primary button paired with `VoiceMicButton` (ALWAYS 2 buttons total on bottom-right):
/// - `hasInput == true` → Send / Enqueue (`↑`)
/// - `hasInput == false && isStreaming == true` → Pause / Stop active turn (`■`)
/// - `hasInput == false && isStreaming == false` → Muted Send (`↑`, disabled)
struct ComposerPrimaryActionButton: View {
    let hasInput: Bool
    let isStreaming: Bool
    let palette: ThemePalette
    let language: AppLanguage
    let buttonSize: CGFloat
    let onSendOrQueue: () -> Void
    let onStop: () -> Void

    var body: some View {
        let isStopMode = !hasInput && isStreaming
        let isDisabled = !hasInput && !isStreaming

        Button {
            if hasInput {
                onSendOrQueue()
            } else if isStreaming {
                onStop()
            }
        } label: {
            Group {
                if isStopMode {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 10, weight: .bold))
                } else {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12.2, weight: .bold))
                }
            }
            .foregroundStyle(isDisabled ? palette.textSecondaryColor.opacity(0.65) : palette.accentForegroundColor)
            .frame(width: buttonSize, height: buttonSize)
            .background(
                isDisabled
                    ? palette.controlFillColor
                    : palette.accentPrimaryColor
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .darkTooltip(tooltipText, edge: .top)
    }

    private var tooltipText: String {
        if hasInput {
            return isStreaming
                ? L10n.text("加入排队 (↵)", "Add to Queue (↵)", language: language)
                : L10n.text("发送 (↵，⌘/⇧+↵ 换行)", "Send (↵, ⌘/⇧+↵ for newline)", language: language)
        }
        if isStreaming {
            return L10n.text("暂停当前任务", "Pause Current Task", language: language)
        }
        return L10n.text("发送 (↵)", "Send (↵)", language: language)
    }
}

/// Error-only compact strip shown only if permission is denied or transcription fails.
/// Stays completely invisible (`EmptyView`) during normal idle, listening, and transcribing states.
struct VoiceErrorNoticeView: View {
    @ObservedObject var session: VoiceInputSession
    let palette: ThemePalette
    let language: AppLanguage
    let onOpenSettings: (SettingsTab) -> Void

    var body: some View {
        if case let .error(message) = session.state {
            HStack(spacing: 7) {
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
                        .foregroundStyle(palette.textSecondaryColor)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(hex: palette.statusDangerHex).opacity(0.07))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color(hex: palette.statusDangerHex).opacity(0.24), lineWidth: 1)
            )
            .padding(.horizontal, 10)
            .padding(.top, 7)
        }
    }
}

/// Compact 3-bar reactive waveform animated inside the active theme-accented voice button.
private struct InlineWaveformBars: View {
    let level: Float
    let color: Color

    private let weights: [CGFloat] = [0.68, 1.0, 0.72]

    var body: some View {
        HStack(spacing: 2.2) {
            ForEach(weights.indices, id: \.self) { idx in
                let clamped = CGFloat(min(1.0, max(0.14, level)))
                let height = max(4.2, 4.2 + clamped * 9.0 * weights[idx])
                Capsule()
                    .fill(color)
                    .frame(width: 2.2, height: height)
                    .animation(.easeOut(duration: 0.085), value: height)
            }
        }
        .frame(height: 14)
    }
}
