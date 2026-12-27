import AppKit
import ClipboardEngine
import ScreenMindCore
import ScreenMindStorage
import SwiftUI

/// Controls the Super Clipboard floating `NSPanel` (`480pt` collapsed <-> `960pt` strict 1:1 split preview).
/// Captures the previously active macOS application prior to presentation so `Enter` / `⇧+Enter` can cleanly
/// re-activate and auto-paste (`FR-01` & `FR-02.6`).
@MainActor
final class SuperClipboardWindowController: NSObject, NSWindowDelegate {
    let viewModel: SuperClipboardViewModel
    private unowned let coordinator: AppCoordinator
    private let imagePreviewController: ImagePreviewLightboxController

    private var panel: NSPanel?
    private var keyEventMonitor: Any?
    private var previousFrontmostApp: NSRunningApplication?
    private weak var previousInternalKeyWindow: NSWindow?
    private nonisolated(unsafe) var workspaceActivationObserver: NSObjectProtocol?

    deinit {
        if let observer = workspaceActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.viewModel = SuperClipboardViewModel(coordinator: coordinator)
        self.imagePreviewController = ImagePreviewLightboxController(settingsStore: coordinator.settingsStore)
        super.init()

        viewModel.onDetailExpansionChanged = { [weak self] expanded in
            self?.animateToggleDetailWidth(expanded: expanded)
        }
        viewModel.onWindowPinChanged = { [weak self] pinned in
            self?.panel?.level = pinned ? .floating : .normal
        }
        viewModel.onRequestOpenSettingsClipboard = { [weak self] in
            self?.coordinator.openSettings(tab: .clipboard)
        }
        viewModel.onRequestPreviewFullImage = { [weak self] record in
            self?.presentFullImagePreview(for: record)
        }
        viewModel.onHideWindowForPaste = { [weak self] in
            self?.imagePreviewController.close()
            self?.viewModel.isPanelVisible = false
            self?.removeKeyEventMonitor()
            self?.panel?.orderOut(nil)
            FloatingDarkTooltipPresenter.shared.hideImmediately()
        }
        viewModel.onReactivatePreviousAppForPaste = { [weak self] in
            let target: (external: NSRunningApplication?, internalWindow: NSWindow?) = await MainActor.run {
                guard let self else { return (nil, nil) }
                if let internalWin = self.previousInternalKeyWindow,
                   internalWin !== self.panel,
                   internalWin.isVisible {
                    return (nil, internalWin)
                }
                return (self.previousFrontmostApp, nil)
            }
            if let internalWin = target.internalWindow {
                await MainActor.run {
                    internalWin.makeKeyAndOrderFront(nil)
                }
                try? await Task.sleep(nanoseconds: 50_000_000)
                return
            }
            guard let prev = target.external, !prev.isTerminated else { return }
            let targetPID = prev.processIdentifier
            let alreadyFront = await MainActor.run {
                NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID
            }
            if alreadyFront {
                // Non-activating panel never stole focus from the target app — cursor is still in place!
                try? await Task.sleep(nanoseconds: 20_000_000)
                return
            }
            await MainActor.run {
                self?.panel?.makeFirstResponder(nil)
                NSApp.yieldActivation(to: prev)
                _ = prev.activate(options: [])
            }
            // Wait until the target app actually becomes frontmost (up to 300ms), then let its responder chain settle.
            for _ in 0..<20 {
                let isFront = await MainActor.run {
                    NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID
                }
                if isFront { break }
                try? await Task.sleep(nanoseconds: 15_000_000)
            }
            try? await Task.sleep(nanoseconds: 45_000_000)
        }

        // Continuously track the most recently active external app so clicking a pinned Super Clipboard
        // window immediately after clicking into another app's input field still pastes into that exact app.
        workspaceActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier else {
                return
            }
            MainActor.assumeIsolated {
                self?.previousFrontmostApp = app
                self?.previousInternalKeyWindow = nil
            }
        }
    }

    func toggleOrPresent() {
        if let existing = panel, existing.isVisible, NSApp.isActive, existing.isKeyWindow {
            closeWindow()
            return
        }
        present()
    }

    func present() {
        // Record the external app (or other ScreenMind window) that held focus BEFORE Super Clipboard activates
        if let front = NSWorkspace.shared.frontmostApplication {
            if front.bundleIdentifier != Bundle.main.bundleIdentifier {
                previousFrontmostApp = front
                previousInternalKeyWindow = nil
            } else if let currentKey = NSApp.keyWindow, currentKey !== panel {
                previousInternalKeyWindow = currentKey
            }
        }

        let wasVisible = panel?.isVisible == true
        viewModel.prepareForPresentation(resetInitialLayout: !wasVisible)
        let win = ensurePanel()
        installLocalKeyboardShortcuts(for: win)

        let targetWidth = viewModel.isDetailExpanded
            ? SuperClipboardLayoutMath.expandedWidth
            : SuperClipboardLayoutMath.collapsedWidth
        applyWindowWidthConstraints(for: targetWidth, on: win)

        if !win.isVisible {
            let visible = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })?.visibleFrame
                ?? NSScreen.main?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let initial = SuperClipboardLayoutMath.initialFrame(
                expanded: viewModel.isDetailExpanded,
                visibleScreenFrame: visible,
                preferredHeight: max(SuperClipboardLayoutMath.minHeight, win.frame.height)
            )
            win.setFrame(initial, display: true, animate: false)
        } else if abs(win.frame.width - targetWidth) > 1 {
            animateToggleDetailWidth(expanded: viewModel.isDetailExpanded)
        }

        win.level = viewModel.isWindowPinned ? .floating : .normal
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func closeWindow() {
        imagePreviewController.close()
        viewModel.isPanelVisible = false
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        removeKeyEventMonitor()
        panel?.orderOut(nil)
    }

    private func presentFullImagePreview(for record: ClipboardRecord) {
        guard record.isImageRecord, let mediaPath = record.mediaRelativePath else { return }
        Task { [weak self] in
            guard let self else { return }
            guard let pngData = try? await self.coordinator.clipboardService.loadMediaData(relativePath: mediaPath),
                  let asset = self.coordinator.makeCapturedAsset(from: pngData, sourceTitle: record.sourceAppName) else {
                return
            }
            self.coordinator.openLongImageStudio(
                asset: asset,
                initialTab: .edit,
                showRecaptureScrollButton: false,
                onConfirmEdit: { [weak self] edited, _ in
                    self?.viewModel.applyEditedImage(edited, for: record)
                }
            )
        }
    }

    func shutdown() {
        removeKeyEventMonitor()
        closeWindow()
    }

    // MARK: - Panel Setup & Zero-Jitter 480pt <-> 960pt Geometry

    private func ensurePanel() -> NSPanel {
        if let existing = panel {
            return existing
        }

        let rootView = SuperClipboardRootView(
            viewModel: viewModel,
            settingsStore: coordinator.settingsStore
        )
        let hosting = NSHostingController(rootView: rootView)

        let startWidth = viewModel.isDetailExpanded
            ? SuperClipboardLayoutMath.expandedWidth
            : SuperClipboardLayoutMath.collapsedWidth
        let created = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: startWidth, height: SuperClipboardLayoutMath.defaultHeight),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        let settings = coordinator.settingsStore.settings
        created.title = L10n.text("超级剪贴板", "Super Clipboard", language: settings.language)
        created.titleVisibility = .hidden
        created.isMovableByWindowBackground = false
        created.becomesKeyOnlyIfNeeded = true
        ThemeWindowStyler.apply(theme: settings.theme, palette: settings.resolvedPalette, to: created, customTitlebar: true)
        created.level = viewModel.isWindowPinned ? .floating : .normal
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        created.hidesOnDeactivate = false
        created.isReleasedWhenClosed = false
        created.contentViewController = hosting
        created.delegate = self
        applyWindowWidthConstraints(for: startWidth, on: created)
        self.panel = created

        installLocalKeyboardShortcuts(for: created)
        return created
    }

    func applyThemeAppearance(_ theme: AppTheme, palette: ThemePalette? = nil) {
        let resolved = palette ?? coordinator.settingsStore.settings.resolvedPalette
        if let panel {
            ThemeWindowStyler.apply(theme: theme, palette: resolved, to: panel, customTitlebar: true)
        }
        imagePreviewController.applyThemeAppearance(theme, palette: resolved)
    }

    func applyLanguage(_ language: AppLanguage) {
        panel?.title = L10n.text("超级剪贴板", "Super Clipboard", language: language)
        imagePreviewController.applyLanguage(language)
    }

    private func applyWindowWidthConstraints(for width: CGFloat, on window: NSWindow) {
        window.minSize = NSSize(width: width, height: SuperClipboardLayoutMath.minHeight)
        window.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    }

    private func animateToggleDetailWidth(expanded: Bool) {
        guard let panel else { return }
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        let visible = panel.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let targetFrame = SuperClipboardLayoutMath.frameForToggle(
            currentFrame: panel.frame,
            expand: expanded,
            visibleScreenFrame: visible
        )
        applyWindowWidthConstraints(for: targetFrame.width, on: panel)
        panel.setFrame(targetFrame, display: true, animate: true)
    }

    // MARK: - Local Keyboard Shortcuts

    private func installLocalKeyboardShortcuts(for targetWindow: NSWindow) {
        guard keyEventMonitor == nil else { return }
        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak targetWindow] event in
            guard let self, let targetWindow, NSApp.keyWindow === targetWindow else { return event }
            // Never hijack IME composition keys (Pinyin / Japanese / Korean) inside the search field
            if let fieldEditor = targetWindow.firstResponder as? NSTextView, fieldEditor.hasMarkedText() {
                return event
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            // Escape: dismiss any open popover first, then clear search, then close window
            if event.keyCode == 53 {
                if CompactPopoverRegistry.shared.isAnyPresented {
                    CompactPopoverRegistry.shared.dismissTopmost()
                    return nil
                }
                if !self.viewModel.searchQuery.isEmpty {
                    self.viewModel.searchQuery = ""
                } else {
                    self.closeWindow()
                }
                return nil
            }

            // Up / Down arrows navigate items seamlessly even while search field holds focus
            if event.keyCode == 126 { // Up
                self.viewModel.moveSelection(delta: -1)
                return nil
            }
            if event.keyCode == 125 { // Down
                self.viewModel.moveSelection(delta: 1)
                return nil
            }

            // Enter / Shift+Enter -> Auto-paste (or plain-text paste)
            if event.keyCode == 36 || event.keyCode == 76 {
                let plainOnly = flags.contains(.shift)
                self.viewModel.pasteSelected(plainTextOnly: plainOnly)
                return nil
            }

            // ⌘I -> Toggle 480pt <-> 960pt detail pane
            if flags == .command && chars == "i" {
                self.viewModel.toggleDetailExpanded()
                return nil
            }

            // ⌘, -> Open Clipboard Settings
            if flags == .command && chars == "," {
                self.coordinator.openSettings(tab: .clipboard)
                return nil
            }

            // ⌥P -> First pinned item; ⌥1..⌥9 -> Top 9 regular items
            if flags == .option {
                if chars == "p" {
                    self.viewModel.triggerPinnedQuickShortcut()
                    return nil
                }
                if let digit = Int(chars), (1...9).contains(digit) {
                    self.viewModel.triggerRegularQuickShortcut(oneBasedIndex: digit)
                    return nil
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

    func windowWillMiniaturize(_ notification: Notification) {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        if let panel {
            coordinator.registerWindowMinimizedToDock(panel)
        }
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        if let panel {
            coordinator.registerWindowRestoredFromDock(panel)
        }
    }

    func windowWillClose(_ notification: Notification) {
        imagePreviewController.close()
        viewModel.isPanelVisible = false
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        removeKeyEventMonitor()
        if let panel {
            coordinator.registerWindowClosed(panel)
        }
    }
}

// MARK: - Root SwiftUI Shell (40pt Unified Titlebar + 480pt / 960pt Body)

private struct SuperClipboardRootView: View {
    @ObservedObject var viewModel: SuperClipboardViewModel
    @ObservedObject var settingsStore: SettingsStore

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
        VStack(spacing: 0) {
            unifiedTitlebar
            Rectangle()
                .fill(palette.subtleBorderColor)
                .frame(height: 1)

            HStack(spacing: 0) {
                SuperClipboardListView(viewModel: viewModel, settingsStore: settingsStore)

                if viewModel.isDetailExpanded {
                    SuperClipboardDetailView(viewModel: viewModel, settingsStore: settingsStore)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .background(ThemeWindowBackdrop(theme: theme, palette: palette).ignoresSafeArea())
        .preferredColorScheme(theme.swiftUIColorScheme)
        .environment(\.locale, lang.locale)
        .tint(palette.accentPrimaryColor)
        .themedWindowSlimScrollbars(palette: palette, trigger: viewModel.isDetailExpanded ? 1 : 0)
        .ignoresSafeArea(.container, edges: .top)
    }

    private var unifiedTitlebar: some View {
        HStack(spacing: 8) {
            // Reserve 72pt for native macOS traffic lights
            Spacer().frame(width: 72)

            let iconTheme: AppTheme = settingsStore.settings.syncIconWithTheme ? theme : .appleMonochrome
            Image(nsImage: BrandIcons.appIconImage(for: iconTheme, style: settingsStore.settings.logoStyle, size: 36))
                .resizable()
                .frame(width: 18, height: 18)
                .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))

            Text(L10n.text("超级剪贴板", "Super Clipboard", language: lang))
                .font(.system(size: 13.2, weight: .semibold))
                .foregroundStyle(palette.textPrimaryColor)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .glassTextShadow(palette)

            // Green Privacy Protection Pill -> jumps directly to Settings -> Clipboard Blacklist (FR-01.2)
            Button {
                viewModel.onRequestOpenSettingsClipboard?()
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(palette.statusSuccessColor)
                        .frame(width: 6, height: 6)
                    Text(L10n.text("隐私保护", "Privacy Guard", language: lang))
                        .font(.system(size: 10.6, weight: .medium))
                        .foregroundStyle(palette.statusSuccessColor)
                        .lineLimit(1)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(palette.statusSuccessColor.opacity(palette.isDarkSurface ? 0.18 : 0.11))
                .clipShape(Capsule())
                .fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(.plain)
            .darkTooltip(
                L10n.text(
                    "已屏蔽密码管理器与 \(settingsStore.settings.ignoredBundleIDs.count) 个黑名单应用（点击管理）",
                    "Blocking password managers & \(settingsStore.settings.ignoredBundleIDs.count) ignored apps (Click to manage)",
                    language: lang
                ),
                edge: .bottom
            )

            if viewModel.isWindowPinned && viewModel.isDetailExpanded {
                HStack(spacing: 3) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                    Text(L10n.text("已置顶", "Pinned", language: lang))
                        .font(.system(size: 10.2, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(palette.accentInkColor)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(palette.accentSoftColor)
                .clipShape(Capsule())
                .fixedSize(horizontal: true, vertical: false)
            }

            Spacer()

            // Right macOS-native toolbar order: ⚙️ (⌘,) · divider · [◫] (⌘I) · 📌 (Pin)
            HStack(spacing: 5) {
                ThemedToolbarIconButton(
                    symbol: "gearshape",
                    palette: palette,
                    isActive: false,
                    size: 26,
                    iconFontSize: 12.6
                ) {
                    viewModel.onRequestOpenSettingsClipboard?()
                }
                .darkTooltip(L10n.text("偏好设置 · 剪贴板与隐私 (⌘,)", "Preferences · Clipboard & Privacy (⌘,)", language: lang), edge: .bottom, alignment: .trailing)

                Rectangle()
                    .fill(palette.subtleBorderColor)
                    .frame(width: 1, height: 15)
                    .padding(.horizontal, 1)

                ThemedToolbarIconButton(
                    symbol: "sidebar.right",
                    palette: palette,
                    isActive: viewModel.isDetailExpanded,
                    size: 26,
                    iconFontSize: 13
                ) {
                    viewModel.toggleDetailExpanded()
                }
                .darkTooltip(
                    viewModel.isDetailExpanded
                        ? L10n.text("收起右侧详情区至 480pt 单栏 (⌘I)", "Collapse Detail Preview (⌘I)", language: lang)
                        : L10n.text("展开 1:1 等宽双栏详情预览 (⌘I)", "Expand 1:1 Split Detail Preview (⌘I)", language: lang),
                    edge: .bottom,
                    alignment: .trailing
                )

                ThemedToolbarIconButton(
                    symbol: viewModel.isWindowPinned ? "pin.fill" : "pin",
                    palette: palette,
                    isActive: viewModel.isWindowPinned,
                    size: 26,
                    iconFontSize: 12.2
                ) {
                    viewModel.toggleWindowPinned()
                }
                .darkTooltip(
                    viewModel.isWindowPinned
                        ? L10n.text("取消窗口置顶", "Unpin Window", language: lang)
                        : L10n.text("置顶悬浮于所有软件之上", "Keep Window on Top", language: lang),
                    edge: .bottom,
                    alignment: .trailing
                )
            }
            .padding(.trailing, 10)
        }
        .frame(height: 40)
        .background(palette.isGlass ? palette.paneAltTintColor : Color(hex: palette.bgWindowHex))
    }
}
