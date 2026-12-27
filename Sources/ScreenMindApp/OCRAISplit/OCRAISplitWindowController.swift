import AppKit
import CaptureEngine
import OCREngine
import ScreenMindCore
import SwiftUI

/// Controls the 1:1 strictly equal-width dual-pane OCR / AI / Translation main window (`FR-01`).
@MainActor
final class OCRAISplitWindowController: NSObject, NSWindowDelegate {
    let viewModel: OCRAISplitViewModel
    private unowned let coordinator: AppCoordinator
    private let imagePreviewController: ImagePreviewLightboxController
    private var window: NSWindow?
    private var savedSplitFrameSize: NSSize = NSSize(width: 1080, height: 700)
    private var keyEventMonitor: Any?

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.viewModel = OCRAISplitViewModel(coordinator: coordinator)
        self.imagePreviewController = ImagePreviewLightboxController(settingsStore: coordinator.settingsStore)
        super.init()

        viewModel.onPinnedStateChanged = { [weak self] pinned in
            self?.window?.level = pinned ? .floating : .normal
        }
        viewModel.onInlineSettingsToggled = { [weak self] showingSettings in
            self?.animateWindowWidth(forInlineSettings: showingSettings)
        }
        viewModel.onRightPaneVisibilityChanged = { [weak self] visible in
            self?.animateWindowWidth(forRightPaneVisible: visible)
        }
        viewModel.onRequestPreviewOriginalImage = { [weak self] asset in
            guard let self else { return }
            self.coordinator.openLongImageStudio(
                asset: asset,
                initialTab: .edit,
                showRecaptureScrollButton: false,
                onConfirmEdit: { [weak self] edited, geometryChanged in
                    self?.viewModel.applyEditedOriginalImage(edited, rerunOCR: geometryChanged)
                }
            )
        }
    }

    private func removeKeyEventMonitor() {
        if let monitor = keyEventMonitor {
            NSEvent.removeMonitor(monitor)
            keyEventMonitor = nil
        }
    }

    func present(
        asset: CapturedImageAsset,
        ocrResult: OCRResult?,
        initialRightMode: SplitRightPaneMode = .aiChat,
        autoPrompt: String? = nil,
        focusComposer: Bool = false,
        prefilledMessages: [ChatDisplayMessage]? = nil,
        autoTriggerTranslation: Bool = false
    ) {
        viewModel.syncDefaultsFromSettings()
        viewModel.loadCaptureAndOCR(
            asset: asset,
            ocrResult: ocrResult,
            initialRightMode: initialRightMode,
            autoPrompt: autoPrompt,
            focusComposer: focusComposer,
            prefilledMessages: prefilledMessages
        )
        if autoTriggerTranslation && initialRightMode == .translation {
            viewModel.triggerTranslation()
        }
        imagePreviewController.updateAssetIfVisible(asset)
        showWindow()
    }

    func presentTextContext(
        text: String,
        sourceLabel: String,
        initialRightMode: SplitRightPaneMode,
        autoTriggerTranslation: Bool = false,
        focusComposer: Bool = false
    ) {
        viewModel.syncDefaultsFromSettings()
        viewModel.loadTextContext(
            text: text,
            sourceLabel: sourceLabel,
            initialRightMode: initialRightMode,
            autoTriggerTranslation: autoTriggerTranslation,
            focusComposer: focusComposer
        )
        showWindow()
    }

    func showWindow() {
        let win = ensureWindow()
        installLocalKeyboardShortcuts(for: win)
        win.level = viewModel.isWindowPinned ? .floating : .normal
        if win.isMiniaturized {
            win.deminiaturize(nil)
        }
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func restoreFromDockIfAvailable() -> Bool {
        guard let win = window else { return false }
        guard win.isMiniaturized || win.isVisible else { return false }
        installLocalKeyboardShortcuts(for: win)
        win.level = viewModel.isWindowPinned ? .floating : .normal
        if win.isMiniaturized {
            win.deminiaturize(nil)
        }
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    func updateMiniwindowIcon(_ image: NSImage) {
        window?.miniwindowImage = image
    }

    func closeWindow() {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        imagePreviewController.close()
        viewModel.stopAllTasks()
        removeKeyEventMonitor()
        window?.close()
    }

    private func ensureWindow() -> NSWindow {
        if let existing = window {
            return existing
        }

        let settings = coordinator.settingsStore.settings
        let width = settings.rememberWindowGeometry ? max(920, settings.splitWindowWidth) : 1080
        let height = settings.rememberWindowGeometry ? max(560, settings.splitWindowHeight) : 700
        savedSplitFrameSize = NSSize(width: width, height: height)

        let rootView = OCRAISplitRootView(
            viewModel: viewModel,
            coordinator: coordinator,
            settingsStore: coordinator.settingsStore
        )
        let hosting = NSHostingController(rootView: rootView)

        let created = NSWindow(contentViewController: hosting)
        created.title = L10n.text("识别结果", "OCR & AI Workbench", language: settings.language)
        created.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        created.titleVisibility = .hidden
        created.isMovableByWindowBackground = false
        ThemeWindowStyler.apply(theme: settings.theme, palette: settings.resolvedPalette, to: created, customTitlebar: true)
        created.setContentSize(NSSize(width: width, height: height))
        created.minSize = NSSize(width: 920, height: 560)
        created.center()
        created.isReleasedWhenClosed = false
        created.delegate = self
        self.window = created

        installLocalKeyboardShortcuts(for: created)
        return created
    }

    func applyThemeAppearance(_ theme: AppTheme, palette: ThemePalette? = nil) {
        let resolved = palette ?? coordinator.settingsStore.settings.resolvedPalette
        if let window {
            ThemeWindowStyler.apply(theme: theme, palette: resolved, to: window, customTitlebar: true)
        }
        imagePreviewController.applyThemeAppearance(theme, palette: resolved)
    }

    func applyLanguage(_ language: AppLanguage) {
        window?.title = L10n.text("识别结果", "OCR & AI Workbench", language: language)
        imagePreviewController.applyLanguage(language)
    }

    private func installLocalKeyboardShortcuts(for targetWindow: NSWindow) {
        guard keyEventMonitor == nil else { return }
        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak targetWindow] event in
            guard let self, let targetWindow, NSApp.keyWindow === targetWindow else { return event }
            if let textView = targetWindow.firstResponder as? NSTextView, textView.hasMarkedText() {
                return event
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            if flags == .command && chars == "f" && !self.viewModel.isShowingInlineSettings {
                withAnimation(.easeInOut(duration: 0.15)) {
                    self.viewModel.showFindDrawer = true
                }
                self.viewModel.findFocusTrigger &+= 1
                return nil
            }
            if flags == .command && chars == "," {
                self.viewModel.toggleInlineSettings()
                return nil
            }
            if flags == .command && chars == "i" && !self.viewModel.isShowingInlineSettings {
                self.viewModel.toggleRightPaneVisible()
                return nil
            }
            if event.keyCode == 53 { // Escape
                if CompactPopoverRegistry.shared.isAnyPresented {
                    CompactPopoverRegistry.shared.dismissTopmost()
                    return nil
                }
                if self.viewModel.isShowingInlineSettings {
                    self.viewModel.toggleInlineSettings()
                    return nil
                }
                if self.viewModel.showFindDrawer {
                    self.viewModel.findQuery = ""
                    withAnimation(.easeInOut(duration: 0.14)) {
                        self.viewModel.showFindDrawer = false
                    }
                    return nil
                }
            }
            return event
        }
    }

    private func animateWindowWidth(forRightPaneVisible visible: Bool) {
        guard let window, !viewModel.isShowingInlineSettings else { return }
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        window.minSize = NSSize(
            width: visible ? SplitPaneLayoutMath.expandedMinWidth : SplitPaneLayoutMath.collapsedLeftMinWidth,
            height: 560
        )
        // Maximize / Full-Screen Protection Lock (1:1 synced with Windows L3):
        // never shrink a zoomed or full-screen window when toggling the right pane.
        if window.isZoomed || window.styleMask.contains(.fullScreen) {
            return
        }
        if !visible {
            savedSplitFrameSize = window.frame.size
        }
        let visibleScreen = window.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let targetFrame = SplitPaneLayoutMath.frameForRightPaneToggle(
            currentFrame: window.frame,
            expanding: visible,
            splitRatio: viewModel.splitRatio,
            savedExpandedWidth: savedSplitFrameSize.width,
            visibleScreenFrame: visibleScreen
        )
        window.setFrame(targetFrame, display: true, animate: true)
    }

    private func animateWindowWidth(forInlineSettings showingSettings: Bool) {
        guard let window else { return }
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        let visibleScreen = window.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin = SplitPaneLayoutMath.screenEdgeMargin
        var frame = window.frame
        if showingSettings {
            if viewModel.isRightPaneVisible {
                savedSplitFrameSize = frame.size
            }
            let targetWidth = min(790, max(720, visibleScreen.width - margin * 2))
            let targetHeight = min(max(560, min(frame.height, 600)), max(520, visibleScreen.height - margin * 2))
            window.minSize = NSSize(width: 720, height: 520)
            let proposedX = frame.origin.x + (frame.width - targetWidth) / 2.0
            let proposedY = frame.origin.y + (frame.height - targetHeight) / 2.0
            let clampedX = min(max(proposedX, visibleScreen.minX + margin), max(visibleScreen.minX + margin, visibleScreen.maxX - margin - targetWidth))
            let clampedY = min(max(proposedY, visibleScreen.minY + margin), max(visibleScreen.minY + margin, visibleScreen.maxY - margin - targetHeight))
            frame = NSRect(x: clampedX.rounded(), y: clampedY.rounded(), width: targetWidth.rounded(), height: targetHeight.rounded())
            window.setFrame(frame, display: true, animate: true)
        } else {
            let expanded = viewModel.isRightPaneVisible
            let desiredWidth: CGFloat = expanded
                ? max(SplitPaneLayoutMath.expandedMinWidth, savedSplitFrameSize.width)
                : max(SplitPaneLayoutMath.collapsedLeftMinWidth, SplitPaneLayoutMath.leftPaneWidth(totalWidth: max(920, savedSplitFrameSize.width), ratio: viewModel.splitRatio))
            let targetWidth = min(desiredWidth, max(expanded ? SplitPaneLayoutMath.expandedMinWidth : SplitPaneLayoutMath.collapsedLeftMinWidth, visibleScreen.width - margin * 2))
            let targetHeight = min(max(560, savedSplitFrameSize.height), max(560, visibleScreen.height - margin * 2))
            window.minSize = NSSize(
                width: expanded ? SplitPaneLayoutMath.expandedMinWidth : SplitPaneLayoutMath.collapsedLeftMinWidth,
                height: 560
            )
            let proposedX = frame.origin.x + (frame.width - targetWidth) / 2.0
            let proposedY = frame.origin.y + (frame.height - targetHeight) / 2.0
            let clampedX = min(max(proposedX, visibleScreen.minX + margin), max(visibleScreen.minX + margin, visibleScreen.maxX - margin - targetWidth))
            let clampedY = min(max(proposedY, visibleScreen.minY + margin), max(visibleScreen.minY + margin, visibleScreen.maxY - margin - targetHeight))
            frame = NSRect(x: clampedX.rounded(), y: clampedY.rounded(), width: targetWidth.rounded(), height: targetHeight.rounded())
            window.setFrame(frame, display: true, animate: true)
        }
    }

    // MARK: - NSWindowDelegate

    func windowDidResize(_ notification: Notification) {
        guard let window, !viewModel.isShowingInlineSettings, viewModel.isRightPaneVisible else { return }
        let size = window.contentLayoutRect.size
        savedSplitFrameSize = window.frame.size
        if coordinator.settingsStore.settings.rememberWindowGeometry {
            coordinator.settingsStore.settings.splitWindowWidth = Double(size.width)
            coordinator.settingsStore.settings.splitWindowHeight = Double(size.height)
        }
    }

    func windowWillMiniaturize(_ notification: Notification) {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        if let win = window {
            coordinator.registerWindowMinimizedToDock(win)
        }
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        if let win = window {
            coordinator.registerWindowRestoredFromDock(win)
        }
    }

    func windowWillClose(_ notification: Notification) {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        imagePreviewController.close()
        removeKeyEventMonitor()
        viewModel.stopAllTasks()
        if let win = window {
            coordinator.registerWindowClosed(win)
        }
    }
}

/// Root SwiftUI shell for the 1:1 equal-split window with custom 44pt center-seam-locked titlebar.
struct OCRAISplitRootView: View {
    @ObservedObject var viewModel: OCRAISplitViewModel
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var dragStartRatio: Double?

    private var theme: AppTheme {
        settingsStore.settings.theme
    }

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var lang: AppLanguage {
        settingsStore.settings.language
    }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                unifiedTitlebar(totalWidth: geo.size.width)
                Rectangle()
                    .fill(palette.subtleBorderColor)
                    .frame(height: 1)

                if viewModel.isShowingInlineSettings {
                    SettingsWindowView(coordinator: coordinator, isEmbedded: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    splitWorkspace(totalWidth: geo.size.width)
                }
            }
        }
        .background(ThemeWindowBackdrop(theme: theme, palette: palette).ignoresSafeArea())
        .preferredColorScheme(theme.swiftUIColorScheme)
        .environment(\.locale, lang.locale)
        .tint(palette.accentPrimaryColor)
        .themedWindowSlimScrollbars(
            palette: palette,
            trigger: viewModel.rightMode.hashValue ^ viewModel.textViewMode.hashValue ^ (viewModel.isShowingInlineSettings ? 1024 : 0)
        )
        .ignoresSafeArea(.container, edges: .top)
    }

    // MARK: - Unified 44pt Titlebar (Pixel-Locked Center Seam)

    private func unifiedTitlebar(totalWidth: CGFloat) -> some View {
        let segmentedWidth: CGFloat = 196
        let centerX = SplitPaneLayoutMath.segmentedCenterX(
            totalWidth: totalWidth,
            ratio: viewModel.splitRatio,
            segmentedWidth: segmentedWidth,
            rightReservedWidth: 148
        )

        return ZStack {
            (palette.isGlass ? palette.paneAltTintColor : Color(hex: palette.bgWindowHex))

            // Left title area (leaves 76pt for native macOS traffic light buttons)
            HStack(spacing: 8) {
                Spacer().frame(width: 72)

                if viewModel.isShowingInlineSettings {
                    Button {
                        viewModel.toggleInlineSettings()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11, weight: .semibold))
                            Text(L10n.text("返回识别结果", "Back to OCR", language: lang))
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(palette.textPrimaryColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(palette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Text(L10n.text("偏好设置", "Settings", language: lang))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)
                        .glassTextShadow(palette)
                } else {
                    let iconTheme: AppTheme = settingsStore.settings.syncIconWithTheme ? theme : .appleMonochrome
                    Image(nsImage: BrandIcons.appIconImage(for: iconTheme, style: settingsStore.settings.logoStyle, size: 36))
                        .resizable()
                        .frame(width: 18, height: 18)
                        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))

                    Text(L10n.text("识别结果", "OCR Result", language: lang))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)
                        .glassTextShadow(palette)
                }

                Spacer()

                // Right unified window controls: ⚙️ (⌘,) · divider · [◫] (⌘I) · 📌 (Pin)
                // Hide redundant gear button while already viewing inline Settings.
                HStack(spacing: 6) {
                    if !viewModel.isShowingInlineSettings {
                        ThemedToolbarIconButton(
                            symbol: "gearshape",
                            palette: palette,
                            isActive: false,
                            size: 28,
                            iconFontSize: 13,
                            cornerRadius: 7
                        ) {
                            viewModel.toggleInlineSettings()
                        }
                        .darkTooltip(L10n.text("偏好设置 (⌘,)", "Settings (⌘,)", language: lang), edge: .bottom, alignment: .trailing)

                        Rectangle()
                            .fill(palette.subtleBorderColor)
                            .frame(width: 1, height: 15)
                            .padding(.horizontal, 1)

                        ThemedToolbarIconButton(
                            symbol: "sidebar.right",
                            palette: palette,
                            isActive: viewModel.isRightPaneVisible,
                            size: 28,
                            iconFontSize: 13,
                            cornerRadius: 7
                        ) {
                            viewModel.toggleRightPaneVisible()
                        }
                        .darkTooltip(
                            viewModel.isRightPaneVisible
                                ? L10n.text("收起右侧栏，仅保留左侧 OCR (⌘I)", "Collapse Right Pane (⌘I)", language: lang)
                                : L10n.text("展开右侧 AI 问答 / 翻译对照栏 (⌘I)", "Expand Right Pane (⌘I)", language: lang),
                            edge: .bottom,
                            alignment: .trailing
                        )
                    }

                    ThemedToolbarIconButton(
                        symbol: viewModel.isWindowPinned ? "pin.fill" : "pin",
                        palette: palette,
                        isActive: viewModel.isWindowPinned,
                        size: 28,
                        iconFontSize: 12.5,
                        cornerRadius: 7
                    ) {
                        viewModel.toggleWindowPinned()
                    }
                    .darkTooltip(
                        viewModel.isWindowPinned
                            ? L10n.text("取消窗口置顶", "Unpin Window", language: lang)
                            : L10n.text("窗口置顶悬浮", "Keep Window on Top", language: lang),
                        edge: .bottom,
                        alignment: .trailing
                    )
                }
                .padding(.trailing, 12)
            }

            // Center-seam pixel-locked segmented switch (`AI 问答 | 翻译对照`) shown when dual-pane expanded
            if !viewModel.isShowingInlineSettings && viewModel.isRightPaneVisible {
                modeSegmentedControl
                    .frame(width: segmentedWidth, height: 30)
                    .position(x: centerX, y: 22)
            }
        }
        .frame(height: 44)
    }

    private var modeSegmentedControl: some View {
        HStack(spacing: 0) {
            ForEach(SplitRightPaneMode.allCases) { mode in
                let selected = viewModel.rightMode == mode
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        viewModel.rightMode = mode
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mode.symbolName)
                            .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                        Text(mode.localizedTitle(for: lang))
                            .font(.system(size: 12.2, weight: selected ? .semibold : .regular))
                    }
                    .foregroundStyle(
                        selected ? palette.textPrimaryColor : palette.textSecondaryColor
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(selected ? palette.controlActiveColor : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .shadow(color: selected && !palette.isDarkSurface ? Color.black.opacity(0.06) : .clear, radius: 1.5, y: 0.5)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(palette.controlFillColor)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
    }

    // MARK: - Strict 1:1 Split Body + Draggable 5pt Divider

    @ViewBuilder
    private func splitWorkspace(totalWidth: CGFloat) -> some View {
        if !viewModel.isRightPaneVisible {
            LeftOCRWorkbenchView(viewModel: viewModel, settingsStore: settingsStore)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let leftWidth = SplitPaneLayoutMath.leftPaneWidth(totalWidth: totalWidth, ratio: viewModel.splitRatio)
            let rightWidth = max(0, totalWidth - leftWidth - SplitPaneLayoutMath.dividerWidth)

            HStack(spacing: 0) {
                LeftOCRWorkbenchView(viewModel: viewModel, settingsStore: settingsStore)
                    .frame(width: leftWidth)

                // Draggable 5pt vertical divider (32%–68%)
                ZStack {
                    palette.isGlass ? Color.clear : Color(hex: palette.bgPaneAltHex)
                    Rectangle()
                        .fill(palette.subtleBorderColor)
                        .frame(width: 1)
                }
                .frame(width: SplitPaneLayoutMath.dividerWidth)
                .contentShape(Rectangle())
                .hoverResizeLeftRightCursor()
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { value in
                            if dragStartRatio == nil {
                                dragStartRatio = viewModel.splitRatio
                            }
                            let start = dragStartRatio ?? viewModel.splitRatio
                            let usable = max(1, totalWidth - SplitPaneLayoutMath.dividerWidth)
                            let nextRatio = start + Double(value.translation.width / usable)
                            viewModel.persistSplitRatio(nextRatio, windowWidth: totalWidth)
                        }
                        .onEnded { _ in
                            dragStartRatio = nil
                        }
                )

                rightPaneSlot
                    .frame(width: rightWidth)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var rightPaneSlot: some View {
        switch viewModel.rightMode {
        case .aiChat:
            RightAIChatPaneView(viewModel: viewModel, settingsStore: settingsStore)
        case .translation:
            RightTranslationPaneView(viewModel: viewModel, settingsStore: settingsStore)
        }
    }
}
