import AppKit
import ScreenMindCore
import SwiftUI

/// Global zero-clipping charcoal-black floating tooltip presenter rendered in a top-level
/// non-activating, click-through `NSPanel`. Works reliably across standard windows, floating panels,
/// clipped horizontal `ScrollView` toolbars, and `.screenSaver`-level capture/pin toolbars (`Bug 3`).
@MainActor
final class FloatingDarkTooltipPresenter {
    static let shared = FloatingDarkTooltipPresenter()

    /// Synced from `AppCoordinator` on theme changes so dark tooltip backgrounds/foregrounds match the active theme token.
    var activePalette: ThemePalette = AppTheme.appleMonochrome.palette

    private var panel: NSPanel?
    private var hostingController: NSHostingController<DarkTooltipPillView>?
    private var activeToken: UUID?
    private weak var activeAnchorView: NSView?
    private var activeEdge: FloatingTooltipEdge = .bottom
    private var activeAlignment: FloatingTooltipAlignment = .center
    private var showTask: DispatchWorkItem?
    private var dismissMonitor: Any?
    private var resignActiveObserver: NSObjectProtocol?
    private var observedHostWindow: NSWindow?
    private var hostWindowObservers: [NSObjectProtocol] = []

    private init() {
        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.hideImmediately()
            }
        }
    }

    func scheduleShow(
        text: String,
        anchorView: NSView,
        preferredEdge: FloatingTooltipEdge,
        alignment: FloatingTooltipAlignment = .center,
        token: UUID
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let hostWindow = anchorView.window,
              hostWindow.isVisible,
              NSApp.isActive || hostWindow.level.rawValue >= NSWindow.Level.screenSaver.rawValue else {
            return
        }

        showTask?.cancel()
        let wasVisible = panel?.isVisible == true
        activeToken = token
        activeAnchorView = anchorView
        activeEdge = preferredEdge
        activeAlignment = alignment
        // Install click/scroll dismiss monitor immediately so clicks or scrolls during the 120ms delay cancel cleanly
        installDismissMonitorIfNeeded()

        let delay: TimeInterval = wasVisible ? 0.035 : 0.12
        let work = DispatchWorkItem { [weak self, weak anchorView] in
            guard let self, let anchorView, self.activeToken == token else { return }
            self.present(
                text: trimmed,
                anchorView: anchorView,
                preferredEdge: preferredEdge,
                alignment: alignment
            )
        }
        showTask = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func updateTextIfActive(_ text: String, token: UUID) {
        guard activeToken == token,
              panel?.isVisible == true,
              let anchorView = activeAnchorView else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            hideImmediately()
            return
        }
        present(text: trimmed, anchorView: anchorView, preferredEdge: activeEdge, alignment: activeAlignment)
    }

    func hide(token: UUID) {
        guard activeToken == token else { return }
        hideImmediately()
    }

    func hideImmediately() {
        showTask?.cancel()
        showTask = nil
        activeToken = nil
        activeAnchorView = nil
        panel?.orderOut(nil)
        removeDismissMonitor()
        removeHostWindowObservers()
    }

    private func present(
        text: String,
        anchorView: NSView,
        preferredEdge: FloatingTooltipEdge,
        alignment: FloatingTooltipAlignment
    ) {
        guard let hostWindow = anchorView.window,
              hostWindow.isVisible,
              NSApp.isActive || hostWindow.level.rawValue >= NSWindow.Level.screenSaver.rawValue else {
            hideImmediately()
            return
        }

        let rectInWindow = anchorView.convert(anchorView.bounds, to: nil)
        let anchorScreenRect = hostWindow.convertToScreen(rectInWindow)
        guard anchorScreenRect.width > 0,
              anchorScreenRect.height > 0,
              FloatingTooltipLayoutMath.isPointerInsideAnchor(
                  pointerPoint: NSEvent.mouseLocation,
                  anchorScreenRect: anchorScreenRect
              ) else {
            hideImmediately()
            return
        }

        let palette = activePalette
        let pillView = DarkTooltipPillView(text: text, palette: palette)
        let targetPanel: NSPanel
        let hosting: NSHostingController<DarkTooltipPillView>

        if let existingPanel = panel, let existingHosting = hostingController {
            existingHosting.rootView = pillView
            targetPanel = existingPanel
            hosting = existingHosting
        } else {
            let createdHosting = NSHostingController(rootView: pillView)
            createdHosting.view.wantsLayer = true
            createdHosting.view.layer?.backgroundColor = NSColor.clear.cgColor

            let createdPanel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 120, height: 28),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            createdPanel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 10)
            createdPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            createdPanel.isOpaque = false
            createdPanel.backgroundColor = .clear
            createdPanel.hasShadow = false
            createdPanel.ignoresMouseEvents = true
            createdPanel.hidesOnDeactivate = false
            createdPanel.contentViewController = createdHosting

            self.panel = createdPanel
            self.hostingController = createdHosting
            targetPanel = createdPanel
            hosting = createdHosting
        }

        hosting.view.layoutSubtreeIfNeeded()
        let size = hosting.view.fittingSize
        guard size.width > 4, size.height > 4 else { return }

        let visibleScreen = hostWindow.screen?.visibleFrame
            ?? NSScreen.screens.first(where: { $0.frame.contains(anchorScreenRect.origin) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let placement = FloatingTooltipLayoutMath.placement(
            anchorScreenRect: anchorScreenRect,
            tooltipSize: size,
            preferredEdge: preferredEdge,
            alignment: alignment,
            visibleScreenFrame: visibleScreen
        )
        targetPanel.setFrame(placement.frame, display: true)
        targetPanel.orderFrontRegardless()
        installDismissMonitorIfNeeded()
        observeHostWindowChanges(hostWindow)
    }

    private func observeHostWindowChanges(_ hostWindow: NSWindow) {
        if observedHostWindow === hostWindow && !hostWindowObservers.isEmpty {
            return
        }
        removeHostWindowObservers()
        observedHostWindow = hostWindow
        let names: [Notification.Name] = [
            NSWindow.willStartLiveResizeNotification,
            NSWindow.didResizeNotification,
            NSWindow.didMoveNotification,
            NSWindow.willCloseNotification
        ]
        hostWindowObservers = names.map { name in
            NotificationCenter.default.addObserver(
                forName: name,
                object: hostWindow,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.hideImmediately()
                }
            }
        }
    }

    private func removeHostWindowObservers() {
        for observer in hostWindowObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        hostWindowObservers.removeAll()
        observedHostWindow = nil
    }

    private func installDismissMonitorIfNeeded() {
        guard dismissMonitor == nil else { return }
        dismissMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown]
        ) { [weak self] event in
            self?.hideImmediately()
            return event
        }
    }

    private func removeDismissMonitor() {
        if let monitor = dismissMonitor {
            NSEvent.removeMonitor(monitor)
            dismissMonitor = nil
        }
    }
}

private struct DarkTooltipPillView: View {
    let text: String
    let palette: ThemePalette

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(Color(hex: palette.tooltipForegroundHex).opacity(0.96))
            .lineLimit(2)
            .truncationMode(.middle)
            .frame(maxWidth: 360, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Color(hex: palette.tooltipBackgroundHex).opacity(0.94))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color(hex: palette.tooltipForegroundHex).opacity(0.14), lineWidth: 0.5)
            )
    }
}

private struct DarkTooltipTrackingRepresentable: NSViewRepresentable {
    let text: String
    let edge: FloatingTooltipEdge
    let alignment: FloatingTooltipAlignment

    func makeNSView(context: Context) -> DarkTooltipTrackingNSView {
        let view = DarkTooltipTrackingNSView()
        view.tooltipText = text
        view.preferredEdge = edge
        view.preferredAlignment = alignment
        return view
    }

    func updateNSView(_ nsView: DarkTooltipTrackingNSView, context: Context) {
        nsView.tooltipText = text
        nsView.preferredEdge = edge
        nsView.preferredAlignment = alignment
        nsView.refreshActiveTooltipIfNeeded()
    }

    static func dismantleNSView(_ nsView: DarkTooltipTrackingNSView, coordinator: ()) {
        nsView.hideIfOwned()
    }
}

@MainActor
private final class DarkTooltipTrackingNSView: NSView {
    private let token = UUID()
    private var trackingArea: NSTrackingArea?
    var tooltipText: String = ""
    var preferredEdge: FloatingTooltipEdge = .bottom
    var preferredAlignment: FloatingTooltipAlignment = .center

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        FloatingDarkTooltipPresenter.shared.scheduleShow(
            text: tooltipText,
            anchorView: self,
            preferredEdge: preferredEdge,
            alignment: preferredAlignment,
            token: token
        )
    }

    override func mouseExited(with event: NSEvent) {
        FloatingDarkTooltipPresenter.shared.hide(token: token)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            FloatingDarkTooltipPresenter.shared.hide(token: token)
        }
    }

    func refreshActiveTooltipIfNeeded() {
        FloatingDarkTooltipPresenter.shared.updateTextIfActive(tooltipText, token: token)
    }

    func hideIfOwned() {
        FloatingDarkTooltipPresenter.shared.hide(token: token)
    }
}

extension View {
    /// Attaches a crisp charcoal-black floating tooltip pill that never clips inside `ScrollView`s or `NSPanel`s.
    func darkTooltip(
        _ text: String,
        edge: FloatingTooltipEdge = .bottom,
        alignment: FloatingTooltipAlignment = .center
    ) -> some View {
        overlay(DarkTooltipTrackingRepresentable(text: text, edge: edge, alignment: alignment))
            .accessibilityLabel(text)
    }
}
