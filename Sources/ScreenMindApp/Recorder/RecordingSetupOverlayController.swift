import AppKit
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
    @Published var selectionAppKitRect: CGRect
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

        let initialW = (displayFrame.width * 0.64).rounded()
        let initialH = (displayFrame.height * 0.62).rounded()
        self.selectionAppKitRect = CGRect(
            x: (displayFrame.midX - initialW / 2.0).rounded(),
            y: (displayFrame.midY - initialH / 2.0).rounded(),
            width: initialW,
            height: initialH
        )
    }

    var pixelDimensionsText: String {
        let size = currentPixelSize
        return "\(Int(size.width)) × \(Int(size.height))"
    }

    var currentPixelSize: CGSize {
        if aspectPreset == .fullScreen {
            return RecordingRegionGeometry.evenPixelSize(
                for: activeDisplayFrame.size,
                backingScaleFactor: activeBackingScale
            )
        }
        let crop = RecordingRegionGeometry.resolveCrop(
            appKitRect: selectionAppKitRect,
            displayAppKitFrame: activeDisplayFrame,
            backingScaleFactor: activeBackingScale
        )
        return crop.pixelSize
    }

    func applyPreset(_ preset: RecordingAspectPreset) {
        aspectPreset = preset
        if preset == .fullScreen {
            selectionAppKitRect = activeDisplayFrame
            return
        }
        if let ratio = preset.aspectRatio {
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
            // Freeform: if currently full screen, shrink to comfortable centered frame
            if abs(selectionAppKitRect.width - activeDisplayFrame.width) < 4
                && abs(selectionAppKitRect.height - activeDisplayFrame.height) < 4 {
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

        for screen in screens {
            let dID = Self.displayID(for: screen)
            let panel = SelectionOverlayPanel(contentRect: screen.frame)
            panel.setFrame(screen.frame, display: false)
            let canvas = RecordingRegionSetupCanvas(
                frame: NSRect(origin: .zero, size: screen.frame.size),
                displayID: dID,
                displayFrame: screen.frame,
                backingScale: screen.backingScaleFactor,
                accentColor: NSColor(Color(hex: palette.accentPrimaryHex)),
                language: settingsStore.settings.language,
                state: setupState
            )
            canvas.onRectMutated = { [weak self] in
                self?.refreshAllCanvasesAndToolbar()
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

        if let activeEntry = overlayPanels.first(where: { $0.displayID == initialID }) ?? overlayPanels.first {
            activeEntry.panel.makeKeyAndOrderFront(nil)
            activeEntry.panel.makeFirstResponder(activeEntry.canvas)
        }
        NSApp.activate(ignoringOtherApps: true)

        presentToolbarPanel(state: setupState, settingsStore: settingsStore)
        installKeyboardMonitor()
        refreshAllCanvasesAndToolbar()
    }

    func dismiss() {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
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
        guard let state else { return }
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

    private func presentToolbarPanel(state: RecordingSetupState, settingsStore: SettingsStore) {
        let view = RecordingSetupToolbarView(
            state: state,
            settingsStore: settingsStore,
            onPresetChanged: { [weak self] preset in
                state.applyPreset(preset)
                self?.refreshAllCanvasesAndToolbar()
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

        repositionToolbar(for: state)
        panel.orderFrontRegardless()
    }

    private func refreshAllCanvasesAndToolbar() {
        for entry in overlayPanels {
            entry.canvas.needsDisplay = true
        }
        if let state {
            repositionToolbar(for: state)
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
            if let textView = NSApp.keyWindow?.firstResponder as? NSTextView, textView.hasMarkedText() {
                return event
            }
            if event.keyCode == 53 { // Escape
                self.cancel()
                return nil
            }
            if event.keyCode == 36 || event.keyCode == 76 { // Return / Enter
                self.confirmStart()
                return nil
            }
            return event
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
        case creating(origin: CGPoint)
        case moving(offset: CGPoint)
        case resizing(handle: Handle)
    }

    private enum Handle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }

    private let displayID: CGDirectDisplayID
    private let displayFrame: CGRect
    private let backingScale: CGFloat
    private let accentColor: NSColor
    private let language: AppLanguage
    private let state: RecordingSetupState

    private var dragMode: DragMode = .none
    var onRectMutated: (() -> Void)?
    var onConfirmStart: (() -> Void)?
    var onCancel: (() -> Void)?

    init(
        frame: NSRect,
        displayID: CGDirectDisplayID,
        displayFrame: CGRect,
        backingScale: CGFloat,
        accentColor: NSColor,
        language: AppLanguage,
        state: RecordingSetupState
    ) {
        self.displayID = displayID
        self.displayFrame = displayFrame
        self.backingScale = backingScale
        self.accentColor = accentColor
        self.language = language
        self.state = state
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var isActiveDisplay: Bool {
        state.activeDisplayID == displayID
    }

    private var localSelectionRect: CGRect {
        guard isActiveDisplay else { return .zero }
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
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.36).cgColor)
        ctx.fill(bounds)

        guard isActiveDisplay else {
            ctx.restoreGState()
            return
        }

        let rect = localSelectionRect.intersection(bounds)
        guard rect.width >= 4, rect.height >= 4 else {
            ctx.restoreGState()
            return
        }

        // Clear cutout so target area stays crisp & un-dimmed
        ctx.clear(rect)

        // Vivid recording selection border
        let borderRect = rect.insetBy(dx: 1, dy: 1)
        let borderPath = NSBezierPath(rect: borderRect)
        borderPath.lineWidth = 2.0
        NSColor(calibratedRed: 0.94, green: 0.27, blue: 0.27, alpha: 0.95).setStroke()
        borderPath.stroke()

        // Rule-of-thirds subtle inner guides when not full screen
        if state.aspectPreset != .fullScreen && rect.width > 120 && rect.height > 90 {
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

            // 8 resize handles
            for handle in Handle.allCases {
                let center = handlePoint(handle, in: rect)
                let dot = NSRect(x: center.x - 4.5, y: center.y - 4.5, width: 9, height: 9)
                let path = NSBezierPath(roundedRect: dot, xRadius: 2.5, yRadius: 2.5)
                NSColor.white.setFill()
                path.fill()
                NSColor(calibratedRed: 0.94, green: 0.27, blue: 0.27, alpha: 1).setStroke()
                path.lineWidth = 1.5
                path.stroke()
            }
        }

        // Resolution badge at top-left of selection
        let fullPrefix = L10n.text("全屏 · ", "Full Screen · ", language: language)
        let badgeText = state.aspectPreset == .fullScreen
            ? "\(fullPrefix)\(state.pixelDimensionsText) px"
            : "\(state.pixelDimensionsText) px"
        drawResolutionBadge(text: badgeText, selectionRect: rect)

        ctx.restoreGState()
    }

    private func drawResolutionBadge(text: String, selectionRect: CGRect) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let nsStr = text as NSString
        let textSize = nsStr.size(withAttributes: attrs)
        let padH: CGFloat = 9
        let padV: CGFloat = 4
        let badgeW = textSize.width + padH * 2
        let badgeH = textSize.height + padV * 2

        let bx = min(max(selectionRect.minX, 10), bounds.maxX - badgeW - 10)
        var by = selectionRect.maxY + 8
        if by + badgeH > bounds.maxY - 10 {
            by = max(10, selectionRect.maxY - badgeH - 10)
        }

        let badgeRect = NSRect(x: bx.rounded(), y: by.rounded(), width: badgeW.rounded(), height: badgeH.rounded())
        let bgPath = NSBezierPath(roundedRect: badgeRect, xRadius: 6, yRadius: 6)
        NSColor(calibratedWhite: 0.10, alpha: 0.88).setFill()
        bgPath.fill()

        nsStr.draw(at: NSPoint(x: badgeRect.minX + padH, y: badgeRect.minY + padV), withAttributes: attrs)
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)

        // Switching displays by clicking another screen
        if !isActiveDisplay {
            state.activeDisplayID = displayID
            state.activeDisplayFrame = displayFrame
            state.activeBackingScale = backingScale
            if state.aspectPreset == .fullScreen {
                state.selectionAppKitRect = displayFrame
                onRectMutated?()
                return
            }
        }

        let rect = localSelectionRect
        if state.aspectPreset != .fullScreen {
            for handle in Handle.allCases {
                let hp = handlePoint(handle, in: rect)
                if hypot(pt.x - hp.x, pt.y - hp.y) <= 10 {
                    dragMode = .resizing(handle: handle)
                    return
                }
            }
            if rect.contains(pt) {
                dragMode = .moving(offset: CGPoint(x: pt.x - rect.origin.x, y: pt.y - rect.origin.y))
                return
            }
        }

        // Start creating a fresh custom selection
        if state.aspectPreset == .fullScreen {
            state.aspectPreset = .freeform
        }
        dragMode = .creating(origin: pt)
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = clampedPoint(convert(event.locationInWindow, from: nil))

        switch dragMode {
        case .none:
            return

        case let .creating(origin):
            let w = abs(pt.x - origin.x)
            var h = abs(pt.y - origin.y)
            if let ratio = state.aspectPreset.aspectRatio {
                h = max(24, w / ratio)
            }
            let x = pt.x >= origin.x ? origin.x : origin.x - w
            let y = pt.y >= origin.y ? origin.y : origin.y - h
            let local = clampLocalRect(CGRect(x: x, y: y, width: max(32, w), height: max(32, h)))
            applyLocalRect(local)

        case let .moving(offset):
            let current = localSelectionRect
            let nx = min(max(0, pt.x - offset.x), bounds.width - current.width)
            let ny = min(max(0, pt.y - offset.y), bounds.height - current.height)
            applyLocalRect(CGRect(x: nx.rounded(), y: ny.rounded(), width: current.width, height: current.height))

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
            applyLocalRect(clampLocalRect(r))
        }
    }

    override func mouseUp(with event: NSEvent) {
        dragMode = .none
    }

    private func applyLocalRect(_ local: CGRect) {
        state.activeDisplayID = displayID
        state.activeDisplayFrame = displayFrame
        state.activeBackingScale = backingScale
        state.selectionAppKitRect = CGRect(
            x: (displayFrame.origin.x + local.origin.x).rounded(),
            y: (displayFrame.origin.y + local.origin.y).rounded(),
            width: max(80, local.width.rounded()),
            height: max(60, local.height.rounded())
        )
        onRectMutated?()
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
                            .fill(Color.white)
                            .frame(width: 7, height: 7)
                        Text(L10n.text("开始录制", "Start Recording", language: lang))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(palette.dangerButtonFillColor)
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
                        ? palette.accentPrimaryColor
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
