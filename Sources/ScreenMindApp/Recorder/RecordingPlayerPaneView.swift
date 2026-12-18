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

/// Left 50% pane of the Recording Studio (`FR-03.2`), pixel-aligned to the approved prototype:
/// Live beautified video player + inline speed-segmented control strip + multi-segment stitching timeline.
struct RecordingPlayerPaneView: View {
    @ObservedObject var viewModel: RecordingStudioViewModel
    let palette: ThemePalette
    let lang: AppLanguage

    @State private var isShowingSpeedPopover = false
    @State private var isHoveringScrubber = false
    @State private var isScrubbingProgress = false

    var body: some View {
        VStack(spacing: 10) {
            // 1. Live Beautified Video Preview Stage + Interactive Scrubber Progress Bar
            VStack(spacing: 0) {
                beautifiedVideoStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 14)
                    .padding(.top, 14)
                    .padding(.bottom, 6)

                videoPlaybackScrubberBar
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(palette.cardSurfaceColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(palette.cardBorderColor, lineWidth: 1)
            )

            // 2. Playback Control Strip (matching prototype Image 1)
            playbackControlStrip

            // 3. Multi-Segment Non-Destructive Stitching Timeline
            RecordingTimelineView(viewModel: viewModel, palette: palette, lang: lang)
        }
        .padding(12)
        .background(palette.isGlass ? Color.clear : Color(hex: palette.bgCanvasHex))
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

        let frameBorderColor: Color = {
            if showBeautify {
                return opts.backdrop == .obsidian ? Color.white.opacity(0.20) : Color.black.opacity(0.12)
            }
            return palette.strongBorderColor
        }()

        return NativeVideoPlayerView(player: viewModel.player)
            .aspectRatio(aspectRatio, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: showBeautify ? 8 : 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: showBeautify ? 8 : 5, style: .continuous)
                    .stroke(frameBorderColor, lineWidth: 1)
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

    private var videoPlaybackScrubberBar: some View {
        let duration = max(0.001, viewModel.timeline.stitchedDuration)
        let progress = CGFloat(min(max(0, viewModel.stitchedCurrentSeconds / duration), 1))
        let expanded = isHoveringScrubber || isScrubbingProgress
        let trackHeight: CGFloat = expanded ? 5.5 : 4
        let thumbSize: CGFloat = expanded ? 12 : 10

        return GeometryReader { geo in
            let width = max(1, geo.size.width)
            let filledWidth = max(0, min(width, width * progress))
            let thumbX = min(max(thumbSize / 2, filledWidth), width - thumbSize / 2)

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(palette.isDarkSurface ? Color.white.opacity(0.16) : Color.black.opacity(0.11))
                    .frame(height: trackHeight)

                Capsule(style: .continuous)
                    .fill(palette.accentPrimaryColor)
                    .frame(width: filledWidth, height: trackHeight)

                Circle()
                    .fill(Color.white)
                    .overlay(
                        Circle()
                            .stroke(palette.accentPrimaryColor, lineWidth: 1.6)
                    )
                    .shadow(color: Color.black.opacity(0.22), radius: 2, y: 1)
                    .frame(width: thumbSize, height: thumbSize)
                    .position(x: thumbX, y: geo.size.height / 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isScrubbingProgress {
                            isScrubbingProgress = true
                            if viewModel.isPlaying {
                                viewModel.pausePlayback()
                            }
                        }
                        let fraction = min(max(0, Double(value.location.x / width)), 1)
                        viewModel.seek(toStitchedSeconds: fraction * duration)
                    }
                    .onEnded { value in
                        let fraction = min(max(0, Double(value.location.x / width)), 1)
                        viewModel.seek(toStitchedSeconds: fraction * duration)
                        isScrubbingProgress = false
                    }
            )
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isHoveringScrubber = hovering
                }
            }
        }
        .frame(height: 18)
    }

    private var playbackControlStrip: some View {
        HStack(spacing: 6) {
            // Play / Pause rounded-square dark/accent button
            Button {
                viewModel.togglePlayPause()
            } label: {
                Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.accentForegroundColor)
                    .frame(width: 26, height: 26)
                    .background(palette.accentPrimaryColor)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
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
            HStack(spacing: 3) {
                Text(RecordingStudioViewModel.formatTimecode(viewModel.stitchedCurrentSeconds))
                    .font(.system(size: 11.4, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.textPrimaryColor)
                Text("/")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondaryColor)
                Text(RecordingStudioViewModel.formatTimecode(viewModel.timeline.stitchedDuration))
                    .font(.system(size: 11.4, design: .monospaced))
                    .foregroundStyle(palette.textSecondaryColor)
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 4)

            // Inline playback speed bar (solid accent active pill + popover for all 9 rates: 0.5x..4x)
            HStack(spacing: 2) {
                ForEach(displayedInlineRates, id: \.self) { rate in
                    let active = abs(viewModel.playbackRate - rate) < 0.01
                    Button {
                        viewModel.setPlaybackRate(rate)
                    } label: {
                        Text(Self.formatRate(rate))
                            .font(.system(size: 10.6, weight: active ? .semibold : .medium, design: .monospaced))
                            .foregroundStyle(active ? palette.accentForegroundColor : palette.textPrimaryColor)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 5.5)
                            .frame(height: 22)
                            .background(active ? palette.accentPrimaryColor : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    isShowingSpeedPopover.toggle()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(palette.textSecondaryColor)
                        .frame(width: 18, height: 22)
                        .background(isShowingSpeedPopover ? palette.cardHoverColor : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .darkTooltip(
                    L10n.text("全部倍速（0.5x / 0.75x / 1x / 1.25x / 1.5x / 1.75x / 2x / 3x / 4x）", "All Speeds (0.5x – 4x)", language: lang),
                    edge: .top
                )
                .compactPopover(isPresented: $isShowingSpeedPopover, palette: palette, edge: .top) {
                    speedPickerPopover
                }
            }
            .padding(2)
            .background(palette.controlFillColor)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .fixedSize(horizontal: true, vertical: false)

            HStack(spacing: 4) {
                // Beautify preview toggle
                ThemedToolbarIconButton(
                    symbol: "photo.artframe",
                    palette: palette,
                    isActive: viewModel.showBeautifyPreview,
                    size: 24,
                    iconFontSize: 12.2,
                    cornerRadius: 6
                ) {
                    viewModel.showBeautifyPreview.toggle()
                }
                .darkTooltip(L10n.text("切换画框美化实时预览", "Toggle Beautify Preview", language: lang), edge: .top)

                // Loop toggle
                ThemedToolbarIconButton(
                    symbol: "repeat",
                    palette: palette,
                    isActive: viewModel.isLoopEnabled,
                    size: 24,
                    iconFontSize: 12.2,
                    cornerRadius: 6
                ) {
                    viewModel.isLoopEnabled.toggle()
                }
                .darkTooltip(L10n.text("循环播放拼接片段", "Loop Playback", language: lang), edge: .top)

                // Mute toggle
                ThemedToolbarIconButton(
                    symbol: viewModel.isMuted ? "speaker.slash" : "speaker.wave.2",
                    palette: palette,
                    isActive: !viewModel.isMuted,
                    size: 24,
                    iconFontSize: 12.2,
                    cornerRadius: 6
                ) {
                    viewModel.toggleMute()
                }
                .darkTooltip(
                    viewModel.isMuted
                        ? L10n.text("取消静音", "Unmute", language: lang)
                        : L10n.text("静音预览", "Mute Preview", language: lang),
                    edge: .top
                )

                // Fullscreen Cinema Preview (`F`)
                ThemedToolbarIconButton(
                    symbol: "arrow.up.left.and.arrow.down.right",
                    palette: palette,
                    size: 24,
                    iconFontSize: 12.2,
                    cornerRadius: 6
                ) {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.isShowingFullscreenCinema = true
                    }
                }
                .darkTooltip(L10n.text("全屏沉浸影院回放 (F)", "Fullscreen Cinema Playback (F)", language: lang), edge: .top, alignment: .trailing)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(palette.cardSurfaceColor)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
    }

    private var displayedInlineRates: [Float] {
        let base = RecordingStudioViewModel.primaryInlinePlaybackRates
        if base.contains(where: { abs($0 - viewModel.playbackRate) < 0.01 }) {
            return base
        }
        // Keep 3 core rates plus the active custom rate (0.75x / 1.25x / 1.75x / 3x / 4x) in sorted order
        var list: [Float] = [0.5, 1.0, 2.0, viewModel.playbackRate]
        list.sort()
        return list
    }

    private var speedPickerPopover: some View {
        let columns = [
            GridItem(.fixed(54), spacing: 6),
            GridItem(.fixed(54), spacing: 6),
            GridItem(.fixed(54), spacing: 6)
        ]
        return VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text("选择回放倍速", "Playback Speed", language: lang))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.textSecondaryColor)

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(RecordingStudioViewModel.availablePlaybackRates, id: \.self) { rate in
                    let active = abs(viewModel.playbackRate - rate) < 0.01
                    Button {
                        viewModel.setPlaybackRate(rate)
                        isShowingSpeedPopover = false
                    } label: {
                        Text(Self.formatRate(rate))
                            .font(.system(size: 11.5, weight: active ? .semibold : .medium, design: .monospaced))
                            .foregroundStyle(active ? palette.accentForegroundColor : palette.textPrimaryColor)
                            .frame(maxWidth: .infinity)
                            .frame(height: 26)
                            .background(active ? palette.accentPrimaryColor : palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .themedPopoverChrome(palette: palette)
    }

    static func formatRate(_ rate: Float) -> String {
        if abs(rate - rate.rounded()) < 0.001 {
            return "\(Int(rate.rounded()))x"
        }
        if abs(rate * 10 - (rate * 10).rounded()) < 0.001 {
            return String(format: "%.1fx", rate)
        }
        return String(format: "%.2fx", rate)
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
                    .overlay(
                        RoundedRectangle(cornerRadius: showBeautify ? 10 : 6, style: .continuous)
                            .stroke(showBeautify ? Color.clear : Color.white.opacity(0.14), lineWidth: 1)
                    )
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
                    .tint(cinemaSliderTint)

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
                    .darkTooltip(L10n.text("切换倍速", "Cycle Speed", language: lang), edge: .top, alignment: .trailing)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 18)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var cinemaSliderTint: Color {
        // Never apply Apple Monochrome's near-black charcoal (#1D1D1F) on the #0B0B0E dark cinema backdrop.
        if palette.accentPrimaryHex == 0x1D1D1F {
            return .white
        }
        return Color(hex: palette.accentPrimaryHex)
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
