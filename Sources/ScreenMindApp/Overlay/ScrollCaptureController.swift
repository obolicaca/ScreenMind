import AppKit
import CaptureEngine
import ScreenMindCore
import SwiftUI

enum ScrollCaptureResultAction {
    case copy(CapturedImageAsset)
    case save(CapturedImageAsset, overrideMode: ExportSaveMode?, format: ImageExportFormat)
    case pin(CapturedImageAsset)
    case ocr(CapturedImageAsset)
    case askAI(CapturedImageAsset)
    case openStudio(CapturedImageAsset, initialTab: LongImageStudioInitialTab)
    case cancelled
}

/// Manages the click-through selection frame, live side preview strip, bottom HUD,
/// and keyboard/mouse lifecycle for a scrolling screenshot session.
@MainActor
final class ScrollCaptureController {
    private var viewModel: ScrollCaptureViewModel?
    private var borderPanel: NSPanel?
    private var previewPanel: NSPanel?
    private var hudPanel: NSPanel?
    private var hudHosting: NSHostingController<ScrollCaptureHUDView>?

    private nonisolated(unsafe) var localKeyMonitor: Any?
    private nonisolated(unsafe) var globalKeyMonitor: Any?
    private nonisolated(unsafe) var globalInteractionMonitor: Any?

    private var onAutoIngestCompleted: ((CapturedImageAsset) -> Void)?
    private var onOpenLightbox: ((CapturedImageAsset) -> Void)?
    private var onResult: ((ScrollCaptureResultAction) -> Void)?

    var isActive: Bool { viewModel != nil }

    deinit {
        if let m = localKeyMonitor { NSEvent.removeMonitor(m) }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m) }
        if let m = globalInteractionMonitor { NSEvent.removeMonitor(m) }
    }

    func start(
        region: CaptureRegionDescriptor,
        settings: AppSettings,
        onAutoIngestCompleted: @escaping (CapturedImageAsset) -> Void,
        onOpenLightbox: @escaping (CapturedImageAsset) -> Void,
        onResult: @escaping (ScrollCaptureResultAction) -> Void
    ) {
        dismiss()

        self.onAutoIngestCompleted = onAutoIngestCompleted
        self.onOpenLightbox = onOpenLightbox
        self.onResult = onResult

        let palette = settings.resolvedPalette
        let vm = ScrollCaptureViewModel(
            region: region,
            palette: palette,
            language: settings.language,
            defaultSaveDisplayPath: settings.displayPath(for: .screenshot),
            defaultSaveMode: settings.exportSaveMode
        )
        self.viewModel = vm

        vm.onCompletedAsset = { [weak self] asset in
            guard let self else { return }
            self.hideBorderAndSidePreview()
            self.onAutoIngestCompleted?(asset)
            DispatchQueue.main.async { [weak self] in
                self?.repositionHUDForCurrentContent(anchorRect: region.appKitRect)
            }
        }
        vm.onOpenStudioWithAsset = { [weak self] asset, tab in
            guard let self else { return }
            self.onAutoIngestCompleted?(asset)
            self.finish(with: .openStudio(asset, initialTab: tab))
        }
        vm.onError = { [weak self] message in
            guard let self else { return }
            ToastHUD.shared.show(message, systemImage: "exclamationmark.triangle", palette: palette)
            self.finish(with: .cancelled)
        }

        showBorderPanel(around: region.appKitRect, palette: palette)
        showSidePreviewPanel(near: region.appKitRect, viewModel: vm, theme: settings.theme)
        showHUDPanel(near: region.appKitRect, viewModel: vm, theme: settings.theme)
        installEventMonitors()

        vm.start()
    }

    func dismiss() {
        removeEventMonitors()
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        viewModel?.stopAllLoops()
        viewModel = nil

        borderPanel?.orderOut(nil)
        borderPanel?.close()
        borderPanel = nil

        previewPanel?.orderOut(nil)
        previewPanel?.close()
        previewPanel = nil

        hudPanel?.orderOut(nil)
        hudPanel?.close()
        hudPanel = nil
        hudHosting = nil
    }

    private func finish(with action: ScrollCaptureResultAction) {
        let callback = onResult
        onResult = nil
        onAutoIngestCompleted = nil
        onOpenLightbox = nil
        dismiss()
        callback?(action)
    }

    private func hideBorderAndSidePreview() {
        borderPanel?.orderOut(nil)
        borderPanel?.close()
        borderPanel = nil

        previewPanel?.orderOut(nil)
        previewPanel?.close()
        previewPanel = nil
    }

    // MARK: - Panels

    private func showBorderPanel(around selectionRect: CGRect, palette: ThemePalette) {
        let inset: CGFloat = 4
        let frame = selectionRect.insetBy(dx: -inset, dy: -inset)
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false

        let borderView = ScrollCaptureBorderView(
            frame: NSRect(origin: .zero, size: frame.size),
            borderColor: NSColor(hex: palette.selectionStrokeHex)
        )
        borderView.borderInset = inset
        panel.contentView = borderView
        panel.orderFrontRegardless()
        self.borderPanel = panel
    }

    private func showSidePreviewPanel(
        near selectionRect: CGRect,
        viewModel: ScrollCaptureViewModel,
        theme: AppTheme
    ) {
        let screen = screenContaining(rect: selectionRect)
        let visible = screen.visibleFrame
        let previewWidth: CGFloat = 178
        let previewHeight: CGFloat = max(200, min(selectionRect.height, min(460, visible.height - 40)))
        let gap: CGFloat = 12
        let margin: CGFloat = 10

        var originX = selectionRect.maxX + gap
        if originX + previewWidth > visible.maxX - margin {
            originX = selectionRect.minX - gap - previewWidth
        }
        originX = max(visible.minX + margin, min(originX, visible.maxX - previewWidth - margin))

        var originY = selectionRect.maxY - previewHeight
        originY = max(visible.minY + margin, min(originY, visible.maxY - previewHeight - margin))

        let frame = NSRect(x: originX, y: originY, width: previewWidth, height: previewHeight)
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false

        let hosting = NSHostingController(
            rootView: ScrollCaptureSidePreviewView(viewModel: viewModel, theme: theme)
        )
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentViewController = hosting
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        self.previewPanel = panel
    }

    private func showHUDPanel(
        near selectionRect: CGRect,
        viewModel: ScrollCaptureViewModel,
        theme: AppTheme
    ) {
        let rootView = ScrollCaptureHUDView(
            viewModel: viewModel,
            theme: theme,
            onOpenLightbox: { [weak self] asset in
                self?.onOpenLightbox?(asset)
            },
            onOpenStudio: { [weak self] asset, tab in
                self?.finish(with: .openStudio(asset, initialTab: tab))
            },
            onCopy: { [weak self] asset in
                self?.finish(with: .copy(asset))
            },
            onSave: { [weak self] asset, mode, format in
                self?.finish(with: .save(asset, overrideMode: mode, format: format))
            },
            onPin: { [weak self] asset in
                self?.finish(with: .pin(asset))
            },
            onOCR: { [weak self] asset in
                self?.finish(with: .ocr(asset))
            },
            onAskAI: { [weak self] asset in
                self?.finish(with: .askAI(asset))
            },
            onCancel: { [weak self] in
                self?.finish(with: .cancelled)
            }
        )

        let hosting = NSHostingController(rootView: rootView)
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 42),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 4)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.contentViewController = hosting

        self.hudHosting = hosting
        self.hudPanel = panel
        repositionHUDForCurrentContent(anchorRect: selectionRect)
        panel.orderFrontRegardless()
    }

    private func repositionHUDForCurrentContent(anchorRect: CGRect) {
        guard let panel = hudPanel, let hosting = hudHosting else { return }
        hosting.view.layoutSubtreeIfNeeded()
        let size = hosting.view.fittingSize
        guard size.width > 20, size.height > 20 else { return }

        let screen = screenContaining(rect: anchorRect)
        let visible = screen.visibleFrame
        let gap: CGFloat = 8
        let margin: CGFloat = 10

        // Right-aligned directly underneath the selection (exact same anchor as Fig 7 AnnotationToolbarView / Fig 4)
        var originX = anchorRect.maxX - size.width
        originX = max(visible.minX + margin, min(originX, visible.maxX - size.width - margin))

        var originY = anchorRect.minY - gap - size.height
        if originY < visible.minY + margin {
            originY = anchorRect.maxY + gap
        }
        if originY + size.height > visible.maxY - margin {
            originY = visible.minY + margin + 12
        }

        panel.setFrame(NSRect(x: originX, y: originY, width: size.width, height: size.height), display: true)
    }

    private func screenContaining(rect: CGRect) -> NSScreen {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first(where: { $0.frame.contains(center) })
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }

    // MARK: - Event Monitors (Strict Paired Cleanup)

    private func installEventMonitors() {
        removeEventMonitors()

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let handled = MainActor.assumeIsolated {
                self?.handleKeyDown(keyCode: keyCode) ?? false
            }
            return handled ? nil : event
        }

        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            Task { @MainActor [weak self] in
                _ = self?.handleKeyDown(keyCode: keyCode)
            }
        }

        globalInteractionMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.viewModel?.pauseAutoScrollFromUserInteraction()
            }
        }
    }

    private func removeEventMonitors() {
        if let m = localKeyMonitor {
            NSEvent.removeMonitor(m)
            localKeyMonitor = nil
        }
        if let m = globalKeyMonitor {
            NSEvent.removeMonitor(m)
            globalKeyMonitor = nil
        }
        if let m = globalInteractionMonitor {
            NSEvent.removeMonitor(m)
            globalInteractionMonitor = nil
        }
    }

    private func handleKeyDown(keyCode: UInt16) -> Bool {
        guard let vm = viewModel else { return false }
        switch keyCode {
        case 53: // Esc
            finish(with: .cancelled)
            return true
        case 36, 76: // Return / Enter
            if case .capturing = vm.phase {
                vm.finishCapture()
                return true
            }
            return false
        case 49: // Space
            if case .capturing = vm.phase {
                vm.toggleAutoScroll()
                return true
            }
            return false
        default:
            return false
        }
    }
}
