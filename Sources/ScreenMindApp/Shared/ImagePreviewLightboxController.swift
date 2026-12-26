import AppKit
import CaptureEngine
import ScreenMindCore
import SwiftUI

/// Observable zoom/pan state for the floating original-screenshot preview lightbox.
@MainActor
final class ImagePreviewLightboxState: ObservableObject {
    @Published var asset: CapturedImageAsset
    @Published var nsImage: NSImage
    @Published var zoomScale: CGFloat = 1.0
    @Published var isFitMode: Bool = true
    @Published var panOffset: CGSize = .zero
    @Published var viewportSize: CGSize = .zero

    init(asset: CapturedImageAsset) {
        self.asset = asset
        self.nsImage = asset.makeNSImage()
    }

    var logicalImageSize: CGSize {
        let scale = max(1.0, asset.backingScaleFactor)
        return CGSize(
            width: max(1.0, asset.pixelSize.width / scale),
            height: max(1.0, asset.pixelSize.height / scale)
        )
    }

    var effectiveScale: CGFloat {
        if isFitMode {
            let canvas = usableCanvasSize
            return ImagePreviewZoomMath.fitScale(imageSize: logicalImageSize, viewportSize: canvas)
        }
        return ImagePreviewZoomMath.clampScale(zoomScale)
    }

    var usableCanvasSize: CGSize {
        CGSize(
            width: max(1.0, viewportSize.width - ImagePreviewZoomMath.canvasPadding * 2),
            height: max(1.0, viewportSize.height - ImagePreviewZoomMath.canvasPadding * 2)
        )
    }

    var scaledImageSize: CGSize {
        let scale = effectiveScale
        return CGSize(
            width: logicalImageSize.width * scale,
            height: logicalImageSize.height * scale
        )
    }

    var canPan: Bool {
        let scaled = scaledImageSize
        let canvas = usableCanvasSize
        return scaled.width > canvas.width + 1 || scaled.height > canvas.height + 1
    }

    var zoomPercentageText: String {
        "\(Int(round(effectiveScale * 100)))%"
    }

    func updateAsset(_ newAsset: CapturedImageAsset) {
        asset = newAsset
        nsImage = newAsset.makeNSImage()
        resetToFit()
    }

    func resetToFit() {
        isFitMode = true
        zoomScale = effectiveScale
        panOffset = .zero
    }

    func setActualSize() {
        isFitMode = false
        zoomScale = 1.0
        panOffset = ImagePreviewZoomMath.clampPanOffset(.zero, scaledImageSize: scaledImageSize, viewportSize: usableCanvasSize)
    }

    func stepZoom(zoomIn: Bool) {
        let current = effectiveScale
        let next = ImagePreviewZoomMath.steppedScale(from: current, zoomIn: zoomIn)
        applyManualScale(next)
    }

    func applyManualScale(_ scale: CGFloat) {
        isFitMode = false
        zoomScale = ImagePreviewZoomMath.clampScale(scale)
        panOffset = ImagePreviewZoomMath.clampPanOffset(panOffset, scaledImageSize: scaledImageSize, viewportSize: usableCanvasSize)
    }

    func toggleDoubleClickZoom() {
        let fit = ImagePreviewZoomMath.fitScale(imageSize: logicalImageSize, viewportSize: usableCanvasSize)
        if isFitMode || abs(effectiveScale - fit) < 0.04 {
            // If image was scaled down to fit, jump to 100%; if already at 100%, zoom to 200%.
            let target: CGFloat = fit < 0.92 ? 1.0 : 2.0
            applyManualScale(target)
        } else {
            resetToFit()
        }
    }

    func clampCurrentPanOffset() {
        if isFitMode {
            panOffset = .zero
            return
        }
        panOffset = ImagePreviewZoomMath.clampPanOffset(
            panOffset,
            scaledImageSize: scaledImageSize,
            viewportSize: usableCanvasSize
        )
    }
}

/// Manages a reusable, theme-aware floating lightbox window for inspecting original OCR screenshots at full clarity.
@MainActor
final class ImagePreviewLightboxController: NSObject, NSWindowDelegate {
    private let settingsStore: SettingsStore
    private var panel: NSPanel?
    private var state: ImagePreviewLightboxState?
    private var localKeyMonitor: Any?
    private var localScrollMonitor: Any?

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
        super.init()
    }

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func present(asset: CapturedImageAsset, anchorWindow: NSWindow?) {
        let settings = settingsStore.settings
        let screen = anchorWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let targetFrame = ImagePreviewZoomMath.initialWindowFrame(
            imagePixelSize: asset.pixelSize,
            backingScale: asset.backingScaleFactor,
            visibleScreenFrame: visibleFrame,
            anchorFrame: anchorWindow?.frame
        )

        if let existingPanel = panel, let existingState = state {
            existingState.updateAsset(asset)
            existingPanel.title = L10n.text("原图预览", "Original Image Preview", language: settings.language)
            ThemeWindowStyler.apply(
                theme: settings.theme,
                palette: settings.resolvedPalette,
                to: existingPanel,
                customTitlebar: true
            )
            existingPanel.setFrame(targetFrame, display: true, animate: existingPanel.isVisible)
            existingPanel.level = (anchorWindow?.level == .floating) ? .floating : .normal
            installLocalMonitors(for: existingPanel)
            existingPanel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let lightboxState = ImagePreviewLightboxState(asset: asset)
        self.state = lightboxState

        let rootView = ImagePreviewLightboxView(
            state: lightboxState,
            settingsStore: settingsStore,
            onCopyImage: { [weak self] in
                self?.copyCurrentImage()
            },
            onClose: { [weak self] in
                self?.close()
            }
        )
        let hosting = NSHostingController(rootView: rootView)

        let created = NSPanel(
            contentRect: targetFrame,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        created.contentViewController = hosting
        created.title = L10n.text("原图预览", "Original Image Preview", language: settings.language)
        created.titleVisibility = .hidden
        created.isMovableByWindowBackground = false
        created.minSize = ImagePreviewZoomMath.minWindowSize
        created.isFloatingPanel = false
        created.hidesOnDeactivate = false
        created.isReleasedWhenClosed = false
        created.level = (anchorWindow?.level == .floating) ? .floating : .normal
        created.delegate = self

        ThemeWindowStyler.apply(
            theme: settings.theme,
            palette: settings.resolvedPalette,
            to: created,
            customTitlebar: true
        )
        created.setFrame(targetFrame, display: true)
        self.panel = created

        installLocalMonitors(for: created)
        created.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func updateAssetIfVisible(_ asset: CapturedImageAsset) {
        guard isVisible, let state else { return }
        state.updateAsset(asset)
    }

    func applyThemeAppearance(_ theme: AppTheme, palette: ThemePalette) {
        guard let panel else { return }
        ThemeWindowStyler.apply(theme: theme, palette: palette, to: panel, customTitlebar: true)
    }

    func applyLanguage(_ language: AppLanguage) {
        panel?.title = L10n.text("原图预览", "Original Image Preview", language: language)
    }

    func close() {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        removeLocalMonitors()
        panel?.close()
    }

    func windowWillClose(_ notification: Notification) {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        removeLocalMonitors()
    }

    private func copyCurrentImage() {
        guard let state else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([state.nsImage])
        if let pngData = state.asset.pngData() {
            pasteboard.setData(pngData, forType: .png)
        }
        let settings = settingsStore.settings
        ToastHUD.shared.show(
            L10n.text("已复制原始截图", "Original screenshot copied", language: settings.language),
            systemImage: "doc.on.doc",
            palette: settings.resolvedPalette
        )
    }

    private func installLocalMonitors(for targetPanel: NSPanel) {
        if localKeyMonitor == nil {
            localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak targetPanel] event in
                guard let self, let targetPanel, NSApp.keyWindow === targetPanel else { return event }
                let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

                // Esc or Space closes lightbox immediately
                if event.keyCode == 53 || (flags.isEmpty && event.keyCode == 49) {
                    self.close()
                    return nil
                }
                if flags == .command {
                    if chars == "=" || chars == "+" {
                        self.state?.stepZoom(zoomIn: true)
                        return nil
                    }
                    if chars == "-" {
                        self.state?.stepZoom(zoomIn: false)
                        return nil
                    }
                    if chars == "0" {
                        self.state?.resetToFit()
                        return nil
                    }
                    if chars == "1" {
                        self.state?.setActualSize()
                        return nil
                    }
                    if chars == "c" {
                        self.copyCurrentImage()
                        return nil
                    }
                    if chars == "w" {
                        self.close()
                        return nil
                    }
                }
                return event
            }
        }

        if localScrollMonitor == nil {
            localScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self, weak targetPanel] event in
                guard let self, let targetPanel, targetPanel.isVisible, event.window === targetPanel else {
                    return event
                }
                guard let state = self.state else { return event }
                let delta = event.scrollingDeltaY
                guard abs(delta) > 0.01 else { return event }
                let locY = event.locationInWindow.y
                let winHeight = targetPanel.contentLayoutRect.height
                let isOverChrome = CompactPopoverRegistry.shared.isAnyPresented
                    || locY > (winHeight - 44)
                    || locY < 56
                let action = ScrollWheelRouter.route(
                    isOverPassthroughRegion: isOverChrome,
                    commandPressed: event.modifierFlags.contains(.command),
                    hasActiveAnnotationTool: false,
                    hasSelectedAnnotation: false,
                    supportsCanvasZoom: true
                )
                guard action == .zoomCanvas else { return event }
                let factor: CGFloat = event.hasPreciseScrollingDeltas
                    ? (1.0 + max(-0.25, min(0.25, delta * 0.01)))
                    : (delta > 0 ? 1.12 : (1.0 / 1.12))
                state.applyManualScale(state.effectiveScale * factor)
                return nil
            }
        }
    }

    private func removeLocalMonitors() {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
        if let monitor = localScrollMonitor {
            NSEvent.removeMonitor(monitor)
            localScrollMonitor = nil
        }
    }
}

// MARK: - SwiftUI Lightbox View

private struct ImagePreviewLightboxView: View {
    @ObservedObject var state: ImagePreviewLightboxState
    @ObservedObject var settingsStore: SettingsStore
    let onCopyImage: () -> Void
    let onClose: () -> Void

    @State private var dragStartOffset: CGSize?
    @State private var pinchBaseScale: CGFloat?

    private var theme: AppTheme {
        settingsStore.settings.theme
    }

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var lang: AppLanguage {
        settingsStore.settings.language
    }

    private func t(_ zh: String, _ en: String) -> String {
        L10n.text(zh, en, language: lang)
    }

    var body: some View {
        VStack(spacing: 0) {
            topToolbar

            Rectangle()
                .fill(palette.subtleBorderColor)
                .frame(height: 1)

            zoomableCanvas
        }
        .background(ThemeWindowBackdrop(theme: theme, palette: palette).ignoresSafeArea())
        .preferredColorScheme(theme.swiftUIColorScheme)
        .environment(\.locale, lang.locale)
        .tint(palette.accentPrimaryColor)
        .ignoresSafeArea(.container, edges: .top)
    }

    private var topToolbar: some View {
        HStack(spacing: 10) {
            // Clear traffic lights
            Spacer().frame(width: 68)

            HStack(spacing: 6) {
                Image(systemName: "photo")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textSecondaryColor)
                Text(
                    t(
                        "原始截图（\(Int(state.asset.pixelSize.width)) × \(Int(state.asset.pixelSize.height)) px）",
                        "Original Capture (\(Int(state.asset.pixelSize.width)) × \(Int(state.asset.pixelSize.height)) px)"
                    )
                )
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.textPrimaryColor)
                .lineLimit(1)
            }

            Spacer()

            // Zoom control capsule
            HStack(spacing: 4) {
                ThemedToolbarIconButton(
                    symbol: "minus.magnifyingglass",
                    palette: palette,
                    isDisabled: state.effectiveScale <= ImagePreviewZoomMath.minScale + 0.01,
                    size: 26,
                    iconFontSize: 12
                ) {
                    withAnimation(.easeOut(duration: 0.14)) {
                        state.stepZoom(zoomIn: false)
                    }
                }
                .darkTooltip(t("缩小 (⌘-)", "Zoom Out (⌘-)"), edge: .bottom)

                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        state.toggleDoubleClickZoom()
                    }
                } label: {
                    Text(state.zoomPercentageText)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.textPrimaryColor)
                        .frame(minWidth: 46, minHeight: 24)
                        .background(palette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .darkTooltip(t("点击在适应窗口与原尺寸间切换", "Toggle Fit / Actual Size"), edge: .bottom)

                ThemedToolbarIconButton(
                    symbol: "plus.magnifyingglass",
                    palette: palette,
                    isDisabled: state.effectiveScale >= ImagePreviewZoomMath.maxScale - 0.01,
                    size: 26,
                    iconFontSize: 12
                ) {
                    withAnimation(.easeOut(duration: 0.14)) {
                        state.stepZoom(zoomIn: true)
                    }
                }
                .darkTooltip(t("放大 (⌘+)", "Zoom In (⌘+)"), edge: .bottom)

                Rectangle()
                    .fill(palette.subtleBorderColor)
                    .frame(width: 1, height: 14)
                    .padding(.horizontal, 2)

                ThemedToolbarIconButton(
                    symbol: "arrow.up.left.and.down.right.magnifyingglass",
                    palette: palette,
                    isActive: state.isFitMode,
                    size: 26,
                    iconFontSize: 12
                ) {
                    withAnimation(.easeOut(duration: 0.16)) {
                        state.resetToFit()
                    }
                }
                .darkTooltip(t("适应窗口 (⌘0)", "Fit to Window (⌘0)"), edge: .bottom)

                ThemedToolbarIconButton(
                    symbol: "1.magnifyingglass",
                    palette: palette,
                    isActive: !state.isFitMode && abs(state.effectiveScale - 1.0) < 0.02,
                    size: 26,
                    iconFontSize: 12
                ) {
                    withAnimation(.easeOut(duration: 0.16)) {
                        state.setActualSize()
                    }
                }
                .darkTooltip(t("原始 100% 尺寸 (⌘1)", "Actual Size 100% (⌘1)"), edge: .bottom)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(palette.cardSurfaceColor)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(palette.cardBorderColor, lineWidth: 1)
            )

            Spacer()

            HStack(spacing: 4) {
                ThemedToolbarIconButton(
                    symbol: "doc.on.doc",
                    palette: palette,
                    size: 26,
                    iconFontSize: 12
                ) {
                    onCopyImage()
                }
                .darkTooltip(t("复制原始截图 (⌘C)", "Copy Original Image (⌘C)"), edge: .bottom)

                ThemedToolbarIconButton(
                    symbol: "xmark",
                    palette: palette,
                    size: 26,
                    iconFontSize: 11.5
                ) {
                    onClose()
                }
                .darkTooltip(t("关闭预览 (Esc / 空格)", "Close Preview (Esc / Space)"), edge: .bottom)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: ImagePreviewZoomMath.chromeTopHeight)
        .background(palette.isGlass ? Color.clear : Color(hex: palette.bgWindowHex))
    }

    private var zoomableCanvas: some View {
        GeometryReader { proxy in
            let scaled = state.scaledImageSize
            ZStack {
                Color.clear
                    .contentShape(Rectangle())

                Image(nsImage: state.nsImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: scaled.width, height: scaled.height)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(palette.cardBorderColor, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(palette.isDarkSurface ? 0.35 : 0.12), radius: 14, y: 4)
                    .offset(state.panOffset)
                    .onTapGesture(count: 2) {
                        withAnimation(.easeOut(duration: 0.18)) {
                            state.toggleDoubleClickZoom()
                        }
                    }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .contentShape(Rectangle())
            .gesture(panGesture)
            .simultaneousGesture(magnificationGesture)
            .onAppear {
                state.viewportSize = proxy.size
                state.clampCurrentPanOffset()
            }
            .onChange(of: proxy.size) { _, newSize in
                state.viewportSize = newSize
                state.clampCurrentPanOffset()
            }
            .overlay(alignment: .bottom) {
                Text(
                    t(
                        "滚轮或双指缩放 · 双击切换原寸 · 放大后可拖拽平移 · Esc / 空格关闭",
                        "Scroll or pinch to zoom · Double-click for 100% · Drag to pan · Esc / Space to close"
                    )
                )
                .font(.system(size: 10.5))
                .foregroundStyle(palette.textSecondaryColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(palette.cardSurfaceColor.opacity(0.92))
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(palette.cardBorderColor, lineWidth: 1)
                )
                .padding(.bottom, 10)
                .allowsHitTesting(false)
            }
        }
        .background(palette.isGlass ? Color.clear : Color(hex: palette.bgPaneAltHex))
    }

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                guard state.canPan else { return }
                if dragStartOffset == nil {
                    dragStartOffset = state.panOffset
                }
                let base = dragStartOffset ?? .zero
                let proposed = CGSize(
                    width: base.width + value.translation.width,
                    height: base.height + value.translation.height
                )
                state.panOffset = ImagePreviewZoomMath.clampPanOffset(
                    proposed,
                    scaledImageSize: state.scaledImageSize,
                    viewportSize: state.usableCanvasSize
                )
            }
            .onEnded { _ in
                dragStartOffset = nil
            }
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                if pinchBaseScale == nil {
                    pinchBaseScale = state.effectiveScale
                }
                let base = pinchBaseScale ?? 1.0
                state.applyManualScale(base * value)
            }
            .onEnded { _ in
                pinchBaseScale = nil
            }
    }
}
