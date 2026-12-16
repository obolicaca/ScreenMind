import RecorderEngine
import ScreenMindCore
import SwiftUI

/// Right 50% pane of the Recording Studio (`FR-03.3` & `FR-03.4`), pixel-aligned to prototype Images 1 & 2:
/// - Evenly distributed icon-only top quick toolbar + dark/accent square `✦` AI icon button
/// - Clean Apple-style encoding card (bordered dropdown + light white-active segmented controls + macOS Toggle Switch)
/// - Beautification card (4 compact right-aligned backdrop swatches + padding slider + `[波纹 开]` / `[按键 开]` pills)
/// - Pinned bottom export card (soft-grey live estimate box + Copy & Split Export buttons + underlined path links)
struct RecordingExportPaneView: View {
    @ObservedObject var viewModel: RecordingStudioViewModel
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    private var palette: ThemePalette { settingsStore.settings.theme.palette }
    private var lang: AppLanguage { settingsStore.settings.language }

    var body: some View {
        VStack(spacing: 10) {
            // 1. Evenly Spaced Icon-Only Top Quick Toolbar (Prototype Image 1)
            topQuickToolbar

            if let error = viewModel.errorBanner {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(hex: palette.statusDangerHex))
                    Text(error)
                        .font(.system(size: 11.2))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        .lineLimit(2)
                    Spacer()
                    Button {
                        viewModel.errorBanner = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(hex: palette.statusDangerHex).opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            // 2. Scrollable Encoding & Beautification Cards (Prototype Image 2)
            ScrollView {
                VStack(spacing: 10) {
                    encodingCard
                    beautificationCard
                }
                .padding(.bottom, 2)
            }

            // 3. Pinned Bottom Export Card (Prototype Image 1)
            pinnedExportCard
        }
        .padding(12)
        .background(Color(hex: palette.bgCanvasHex))
    }

    // MARK: - 1. Evenly Spaced Icon-Only Top Quick Toolbar

    private var topQuickToolbar: some View {
        HStack(spacing: 0) {
            // Group 1: Re-record / Grab Frame / Pin Frame
            toolbarIconButton(
                icon: "arrow.uturn.backward",
                tooltip: L10n.text("重新录制 (⇧⌘R)", "Record Again (⇧⌘R)", language: lang)
            ) {
                viewModel.onRequestRestartRecording?()
            }
            Spacer(minLength: 4)
            toolbarIconButton(
                icon: "camera",
                tooltip: L10n.text("截取当前帧存为 PNG / 复制", "Copy Current Frame PNG", language: lang)
            ) {
                viewModel.captureCurrentFramePNG()
            }
            Spacer(minLength: 4)
            toolbarIconButton(
                icon: "pin",
                tooltip: L10n.text("当前帧置顶贴图 (Pin)", "Pin Current Frame to Desktop", language: lang)
            ) {
                viewModel.pinCurrentFrame()
            }

            Spacer(minLength: 4)
            toolbarDivider
            Spacer(minLength: 4)

            // Group 2: OCR Frame / Split / Open Folder / Trash Popover
            toolbarIconButton(
                icon: "text.viewfinder",
                tooltip: L10n.text("提取当前帧 OCR（跳转第 1 页）", "OCR Current Frame", language: lang)
            ) {
                viewModel.ocrCurrentFrame()
            }
            Spacer(minLength: 4)
            toolbarIconButton(
                icon: "scissors",
                tooltip: L10n.text("在红线处分割片段 (S)", "Split at Playhead (S)", language: lang)
            ) {
                viewModel.splitAtPlayhead()
            }
            Spacer(minLength: 4)
            toolbarIconButton(
                icon: "folder",
                tooltip: L10n.text("在 Finder 中打开当前录屏保存目录", "Reveal Recording Folder in Finder", language: lang)
            ) {
                viewModel.openRecordingDirectoryInFinder()
            }
            Spacer(minLength: 4)

            Button {
                viewModel.isShowingDeletePopover.toggle()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(hex: palette.statusDangerHex))
                    .frame(width: 30, height: 28)
                    .background(viewModel.isShowingDeletePopover ? Color(hex: palette.statusDangerHex).opacity(0.10) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(L10n.text("删除已导出文件或彻底删除本次录屏", "Delete Exported File or Entire Recording", language: lang), edge: .bottom)
            .popover(isPresented: $viewModel.isShowingDeletePopover, arrowEdge: .bottom) {
                deleteConfirmationPopover
            }

            Spacer(minLength: 4)
            toolbarDivider
            Spacer(minLength: 4)

            // Group 3: Primary Square `✦` AI Icon Button (Prototype Image 1)
            Button {
                viewModel.askAIWithCurrentFrame()
            } label: {
                Image(systemName: "sparkle")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Color(hex: palette.accentPrimaryHex))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(
                L10n.text("发给 AI 分析这段录屏", "Send Current Frame to AI Analysis", language: lang),
                edge: .bottom,
                alignment: .trailing
            )
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    private var deleteConfirmationPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text("安全移入废纸篓", "Move to macOS Trash", language: lang))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))

            Button {
                viewModel.trashLastExportedFile()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "doc.badge.minus")
                        .font(.system(size: 13))
                        .foregroundStyle(viewModel.hasTrashableExportedFile ? Color(hex: palette.statusDangerHex) : Color(hex: palette.textSecondaryHex))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("删除已导出的 GIF / 视频", "Trash Last Exported File", language: lang))
                            .font(.system(size: 11.8, weight: .medium))
                            .foregroundStyle(viewModel.hasTrashableExportedFile ? Color(hex: palette.textPrimaryHex) : Color(hex: palette.textSecondaryHex))
                        Text(
                            viewModel.lastExportedURL?.lastPathComponent
                                ?? L10n.text("本次会话尚未导出成品文件", "No exported file in this session yet", language: lang)
                        )
                        .font(.system(size: 10.2))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(8)
                .background(Color(hex: palette.bgCanvasHex))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!viewModel.hasTrashableExportedFile)

            Button {
                viewModel.trashEntireCurrentRecordingAndRestart()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: palette.statusDangerHex))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("彻底删除本次录屏", "Trash Entire Recording", language: lang))
                            .font(.system(size: 11.8, weight: .semibold))
                            .foregroundStyle(Color(hex: palette.statusDangerHex))
                        Text(L10n.text("将原始录屏移入废纸篓并返回选区", "Move master clip to Trash & return to setup", language: lang))
                            .font(.system(size: 10.2))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    }
                    Spacer()
                }
                .padding(8)
                .background(Color(hex: palette.statusDangerHex).opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(width: 268)
    }

    // MARK: - 2. Encoding Parameters Card (Prototype Image 2)

    private var encodingCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(
                    viewModel.studioMode == .gif
                        ? L10n.text("GIF 动图编码参数", "GIF Encoding Settings", language: lang)
                        : L10n.text("视频封装与编码参数", "Video Container & Encoding", language: lang)
                )
                .font(.system(size: 12.8, weight: .semibold))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                Spacer()
                Text(
                    viewModel.studioMode == .gif
                        ? L10n.text("ImageIO 原生编码", "Native ImageIO", language: lang)
                        : L10n.text("VideoToolbox 硬编", "VideoToolbox HW", language: lang)
                )
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color(hex: palette.textSecondaryHex))
            }

            if viewModel.studioMode == .gif {
                gifParametersBody
            } else {
                videoParametersBody
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    private var gifParametersBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            prototypeRow(label: L10n.text("输出帧率", "Frame Rate", language: lang)) {
                lightSegmentedTrack {
                    ForEach(GIFExportOptions.availableFPS, id: \.self) { fps in
                        lightSegmentButton(title: "\(fps) fps", selected: viewModel.gifOptions.framesPerSecond == fps) {
                            viewModel.gifOptions.framesPerSecond = fps
                        }
                    }
                }
            }

            prototypeRow(label: L10n.text("画面尺寸缩放", "Scale", language: lang)) {
                lightSegmentedTrack {
                    ForEach(GIFExportOptions.availableScalePercents, id: \.self) { pct in
                        lightSegmentButton(title: "\(pct)%", selected: viewModel.gifOptions.scalePercent == pct) {
                            viewModel.gifOptions.scalePercent = pct
                        }
                    }
                }
            }

            prototypeRow(label: L10n.text("色彩压缩", "Palette", language: lang)) {
                lightSegmentedTrack {
                    ForEach(GIFExportOptions.availableColorCounts, id: \.self) { count in
                        lightSegmentButton(
                            title: L10n.text("\(count)色", "\(count)", language: lang),
                            selected: viewModel.gifOptions.maxColors == count
                        ) {
                            viewModel.gifOptions.maxColors = count
                        }
                    }
                }
            }

            prototypeRow(label: L10n.text("循环方式", "Loop", language: lang)) {
                lightSegmentedTrack {
                    ForEach(GIFLoopMode.allCases) { loop in
                        lightSegmentButton(title: loop.localizedTitle(for: lang), selected: viewModel.gifOptions.loopMode == loop) {
                            viewModel.gifOptions.loopMode = loop
                        }
                    }
                }
            }

            prototypeRow(label: L10n.text("去重静止帧以缩小体积", "Deduplicate Static Frames", language: lang)) {
                Toggle("", isOn: $viewModel.gifOptions.deduplicateStaticFrames)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(Color(hex: palette.accentPrimaryHex))
            }
        }
    }

    private var videoParametersBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Row 1: Native-style single-chevron dropdown for 容器与编码
            prototypeRow(label: L10n.text("容器与编码", "Format", language: lang)) {
                Menu {
                    ForEach(RecordingFormat.videoFormats) { fmt in
                        Button {
                            viewModel.videoOptions.format = fmt
                        } label: {
                            if viewModel.videoOptions.format == fmt {
                                Label(fmt.displayTitle(language: lang), systemImage: "checkmark")
                            } else {
                                Text(fmt.displayTitle(language: lang))
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(viewModel.videoOptions.format.displayTitle(language: lang))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    }
                    .padding(.horizontal, 10)
                    .frame(width: 220, height: 28)
                    .background(Color(hex: palette.bgCanvasHex))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Color.black.opacity(0.12), lineWidth: 1)
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }

            // Row 2: Light segmented control `[ 原画 | 标准 | 轻量 ]`
            prototypeRow(label: L10n.text("画质档位", "Quality", language: lang)) {
                lightSegmentedTrack {
                    ForEach(VideoQualityTier.allCases) { tier in
                        lightSegmentButton(title: tier.localizedTitle(for: lang), selected: viewModel.videoOptions.quality == tier) {
                            viewModel.videoOptions.quality = tier
                        }
                    }
                }
            }

            // Row 3: Light segmented control `[ 60 fps | 30 fps ]`
            prototypeRow(label: L10n.text("输出帧率", "Frame Rate", language: lang)) {
                lightSegmentedTrack {
                    ForEach(VideoExportOptions.availableFPS, id: \.self) { fps in
                        lightSegmentButton(title: "\(fps) fps", selected: viewModel.videoOptions.framesPerSecond == fps) {
                            viewModel.videoOptions.framesPerSecond = fps
                        }
                    }
                }
            }

            // Row 4: macOS Toggle Switch for 保留录制音轨
            let hasAudio = viewModel.clip?.hasAudioTrack ?? false
            prototypeRow(
                label: hasAudio
                    ? L10n.text("保留录制音轨（系统音 / 麦克风）", "Include Audio Track (System / Mic)", language: lang)
                    : L10n.text("保留录制音轨（本次录屏无音频）", "Include Audio Track (Silent)", language: lang)
            ) {
                Toggle("", isOn: $viewModel.videoOptions.includeAudio)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(Color(hex: palette.accentPrimaryHex))
                    .disabled(!hasAudio)
            }
        }
    }

    // MARK: - 3. Frame Beautification & Effects Card (Prototype Image 2)

    private var beautificationCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(L10n.text("画面美化与特效叠加", "Beautification & Effects", language: lang))
                    .font(.system(size: 12.8, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                Spacer()
                Text(L10n.text("实时预览", "Live Preview", language: lang))
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
            }

            // Row 1: 4 compact rounded backdrop swatches right-aligned (Prototype Image 2)
            prototypeRow(label: L10n.text("背景底框", "Backdrop", language: lang)) {
                HStack(spacing: 6) {
                    ForEach(FrameBeautifyBackdrop.allCases) { backdrop in
                        backdropSwatch(backdrop)
                    }
                }
            }

            // Row 2: Compact slider + `0px` readout right-aligned
            prototypeRow(label: L10n.text("画框留白边距", "Frame Padding", language: lang)) {
                HStack(spacing: 8) {
                    Slider(
                        value: Binding(
                            get: { Double(viewModel.beautifyOptions.padding) },
                            set: { viewModel.beautifyOptions.padding = CGFloat($0.rounded()) }
                        ),
                        in: 0 ... 48,
                        step: 2
                    )
                    .frame(width: 112)
                    .disabled(viewModel.beautifyOptions.backdrop == .none)
                    .tint(Color(hex: palette.accentPrimaryHex))

                    Text("\(Int(viewModel.beautifyOptions.effectivePadding))px")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        .frame(width: 34, alignment: .trailing)
                }
            }

            // Row 3: `[波纹 开]` `[按键 开]` status pills (Prototype Image 2)
            prototypeRow(label: L10n.text("鼠标点击波纹 / 快捷键气泡", "Click Ripple / Keystroke HUD", language: lang)) {
                HStack(spacing: 6) {
                    effectTogglePill(
                        title: viewModel.showClickRippleOverlay
                            ? L10n.text("波纹 开", "Ripple On", language: lang)
                            : L10n.text("波纹 关", "Ripple Off", language: lang),
                        isOn: viewModel.showClickRippleOverlay
                    ) {
                        viewModel.showClickRippleOverlay.toggle()
                    }

                    effectTogglePill(
                        title: viewModel.showKeystrokeOverlay
                            ? L10n.text("按键 开", "Keys On", language: lang)
                            : L10n.text("按键 关", "Keys Off", language: lang),
                        isOn: viewModel.showKeystrokeOverlay
                    ) {
                        viewModel.showKeystrokeOverlay.toggle()
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    private func backdropSwatch(_ backdrop: FrameBeautifyBackdrop) -> some View {
        let selected = viewModel.beautifyOptions.backdrop == backdrop
        let (startHex, endHex) = backdrop.gradientHexPair

        return Button {
            viewModel.beautifyOptions.backdrop = backdrop
            if backdrop != .none && viewModel.beautifyOptions.padding == 0 {
                viewModel.beautifyOptions.padding = 24
            }
        } label: {
            ZStack {
                if backdrop == .none {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(Color.white)
                        .overlay(
                            Path { p in
                                p.move(to: CGPoint(x: 4, y: 18))
                                p.addLine(to: CGPoint(x: 24, y: 4))
                            }
                            .stroke(Color.black.opacity(0.16), lineWidth: 1)
                        )
                } else {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(hexString: startHex), Color(hexString: endHex)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
            }
            .frame(width: 28, height: 22)
            .overlay(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .stroke(Color.black.opacity(0.14), lineWidth: 0.8)
            )
            .padding(2)
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .stroke(selected ? Color(hex: palette.accentPrimaryHex) : Color.clear, lineWidth: 1.6)
            )
        }
        .buttonStyle(.plain)
        .darkTooltip(backdrop.localizedTitle(for: lang), edge: .top)
    }

    private func effectTogglePill(title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.2, weight: isOn ? .semibold : .medium))
                .foregroundStyle(isOn ? Color(hex: palette.textPrimaryHex) : Color(hex: palette.textSecondaryHex))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(isOn ? Color(hex: palette.bgWindowHex) : Color(hex: palette.bgCanvasHex))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(isOn ? Color.black.opacity(0.16) : Color.black.opacity(0.08), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 4. Pinned Bottom Export Card (Prototype Image 1)

    private var pinnedExportCard: some View {
        let estimate = viewModel.currentEstimatedSize
        let exportShort = viewModel.activeFormat.shortLabel(language: lang)
        let outSize = viewModel.currentOutputPixelSize
        let durationStr = String(format: "%.1fs", viewModel.timeline.stitchedDuration)
        let specsLine: String = {
            if viewModel.studioMode == .gif {
                return "GIF · \(Int(outSize.width))×\(Int(outSize.height)) · \(viewModel.gifOptions.framesPerSecond)fps · \(viewModel.gifOptions.maxColors)色 · \(durationStr)"
            } else {
                let audioTag = (viewModel.clip?.hasAudioTrack == true && viewModel.videoOptions.includeAudio)
                    ? L10n.text("含音轨", "Audio", language: lang)
                    : L10n.text("无音轨", "Muted", language: lang)
                return "\(viewModel.videoOptions.format.fileExtension.uppercased()) · \(Int(outSize.width))×\(Int(outSize.height)) · \(viewModel.videoOptions.framesPerSecond)fps · \(audioTag) · \(durationStr)"
            }
        }()

        return VStack(alignment: .leading, spacing: 10) {
            // Soft-grey inner estimate box (Prototype Image 1)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(L10n.text("实时预估输出体积", "Estimated Output Size", language: lang))
                        .font(.system(size: 11.8, weight: .medium))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    Spacer()
                    Text(estimate.formattedString)
                        .font(.system(size: 16.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(estimate.isLargeWarning ? Color(hex: 0xD97706) : Color(hex: palette.textPrimaryHex))
                }

                Text(specsLine)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Circle()
                        .fill(estimate.isLargeWarning ? Color(hex: 0xD97706) : Color(hex: palette.statusSuccessHex))
                        .frame(width: 6.5, height: 6.5)
                    if let summary = viewModel.lastExportSummary {
                        Text(L10n.text("已导出：\(summary)", "Exported: \(summary)", language: lang))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(hex: palette.statusSuccessHex))
                            .lineLimit(1)
                    } else if let hint = lang == .zhHans ? estimate.hintZh : estimate.hintEn {
                        Text(hint)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(estimate.isLargeWarning ? Color(hex: 0xD97706) : Color(hex: palette.statusSuccessHex))
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(hex: palette.bgCanvasHex))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            if viewModel.isExporting {
                ProgressView(value: viewModel.exportProgress)
                    .progressViewStyle(.linear)
                    .tint(Color(hex: palette.accentPrimaryHex))
            }

            // Dual Primary Action Buttons (`复制 MP4` + `[⬇ 导出 MP4 文件 | ⌄]`)
            HStack(spacing: 8) {
                Button {
                    viewModel.copyExportedToClipboard()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11.5, weight: .medium))
                        Text(L10n.text("复制 \(exportShort)", "Copy \(exportShort)", language: lang))
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    .frame(width: 158, height: 36)
                    .background(Color(hex: palette.bgWindowHex))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Color.black.opacity(0.14), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isExporting)

                HStack(spacing: 0) {
                    Button {
                        viewModel.exportToDisk(overrideMode: nil)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: viewModel.isExporting ? "hourglass" : "arrow.down.to.line")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(
                                viewModel.isExporting
                                    ? L10n.text("导出中 \(Int(viewModel.exportProgress * 100))%", "Exporting \(Int(viewModel.exportProgress * 100))%", language: lang)
                                    : L10n.text("导出 \(exportShort) 文件", "Export \(exportShort)", language: lang)
                            )
                            .font(.system(size: 12.2, weight: .semibold))
                            .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(Color(hex: palette.accentPrimaryHex))
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isExporting)

                    Rectangle()
                        .fill(Color.white.opacity(0.22))
                        .frame(width: 1, height: 36)

                    Menu {
                        Button(L10n.text("一键存至默认路径", "Save to Default Folder", language: lang)) {
                            viewModel.exportToDisk(overrideMode: .defaultDirectory)
                        }
                        Button(L10n.text("自选路径保存…（弹出保存窗口）", "Save As… (Choose Location)", language: lang)) {
                            viewModel.exportToDisk(overrideMode: .askEveryTime)
                        }
                        Divider()
                        Button(L10n.text("更改默认录屏目录…", "Change Default Folder…", language: lang)) {
                            coordinator.pickCustomDirectory(for: .recording)
                        }
                        Button(L10n.text("在偏好设置中配置导出策略…", "Export Preferences…", language: lang)) {
                            coordinator.openSettings(tab: .capture)
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 36)
                            .background(Color(hex: palette.accentPrimaryHex))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(viewModel.isExporting)
                }
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }

            // Bottom path status line with subtle underlines (Prototype Image 1)
            HStack(spacing: 6) {
                Text(L10n.text("保存路径：", "Path: ", language: lang) + settingsStore.settings.displayPath(for: .recording))
                    .font(.system(size: 10.8, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Button {
                    coordinator.pickCustomDirectory(for: .recording)
                } label: {
                    Text(L10n.text("更改", "Change", language: lang))
                        .font(.system(size: 10.8, weight: .medium))
                        .underline()
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    viewModel.exportToDisk(overrideMode: .askEveryTime)
                } label: {
                    Text(L10n.text("另存到其他位置…", "Save As…", language: lang))
                        .font(.system(size: 10.8, weight: .medium))
                        .underline()
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isExporting)
            }
        }
        .padding(12)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Prototype Shared Controls

    private var toolbarDivider: some View {
        Rectangle()
            .fill(Color.black.opacity(0.10))
            .frame(width: 1, height: 15)
    }

    private func toolbarIconButton(
        icon: String,
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(hex: palette.textPrimaryHex).opacity(0.84))
                .frame(width: 30, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .darkTooltip(tooltip, edge: .bottom)
    }

    private func prototypeRow<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                .lineLimit(1)
            Spacer(minLength: 8)
            content()
        }
    }

    private func lightSegmentedTrack<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 2) {
            content()
        }
        .padding(2)
        .background(Color(hex: palette.bgCanvasHex))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func lightSegmentButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Color(hex: palette.textPrimaryHex) : Color(hex: palette.textSecondaryHex))
                .padding(.horizontal, 10)
                .frame(height: 23)
                .background(selected ? Color(hex: palette.bgWindowHex) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .stroke(selected ? Color.black.opacity(0.08) : Color.clear, lineWidth: 0.7)
                )
        }
        .buttonStyle(.plain)
    }
}
