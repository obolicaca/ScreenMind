import AppKit
import AVKit
import RecorderEngine
import ScreenMindCore
import SwiftUI

/// Native zero-chrome `AVPlayerView` wrapper used inside both the left studio preview and the fullscreen cinema modal.
struct NativeVideoPlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .none
        view.videoGravity = .resizeAspect
        view.showsFrameSteppingButtons = false
        view.showsFullScreenToggleButton = false
        view.showsSharingServiceButton = false
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
}

/// Left 50% pane of the Recording Studio (`FR-03.2`):
/// Live beautified video player + playback control strip + multi-segment stitching timeline.
struct RecordingPlayerPaneView: View {
    @ObservedObject var viewModel: RecordingStudioViewModel
    let palette: ThemePalette
    let lang: AppLanguage

    var body: some View {
        VStack(spacing: 10) {
            // 1. Live Beautified Video Preview Stage
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(hex: palette.bgWindowHex))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Color.black.opacity(0.08), lineWidth: 1)
                    )

                beautifiedVideoStage
                    .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // 2. Playback Control Bar
            playbackControlStrip

            // 3. Multi-Segment Non-Destructive Stitching Timeline
            RecordingTimelineView(viewModel: viewModel, palette: palette, lang: lang)
        }
        .padding(12)
        .background(Color(hex: palette.bgCanvasHex))
    }

    private var beautifiedVideoStage: some View {
        let opts = viewModel.beautifyOptions
        let showBeautify = viewModel.showBeautifyPreview && opts.isEnabled
        let (startHex, endHex) = opts.backdrop.gradientHexPair
        let previewPadding = showBeautify ? min(32, max(6, opts.effectivePadding * 0.65)) : 0
        let aspectRatio: CGFloat = {
            if let size = viewModel.clip?.pixelSize, size.height > 0 {
                return max(0.3, min(3.5, size.width / size.height))
            }
            return 16.0 / 9.0
        }()

        return NativeVideoPlayerView(player: viewModel.player)
            .aspectRatio(aspectRatio, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: showBeautify ? 8 : 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: showBeautify ? 8 : 4, style: .continuous)
                    .stroke(Color.black.opacity(showBeautify ? 0.12 : 0.08), lineWidth: 1)
            )
            .padding(previewPadding)
            .background(
                Group {
                    if showBeautify {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(hexString: startHex), Color(hexString: endHex)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                }
            )
            .contentShape(Rectangle())
            .onTapGesture {
                viewModel.togglePlayPause()
            }
    }

    private var playbackControlStrip: some View {
        HStack(spacing: 8) {
            // Play / Pause
            Button {
                viewModel.togglePlayPause()
            } label: {
                Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Color(hex: palette.accentPrimaryHex))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(
                viewModel.isPlaying
                    ? L10n.text("暂停回放 (Space)", "Pause (Space)", language: lang)
                    : L10n.text("播放拼接回放 (Space)", "Play Stitched Preview (Space)", language: lang),
                edge: .top,
                alignment: .center
            )

            // Stitched current / total timecode
            HStack(spacing: 4) {
                Text(RecordingStudioViewModel.formatTimecode(viewModel.stitchedCurrentSeconds))
                    .font(.system(size: 11.8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                Text("/")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                Text(RecordingStudioViewModel.formatTimecode(viewModel.timeline.stitchedDuration))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
            }

            Spacer()

            // Speed cycle pill (0.5x / 1x / 1.5x / 2x)
            Button {
                viewModel.cyclePlaybackRate()
            } label: {
                Text(Self.formatRate(viewModel.playbackRate))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    .padding(.horizontal, 7)
                    .frame(height: 26)
                    .background(Color(hex: palette.bgCanvasHex))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(L10n.text("切换回放倍速 (0.5x / 1x / 1.5x / 2x)", "Cycle Playback Speed", language: lang), edge: .top)

            // Beautify preview toggle
            Button {
                viewModel.showBeautifyPreview.toggle()
            } label: {
                Image(systemName: viewModel.showBeautifyPreview ? "sparkles.rectangle.stack.fill" : "sparkles.rectangle.stack")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(
                        viewModel.showBeautifyPreview
                            ? Color(hex: palette.accentPrimaryHex)
                            : Color(hex: palette.textSecondaryHex)
                    )
                    .frame(width: 26, height: 26)
                    .background(viewModel.showBeautifyPreview ? Color(hex: palette.accentSoftHex) : Color(hex: palette.bgCanvasHex))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(L10n.text("切换画框美化实时预览", "Toggle Beautify Preview", language: lang), edge: .top)

            // Loop toggle
            Button {
                viewModel.isLoopEnabled.toggle()
            } label: {
                Image(systemName: "repeat")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(
                        viewModel.isLoopEnabled
                            ? Color(hex: palette.accentPrimaryHex)
                            : Color(hex: palette.textSecondaryHex)
                    )
                    .frame(width: 26, height: 26)
                    .background(viewModel.isLoopEnabled ? Color(hex: palette.accentSoftHex) : Color(hex: palette.bgCanvasHex))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(L10n.text("循环播放拼接片段", "Loop Playback", language: lang), edge: .top)

            // Mute toggle
            Button {
                viewModel.toggleMute()
            } label: {
                Image(systemName: viewModel.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(
                        viewModel.isMuted
                            ? Color(hex: palette.textSecondaryHex)
                            : Color(hex: palette.textPrimaryHex)
                    )
                    .frame(width: 26, height: 26)
                    .background(Color(hex: palette.bgCanvasHex))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(
                viewModel.isMuted
                    ? L10n.text("取消静音", "Unmute", language: lang)
                    : L10n.text("静音预览", "Mute Preview", language: lang),
                edge: .top
            )

            // Fullscreen Cinema Preview (`F`)
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    viewModel.isShowingFullscreenCinema = true
                }
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    .frame(width: 26, height: 26)
                    .background(Color(hex: palette.bgCanvasHex))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(L10n.text("全屏沉浸影院回放 (F)", "Fullscreen Cinema Playback (F)", language: lang), edge: .top, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    static func formatRate(_ rate: Float) -> String {
        if rate == floor(rate) {
            return "\(Int(rate))x"
        }
        return String(format: "%.1fx", rate)
    }
}

// MARK: - Immersive Dark Fullscreen Cinema Modal (`F` / `Esc`)

struct RecordingFullscreenCinemaOverlay: View {
    @ObservedObject var viewModel: RecordingStudioViewModel
    let palette: ThemePalette
    let lang: AppLanguage

    var body: some View {
        ZStack {
            Color(hex: 0x0B0B0E).opacity(0.96)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                // Top cinema header
                HStack {
                    HStack(spacing: 8) {
                        Text(L10n.text("影院全屏预览", "Cinema Preview", language: lang))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(viewModel.timeline.stitchOrderSummary(
                            prefix: L10n.text("拼接：", "Stitch: ", language: lang)
                        ))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.68))
                    }

                    Spacer()

                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            viewModel.isShowingFullscreenCinema = false
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .semibold))
                            Text(L10n.text("退出全屏 (Esc / F)", "Exit (Esc / F)", language: lang))
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Color.white.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)

                // Large high-res beautified player matching FrameBeautifier proportions
                let opts = viewModel.beautifyOptions
                let showBeautify = viewModel.showBeautifyPreview && opts.isEnabled
                let (startHex, endHex) = opts.backdrop.gradientHexPair
                let aspectRatio: CGFloat = {
                    if let size = viewModel.clip?.pixelSize, size.height > 0 {
                        return max(0.3, min(3.5, size.width / size.height))
                    }
                    return 16.0 / 9.0
                }()

                NativeVideoPlayerView(player: viewModel.player)
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: showBeautify ? 10 : 6, style: .continuous))
                    .padding(showBeautify ? min(36, opts.effectivePadding) : 0)
                    .background(
                        Group {
                            if showBeautify {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color(hexString: startHex), Color(hexString: endHex)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                            }
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 24)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewModel.togglePlayPause()
                    }

                // Bottom cinema scrubber & controls
                HStack(spacing: 12) {
                    Button {
                        viewModel.togglePlayPause()
                    } label: {
                        Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(Color.white.opacity(0.16))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .darkTooltip(
                        viewModel.isPlaying
                            ? L10n.text("暂停回放 (Space)", "Pause (Space)", language: lang)
                            : L10n.text("播放回放 (Space)", "Play (Space)", language: lang),
                        edge: .top
                    )

                    Text(RecordingStudioViewModel.formatTimecode(viewModel.stitchedCurrentSeconds))
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white)

                    Slider(
                        value: Binding(
                            get: { viewModel.stitchedCurrentSeconds },
                            set: { viewModel.seek(toStitchedSeconds: $0) }
                        ),
                        in: 0 ... max(0.05, viewModel.timeline.stitchedDuration)
                    )
                    .tint(Color(hex: palette.accentPrimaryHex))

                    Text(RecordingStudioViewModel.formatTimecode(viewModel.timeline.stitchedDuration))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.70))

                    Button {
                        viewModel.cyclePlaybackRate()
                    } label: {
                        Text(RecordingPlayerPaneView.formatRate(viewModel.playbackRate))
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .frame(height: 28)
                            .background(Color.white.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 18)
            }
        }
    }
}

extension Color {
    init(hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        self.init(hex: UInt32(value & 0xFFFFFF))
    }
}
