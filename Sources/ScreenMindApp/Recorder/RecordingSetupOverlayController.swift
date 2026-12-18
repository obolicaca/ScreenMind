import AppKit
import CaptureEngine
import RecorderEngine
import ScreenMindCore
import SwiftUI

/// Outcome returned when the user finishes or cancels the Stage 1 pre-recording setup overlay.
enum RecordingSetupOutcome: Sendable {
    case start(RecordingOptions)
    case cancelled
}

@MainActor
final class RecordingSetupState: ObservableObject {
    @Published var aspectPreset: RecordingAspectPreset = .freeform
    @Published var hasSelection: Bool = false
    @Published var selectionAppKitRect: CGRect = .zero
    @Published var activeDisplayID: CGDirectDisplayID
    @Published var activeDisplayFrame: CGRect
    @Published var activeBackingScale: CGFloat

    @Published var framesPerSecond: Int
    @Published var captureSystemAudio: Bool
    @Published var captureMicrophone: Bool = false
    @Published var showClickRipple: Bool = true
    @Published var showKeystrokeHUD: Bool = true
    @Published var countdownEnabled: Bool = true

    init(
        displayID: CGDirectDisplayID,
        displayFrame: CGRect,
        backingScale: CGFloat,
        settings: AppSettings
    ) {
        self.activeDisplayID = displayID
        self.activeDisplayFrame = displayFrame
        self.activeBackingScale = backingScale
        self.framesPerSecond = settings.defaultRecordingFPS == 30 ? 30 : 60
        self.captureSystemAudio = settings.captureSystemAudioByDefault
        // Start unselected so the user freely drags or clicks a window, matching Capture & Pin (⇧⌘A).
        self.hasSelection = false
        self.selectionAppKitRect = .zero
    }

    var pixelDimensionsText: String {
        let size = currentPixelSize
        return "\(Int(size.width)) × \(Int(size.height))"
    }

    var currentPixelSize: CGSize {
        guard hasSelection else { return .zero }
        if aspectPreset == .fullScreen {
            return RecordingRegionGeometry.evenPixelSize(
                for: activeDisplayFrame.size,
                backingScaleFactor: activeBackingScale
            )
        }
        guard selectionAppKitRect.width >= 2, selectionAppKitRect.height >= 2 else { return .zero }
        let crop = RecordingRegionGeometry.resolveCrop(
            appKitRect: selectionAppKitRect,
            displayAppKitFrame: activeDisplayFrame,
            backingScaleFactor: activeBackingScale
        )
        return crop.pixelSize
    }

    func clearSelection() {
        hasSelection = false
        aspectPreset = .freeform
        selectionAppKitRect = .zero
    }

    func applyPreset(_ preset: RecordingAspectPreset) {
        aspectPreset = preset
        if preset == .fullScreen {
            hasSelection = true
            selectionAppKitRect = activeDisplayFrame
            return
        }
        if let ratio = preset.aspectRatio {
            hasSelection = true
            let maxW = activeDisplayFrame.width * 0.72
            let maxH = activeDisplayFrame.height * 0.74
            var w = maxW
            var h = w / ratio
            if h > maxH {
                h = maxH
                w = h * ratio
            }
            w = max(180, w.rounded())
            h = max(180, h.rounded())
            selectionAppKitRect = CGRect(
                x: (activeDisplayFrame.midX - w / 2.0).rounded(),
                y: (activeDisplayFrame.midY - h / 2.0).rounded(),
                width: w,
                height: h
            )
        } else {
            // Freeform: if currently full screen or empty, shrink to comfortable centered frame
            if !hasSelection
                || (abs(selectionAppKitRect.width - activeDisplayFrame.width) < 4
                    && abs(selectionAppKitRect.height - activeDisplayFrame.height) < 4) {
                hasSelection = true
                let w = (activeDisplayFrame.width * 0.64).rounded()
                let h = (activeDisplayFrame.height * 0.62).rounded()
                selectionAppKitRect = CGRect(
                    x: (activeDisplayFrame.midX - w / 2.0).rounded(),
                    y: (activeDisplayFrame.midY - h / 2.0).rounded(),
                    width: w,
                    height: h
                )
            }
        }
    }

    func makeRecordingOptions() -> RecordingOptions {
        let region: RecordingRegionMode
        if aspectPreset == .fullScreen {
            region = .fullScreen(displayID: activeDisplayID)
        } else {
            region = .customRect(selectionAppKitRect, displayID: activeDisplayID)
        }
        return RecordingOptions(
            region: region,
            framesPerSecond: framesPerSecond,
            captureSystemAudio: captureSystemAudio,
            captureMicrophone: captureMicrophone,
            showClickRipple: showClickRipple,
            showKeystrokeHUD: showKeystrokeHUD,
            countdownSeconds: countdownEnabled ? 3 : 0
        )
    }
}

/// Manages Stage 1 (`FR-01.1 Path B` & `FR-01.2`): multi-display pre-recording region overlay + shadow-free setup bar.
@MainActor
final class RecordingSetupOverlayController {
    private var overlayPanels: [(displayID: CGDirectDisplayID, panel: SelectionOverlayPanel, canvas: RecordingRegionSetupCanvas)] = []
    private var toolbarPanel: NSPanel?
    private var state: RecordingSetupState?
    private var keyMonitor: Any?
    private var completion: ((RecordingSetupOutcome) -> Void)?

    var isPresented: Bool {
        !overlayPanels.isEmpty
    }

    func present(
        settingsStore: SettingsStore,
        onComplete: @escaping (RecordingSetupOutcome) -> Void
    ) {
        dismiss()
        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            onComplete(.cancelled)
            return
        }

        let mouse = NSEvent.mouseLocation
        let initialScreen = screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? screens[0]
        let initialID = Self.displayID(for: initialScreen)

        let setupState = RecordingSetupState(
            displayID: initialID,
            displayFrame: initialScreen.frame,
            backingScale: initialScreen.backingScaleFactor,
            settings: settingsStore.settings
        )
        self.state = setupState
        self.completion = onComplete

        let palette = settingsStore.settings.resolvedPalette
        let visibleWindows = Self.snapshotVisibleWindows(screens: screens)

        for screen in screens {
            let dID = Self.displayID(for: screen)
            let panel = SelectionOverlayPanel(contentRect: screen.frame)
            panel.setFrame(screen.frame, display: false)
            let canvas = RecordingRegionSetupCanvas(
                frame: NSRect(origin: .zero, size: screen.frame.size),
                displayID: dID,
                displayFrame: screen.frame,
                backingScale: screen.backingScaleFactor,
                palette: palette,
                language: settingsStore.settings.language,
                windows: visibleWindows,
                state: setupState
            )
            canvas.onRectMutated = { [weak self] isDragging in
                self?.refreshAllCanvasesAndToolbar(hideToolbarWhileDragging: isDragging)
            }
            canvas.onSelectionCleared = { [weak self] in
                self?.refreshAllCanvasesAndToolbar(hideToolbarWhileDragging: false)
            }
            canvas.onConfirmStart = { [weak self] in
                self?.confirmStart()
            }
            canvas.onCancel = { [weak self] in
                self?.cancel()
            }
            panel.contentView = canvas
            panel.orderFrontRegardless()
            overlayPanels.append((dID, panel, canvas))
        }

        NSApp.activate(ignoringOtherApps: true)
        NSApp.activate()
        if let activeEntry = overlayPanels.first(where: { $0.displayID == initialID }) ?? overlayPanels.first {
            activeEntry.panel.makeKeyAndOrderFront(nil)
            activeEntry.panel.makeFirstResponder(activeEntry.canvas)
            activeEntry.canvas.refreshHoverAtCurrentMouse()
            DispatchQueue.main.async { [weak self, weak panel = activeEntry.panel, weak canvas = activeEntry.canvas] in
                guard let self, self.isPresented, let panel, let canvas else { return }
                if !panel.isKeyWindow {
                    NSApp.activate(ignoringOtherApps: true)
                    NSApp.activate()
                    panel.makeKeyAndOrderFront(nil)
                    panel.makeFirstResponder(canvas)
                }
            }
        }
        NSCursor.crosshair.set()

        prepareToolbarPanel(state: setupState, settingsStore: settingsStore)
        installKeyboardMonitor()
        refreshAllCanvasesAndToolbar(hideToolbarWhileDragging: false)
    }

    func dismiss() {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        NSCursor.arrow.set()
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        toolbarPanel?.orderOut(nil)
        toolbarPanel = nil
        for entry in overlayPanels {
            entry.panel.orderOut(nil)
        }
        overlayPanels.removeAll()
        state = nil
        completion = nil
    }

    private func confirmStart() {
        guard let state, state.hasSelection else { return }
        let options = state.makeRecordingOptions()
        let cb = completion
        dismiss()
        cb?(.start(options))
    }

    private func cancel() {
        let cb = completion
        dismiss()
        cb?(.cancelled)
    }

    private func prepareToolbarPanel(state: RecordingSetupState, settingsStore: SettingsStore) {
        let view = RecordingSetupToolbarView(
            state: state,
            settingsStore: settingsStore,
            onPresetChanged: { [weak self] preset in
                state.applyPreset(preset)
                self?.refreshAllCanvasesAndToolbar(hideToolbarWhileDragging: false)
            },
            onCancel: { [weak self] in
                self?.cancel()
            },
            onStart: { [weak self] in
                self?.confirmStart()
            }
        )
        let hosting = NSHostingController(rootView: view)
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 82),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.contentViewController = hosting
        toolbarPanel = panel
        // Keep hidden until the user finishes dragging or clicks a window / presses Space.
    }

    private func refreshAllCanvasesAndToolbar(hideToolbarWhileDragging: Bool) {
        for entry in overlayPanels {
            entry.canvas.needsDisplay = true
        }
        guard let state, let panel = toolbarPanel else { return }
        if !state.hasSelection || hideToolbarWhileDragging {
            FloatingDarkTooltipPresenter.shared.hideImmediately()
            panel.orderOut(nil)
        } else {
            repositionToolbar(for: state)
            panel.orderFrontRegardless()
        }
    }

    private func repositionToolbar(for state: RecordingSetupState) {
        guard let panel = toolbarPanel, let contentView = panel.contentView else { return }
        contentView.layoutSubtreeIfNeeded()
        let fitting = contentView.fittingSize
        let width = max(480, min(660, fitting.width.rounded(.up)))
        let height = max(76, fitting.height.rounded(.up))
        let screenFrame = state.activeDisplayFrame

        let targetX: CGFloat
        let targetY: CGFloat

        if state.aspectPreset == .fullScreen {
            targetX = screenFrame.midX - width / 2.0
            targetY = screenFrame.minY + 48
        } else {
            let rect = state.selectionAppKitRect
            targetX = min(
                max(rect.midX - width / 2.0, screenFrame.minX + 14),
                screenFrame.maxX - width - 14
            )
            let belowY = rect.minY - height - 14
            let aboveY = rect.maxY + 14
            if belowY >= screenFrame.minY + 14 {
                targetY = belowY
            } else if aboveY + height <= screenFrame.maxY - 14 {
                targetY = aboveY
            } else {
                targetY = screenFrame.minY + 24
            }
        }

        panel.setFrame(
            NSRect(x: targetX.rounded(), y: targetY.rounded(), width: width.rounded(), height: height.rounded()),
            display: true
        )
    }

    private func installKeyboardMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isPresented else { return event }
            if let keyWindow = NSApp.keyWindow {
                let isOwned = self.overlayPanels.contains(where: { $0.panel === keyWindow })
                    || keyWindow === self.toolbarPanel
                if !isOwned {
                    return event
                }
            }
            if let textView = NSApp.keyWindow?.firstResponder as? NSTextView, textView.hasMarkedText() {
                return event
            }
            if event.keyCode == 53 { // Escape
                self.cancel()
                return nil
            }
            if event.keyCode == 49 { // Space -> quick Full Screen selection on cursor display
                if let state = self.state, !state.hasSelection {
                    let mouse = NSEvent.mouseLocation
                    if let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) {
                        state.activeDisplayID = Self.displayID(for: targetScreen)
                        state.activeDisplayFrame = targetScreen.frame
                        state.activeBackingScale = targetScreen.backingScaleFactor
                    }
                    state.applyPreset(.fullScreen)
                    self.refreshAllCanvasesAndToolbar(hideToolbarWhileDragging: false)
                    return nil
                }
            }
            if event.keyCode == 36 || event.keyCode == 76 { // Return / Enter
                guard let state = self.state, state.hasSelection else { return nil }
                self.confirmStart()
                return nil
            }
            return event
        }
    }

    private static func snapshotVisibleWindows(screens: [NSScreen]) -> [DetectedWindowInfo] {
        guard let primaryHeight = screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? screens.first?.frame.height else {
            return []
        }
        guard let rawList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let displayFrames = screens.map(\.frame)
        return rawList.compactMap { entry -> DetectedWindowInfo? in
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let windowID = entry[kCGWindowNumber as String] as? UInt32,
                  let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let quartzRect = CGRect(dictionaryRepresentation: boundsDict) else {
                return nil
            }
            let appKitFrame = CoordinateMapper.quartzToAppKit(quartzRect, primaryScreenHeight: primaryHeight)
            let ownerName = (entry[kCGWindowOwnerName as String] as? String) ?? ""
            let title = (entry[kCGWindowName as String] as? String) ?? ""
            let ownerBundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            guard WindowHitDetector.isEligibleUserWindow(
                ownerBundleID: ownerBundleID,
                ownerName: ownerName,
                title: title,
                appKitFrame: appKitFrame,
                displayFrames: displayFrames,
                minimumVisibleDimension: WindowHitDetector.minimumWindowDimension
            ) else {
                return nil
            }
            let matchedScreen = screens.max(by: { lhs, rhs in
                let a = appKitFrame.intersection(lhs.frame)
                let b = appKitFrame.intersection(rhs.frame)
                let areaA = a.isNull ? 0 : a.width * a.height
                let areaB = b.isNull ? 0 : b.width * b.height
                return areaA < areaB
            }) ?? screens[0]
            return DetectedWindowInfo(
                id: windowID,
                ownerName: ownerName,
                title: title,
                appKitFrame: appKitFrame,
                displayID: Self.displayID(for: matchedScreen)
            )
        }
    }

    private static func displayID(for screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            .map { CGDirectDisplayID($0.uint32Value) } ?? CGMainDisplayID()
    }
}

// MARK: - Interactive Region Selection Canvas

@MainActor
private final class RecordingRegionSetupCanvas: NSView {
    private enum DragMode {
        case none
        case creating(origin: CGPoint, didMove: Bool)
        case moving(offset: CGPoint)
        case resizing(handle: Handle)
    }

    private enum Handle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }

    private let displayID: CGDirectDisplayID
    private let displayFrame: CGRect
    private let backingScale: CGFloat
    private let palette: ThemePalette
    private let language: AppLanguage
    private let windows: [DetectedWindowInfo]
    private let state: RecordingSetupState

    private var dragMode: DragMode = .none
    private var hoveredWindow: DetectedWindowInfo?
    private var hoveredWindowLocalRect: CGRect?
    private var draftCreatingRect: CGRect?
    private var trackingArea: NSTrackingArea?

    var onRectMutated: ((Bool) -> Void)?
    var onSelectionCleared: (() -> Void)?
    var onConfirmStart: (() -> Void)?
    var onCancel: (() -> Void)?

    init(
        frame: NSRect,
        displayID: CGDirectDisplayID,
        displayFrame: CGRect,
        backingScale: CGFloat,
        palette: ThemePalette,
        language: AppLanguage,
        windows: [DetectedWindowInfo],
        state: RecordingSetupState
    ) {
        self.displayID = displayID
        self.displayFrame = displayFrame
        self.backingScale = backingScale
        self.palette = palette
        self.language = language
        self.windows = windows
        self.state = state
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    func refreshHoverAtCurrentMouse() {
        guard !state.hasSelection else {
            hoveredWindow = nil
            hoveredWindowLocalRect = nil
            return
        }
        let global = NSEvent.mouseLocation
        guard displayFrame.contains(global) else {
            hoveredWindow = nil
            hoveredWindowLocalRect = nil
            needsDisplay = true
            return
        }
        updateWindowHover(atGlobalPoint: global)
        needsDisplay = true
    }

    private var isActiveDisplay: Bool {
        state.activeDisplayID == displayID
    }

    private var localSelectionRect: CGRect {
        guard isActiveDisplay, state.hasSelection else { return .zero }
        let global = state.selectionAppKitRect
        return CGRect(
            x: global.origin.x - displayFrame.origin.x,
            y: global.origin.y - displayFrame.origin.y,
            width: global.width,
            height: global.height
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()

        // Dim scrim outside selection
        ctx.setFillColor(NSColor.black.withAlphaComponent(state.hasSelection || draftCreatingRect != nil ? 0.40 : 0.34).cgColor)
        ctx.fill(bounds)

        // 1. Live drag creation preview before mouseUp
        if let draft = draftCreatingRect?.intersection(bounds), draft.width >= 4, draft.height >= 4 {
            ctx.clear(draft)
            drawActiveSelectionChrome(rect: draft, showHandlesAndGuides: false)
            let pxSize = RecordingRegionGeometry.evenPixelSize(for: draft.size, backingScaleFactor: backingScale)
            drawResolutionBadge(text: "\(Int(pxSize.width)) × \(Int(pxSize.height)) px", selectionRect: draft)
            ctx.restoreGState()
            return
        }

        // 2. Unselected phase: smart window snap preview + minimal top instruction pill (identical to Capture & Pin)
        if !state.hasSelection {
            if let snapRect = hoveredWindowLocalRect?.intersection(bounds), snapRect.width >= 8, snapRect.height >= 8 {
                ctx.clear(snapRect)
                drawSnapPreviewFrame(rect: snapRect, in: ctx)
                if let win = hoveredWindow {
                    let title = win.title.isEmpty ? win.ownerName : "\(win.ownerName) · \(win.title)"
                    let pxSize = RecordingRegionGeometry.evenPixelSize(for: snapRect.size, backingScaleFactor: backingScale)
                    let label = title.isEmpty
                        ? "\(Int(pxSize.width)) × \(Int(pxSize.height)) px"
                        : "\(Int(pxSize.width)) × \(Int(pxSize.height)) · \(title)"
                    drawResolutionBadge(text: label, selectionRect: snapRect)
                }
            }
            if displayFrame.contains(NSEvent.mouseLocation) || isActiveDisplay {
                drawTopHintPill()
            }
            ctx.restoreGState()
            return
        }

        guard isActiveDisplay else {
            ctx.restoreGState()
            return
        }

        let rect = localSelectionRect.intersection(bounds)
        guard rect.width >= 4, rect.height >= 4 else {
            ctx.restoreGState()
            return
        }

        // 3. Selected phase: crisp cutout, theme-matched border, guides & 8 handles
        ctx.clear(rect)
        drawActiveSelectionChrome(
            rect: rect,
            showHandlesAndGuides: state.aspectPreset != .fullScreen && rect.width > 120 && rect.height > 90
        )

        let fullPrefix = L10n.text("全屏 · ", "Full Screen · ", language: language)
        let badgeText = state.aspectPreset == .fullScreen
            ? "\(fullPrefix)\(state.pixelDimensionsText) px"
            : "\(state.pixelDimensionsText) px"
        drawResolutionBadge(text: badgeText, selectionRect: rect)

        ctx.restoreGState()
    }

    private func drawSnapPreviewFrame(rect: CGRect, in ctx: CGContext) {
        let inset = rect.insetBy(dx: 1, dy: 1)
        ctx.saveGState()
        ctx.setStrokeColor(palette.selectionHaloNSColor.cgColor)
        ctx.setLineWidth(3.2)
        ctx.stroke(inset)
        ctx.setStrokeColor(palette.selectionStrokeNSColor.withAlphaComponent(0.96).cgColor)
        ctx.setLineWidth(2.0)
        ctx.setLineDash(phase: 0, lengths: [6, 3])
        ctx.stroke(inset)
        ctx.restoreGState()
    }

    private func drawActiveSelectionChrome(rect: CGRect, showHandlesAndGuides: Bool) {
        let borderRect = rect.insetBy(dx: 1, dy: 1)
        let haloPath = NSBezierPath(rect: borderRect)
        haloPath.lineWidth = 3.4
        palette.selectionHaloNSColor.setStroke()
        haloPath.stroke()

        let borderPath = NSBezierPath(rect: borderRect)
        borderPath.lineWidth = 2.0
        palette.selectionStrokeNSColor.withAlphaComponent(0.96).setStroke()
        borderPath.stroke()

        if showHandlesAndGuides {
            let guideColor = NSColor.white.withAlphaComponent(0.22)
            guideColor.setStroke()
            let guides = NSBezierPath()
            guides.lineWidth = 0.75
            for i in 1 ... 2 {
                let gx = rect.minX + rect.width * CGFloat(i) / 3.0
                guides.move(to: CGPoint(x: gx, y: rect.minY))
                guides.line(to: CGPoint(x: gx, y: rect.maxY))
                let gy = rect.minY + rect.height * CGFloat(i) / 3.0
                guides.move(to: CGPoint(x: rect.minX, y: gy))
                guides.line(to: CGPoint(x: rect.maxX, y: gy))
            }
            guides.stroke()

            for handle in Handle.allCases {
                let center = handlePoint(handle, in: rect)
                let dot = NSRect(x: center.x - 4.5, y: center.y - 4.5, width: 9, height: 9)
                let path = NSBezierPath(roundedRect: dot, xRadius: 2.5, yRadius: 2.5)
                NSColor.white.setFill()
                path.fill()
                palette.selectionStrokeNSColor.setStroke()
                path.lineWidth = 1.5
                path.stroke()
            }
        }
    }

    private func drawTopHintPill() {
        let text = L10n.text(
            "拖拽框选录制区域 · 单击选中窗口 · 空格全屏 · Esc 取消",
            "Drag to select area · Click window · Space for Full Screen · Esc to cancel",
            language: language
        )
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor(hex: palette.tooltipForegroundHex)
        ]
        let nsStr = text as NSString
        let textSize = nsStr.size(withAttributes: attrs)
        let padH: CGFloat = 14
        let padV: CGFloat = 7
        let w = min(bounds.width - 32, textSize.width + padH * 2)
        let h = textSize.height + padV * 2
        let x = ((bounds.width - w) / 2.0).rounded()
        let y = (bounds.maxY - h - 42).rounded()

        let pillRect = NSRect(x: x, y: y, width: w.rounded(), height: h.rounded())
        let bgPath = NSBezierPath(roundedRect: pillRect, xRadius: h / 2.0, yRadius: h / 2.0)
        NSColor(hex: palette.tooltipBackgroundHex, alpha: 0.88).setFill()
        bgPath.fill()
        NSColor(hex: palette.tooltipForegroundHex, alpha: 0.18).setStroke()
        bgPath.lineWidth = 0.8
        bgPath.stroke()

        nsStr.draw(at: NSPoint(x: pillRect.minX + padH, y: pillRect.minY + padV), withAttributes: attrs)
    }

    private func drawResolutionBadge(text: String, selectionRect: CGRect) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor(hex: palette.tooltipForegroundHex)
        ]
        let nsStr = text as NSString
        let textSize = nsStr.size(withAttributes: attrs)
        let padH: CGFloat = 9
        let padV: CGFloat = 4
        let badgeW = min(bounds.width - 20, textSize.width + padH * 2)
        let badgeH = textSize.height + padV * 2

        let bx = min(max(selectionRect.minX, 10), bounds.maxX - badgeW - 10)
        var by = selectionRect.maxY + 8
        if by + badgeH > bounds.maxY - 10 {
            by = max(10, selectionRect.maxY - badgeH - 10)
        }

        let badgeRect = NSRect(x: bx.rounded(), y: by.rounded(), width: badgeW.rounded(), height: badgeH.rounded())
        let bgPath = NSBezierPath(roundedRect: badgeRect, xRadius: 6, yRadius: 6)
        NSColor(hex: palette.tooltipBackgroundHex, alpha: 0.88).setFill()
        bgPath.fill()
        NSColor(hex: palette.tooltipForegroundHex, alpha: 0.16).setStroke()
        bgPath.lineWidth = 0.8
        bgPath.stroke()

        nsStr.draw(
            in: NSRect(x: badgeRect.minX + padH, y: badgeRect.minY + padV, width: badgeW - padH * 2, height: textSize.height),
            withAttributes: attrs
        )
    }

    private func updateWindowHover(atGlobalPoint globalPoint: CGPoint) {
        hoveredWindow = WindowHitDetector.hitTest(
            globalPoint: globalPoint,
            windowsFrontToBack: windows,
            displayFrame: displayFrame
        )
        if let win = hoveredWindow {
            hoveredWindowLocalRect = CoordinateMapper.globalToDisplayLocal(win.appKitFrame, displayAppKitFrame: displayFrame)
        } else {
            hoveredWindowLocalRect = nil
        }
    }

    override func mouseExited(with event: NSEvent) {
        if !state.hasSelection {
            hoveredWindow = nil
            hoveredWindowLocalRect = nil
            needsDisplay = true
        }
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)

        if !state.hasSelection {
            NSCursor.crosshair.set()
            updateWindowHover(atGlobalPoint: NSEvent.mouseLocation)
            needsDisplay = true
            return
        }

        if isActiveDisplay && state.aspectPreset != .fullScreen {
            let rect = localSelectionRect
            for handle in Handle.allCases {
                let hp = handlePoint(handle, in: rect)
                if hypot(pt.x - hp.x, pt.y - hp.y) <= 10 {
                    cursor(for: handle).set()
                    return
                }
            }
            if rect.contains(pt) {
                NSCursor.openHand.set()
                return
            }
        }
        NSCursor.crosshair.set()
    }

    override func rightMouseDown(with event: NSEvent) {
        if state.hasSelection {
            state.clearSelection()
            draftCreatingRect = nil
            dragMode = .none
            NSCursor.crosshair.set()
            updateWindowHover(atGlobalPoint: NSEvent.mouseLocation)
            onSelectionCleared?()
        } else {
            onCancel?()
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        let pt = convert(event.locationInWindow, from: nil)

        // When unselected: start drag-to-select (or single-click snap to hovered window on mouseUp)
        if !state.hasSelection {
            state.activeDisplayID = displayID
            state.activeDisplayFrame = displayFrame
            state.activeBackingScale = backingScale
            dragMode = .creating(origin: pt, didMove: false)
            draftCreatingRect = nil
            needsDisplay = true
            return
        }

        // Switching displays by clicking another screen while selected
        if !isActiveDisplay {
            state.activeDisplayID = displayID
            state.activeDisplayFrame = displayFrame
            state.activeBackingScale = backingScale
            if state.aspectPreset == .fullScreen {
                state.selectionAppKitRect = displayFrame
                onRectMutated?(false)
                return
            }
        }

        let rect = localSelectionRect
        if state.aspectPreset != .fullScreen {
            for handle in Handle.allCases {
                let hp = handlePoint(handle, in: rect)
                if hypot(pt.x - hp.x, pt.y - hp.y) <= 10 {
                    dragMode = .resizing(handle: handle)
                    onRectMutated?(true)
                    return
                }
            }
            if rect.contains(pt) {
                NSCursor.closedHand.set()
                dragMode = .moving(offset: CGPoint(x: pt.x - rect.origin.x, y: pt.y - rect.origin.y))
                onRectMutated?(true)
                return
            }
        }

        // Dragging outside existing selection starts a fresh freeform selection
        if state.aspectPreset == .fullScreen {
            state.aspectPreset = .freeform
        }
        dragMode = .creating(origin: pt, didMove: false)
        draftCreatingRect = nil
        onRectMutated?(true)
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = clampedPoint(convert(event.locationInWindow, from: nil))

        switch dragMode {
        case .none:
            return

        case let .creating(origin, _):
            let dx = abs(pt.x - origin.x)
            let dy = abs(pt.y - origin.y)
            guard dx >= 4 || dy >= 4 else { return }
            dragMode = .creating(origin: origin, didMove: true)
            let w = dx
            var h = dy
            if let ratio = state.aspectPreset.aspectRatio {
                h = max(12, w / ratio)
            }
            let x = pt.x >= origin.x ? origin.x : origin.x - w
            let y = pt.y >= origin.y ? origin.y : origin.y - h
            let rawLocal = CGRect(x: x, y: y, width: w, height: h).intersection(bounds)
            draftCreatingRect = rawLocal
            hoveredWindow = nil
            hoveredWindowLocalRect = nil
            needsDisplay = true

        case let .moving(offset):
            let current = localSelectionRect
            let nx = min(max(0, pt.x - offset.x), bounds.width - current.width)
            let ny = min(max(0, pt.y - offset.y), bounds.height - current.height)
            applyLocalRect(CGRect(x: nx.rounded(), y: ny.rounded(), width: current.width, height: current.height), isDragging: true)

        case let .resizing(handle):
            var r = localSelectionRect
            let minSide: CGFloat = 80
            switch handle {
            case .left:
                let newMinX = min(pt.x, r.maxX - minSide)
                r = CGRect(x: newMinX, y: r.minY, width: r.maxX - newMinX, height: r.height)
            case .right:
                r.size.width = max(minSide, pt.x - r.minX)
            case .bottom:
                let newMinY = min(pt.y, r.maxY - minSide)
                r = CGRect(x: r.minX, y: newMinY, width: r.width, height: r.maxY - newMinY)
            case .top:
                r.size.height = max(minSide, pt.y - r.minY)
            case .topLeft:
                let newMinX = min(pt.x, r.maxX - minSide)
                let newH = max(minSide, pt.y - r.minY)
                r = CGRect(x: newMinX, y: r.minY, width: r.maxX - newMinX, height: newH)
            case .topRight:
                r.size.width = max(minSide, pt.x - r.minX)
                r.size.height = max(minSide, pt.y - r.minY)
            case .bottomLeft:
                let newMinX = min(pt.x, r.maxX - minSide)
                let newMinY = min(pt.y, r.maxY - minSide)
                r = CGRect(x: newMinX, y: newMinY, width: r.maxX - newMinX, height: r.maxY - newMinY)
            case .bottomRight:
                let newMinY = min(pt.y, r.maxY - minSide)
                r = CGRect(x: r.minX, y: newMinY, width: max(minSide, pt.x - r.minX), height: r.maxY - newMinY)
            }
            if let ratio = state.aspectPreset.aspectRatio {
                if handle == .top || handle == .bottom {
                    r.size.width = max(minSide, (r.size.height * ratio).rounded())
                } else {
                    r.size.height = max(minSide, (r.size.width / ratio).rounded())
                }
            }
            applyLocalRect(clampLocalRect(r), isDragging: true)
        }
    }

    override func mouseUp(with event: NSEvent) {
        let mode = dragMode
        dragMode = .none

        switch mode {
        case let .creating(_, didMove):
            if didMove, let draft = draftCreatingRect, draft.width >= 16, draft.height >= 16 {
                draftCreatingRect = nil
                applyLocalRect(clampLocalRect(draft), isDragging: false)
            } else {
                draftCreatingRect = nil
                if !state.hasSelection, let snap = hoveredWindowLocalRect, snap.width >= 24, snap.height >= 24 {
                    applyLocalRect(clampLocalRect(snap), isDragging: false)
                } else {
                    onRectMutated?(false)
                }
            }

        case .moving, .resizing:
            if state.hasSelection {
                NSCursor.openHand.set()
            }
            onRectMutated?(false)

        case .none:
            break
        }
    }

    private func applyLocalRect(_ local: CGRect, isDragging: Bool) {
        state.activeDisplayID = displayID
        state.activeDisplayFrame = displayFrame
        state.activeBackingScale = backingScale
        state.hasSelection = true
        state.selectionAppKitRect = CGRect(
            x: (displayFrame.origin.x + local.origin.x).rounded(),
            y: (displayFrame.origin.y + local.origin.y).rounded(),
            width: max(80, local.width.rounded()),
            height: max(60, local.height.rounded())
        )
        hoveredWindow = nil
        hoveredWindowLocalRect = nil
        onRectMutated?(isDragging)
    }

    private func cursor(for handle: Handle) -> NSCursor {
        switch handle {
        case .left, .right: .resizeLeftRight
        case .top, .bottom: .resizeUpDown
        case .topLeft, .topRight, .bottomLeft, .bottomRight: .crosshair
        }
    }

    private func clampedPoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(0, p.x), bounds.width), y: min(max(0, p.y), bounds.height))
    }

    private func clampLocalRect(_ rect: CGRect) -> CGRect {
        let x = min(max(0, rect.minX), max(0, bounds.width - 80))
        let y = min(max(0, rect.minY), max(0, bounds.height - 60))
        let w = min(max(80, rect.width), bounds.width - x)
        let h = min(max(60, rect.height), bounds.height - y)
        return CGRect(x: x.rounded(), y: y.rounded(), width: w.rounded(), height: h.rounded())
    }

    private func handlePoint(_ handle: Handle, in rect: CGRect) -> CGPoint {
        switch handle {
        case .topLeft: CGPoint(x: rect.minX, y: rect.maxY)
        case .top: CGPoint(x: rect.midX, y: rect.maxY)
        case .topRight: CGPoint(x: rect.maxX, y: rect.maxY)
        case .right: CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: CGPoint(x: rect.maxX, y: rect.minY)
        case .bottom: CGPoint(x: rect.midX, y: rect.minY)
        case .bottomLeft: CGPoint(x: rect.minX, y: rect.minY)
        case .left: CGPoint(x: rect.minX, y: rect.midY)
        }
    }
}

// MARK: - Shadow-Free Pre-Recording Floating Bar

private struct RecordingSetupToolbarView: View {
    @ObservedObject var state: RecordingSetupState
    @ObservedObject var settingsStore: SettingsStore
    let onPresetChanged: (RecordingAspectPreset) -> Void
    let onCancel: () -> Void
    let onStart: () -> Void

    private var palette: ThemePalette { settingsStore.settings.resolvedPalette }
    private var lang: AppLanguage { settingsStore.settings.language }

    var body: some View {
        VStack(spacing: 6) {
            // Row 1: Aspect mode presets + live pixel size (tight fit, zero excess whitespace)
            HStack(spacing: 4) {
                ForEach(RecordingAspectPreset.allCases) { preset in
                    let active = state.aspectPreset == preset
                    Button {
                        onPresetChanged(preset)
                    } label: {
                        Text(preset.localizedTitle(for: lang))
                            .font(.system(size: 11.2, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? palette.accentForegroundColor : palette.textPrimaryColor)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(active ? palette.accentPrimaryColor : palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 10)

                Text(state.pixelDimensionsText + " px")
                    .font(.system(size: 10.8, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textSecondaryColor)
                    .padding(.horizontal, 7)
                    .frame(height: 24)
                    .background(palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .fixedSize(horizontal: true, vertical: false)
            }

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            // Row 2: Audio & interaction toggles + FPS + Cancel / Record
            HStack(spacing: 6) {
                iconToggle(
                    isOn: $state.captureSystemAudio,
                    onIcon: "speaker.wave.2.fill",
                    offIcon: "speaker.slash",
                    tooltip: L10n.text(
                        state.captureSystemAudio ? "系统声音内录：已开启（免虚拟声卡）" : "系统声音内录：已关闭",
                        state.captureSystemAudio ? "System Audio: On (Native)" : "System Audio: Off",
                        language: lang
                    )
                )

                iconToggle(
                    isOn: $state.captureMicrophone,
                    onIcon: "mic.fill",
                    offIcon: "mic.slash",
                    tooltip: L10n.text(
                        state.captureMicrophone ? "麦克风人声：已开启" : "麦克风人声：已关闭（开启时按需授权）",
                        state.captureMicrophone ? "Microphone: On" : "Microphone: Off",
                        language: lang
                    )
                )

                Rectangle()
                    .fill(palette.subtleBorderColor)
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 1)

                iconToggle(
                    isOn: $state.showClickRipple,
                    onIcon: "cursorarrow.click.2",
                    offIcon: "cursorarrow.click",
                    tooltip: L10n.text(
                        state.showClickRipple ? "鼠标点击波纹：已开启" : "鼠标点击波纹：已关闭",
                        state.showClickRipple ? "Mouse Click Ripple: On" : "Mouse Click Ripple: Off",
                        language: lang
                    )
                )

                iconToggle(
                    isOn: $state.showKeystrokeHUD,
                    onIcon: "keyboard.fill",
                    offIcon: "keyboard",
                    tooltip: L10n.text(
                        state.showKeystrokeHUD ? "快捷键气泡回显：已开启" : "快捷键气泡回显：已关闭",
                        state.showKeystrokeHUD ? "Keystroke Bubble: On" : "Keystroke Bubble: Off",
                        language: lang
                    )
                )

                iconToggle(
                    isOn: $state.countdownEnabled,
                    onIcon: "timer",
                    offIcon: "timer",
                    tooltip: L10n.text(
                        state.countdownEnabled ? "3 秒倒计时：已开启" : "3 秒倒计时：已关闭（立即开录）",
                        state.countdownEnabled ? "3s Countdown: On" : "3s Countdown: Off",
                        language: lang
                    )
                )

                Button {
                    state.framesPerSecond = state.framesPerSecond == 60 ? 30 : 60
                } label: {
                    Text("\(state.framesPerSecond) fps")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.textPrimaryColor)
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(palette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .darkTooltip(L10n.text("点击切换录制帧率（60 / 30 fps）", "Toggle capture FPS (60 / 30)", language: lang), edge: .top)

                Spacer(minLength: 10)

                Button(action: onCancel) {
                    Text(L10n.text("取消", "Cancel", language: lang))
                        .font(.system(size: 11.8, weight: .medium))
                        .foregroundStyle(palette.textSecondaryColor)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(palette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .darkTooltip(L10n.text("取消录制 (Esc)", "Cancel (Esc)", language: lang), edge: .top)

                Button(action: onStart) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(palette.accentForegroundColor)
                            .frame(width: 7, height: 7)
                        Text(L10n.text("开始录制", "Start Recording", language: lang))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accentForegroundColor)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(palette.accentPrimaryColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .darkTooltip(L10n.text("开始录制选定区域 (回车)", "Start recording (Return)", language: lang), edge: .top, alignment: .trailing)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .fixedSize(horizontal: true, vertical: true)
        .background(
            Group {
                if palette.isGlass {
                    ZStack {
                        VisualEffectBackdropView(
                            material: palette.isDarkSurface ? .hudWindow : .popover,
                            blendingMode: .behindWindow,
                            appearance: NSAppearance(named: palette.isDarkSurface ? .darkAqua : .aqua)
                        )
                        palette.chromeTintColor
                    }
                } else {
                    Color(hex: palette.bgWindowHex)
                }
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(
                    palette.isGlass ? palette.outerBorderColor : Color.black.opacity(0.14),
                    lineWidth: palette.hasLuminousRim ? 1.25 : 1
                )
        )
        .preferredColorScheme(settingsStore.settings.theme.swiftUIColorScheme)
        .environment(\.locale, lang.locale)
    }

    private func iconToggle(
        isOn: Binding<Bool>,
        onIcon: String,
        offIcon: String,
        tooltip: String
    ) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Image(systemName: isOn.wrappedValue ? onIcon : offIcon)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(
                    isOn.wrappedValue
                        ? palette.accentInkColor
                        : palette.textSecondaryColor
                )
                .frame(width: 28, height: 26)
                .background(isOn.wrappedValue ? palette.accentSoftColor : palette.controlFillColor)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .darkTooltip(tooltip, edge: .top)
    }
}
