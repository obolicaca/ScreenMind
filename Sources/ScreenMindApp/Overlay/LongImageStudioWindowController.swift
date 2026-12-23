import AppKit
import CaptureEngine
import ScreenMindCore
import SwiftUI

/// Manages the unified standalone Long Image Studio window (Image Editor + Image Splitter).
@MainActor
final class LongImageStudioWindowController: NSObject, NSWindowDelegate {
    private let settingsStore: SettingsStore
    private var window: NSWindow?
    private var viewModel: LongImageStudioViewModel?
    private nonisolated(unsafe) var localScrollMonitor: Any?

    deinit {
        if let monitor = localScrollMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    var onRequestCopy: ((CapturedImageAsset) -> Void)?
    var onRequestSave: ((CapturedImageAsset, ExportSaveMode?, ImageExportFormat) -> Void)?
    var onRequestPin: ((CapturedImageAsset) -> Void)?
    var onRequestOCR: ((CapturedImageAsset) -> Void)?
    var onRequestAI: ((CapturedImageAsset) -> Void)?
    var onRequestOpenSettings: (() -> Void)?
    var onRequestNewScrollCapture: (() -> Void)?

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
        super.init()
    }

    func present(
        asset: CapturedImageAsset,
        initialTab: LongImageStudioInitialTab,
        showRecaptureScrollButton: Bool = true,
        onConfirmEdit: ((CapturedImageAsset, Bool) -> Void)? = nil
    ) {
        close()

        let vm = LongImageStudioViewModel(
            asset: asset,
            initialTab: initialTab,
            settingsStore: settingsStore
        )
        vm.onRequestCopy = { [weak self] a in self?.onRequestCopy?(a) }
        vm.onRequestSave = { [weak self] a, m, f in self?.onRequestSave?(a, m, f) }
        vm.onRequestPin = { [weak self] a in self?.onRequestPin?(a) }
        vm.onRequestOCR = { [weak self] a in self?.onRequestOCR?(a) }
        vm.onRequestAI = { [weak self] a in self?.onRequestAI?(a) }
        vm.onRequestClose = { [weak self] in self?.close() }
        vm.onConfirmEdit = onConfirmEdit
        self.viewModel = vm

        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width = min(1140, max(940, screenFrame.width * 0.78))
        let height = min(760, max(640, screenFrame.height * 0.80))
        let origin = NSPoint(
            x: screenFrame.midX - width * 0.5,
            y: screenFrame.midY - height * 0.5
        )

        let win = NSWindow(
            contentRect: NSRect(origin: origin, size: NSSize(width: width, height: height)),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = false
        win.toolbarStyle = .unifiedCompact
        win.isReleasedWhenClosed = false
        win.delegate = self

        let rootView = LongImageStudioView(
            viewModel: vm,
            showRecaptureScrollButton: showRecaptureScrollButton,
            onToggleAlwaysOnTop: { [weak win] pinned in
                win?.level = pinned ? .floating : .normal
            },
            onOpenSettings: { [weak self] in
                self?.onRequestOpenSettings?()
            },
            onNewScrollCapture: { [weak self] in
                self?.close()
                self?.onRequestNewScrollCapture?()
            }
        )
        win.contentViewController = NSHostingController(rootView: rootView)

        let settings = settingsStore.settings
        ThemeWindowStyler.apply(
            theme: settings.theme,
            palette: settings.resolvedPalette,
            to: win,
            customTitlebar: true
        )

        self.window = win
        installScrollZoomMonitor(for: win)
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    private func installScrollZoomMonitor(for targetWindow: NSWindow) {
        removeScrollZoomMonitor()
        localScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self, weak targetWindow] event in
            guard let targetWindow, targetWindow.isVisible, event.window === targetWindow else {
                return event
            }
            let delta = event.scrollingDeltaY
            guard abs(delta) > 0.01 else { return event }
            let location = event.locationInWindow
            let winWidth = targetWindow.contentLayoutRect.width
            let winHeight = targetWindow.contentLayoutRect.height
            let hasPrecise = event.hasPreciseScrollingDeltas
            let isMomentum = event.momentumPhase != []
            let commandPressed = event.modifierFlags.contains(.command)

            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, let vm = self.viewModel else { return false }

                let isOverTitlebar = location.y > (winHeight - 44)
                let isOverSplitSidebar = (vm.activeTab == .split && location.x > (winWidth - 280))
                let bottomChromeHeight: CGFloat = {
                    guard vm.activeTab == .edit else { return 0 }
                    var h: CGFloat = 60 // primary annotation toolbar + padding
                    if vm.editorState.isPropertyBarExpanded { h += 46 }
                    if vm.isCropping || vm.pendingTextPointNormalized != nil { h += 44 }
                    return h
                }()
                let isOverEditBottomChrome = (vm.activeTab == .edit && location.y < bottomChromeHeight)
                let isOverPassthrough = CompactPopoverRegistry.shared.isAnyPresented
                    || isOverTitlebar
                    || isOverSplitSidebar
                    || isOverEditBottomChrome

                let hasActiveTool = (vm.activeTab == .edit && vm.editorState.activeTool != nil)
                let hasSelectedAnnotation = (vm.activeTab == .edit && vm.editorState.document.selectedElementID != nil)

                let action = ScrollWheelRouter.route(
                    isOverPassthroughRegion: isOverPassthrough,
                    commandPressed: commandPressed,
                    hasActiveAnnotationTool: hasActiveTool,
                    hasSelectedAnnotation: hasSelectedAnnotation,
                    supportsCanvasZoom: true
                )

                switch action {
                case .passThrough:
                    return false
                case .adjustAnnotation:
                    _ = vm.editorState.handleScrollWheel(
                        deltaY: delta,
                        isPrecise: hasPrecise,
                        isMomentum: isMomentum
                    )
                    return true
                case .zoomCanvas:
                    let factor: CGFloat = hasPrecise
                        ? (1.0 + max(-0.25, min(0.25, delta * 0.01)))
                        : (delta > 0 ? 1.12 : (1.0 / 1.12))
                    vm.applyScrollWheelZoom(factor: factor)
                    return true
                }
            }
            return handled ? nil : event
        }
    }

    private func removeScrollZoomMonitor() {
        if let monitor = localScrollMonitor {
            NSEvent.removeMonitor(monitor)
            localScrollMonitor = nil
        }
    }

    func applyThemeAppearance(_ theme: AppTheme, palette: ThemePalette) {
        viewModel?.syncThemeFromSettings()
        guard let window else { return }
        ThemeWindowStyler.apply(theme: theme, palette: palette, to: window, customTitlebar: true)
    }

    func close() {
        removeScrollZoomMonitor()
        window?.delegate = nil
        window?.close()
        window = nil
        viewModel = nil
    }

    func windowWillClose(_ notification: Notification) {
        removeScrollZoomMonitor()
        viewModel = nil
        window = nil
    }
}
