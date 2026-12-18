import AppKit
import ScreenMindCore
import SwiftUI

/// Tracks active `CompactPopover` panels so Escape handlers and window transitions
/// can coordinate dismissal cleanly without breaking IME or parent overlay focus.
@MainActor
final class CompactPopoverRegistry {
    static let shared = CompactPopoverRegistry()

    private var activeDismissHandlers: [(id: UUID, dismiss: () -> Void)] = []

    var isAnyPresented: Bool {
        !activeDismissHandlers.isEmpty
    }

    func register(id: UUID, dismiss: @escaping () -> Void) {
        activeDismissHandlers.removeAll { $0.id == id }
        activeDismissHandlers.append((id: id, dismiss: dismiss))
    }

    func unregister(id: UUID) {
        activeDismissHandlers.removeAll { $0.id == id }
    }

    @discardableResult
    func dismissTopmost() -> Bool {
        guard let last = activeDismissHandlers.last else { return false }
        last.dismiss()
        return true
    }

    func dismissAll() {
        let handlers = activeDismissHandlers.map(\.dismiss)
        activeDismissHandlers.removeAll()
        for dismiss in handlers {
            dismiss()
        }
    }
}

/// Borderless floating panel backing `View.compactPopover(...)`.
/// Supports either non-activating display (for menus & hover HUDs) or key-capable focus (for search/input popovers).
@MainActor
private final class CompactPopoverPanel: NSPanel {
    private let allowsKeyFocus: Bool

    init(allowsKeyFocus: Bool) {
        self.allowsKeyFocus = allowsKeyFocus
        let mask: NSWindow.StyleMask = allowsKeyFocus
            ? [.borderless]
            : [.borderless, .nonactivatingPanel]
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 160, height: 80),
            styleMask: mask,
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }

    override var canBecomeKey: Bool { allowsKeyFocus }
    override var canBecomeMain: Bool { false }
}

/// Reusable 6-theme harmonized backdrop for all `CompactPopover` panels and `ToolbarPopupMenuHelper` menus.
/// Glass themes layer a real `NSVisualEffectView` under a crisp theme-tinted wash so popovers match the active
/// theme palette (instead of stark pure-white or pure-black) while staying completely legible over dense text.
struct ThemedPopoverSurfaceBackdrop: View {
    let palette: ThemePalette
    var darkSurfaceOverride: Bool = false

    var body: some View {
        if darkSurfaceOverride {
            Color(hex: 0x1B1B1D)
        } else if palette.isGlass {
            ZStack {
                VisualEffectBackdropView(
                    material: palette.isDarkSurface ? .hudWindow : .popover,
                    blendingMode: .behindWindow,
                    appearance: NSAppearance(named: palette.isDarkSurface ? .darkAqua : .aqua)
                )
                Color(hex: palette.popoverSurfaceHex, opacity: palette.popoverSurfaceAlpha)
            }
        } else {
            Color(hex: palette.popoverSurfaceHex, opacity: palette.popoverSurfaceAlpha)
        }
    }

    var borderColor: Color {
        if darkSurfaceOverride {
            return Color.white.opacity(0.14)
        }
        return Color(hex: palette.popoverBorderHex, opacity: palette.popoverBorderAlpha)
    }
}

/// Unified `10pt`-radius card shell shared across all 6 themes and optional dark HUD popovers.
private struct CompactPopoverShellView<Content: View>: View {
    let palette: ThemePalette
    let darkSurfaceOverride: Bool
    let onContentSizeChange: (CGSize) -> Void
    let content: Content

    private var backdrop: ThemedPopoverSurfaceBackdrop {
        ThemedPopoverSurfaceBackdrop(palette: palette, darkSurfaceOverride: darkSurfaceOverride)
    }

    var body: some View {
        content
            .themedWindowSlimScrollbars(palette: palette)
            .background(backdrop)
            .clipShape(RoundedRectangle(cornerRadius: CompactPopoverTokens.cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: CompactPopoverTokens.cornerRadius, style: .continuous)
                    .stroke(backdrop.borderColor, lineWidth: 1)
            )
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear {
                            onContentSizeChange(proxy.size)
                        }
                        .onChange(of: proxy.size) { _, newSize in
                            onContentSizeChange(newSize)
                        }
                }
            )
            .preferredColorScheme((darkSurfaceOverride || palette.isDarkSurface) ? .dark : .light)
            .tint(palette.accentPrimaryColor)
    }
}

/// SwiftUI bridge that anchors a crisp `8pt`-radius `CompactPopoverPanel` to the host view's screen rect.
private struct CompactPopoverPresenter<PopoverContent: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    let palette: ThemePalette
    let edge: CompactPopoverEdge
    let allowsKeyboardFocus: Bool
    let darkSurfaceOverride: Bool
    let dismissOnOutsideClick: Bool
    let contentBuilder: () -> PopoverContent

    func makeCoordinator() -> Coordinator {
        Coordinator(isPresented: $isPresented)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        view.wantsLayer = false
        return view
    }

    func updateNSView(_ anchorView: NSView, context: Context) {
        context.coordinator.isPresentedBinding = $isPresented
        context.coordinator.palette = palette
        context.coordinator.edge = edge
        context.coordinator.allowsKeyboardFocus = allowsKeyboardFocus
        context.coordinator.darkSurfaceOverride = darkSurfaceOverride
        context.coordinator.dismissOnOutsideClick = dismissOnOutsideClick

        if isPresented {
            context.coordinator.presentOrUpdate(
                from: anchorView,
                content: contentBuilder()
            )
        } else {
            context.coordinator.dismiss(updateBinding: false)
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.dismiss(updateBinding: false)
    }

    @MainActor
    final class Coordinator: NSObject {
        var isPresentedBinding: Binding<Bool>
        var palette: ThemePalette = AppTheme.appleMonochrome.palette
        var edge: CompactPopoverEdge = .bottom
        var allowsKeyboardFocus: Bool = false
        var darkSurfaceOverride: Bool = false
        var dismissOnOutsideClick: Bool = true

        private let registryID = UUID()
        private var panel: CompactPopoverPanel?
        private var hostingController: NSHostingController<CompactPopoverShellView<PopoverContent>>?
        private weak var anchorView: NSView?
        private weak var parentWindow: NSWindow?
        private var localEventMonitor: Any?
        private var globalEventMonitor: Any?
        private var observers: [NSObjectProtocol] = []
        private var lastMeasuredSize: CGSize = .zero

        init(isPresented: Binding<Bool>) {
            self.isPresentedBinding = isPresented
        }

        func presentOrUpdate(from anchorView: NSView, content: PopoverContent) {
            guard let hostWindow = anchorView.window else { return }
            self.anchorView = anchorView

            let shell = CompactPopoverShellView(
                palette: palette,
                darkSurfaceOverride: darkSurfaceOverride,
                onContentSizeChange: { [weak self] size in
                    self?.handleContentSizeChange(size)
                },
                content: content
            )

            if let existingPanel = panel, let existingHosting = hostingController {
                existingHosting.rootView = shell
                existingHosting.view.layoutSubtreeIfNeeded()
                let fitting = existingHosting.view.fittingSize
                if fitting.width > 2, fitting.height > 2 {
                    reposition(panel: existingPanel, anchorView: anchorView, hostWindow: hostWindow, size: fitting)
                }
                return
            }

            FloatingDarkTooltipPresenter.shared.hideImmediately()

            let createdPanel = CompactPopoverPanel(allowsKeyFocus: allowsKeyboardFocus)
            let hosting = NSHostingController(rootView: shell)
            hosting.view.wantsLayer = true
            hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
            hosting.view.layoutSubtreeIfNeeded()

            let fitting = hosting.view.fittingSize
            let initialSize = CGSize(
                width: max(40, fitting.width),
                height: max(28, fitting.height)
            )
            lastMeasuredSize = initialSize

            createdPanel.contentViewController = hosting
            createdPanel.appearance = NSAppearance(named: (darkSurfaceOverride || palette.isDarkSurface) ? .darkAqua : .aqua)
            createdPanel.level = NSWindow.Level(rawValue: max(hostWindow.level.rawValue + 1, NSWindow.Level.popUpMenu.rawValue))

            reposition(panel: createdPanel, anchorView: anchorView, hostWindow: hostWindow, size: initialSize)

            self.panel = createdPanel
            self.hostingController = hosting
            self.parentWindow = hostWindow

            installDismissMonitors(panel: createdPanel, hostWindow: hostWindow)
            CompactPopoverRegistry.shared.register(id: registryID) { [weak self] in
                self?.dismiss(updateBinding: true)
            }

            if allowsKeyboardFocus {
                createdPanel.makeKeyAndOrderFront(nil)
            } else {
                createdPanel.orderFront(nil)
            }
        }

        private func handleContentSizeChange(_ newSize: CGSize) {
            guard newSize.width > 2, newSize.height > 2 else { return }
            guard abs(newSize.width - lastMeasuredSize.width) > 0.5 || abs(newSize.height - lastMeasuredSize.height) > 0.5 else {
                return
            }
            lastMeasuredSize = newSize
            guard let panel, let anchorView, let hostWindow = anchorView.window else { return }
            reposition(panel: panel, anchorView: anchorView, hostWindow: hostWindow, size: newSize)
        }

        private func reposition(
            panel: CompactPopoverPanel,
            anchorView: NSView,
            hostWindow: NSWindow,
            size: CGSize
        ) {
            let rectInWindow = anchorView.convert(anchorView.bounds, to: nil)
            let anchorScreenRect = hostWindow.convertToScreen(rectInWindow)
            let screen = hostWindow.screen
                ?? NSScreen.screens.first(where: { $0.frame.contains(anchorScreenRect.origin) })
                ?? NSScreen.main
            let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

            let targetFrame = CompactPopoverLayoutMath.frame(
                anchorScreenRect: anchorScreenRect,
                contentSize: size,
                preferredEdge: edge,
                visibleScreenFrame: visibleFrame
            )
            panel.setFrame(targetFrame, display: true)
        }

        private func installDismissMonitors(panel: CompactPopoverPanel, hostWindow: NSWindow) {
            removeDismissMonitors()

            localEventMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown, .keyDown]
            ) { [weak self, weak panel] event in
                guard let self, let panel, panel.isVisible else { return event }

                if event.type == .keyDown {
                    if event.keyCode == 53 { // Escape
                        if let textView = panel.firstResponder as? NSTextView, textView.hasMarkedText() {
                            return event
                        }
                        self.dismiss(updateBinding: true)
                        return nil
                    }
                    return event
                }

                guard self.dismissOnOutsideClick else { return event }
                let screenPoint = NSEvent.mouseLocation
                if panel.frame.contains(screenPoint) {
                    return event
                }
                // Let clicks on the anchor button itself pass through so SwiftUI's toggle closes cleanly without double-toggling.
                if let anchorView = self.anchorView, let win = anchorView.window {
                    let anchorScreen = win.convertToScreen(anchorView.convert(anchorView.bounds, to: nil))
                    if anchorScreen.contains(screenPoint) {
                        return event
                    }
                }
                self.dismiss(updateBinding: true)
                return event
            }

            let dismissAction: @MainActor @Sendable () -> Void = { [weak self] in
                self?.dismiss(updateBinding: true)
            }

            if dismissOnOutsideClick {
                globalEventMonitor = NSEvent.addGlobalMonitorForEvents(
                    matching: [.leftMouseDown, .rightMouseDown]
                ) { _ in
                    Task { @MainActor in
                        dismissAction()
                    }
                }
            }

            let nc = NotificationCenter.default
            let watched: [(Notification.Name, AnyObject?)] = [
                (NSWindow.willCloseNotification, hostWindow),
                (NSWindow.willMoveNotification, hostWindow),
                (NSWindow.didResizeNotification, hostWindow),
                (NSApplication.didResignActiveNotification, nil)
            ]
            for (name, object) in watched {
                observers.append(
                    nc.addObserver(forName: name, object: object, queue: .main) { _ in
                        Task { @MainActor in
                            dismissAction()
                        }
                    }
                )
            }
        }

        private func removeDismissMonitors() {
            if let local = localEventMonitor {
                NSEvent.removeMonitor(local)
                localEventMonitor = nil
            }
            if let global = globalEventMonitor {
                NSEvent.removeMonitor(global)
                globalEventMonitor = nil
            }
            for obs in observers {
                NotificationCenter.default.removeObserver(obs)
            }
            observers.removeAll()
        }

        func dismiss(updateBinding: Bool) {
            removeDismissMonitors()
            CompactPopoverRegistry.shared.unregister(id: registryID)

            let wasKey = panel?.isKeyWindow ?? false
            panel?.orderOut(nil)
            panel = nil
            hostingController = nil
            lastMeasuredSize = .zero

            if wasKey, let parentWindow, parentWindow.isVisible {
                parentWindow.makeKey()
            }

            if updateBinding, isPresentedBinding.wrappedValue {
                DispatchQueue.main.async { [isPresentedBinding] in
                    if isPresentedBinding.wrappedValue {
                        isPresentedBinding.wrappedValue = false
                    }
                }
            }
        }
    }
}

extension View {
    /// Presents a crisp, `8pt`-corner-radius floating popover panel anchored to this view,
    /// replacing macOS's oversized 14–16pt system `NSPopover` across ScreenMind.
    func compactPopover<Content: View>(
        isPresented: Binding<Bool>,
        palette: ThemePalette,
        edge: CompactPopoverEdge = .bottom,
        allowsKeyboardFocus: Bool = false,
        darkSurfaceOverride: Bool = false,
        dismissOnOutsideClick: Bool = true,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        background(
            CompactPopoverPresenter(
                isPresented: isPresented,
                palette: palette,
                edge: edge,
                allowsKeyboardFocus: allowsKeyboardFocus,
                darkSurfaceOverride: darkSurfaceOverride,
                dismissOnOutsideClick: dismissOnOutsideClick,
                contentBuilder: content
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
        )
    }
}
