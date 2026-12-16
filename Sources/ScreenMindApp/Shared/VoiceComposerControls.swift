import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI

/// Minimal circular voice dictation toggle button sitting directly beside the AI send button.
/// - Idle: subtle circular mic icon
/// - Listening: solid coral-red circle with live reactive white audio bars; click once to stop & keep text
/// - Transcribing: subtle accent circle with mini spinner; click to cancel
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
                    InlineWhiteWaveformBars(level: session.audioLevel)
                } else if isBusyNonListening {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.62)
                        .colorScheme(.dark)
                } else {
                    Image(systemName: "mic")
                        .font(.system(size: 12.6, weight: .medium))
                        .foregroundStyle(
                            isHovered
                                ? Color(hex: palette.accentPrimaryHex)
                                : Color(hex: palette.textSecondaryHex)
                        )
                }
            }
            .frame(width: buttonSize, height: buttonSize)
            .background(buttonBackground)
            .clipShape(Circle())
            .overlay(
                Circle()
                    .stroke(borderStrokeColor, lineWidth: 1)
            )
            .scaleEffect(isListening && isHovered ? 0.96 : 1.0)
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
            return Color(hex: palette.statusDangerHex)
        }
        if isBusyNonListening {
            return Color(hex: palette.accentPrimaryHex).opacity(0.85)
        }
        if isHovered {
            return Color(hex: palette.accentSoftHex).opacity(0.85)
        }
        return Color(hex: palette.bgCanvasHex)
    }

    private var borderStrokeColor: Color {
        if isListening || isBusyNonListening {
            return Color.clear
        }
        if isHovered {
            return Color(hex: palette.accentPrimaryHex).opacity(0.30)
        }
        return Color.black.opacity(0.08)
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
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(hex: palette.statusDangerHex).opacity(0.07))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color(hex: palette.statusDangerHex).opacity(0.24), lineWidth: 1)
            )
            .padding(.horizontal, 9)
            .padding(.top, 7)
        }
    }
}

/// Compact 3-bar white waveform animated inside the active red voice circle button.
private struct InlineWhiteWaveformBars: View {
    let level: Float

    private let weights: [CGFloat] = [0.68, 1.0, 0.72]

    var body: some View {
        HStack(spacing: 2.2) {
            ForEach(weights.indices, id: \.self) { idx in
                let clamped = CGFloat(min(1.0, max(0.14, level)))
                let height = max(4.2, 4.2 + clamped * 9.0 * weights[idx])
                Capsule()
                    .fill(Color.white)
                    .frame(width: 2.2, height: height)
                    .animation(.easeOut(duration: 0.085), value: height)
            }
        }
        .frame(height: 14)
    }
}
