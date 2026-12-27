import AppKit
import RecorderEngine
import ScreenMindCore
import SwiftUI

// MARK: - Live Recording HUD Observable State

@MainActor
final class RecordingActiveHUDState: ObservableObject {
    @Published var elapsedSeconds: Double = 0
    @Published var estimatedBytes: Int64 = 0
    @Published var audioLevel: Float = 0
    @Published var isPaused: Bool = false
    @Published var isBrushActive: Bool = false
    @Published var hasBrushStrokes: Bool = false
    @Published var countdownNumber: Int = 3

    var formattedElapsed: String {
        let total = max(0, Int(elapsedSeconds.rounded(.down)))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    var formattedSize: String {
        RecordingSizeEstimator.formatByteCount(estimatedBytes)
    }
}

/// Manages Stage 2 (`FR-02`):
/// 1. Optional 3-2-1 countdown overlay;
/// 2. Excluded theme-matched recording border + `● REC 00:xx` badge (never captured into video);
/// 3. Excluded shadow-free floating control HUD (timer, size, audio meter, pause, brush, discard, stop);
/// 4. Captured live freehand annotation brush overlay;
/// 5. Captured optional mouse click-ripple & keystroke bubble overlay.
@MainActor
final class RecordingActiveHUDController {
    let hudState = RecordingActiveHUDState()

    private var borderPanel: NSPanel?
    private var hudPanel: NSPanel?
    private var annotationPanel: NSPanel?
    private var annotationCanvas: LiveRecordingBrushCanvas?
    private var effectsPanel: NSPanel?
    private var effectsCanvas: LiveRecordingEffectsCanvas?
    private var countdownPanel: NSPanel?

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalKeyMonitor: Any?

    var onTogglePause: (() -> Void)?
    var onDiscardAndRestart: (() -> Void)?
    var onStopAndEdit: (() -> Void)?

    /// Window numbers that MUST be excluded from `SCContentFilter` so they never pollute the recorded video.
    var excludedWindowNumbers: [Int] {
        var nums: [Int] = []
        if let n = borderPanel?.windowNumber, n > 0 { nums.append(n) }
        if let n = hudPanel?.windowNumber, n > 0 { nums.append(n) }
        if let n = countdownPanel?.windowNumber, n > 0 { nums.append(n) }
        return nums
    }

    // MARK: - Countdown (3-2-1)

    /// Displays an interactive 3-2-1 countdown over `captureRect`. Returns `true` to proceed or `false` if cancelled via `Esc`.
    func runCountdown(
        seconds: Int,
        over captureRect: CGRect,
        palette: ThemePalette,
        language: AppLanguage = .zhHans
    ) async -> Bool {
        guard seconds > 0 else { return true }
        hudState.countdownNumber = seconds

        let view = CountdownBadgeView(state: hudState, palette: palette, lang: language)
        let hosting = NSHostingController(rootView: view)
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor

        let size: CGFloat = 116
        let panel = NSPanel(
            contentRect: NSRect(
                x: (captureRect.midX - size / 2.0).rounded(),
                y: (captureRect.midY - size / 2.0).rounded(),
                width: size,
                height: size
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 5)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.contentViewController = hosting
        panel.orderFrontRegardless()
        self.countdownPanel = panel

        final class CancelFlag: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            var isCancelled: Bool {
                get { lock.lock(); defer { lock.unlock() }; return value }
                set { lock.lock(); value = newValue; lock.unlock() }
            }
        }
        let flag = CancelFlag()

        let localEscMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let textView = NSApp.keyWindow?.firstResponder as? NSTextView, textView.hasMarkedText() {
                return event
            }
            if event.keyCode == 53 {
                flag.isCancelled = true
                return nil
            }
            return event
        }
        let globalEscMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                flag.isCancelled = true
            }
        }
        defer {
            if let localEscMonitor { NSEvent.removeMonitor(localEscMonitor) }
            if let globalEscMonitor { NSEvent.removeMonitor(globalEscMonitor) }
            panel.orderOut(nil)
            self.countdownPanel = nil
        }

        for tick in stride(from: seconds, through: 1, by: -1) {
            if flag.isCancelled || Task.isCancelled { return false }
            hudState.countdownNumber = tick
            for _ in 0 ..< 10 {
                if flag.isCancelled || Task.isCancelled { return false }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        return !flag.isCancelled && !Task.isCancelled
    }

    // MARK: - Present Active Recording Overlays

    /// Creates and displays the excluded red border, excluded HUD, captured brush canvas, and captured effects layer.
    /// Call this BEFORE `recorderService.startRecording` so `excludedWindowNumbers` is populated immediately!
    func prepareAndPresent(
        captureAppKitRect: CGRect,
        options: RecordingOptions,
        settingsStore: SettingsStore
    ) {
        dismissAll()
        hudState.elapsedSeconds = 0
        hudState.estimatedBytes = 0
        hudState.audioLevel = 0
        hudState.isPaused = false
        hudState.isBrushActive = false
        hudState.hasBrushStrokes = false

        let screen = NSScreen.screens.first(where: { $0.frame.intersects(captureAppKitRect) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let screenFrame = screen?.frame ?? captureAppKitRect

        let palette = settingsStore.settings.resolvedPalette

        // 1. Excluded Theme-Matched Recording Border Panel + `● REC 00:xx` badge
        let borderFrame = captureAppKitRect
            .insetBy(dx: -3, dy: -3)
            .union(CGRect(x: captureAppKitRect.minX, y: captureAppKitRect.maxY, width: 124, height: 28))
            .intersection(screenFrame)

        let borderView = RecordingBorderOverlayView(
            state: hudState,
            settingsStore: settingsStore,
            captureRectInPanel: CGRect(
                x: captureAppKitRect.minX - borderFrame.minX,
                y: borderFrame.maxY - captureAppKitRect.maxY,
                width: captureAppKitRect.width,
                height: captureAppKitRect.height
            ),
            panelSize: borderFrame.size
        )
        let borderHosting = NSHostingController(rootView: borderView)
        borderHosting.view.wantsLayer = true
        borderHosting.view.layer?.backgroundColor = NSColor.clear.cgColor

        let bPanel = NSPanel(
            contentRect: borderFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        bPanel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 4)
        bPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        bPanel.isOpaque = false
        bPanel.backgroundColor = .clear
        bPanel.hasShadow = false
        bPanel.ignoresMouseEvents = true
        bPanel.hidesOnDeactivate = false
        bPanel.contentViewController = borderHosting
        bPanel.orderFrontRegardless()
        self.borderPanel = bPanel

        // 2. Captured Temporary Brush Annotation Panel (NOT excluded -> strokes appear in video!)
        let aCanvas = LiveRecordingBrushCanvas(
            frame: NSRect(origin: .zero, size: captureAppKitRect.size),
            palette: palette
        )
        aCanvas.onStrokesChanged = { [weak self] hasStrokes in
            self?.hudState.hasBrushStrokes = hasStrokes
        }
        let aPanel = NSPanel(
            contentRect: captureAppKitRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        aPanel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 3)
        aPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        aPanel.isOpaque = false
        aPanel.backgroundColor = .clear
        aPanel.hasShadow = false
        aPanel.ignoresMouseEvents = true
        aPanel.hidesOnDeactivate = false
        aPanel.contentView = aCanvas
        aPanel.orderFrontRegardless()
        self.annotationPanel = aPanel
        self.annotationCanvas = aCanvas

        // 3. Captured Click-Ripple & Keystroke Bubble Panel (NOT excluded -> effects appear in video!)
        if options.showClickRipple || options.showKeystrokeHUD {
            let eCanvas = LiveRecordingEffectsCanvas(
                frame: NSRect(origin: .zero, size: captureAppKitRect.size),
                palette: palette
            )
            let ePanel = NSPanel(
                contentRect: captureAppKitRect,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            ePanel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 3)
            ePanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            ePanel.isOpaque = false
            ePanel.backgroundColor = .clear
            ePanel.hasShadow = false
            ePanel.ignoresMouseEvents = true
            ePanel.hidesOnDeactivate = false
            ePanel.contentView = eCanvas
            ePanel.orderFrontRegardless()
            self.effectsPanel = ePanel
            self.effectsCanvas = eCanvas
            installEffectMonitors(
                captureRect: captureAppKitRect,
                clickRipple: options.showClickRipple,
                keystrokeHUD: options.showKeystrokeHUD
            )
        }

        // 4. Excluded Shadow-Free Floating Control HUD
        let hudView = RecordingActiveHUDView(
            state: hudState,
            settingsStore: settingsStore,
            onTogglePause: { [weak self] in self?.onTogglePause?() },
            onToggleBrush: { [weak self] in self?.toggleBrushMode() },
            onClearBrush: { [weak self] in self?.clearBrushStrokes() },
            onDiscard: { [weak self] in self?.onDiscardAndRestart?() },
            onStop: { [weak self] in self?.onStopAndEdit?() }
        )
        let hudHosting = NSHostingController(rootView: hudView)
        hudHosting.view.wantsLayer = true
        hudHosting.view.layer?.backgroundColor = NSColor.clear.cgColor

        let hPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 42),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hPanel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 6)
        hPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        hPanel.isOpaque = false
        hPanel.backgroundColor = .clear
        hPanel.hasShadow = false
        hPanel.isMovableByWindowBackground = true
        hPanel.hidesOnDeactivate = false
        hPanel.contentViewController = hudHosting

        hudHosting.view.layoutSubtreeIfNeeded()
        let fitting = hudHosting.view.fittingSize
        let hudW: CGFloat = fitting.width > 100 ? fitting.width.rounded(.up) : 440
        let hudH: CGFloat = fitting.height >= 36 ? fitting.height.rounded(.up) : 42
        let hudX = min(
            max(captureAppKitRect.midX - hudW / 2.0, screenFrame.minX + 14),
            screenFrame.maxX - hudW - 14
        )
        let preferredBelow = captureAppKitRect.minY - hudH - 12
        let preferredAbove = captureAppKitRect.maxY + 12
        let hudY: CGFloat
        if preferredBelow >= screenFrame.minY + 14 {
            hudY = preferredBelow
        } else if preferredAbove + hudH <= screenFrame.maxY - 14 {
            hudY = preferredAbove
        } else {
            hudY = screenFrame.minY + 24
        }
        hPanel.setFrame(
            NSRect(x: hudX.rounded(), y: hudY.rounded(), width: hudW, height: hudH),
            display: true
        )
        hPanel.orderFrontRegardless()
        self.hudPanel = hPanel
    }

    func updateTelemetry(_ telemetry: RecordingTelemetry) {
        hudState.elapsedSeconds = telemetry.elapsedSeconds
        hudState.estimatedBytes = telemetry.estimatedFileBytes
        hudState.audioLevel = telemetry.audioLevel
        hudState.isPaused = telemetry.isPaused
    }

    func toggleBrushMode() {
        hudState.isBrushActive.toggle()
        annotationPanel?.ignoresMouseEvents = !hudState.isBrushActive
        if hudState.isBrushActive {
            annotationPanel?.makeKeyAndOrderFront(nil)
        }
    }

    func clearBrushStrokes() {
        annotationCanvas?.clearAll()
        hudState.hasBrushStrokes = false
    }

    func dismissAll() {
        FloatingDarkTooltipPresenter.shared.hideImmediately()
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m); globalMouseMonitor = nil }
        if let m = localMouseMonitor { NSEvent.removeMonitor(m); localMouseMonitor = nil }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m); globalKeyMonitor = nil }
        countdownPanel?.orderOut(nil); countdownPanel = nil
        borderPanel?.orderOut(nil); borderPanel = nil
        hudPanel?.orderOut(nil); hudPanel = nil
        annotationPanel?.orderOut(nil); annotationPanel = nil
        annotationCanvas = nil
        effectsPanel?.orderOut(nil); effectsPanel = nil
        effectsCanvas?.stopAnimations()
        effectsCanvas = nil
        hudState.isBrushActive = false
        hudState.hasBrushStrokes = false
    }

    // MARK: - Effect Monitors

    private func installEffectMonitors(captureRect: CGRect, clickRipple: Bool, keystrokeHUD: Bool) {
        if clickRipple {
            globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.emitRippleIfInside(captureRect: captureRect)
                }
            }
            localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                self?.emitRippleIfInside(captureRect: captureRect)
                return event
            }
        }
        if keystrokeHUD {
            globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let formatted = Self.formatKeystroke(event)
                guard !formatted.isEmpty else { return }
                Task { @MainActor [weak self] in
                    self?.effectsCanvas?.showKeystroke(formatted)
                }
            }
        }
    }

    private func emitRippleIfInside(captureRect: CGRect) {
        let loc = NSEvent.mouseLocation
        guard captureRect.contains(loc) else { return }
        let local = CGPoint(x: loc.x - captureRect.minX, y: loc.y - captureRect.minY)
        effectsCanvas?.addRipple(at: local)
    }

    private static func formatKeystroke(_ event: NSEvent) -> String {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var parts = ""
        if flags.contains(.control) { parts += "⌃" }
        if flags.contains(.option) { parts += "⌥" }
        if flags.contains(.shift) { parts += "⇧" }
        if flags.contains(.command) { parts += "⌘" }

        let keyText: String
        switch event.keyCode {
        case 36, 76: keyText = "⏎"
        case 48: keyText = "⇥"
        case 49: keyText = "Space"
        case 51: keyText = "⌫"
        case 53: keyText = "Esc"
        case 123: keyText = "←"
        case 124: keyText = "→"
        case 125: keyText = "↓"
        case 126: keyText = "↑"
        default:
            let chars = (event.charactersIgnoringModifiers ?? "").uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
            // Only display shortcut combos or special keys to avoid leaking plain typed passwords/prose
            guard !parts.isEmpty, !chars.isEmpty else { return "" }
            keyText = chars
        }
        return parts.isEmpty ? keyText : "\(parts) \(keyText)"
    }
}

// MARK: - Countdown View

private struct CountdownBadgeView: View {
    @ObservedObject var state: RecordingActiveHUDState
    let palette: ThemePalette
    let lang: AppLanguage

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(hex: palette.tooltipBackgroundHex).opacity(0.90))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(
                            palette.isSelectionStrokeDark
                                ? Color(hex: palette.tooltipForegroundHex).opacity(0.22)
                                : palette.accentPrimaryColor.opacity(0.55),
                            lineWidth: 1.25
                        )
                )
            VStack(spacing: 2) {
                Text("\(state.countdownNumber)")
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(hex: palette.tooltipForegroundHex))
                    .monospacedDigit()
                Text(L10n.text("Esc 取消", "Esc to Cancel", language: lang))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color(hex: palette.tooltipForegroundHex).opacity(0.72))
            }
        }
        .frame(width: 112, height: 112)
    }
}

// MARK: - Excluded Theme-Matched Border + REC Badge

private struct RecordingBorderOverlayView: View {
    @ObservedObject var state: RecordingActiveHUDState
    @ObservedObject var settingsStore: SettingsStore
    let captureRectInPanel: CGRect
    let panelSize: CGSize

    private var palette: ThemePalette { settingsStore.settings.resolvedPalette }

    var body: some View {
        let strokeInset: CGFloat = 1.5
        let boxX = max(strokeInset, captureRectInPanel.minX - 1.5)
        let boxY = max(strokeInset, captureRectInPanel.minY - 1.5)
        let boxW = min(panelSize.width - boxX - strokeInset, captureRectInPanel.width + 3)
        let boxH = min(panelSize.height - boxY - strokeInset, captureRectInPanel.height + 3)
        let badgeOutsideY = captureRectInPanel.minY - 26
        let badgeY = badgeOutsideY >= 2 ? badgeOutsideY : (boxY + 6)
        let badgeX = max(6, boxX + 6)

        ZStack(alignment: .topLeading) {
            Color.clear

            // Subtle contrast halo under the theme-matched recording frame
            Rectangle()
                .stroke(
                    palette.selectionHaloColor,
                    style: StrokeStyle(lineWidth: 4.0, dash: state.isPaused ? [6, 4] : [])
                )
                .frame(width: max(4, boxW), height: max(4, boxH))
                .offset(x: boxX, y: boxY)

            // Crisp theme-matched recording border cleanly visible even when recording full screen
            Rectangle()
                .stroke(
                    state.isPaused ? palette.statusWarningColor : palette.selectionStrokeColor,
                    style: StrokeStyle(lineWidth: 2.4, dash: state.isPaused ? [6, 4] : [])
                )
                .frame(width: max(4, boxW), height: max(4, boxH))
                .offset(x: boxX, y: boxY)

            // Top-left `● REC 00:xx` badge
            HStack(spacing: 5) {
                Circle()
                    .fill(state.isPaused ? palette.statusWarningColor : palette.liveBadgeDotColor)
                    .frame(width: 7, height: 7)
                Text(state.isPaused ? "PAUSED" : "REC")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.tooltipForegroundHex))
                Text(state.formattedElapsed)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.tooltipForegroundHex).opacity(0.92))
            }
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Color(hex: palette.tooltipBackgroundHex).opacity(0.90))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(Color(hex: palette.tooltipForegroundHex).opacity(0.16), lineWidth: 0.8)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .offset(x: badgeX, y: badgeY)
        }
        .frame(width: panelSize.width, height: panelSize.height, alignment: .topLeading)
    }
}

// MARK: - Excluded Shadow-Free Floating HUD

private struct RecordingActiveHUDView: View {
    @ObservedObject var state: RecordingActiveHUDState
    @ObservedObject var settingsStore: SettingsStore

    let onTogglePause: () -> Void
    let onToggleBrush: () -> Void
    let onClearBrush: () -> Void
    let onDiscard: () -> Void
    let onStop: () -> Void

    private var palette: ThemePalette { settingsStore.settings.resolvedPalette }
    private var lang: AppLanguage { settingsStore.settings.language }

    var body: some View {
        HStack(spacing: 8) {
            // Live indicator + timer + size
            HStack(spacing: 6) {
                Circle()
                    .fill(state.isPaused ? palette.statusWarningColor : palette.accentPrimaryColor)
                    .frame(width: 8, height: 8)
                Text(state.formattedElapsed)
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.textPrimaryColor)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text(state.formattedSize)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.textSecondaryColor)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 56, alignment: .leading)
            }

            // 5-bar real-time audio level meter
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0 ..< 5, id: \.self) { idx in
                    let threshold = Float(idx + 1) / 5.0
                    let active = !state.isPaused && state.audioLevel >= threshold * 0.65
                    let barHeight: CGFloat = 5.0 + CGFloat(idx) * 2.5
                    let barColor: Color = active
                        ? palette.statusSuccessColor
                        : (palette.isDarkSurface ? Color.white.opacity(0.20) : Color.black.opacity(0.14))
                    RoundedRectangle(cornerRadius: 1)
                        .fill(barColor)
                        .frame(width: 2.5, height: barHeight)
                }
            }
            .frame(height: 16)
            .padding(.horizontal, 2)

            Rectangle()
                .fill(palette.subtleBorderColor)
                .frame(width: 1, height: 18)

            // Pause / Resume
            Button(action: onTogglePause) {
                Image(systemName: state.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(state.isPaused ? palette.statusWarningColor : palette.textPrimaryColor)
                    .frame(width: 28, height: 28)
                    .background(
                        state.isPaused
                            ? palette.statusWarningColor.opacity(palette.isDarkSurface ? 0.22 : 0.16)
                            : palette.controlFillColor
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(
                state.isPaused
                    ? L10n.text("继续录制（零音画漂移）", "Resume Recording", language: lang)
                    : L10n.text("暂停录制", "Pause Recording", language: lang),
                edge: .top
            )

            // Temporary Annotation Brush
            Button(action: onToggleBrush) {
                Image(systemName: state.isBrushActive ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(state.isBrushActive ? palette.accentForegroundColor : palette.textPrimaryColor)
                    .frame(width: 28, height: 28)
                    .background(state.isBrushActive ? palette.accentPrimaryColor : palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(
                state.isBrushActive
                    ? L10n.text("退出画笔圈注（恢复点击桌面）", "Exit Live Brush", language: lang)
                    : L10n.text("录制中临时画笔圈重点（将录入画面）", "Live Highlight Brush", language: lang),
                edge: .top
            )

            // Clear live strokes (kept in a fixed slot so HUD width & position never shift while drawing)
            Button(action: onClearBrush) {
                Image(systemName: "eraser.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(
                        state.hasBrushStrokes
                            ? palette.textPrimaryColor
                            : palette.textSecondaryColor.opacity(0.45)
                    )
                    .frame(width: 28, height: 28)
                    .background(palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!state.hasBrushStrokes)
            .darkTooltip(
                state.hasBrushStrokes
                    ? L10n.text("一键清除临时圈注笔迹", "Clear Live Strokes", language: lang)
                    : L10n.text("暂无可清除的圈注笔迹", "No Live Strokes to Clear", language: lang),
                edge: .top
            )

            // Discard & Restart
            Button(action: onDiscard) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textSecondaryColor)
                    .frame(width: 28, height: 28)
                    .background(palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(L10n.text("丢弃本次录屏并重新选区", "Discard & Restart Setup", language: lang), edge: .top)

            // Stop & Edit/Export
            Button(action: onStop) {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(palette.accentForegroundColor)
                        .frame(width: 8, height: 8)
                    Text(L10n.text("停止并导出", "Stop & Edit", language: lang))
                        .font(.system(size: 11.8, weight: .semibold))
                        .foregroundStyle(palette.accentForegroundColor)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(palette.accentPrimaryColor)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(L10n.text("停止录制并进入剪辑导出工作台 (⇧⌘R)", "Stop & Open Studio (⇧⌘R)", language: lang), edge: .top, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .frame(height: 42)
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
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    palette.isGlass ? palette.outerBorderColor : Color.black.opacity(0.14),
                    lineWidth: palette.hasLuminousRim ? 1.25 : 1
                )
        )
        .preferredColorScheme(settingsStore.settings.theme.swiftUIColorScheme)
        .environment(\.locale, lang.locale)
        .fixedSize()
    }
}

// MARK: - Captured Live Brush Canvas

@MainActor
private final class LiveRecordingBrushCanvas: NSView {
    private let palette: ThemePalette
    private var strokes: [[CGPoint]] = []
    private var currentStroke: [CGPoint] = []
    var onStrokesChanged: ((Bool) -> Void)?

    init(frame: NSRect, palette: ThemePalette) {
        self.palette = palette
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard !strokes.isEmpty || !currentStroke.isEmpty else { return }
        let all = strokes + (currentStroke.isEmpty ? [] : [currentStroke])
        for pts in all where pts.count >= 2 {
            let path = NSBezierPath()
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: pts[0])
            for p in pts.dropFirst() {
                path.line(to: p)
            }
            if palette.isSelectionStrokeDark {
                path.lineWidth = 6.0
                palette.selectionHaloNSColor.withAlphaComponent(0.55).setStroke()
                path.stroke()
            }
            path.lineWidth = 4.0
            palette.selectionStrokeNSColor.withAlphaComponent(0.94).setStroke()
            path.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        currentStroke = [p]
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        currentStroke.append(p)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if currentStroke.count >= 2 {
            strokes.append(currentStroke)
            onStrokesChanged?(true)
        }
        currentStroke = []
        needsDisplay = true
    }

    func clearAll() {
        strokes.removeAll()
        currentStroke.removeAll()
        onStrokesChanged?(false)
        needsDisplay = true
    }
}

// MARK: - Captured Click-Ripple & Keystroke Bubble Canvas

private final class EffectsTimerBox: @unchecked Sendable {
    private let lock = NSLock()
    private var timer: Timer?

    func set(_ newTimer: Timer?) {
        lock.withLock { timer = newTimer }
    }

    func invalidate() {
        let active = lock.withLock { () -> Timer? in
            let current = timer
            timer = nil
            return current
        }
        guard let active else { return }
        if Thread.isMainThread {
            active.invalidate()
        } else {
            DispatchQueue.main.async { active.invalidate() }
        }
    }
}

@MainActor
private final class LiveRecordingEffectsCanvas: NSView {
    private struct Ripple {
        let center: CGPoint
        let createdAt: CFAbsoluteTime
    }

    private let palette: ThemePalette
    private var ripples: [Ripple] = []
    private var activeKeystroke: (text: String, createdAt: CFAbsoluteTime)?
    private let timerBox = EffectsTimerBox()
    private var isTimerActive: Bool = false

    init(frame: NSRect, palette: ThemePalette) {
        self.palette = palette
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        timerBox.invalidate()
    }

    func addRipple(at point: CGPoint) {
        ripples.append(Ripple(center: point, createdAt: CFAbsoluteTimeGetCurrent()))
        ensureTimerRunning()
        needsDisplay = true
    }

    func showKeystroke(_ text: String) {
        activeKeystroke = (text, CFAbsoluteTimeGetCurrent())
        ensureTimerRunning()
        needsDisplay = true
    }

    func stopAnimations() {
        timerBox.invalidate()
        isTimerActive = false
        ripples.removeAll()
        activeKeystroke = nil
    }

    private func ensureTimerRunning() {
        guard !isTimerActive else { return }
        isTimerActive = true
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        timerBox.set(timer)
    }

    private func tick() {
        let now = CFAbsoluteTimeGetCurrent()
        ripples.removeAll { (now - $0.createdAt) > 0.45 }
        if let ks = activeKeystroke, (now - ks.createdAt) > 1.15 {
            activeKeystroke = nil
        }
        if ripples.isEmpty && activeKeystroke == nil {
            timerBox.invalidate()
            isTimerActive = false
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let now = CFAbsoluteTimeGetCurrent()

        for ripple in ripples {
            let progress = CGFloat(min(1.0, max(0.0, (now - ripple.createdAt) / 0.45)))
            let radius = 8 + progress * 26
            let alpha = (1.0 - progress) * 0.78
            let rect = NSRect(
                x: ripple.center.x - radius,
                y: ripple.center.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            let path = NSBezierPath(ovalIn: rect)
            if palette.isSelectionStrokeDark {
                path.lineWidth = 4.0
                NSColor.white.withAlphaComponent(alpha * 0.55).setStroke()
                path.stroke()
            }
            path.lineWidth = 2.5
            palette.selectionStrokeNSColor.withAlphaComponent(alpha).setStroke()
            path.stroke()
        }

        if let ks = activeKeystroke {
            let age = now - ks.createdAt
            let alpha: CGFloat = age > 0.85 ? CGFloat(max(0, 1.0 - (age - 0.85) / 0.30)) : 1.0
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 15, weight: .semibold),
                .foregroundColor: NSColor(hex: palette.tooltipForegroundHex, alpha: alpha)
            ]
            let nsStr = ks.text as NSString
            let textSize = nsStr.size(withAttributes: attrs)
            let w = textSize.width + 24
            let h = textSize.height + 12
            let pillRect = NSRect(
                x: ((bounds.width - w) / 2.0).rounded(),
                y: 26,
                width: w.rounded(),
                height: h.rounded()
            )
            let bg = NSBezierPath(roundedRect: pillRect, xRadius: 8, yRadius: 8)
            NSColor(hex: palette.tooltipBackgroundHex, alpha: 0.86 * alpha).setFill()
            bg.fill()
            nsStr.draw(at: NSPoint(x: pillRect.minX + 12, y: pillRect.minY + 6), withAttributes: attrs)
        }
    }
}
