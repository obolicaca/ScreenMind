import AppKit
import RecorderEngine
import ScreenMindCore
import SwiftUI

/// Controls the Stage 3 strict 1:1 equal-width Recording Playback, Stitching & Export Studio (`FR-03`).
/// Reuses `SplitPaneLayoutMath` to keep the titlebar's `转为 GIF 动图 | 导出视频 (MP4 / MOV)`
/// segmented switch center seam pixel-locked to the vertical divider below.
@MainActor
final class RecordingStudioWindowController: NSObject, NSWindowDelegate {
    let viewModel: RecordingStudioViewModel
    private unowned let coordinator: AppCoordinator
    private var window: NSWindow?
    private var keyEventMonitor: Any?

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.viewModel = RecordingStudioViewModel(coordinator: coordinator)
        super.init()

        viewModel.onPinnedStateChanged = { [weak self] pinned in
            self?.window?.level = pinned ? .floating : .normal
        }
    }

    func present(clip: RecordedClipInfo) {
        viewModel.syncDefaultsFromSettings()
        viewModel.loadClip(clip)
        let win = ensureWindow()
        installLocalKeyboardShortcuts(for: win)
        win.level = viewModel.isWindowPinned ? .floating : .normal
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func closeWindow() {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        viewModel.stopPlayback()
        removeKeyEventMonitor()
        window?.close()
    }

    func shutdown() {
        closeWindow()
        viewModel.teardownPlayer()
    }

    private func ensureWindow() -> NSWindow {
        if let existing = window {
            return existing
        }

        let rootView = RecordingStudioRootView(
            viewModel: viewModel,
            coordinator: coordinator,
            settingsStore: coordinator.settingsStore
        )
        let hosting = NSHostingController(rootView: rootView)

        let created = NSWindow(contentViewController: hosting)
        created.title = L10n.text("录屏回放与导出", "Recording Studio", language: coordinator.settingsStore.settings.language)
        created.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        created.titleVisibility = .hidden
        created.isMovableByWindowBackground = false
        let settings = coordinator.settingsStore.settings
        ThemeWindowStyler.apply(theme: settings.theme, palette: settings.resolvedPalette, to: created, customTitlebar: true)
        created.setContentSize(NSSize(width: 1120, height: 680))
        created.minSize = NSSize(width: 960, height: 580)
        created.center()
        created.isReleasedWhenClosed = false
        created.delegate = self
        self.window = created

        installLocalKeyboardShortcuts(for: created)
        return created
    }

    func applyThemeAppearance(_ theme: AppTheme, palette: ThemePalette? = nil) {
        if let window {
            ThemeWindowStyler.apply(theme: theme, palette: palette ?? coordinator.settingsStore.settings.resolvedPalette, to: window, customTitlebar: true)
        }
    }

    func applyLanguage(_ language: AppLanguage) {
        window?.title = L10n.text("录屏回放与导出", "Recording Studio", language: language)
    }

    private func installLocalKeyboardShortcuts(for targetWindow: NSWindow) {
        guard keyEventMonitor == nil else { return }
        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak targetWindow] event in
            guard let self, let targetWindow, NSApp.keyWindow === targetWindow else { return event }

            // IME safety: never swallow keys while an input method is composing marked text
            if let textView = targetWindow.firstResponder as? NSTextView, textView.hasMarkedText() {
                return event
            }
            if targetWindow.firstResponder is NSTextView {
                return event
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            if flags == .command && chars == "," {
                self.viewModel.onRequestOpenSettings?()
                return nil
            }

            if event.keyCode == 53 { // Escape
                if ToolbarPopupMenuHelper.isPresented {
                    ToolbarPopupMenuHelper.dismiss()
                    return nil
                }
                if CompactPopoverRegistry.shared.isAnyPresented {
                    CompactPopoverRegistry.shared.dismissTopmost()
                    return nil
                }
                if self.viewModel.isShowingFullscreenCinema {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        self.viewModel.isShowingFullscreenCinema = false
                    }
                    return nil
                }
                if self.viewModel.isShowingDeletePopover {
                    self.viewModel.isShowingDeletePopover = false
                    return nil
                }
                return event
            }

            if flags.isEmpty {
                switch event.keyCode {
                case 49: // Space -> Play / Pause
                    self.viewModel.togglePlayPause()
                    return nil
                case 51, 117: // Backspace / Forward Delete -> Exclude/Restore selected segment
                    if !self.viewModel.isShowingFullscreenCinema {
                        self.viewModel.excludeOrRestoreSelectedSegment()
                        return nil
                    }
                default:
                    if chars == "s" && !self.viewModel.isShowingFullscreenCinema {
                        self.viewModel.splitAtPlayhead()
                        return nil
                    }
                    if chars == "f" {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            self.viewModel.isShowingFullscreenCinema.toggle()
                        }
                        return nil
                    }
                }
            }

            return event
        }
    }

    private func removeKeyEventMonitor() {
        if let monitor = keyEventMonitor {
            NSEvent.removeMonitor(monitor)
            keyEventMonitor = nil
        }
    }

    func windowWillClose(_ notification: Notification) {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        ToolbarPopupMenuHelper.dismiss()
        removeKeyEventMonitor()
        viewModel.cancelActiveExport()
        viewModel.stopPlayback()
    }
}

// MARK: - Root 1:1 Equal-Split View with Pixel-Locked Titlebar Center Seam

private struct RecordingStudioRootView: View {
    @ObservedObject var viewModel: RecordingStudioViewModel
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    private var theme: AppTheme { settingsStore.settings.theme }
    private var palette: ThemePalette { settingsStore.settings.resolvedPalette }
    private var lang: AppLanguage { settingsStore.settings.language }

    var body: some View {
        ZStack {
            GeometryReader { geo in
                VStack(spacing: 0) {
                    unifiedTitlebar(totalWidth: geo.size.width)
                    Rectangle().fill(palette.subtleBorderColor).frame(height: 1)
                    splitWorkspace(totalWidth: geo.size.width)
                }
            }
            .background(ThemeWindowBackdrop(theme: theme, palette: palette).ignoresSafeArea())
            .preferredColorScheme(theme.swiftUIColorScheme)
            .environment(\.locale, lang.locale)
            .tint(palette.accentPrimaryColor)
            .themedWindowSlimScrollbars(palette: palette)
            .ignoresSafeArea(.container, edges: .top)

            if viewModel.isShowingFullscreenCinema {
                RecordingFullscreenCinemaOverlay(
                    viewModel: viewModel,
                    palette: palette,
                    lang: lang
                )
                .transition(.opacity)
            }
        }
    }

    private func unifiedTitlebar(totalWidth: CGFloat) -> some View {
        let segmentedWidth: CGFloat = lang == .en ? 296 : 316
        let centerX = SplitPaneLayoutMath.segmentedCenterX(
            totalWidth: totalWidth,
            ratio: viewModel.splitRatio,
            segmentedWidth: segmentedWidth,
            leftReservedWidth: 348,
            rightReservedWidth: 96
        )
        let maxLeftContentWidth = max(120, centerX - segmentedWidth / 2.0 - 82)

        return ZStack {
            (palette.isGlass ? palette.paneAltTintColor : Color(hex: palette.bgWindowHex))

            HStack(spacing: 8) {
                Spacer().frame(width: 72)

                HStack(spacing: 7) {
                    let iconTheme: AppTheme = settingsStore.settings.syncIconWithTheme ? theme : .appleMonochrome
                    Image(nsImage: BrandIcons.appIconImage(for: iconTheme, style: settingsStore.settings.logoStyle, size: 36))
                        .resizable()
                        .frame(width: 18, height: 18)
                        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))

                    Text(L10n.text("录屏回放与导出", "Recording Studio", language: lang))
                        .font(.system(size: 13.2, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .glassTextShadow(palette)

                    if let clip = viewModel.clip {
                        let w = Int(clip.pixelSize.width)
                        let h = Int(clip.pixelSize.height)
                        Text(verbatim: "\(w)×\(h) · \(clip.framesPerSecond)fps")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(palette.textSecondaryColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: maxLeftContentWidth, alignment: .leading)

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    ThemedToolbarIconButton(
                        symbol: "gearshape",
                        palette: palette,
                        size: 28,
                        iconFontSize: 13,
                        cornerRadius: 7
                    ) {
                        viewModel.onRequestOpenSettings?()
                    }
                    .darkTooltip(L10n.text("偏好设置 (⌘,)", "Settings (⌘,)", language: lang), edge: .bottom, alignment: .trailing)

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

            // Center-seam pixel-locked segmented switch (`转为 GIF 动图 | 导出视频 (MP4 / MOV)`)
            modeSegmentedControl
                .frame(width: segmentedWidth, height: 30)
                .position(x: centerX, y: 22)
        }
        .frame(height: 44)
    }

    private var modeSegmentedControl: some View {
        HStack(spacing: 0) {
            ForEach(RecordingStudioMode.allCases) { mode in
                let selected = viewModel.studioMode == mode
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        viewModel.studioMode = mode
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mode == .gif ? "photo.on.rectangle" : "video")
                            .font(.system(size: 11, weight: .medium))
                        Text(mode.localizedTitle(for: lang))
                            .font(.system(size: 11.8, weight: selected ? .semibold : .medium))
                    }
                    .foregroundStyle(
                        selected
                            ? palette.textPrimaryColor
                            : palette.textSecondaryColor
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        selected
                            ? palette.controlActiveColor
                            : Color.clear
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(selected ? palette.cardBorderColor : Color.clear, lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .padding(2)
            }
        }
        .background(palette.controlFillColor)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
    }

    private func splitWorkspace(totalWidth: CGFloat) -> some View {
        // Strict 50% / 50% equal-width split matching FR-03.1 & titlebar center seam
        let leftWidth = SplitPaneLayoutMath.leftPaneWidth(totalWidth: totalWidth, ratio: SplitPaneLayoutMath.defaultRatio)
        let rightWidth = max(340, totalWidth - leftWidth - SplitPaneLayoutMath.dividerWidth)

        return HStack(spacing: 0) {
            RecordingPlayerPaneView(
                viewModel: viewModel,
                palette: palette,
                lang: lang
            )
            .frame(width: leftWidth)

            ZStack {
                palette.isGlass ? Color.clear : Color(hex: palette.bgCanvasHex)
                Rectangle()
                    .fill(palette.subtleBorderColor)
                    .frame(width: 1)
            }
            .frame(width: SplitPaneLayoutMath.dividerWidth)

            RecordingExportPaneView(
                viewModel: viewModel,
                coordinator: coordinator,
                settingsStore: settingsStore
            )
            .frame(width: rightWidth)
        }
    }
}
