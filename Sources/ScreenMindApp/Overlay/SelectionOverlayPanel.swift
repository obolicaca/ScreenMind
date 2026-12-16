import AppKit
import ScreenMindCore

/// Full-screen borderless overlay panel rendered at `.screenSaver` level across all Spaces and full-screen apps.
@MainActor
final class SelectionOverlayPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Borderless child panel hosting the Snipaste-style double-layer annotation toolbar.
/// Shadow is strictly disabled (`AnnotationToolbarContract.usesWindowShadow == false`) to avoid
/// murky clipped WindowServer halos beneath the floating toolbar (`Bug 1` & `Bug 2`).
@MainActor
final class FloatingToolbarPanel: NSPanel {
    init(level: NSWindow.Level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 2)) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 92),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = level
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = AnnotationToolbarContract.usesWindowShadow
        hidesOnDeactivate = false
    }

    // Never steal key-window focus from SelectionCanvasView / PinnedImageCanvasView so Space/Esc/⌘Z always work.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
