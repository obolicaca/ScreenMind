import AppKit
import CaptureEngine
import ClipboardEngine
import Foundation
import OCREngine
import ScreenMindCore
import ScreenMindStorage

/// Thread-safe live snapshot bridge keeping `ClipboardService` synchronized with `SettingsStore` updates.
final class ClipboardConfigBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var config: ClipboardServiceConfiguration

    init(settings: AppSettings) {
        self.config = Self.makeConfig(from: settings)
    }

    var current: ClipboardServiceConfiguration {
        lock.withLock { config }
    }

    func update(from settings: AppSettings) {
        let next = Self.makeConfig(from: settings)
        lock.withLock { config = next }
    }

    private static func makeConfig(from settings: AppSettings) -> ClipboardServiceConfiguration {
        ClipboardServiceConfiguration(
            ignoredBundleIDs: settings.ignoredBundleIDs,
            backgroundImageOCR: settings.clipboardBackgroundImageOCR,
            retentionDays: settings.clipboardRetentionDays,
            maxItems: settings.clipboardMaxItems
        )
    }
}

/// Super Clipboard controller factory & cross-module handoffs (Pin, OCR/Translate, Multi-select AI).
@MainActor
extension AppCoordinator {
    func getOrCreateSuperClipboardController() -> SuperClipboardWindowController {
        if let existing = superClipboardControllerStorage {
            return existing
        }
        let controller = SuperClipboardWindowController(coordinator: self)
        controller.viewModel.onRequestPinImage = { [weak self] record, pngData in
            self?.pinClipboardImage(record: record, pngData: pngData)
        }
        controller.viewModel.onRequestOCRorTranslate = { [weak self] record, pngData in
            self?.routeClipboardRecordToOCRorTranslate(record: record, pngData: pngData)
        }
        controller.viewModel.onRequestSendToAI = { [weak self] mergedContext, primaryImageData in
            self?.routeClipboardContextToAI(mergedContext, primaryImageData: primaryImageData)
        }
        superClipboardControllerStorage = controller
        return controller
    }

    func copyAssetToPasteboardAndIngest(_ asset: CapturedImageAsset) {
        guard let pngData = asset.pngData() else { return }
        let pixelSize = asset.pixelSize
        Task { [clipboardService] in
            await clipboardService.copyImageMarkedInternal(pngData: pngData)
            await clipboardService.ingestCapturedImage(
                pngData: pngData,
                pixelSize: pixelSize,
                sourceAppName: AppConstants.appName
            )
        }
    }

    func copyTextToPasteboardAndSave(
        _ text: String,
        pinned: Bool = false,
        writeToSystemPasteboard: Bool = true
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Task { [clipboardService] in
            _ = await clipboardService.copyAndPersistText(
                text,
                sourceAppName: AppConstants.appName,
                writeToSystemPasteboard: writeToSystemPasteboard,
                pinned: pinned
            )
        }
    }

    func pinClipboardImage(record: ClipboardRecord, pngData: Data) {
        let palette = settingsStore.settings.resolvedPalette
        let lang = settingsStore.settings.language
        guard let asset = makeCapturedAsset(from: pngData, sourceTitle: record.sourceAppName) else {
            ToastHUD.shared.show(
                L10n.text("历史图片解码失败，无法贴图", "Failed to decode clipboard image", language: lang),
                systemImage: "exclamationmark.triangle",
                palette: palette
            )
            return
        }
        pinWindowManager.pin(asset: asset, initialOrigin: nil)
        ToastHUD.shared.show(
            L10n.text("已将历史截图贴图置顶到桌面", "Pinned clipboard image to desktop", language: lang),
            systemImage: "pin.fill",
            palette: palette
        )
    }

    func routeClipboardRecordToOCRorTranslate(record: ClipboardRecord, pngData: Data?) {
        if record.isImageRecord,
           let pngData,
           let asset = makeCapturedAsset(from: pngData, sourceTitle: record.sourceAppName) {
            if let existingOCR = record.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !existingOCR.isEmpty {
                splitWindowController.present(
                    asset: asset,
                    ocrResult: OCRResult(text: existingOCR, durationMilliseconds: 0),
                    initialRightMode: .translation,
                    autoTriggerTranslation: true
                )
            } else {
                routeAssetToOCR(asset, initialRightMode: .translation, autoTriggerTranslation: true)
            }
            return
        }

        let lang = settingsStore.settings.language
        let text = record.textContent ?? record.ocrText ?? ""
        splitWindowController.presentTextContext(
            text: text,
            sourceLabel: L10n.text("剪贴板 · \(record.sourceAppName)", "Clipboard · \(record.sourceAppName)", language: lang),
            initialRightMode: .translation,
            autoTriggerTranslation: true
        )
    }

    func routeClipboardContextToAI(_ context: MergedClipboardAIContext, primaryImageData: Data?) {
        let lang = settingsStore.settings.language
        let sourceLabel = context.itemCount > 1
            ? L10n.text("剪贴板合并（\(context.itemCount) 条）", "Clipboard (\(context.itemCount) items)", language: lang)
            : L10n.text("超级剪贴板", "Super Clipboard", language: lang)

        if let primaryImageData,
           let asset = makeCapturedAsset(from: primaryImageData, sourceTitle: sourceLabel) {
            let prefilledOCR = context.combinedText.isEmpty
                ? nil
                : OCRResult(text: context.combinedText, durationMilliseconds: 0)
            splitWindowController.present(
                asset: asset,
                ocrResult: prefilledOCR,
                initialRightMode: .aiChat,
                focusComposer: true
            )
            return
        }

        splitWindowController.presentTextContext(
            text: context.combinedText,
            sourceLabel: sourceLabel,
            initialRightMode: .aiChat,
            focusComposer: true
        )
    }

    private func makeCapturedAsset(from pngData: Data, sourceTitle: String) -> CapturedImageAsset? {
        guard let nsImage = NSImage(data: pngData),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        let logical = CGSize(width: CGFloat(cgImage.width) / scale, height: CGFloat(cgImage.height) / scale)
        return CapturedImageAsset(
            cgImage: cgImage,
            logicalSize: logical,
            backingScaleFactor: scale,
            sourceTitle: sourceTitle
        )
    }
}
