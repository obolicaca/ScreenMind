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

    var onRequestCopy: ((CapturedImageAsset) -> Void)?
    var onRequestSave: ((CapturedImageAsset, ExportSaveMode?, ImageExportFormat) -> Void)?
    var onRequestPin: ((CapturedImageAsset) -> Void)?
    var onRequestOCR: ((CapturedImageAsset) -> Void)?
    var onRequestAI: ((CapturedImageAsset) -> Void)?

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
        super.init()
    }

    func present(asset: CapturedImageAsset, initialTab: LongImageStudioInitialTab) {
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
        win.isReleasedWhenClosed = false
        win.delegate = self

        let rootView = LongImageStudioView(viewModel: vm) { [weak win] pinned in
            win?.level = pinned ? .floating : .normal
        }
        win.contentViewController = NSHostingController(rootView: rootView)

        let settings = settingsStore.settings
        ThemeWindowStyler.apply(
            theme: settings.theme,
            palette: settings.resolvedPalette,
            to: win,
            customTitlebar: true
        )

        self.window = win
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    func applyThemeAppearance(_ theme: AppTheme, palette: ThemePalette) {
        viewModel?.syncThemeFromSettings()
        guard let window else { return }
        ThemeWindowStyler.apply(theme: theme, palette: palette, to: window, customTitlebar: true)
    }

    func close() {
        window?.delegate = nil
        window?.close()
        window = nil
        viewModel = nil
    }

    func windowWillClose(_ notification: Notification) {
        viewModel = nil
        window = nil
    }
}
