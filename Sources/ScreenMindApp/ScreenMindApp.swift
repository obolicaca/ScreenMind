import AppKit
import Combine
import ScreenMindCore
import SwiftUI

@main
struct ScreenMindApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private let coordinator = AppCoordinator()
    private var recordingStatusCancellable: AnyCancellable?
    private var themeCancellable: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        terminateOlderDuplicateInstances()
        let currentTheme = coordinator.settingsStore.settings.theme
        ThemeWindowStyler.applyGlobalAppearance(for: currentTheme)
        NSApp.setActivationPolicy(.regular)
        configurePopover()
        observeThemeForPopover()
        setupStatusBarItem()
        observeRecordingStatusForMenuBar()
        coordinator.onClosePopover = { [weak self] in
            self?.popover.performClose(nil)
        }
        coordinator.start()
        coordinator.applyAppIconForCurrentTheme()

        // Ensure Dock tile paints the active theme icon immediately after launch and surface Control Center.
        DispatchQueue.main.async { [weak self] in
            self?.coordinator.applyAppIconForCurrentTheme()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            self?.coordinator.applyAppIconForCurrentTheme()
            self?.presentMainEntryUI(showStartupToast: true)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if coordinator.restoreMinimizedOrOpenMainWindow() {
            return true
        }
        presentMainEntryUI(showStartupToast: false)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.shutdown()
    }

    private func terminateOlderDuplicateInstances() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let currentPID = ProcessInfo.processInfo.processIdentifier
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
            if running.processIdentifier != currentPID {
                running.terminate()
            }
        }
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        ThemeWindowStyler.apply(
            theme: coordinator.settingsStore.settings.theme,
            palette: coordinator.settingsStore.settings.resolvedPalette,
            to: popover
        )
        popover.contentViewController = NSHostingController(
            rootView: MenuBarPopoverView(coordinator: coordinator)
        )
    }

    func popoverWillShow(_ notification: Notification) {
        let settings = coordinator.settingsStore.settings
        ThemeWindowStyler.apply(theme: settings.theme, palette: settings.resolvedPalette, to: popover)
    }

    func popoverDidShow(_ notification: Notification) {
        let settings = coordinator.settingsStore.settings
        ThemeWindowStyler.apply(theme: settings.theme, palette: settings.resolvedPalette, to: popover)
    }

    private struct PopoverChromeState: Equatable {
        let theme: AppTheme
        let language: AppLanguage
        let logoStyle: AppLogoStyle
        let liquidCrystalReadingMode: GlassReadingSurfaceMode
    }

    private func observeThemeForPopover() {
        themeCancellable = coordinator.settingsStore.$settings
            .map {
                PopoverChromeState(
                    theme: $0.theme,
                    language: $0.language,
                    logoStyle: $0.logoStyle,
                    liquidCrystalReadingMode: $0.liquidCrystalReadingMode
                )
            }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                guard let self else { return }
                ThemeWindowStyler.applyGlobalAppearance(for: state.theme)
                ThemeWindowStyler.apply(
                    theme: state.theme,
                    palette: self.coordinator.settingsStore.settings.resolvedPalette,
                    to: self.popover
                )
                self.updateStatusItemAppearance(
                    isRecording: self.coordinator.isRecordingActive,
                    isPaused: self.coordinator.isRecordingPaused,
                    elapsed: self.coordinator.recordingElapsedText
                )
            }
    }

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let s = coordinator.settingsStore.settings
            button.image = BrandIcons.menuBarTemplateImage(style: s.logoStyle)
            button.imagePosition = .imageOnly
            button.toolTip = "\(AppConstants.appName) — \(AppConstants.localizedTagline(for: s.language))"
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        statusItem = item
    }

    private func observeRecordingStatusForMenuBar() {
        recordingStatusCancellable = Publishers.CombineLatest4(
            coordinator.$isRecordingActive,
            coordinator.$isRecordingPaused,
            coordinator.$recordingElapsedText,
            coordinator.settingsStore.$settings.map(\.theme).removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] isActive, isPaused, elapsed, _ in
            self?.updateStatusItemAppearance(isRecording: isActive, isPaused: isPaused, elapsed: elapsed)
        }
    }

    private func updateStatusItemAppearance(isRecording: Bool, isPaused: Bool, elapsed: String) {
        guard let item = statusItem, let button = item.button else { return }
        if isRecording {
            let palette = coordinator.settingsStore.settings.resolvedPalette
            let activeTint = isPaused ? NSColor.systemOrange : palette.menuBarRecordingNSColor
            item.length = NSStatusItem.variableLength
            let dotConfig = NSImage.SymbolConfiguration(pointSize: 9, weight: .bold)
                .applying(.init(paletteColors: [activeTint]))
            let dotImage = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "Recording")?
                .withSymbolConfiguration(dotConfig)
            dotImage?.isTemplate = false
            button.image = dotImage
            button.imagePosition = .imageLeading
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
                .foregroundColor: activeTint
            ]
            button.attributedTitle = NSAttributedString(string: " \(elapsed)", attributes: attrs)
            let lang = coordinator.settingsStore.settings.language
            button.toolTip = isPaused
                ? L10n.text("ScreenMind 录屏已暂停（\(elapsed)）· 按 ⇧⌘R 停止", "ScreenMind Recording Paused (\(elapsed)) · Press ⇧⌘R to stop", language: lang)
                : L10n.text("ScreenMind 正在录屏（\(elapsed)）· 按 ⇧⌘R 停止并剪辑导出", "ScreenMind Recording (\(elapsed)) · Press ⇧⌘R to stop & edit", language: lang)
        } else {
            item.length = NSStatusItem.squareLength
            button.attributedTitle = NSAttributedString(string: "")
            button.title = ""
            let s = coordinator.settingsStore.settings
            button.image = BrandIcons.menuBarTemplateImage(style: s.logoStyle)
            button.imagePosition = .imageOnly
            button.toolTip = "\(AppConstants.appName) — \(AppConstants.localizedTagline(for: s.language))"
        }
    }

    private func presentMainEntryUI(showStartupToast: Bool) {
        coordinator.refreshRuntimeStatus()
        if let button = statusItem?.button,
           let buttonWindow = button.window,
           buttonWindow.frame.width > 0 {
            if !popover.isShown {
                popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            }
            NSApp.activate(ignoringOtherApps: true)
        } else {
            // Fallback when the macOS menu bar is crowded / clipped behind a MacBook notch
            coordinator.openSettings(tab: .appearance)
        }

        if showStartupToast {
            let lang = coordinator.settingsStore.settings.language
            ToastHUD.shared.show(
                L10n.text(
                    "ScreenMind 已启动（顶部菜单栏）· 按 ⇧⌘A 截图",
                    "ScreenMind is running in the menu bar · Press ⇧⌘A to capture",
                    language: lang
                ),
                systemImage: "crop",
                palette: coordinator.settingsStore.settings.resolvedPalette,
                duration: 2.4
            )
        }
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            coordinator.refreshRuntimeStatus()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
