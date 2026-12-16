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
    let pinWindowManager: PinWindowManager

    // Sub-PRD 03, 04 & 05 UI controllers (stored optionally so `shutdown()` never instantiates unopened controllers)
    private var splitWindowControllerStorage: OCRAISplitWindowController?
    private var activeWindowAIControllerStorage: ActiveWindowAIController?
    var superClipboardControllerStorage: SuperClipboardWindowController?
    let recordingSetupController = RecordingSetupOverlayController()
    let recordingHUDController = RecordingActiveHUDController()
    var recordingStudioControllerStorage: RecordingStudioWindowController?
    var recordingTelemetryTask: Task<Void, Never>?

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
        self.pinWindowManager = PinWindowManager(settingsProvider: { settingsStore.settings })
        self.permissions = permissionChecker.currentStatus()

        self.settingsCancellable = settingsStore.$settings.sink { [weak self] updated in
            configBridge.update(from: updated)
            self?.applyThemeAppearanceToAllWindows(updated.theme)
        }

        wirePinManagerCallbacks()
        settingsStore.settings.language.syncSystemAppleLanguagesPreference()
        applyAppIconForCurrentTheme()
        applyThemeAppearanceToAllWindows(settingsStore.settings.theme)
        refreshFrontmostApp()
    }

    func start() {
        hotKeyManager.registerDefaults { [weak self] action in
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
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        selectionOverlayController.dismiss()
        pinWindowManager.closeAllPins()
        splitWindowControllerStorage?.closeWindow()
        activeWindowAIControllerStorage?.close()
        superClipboardControllerStorage?.shutdown()
        shutdownRecorderComponents()
        hotKeyManager.unregisterAll()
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
           let name = app.localizedName {
            frontmostAppName = name
        }
    }

    func setTheme(_ theme: AppTheme) {
        settingsStore.settings.theme = theme
        applyAppIconForCurrentTheme()
        applyThemeAppearanceToAllWindows(theme)
    }

    func setLiquidCrystalReadingMode(_ mode: GlassReadingSurfaceMode) {
        settingsStore.settings.liquidCrystalReadingMode = mode
    }

    func applyThemeAppearanceToAllWindows(_ theme: AppTheme? = nil) {
        let resolvedTheme = theme ?? settingsStore.settings.theme
        ThemeWindowStyler.applyGlobalAppearance(for: resolvedTheme)
        if let settingsWindow {
            ThemeWindowStyler.apply(theme: resolvedTheme, to: settingsWindow, customTitlebar: false)
        }
        splitWindowControllerStorage?.applyThemeAppearance(resolvedTheme)
        superClipboardControllerStorage?.applyThemeAppearance(resolvedTheme)
        activeWindowAIControllerStorage?.applyThemeAppearance(resolvedTheme)
        recordingStudioControllerStorage?.applyThemeAppearance(resolvedTheme)
        if let moduleStubPanel {
            ThemeWindowStyler.apply(theme: resolvedTheme, to: moduleStubPanel, customTitlebar: false)
        }
    }

    func setLanguage(_ language: AppLanguage) {
        settingsStore.settings.language = language
        language.syncSystemAppleLanguagesPreference()
        settingsWindow?.title = L10n.text("偏好设置", "Preferences", language: language)
        ToastHUD.shared.show(
            L10n.text("已切换为简体中文界面", "Switched interface language to English", language: language),
            systemImage: "globe",
            palette: settingsStore.settings.theme.palette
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

    func applyAppIconForCurrentTheme() {
        let theme = settingsStore.settings.syncIconWithTheme ? settingsStore.settings.theme : .appleMonochrome
        NSApp.applicationIconImage = BrandIcons.appIconImage(for: theme, size: 256)
    }

    func restoreClickThroughPins() {
        onClosePopover?()
        pinWindowManager.restoreAllClickThroughPins()
        ToastHUD.shared.show("已恢复全部穿透贴图交互", systemImage: "cursorarrow.click", palette: settingsStore.settings.theme.palette)
    }

    func trigger(_ action: HotkeyAction) {
        onClosePopover?()
        refreshRuntimeStatus()

        switch action {
        case .captureArea:
            startCaptureSession(mode: .areaCapture)

        case .repeatLastCapture:
            if let saved = captureService.loadLastRegion() {
                startCaptureSession(mode: .repeatRegion(saved))
            } else {
                ToastHUD.shared.show(
                    "暂无历史选区，已进入自由框选模式",
                    systemImage: "crop",
                    palette: settingsStore.settings.theme.palette
                )
                startCaptureSession(mode: .areaCapture)
            }

        case .colorPicker:
            startCaptureSession(mode: .colorPickerOnly)

        case .togglePins:
            guard pinWindowManager.activeCount > 0 else {
                ToastHUD.shared.show("当前暂无桌面贴图", systemImage: "pin.slash", palette: settingsStore.settings.theme.palette)
                return
            }
            pinsVisible = pinWindowManager.toggleAllVisibility()
            let msg = pinsVisible
                ? "已恢复显示 \(pinWindowManager.activeCount) 张桌面贴图"
                : "已临时隐藏 \(pinWindowManager.activeCount) 张桌面贴图"
            lastStatusBanner = msg
            ToastHUD.shared.show(msg, systemImage: pinsVisible ? "pin.fill" : "pin.slash", palette: settingsStore.settings.theme.palette)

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
            if let palette = self?.settingsStore.settings.theme.palette {
                ToastHUD.shared.show("已复制贴图到剪贴板", systemImage: "doc.on.doc", palette: palette)
            }
        }

        pinWindowManager.onRequestSaveAsset = { [weak self] asset, overrideMode, panel in
            self?.saveAssetToDisk(asset, overrideMode: overrideMode, associatedPin: panel)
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
    }

    private func startCaptureSession(mode: SelectionOverlayMode) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: 40_000_000)
            do {
                let snapshots = try await self.captureService.captureAllDisplays()
                self.markScreenRecordingGranted()
                self.selectionOverlayController.present(
                    snapshots: snapshots,
                    mode: mode,
                    settings: self.settingsStore.settings
                ) { [weak self] action in
                    self?.handleCaptureCompletion(action)
                }
            } catch let error as ScreenMindError {
                if case .permissionDenied(.screenRecording) = error {
                    self.permissions = self.permissionChecker.currentStatus()
                    self.presentScreenRecordingPermissionAlert()
                } else {
                    AppLogger.app.error("Capture start failed: \(error.localizedDescription, privacy: .public)")
                    ToastHUD.shared.show(error.localizedDescription, systemImage: "exclamationmark.triangle", palette: self.settingsStore.settings.theme.palette)
                }
            } catch {
                AppLogger.app.error("Unexpected capture failure: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show("截屏启动失败：\(error.localizedDescription)", systemImage: "exclamationmark.triangle", palette: self.settingsStore.settings.theme.palette)
            }
        }
    }

    private func handleCaptureCompletion(_ action: CaptureCompletionAction) {
        let palette = settingsStore.settings.theme.palette

        switch action {
        case let .pinAndCopy(asset):
            if let region = asset.region { captureService.saveLastRegion(region) }
            pinWindowManager.pin(asset: asset)
            copyAssetToPasteboardAndIngest(asset)
            lastStatusBanner = "已贴图置顶并复制到剪贴板"
            ToastHUD.shared.show("已贴图置顶并复制到剪贴板", systemImage: "pin.fill", palette: palette)

        case let .pinOnly(asset):
            if let region = asset.region { captureService.saveLastRegion(region) }
            pinWindowManager.pin(asset: asset)
            lastStatusBanner = "已贴图置顶到桌面"
            ToastHUD.shared.show("已贴图置顶到桌面", systemImage: "pin.fill", palette: palette)

        case let .copyOnly(asset):
            if let region = asset.region { captureService.saveLastRegion(region) }
            copyAssetToPasteboardAndIngest(asset)
            lastStatusBanner = "已复制截图到剪贴板"
            ToastHUD.shared.show("已复制截图到剪贴板", systemImage: "doc.on.doc", palette: palette)

        case let .saveLocal(asset, overrideMode):
            if let region = asset.region { captureService.saveLastRegion(region) }
            saveAssetToDisk(asset, overrideMode: overrideMode, associatedPin: nil)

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
            lastStatusBanner = "已取色 \(color.formatted(as: format))"

        case .scrollCaptureRequested:
            ToastHUD.shared.show("滚动长截图将在后续增强迭代中支持", systemImage: "arrow.up.and.down.text.horizontal", palette: palette)

        case .cancelled:
            break
        }
    }

    private func saveAssetToDisk(
        _ asset: CapturedImageAsset,
        overrideMode: ExportSaveMode?,
        associatedPin: PinnedImagePanel?
    ) {
        let palette = settingsStore.settings.theme.palette
        guard let pngData = asset.pngData() else {
            ToastHUD.shared.show("PNG 编码失败，无法保存图像", systemImage: "exclamationmark.triangle", palette: palette)
            return
        }

        do {
            guard let targetURL = try exportManager.resolveExportFileURL(
                category: .screenshot,
                suggestedFileName: Self.timestampedScreenshotFileName(),
                allowedContentTypes: [.png],
                settings: settingsStore.settings,
                overrideMode: overrideMode
            ) else {
                return
            }
            try pngData.write(to: targetURL, options: .atomic)
            associatedPin?.updateSavedFileURL(targetURL)
            lastStatusBanner = "已保存截图：\(targetURL.lastPathComponent)"
            ToastHUD.shared.show("已保存 \(targetURL.lastPathComponent)", systemImage: "square.and.arrow.down", palette: palette)
            AppLogger.capture.info("Saved screenshot to \(targetURL.path, privacy: .private)")
        } catch {
            AppLogger.capture.error("Failed to save screenshot: \(error.localizedDescription, privacy: .public)")
            ToastHUD.shared.show("保存失败：\(error.localizedDescription)", systemImage: "exclamationmark.triangle", palette: palette)
        }
    }

    func routeAssetToOCR(
        _ asset: CapturedImageAsset,
        initialRightMode: SplitRightPaneMode = .aiChat,
        autoTriggerTranslation: Bool = false
    ) {
        let palette = settingsStore.settings.theme.palette
        guard let pngData = asset.pngData() else {
            ToastHUD.shared.show("图像编码失败，无法执行 OCR", systemImage: "exclamationmark.triangle", palette: palette)
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await self.ocrService.recognizeLocal(imageData: pngData)
                if self.settingsStore.settings.autoCopyAfterOCR && !result.text.isEmpty {
                    let finalText = self.settingsStore.settings.mergeOCRLineBreaksByDefault
                        ? OCRTextProcessor.mergeParagraphLineBreaks(result.text)
                        : result.text
                    await self.clipboardService.copyTextMarkedInternal(finalText)
                    await self.clipboardService.ingestCapturedText(finalText, sourceAppName: AppConstants.appName)
                }
                self.lastStatusBanner = "Vision OCR 完成（\(result.durationMilliseconds)ms · \(result.text.count) 字符）"
                self.splitWindowController.present(
                    asset: asset,
                    ocrResult: result,
                    initialRightMode: initialRightMode,
                    autoTriggerTranslation: autoTriggerTranslation
                )
            } catch {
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
        lastStatusBanner = "已携带截图进入双栏 AI 问答（\(sizeText) px）"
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
        let palette = settingsStore.settings.theme.palette

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                var captured = try await self.captureService.captureFrontmostWindow()
                if captured == nil && !onlyFrontmost {
                    let displays = try await self.captureService.captureAllDisplays()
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
                        "未检测到可抓取的前台活动窗口，请先切换至目标软件后重试",
                        systemImage: "macwindow",
                        palette: palette
                    )
                    return
                }

                var ocrResult: OCRResult?
                if let png = asset.pngData() {
                    ocrResult = try? await self.ocrService.recognizeLocal(imageData: png)
                }
                self.lastStatusBanner = "已抓取活动窗口：\(asset.sourceTitle ?? targetAppName)"
                self.activeWindowAIController.present(
                    asset: asset,
                    ocrResult: ocrResult,
                    sourceAppName: asset.sourceTitle ?? targetAppName
                )
            } catch let error as ScreenMindError {
                if case .permissionDenied(.screenRecording) = error {
                    self.permissions = self.permissionChecker.currentStatus()
                    self.presentScreenRecordingPermissionAlert()
                } else {
                    AppLogger.ai.error("Active window capture failed: \(error.localizedDescription, privacy: .public)")
                    ToastHUD.shared.show(error.localizedDescription, systemImage: "exclamationmark.triangle", palette: palette)
                }
            } catch {
                AppLogger.ai.error("Active window capture failed: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show("抓取活动窗口失败：\(error.localizedDescription)", systemImage: "exclamationmark.triangle", palette: palette)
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
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "需要刷新「屏幕录制」授权"
        alert.informativeText = """
        macOS 拒绝了当前 ScreenMind 版本的屏幕录制访问。

        • 若「系统设置 → 隐私与安全性 → 录屏与系统录音」中 ScreenMind 开关看起来已开启，说明它绑定的是更新前的旧版本签名：
          1) 请选中 ScreenMind.app 点击列表左下角「-」移除旧条目；
          2) 点击下方「在 Finder 中显示当前 App」，将当前 ScreenMind.app 拖入列表（或点「+」添加）；
          3) 返回点击「重启 ScreenMind」立即生效。
        """
        alert.addButton(withTitle: "前往系统设置授权")
        alert.addButton(withTitle: "在 Finder 中显示当前 App")
        alert.addButton(withTitle: "重启 ScreenMind")
        alert.addButton(withTitle: "稍后")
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

    private static func timestampedScreenshotFileName() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "ScreenMind-\(formatter.string(from: Date())).png"
    }

    // MARK: - Settings & Stubs

    func openSettings(tab: SettingsTab? = nil) {
        onClosePopover?()
        refreshRuntimeStatus()
        if let tab { selectedSettingsTab = tab }

        if let window = settingsWindow {
            window.title = L10n.text("偏好设置", "Preferences", language: settingsStore.settings.language)
            ThemeWindowStyler.apply(theme: settingsStore.settings.theme, to: window, customTitlebar: false)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let contentView = SettingsWindowView(coordinator: self)
        let hosting = NSHostingController(rootView: contentView)
        let window = NSWindow(contentViewController: hosting)
        window.title = L10n.text("偏好设置", "Preferences", language: settingsStore.settings.language)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        ThemeWindowStyler.apply(theme: settingsStore.settings.theme, to: window, customTitlebar: false)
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
            palette: settingsStore.settings.theme.palette,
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
