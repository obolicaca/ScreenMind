import RecorderEngine
import ScreenMindCore
import SwiftUI

/// Right 50% pane of the Recording Studio (`FR-03.3` & `FR-03.4`):
/// - Single-row top quick toolbar with two-stage `🗑️` Trash confirmation popover & `✨ 发给 AI 分析`
/// - Encoding parameters card (switches with GIF / Video segmented control)
/// - Frame beautification & effects card
/// - Pinned bottom export card with live size estimator, copy, split dual-mode export button, and path bar
struct RecordingExportPaneView: View {
    @ObservedObject var viewModel: RecordingStudioViewModel
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    private var palette: ThemePalette { settingsStore.settings.theme.palette }
    private var lang: AppLanguage { settingsStore.settings.language }

    var body: some View {
        VStack(spacing: 10) {
            // 1. Single-Row Top Quick Toolbar (`FR-03.3`)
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
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }

            // 2. Scrollable Encoding & Beautification Cards
            ScrollView {
                VStack(spacing: 10) {
                    encodingCard
                    beautificationCard
                }
                .padding(.bottom, 4)
            }

            // 3. Pinned Bottom Export Card (`FR-03.4`)
            pinnedExportCard
        }
        .padding(12)
        .background(Color(hex: palette.bgCanvasHex))
    }

    // MARK: - 1. Single-Row Top Quick Toolbar

    private var topQuickToolbar: some View {
        HStack(spacing: 5) {
            toolbarIconButton(
                icon: "record.circle",
                tooltip: L10n.text("重新录制 (⇧⌘R)", "Record Again (⇧⌘R)", language: lang)
            ) {
                viewModel.onRequestRestartRecording?()
            }

            toolbarIconButton(
                icon: "camera.viewfinder",
                tooltip: L10n.text("截取当前帧并复制到剪贴板", "Copy Current Frame PNG", language: lang)
            ) {
                viewModel.captureCurrentFramePNG()
            }

            toolbarIconButton(
                icon: "pin",
                tooltip: L10n.text("当前帧置顶贴图 (Pin)", "Pin Current Frame to Desktop", language: lang)
            ) {
                viewModel.pinCurrentFrame()
            }

            toolbarDivider

            toolbarIconButton(
                icon: "text.viewfinder",
                tooltip: L10n.text("提取当前帧 OCR 文字（跳转双栏工作台）", "OCR Current Frame", language: lang)
            ) {
                viewModel.ocrCurrentFrame()
            }

            toolbarIconButton(
                icon: "scissors",
                tooltip: L10n.text("在红线处分割片段 (S)", "Split at Playhead (S)", language: lang)
            ) {
                viewModel.splitAtPlayhead()
            }

            toolbarIconButton(
                icon: "folder",
                tooltip: L10n.text("在 Finder 中打开录屏保存目录", "Reveal Recording Folder in Finder", language: lang)
            ) {
                viewModel.openRecordingDirectoryInFinder()
            }

            // Two-stage Trash confirmation popover (`FR-03.3`)
            Button {
                viewModel.isShowingDeletePopover.toggle()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(hex: palette.statusDangerHex))
                    .frame(width: 28, height: 28)
                    .background(viewModel.isShowingDeletePopover ? Color(hex: palette.statusDangerHex).opacity(0.12) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(L10n.text("删除已导出文件或彻底删除本次录屏", "Delete Exported File or Entire Recording", language: lang), edge: .bottom)
            .popover(isPresented: $viewModel.isShowingDeletePopover, arrowEdge: .bottom) {
                deleteConfirmationPopover
            }

            Spacer(minLength: 4)

            // Primary AI Handoff Button (right-aligned tooltip)
            Button {
                viewModel.askAIWithCurrentFrame()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(L10n.text("发给 AI 分析", "Ask AI", language: lang))
                        .font(.system(size: 11.8, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Color(hex: palette.accentPrimaryHex))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(
                L10n.text("提取当前画面关键帧发送给双栏 AI 多模态分析", "Send Current Frame to AI Analysis", language: lang),
                edge: .bottom,
                alignment: .trailing
            )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    private var deleteConfirmationPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text("安全移入废纸篓", "Move to macOS Trash", language: lang))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))

            // Option 1: Trash last exported GIF/Video file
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

            // Option 2: Trash entire current recording and return to setup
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

    // MARK: - 2. Encoding Parameters Card

    private var encodingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(
                    viewModel.studioMode == .gif
                        ? L10n.text("GIF 动图编码参数", "GIF Encoding Settings", language: lang)
                        : L10n.text("硬件视频编码参数", "Hardware Video Encoding", language: lang)
                )
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                Spacer()
                Text("\(Int(viewModel.currentOutputPixelSize.width)) × \(Int(viewModel.currentOutputPixelSize.height)) px")
                    .font(.system(size: 10.8, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
            }

            if viewModel.studioMode == .gif {
                gifParametersBody
            } else {
                videoParametersBody
            }
        }
        .padding(12)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    private var gifParametersBody: some View {
        VStack(alignment: .leading, spacing: 9) {
            parameterRow(label: L10n.text("输出帧率", "Frame Rate", language: lang)) {
                HStack(spacing: 4) {
                    ForEach(GIFExportOptions.availableFPS, id: \.self) { fps in
                        optionChip(title: "\(fps) fps", selected: viewModel.gifOptions.framesPerSecond == fps) {
                            viewModel.gifOptions.framesPerSecond = fps
                        }
                    }
                }
            }

            parameterRow(label: L10n.text("画面缩放", "Scale", language: lang)) {
                HStack(spacing: 4) {
                    ForEach(GIFExportOptions.availableScalePercents, id: \.self) { pct in
                        optionChip(title: "\(pct)%", selected: viewModel.gifOptions.scalePercent == pct) {
                            viewModel.gifOptions.scalePercent = pct
                        }
                    }
                }
            }

            parameterRow(label: L10n.text("色彩档位", "Palette", language: lang)) {
                HStack(spacing: 4) {
                    ForEach(GIFExportOptions.availableColorCounts, id: \.self) { count in
                        optionChip(
                            title: L10n.text("\(count)色", "\(count)", language: lang),
                            selected: viewModel.gifOptions.maxColors == count
                        ) {
                            viewModel.gifOptions.maxColors = count
                        }
                    }
                }
            }

            parameterRow(label: L10n.text("循环方式", "Loop", language: lang)) {
                HStack(spacing: 4) {
                    ForEach(GIFLoopMode.allCases) { loop in
                        optionChip(title: loop.localizedTitle(for: lang), selected: viewModel.gifOptions.loopMode == loop) {
                            viewModel.gifOptions.loopMode = loop
                        }
                    }
                }
            }

            Toggle(isOn: $viewModel.gifOptions.deduplicateStaticFrames) {
                Text(L10n.text("静止帧自动去重（合并静止画面以显著缩小体积）", "Deduplicate static frames to shrink GIF size", language: lang))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
            }
            .toggleStyle(.checkbox)
        }
    }

    private var videoParametersBody: some View {
        VStack(alignment: .leading, spacing: 9) {
            parameterRow(label: L10n.text("容器编码", "Format", language: lang)) {
                HStack(spacing: 4) {
                    ForEach(RecordingFormat.videoFormats) { fmt in
                        optionChip(title: fmt.shortLabel(language: lang), selected: viewModel.videoOptions.format == fmt) {
                            viewModel.videoOptions.format = fmt
                        }
                    }
                }
            }

            parameterRow(label: L10n.text("画质档位", "Quality", language: lang)) {
                HStack(spacing: 4) {
                    ForEach(VideoQualityTier.allCases) { tier in
                        optionChip(title: tier.localizedTitle(for: lang), selected: viewModel.videoOptions.quality == tier) {
                            viewModel.videoOptions.quality = tier
                        }
                    }
                }
            }

            parameterRow(label: L10n.text("目标帧率", "Frame Rate", language: lang)) {
                HStack(spacing: 4) {
                    ForEach(VideoExportOptions.availableFPS, id: \.self) { fps in
                        optionChip(title: "\(fps) fps", selected: viewModel.videoOptions.framesPerSecond == fps) {
                            viewModel.videoOptions.framesPerSecond = fps
                        }
                    }
                }
            }

            let hasAudio = viewModel.clip?.hasAudioTrack ?? false
            Toggle(isOn: $viewModel.videoOptions.includeAudio) {
                Text(
                    hasAudio
                        ? L10n.text("保留录制的系统音 / 麦克风音轨", "Include recorded system / mic audio track", language: lang)
                        : L10n.text("保留音轨（本次录屏未包含音频）", "Include audio track (silent clip)", language: lang)
                )
                .font(.system(size: 11.5))
                .foregroundStyle(hasAudio ? Color(hex: palette.textPrimaryHex) : Color(hex: palette.textSecondaryHex))
            }
            .toggleStyle(.checkbox)
            .disabled(!hasAudio)
        }
    }

    // MARK: - 3. Frame Beautification Card

    private var beautificationCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.text("画面美化与底框", "Frame Beautification", language: lang))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                Spacer()
                Text(L10n.text("实时同步左栏预览与导出", "Live in preview & export", language: lang))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
            }

            // 4 Backdrop Swatches
            HStack(spacing: 6) {
                ForEach(FrameBeautifyBackdrop.allCases) { backdrop in
                    let selected = viewModel.beautifyOptions.backdrop == backdrop
                    let (startHex, endHex) = backdrop.gradientHexPair
                    Button {
                        viewModel.beautifyOptions.backdrop = backdrop
                    } label: {
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(
                                    backdrop == .none
                                        ? AnyShapeStyle(Color(hex: palette.bgCanvasHex))
                                        : AnyShapeStyle(
                                            LinearGradient(
                                                colors: [Color(hexString: startHex), Color(hexString: endHex)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                )
                                .frame(width: 16, height: 16)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .stroke(Color.black.opacity(0.16), lineWidth: 0.8)
                                )
                            Text(backdrop.localizedTitle(for: lang))
                                .font(.system(size: 11.2, weight: selected ? .semibold : .medium))
                                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(selected ? Color(hex: palette.accentSoftHex) : Color(hex: palette.bgCanvasHex))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(selected ? Color(hex: palette.accentPrimaryHex) : Color.black.opacity(0.08), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Padding slider (`0–48px`)
            HStack(spacing: 8) {
                Text(L10n.text("留白边距", "Padding", language: lang))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .frame(width: 58, alignment: .leading)

                Slider(
                    value: Binding(
                        get: { Double(viewModel.beautifyOptions.padding) },
                        set: { viewModel.beautifyOptions.padding = CGFloat($0.rounded()) }
                    ),
                    in: 0 ... 48,
                    step: 2
                )
                .disabled(viewModel.beautifyOptions.backdrop == .none)
                .tint(Color(hex: palette.accentPrimaryHex))

                Text("\(Int(viewModel.beautifyOptions.effectivePadding)) px")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    .frame(width: 40, alignment: .trailing)
            }
        }
        .padding(12)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - 4. Pinned Bottom Export Card (Live Estimator + Dual-Mode Save + Path Bar)

    private var pinnedExportCard: some View {
        let estimate = viewModel.currentEstimatedSize
        let exportShort = viewModel.activeFormat.shortLabel(language: lang)

        return VStack(alignment: .leading, spacing: 9) {
            // Live size estimate header
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 5) {
                    Text(L10n.text("预估输出体积：", "Estimated Size:", language: lang))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    Text("~\(estimate.formattedString)")
                        .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(estimate.isLargeWarning ? Color(hex: 0xD97706) : Color(hex: palette.textPrimaryHex))
                }

                Spacer()

                if let summary = viewModel.lastExportSummary {
                    Text(L10n.text("已导出：\(summary)", "Exported: \(summary)", language: lang))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color(hex: palette.statusSuccessHex))
                        .lineLimit(1)
                }
            }

            if let hint = lang == .zhHans ? estimate.hintZh : estimate.hintEn {
                Text(hint)
                    .font(.system(size: 10.5))
                    .foregroundStyle(estimate.isLargeWarning ? Color(hex: 0xD97706) : Color(hex: palette.textSecondaryHex))
            }

            if viewModel.isExporting {
                ProgressView(value: viewModel.exportProgress)
                    .progressViewStyle(.linear)
                    .tint(Color(hex: palette.accentPrimaryHex))
            }

            // Dual Primary Actions: Copy + Split Export Button `[⬇ 导出 | ▾]`
            HStack(spacing: 8) {
                Button {
                    viewModel.copyExportedToClipboard()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11.5, weight: .medium))
                        Text(L10n.text("复制 \(exportShort)", "Copy \(exportShort)", language: lang))
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background(Color(hex: palette.bgCanvasHex))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Color.black.opacity(0.12), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isExporting)

                // Split Export Primary Button
                HStack(spacing: 0) {
                    Button {
                        viewModel.exportToDisk(overrideMode: nil)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: viewModel.isExporting ? "hourglass" : "arrow.down.to.line")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(
                                viewModel.isExporting
                                    ? L10n.text("正在导出 \(Int(viewModel.exportProgress * 100))%", "Exporting \(Int(viewModel.exportProgress * 100))%", language: lang)
                                    : L10n.text("导出 \(exportShort) 文件", "Export \(exportShort)", language: lang)
                            )
                            .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(Color(hex: palette.accentPrimaryHex))
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isExporting)

                    Rectangle()
                        .fill(Color.white.opacity(0.24))
                        .frame(width: 1, height: 34)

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
                            .frame(width: 28, height: 34)
                            .background(Color(hex: palette.accentPrimaryHex))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(viewModel.isExporting)
                }
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }

            // Bottom Default Path Status Line (`更改` / `另存到其他位置…`)
            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                Text(L10n.text("保存路径：", "Path: ", language: lang) + settingsStore.settings.displayPath(for: .recording))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer()

                Button {
                    coordinator.pickCustomDirectory(for: .recording)
                } label: {
                    Text(L10n.text("更改", "Change", language: lang))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                }
                .buttonStyle(.plain)

                Text("·")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))

                Button {
                    viewModel.exportToDisk(overrideMode: .askEveryTime)
                } label: {
                    Text(L10n.text("另存到其他位置…", "Save As…", language: lang))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isExporting)
            }
        }
        .padding(12)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Helpers

    private var toolbarDivider: some View {
        Rectangle()
            .fill(Color.black.opacity(0.10))
            .frame(width: 1, height: 15)
            .padding(.horizontal, 1)
    }

    private func toolbarIconButton(
        icon: String,
        tooltip: String,
        alignment: FloatingTooltipAlignment = .center,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(hex: palette.textPrimaryHex).opacity(0.86))
                .frame(width: 28, height: 28)
                .background(Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .darkTooltip(tooltip, edge: .bottom, alignment: alignment)
    }

    private func parameterRow<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                .frame(width: 58, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
    }

    private func optionChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? .white : Color(hex: palette.textPrimaryHex))
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(selected ? Color(hex: palette.accentPrimaryHex) : Color(hex: palette.bgCanvasHex))
                .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
