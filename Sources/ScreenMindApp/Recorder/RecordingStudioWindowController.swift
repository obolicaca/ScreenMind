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
        created.title = "录屏回放与导出"
        created.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        created.titleVisibility = .hidden
        created.titlebarAppearsTransparent = true
        created.isMovableByWindowBackground = false
        created.setContentSize(NSSize(width: 1120, height: 680))
        created.minSize = NSSize(width: 960, height: 580)
        created.center()
        created.isReleasedWhenClosed = false
        created.delegate = self
        self.window = created

        installLocalKeyboardShortcuts(for: created)
        return created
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
        viewModel.stopPlayback()
    }
}

// MARK: - Root 1:1 Equal-Split View with Pixel-Locked Titlebar Center Seam

private struct RecordingStudioRootView: View {
    @ObservedObject var viewModel: RecordingStudioViewModel
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var dragStartRatio: Double?

    private var palette: ThemePalette { settingsStore.settings.theme.palette }
    private var lang: AppLanguage { settingsStore.settings.language }

    var body: some View {
        ZStack {
            GeometryReader { geo in
                VStack(spacing: 0) {
                    unifiedTitlebar(totalWidth: geo.size.width)
                    Divider()
                    splitWorkspace(totalWidth: geo.size.width)
                }
            }
            .background(Color(hex: palette.bgWindowHex))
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
        let segmentedWidth: CGFloat = 296
        let centerX = SplitPaneLayoutMath.segmentedCenterX(
            totalWidth: totalWidth,
            ratio: viewModel.splitRatio,
            segmentedWidth: segmentedWidth,
            leftReservedWidth: 255,
            rightReservedWidth: 96
        )

        return ZStack {
            Color(hex: palette.bgWindowHex)

            HStack(spacing: 8) {
                Spacer().frame(width: 72)

                Text(L10n.text("录屏回放与导出", "Recording Studio", language: lang))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))

                if let clip = viewModel.clip {
                    Text("\(Int(clip.pixelSize.width))×\(Int(clip.pixelSize.height)) · \(clip.framesPerSecond)fps")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(Color(hex: palette.bgCanvasHex))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }

                Spacer()

                HStack(spacing: 6) {
                    Button {
                        viewModel.onRequestOpenSettings?()
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex).opacity(0.8))
                            .frame(width: 28, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .darkTooltip(L10n.text("偏好设置 (⌘,)", "Settings (⌘,)", language: lang), edge: .bottom, alignment: .trailing)

                    Button {
                        viewModel.toggleWindowPinned()
                    } label: {
                        Image(systemName: viewModel.isWindowPinned ? "pin.fill" : "pin")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(
                                viewModel.isWindowPinned
                                    ? Color(hex: palette.accentPrimaryHex)
                                    : Color(hex: palette.textPrimaryHex).opacity(0.8)
                            )
                            .frame(width: 28, height: 28)
                            .background(viewModel.isWindowPinned ? Color(hex: palette.accentSoftHex) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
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
                    Text(mode.localizedTitle(for: lang))
                        .font(.system(size: 11.8, weight: selected ? .semibold : .medium))
                        .foregroundStyle(
                            selected
                                ? Color(hex: palette.textPrimaryHex)
                                : Color(hex: palette.textSecondaryHex)
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(
                            selected
                                ? Color(hex: palette.bgWindowHex)
                                : Color.clear
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(2)
            }
        }
        .background(Color(hex: palette.bgCanvasHex))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    private func splitWorkspace(totalWidth: CGFloat) -> some View {
        let leftWidth = SplitPaneLayoutMath.leftPaneWidth(totalWidth: totalWidth, ratio: viewModel.splitRatio)
        let rightWidth = max(340, totalWidth - leftWidth - SplitPaneLayoutMath.dividerWidth)

        return HStack(spacing: 0) {
            RecordingPlayerPaneView(
                viewModel: viewModel,
                palette: palette,
                lang: lang
            )
            .frame(width: leftWidth)

            // Draggable vertical divider (double-click snaps back to strict 50% / 50%)
            ZStack {
                Color(hex: palette.bgCanvasHex)
                Rectangle()
                    .fill(Color.black.opacity(0.09))
                    .frame(width: 1)
            }
            .frame(width: SplitPaneLayoutMath.dividerWidth)
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .onTapGesture(count: 2) {
                withAnimation(.easeInOut(duration: 0.16)) {
                    viewModel.splitRatio = SplitPaneLayoutMath.defaultRatio
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        if dragStartRatio == nil {
                            dragStartRatio = viewModel.splitRatio
                        }
                        let start = dragStartRatio ?? SplitPaneLayoutMath.defaultRatio
                        let usable = max(1, totalWidth - SplitPaneLayoutMath.dividerWidth)
                        let deltaRatio = Double(value.translation.width / usable)
                        viewModel.splitRatio = SplitPaneLayoutMath.clampedRatio(
                            start + deltaRatio,
                            totalWidth: totalWidth
                        )
                    }
                    .onEnded { _ in
                        dragStartRatio = nil
                    }
            )

            RecordingExportPaneView(
                viewModel: viewModel,
                coordinator: coordinator,
                settingsStore: settingsStore
            )
            .frame(width: rightWidth)
        }
    }
}
