import AIEngine
import AppKit
import CaptureEngine
import ClipboardEngine
import OCREngine
import RecorderEngine
import ScreenMindCore
import ScreenMindStorage
import SwiftUI

@main
struct ScreenMindApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsPlaceholderView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let permissionChecker = PermissionChecker()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupMenuBar()
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(
                systemSymbolName: "viewfinder.circle",
                accessibilityDescription: AppConstants.appName
            )
        }

        let menu = NSMenu()
        let titleItem = NSMenuItem(
            title: "\(AppConstants.appName) v\(AppConstants.version)",
            action: nil,
            keyEquivalent: ""
        )
        titleItem.isEnabled = false
        menu.addItem(titleItem)
        menu.addItem(.separator())

        for action in HotkeyAction.allCases {
            let menuItem = NSMenuItem(
                title: "\(action.displayTitle) (\(action.defaultShortcutDescription))",
                action: #selector(handlePlaceholderAction(_:)),
                keyEquivalent: ""
            )
            menuItem.target = self
            menuItem.representedObject = action.rawValue
            menu.addItem(menuItem)
        }

        menu.addItem(.separator())

        let status = permissionChecker.currentStatus()
        let screenItem = NSMenuItem(
            title: "屏幕录制权限：\(status.screenRecording ? "已授权" : "未授权")",
            action: nil,
            keyEquivalent: ""
        )
        screenItem.isEnabled = false
        menu.addItem(screenItem)

        let accessibilityItem = NSMenuItem(
            title: "辅助功能权限：\(status.accessibility ? "已授权" : "未授权")",
            action: nil,
            keyEquivalent: ""
        )
        accessibilityItem.isEnabled = false
        menu.addItem(accessibilityItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "退出 \(AppConstants.appName)",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        statusItem = item
    }

    @objc private func handlePlaceholderAction(_ sender: NSMenuItem) {
        guard let rawAction = sender.representedObject as? String else { return }
        NSLog("[ScreenMind] Triggered action: %@", rawAction)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

private struct SettingsPlaceholderView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AppConstants.appName)
                .font(.title2.bold())
            Text("基础框架已就绪，后续将按里程碑完善各模块设置。")
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 420, height: 220)
    }
}
