import AppKit
import CaptureEngine
import ScreenMindCore
import SwiftUI

// MARK: - Click-Through Selection Border View

/// Transparent click-through border framing the scrolling capture region with the active theme's accent stroke.
final class ScrollCaptureBorderView: NSView {
    var borderColor: NSColor
    var borderWidth: CGFloat = 2.5
    var borderInset: CGFloat = 4.0

    init(frame: NSRect, borderColor: NSColor) {
        self.borderColor = borderColor
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor.clear.setFill()
        dirtyRect.fill()

        let rect = bounds.insetBy(dx: borderInset - borderWidth * 0.5, dy: borderInset - borderWidth * 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3)
        path.lineWidth = borderWidth
        borderColor.setStroke()
        path.stroke()

        let cornerLen: CGFloat = 12
        let cornerPath = NSBezierPath()
        cornerPath.lineWidth = borderWidth + 1.0
        cornerPath.lineCapStyle = .round

        cornerPath.move(to: NSPoint(x: rect.minX, y: rect.minY + cornerLen))
        cornerPath.line(to: NSPoint(x: rect.minX, y: rect.minY))
        cornerPath.line(to: NSPoint(x: rect.minX + cornerLen, y: rect.minY))

        cornerPath.move(to: NSPoint(x: rect.maxX - cornerLen, y: rect.minY))
        cornerPath.line(to: NSPoint(x: rect.maxX, y: rect.minY))
        cornerPath.line(to: NSPoint(x: rect.maxX, y: rect.minY + cornerLen))

        cornerPath.move(to: NSPoint(x: rect.minX, y: rect.maxY - cornerLen))
        cornerPath.line(to: NSPoint(x: rect.minX, y: rect.maxY))
        cornerPath.line(to: NSPoint(x: rect.minX + cornerLen, y: rect.maxY))

        cornerPath.move(to: NSPoint(x: rect.maxX - cornerLen, y: rect.maxY))
        cornerPath.line(to: NSPoint(x: rect.maxX, y: rect.maxY))
        cornerPath.line(to: NSPoint(x: rect.maxX, y: rect.maxY - cornerLen))

        borderColor.setStroke()
        cornerPath.stroke()
    }
}

// MARK: - Live Side Stitched Preview Strip

struct ScrollCaptureSidePreviewView: View {
    @ObservedObject var viewModel: ScrollCaptureViewModel
    let theme: AppTheme

    private var palette: ThemePalette { viewModel.palette }
    private var lang: AppLanguage { viewModel.language }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 6.5, height: 6.5)
                    Text(L10n.text("滚动截图预览", "Scroll Preview", language: lang))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(verbatim: viewModel.dimensionText)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.textSecondaryColor)
                        .lineLimit(1)
                }

                Text(viewModel.statusKind.localizedText(language: lang))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(statusTextColor)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            Rectangle()
                .fill(palette.subtleBorderColor)
                .frame(height: 1)

            ScrollViewReader { proxy in
                ScrollView(viewModel.direction == .vertical ? .vertical : .horizontal, showsIndicators: true) {
                    Group {
                        if viewModel.direction == .vertical {
                            VStack(spacing: 0) {
                                previewThumbnailBody
                                Color.clear.frame(height: 1).id("scroll-preview-end")
                            }
                        } else {
                            HStack(spacing: 0) {
                                previewThumbnailBody
                                Color.clear.frame(width: 1).id("scroll-preview-end")
                            }
                        }
                    }
                    .padding(8)
                    .themedSlimScrollbar(palette: palette)
                }
                .onChange(of: viewModel.previewVersion) { _, _ in
                    withAnimation(.easeOut(duration: 0.14)) {
                        proxy.scrollTo("scroll-preview-end", anchor: viewModel.direction == .vertical ? .bottom : .trailing)
                    }
                }
            }
        }
        .background(ThemeWindowBackdrop(theme: theme, palette: palette))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
        .preferredColorScheme(theme.swiftUIColorScheme)
    }

    @ViewBuilder
    private var previewThumbnailBody: some View {
        if let img = viewModel.previewImage {
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(
                    maxWidth: viewModel.direction == .vertical ? .infinity : nil,
                    maxHeight: viewModel.direction == .horizontal ? 140 : nil
                )
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(palette.subtleBorderColor, lineWidth: 0.75)
                )
        } else {
            VStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text(L10n.text("准备中…", "Starting…", language: lang))
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.textSecondaryColor)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
        }
    }

    private var statusDotColor: Color {
        switch viewModel.statusKind {
        case .autoScrolling, .scrolling:
            palette.accentPrimaryColor
        case .tooFast, .accessibilityNeeded:
            palette.statusWarningColor
        case .reachedBottom, .reachedMaxHeight:
            palette.statusSuccessColor
        case .ready, .paused:
            palette.textTertiaryColor
        }
    }

    private var statusTextColor: Color {
        switch viewModel.statusKind {
        case .tooFast, .accessibilityNeeded:
            palette.statusWarningColor
        case .reachedBottom, .reachedMaxHeight:
            palette.statusSuccessColor
        default:
            palette.textSecondaryColor
        }
    }
}

// MARK: - Bottom Compact Control & Result Action HUD (Matches Fig 4 & Fig 7)

struct ScrollCaptureHUDView: View {
    @ObservedObject var viewModel: ScrollCaptureViewModel
    let theme: AppTheme

    let onOpenLightbox: (CapturedImageAsset) -> Void
    let onOpenStudio: (CapturedImageAsset, LongImageStudioInitialTab) -> Void
    let onCopy: (CapturedImageAsset) -> Void
    let onSave: (CapturedImageAsset, ExportSaveMode?, ImageExportFormat) -> Void
    let onPin: (CapturedImageAsset) -> Void
    let onOCR: (CapturedImageAsset) -> Void
    let onAskAI: (CapturedImageAsset) -> Void
    let onCancel: () -> Void

    @State private var showIntervalPopover = false
    @State private var showSavePopover = false
    @State private var isPreviewThumbHovered = false

    private var palette: ThemePalette { viewModel.palette }
    private var lang: AppLanguage { viewModel.language }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(palette.textTertiaryColor.opacity(0.75))
                .frame(width: 14, height: 24)
                .darkTooltip(L10n.text("拖动移动位置", "Drag to move", language: lang), edge: .top)

            switch viewModel.phase {
            case .capturing:
                capturingControls
            case let .completed(asset):
                completedActionControls(asset: asset)
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .background(ThemeWindowBackdrop(theme: theme, palette: palette))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
        .preferredColorScheme(theme.swiftUIColorScheme)
    }

    // MARK: - Live Capturing HUD (Matches Fig 4)

    private var capturingControls: some View {
        HStack(spacing: 5) {
            // 1. Auto-scroll Play / Pause icon button
            ToolbarHoverIconTile(
                width: 28,
                height: 28,
                cornerRadius: 7,
                isActive: viewModel.isAutoScrolling,
                isDisabled: false,
                activeFill: palette.accentPrimaryColor,
                isDarkSurface: palette.isDarkSurface,
                action: { viewModel.toggleAutoScroll() }
            ) { _ in
                Image(systemName: viewModel.isAutoScrolling ? "pause.circle" : "play.circle")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(viewModel.isAutoScrolling ? palette.accentForegroundColor : palette.textPrimaryColor)
            }
            .darkTooltip(
                viewModel.isAutoScrolling
                    ? L10n.text("暂停自动滚动 (Space)", "Pause Auto Scroll (Space)", language: lang)
                    : L10n.text("自动滚动 (Space)", "Auto Scroll (Space)", language: lang),
                edge: .top
            )

            // 2. Auto-scroll interval pill (e.g. 200ms)
            Button {
                showIntervalPopover.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "timer")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(palette.textSecondaryColor)
                    Text(verbatim: "\(viewModel.autoScrollIntervalMs)ms")
                        .font(.system(size: 11.2, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.textPrimaryColor)
                        .fixedSize()
                }
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(palette.controlFillColor)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(showIntervalPopover ? palette.accentPrimaryColor : palette.cardBorderColor, lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .darkTooltip(L10n.text("自动滚动间隔", "Auto-Scroll Interval", language: lang), edge: .top)
            .compactPopover(isPresented: $showIntervalPopover, palette: palette, edge: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(ScrollCaptureViewModel.supportedIntervalsMs, id: \.self) { ms in
                        let selected = viewModel.autoScrollIntervalMs == ms
                        Button {
                            viewModel.setAutoScrollInterval(ms: ms)
                            showIntervalPopover = false
                        } label: {
                            HStack(spacing: 8) {
                                Text(verbatim: "\(ms)ms")
                                    .font(.system(size: 12, weight: selected ? .semibold : .regular, design: .monospaced))
                                    .foregroundStyle(selected ? palette.accentInkColor : palette.textPrimaryColor)
                                Spacer(minLength: 10)
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(palette.accentInkColor)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: CompactPopoverTokens.itemCornerRadius, style: .continuous)
                                    .fill(selected ? palette.accentPrimaryColor.opacity(palette.isDarkSurface ? 0.22 : 0.12) : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
                .frame(width: 112)
                .themedPopoverChrome(palette: palette)
            }

            // 3. "捕获界面" toggle checkbox
            Button {
                viewModel.setCaptureEnabled(!viewModel.isCaptureEnabled)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: viewModel.isCaptureEnabled ? "checkmark.square.fill" : "square")
                        .font(.system(size: 13))
                        .foregroundStyle(viewModel.isCaptureEnabled ? palette.accentPrimaryColor : palette.textSecondaryColor)
                    Text(L10n.text("捕获界面", "Capture", language: lang))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.textPrimaryColor)
                        .fixedSize()
                }
                .padding(.horizontal, 6)
                .frame(height: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .darkTooltip(L10n.text("开启或暂停画面捕获", "Enable or pause frame capture", language: lang), edge: .top)

            divider

            // 4. Direction toggle: Vertical vs Horizontal (left/right scrolling)
            ToolbarHoverIconTile(
                width: 28,
                height: 28,
                cornerRadius: 7,
                isActive: viewModel.direction == .vertical,
                isDisabled: false,
                activeFill: palette.accentPrimaryColor,
                isDarkSurface: palette.isDarkSurface,
                action: { viewModel.setDirection(.vertical) }
            ) { _ in
                Image(systemName: "arrow.up.and.down")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(viewModel.direction == .vertical ? palette.accentForegroundColor : palette.textPrimaryColor)
            }
            .darkTooltip(L10n.text("垂直滚动截图", "Vertical Scroll", language: lang), edge: .top)

            ToolbarHoverIconTile(
                width: 28,
                height: 28,
                cornerRadius: 7,
                isActive: viewModel.direction == .horizontal,
                isDisabled: false,
                activeFill: palette.accentPrimaryColor,
                isDarkSurface: palette.isDarkSurface,
                action: { viewModel.setDirection(.horizontal) }
            ) { _ in
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(viewModel.direction == .horizontal ? palette.accentForegroundColor : palette.textPrimaryColor)
            }
            .darkTooltip(L10n.text("水平滚动截图（向左滑动）", "Horizontal Scroll", language: lang), edge: .top)

            divider

            // 5. Reset + Direct Split / Edit Studio entries (Fig 4 right group)
            hudIconButton(
                symbol: "arrow.counterclockwise",
                tooltip: L10n.text("重置", "Reset", language: lang)
            ) {
                viewModel.resetCapture()
            }

            hudIconButton(
                symbol: "rectangle.split.2x1",
                tooltip: L10n.text("完成并分割图像", "Finish & Split Image", language: lang)
            ) {
                viewModel.finishCapture(openStudioTab: .split)
            }

            hudIconButton(
                symbol: "slider.horizontal.below.rectangle",
                tooltip: L10n.text("完成并编辑长图", "Finish & Edit Image", language: lang)
            ) {
                viewModel.finishCapture(openStudioTab: .edit)
            }

            divider

            // 6. Cancel & Finish
            hudIconButton(
                symbol: "xmark",
                tooltip: L10n.text("取消 (Esc)", "Cancel (Esc)", language: lang)
            ) {
                onCancel()
            }

            Button {
                viewModel.finishCapture()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11.5, weight: .bold))
                    Text(L10n.text("完成", "Done", language: lang))
                        .font(.system(size: 11.8, weight: .semibold))
                        .fixedSize()
                }
                .foregroundStyle(palette.accentForegroundColor)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(palette.accentPrimaryColor)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .darkTooltip(L10n.text("完成滚动截图 (↵)", "Finish Scrolling Capture (↵)", language: lang), edge: .top)
        }
    }

    // MARK: - Completed Result Action Bar

    private func completedActionControls(asset: CapturedImageAsset) -> some View {
        HStack(spacing: 5) {
            // Clickable thumbnail + dimension pill -> opens ImagePreviewLightboxController
            Button {
                onOpenLightbox(asset)
            } label: {
                HStack(spacing: 6) {
                    if let thumb = viewModel.previewImage {
                        Image(nsImage: thumb)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 22, height: 22)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .stroke(palette.cardBorderColor, lineWidth: 0.75)
                            )
                    } else {
                        Image(systemName: "photo")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondaryColor)
                    }
                    Text(verbatim: "\(asset.cgImage.width) × \(asset.cgImage.height)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.textPrimaryColor)
                        .lineLimit(1)
                        .fixedSize()
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(isPreviewThumbHovered ? palette.accentInkColor : palette.textTertiaryColor)
                }
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(isPreviewThumbHovered ? palette.cardHoverColor : palette.controlFillColor)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(palette.cardBorderColor, lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isPreviewThumbHovered = $0 }
            .darkTooltip(L10n.text("放大预览", "Preview Full Image", language: lang), edge: .top)

            divider

            // Unified Long Image Studio: Edit & Split
            hudIconButton(
                symbol: "slider.horizontal.below.rectangle",
                tooltip: L10n.text("图像编辑", "Edit Image", language: lang)
            ) {
                onOpenStudio(asset, .edit)
            }

            hudIconButton(
                symbol: "rectangle.split.2x1",
                tooltip: L10n.text("图像分割", "Split Image", language: lang)
            ) {
                onOpenStudio(asset, .split)
            }

            divider

            // Pin / OCR / Ask AI
            hudIconButton(
                symbol: "pin",
                tooltip: L10n.text("贴图到桌面", "Pin to Desktop", language: lang)
            ) {
                onPin(asset)
            }

            hudIconButton(
                symbol: "text.viewfinder",
                tooltip: L10n.text("OCR 与翻译", "OCR & Translate", language: lang)
            ) {
                onOCR(asset)
            }

            hudIconButton(
                symbol: "sparkles",
                tooltip: L10n.text("问 AI", "Ask AI", language: lang)
            ) {
                onAskAI(asset)
            }

            divider

            // Unified Scheme-3 Save Popover
            ToolbarHoverIconTile(
                width: 28,
                height: 28,
                cornerRadius: 7,
                isActive: showSavePopover,
                isDisabled: false,
                activeFill: palette.accentPrimaryColor,
                isDarkSurface: palette.isDarkSurface,
                action: { showSavePopover.toggle() }
            ) { _ in
                Image(systemName: "arrow.down.to.line")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(showSavePopover ? palette.accentForegroundColor : palette.textPrimaryColor)
            }
            .darkTooltip(L10n.text("保存图像", "Save Image", language: lang), edge: .top)
            .compactPopover(isPresented: $showSavePopover, palette: palette, edge: .top) {
                UnifiedExportPopoverView(
                    initialMode: viewModel.defaultSaveMode,
                    defaultDirectoryDisplay: viewModel.defaultSaveDisplayPath,
                    options: [
                        UnifiedExportOption(
                            id: "scroll-png",
                            symbol: "photo",
                            title: L10n.text("无损原图", "Lossless", language: lang),
                            extensionBadge: ".png"
                        ) { mode in
                            onSave(asset, mode, .png)
                        },
                        UnifiedExportOption(
                            id: "scroll-jpg",
                            symbol: "photo.stack",
                            title: L10n.text("压缩图片", "Compressed", language: lang),
                            extensionBadge: ".jpg"
                        ) { mode in
                            onSave(asset, mode, .jpeg)
                        }
                    ],
                    palette: palette,
                    language: lang
                ) {
                    showSavePopover = false
                }
            }

            // Copy primary button
            Button {
                onCopy(asset)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.accentForegroundColor)
                    Text(AppCopy.copy(lang))
                        .font(.system(size: 11.8, weight: .semibold))
                        .fixedSize()
                }
                .foregroundStyle(palette.accentForegroundColor)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(palette.accentPrimaryColor)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .darkTooltip(L10n.text("复制图像", "Copy Image", language: lang), edge: .top)

            hudIconButton(
                symbol: "xmark",
                tooltip: L10n.text("关闭 (Esc)", "Close (Esc)", language: lang)
            ) {
                onCancel()
            }
        }
    }

    private func hudIconButton(symbol: String, tooltip: String, action: @escaping () -> Void) -> some View {
        ToolbarHoverIconTile(
            width: 28,
            height: 28,
            cornerRadius: 7,
            isActive: false,
            isDisabled: false,
            activeFill: palette.accentPrimaryColor,
            isDarkSurface: palette.isDarkSurface,
            action: action
        ) { _ in
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(palette.textPrimaryColor)
        }
        .darkTooltip(tooltip, edge: .top)
    }

    private var divider: some View {
        Rectangle()
            .fill(palette.subtleBorderColor)
            .frame(width: 1, height: 16)
            .padding(.horizontal, 2)
    }
}
