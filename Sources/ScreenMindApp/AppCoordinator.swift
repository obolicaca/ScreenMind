import AIEngine
import AppKit
import CaptureEngine
import ClipboardEngine
import OCREngine
import RecorderEngine
import ScreenMindCore
import ScreenMindStorage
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

    @Published var selectedSettingsTab: SettingsTab = .appearance
    @Published var permissions: PermissionSnapshot
    @Published var frontmostAppName: String = "桌面"
    @Published var pinsVisible: Bool = true
    @Published var activePinCount: Int = 0
    @Published var clickThroughPinCount: Int = 0
    @Published var lastStatusBanner: String?

    private var settingsWindow: NSWindow?
    private var moduleStubPanel: NSPanel?
    var onClosePopover: (() -> Void)?

    init() {
        let settingsStore = SettingsStore()
        let keychainStore = KeychainStore()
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
        self.clipboardService = ClipboardService(storage: storage, ocr: ocrService)
        self.aiService = AIEngineService(keychain: keychainStore)
        self.recorderService = RecorderService()
        self.selectionOverlayController = SelectionOverlayController()
        self.pinWindowManager = PinWindowManager(settingsProvider: { settingsStore.settings })
        self.permissions = permissionChecker.currentStatus()

        wirePinManagerCallbacks()
        applyAppIconForCurrentTheme()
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
        selectionOverlayController.dismiss()
        pinWindowManager.closeAllPins()
        hotKeyManager.unregisterAll()
        Task {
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
            presentModuleStub(
                title: "双栏 OCR 与翻译 / 问答 (⇧⌘O)",
                subtitle: "已连接 OCREngine.recognizeLocal() 预留接口，将在 Phase 2C（子 PRD 03 前半）填充 1:1 等宽双栏 Apple Vision 识字窗口。"
            )

        case .askActiveWindow:
            // If a Pin panel currently holds focus, send that Pin directly to AI (`FR-03.3`)
            if let focusedPin = NSApp.keyWindow as? PinnedImagePanel {
                routeAssetToAI(focusedPin.makeCurrentExportAsset())
                return
            }
            presentModuleStub(
                title: "抓取当前窗口并问 AI (⌥⌘A)",
                subtitle: "已检测到前台窗口：\(frontmostAppName)。CaptureEngine.captureFrontmostWindow() 已就绪，将在 Phase 4（子 PRD 03）接入 LocalProxy 等多模态模型。"
            )

        case .recordScreen:
            presentModuleStub(
                title: "区域 / 全屏屏幕录制 (⇧⌘R)",
                subtitle: "已连接 RecorderEngine.startRecording() 预留接口，将在 Phase 5（子 PRD 05）填充 ScreenCaptureKit 录屏与多段拼接工作台。"
            )

        case .clipboardHistory:
            presentModuleStub(
                title: "超级剪贴板 (⇧⌘V)",
                subtitle: "已连接 ClipboardEngine + ScreenMindStorage FTS5 预留接口，将在 Phase 3（子 PRD 04）填充 480pt / 960pt 折叠与等宽双栏浮窗。"
            )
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
    }

    private func startCaptureSession(mode: SelectionOverlayMode) {
        let currentPermissions = permissionChecker.currentStatus()
        permissions = currentPermissions
        guard currentPermissions.screenRecording else {
            presentScreenRecordingPermissionAlert()
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: 40_000_000)
            do {
                let snapshots = try await self.captureService.captureAllDisplays()
                self.selectionOverlayController.present(
                    snapshots: snapshots,
                    mode: mode,
                    settings: self.settingsStore.settings
                ) { [weak self] action in
                    self?.handleCaptureCompletion(action)
                }
            } catch let error as ScreenMindError {
                if case .permissionDenied(.screenRecording) = error {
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

    private func copyAssetToPasteboardAndIngest(_ asset: CapturedImageAsset) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let pngData = asset.pngData()
        if let pngData {
            pasteboard.setData(pngData, forType: .png)
        }
        if let tiffData = asset.makeNSImage().tiffRepresentation {
            pasteboard.setData(tiffData, forType: .tiff)
        }
        if let pngData {
            let pixelSize = asset.pixelSize
            Task { [clipboardService] in
                await clipboardService.ingestCapturedImage(
                    pngData: pngData,
                    pixelSize: pixelSize,
                    sourceAppName: AppConstants.appName
                )
            }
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

    private func routeAssetToOCR(_ asset: CapturedImageAsset) {
        let sizeText = "\(Int(asset.pixelSize.width)) × \(Int(asset.pixelSize.height))"
        if let pngData = asset.pngData() {
            Task { [ocrService] in
                do {
                    _ = try await ocrService.recognizeLocal(imageData: pngData)
                } catch {
                    AppLogger.ocr.error("OCR handoff failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        presentModuleStub(
            title: "已携带截图进入 OCR（\(sizeText) px）",
            subtitle: "CaptureEngine 已将 2x Retina 合成图传入 AppCoordinator → OCREngine 接缝；Phase 2C（子 PRD 03 前半）完成后将直接打开 1:1 等宽双栏 OCR 识字窗口。"
        )
    }

    private func routeAssetToAI(_ asset: CapturedImageAsset) {
        let sizeText = "\(Int(asset.pixelSize.width)) × \(Int(asset.pixelSize.height))"
        AppLogger.ai.info("AI handoff received captured asset (\(sizeText, privacy: .public) px)")
        presentModuleStub(
            title: "已携带截图送入 AI 问答（\(sizeText) px）",
            subtitle: "CaptureEngine 已将 2x Retina 合成图传至 AppCoordinator（不覆盖系统剪贴板）；Phase 4（子 PRD 03 后半）完成后将直接打开多模态流式问答窗口。"
        )
    }

    private func routeRegionToRecorder(_ region: CaptureRegionDescriptor) {
        let w = Int(region.displayLocalRect.width.rounded())
        let h = Int(region.displayLocalRect.height.rounded())
        let options = RecordingOptions(
            region: .customRect(region.appKitRect),
            framesPerSecond: settingsStore.settings.defaultRecordingFPS,
            captureSystemAudio: settingsStore.settings.captureSystemAudioByDefault
        )
        Task { [recorderService] in
            do {
                try await recorderService.startRecording(options: options)
            } catch {
                AppLogger.recorder.error("Recorder handoff failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        presentModuleStub(
            title: "已直传选区至录屏引擎（\(w) × \(h)）",
            subtitle: "免重复框选直录接缝已打通，选区坐标与显示器 ID 已送达 RecorderEngine；Phase 5（子 PRD 05）完成后将直接启动录制与回放剪辑工作台。"
        )
    }

    private func presentScreenRecordingPermissionAlert() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "需要「屏幕录制」权限"
        alert.informativeText = "ScreenMind 需要 macOS 屏幕录制权限才能进行多屏截图、窗口吸附、屏幕取色与贴图。请在「系统设置 → 隐私与安全性 → 屏幕录制」勾选 ScreenMind 后重试。"
        alert.addButton(withTitle: "前往系统设置授权")
        alert.addButton(withTitle: "查看权限页")
        alert.addButton(withTitle: "稍后")
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            permissionChecker.openSystemSettings(for: .screenRecording)
        } else if response == .alertSecondButtonReturn {
            openSettings(tab: .permissions)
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
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let contentView = SettingsWindowView(coordinator: self)
        let hosting = NSHostingController(rootView: contentView)
        let window = NSWindow(contentViewController: hosting)
        window.title = "偏好设置"
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = false
        window.setContentSize(NSSize(width: 790, height: 560))
        window.minSize = NSSize(width: 720, height: 520)
        window.center()
        window.isReleasedWhenClosed = false
        self.settingsWindow = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func pickCustomDirectory(for category: ExportCategory) {
        if let picked = exportManager.pickDefaultDirectory(for: category, currentSettings: settingsStore.settings) {
            settingsStore.settings.setCustomDirectory(picked, for: category)
            lastStatusBanner = "已更新\(category.displayName)默认路径：\(settingsStore.settings.displayPath(for: category))"
        }
    }

    func resetDefaultDirectory(for category: ExportCategory) {
        settingsStore.resetExportDirectory(for: category)
        lastStatusBanner = "已恢复\(category.displayName)初始默认路径：\(category.initialDefaultDisplayPath)"
    }

    private func presentModuleStub(title: String, subtitle: String) {
        lastStatusBanner = title
        let view = ModuleStubSheetView(
            title: title,
            subtitle: subtitle,
            palette: settingsStore.settings.theme.palette,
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
