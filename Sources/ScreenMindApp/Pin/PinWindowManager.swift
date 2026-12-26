import AppKit
import CaptureEngine
import Foundation
import ScreenMindCore

/// Manages all active borderless desktop `PinnedImagePanel` windows (`⌥⌘P` toggle, click-through recovery, clipboard creation, groups).
@MainActor
final class PinWindowManager: ObservableObject, PinnedImagePanelDelegate {
    @Published private(set) var activeCount: Int = 0
    @Published private(set) var pinsVisible: Bool = true
    @Published private(set) var clickThroughCount: Int = 0

    private var panels: [UUID: PinnedImagePanel] = [:]
    private var groups: [String] = [PinTransformState.defaultGroupName, "参考资料", "代码与日志", "待办核对"]

    private let settingsProvider: () -> AppSettings

    var onPinStateChanged: ((Int, Bool, Int) -> Void)?
    var onRequestCopyAsset: ((CapturedImageAsset) -> Void)?
    var onRequestSaveAsset: ((CapturedImageAsset, ExportSaveMode?, ImageExportFormat, PinnedImagePanel) -> Void)?
    var onRequestOCRAsset: ((CapturedImageAsset) -> Void)?
    var onRequestAIAsset: ((CapturedImageAsset) -> Void)?
    var onRequestRecordRegion: ((CaptureRegionDescriptor) -> Void)?
    var onRequestScrollCaptureRegion: ((CaptureRegionDescriptor) -> Void)?

    init(settingsProvider: @escaping () -> AppSettings) {
        self.settingsProvider = settingsProvider
    }

    @discardableResult
    func pin(asset: CapturedImageAsset, initialOrigin: NSPoint? = nil) -> PinnedImagePanel {
        let origin = initialOrigin ?? asset.region?.appKitRect.origin
        let panel = PinnedImagePanel(
            asset: asset,
            initialOrigin: origin,
            settingsProvider: settingsProvider
        )
        panel.pinDelegate = self
        panels[panel.pinID] = panel

        if !pinsVisible {
            pinsVisible = true
            for existing in panels.values {
                existing.setVisible(true)
            }
        } else {
            panel.orderFrontRegardless()
        }

        syncTelemetry()
        return panel
    }

    @discardableResult
    func toggleAllVisibility() -> Bool {
        pinsVisible.toggle()
        for panel in panels.values {
            panel.setVisible(pinsVisible)
        }
        syncTelemetry()
        return pinsVisible
    }

    /// Restores interactive mouse events for all click-through pins (invoked from the Menu Bar popover per `FR-03.3`).
    func restoreAllClickThroughPins() {
        for panel in panels.values where panel.transformState.isClickThrough {
            panel.setClickThrough(false)
        }
        syncTelemetry()
    }

    func applyTheme(theme: AppTheme? = nil, palette: ThemePalette, language: AppLanguage? = nil) {
        for panel in panels.values {
            panel.applyTheme(theme: theme, palette: palette, language: language)
        }
    }

    func createPinFromSystemClipboard() {
        let s = settingsProvider()
        let pb = NSPasteboard.general
        var cgImage: CGImage?
        if let nsImg = NSImage(pasteboard: pb) {
            cgImage = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        guard let image = cgImage else {
            ToastHUD.shared.show(
                L10n.text("剪贴板中暂无图像，无法新建贴图", "No image in clipboard to pin", language: s.language),
                systemImage: "exclamationmark.triangle",
                palette: s.resolvedPalette
            )
            return
        }
        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        let logical = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let asset = CapturedImageAsset(
            cgImage: image,
            logicalSize: logical,
            backingScaleFactor: scale,
            sourceTitle: L10n.text("剪贴板图像", "Clipboard Image", language: s.language)
        )
        _ = pin(asset: asset, initialOrigin: nil)
        ToastHUD.shared.show(
            L10n.text("已从剪贴板创建新贴图", "Created new pin from clipboard", language: s.language),
            systemImage: "pin.fill",
            palette: s.resolvedPalette
        )
    }

    func closeAllPins() {
        let snapshot = Array(panels.values)
        for panel in snapshot {
            panel.closeAndCleanup()
        }
    }

    // MARK: - PinnedImagePanelDelegate

    func pinPanelDidClose(_ panel: PinnedImagePanel) {
        panels.removeValue(forKey: panel.pinID)
        syncTelemetry()
    }

    func pinPanelDidChangeClickThrough(_ panel: PinnedImagePanel) {
        syncTelemetry()
    }

    func pinPanel(_ panel: PinnedImagePanel, didRequestCopy asset: CapturedImageAsset) {
        onRequestCopyAsset?(asset)
    }

    func pinPanel(_ panel: PinnedImagePanel, didRequestSave asset: CapturedImageAsset, overrideMode: ExportSaveMode?, format: ImageExportFormat) {
        onRequestSaveAsset?(asset, overrideMode, format, panel)
    }

    func pinPanel(_ panel: PinnedImagePanel, didRequestOCR asset: CapturedImageAsset) {
        onRequestOCRAsset?(asset)
    }

    func pinPanel(_ panel: PinnedImagePanel, didRequestAI asset: CapturedImageAsset) {
        onRequestAIAsset?(asset)
    }

    func pinPanel(_ panel: PinnedImagePanel, didRequestDuplicatePin asset: CapturedImageAsset, offsetFrom origin: NSPoint) {
        _ = pin(asset: asset, initialOrigin: origin)
        let s = settingsProvider()
        ToastHUD.shared.show(
            L10n.text("已复制生成新贴图副本", "Duplicated pin", language: s.language),
            systemImage: "pin.fill",
            palette: s.resolvedPalette
        )
    }

    func pinPanel(_ panel: PinnedImagePanel, didRequestStartRecording region: CaptureRegionDescriptor) {
        onRequestRecordRegion?(region)
    }

    func pinPanel(_ panel: PinnedImagePanel, didRequestScrollCapture region: CaptureRegionDescriptor) {
        onRequestScrollCaptureRegion?(region)
    }

    func pinPanelDidRequestNewFromClipboard(_ panel: PinnedImagePanel) {
        createPinFromSystemClipboard()
    }

    func pinPanelAvailableGroups(_ panel: PinnedImagePanel) -> [String] {
        groups
    }

    func pinPanel(_ panel: PinnedImagePanel, didCreateGroup name: String) {
        if !groups.contains(name) {
            groups.append(name)
        }
    }

    private func syncTelemetry() {
        activeCount = panels.count
        clickThroughCount = panels.values.filter(\.transformState.isClickThrough).count
        onPinStateChanged?(activeCount, pinsVisible, clickThroughCount)
    }
}
