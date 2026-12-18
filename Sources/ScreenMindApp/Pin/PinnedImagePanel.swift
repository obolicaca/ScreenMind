import AppKit
import CaptureEngine
import Combine
import ScreenMindCore
import SwiftUI

@MainActor
protocol PinnedImagePanelDelegate: AnyObject {
    func pinPanelDidClose(_ panel: PinnedImagePanel)
    func pinPanelDidChangeClickThrough(_ panel: PinnedImagePanel)
    func pinPanel(_ panel: PinnedImagePanel, didRequestCopy asset: CapturedImageAsset)
    func pinPanel(_ panel: PinnedImagePanel, didRequestSave asset: CapturedImageAsset, overrideMode: ExportSaveMode?, format: ImageExportFormat)
    func pinPanel(_ panel: PinnedImagePanel, didRequestOCR asset: CapturedImageAsset)
    func pinPanel(_ panel: PinnedImagePanel, didRequestAI asset: CapturedImageAsset)
    func pinPanel(_ panel: PinnedImagePanel, didRequestDuplicatePin asset: CapturedImageAsset, offsetFrom origin: NSPoint)
    func pinPanel(_ panel: PinnedImagePanel, didRequestStartRecording region: CaptureRegionDescriptor)
    func pinPanelDidRequestNewFromClipboard(_ panel: PinnedImagePanel)
    func pinPanelAvailableGroups(_ panel: PinnedImagePanel) -> [String]
    func pinPanel(_ panel: PinnedImagePanel, didCreateGroup name: String)
}

/// Pure borderless floating desktop Pin panel (`FR-03`).
/// Context menu `@objc` action handlers live cleanly in `PinPanelContextActions.swift`.
@MainActor
final class PinnedImagePanel: NSPanel, PinnedImageCanvasDelegate {
    let pinID = UUID()
    weak var pinDelegate: PinnedImagePanelDelegate?

    var asset: CapturedImageAsset
    var currentTransformedImage: CGImage
    var transformState = PinTransformState()
    private(set) var isInlineEditing: Bool = false

    let settingsProvider: () -> AppSettings
    let canvasView: PinnedImageCanvasView

    private var wheelFilter = WheelStepperFilter(preciseThreshold: 6.0)
    private var hudDismissTask: DispatchWorkItem?

    private var inlineEditorState: AnnotationEditorState?
    private var inlineToolbarPanel: FloatingToolbarPanel?
    private var inlineToolbarHosting: NSHostingController<AnnotationToolbarView>?
    private var inlineCancellables: Set<AnyCancellable> = []

    private var clickThroughExitPanel: NSPanel?

    init(
        asset: CapturedImageAsset,
        initialOrigin: NSPoint?,
        settingsProvider: @escaping () -> AppSettings
    ) {
        self.asset = asset
        self.currentTransformedImage = asset.cgImage
        self.settingsProvider = settingsProvider

        let initialSize = PinImageTransformer.displayedLogicalSize(
            baseLogicalSize: asset.logicalSize,
            state: PinTransformState()
        )
        let origin = initialOrigin ?? Self.centeredOrigin(for: initialSize)
        let rect = NSRect(origin: origin, size: initialSize)

        self.canvasView = PinnedImageCanvasView(
            frame: NSRect(origin: .zero, size: initialSize),
            displayedImage: asset.cgImage
        )

        super.init(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.level = .statusBar
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovable = false
        self.hidesOnDeactivate = false
        self.acceptsMouseMovedEvents = true
        self.isReleasedWhenClosed = false

        canvasView.delegate = self
        canvasView.palette = settingsProvider().resolvedPalette
        self.contentView = canvasView
    }

    override var canBecomeKey: Bool { !transformState.isClickThrough }
    override var canBecomeMain: Bool { false }

    func applyTheme(theme: AppTheme? = nil, palette: ThemePalette, language: AppLanguage? = nil) {
        canvasView.palette = palette
        if let editor = inlineEditorState {
            if let theme { editor.theme = theme }
            editor.palette = palette
            if let language { editor.language = language }
            canvasView.needsDisplay = true
        }
        if transformState.isClickThrough && isVisible {
            presentClickThroughExitPill()
        }
    }

    func updateSavedFileURL(_ url: URL) {
        transformState.savedFileURL = url
    }

    func setVisible(_ visible: Bool) {
        if visible {
            orderFrontRegardless()
            if transformState.isClickThrough {
                clickThroughExitPanel?.orderFrontRegardless()
            }
            if isInlineEditing {
                inlineToolbarPanel?.orderFrontRegardless()
            }
        } else {
            orderOut(nil)
            clickThroughExitPanel?.orderOut(nil)
            inlineToolbarPanel?.orderOut(nil)
        }
    }

    func closeAndCleanup() {
        hudDismissTask?.cancel()
        hudDismissTask = nil
        exitInlineEditing(commit: false)
        dismissClickThroughExitPill()
        orderOut(nil)
        pinDelegate?.pinPanelDidClose(self)
    }

    func makeCurrentExportAsset() -> CapturedImageAsset {
        var unscaledState = transformState
        unscaledState.scale = 1.0
        unscaledState.isThumbnailMode = false
        let logical = PinImageTransformer.displayedLogicalSize(
            baseLogicalSize: asset.logicalSize,
            state: unscaledState
        )
        return CapturedImageAsset(
            cgImage: currentTransformedImage,
            logicalSize: logical,
            backingScaleFactor: asset.backingScaleFactor,
            region: asset.region,
            sourceTitle: asset.sourceTitle
        )
    }

    // MARK: - In-Place `Space` Inline Editing (Zero Full-Screen Dark Veil)

    func enterInlineEditing() {
        guard !isInlineEditing else { return }
        let settings = settingsProvider()
        guard settings.enablePinSpaceInlineEdit else {
            ToastHUD.shared.show(
                L10n.text("可在偏好设置中开启「贴图按 Space 原地二次标注」", "Enable “Space inline pin editing” in Settings", language: settings.language),
                systemImage: "info.circle",
                palette: settings.resolvedPalette
            )
            return
        }
        if transformState.isClickThrough {
            setClickThrough(false)
        }
        if transformState.isThumbnailMode {
            transformState.isThumbnailMode = false
            applyGeometryUpdate(keepCenter: true)
        }

        let state = AnnotationEditorState(
            theme: settings.theme,
            palette: settings.resolvedPalette,
            language: settings.language,
            defaultBlurStyle: settings.defaultMaskStyle
        )
        state.onCanvasNeedsRedraw = { [weak self] in
            self?.canvasView.needsDisplay = true
        }
        state.$isPropertyBarExpanded
            .combineLatest(state.$activeTool)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _ in
                self?.positionInlineToolbar()
            }
            .store(in: &inlineCancellables)

        self.inlineEditorState = state
        self.isInlineEditing = true
        canvasView.palette = settings.resolvedPalette
        canvasView.inlineEditorState = state
        canvasView.isInlineEditing = true

        let toolbarView = AnnotationToolbarView(
            editorState: state,
            mode: .pinInlineEdit,
            defaultSaveDisplayPath: settings.displayPath(for: .screenshot),
            defaultSaveMode: settings.exportSaveMode,
            completeActionPinAndCopy: settings.completeActionPinAndCopy,
            onPin: { [weak self] in
                guard let self else { return }
                self.exitInlineEditing(commit: true, showSavedToast: false)
                let duplicateAsset = self.makeCurrentExportAsset()
                let offsetOrigin = NSPoint(x: self.frame.origin.x + 22, y: self.frame.origin.y - 22)
                self.pinDelegate?.pinPanel(self, didRequestDuplicatePin: duplicateAsset, offsetFrom: offsetOrigin)
            },
            onScrollCapture: { [weak self] in
                guard let self else { return }
                let s = self.settingsProvider()
                ToastHUD.shared.show(
                    L10n.text("滚动长截图入口已预留，将在后续增强迭代中支持自动拼接", "Scrolling capture is planned for an upcoming release", language: s.language),
                    systemImage: "arrow.up.and.down.text.horizontal",
                    palette: s.resolvedPalette
                )
            },
            onStartRecording: { [weak self] in
                guard let self else { return }
                self.exitInlineEditing(commit: true, showSavedToast: false)
                let region = self.makeCurrentScreenRegionDescriptor()
                self.pinDelegate?.pinPanel(self, didRequestStartRecording: region)
            },
            onOCR: { [weak self] in
                guard let self else { return }
                self.exitInlineEditing(commit: true, showSavedToast: false)
                self.pinDelegate?.pinPanel(self, didRequestOCR: self.makeCurrentExportAsset())
            },
            onAskAI: { [weak self] in
                guard let self else { return }
                self.exitInlineEditing(commit: true, showSavedToast: false)
                self.pinDelegate?.pinPanel(self, didRequestAI: self.makeCurrentExportAsset())
            },
            onCancel: { [weak self] in
                self?.exitInlineEditing(commit: false)
            },
            onSave: { [weak self] overrideMode, format in
                guard let self else { return }
                self.exitInlineEditing(commit: true, showSavedToast: false)
                self.pinDelegate?.pinPanel(self, didRequestSave: self.makeCurrentExportAsset(), overrideMode: overrideMode, format: format)
            },
            onCopyOnly: { [weak self] in
                guard let self else { return }
                self.exitInlineEditing(commit: true, showSavedToast: false)
                self.pinDelegate?.pinPanel(self, didRequestCopy: self.makeCurrentExportAsset())
            },
            onComplete: { [weak self] in
                self?.exitInlineEditing(commit: true)
            }
        )

        let hosting = NSHostingController(rootView: toolbarView)
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        let toolbarPanel = FloatingToolbarPanel(level: NSWindow.Level(rawValue: level.rawValue + 2))
        toolbarPanel.contentViewController = hosting
        self.inlineToolbarHosting = hosting
        self.inlineToolbarPanel = toolbarPanel
        positionInlineToolbar()
        toolbarPanel.orderFrontRegardless()
        makeKeyAndOrderFront(nil)
        makeFirstResponder(canvasView)
    }

    func exitInlineEditing(commit: Bool, showSavedToast: Bool = true) {
        guard isInlineEditing else { return }
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        ToolbarPopupMenuHelper.dismiss()
        SystemColorPanelBridge.shared.unbind(closePanel: true)
        canvasView.commitInlineTextFieldIfNeeded()

        if commit, let editor = inlineEditorState, !editor.document.isEmpty {
            if let composited = canvasView.renderer.renderComposite(
                baseImage: currentTransformedImage,
                logicalSize: canvasView.bounds.size,
                document: editor.document,
                activeDraft: nil
            ) {
                var unscaledState = transformState
                unscaledState.scale = 1.0
                unscaledState.isThumbnailMode = false
                let baseOrientedSize = PinImageTransformer.displayedLogicalSize(
                    baseLogicalSize: asset.logicalSize,
                    state: unscaledState
                )
                self.asset = CapturedImageAsset(
                    cgImage: composited,
                    logicalSize: baseOrientedSize,
                    backingScaleFactor: asset.backingScaleFactor,
                    region: asset.region,
                    sourceTitle: asset.sourceTitle
                )
                self.currentTransformedImage = composited
                transformState.rotationSteps = 0
                transformState.flippedHorizontal = false
                transformState.flippedVertical = false
                transformState.isGrayscale = false
                canvasView.displayedImage = composited
                if showSavedToast {
                    let s = settingsProvider()
                    ToastHUD.shared.show(
                        L10n.text("已保存贴图新标注", "Saved pin annotations", language: s.language),
                        systemImage: "checkmark.circle.fill",
                        palette: s.resolvedPalette
                    )
                }
            }
        }

        canvasView.renderer.clearCache()
        inlineCancellables.removeAll()
        inlineToolbarPanel?.orderOut(nil)
        inlineToolbarPanel = nil
        inlineToolbarHosting = nil
        inlineEditorState = nil
        isInlineEditing = false
        canvasView.inlineEditorState = nil
        canvasView.isInlineEditing = false
    }

    private func makeCurrentScreenRegionDescriptor() -> CaptureRegionDescriptor {
        let hostScreen = screen ?? NSScreen.main
        let displayID: CGDirectDisplayID = {
            if let num = hostScreen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                return CGDirectDisplayID(num.uint32Value)
            }
            return asset.region?.displayID ?? CGMainDisplayID()
        }()
        let screenFrame = hostScreen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // AppKit bottom-left display-local coordinates (matches CoordinateMapper & SelectionCanvasView)
        let localRect = CGRect(
            x: frame.minX - screenFrame.minX,
            y: frame.minY - screenFrame.minY,
            width: frame.width,
            height: frame.height
        )
        return CaptureRegionDescriptor(
            displayID: displayID,
            appKitRect: frame,
            displayLocalRect: localRect,
            backingScaleFactor: hostScreen?.backingScaleFactor ?? asset.backingScaleFactor
        )
    }

    func setClickThrough(_ enabled: Bool) {
        if enabled && isInlineEditing {
            exitInlineEditing(commit: true)
        }
        transformState.isClickThrough = enabled
        ignoresMouseEvents = enabled
        if enabled {
            presentClickThroughExitPill()
            let s = settingsProvider()
            ToastHUD.shared.show(
                L10n.text("已开启鼠标穿透，点击胶囊或在菜单栏可随时恢复", "Click-through enabled — click pill or use Menu Bar to restore", language: s.language),
                systemImage: "cursorarrow.click.badge.clock",
                palette: s.resolvedPalette
            )
        } else {
            dismissClickThroughExitPill()
        }
        pinDelegate?.pinPanelDidChangeClickThrough(self)
    }

    // MARK: - PinnedImageCanvasDelegate

    func pinCanvasDidRequestDrag(by delta: CGSize) {
        guard !transformState.isPositionAndScaleLocked else { return }
        setFrameOrigin(NSPoint(x: frame.origin.x + delta.width, y: frame.origin.y + delta.height))
        if isInlineEditing { positionInlineToolbar() }
        positionClickThroughExitPill()
    }

    func pinCanvasDidDoubleClick(shiftPressed: Bool) {
        if shiftPressed {
            menuToggleThumbnailMode()
        } else {
            closeAndCleanup()
        }
    }

    func pinCanvasDidScroll(
        deltaY: CGFloat,
        isPrecise: Bool,
        isMomentum: Bool,
        modifiers: NSEvent.ModifierFlags
    ) {
        let steps = wheelFilter.consume(deltaY: deltaY, isPrecise: isPrecise, isMomentum: isMomentum)
        guard steps != 0 else { return }

        if modifiers.contains(.option) || modifiers.contains(.shift) {
            setOpacity(WheelStepperFilter.adjustPinOpacity(transformState.opacity, steps: steps))
        } else {
            guard !transformState.isPositionAndScaleLocked else { return }
            setZoom(WheelStepperFilter.adjustPinScale(transformState.scale, steps: steps))
        }
    }

    func pinCanvasDidRequestContextMenu(at event: NSEvent) {
        let groups = pinDelegate?.pinPanelAvailableGroups(self) ?? [PinTransformState.defaultGroupName]
        let menu = PinContextMenuBuilder.buildMenu(for: self, availableGroups: groups)
        NSMenu.popUpContextMenu(menu, with: event, for: canvasView)
    }

    func pinCanvasDidPressSpace() {
        isInlineEditing ? exitInlineEditing(commit: true) : enterInlineEditing()
    }

    func pinCanvasDidPressEscape() {
        if isInlineEditing { exitInlineEditing(commit: false) }
    }

    func pinCanvasDidRequestShortcut(_ shortcut: PinKeyboardShortcut) {
        switch shortcut {
        case .copyImage: menuCopyImage()
        case .saveDefault: menuSaveDefault()
        case .saveAskPath: menuSaveAskPath()
        case .sendToOCR: menuSendToOCR()
        case .sendToAI: menuSendToAI()
        case .toggleClickThrough: menuToggleClickThrough()
        case .newFromClipboard: menuNewFromClipboard()
        case .destroyPin: menuDestroyPin()
        }
    }

    // MARK: - Geometry, Transform & HUD Helpers

    func setZoom(_ scale: CGFloat) {
        transformState.scale = min(2.0, max(0.35, scale))
        transformState.isThumbnailMode = false
        applyGeometryUpdate(keepCenter: true)
        showBriefHUD("\(Int((transformState.scale * 100).rounded()))%")
    }

    func setOpacity(_ opacity: CGFloat) {
        transformState.opacity = min(1.0, max(0.25, opacity))
        alphaValue = transformState.opacity
        let pct = Int((transformState.opacity * 100).rounded())
        let lang = settingsProvider().language
        showBriefHUD(L10n.text("透明度 \(pct)%", "Opacity \(pct)%", language: lang))
    }

    func rebuildTransformedImage(keepCenter: Bool = true) {
        if let transformed = PinImageTransformer.applyTransform(to: asset.cgImage, state: transformState) {
            currentTransformedImage = transformed
            canvasView.displayedImage = transformed
        }
        applyGeometryUpdate(keepCenter: keepCenter)
    }

    func applyGeometryUpdate(keepCenter: Bool) {
        let nextSize = PinImageTransformer.displayedLogicalSize(
            baseLogicalSize: asset.logicalSize,
            state: transformState
        )
        let nextOrigin: NSPoint = keepCenter
            ? NSPoint(x: (frame.midX - nextSize.width / 2).rounded(), y: (frame.midY - nextSize.height / 2).rounded())
            : frame.origin

        setFrame(NSRect(origin: nextOrigin, size: nextSize), display: true)
        canvasView.frame = NSRect(origin: .zero, size: nextSize)
        if isInlineEditing { positionInlineToolbar() }
        positionClickThroughExitPill()
    }

    func showBriefHUD(_ text: String) {
        hudDismissTask?.cancel()
        canvasView.transientHUDText = text
        let task = DispatchWorkItem { [weak self] in
            self?.canvasView.transientHUDText = nil
        }
        hudDismissTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: task)
    }

    private func positionInlineToolbar() {
        guard isInlineEditing, let panel = inlineToolbarPanel, let hosting = inlineToolbarHosting else { return }
        hosting.view.layoutSubtreeIfNeeded()
        let size = hosting.view.fittingSize
        guard size.width > 10, size.height > 10 else { return }

        let screenFrame = screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let gap: CGFloat = 8, margin: CGFloat = 8
        let x = max(screenFrame.minX + margin, min(screenFrame.maxX - size.width - margin, frame.midX - size.width / 2))
        var y = frame.minY - size.height - gap
        if y < screenFrame.minY + margin {
            let aboveY = frame.maxY + gap
            y = (aboveY + size.height <= screenFrame.maxY - margin) ? aboveY : screenFrame.minY + margin
        }
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
        panel.orderFrontRegardless()
    }

    private func presentClickThroughExitPill() {
        dismissClickThroughExitPill()
        let settings = settingsProvider()
        let pill = ClickThroughExitPillView(palette: settings.resolvedPalette, language: settings.language) { [weak self] in
            self?.setClickThrough(false)
        }
        let hosting = NSHostingController(rootView: pill)
        hosting.view.layoutSubtreeIfNeeded()
        let sz = hosting.view.fittingSize

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: sz),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: level.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.contentViewController = hosting
        clickThroughExitPanel = panel
        positionClickThroughExitPill()
        panel.orderFrontRegardless()
    }

    private func positionClickThroughExitPill() {
        guard let pill = clickThroughExitPanel else { return }
        let sz = pill.frame.size
        let visible = screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = max(visible.minX + 6, min(visible.maxX - sz.width - 6, frame.maxX - sz.width - 4))
        var y = frame.maxY + 4
        if y + sz.height > visible.maxY - 4 {
            // Clamp cleanly inside top-right corner or below the pin when pin touches top screen edge
            y = max(visible.minY + 6, min(visible.maxY - sz.height - 6, frame.maxY - sz.height - 6))
        }
        pill.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func dismissClickThroughExitPill() {
        clickThroughExitPanel?.orderOut(nil)
        clickThroughExitPanel = nil
    }

    private static func centeredOrigin(for size: CGSize) -> NSPoint {
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: (screenFrame.midX - size.width / 2).rounded(), y: (screenFrame.midY - size.height / 2).rounded())
    }
}

private struct ClickThroughExitPillView: View {
    let palette: ThemePalette
    let language: AppLanguage
    let onExit: () -> Void

    var body: some View {
        Button(action: onExit) {
            HStack(spacing: 4) {
                Image(systemName: "cursorarrow.click")
                    .font(.system(size: 10, weight: .semibold))
                Text(L10n.text("退出穿透", "Exit Click-Through", language: language))
                    .font(.system(size: 10.5, weight: .medium))
            }
            .foregroundStyle(palette.accentForegroundColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(palette.accentPrimaryColor.opacity(0.94))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(3)
    }
}
