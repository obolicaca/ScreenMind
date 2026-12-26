import AIEngine
import AppKit
import CaptureEngine
import ClipboardEngine
import Combine
import OCREngine
import RecorderEngine
import ScreenMindCore
import ScreenMindStorage
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// Central application coordinator owning core services, engine seams, and top-level window routing.
/// Single cross-engine orchestration seam per ADR-0003.
@MainActor
final class AppCoordinator: ObservableObject {
    let settingsStore: SettingsStore
    let keychainStore: KeychainStore
    let permissionChecker: PermissionChecker
    let hotKeyManager: HotKeyManager
    let exportManager: ExportDestinationManager

    // Domain engines
    let storage: SQLiteStore
    let captureService: CaptureService
    let ocrService: OCRService
    let clipboardService: ClipboardService
    let aiService: AIEngineService
    let recorderService: RecorderService

    // Sub-PRD 02 UI controllers
    let selectionOverlayController: SelectionOverlayController
    let scrollCaptureController: ScrollCaptureController
    private var scrollLightboxControllerStorage: ImagePreviewLightboxController?
    private var longImageStudioControllerStorage: LongImageStudioWindowController?
    let pinWindowManager: PinWindowManager

    // Sub-PRD 03, 04 & 05 UI controllers (stored optionally so `shutdown()` never instantiates unopened controllers)
    private var splitWindowControllerStorage: OCRAISplitWindowController?
    private var activeWindowAIControllerStorage: ActiveWindowAIController?
    var superClipboardControllerStorage: SuperClipboardWindowController?
    let recordingSetupController = RecordingSetupOverlayController()
    let recordingHUDController = RecordingActiveHUDController()
    var recordingStudioControllerStorage: RecordingStudioWindowController?
    var recordingLaunchTask: Task<Void, Never>?
    var recordingTelemetryTask: Task<Void, Never>?
    var recordingErrorTask: Task<Void, Never>?
    private var captureSessionTask: Task<Void, Never>?
    private var ocrRouteTask: Task<Void, Never>?
    private var activeWindowAITask: Task<Void, Never>?
    private struct WeakWindowBox {
        weak var window: NSWindow?
    }

    private var minimizedDockWindows: [WeakWindowBox] = []
    private var lastAppliedAppearanceSignature: (AppTheme, GlassReadingSurfaceMode, Bool, AppLogoStyle)?

    var splitWindowController: OCRAISplitWindowController {
        if let existing = splitWindowControllerStorage { return existing }
        let controller = OCRAISplitWindowController(coordinator: self)
        controller.viewModel.onRequestRecaptureOCR = { [weak self] in
            self?.trigger(.ocrArea)
        }
        controller.viewModel.onRequestOpenSuperClipboard = { [weak self] in
            self?.trigger(.clipboardHistory)
        }
        splitWindowControllerStorage = controller
        return controller
    }

    func refreshSplitMCPServersIfLoaded() async {
        if let existing = splitWindowControllerStorage {
            await existing.viewModel.refreshMCPServers()
        }
    }

    var activeWindowAIController: ActiveWindowAIController {
        if let existing = activeWindowAIControllerStorage { return existing }
        let controller = ActiveWindowAIController(coordinator: self)
        activeWindowAIControllerStorage = controller
        return controller
    }

    var superClipboardController: SuperClipboardWindowController {
        getOrCreateSuperClipboardController()
    }

    private let clipboardConfigBridge: ClipboardConfigBridge
    private var settingsCancellable: AnyCancellable?

    @Published var selectedSettingsTab: SettingsTab = .appearance
    @Published var permissions: PermissionSnapshot
    @Published var frontmostAppName: String = "桌面"
    @Published var pinsVisible: Bool = true
    @Published var activePinCount: Int = 0
    @Published var clickThroughPinCount: Int = 0
    @Published var lastStatusBanner: String?
    @Published var isRecordingActive: Bool = false
    @Published var isPreparingRecording: Bool = false
    @Published var isRecordingPaused: Bool = false
    @Published var recordingElapsedText: String = "00:00"

    private var settingsWindow: NSWindow?
    private var moduleStubPanel: NSPanel?
    var onClosePopover: (() -> Void)?

    init(
        settingsStore: SettingsStore = SettingsStore(),
        keychainStore: KeychainStore = KeychainStore()
    ) {
        let permissionChecker = PermissionChecker()
        let storage = SQLiteStore()
        let ocrService = OCRService()

        self.settingsStore = settingsStore
        self.keychainStore = keychainStore
        self.permissionChecker = permissionChecker
        self.hotKeyManager = HotKeyManager()
        self.exportManager = ExportDestinationManager()
        self.storage = storage
        self.captureService = CaptureService()
        self.ocrService = ocrService
        let configBridge = ClipboardConfigBridge(settings: settingsStore.settings)
        self.clipboardConfigBridge = configBridge
        self.clipboardService = ClipboardService(
            storage: storage,
            ocr: ocrService,
            configurationProvider: { configBridge.current }
        )
        self.aiService = AIEngineService(keychain: keychainStore)
        self.recorderService = RecorderService()
        self.selectionOverlayController = SelectionOverlayController()
        self.scrollCaptureController = ScrollCaptureController()
        self.pinWindowManager = PinWindowManager(settingsProvider: { settingsStore.settings })
        self.permissions = permissionChecker.currentStatus()
        self.frontmostAppName = L10n.text("桌面", "Desktop", language: settingsStore.settings.language)

        self.settingsCancellable = settingsStore.$settings.sink { [weak self] updated in
            configBridge.update(from: updated)
            guard let self else { return }
            let nextSig = (updated.theme, updated.liquidCrystalReadingMode, updated.syncIconWithTheme, updated.logoStyle)
            if let prev = self.lastAppliedAppearanceSignature,
               prev.0 == nextSig.0 && prev.1 == nextSig.1 && prev.2 == nextSig.2 && prev.3 == nextSig.3 {
                return
            }
            self.lastAppliedAppearanceSignature = nextSig
            self.applyAppIcon(
                theme: updated.theme,
                logoStyle: updated.logoStyle,
                syncIconWithTheme: updated.syncIconWithTheme
            )
            self.applyThemeAppearanceToAllWindows(updated.theme, palette: updated.resolvedPalette)
        }

        wirePinManagerCallbacks()
        settingsStore.settings.language.syncSystemAppleLanguagesPreference()
        applyAppIconForCurrentTheme()
        applyThemeAppearanceToAllWindows(settingsStore.settings.theme, palette: settingsStore.settings.resolvedPalette)
        refreshFrontmostApp()
    }

    func start() {
        hotKeyManager.register(combos: settingsStore.settings.resolvedHotkeyMap) { [weak self] action in
            self?.trigger(action)
        }
        Task {
            do {
                try await storage.initializeSchema()
            } catch {
                AppLogger.storage.error("Schema initialization failed: \(error.localizedDescription, privacy: .public)")
            }
            await clipboardService.startMonitoring()
        }
    }

    func shutdown() {
        captureSessionTask?.cancel()
        captureSessionTask = nil
        ocrRouteTask?.cancel()
        ocrRouteTask = nil
        activeWindowAITask?.cancel()
        activeWindowAITask = nil
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        ToolbarPopupMenuHelper.dismiss()
        SystemColorPanelBridge.shared.unbind(closePanel: true)
        selectionOverlayController.dismiss()
        scrollCaptureController.dismiss()
        scrollLightboxControllerStorage?.close()
        longImageStudioControllerStorage?.close()
        pinWindowManager.closeAllPins()
        splitWindowControllerStorage?.closeWindow()
        activeWindowAIControllerStorage?.close()
        superClipboardControllerStorage?.shutdown()
        shutdownRecorderComponents()
        hotKeyManager.teardown()
        // Synchronous STDIO MCP child teardown guarantees zero orphan subprocesses before applicationWillTerminate returns.
        aiService.terminateAllSubprocessesSynchronously()
        Task {
            await recorderService.discardCurrentRecording()
            await aiService.shutdown()
            await clipboardService.stopMonitoring()
        }
    }

    func refreshRuntimeStatus() {
        permissions = permissionChecker.currentStatus()
        refreshFrontmostApp()
    }

    func refreshFrontmostApp() {
        if let app = NSWorkspace.shared.frontmostApplication,
           app.bundleIdentifier != Bundle.main.bundleIdentifier,
           !WindowHitDetector.isSystemChromeApp(bundleID: app.bundleIdentifier, ownerName: app.localizedName),
           let name = app.localizedName {
            frontmostAppName = name
        }
    }

    func setTheme(_ theme: AppTheme) {
        settingsStore.settings.theme = theme
        applyAppIconForCurrentTheme()
        applyThemeAppearanceToAllWindows(theme, palette: settingsStore.settings.resolvedPalette)
    }

    func setLiquidCrystalReadingMode(_ mode: GlassReadingSurfaceMode) {
        settingsStore.settings.liquidCrystalReadingMode = mode
        applyThemeAppearanceToAllWindows(settingsStore.settings.theme, palette: settingsStore.settings.resolvedPalette)
    }

    func setCustomHotkey(_ combo: KeyCombo, for action: HotkeyAction) {
        settingsStore.settings.setCustomHotkey(combo, for: action)
        hotKeyManager.updateCombos(settingsStore.settings.resolvedHotkeyMap)
    }

    func resetHotkey(for action: HotkeyAction) {
        settingsStore.settings.resetHotkey(for: action)
        hotKeyManager.updateCombos(settingsStore.settings.resolvedHotkeyMap)
    }

    func resetAllHotkeys() {
        settingsStore.settings.resetAllHotkeys()
        hotKeyManager.updateCombos(settingsStore.settings.resolvedHotkeyMap)
    }

    func setHotkeysSuspendedForRecording(_ suspended: Bool) {
        hotKeyManager.setSuspended(suspended)
    }

    func applyThemeAppearanceToAllWindows(_ theme: AppTheme? = nil, palette: ThemePalette? = nil) {
        let resolvedTheme = theme ?? settingsStore.settings.theme
        let resolvedPalette = palette ?? resolvedTheme.palette(readingMode: settingsStore.settings.liquidCrystalReadingMode)
        FloatingDarkTooltipPresenter.shared.activePalette = resolvedPalette
        ThemeWindowStyler.applyGlobalAppearance(for: resolvedTheme)
        if let settingsWindow {
            ThemeWindowStyler.apply(theme: resolvedTheme, palette: resolvedPalette, to: settingsWindow, customTitlebar: false)
        }
        splitWindowControllerStorage?.applyThemeAppearance(resolvedTheme, palette: resolvedPalette)
        superClipboardControllerStorage?.applyThemeAppearance(resolvedTheme, palette: resolvedPalette)
        activeWindowAIControllerStorage?.applyThemeAppearance(resolvedTheme, palette: resolvedPalette)
        recordingStudioControllerStorage?.applyThemeAppearance(resolvedTheme, palette: resolvedPalette)
        longImageStudioControllerStorage?.applyThemeAppearance(resolvedTheme, palette: resolvedPalette)
        pinWindowManager.applyTheme(theme: resolvedTheme, palette: resolvedPalette, language: settingsStore.settings.language)
        if let moduleStubPanel {
            ThemeWindowStyler.apply(theme: resolvedTheme, palette: resolvedPalette, to: moduleStubPanel, customTitlebar: false)
        }
    }

    func setLanguage(_ language: AppLanguage) {
        settingsStore.settings.language = language
        language.syncSystemAppleLanguagesPreference()
        settingsWindow?.title = L10n.text("偏好设置", "Preferences", language: language)
        splitWindowControllerStorage?.applyLanguage(language)
        superClipboardControllerStorage?.applyLanguage(language)
        activeWindowAIControllerStorage?.applyLanguage(language)
        recordingStudioControllerStorage?.applyLanguage(language)
        pinWindowManager.applyTheme(
            theme: settingsStore.settings.theme,
            palette: settingsStore.settings.resolvedPalette,
            language: language
        )
        if frontmostAppName == "桌面" || frontmostAppName == "Desktop" {
            frontmostAppName = L10n.text("桌面", "Desktop", language: language)
        }
        ToastHUD.shared.show(
            L10n.text("已切换为简体中文界面", "Switched interface language to English", language: language),
            systemImage: "globe",
            palette: settingsStore.settings.resolvedPalette
        )
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        settingsStore.settings.launchAtLogin = enabled
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            AppLogger.core.warning("Launch-at-login sync skipped: \(error.localizedDescription, privacy: .public)")
        }
    }

    func setLogoStyle(_ style: AppLogoStyle) {
        guard settingsStore.settings.logoStyle != style else { return }
        settingsStore.settings.logoStyle = style
        applyAppIconForCurrentTheme()
    }

    func currentThemedAppIconImage(
        size: CGFloat = 512,
        theme: AppTheme? = nil,
        logoStyle: AppLogoStyle? = nil,
        syncIconWithTheme: Bool? = nil
    ) -> NSImage {
        let sync = syncIconWithTheme ?? settingsStore.settings.syncIconWithTheme
        let effectiveTheme = sync ? (theme ?? settingsStore.settings.theme) : .appleMonochrome
        let effectiveStyle = logoStyle ?? settingsStore.settings.logoStyle
        return BrandIcons.dockIconImage(
            for: effectiveTheme,
            style: effectiveStyle,
            size: size
        )
    }

    func applyAppIconForCurrentTheme() {
        applyAppIcon(
            theme: settingsStore.settings.theme,
            logoStyle: settingsStore.settings.logoStyle,
            syncIconWithTheme: settingsStore.settings.syncIconWithTheme
        )
    }

    func applyAppIcon(theme: AppTheme, logoStyle: AppLogoStyle, syncIconWithTheme: Bool) {
        let icon = currentThemedAppIconImage(
            size: 512,
            theme: theme,
            logoStyle: logoStyle,
            syncIconWithTheme: syncIconWithTheme
        )
        NSApp.applicationIconImage = icon
        let dockView = NSImageView(frame: NSRect(x: 0, y: 0, width: 128, height: 128))
        dockView.image = icon
        dockView.imageScaling = .scaleProportionallyUpOrDown
        NSApp.dockTile.contentView = dockView
        NSApp.dockTile.display()
        splitWindowControllerStorage?.updateMiniwindowIcon(icon)
        for box in minimizedDockWindows {
            box.window?.miniwindowImage = icon
        }
    }

    func registerWindowMinimizedToDock(_ window: NSWindow) {
        minimizedDockWindows.removeAll { $0.window == nil || $0.window === window }
        minimizedDockWindows.append(WeakWindowBox(window: window))
        window.miniwindowImage = currentThemedAppIconImage(size: 512)
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        applyAppIconForCurrentTheme()
        DispatchQueue.main.async { [weak self] in
            self?.applyAppIconForCurrentTheme()
        }
    }

    func registerWindowRestoredFromDock(_ window: NSWindow) {
        minimizedDockWindows.removeAll { $0.window == nil || $0.window === window }
        applyAppIconForCurrentTheme()
    }

    func registerWindowClosed(_ window: NSWindow) {
        minimizedDockWindows.removeAll { $0.window == nil || $0.window === window }
        let hasRemainingMinimized = minimizedDockWindows.contains { $0.window?.isMiniaturized == true }
        if !hasRemainingMinimized && NSApp.activationPolicy() == .regular {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func restoreMinimizedOrOpenMainWindow() -> Bool {
        minimizedDockWindows.removeAll { $0.window == nil }
        for box in minimizedDockWindows.reversed() {
            if let win = box.window, win.isMiniaturized {
                win.deminiaturize(nil)
                win.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                return true
            }
        }
        if let controller = splitWindowControllerStorage, controller.restoreFromDockIfAvailable() {
            return true
        }
        return false
    }

    func restoreClickThroughPins() {
        onClosePopover?()
        pinWindowManager.restoreAllClickThroughPins()
        ToastHUD.shared.show(
            L10n.text("已恢复全部穿透贴图交互", "Restored all click-through pins", language: settingsStore.settings.language),
            systemImage: "cursorarrow.click",
            palette: settingsStore.settings.resolvedPalette
        )
    }

    func trigger(_ action: HotkeyAction) {
        onClosePopover?()
        refreshRuntimeStatus()
        let lang = settingsStore.settings.language
        let resolvedPalette = settingsStore.settings.resolvedPalette

        switch action {
        case .captureArea:
            startCaptureSession(mode: .areaCapture)

        case .repeatLastCapture:
            if let saved = captureService.loadLastRegion() {
                startCaptureSession(mode: .repeatRegion(saved))
            } else {
                ToastHUD.shared.show(
                    L10n.text("暂无历史选区，已进入自由框选模式", "No previous region — entering freeform capture", language: lang),
                    systemImage: "crop",
                    palette: resolvedPalette
                )
                startCaptureSession(mode: .areaCapture)
            }

        case .colorPicker:
            startCaptureSession(mode: .colorPickerOnly)

        case .togglePins:
            guard pinWindowManager.activeCount > 0 else {
                ToastHUD.shared.show(
                    L10n.text("当前暂无桌面贴图", "No desktop pins active", language: lang),
                    systemImage: "pin.slash",
                    palette: resolvedPalette
                )
                return
            }
            pinsVisible = pinWindowManager.toggleAllVisibility()
            let count = pinWindowManager.activeCount
            let msg = pinsVisible
                ? L10n.text("已恢复显示 \(count) 张桌面贴图", "Restored \(count) desktop pin(s)", language: lang)
                : L10n.text("已临时隐藏 \(count) 张桌面贴图", "Hid \(count) desktop pin(s)", language: lang)
            lastStatusBanner = msg
            ToastHUD.shared.show(msg, systemImage: pinsVisible ? "pin.fill" : "pin.slash", palette: resolvedPalette)

        case .ocrArea:
            // If a Pin panel currently holds focus, route that Pin directly to OCR (`FR-03.3`)
            if let focusedPin = NSApp.keyWindow as? PinnedImagePanel {
                routeAssetToOCR(focusedPin.makeCurrentExportAsset())
                return
            }
            startCaptureSession(mode: .ocrCapture)

        case .askActiveWindow:
            // If a Pin panel currently holds focus, send that Pin directly to AI (`FR-03.3`)
            if let focusedPin = NSApp.keyWindow as? PinnedImagePanel {
                routeAssetToAI(focusedPin.makeCurrentExportAsset())
                return
            }
            startActiveWindowAIFlow()

        case .recordScreen:
            handleRecordScreenTrigger()

        case .clipboardHistory:
            superClipboardController.toggleOrPresent()
        }
    }

    // MARK: - Sub-PRD 02 Capture & Pin Orchestration

    private func wirePinManagerCallbacks() {
        pinWindowManager.onPinStateChanged = { [weak self] count, visible, clickThrough in
            guard let self else { return }
            self.activePinCount = count
            self.pinsVisible = visible
            self.clickThroughPinCount = clickThrough
            self.captureService.updatePinState(activeCount: count, visible: visible)
        }

        pinWindowManager.onRequestCopyAsset = { [weak self] asset in
            self?.copyAssetToPasteboardAndIngest(asset)
            if let self {
                let s = self.settingsStore.settings
                ToastHUD.shared.show(
                    L10n.text("已复制贴图到剪贴板", "Copied pin to clipboard", language: s.language),
                    systemImage: "doc.on.doc",
                    palette: s.resolvedPalette
                )
            }
        }

        pinWindowManager.onRequestSaveAsset = { [weak self] asset, overrideMode, format, panel in
            self?.saveAssetToDisk(asset, overrideMode: overrideMode, format: format, associatedPin: panel)
        }

        pinWindowManager.onRequestOCRAsset = { [weak self] asset in
            self?.routeAssetToOCR(asset)
        }

        pinWindowManager.onRequestAIAsset = { [weak self] asset in
            self?.routeAssetToAI(asset)
        }

        pinWindowManager.onRequestRecordRegion = { [weak self] region in
            self?.captureService.saveLastRegion(region)
            self?.routeRegionToRecorder(region)
        }

        pinWindowManager.onRequestScrollCaptureRegion = { [weak self] region in
            self?.captureService.saveLastRegion(region)
            self?.routeRegionToScrollCapture(region)
        }
    }

    func cancelPendingCaptureAndDismissOverlay() {
        captureSessionTask?.cancel()
        captureSessionTask = nil
        selectionOverlayController.dismiss()
        scrollCaptureController.dismiss()
    }

    private func startCaptureSession(mode: SelectionOverlayMode) {
        recordingLaunchTask?.cancel()
        recordingLaunchTask = nil
        recordingSetupController.dismiss()
        scrollCaptureController.dismiss()
        NSCursor.crosshair.set()

        captureSessionTask?.cancel()
        captureSessionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: 40_000_000)
            guard !Task.isCancelled else { return }
            do {
                let snapshots = try await self.captureService.captureAllDisplays()
                guard !Task.isCancelled, !self.recordingSetupController.isPresented else { return }
                self.markScreenRecordingGranted()
                self.selectionOverlayController.present(
                    snapshots: snapshots,
                    mode: mode,
                    settings: self.settingsStore.settings
                ) { [weak self] action in
                    self?.handleCaptureCompletion(action)
                }
            } catch is CancellationError {
                return
            } catch let error as ScreenMindError {
                guard !Task.isCancelled else { return }
                NSCursor.arrow.set()
                if case .permissionDenied(.screenRecording) = error {
                    self.permissions = self.permissionChecker.currentStatus()
                    self.presentScreenRecordingPermissionAlert()
                } else {
                    AppLogger.app.error("Capture start failed: \(error.localizedDescription, privacy: .public)")
                    ToastHUD.shared.show(error.localizedDescription, systemImage: "exclamationmark.triangle", palette: self.settingsStore.settings.resolvedPalette)
                }
            } catch {
                guard !Task.isCancelled else { return }
                NSCursor.arrow.set()
                AppLogger.app.error("Unexpected capture failure: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show(
                    L10n.text("截屏启动失败：\(error.localizedDescription)", "Capture failed: \(error.localizedDescription)", language: self.settingsStore.settings.language),
                    systemImage: "exclamationmark.triangle",
                    palette: self.settingsStore.settings.resolvedPalette
                )
            }
        }
    }

    private func handleCaptureCompletion(_ action: CaptureCompletionAction) {
        let palette = settingsStore.settings.resolvedPalette
        let lang = settingsStore.settings.language

        switch action {
        case let .pinAndCopy(asset):
            if let region = asset.region { captureService.saveLastRegion(region) }
            pinWindowManager.pin(asset: asset)
            copyAssetToPasteboardAndIngest(asset)
            let msg = L10n.text("已贴图置顶并复制到剪贴板", "Pinned to desktop & copied to clipboard", language: lang)
            lastStatusBanner = msg
            ToastHUD.shared.show(msg, systemImage: "pin.fill", palette: palette)

        case let .pinOnly(asset):
            if let region = asset.region { captureService.saveLastRegion(region) }
            pinWindowManager.pin(asset: asset)
            let msg = L10n.text("已贴图置顶到桌面", "Pinned to desktop", language: lang)
            lastStatusBanner = msg
            ToastHUD.shared.show(msg, systemImage: "pin.fill", palette: palette)

        case let .copyOnly(asset):
            if let region = asset.region { captureService.saveLastRegion(region) }
            copyAssetToPasteboardAndIngest(asset)
            let msg = L10n.text("已复制截图到剪贴板", "Copied screenshot to clipboard", language: lang)
            lastStatusBanner = msg
            ToastHUD.shared.show(msg, systemImage: "doc.on.doc", palette: palette)

        case let .saveLocal(asset, overrideMode, format):
            if let region = asset.region { captureService.saveLastRegion(region) }
            saveAssetToDisk(asset, overrideMode: overrideMode, format: format, associatedPin: nil)

        case let .handoffOCR(asset):
            if let region = asset.region { captureService.saveLastRegion(region) }
            routeAssetToOCR(asset)

        case let .handoffAI(asset):
            if let region = asset.region { captureService.saveLastRegion(region) }
            routeAssetToAI(asset)

        case let .handoffRecorder(region):
            captureService.saveLastRegion(region)
            routeRegionToRecorder(region)

        case let .pickedColor(color, format):
            lastStatusBanner = L10n.text("已取色 \(color.formatted(as: format))", "Picked color \(color.formatted(as: format))", language: lang)

        case let .scrollCaptureRequested(region):
            captureService.saveLastRegion(region)
            routeRegionToScrollCapture(region)

        case .cancelled:
            break
        }
    }

    func routeRegionToScrollCapture(_ region: CaptureRegionDescriptor) {
        let currentSettings = settingsStore.settings
        scrollCaptureController.start(
            region: region,
            settings: currentSettings,
            onAutoIngestCompleted: { [weak self] asset in
                guard let self, let pngData = asset.pngData() else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    await self.clipboardService.ingestCapturedImage(
                        pngData: pngData,
                        pixelSize: asset.pixelSize,
                        sourceAppName: AppConstants.appName
                    )
                }
            },
            onOpenLightbox: { [weak self] asset in
                guard let self else { return }
                let lightbox = self.scrollLightboxControllerStorage ?? {
                    let ctrl = ImagePreviewLightboxController(settingsStore: self.settingsStore)
                    self.scrollLightboxControllerStorage = ctrl
                    return ctrl
                }()
                lightbox.present(asset: asset, anchorWindow: nil)
            },
            onResult: { [weak self] result in
                guard let self else { return }
                let palette = self.settingsStore.settings.resolvedPalette
                let lang = self.settingsStore.settings.language
                switch result {
                case let .copy(asset):
                    self.copyAssetToPasteboardAndIngest(asset)
                    let msg = L10n.text("已复制滚动截图到剪贴板", "Copied scrolling capture", language: lang)
                    self.lastStatusBanner = msg
                    ToastHUD.shared.show(msg, systemImage: "doc.on.doc", palette: palette)

                case let .save(asset, overrideMode, format):
                    self.saveAssetToDisk(asset, overrideMode: overrideMode, format: format, associatedPin: nil)

                case let .pin(asset):
                    self.pinWindowManager.pin(asset: asset)
                    let msg = L10n.text("已贴图置顶到桌面", "Pinned to desktop", language: lang)
                    self.lastStatusBanner = msg
                    ToastHUD.shared.show(msg, systemImage: "pin.fill", palette: palette)

                case let .ocr(asset):
                    self.routeAssetToOCR(asset)

                case let .askAI(asset):
                    self.routeAssetToAI(asset)

                case let .openStudio(asset, initialTab):
                    self.openLongImageStudio(asset: asset, initialTab: initialTab)

                case .cancelled:
                    break
                }
            }
        )
    }

    func openLongImageStudio(
        asset: CapturedImageAsset,
        initialTab: LongImageStudioInitialTab,
        showRecaptureScrollButton: Bool = true,
        onConfirmEdit: ((CapturedImageAsset, Bool) -> Void)? = nil
    ) {
        let controller = longImageStudioControllerStorage ?? {
            let ctrl = LongImageStudioWindowController(settingsStore: settingsStore)
            ctrl.onRequestCopy = { [weak self] edited in
                guard let self else { return }
                self.copyAssetToPasteboardAndIngest(edited)
                let lang = self.settingsStore.settings.language
                let msg = L10n.text("已复制图像到剪贴板", "Copied image to clipboard", language: lang)
                ToastHUD.shared.show(msg, systemImage: "doc.on.doc", palette: self.settingsStore.settings.resolvedPalette)
            }
            ctrl.onRequestSave = { [weak self] edited, mode, format in
                self?.saveAssetToDisk(edited, overrideMode: mode, format: format, associatedPin: nil)
            }
            ctrl.onRequestPin = { [weak self] edited in
                guard let self else { return }
                self.pinWindowManager.pin(asset: edited)
                let lang = self.settingsStore.settings.language
                ToastHUD.shared.show(
                    L10n.text("已贴图置顶到桌面", "Pinned to desktop", language: lang),
                    systemImage: "pin.fill",
                    palette: self.settingsStore.settings.resolvedPalette
                )
            }
            ctrl.onRequestOCR = { [weak self] edited in
                self?.routeAssetToOCR(edited)
            }
            ctrl.onRequestAI = { [weak self] edited in
                self?.routeAssetToAI(edited)
            }
            ctrl.onRequestOpenSettings = { [weak self] in
                self?.openSettings()
            }
            ctrl.onRequestNewScrollCapture = { [weak self] in
                self?.trigger(.captureArea)
            }
            self.longImageStudioControllerStorage = ctrl
            return ctrl
        }()
        controller.present(
            asset: asset,
            initialTab: initialTab,
            showRecaptureScrollButton: showRecaptureScrollButton,
            onConfirmEdit: onConfirmEdit
        )
    }

    private func saveAssetToDisk(
        _ asset: CapturedImageAsset,
        overrideMode: ExportSaveMode?,
        format: ImageExportFormat = .png,
        associatedPin: PinnedImagePanel?
    ) {
        let palette = settingsStore.settings.resolvedPalette
        let lang = settingsStore.settings.language
        let encodedData: Data?
        switch format {
        case .png:
            encodedData = asset.pngData()
        case .jpeg:
            encodedData = asset.jpegData(compressionQuality: 0.90)
        }
        guard let imageData = encodedData else {
            let label = format == .jpeg ? "JPEG" : "PNG"
            ToastHUD.shared.show(
                L10n.text("\(label) 编码失败，无法保存图像", "Failed to encode \(label) image", language: lang),
                systemImage: "exclamationmark.triangle",
                palette: palette
            )
            return
        }

        do {
            guard let targetURL = try exportManager.resolveExportFileURL(
                category: .screenshot,
                suggestedFileName: Self.timestampedScreenshotFileName(extension: format.fileExtension),
                allowedContentTypes: [format.contentType],
                settings: settingsStore.settings,
                overrideMode: overrideMode
            ) else {
                return
            }
            try imageData.write(to: targetURL, options: .atomic)
            associatedPin?.updateSavedFileURL(targetURL)
            lastStatusBanner = L10n.text("已保存截图：\(targetURL.lastPathComponent)", "Saved screenshot: \(targetURL.lastPathComponent)", language: lang)
            ToastHUD.shared.show(
                L10n.text("已保存 \(targetURL.lastPathComponent)", "Saved \(targetURL.lastPathComponent)", language: lang),
                systemImage: "square.and.arrow.down",
                palette: palette
            )
            AppLogger.capture.info("Saved screenshot to \(targetURL.path, privacy: .private)")
        } catch {
            AppLogger.capture.error("Failed to save screenshot: \(error.localizedDescription, privacy: .public)")
            ToastHUD.shared.show(
                L10n.text("保存失败：\(error.localizedDescription)", "Save failed: \(error.localizedDescription)", language: lang),
                systemImage: "exclamationmark.triangle",
                palette: palette
            )
        }
    }

    func routeAssetToOCR(
        _ asset: CapturedImageAsset,
        initialRightMode: SplitRightPaneMode = .aiChat,
        autoTriggerTranslation: Bool = false
    ) {
        let palette = settingsStore.settings.resolvedPalette
        let lang = settingsStore.settings.language
        guard let pngData = asset.pngData() else {
            ToastHUD.shared.show(
                L10n.text("图像编码失败，无法执行 OCR", "Image encoding failed for OCR", language: lang),
                systemImage: "exclamationmark.triangle",
                palette: palette
            )
            return
        }

        ocrRouteTask?.cancel()
        ocrRouteTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await self.ocrService.recognizeLocal(imageData: pngData)
                guard !Task.isCancelled else { return }

                // Always persist the captured screenshot into Super Clipboard history
                await self.clipboardService.ingestCapturedImage(
                    pngData: pngData,
                    pixelSize: asset.pixelSize,
                    sourceAppName: AppConstants.appName
                )

                // Always persist non-empty OCR text into Super Clipboard history; also copy to system pasteboard when autoCopyAfterOCR is enabled
                if !result.text.isEmpty {
                    let finalText = self.settingsStore.settings.mergeOCRLineBreaksByDefault
                        ? OCRTextProcessor.mergeParagraphLineBreaks(result.text)
                        : result.text
                    if self.settingsStore.settings.autoCopyAfterOCR {
                        await self.clipboardService.copyTextMarkedInternal(finalText)
                    }
                    await self.clipboardService.ingestCapturedText(finalText, sourceAppName: AppConstants.appName)
                }
                self.lastStatusBanner = L10n.text(
                    "Vision OCR 完成（\(result.durationMilliseconds)ms · \(result.text.count) 字符）",
                    "Vision OCR finished (\(result.durationMilliseconds)ms · \(result.text.count) chars)",
                    language: lang
                )
                self.splitWindowController.present(
                    asset: asset,
                    ocrResult: result,
                    initialRightMode: initialRightMode,
                    autoTriggerTranslation: autoTriggerTranslation
                )
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                NSCursor.arrow.set()
                AppLogger.ocr.error("OCR recognition failed: \(error.localizedDescription, privacy: .public)")
                self.splitWindowController.present(
                    asset: asset,
                    ocrResult: OCRResult(text: "", durationMilliseconds: 0),
                    initialRightMode: initialRightMode
                )
                self.splitWindowController.viewModel.ocrErrorBanner = error.localizedDescription
            }
        }
    }

    func routeAssetToAI(_ asset: CapturedImageAsset) {
        let sizeText = "\(Int(asset.pixelSize.width)) × \(Int(asset.pixelSize.height))"
        AppLogger.ai.info("AI handoff received captured asset (\(sizeText, privacy: .public) px)")
        lastStatusBanner = L10n.text(
            "已携带截图进入双栏 AI 问答（\(sizeText) px）",
            "Opened AI Workbench with screenshot (\(sizeText) px)",
            language: settingsStore.settings.language
        )
        splitWindowController.present(
            asset: asset,
            ocrResult: nil,
            initialRightMode: .aiChat,
            focusComposer: true
        )
    }

    func expandActiveWindowToSplitWindow(
        asset: CapturedImageAsset,
        ocrResult: OCRResult?,
        messages: [ChatDisplayMessage]
    ) {
        splitWindowController.present(
            asset: asset,
            ocrResult: ocrResult,
            initialRightMode: .aiChat,
            prefilledMessages: messages
        )
    }

    private func startActiveWindowAIFlow() {
        let targetAppName = frontmostAppName
        let onlyFrontmost = settingsStore.settings.activeWindowAIOnlyFrontmost
        let palette = settingsStore.settings.resolvedPalette
        let lang = settingsStore.settings.language

        activeWindowAITask?.cancel()
        activeWindowAITask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                var captured = try await self.captureService.captureFrontmostWindow()
                guard !Task.isCancelled else { return }
                if captured == nil && !onlyFrontmost {
                    let displays = try await self.captureService.captureAllDisplays()
                    guard !Task.isCancelled else { return }
                    let mouse = NSEvent.mouseLocation
                    if let display = displays.first(where: { $0.appKitFrame.contains(mouse) }) ?? displays.first {
                        captured = CapturedImageAsset(
                            cgImage: display.cgImage,
                            logicalSize: display.appKitFrame.size,
                            backingScaleFactor: display.backingScaleFactor,
                            sourceTitle: targetAppName
                        )
                    }
                }
                self.markScreenRecordingGranted()

                guard let asset = captured else {
                    ToastHUD.shared.show(
                        L10n.text("未检测到可抓取的前台活动窗口，请先切换至目标软件后重试", "No active window detected — switch to target app and try again", language: lang),
                        systemImage: "macwindow",
                        palette: palette
                    )
                    return
                }

                var ocrResult: OCRResult?
                if let png = asset.pngData() {
                    ocrResult = try? await self.ocrService.recognizeLocal(imageData: png)
                }
                guard !Task.isCancelled else { return }
                self.lastStatusBanner = L10n.text(
                    "已抓取活动窗口：\(asset.sourceTitle ?? targetAppName)",
                    "Captured active window: \(asset.sourceTitle ?? targetAppName)",
                    language: lang
                )
                self.activeWindowAIController.present(
                    asset: asset,
                    ocrResult: ocrResult,
                    sourceAppName: asset.sourceTitle ?? targetAppName
                )
            } catch is CancellationError {
                return
            } catch let error as ScreenMindError {
                guard !Task.isCancelled else { return }
                NSCursor.arrow.set()
                if case .permissionDenied(.screenRecording) = error {
                    self.permissions = self.permissionChecker.currentStatus()
                    self.presentScreenRecordingPermissionAlert()
                } else {
                    AppLogger.ai.error("Active window capture failed: \(error.localizedDescription, privacy: .public)")
                    ToastHUD.shared.show(error.localizedDescription, systemImage: "exclamationmark.triangle", palette: palette)
                }
            } catch {
                guard !Task.isCancelled else { return }
                NSCursor.arrow.set()
                AppLogger.ai.error("Active window capture failed: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show(
                    L10n.text("抓取活动窗口失败：\(error.localizedDescription)", "Active window capture failed: \(error.localizedDescription)", language: lang),
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
            }
        }
    }

    private func routeRegionToRecorder(_ region: CaptureRegionDescriptor) {
        startDirectRegionRecording(region: region)
    }

    func markScreenRecordingGrantedForRecorder() {
        markScreenRecordingGranted()
    }

    func presentScreenRecordingPermissionAlertForRecorder() {
        presentScreenRecordingPermissionAlert()
    }

    private func markScreenRecordingGranted() {
        if !permissions.screenRecording {
            permissions = PermissionSnapshot(
                screenRecording: true,
                accessibility: permissions.accessibility,
                microphone: permissions.microphone,
                speechRecognition: permissions.speechRecognition
            )
        }
    }

    func revealCurrentAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    func relaunchSelf() {
        let appURL = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, _ in
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
        }
    }

    private func presentScreenRecordingPermissionAlert() {
        let lang = settingsStore.settings.language
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.text(
            "需要刷新「屏幕录制」授权",
            "Screen Recording Permission Required",
            language: lang
        )
        alert.informativeText = L10n.text(
            """
            macOS 拒绝了当前 ScreenMind 版本的屏幕录制访问。

            • 若「系统设置 → 隐私与安全性 → 录屏与系统录音」中 ScreenMind 开关看起来已开启，说明它绑定的是更新前的旧版本签名：
              1) 请选中 ScreenMind.app 点击列表左下角「-」移除旧条目；
              2) 点击下方「在 Finder 中显示当前 App」，将当前 ScreenMind.app 拖入列表（或点「+」添加）；
              3) 返回点击「重启 ScreenMind」立即生效。
            """,
            """
            macOS denied Screen Recording access for this build of ScreenMind.

            • If ScreenMind already appears enabled in System Settings → Privacy & Security → Screen & System Audio Recording, macOS may still be bound to an older build signature:
              1) Select ScreenMind.app and click "−" to remove the stale entry;
              2) Click "Reveal App in Finder" below and drag the current ScreenMind.app into the list (or click "+");
              3) Click "Relaunch ScreenMind" to apply immediately.
            """,
            language: lang
        )
        alert.addButton(withTitle: L10n.text("前往系统设置授权", "Open System Settings", language: lang))
        alert.addButton(withTitle: L10n.text("在 Finder 中显示当前 App", "Reveal App in Finder", language: lang))
        alert.addButton(withTitle: L10n.text("重启 ScreenMind", "Relaunch ScreenMind", language: lang))
        alert.addButton(withTitle: L10n.text("稍后", "Later", language: lang))
        alert.window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            permissionChecker.openSystemSettings(for: .screenRecording)
        case .alertSecondButtonReturn:
            revealCurrentAppInFinder()
            permissionChecker.openSystemSettings(for: .screenRecording)
        case .alertThirdButtonReturn:
            relaunchSelf()
        default:
            break
        }
    }

    private static func timestampedScreenshotFileName(extension ext: String = "png") -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "ScreenMind-\(formatter.string(from: Date())).\(ext)"
    }

    // MARK: - Settings & Stubs

    func openSettings(tab: SettingsTab? = nil) {
        onClosePopover?()
        refreshRuntimeStatus()
        if let tab { selectedSettingsTab = tab }

        if let window = settingsWindow {
            window.title = L10n.text("偏好设置", "Preferences", language: settingsStore.settings.language)
            ThemeWindowStyler.apply(theme: settingsStore.settings.theme, palette: settingsStore.settings.resolvedPalette, to: window, customTitlebar: false)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let contentView = SettingsWindowView(coordinator: self)
        let hosting = NSHostingController(rootView: contentView)
        let window = NSWindow(contentViewController: hosting)
        window.title = L10n.text("偏好设置", "Preferences", language: settingsStore.settings.language)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        ThemeWindowStyler.apply(theme: settingsStore.settings.theme, palette: settingsStore.settings.resolvedPalette, to: window, customTitlebar: false)
        window.setContentSize(NSSize(width: 760, height: 540))
        window.minSize = NSSize(width: 720, height: 500)
        window.center()
        window.isReleasedWhenClosed = false
        self.settingsWindow = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func pickCustomDirectory(for category: ExportCategory) {
        let lang = settingsStore.settings.language
        if let picked = exportManager.pickDefaultDirectory(for: category, currentSettings: settingsStore.settings) {
            settingsStore.settings.setCustomDirectory(picked, for: category)
            let path = settingsStore.settings.displayPath(for: category)
            let catName = category.localizedDisplayName(for: lang)
            lastStatusBanner = L10n.text(
                "已更新\(catName)默认路径：\(path)",
                "Updated default \(catName) folder: \(path)",
                language: lang
            )
        }
    }

    func resetDefaultDirectory(for category: ExportCategory) {
        let lang = settingsStore.settings.language
        settingsStore.resetExportDirectory(for: category)
        let catName = category.localizedDisplayName(for: lang)
        lastStatusBanner = L10n.text(
            "已恢复\(catName)初始默认路径：\(category.initialDefaultDisplayPath)",
            "Restored default \(catName) folder: \(category.initialDefaultDisplayPath)",
            language: lang
        )
    }

    private func presentModuleStub(title: String, subtitle: String) {
        lastStatusBanner = title
        let view = ModuleStubSheetView(
            title: title,
            subtitle: subtitle,
            palette: settingsStore.settings.resolvedPalette,
            language: settingsStore.settings.language,
            onOpenSettings: { [weak self] in
                self?.moduleStubPanel?.close()
                self?.openSettings(tab: .appearance)
            },
            onClose: { [weak self] in
                self?.moduleStubPanel?.close()
            }
        )
        let hosting = NSHostingController(rootView: view)
        let panel: NSPanel
        if let existing = moduleStubPanel {
            existing.contentViewController = hosting
            panel = existing
        } else {
            let created = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 186),
                styleMask: [.titled, .closable, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.level = .floating
            created.isReleasedWhenClosed = false
            created.contentViewController = hosting
            self.moduleStubPanel = created
            panel = created
        }
        panel.title = AppConstants.appName
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
