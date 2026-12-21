import AppKit
import CaptureEngine
import Combine
import ScreenMindCore
import SwiftUI

/// Orchestrates multi-display full-screen capture overlays, the floating double-layer annotation toolbar,
/// repeat-last-region restoration, and standalone screen color picking (`FR-01` & `FR-02`).
@MainActor
final class SelectionOverlayController: SelectionCanvasDelegate {
    private var panels: [CGDirectDisplayID: SelectionOverlayPanel] = [:]
    private var canvases: [CGDirectDisplayID: SelectionCanvasView] = [:]
    private weak var activeCanvas: SelectionCanvasView?

    private var toolbarPanel: FloatingToolbarPanel?
    private var toolbarHosting: NSHostingController<AnnotationToolbarView>?
    private var editorState: AnnotationEditorState?
    private var cancellables: Set<AnyCancellable> = []

    private var settings: AppSettings = AppSettings()
    private var onComplete: ((CaptureCompletionAction) -> Void)?
    private var isActive: Bool = false
    private var keyMonitor: Any?

    func present(
        snapshots: [DisplaySnapshot],
        mode: SelectionOverlayMode,
        settings: AppSettings,
        onComplete: @escaping (CaptureCompletionAction) -> Void
    ) {
        dismiss()
        guard !snapshots.isEmpty else {
            onComplete(.cancelled)
            return
        }

        self.settings = settings
        self.onComplete = onComplete
        self.isActive = true

        let state = AnnotationEditorState(
            theme: settings.theme,
            palette: settings.resolvedPalette,
            language: settings.language,
            defaultBlurStyle: settings.defaultMaskStyle
        )
        self.editorState = state

        // Reposition toolbar whenever secondary property bar expands/collapses
        state.$isPropertyBarExpanded
            .combineLatest(state.$activeTool)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _ in
                self?.repositionToolbarForActiveCanvas()
            }
            .store(in: &cancellables)

        state.onCanvasNeedsRedraw = { [weak self] in
            self?.activeCanvas?.needsDisplay = true
        }

        for snapshot in snapshots {
            let panel = SelectionOverlayPanel(contentRect: snapshot.appKitFrame)
            let canvas = SelectionCanvasView(snapshot: snapshot, mode: mode, editorState: state)
            canvas.delegate = self
            panel.contentView = canvas
            panel.setFrame(snapshot.appKitFrame, display: true)
            panel.orderFrontRegardless()
            panels[snapshot.id] = panel
            canvases[snapshot.id] = canvas
        }

        // Focus the display under the mouse cursor (or the restored repeat-region display)
        let mouseLocation = NSEvent.mouseLocation
        let targetDisplayID: CGDirectDisplayID? = {
            if case let .repeatRegion(saved) = mode, panels[saved.displayID] != nil {
                return saved.displayID
            }
            return snapshots.first(where: { $0.appKitFrame.contains(mouseLocation) })?.id ?? snapshots.first?.id
        }()

        NSApp.activate(ignoringOtherApps: true)
        NSApp.activate()
        if let id = targetDisplayID, let panel = panels[id], let canvas = canvases[id] {
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(canvas)
            panel.invalidateCursorRects(for: canvas)
            canvas.notifyInitialSelectionIfNeeded()
            canvas.refreshCursorAtCurrentMouse()
            NSCursor.crosshair.set()
            DispatchQueue.main.async { [weak self, weak panel, weak canvas] in
                guard let self, self.isActive, let panel, let canvas else { return }
                if !panel.isKeyWindow {
                    NSApp.activate(ignoringOtherApps: true)
                    NSApp.activate()
                    panel.makeKeyAndOrderFront(nil)
                    panel.makeFirstResponder(canvas)
                }
                panel.invalidateCursorRects(for: canvas)
                if canvas.phase == .selecting {
                    NSCursor.crosshair.set()
                }
            }
        }
        installKeyboardMonitor()
    }

    private func installKeyboardMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isActive else { return event }
            if let textView = NSApp.keyWindow?.firstResponder as? NSTextView, textView.hasMarkedText() {
                return event
            }
            if event.keyCode == AppKeyCode.escape {
                // 1. Dismiss any open custom toolbar dropdown or compact popover first so
                //    active inline text or the active selection is never disrupted.
                if ToolbarPopupMenuHelper.isPresented {
                    ToolbarPopupMenuHelper.dismiss()
                    return nil
                }
                if CompactPopoverRegistry.shared.isAnyPresented {
                    CompactPopoverRegistry.shared.dismissTopmost()
                    return nil
                }
                // 2. If the toolbar Color Palette popover is open, dismiss ONLY the popover so active
                //    inline text or the selected annotation tool is never lost.
                if let editor = self.editorState, editor.colorPopoverVisible {
                    editor.colorPopoverVisible = false
                    return nil
                }
                // 2. Never steal Escape from modal panels (NSSavePanel / NSColorPanel / other popovers).
                if let keyWindow = NSApp.keyWindow {
                    let isOverlayWindow = self.panels.values.contains(where: { $0 === keyWindow })
                        || keyWindow === self.toolbarPanel
                    if !isOverlayWindow {
                        return event
                    }
                }
                if let canvas = self.activeCanvas ?? self.canvases.values.first {
                    canvas.handleEscapeKey()
                } else {
                    self.finish(with: .cancelled)
                }
                return nil
            }
            return event
        }
    }

    func dismiss() {
        isActive = false
        onComplete = nil
        NSCursor.arrow.set()
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        cancellables.removeAll()
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        ToolbarPopupMenuHelper.dismiss()
        SystemColorPanelBridge.shared.unbind(closePanel: true)
        editorState?.colorPopoverVisible = false

        toolbarPanel?.orderOut(nil)
        toolbarPanel = nil
        toolbarHosting = nil

        for canvas in canvases.values {
            canvas.renderer.clearCache()
        }
        for panel in panels.values {
            panel.orderOut(nil)
        }
        panels.removeAll()
        canvases.removeAll()
        activeCanvas = nil
        editorState = nil
    }

    // MARK: - SelectionCanvasDelegate

    func canvasDidActivateSelection(on canvas: SelectionCanvasView, selectionRectInFlippedDisplay: CGRect) {
        if let previous = activeCanvas, previous !== canvas {
            previous.clearSelectionBecauseAnotherDisplayActivated()
            // Reset annotation document when user switches selection to another display so elements never leak across screens
            editorState?.document = AnnotationDocument()
            editorState?.deactivateTool()
        }
        activeCanvas = canvas
        ensureToolbarPanel(on: canvas)
        positionToolbar(near: selectionRectInFlippedDisplay, on: canvas)
    }

    func canvasDidUpdateSelectionRect(on canvas: SelectionCanvasView, selectionRectInFlippedDisplay: CGRect) {
        if activeCanvas !== canvas {
            if let previous = activeCanvas {
                previous.clearSelectionBecauseAnotherDisplayActivated()
                editorState?.document = AnnotationDocument()
                editorState?.deactivateTool()
            }
            activeCanvas = canvas
        }
        ensureToolbarPanel(on: canvas)
        positionToolbar(near: selectionRectInFlippedDisplay, on: canvas)
    }

    func canvasDidClearSelection(on canvas: SelectionCanvasView) {
        if activeCanvas === canvas {
            toolbarPanel?.orderOut(nil)
            toolbarPanel = nil
            toolbarHosting = nil
            activeCanvas = nil
        }
    }

    func canvasDidRequestComplete(on canvas: SelectionCanvasView) {
        guard let asset = canvas.renderFinalCapturedAsset() else {
            finish(with: .cancelled)
            return
        }
        let action: CaptureCompletionAction = settings.completeActionPinAndCopy
            ? .pinAndCopy(asset)
            : .copyOnly(asset)
        finish(with: action)
    }

    func canvasDidRequestCopyOnly(on canvas: SelectionCanvasView) {
        guard let asset = canvas.renderFinalCapturedAsset() else {
            finish(with: .cancelled)
            return
        }
        finish(with: .copyOnly(asset))
    }

    func canvasDidRequestSave(on canvas: SelectionCanvasView, overrideMode: ExportSaveMode?, format: ImageExportFormat) {
        guard let asset = canvas.renderFinalCapturedAsset() else {
            finish(with: .cancelled)
            return
        }
        finish(with: .saveLocal(asset, overrideMode: overrideMode, format: format))
    }

    func canvasDidRequestInstantOCR(on canvas: SelectionCanvasView) {
        guard let asset = canvas.renderFinalCapturedAsset() else {
            finish(with: .cancelled)
            return
        }
        finish(with: .handoffOCR(asset))
    }

    func canvasDidPickColor(_ color: SampledColor, format: ColorCopyFormat, finishSession: Bool) {
        let value = color.formatted(as: format)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        ToastHUD.shared.show(
            L10n.text("已复制色值 \(value)", "Copied color \(value)", language: settings.language),
            systemImage: "eyedropper",
            palette: settings.resolvedPalette
        )
        if finishSession {
            finish(with: .pickedColor(color, format: format))
        }
    }

    func canvasDidRequestCancel() {
        finish(with: .cancelled)
    }

    // MARK: - Floating Double-Layer Toolbar

    private func ensureToolbarPanel(on canvas: SelectionCanvasView) {
        guard toolbarPanel == nil, let state = editorState else { return }

        let rootView = AnnotationToolbarView(
            editorState: state,
            mode: .selectionOverlay,
            defaultSaveDisplayPath: settings.displayPath(for: .screenshot),
            defaultSaveMode: settings.exportSaveMode,
            completeActionPinAndCopy: settings.completeActionPinAndCopy,
            onPin: { [weak self] in
                guard let self, let active = self.activeCanvas,
                      let asset = active.renderFinalCapturedAsset() else { return }
                self.finish(with: .pinOnly(asset))
            },
            onScrollCapture: { [weak self] in
                guard let self else { return }
                ToastHUD.shared.show(
                    L10n.text("滚动长截图入口已预留，将在后续增强迭代中支持自动拼接", "Scrolling capture is planned for an upcoming release", language: self.settings.language),
                    systemImage: "arrow.up.and.down.text.horizontal",
                    palette: self.settings.resolvedPalette
                )
            },
            onStartRecording: { [weak self] in
                guard let self, let active = self.activeCanvas,
                      let region = active.currentRegionDescriptor() else { return }
                self.finish(with: .handoffRecorder(region))
            },
            onOCR: { [weak self] in
                guard let self, let active = self.activeCanvas,
                      let asset = active.renderFinalCapturedAsset() else { return }
                self.finish(with: .handoffOCR(asset))
            },
            onAskAI: { [weak self] in
                guard let self, let active = self.activeCanvas,
                      let asset = active.renderFinalCapturedAsset() else { return }
                self.finish(with: .handoffAI(asset))
            },
            onCancel: { [weak self] in
                self?.finish(with: .cancelled)
            },
            onSave: { [weak self] mode, format in
                guard let self, let active = self.activeCanvas else { return }
                self.canvasDidRequestSave(on: active, overrideMode: mode, format: format)
            },
            onCopyOnly: { [weak self] in
                guard let self, let active = self.activeCanvas else { return }
                self.canvasDidRequestCopyOnly(on: active)
            },
            onComplete: { [weak self] in
                guard let self, let active = self.activeCanvas else { return }
                self.canvasDidRequestComplete(on: active)
            }
        )

        let hosting = NSHostingController(rootView: rootView)
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        let panel = FloatingToolbarPanel()
        panel.contentViewController = hosting
        self.toolbarHosting = hosting
        self.toolbarPanel = panel
        panel.orderFrontRegardless()
    }

    private func repositionToolbarForActiveCanvas() {
        guard let canvas = activeCanvas, canvas.phase == .selected else { return }
        positionToolbar(near: canvas.selectionRect, on: canvas)
    }

    /// Anchors the double-layer toolbar right below the bottom-right corner of the selection,
    /// flipping above or inside when approaching display edges so it never clips off-screen (`FR-02`).
    private func positionToolbar(near flippedSelection: CGRect, on canvas: SelectionCanvasView) {
        guard let panel = toolbarPanel, let hosting = toolbarHosting else { return }
        hosting.view.layoutSubtreeIfNeeded()
        let size = hosting.view.fittingSize
        guard size.width > 10, size.height > 10 else { return }

        let screenFrame = canvas.snapshot.appKitFrame
        // Convert flipped selection rect to global AppKit coordinates
        let selGlobalMinX = screenFrame.minX + flippedSelection.minX
        let selGlobalMaxX = screenFrame.minX + flippedSelection.maxX
        let selGlobalMinY = screenFrame.minY + (screenFrame.height - flippedSelection.maxY)
        let selGlobalMaxY = screenFrame.minY + (screenFrame.height - flippedSelection.minY)

        let gap: CGFloat = 8
        let margin: CGFloat = 10

        // Prefer right-aligned with selection's right edge
        var originX = selGlobalMaxX - size.width
        originX = max(screenFrame.minX + margin, min(screenFrame.maxX - size.width - margin, originX))

        // Prefer below selection; flip above if bottom edge doesn't fit; fallback inside bottom-right
        var originY = selGlobalMinY - size.height - gap
        if originY < screenFrame.minY + margin {
            let aboveY = selGlobalMaxY + gap
            if aboveY + size.height <= screenFrame.maxY - margin {
                originY = aboveY
            } else {
                originY = max(screenFrame.minY + margin, selGlobalMinY + margin)
            }
        }

        // Prevent toolbar from blocking narrow edge space when right-aligned
        if selGlobalMinX < screenFrame.minX + margin {
            originX = max(originX, screenFrame.minX + margin)
        }

        panel.setFrame(NSRect(origin: NSPoint(x: originX, y: originY), size: size), display: true)
        panel.orderFrontRegardless()
    }

    private func finish(with action: CaptureCompletionAction) {
        guard isActive else { return }
        let callback = onComplete
        onComplete = nil
        dismiss()
        callback?(action)
    }
}
