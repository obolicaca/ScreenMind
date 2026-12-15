import AppKit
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
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private let coordinator = AppCoordinator()

    func applicationDidFinishLaunching(_ notification: Notification) {
        terminateOlderDuplicateInstances()
        NSApp.setActivationPolicy(.accessory)
        configurePopover()
        setupStatusBarItem()
        coordinator.onClosePopover = { [weak self] in
            self?.popover.performClose(nil)
        }
        coordinator.start()

        // Immediately surface the menu bar Control Center popover on launch so double-clicking
        // `ScreenMind.app` in Finder gives instant, unmistakable visual feedback (even for LSUIElement apps).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            self?.presentMainEntryUI(showStartupToast: true)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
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
        popover.contentViewController = NSHostingController(
            rootView: MenuBarPopoverView(coordinator: coordinator)
        )
    }

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = BrandIcons.menuBarTemplateImage()
            button.imagePosition = .imageOnly
            button.toolTip = "\(AppConstants.appName) — \(AppConstants.tagline)"
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        statusItem = item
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
            ToastHUD.shared.show(
                "ScreenMind 已启动（顶部菜单栏）· 按 ⇧⌘A 截图",
                systemImage: "crop",
                palette: coordinator.settingsStore.settings.theme.palette,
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
