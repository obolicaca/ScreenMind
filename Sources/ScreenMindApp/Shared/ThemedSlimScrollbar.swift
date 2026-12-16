import AppKit
import ScreenMindCore
import SwiftUI

/// Theme-adaptive visual tokens for `SlimThemedScroller` across all 5 built-in themes
/// and both dark/light reading surface polarities.
struct SlimScrollbarStyle: Equatable {
    let restColor: NSColor
    let hoverColor: NSColor
    let hoverTrackColor: NSColor
    let rimColor: NSColor?
    let appearanceName: NSAppearance.Name

    static func resolve(
        palette: ThemePalette,
        useReadingSurfacePolarity: Bool = false
    ) -> SlimScrollbarStyle {
        let isDarkSurface = useReadingSurfacePolarity ? palette.isReadSurfaceDark : palette.isDarkSurface

        if isDarkSurface {
            if palette.hasLuminousRim {
                // Liquid Crystal Glass: frosted luminous white capsule + sky frost hover + delicate rim
                return SlimScrollbarStyle(
                    restColor: NSColor(hex: 0xFFFFFF, alpha: 0.28),
                    hoverColor: NSColor(hex: 0x7DD3FC, alpha: 0.72),
                    hoverTrackColor: NSColor(hex: 0xFFFFFF, alpha: 0.08),
                    rimColor: NSColor(hex: 0xFFFFFF, alpha: 0.22),
                    appearanceName: .darkAqua
                )
            } else {
                // Obsidian Smoked Glass: cool mist slate capsule + aurora sky hover
                return SlimScrollbarStyle(
                    restColor: NSColor(hex: 0xF1F5F9, alpha: 0.22),
                    hoverColor: NSColor(hex: 0x38BDF8, alpha: 0.66),
                    hoverTrackColor: NSColor(hex: 0xFFFFFF, alpha: 0.07),
                    rimColor: NSColor(hex: 0xFFFFFF, alpha: 0.14),
                    appearanceName: .darkAqua
                )
            }
        }

        // Light themes & optional light reading sheets
        if palette.accentPrimaryHex == 0xEA580C {
            // Citrus Frost: warm stone capsule + caramel citrus hover
            return SlimScrollbarStyle(
                restColor: NSColor(hex: 0x574B42, alpha: 0.22),
                hoverColor: NSColor(hex: 0xEA580C, alpha: 0.56),
                hoverTrackColor: NSColor(hex: 0xEA580C, alpha: 0.06),
                rimColor: nil,
                appearanceName: .aqua
            )
        } else if palette.accentPrimaryHex == 0x0A84FF {
            // Mist Frosted Light: cool ink capsule + glacier blue hover
            return SlimScrollbarStyle(
                restColor: NSColor(hex: 0x141A1F, alpha: 0.20),
                hoverColor: NSColor(hex: 0x0A84FF, alpha: 0.54),
                hoverTrackColor: NSColor(hex: 0x0A84FF, alpha: 0.06),
                rimColor: nil,
                appearanceName: .aqua
            )
        } else {
            // Apple Monochrome & neutral light reading sheet
            return SlimScrollbarStyle(
                restColor: NSColor(hex: 0x1D1D1F, alpha: 0.20),
                hoverColor: NSColor(hex: 0x1D1D1F, alpha: 0.48),
                hoverTrackColor: NSColor(hex: 0x1D1D1F, alpha: 0.05),
                rimColor: nil,
                appearanceName: .aqua
            )
        }
    }
}

/// Ultra-slim (`3.5pt` rest / `5.0pt` hover) native AppKit `NSScroller` with a completely
/// transparent track and theme-matched capsule thumb that adapts seamlessly across all 5 themes
/// in both macOS `.overlay` (trackpad) and `.legacy` (mouse / "Always show scroll bars") modes.
@MainActor
final class SlimThemedScroller: NSScroller {
    var style: SlimScrollbarStyle = SlimScrollbarStyle.resolve(
        palette: AppTheme.appleMonochrome.palette
    ) {
        didSet {
            if oldValue != style {
                needsDisplay = true
            }
        }
    }

    /// Preserves reading-surface polarity when window-wide theme re-scans visit this scroller.
    var usesReadingSurfacePolarity: Bool = false

    private var isHovering: Bool = false
    private var isDraggingThumb: Bool = false
    private var hoverTrackingArea: NSTrackingArea?

    override class var isCompatibleWithOverlayScrollers: Bool { true }

    override class func scrollerWidth(
        for controlSize: NSControl.ControlSize,
        scrollerStyle: NSScroller.Style
    ) -> CGFloat {
        8.0
    }

    override var isOpaque: Bool { false }

    override var wantsUpdateLayer: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = hoverTrackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovering = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovering = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        isDraggingThumb = true
        needsDisplay = true
        super.mouseDown(with: event)
        isDraggingThumb = false
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isEnabled, knobProportion > 0.0, knobProportion < 0.999 else {
            return
        }
        if isHovering || isDraggingThumb {
            drawSubtleHoverTrack()
        }
        drawKnob()
    }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {
        // Intentionally transparent: never draw macOS's thick opaque legacy scrollbar groove.
    }

    override func drawKnob() {
        guard isEnabled, knobProportion > 0.0, knobProportion < 0.999 else {
            return
        }
        let rawKnob = rect(for: .knob)
        guard !rawKnob.isEmpty else { return }

        let active = isHovering || isDraggingThumb
        let thickness: CGFloat = active ? 5.0 : 3.5
        let edgeMargin: CGFloat = 2.0
        let endInset: CGFloat = 6.0
        let isVertical = bounds.height >= bounds.width

        let pillRect: NSRect
        if isVertical {
            let maxAvail = max(0, bounds.height - endInset * 2)
            let h = min(maxAvail, max(22.0, rawKnob.height - endInset * 2))
            guard h > 2.0 else { return }
            let clampedY = min(max(rawKnob.minY + endInset, endInset), max(endInset, bounds.height - h - endInset))
            let x = bounds.maxX - edgeMargin - thickness
            pillRect = NSRect(x: x, y: clampedY, width: thickness, height: h)
        } else {
            let maxAvail = max(0, bounds.width - endInset * 2)
            let w = min(maxAvail, max(22.0, rawKnob.width - endInset * 2))
            guard w > 2.0 else { return }
            let clampedX = min(max(rawKnob.minX + endInset, endInset), max(endInset, bounds.width - w - endInset))
            let y = bounds.maxY - edgeMargin - thickness
            pillRect = NSRect(x: clampedX, y: y, width: w, height: thickness)
        }

        let radius = thickness / 2.0
        let path = NSBezierPath(roundedRect: pillRect, xRadius: radius, yRadius: radius)
        (active ? style.hoverColor : style.restColor).setFill()
        path.fill()

        if let rim = style.rimColor {
            let insetRect = pillRect.insetBy(dx: 0.25, dy: 0.25)
            let rimRadius = max(0.5, min(insetRect.width, insetRect.height) / 2.0)
            let rimPath = NSBezierPath(roundedRect: insetRect, xRadius: rimRadius, yRadius: rimRadius)
            rimPath.lineWidth = 0.5
            rim.setStroke()
            rimPath.stroke()
        }
    }

    private func drawSubtleHoverTrack() {
        let isVertical = bounds.height >= bounds.width
        let trackThickness: CGFloat = 6.0
        let edgeMargin: CGFloat = 1.5
        let endInset: CGFloat = 5.0

        let trackRect: NSRect
        if isVertical {
            trackRect = NSRect(
                x: bounds.maxX - edgeMargin - trackThickness,
                y: endInset,
                width: trackThickness,
                height: max(0, bounds.height - endInset * 2)
            )
        } else {
            trackRect = NSRect(
                x: endInset,
                y: bounds.maxY - edgeMargin - trackThickness,
                width: max(0, bounds.width - endInset * 2),
                height: trackThickness
            )
        }
        guard trackRect.width > 0, trackRect.height > 0 else { return }
        let path = NSBezierPath(
            roundedRect: trackRect,
            xRadius: trackThickness / 2.0,
            yRadius: trackThickness / 2.0
        )
        style.hoverTrackColor.setFill()
        path.fill()
    }
}

/// Applies `SlimThemedScroller` to a single `NSScrollView` or recursively across an entire view/window hierarchy.
@MainActor
enum SlimScrollbarStyler {
    static func apply(
        to scrollView: NSScrollView,
        palette: ThemePalette,
        useReadingSurfacePolarity: Bool? = nil
    ) {
        let existingUsesReading = (scrollView.verticalScroller as? SlimThemedScroller)?.usesReadingSurfacePolarity
            ?? (scrollView.horizontalScroller as? SlimThemedScroller)?.usesReadingSurfacePolarity
            ?? false
        let resolvedReadingPolarity = useReadingSurfacePolarity ?? existingUsesReading
        let style = SlimScrollbarStyle.resolve(
            palette: palette,
            useReadingSurfacePolarity: resolvedReadingPolarity
        )

        var didChangeStructure = false
        if scrollView.drawsBackground {
            scrollView.drawsBackground = false
            didChangeStructure = true
        }
        scrollView.backgroundColor = .clear
        if !scrollView.autohidesScrollers {
            scrollView.autohidesScrollers = true
            didChangeStructure = true
        }
        if scrollView.appearance?.name != style.appearanceName {
            scrollView.appearance = NSAppearance(named: style.appearanceName)
        }

        if scrollView.hasVerticalScroller {
            let scroller: SlimThemedScroller
            if let existing = scrollView.verticalScroller as? SlimThemedScroller {
                scroller = existing
            } else {
                let replacement = SlimThemedScroller(
                    frame: scrollView.verticalScroller?.frame ?? NSRect(x: 0, y: 0, width: 7.5, height: 100)
                )
                if let previous = scrollView.verticalScroller {
                    replacement.controlSize = previous.controlSize
                    replacement.scrollerStyle = previous.scrollerStyle
                }
                scrollView.verticalScroller = replacement
                scroller = replacement
                didChangeStructure = true
            }
            scroller.usesReadingSurfacePolarity = resolvedReadingPolarity
            scroller.style = style
        }

        if scrollView.hasHorizontalScroller {
            let scroller: SlimThemedScroller
            if let existing = scrollView.horizontalScroller as? SlimThemedScroller {
                scroller = existing
            } else {
                let replacement = SlimThemedScroller(
                    frame: scrollView.horizontalScroller?.frame ?? NSRect(x: 0, y: 0, width: 100, height: 7.5)
                )
                if let previous = scrollView.horizontalScroller {
                    replacement.controlSize = previous.controlSize
                    replacement.scrollerStyle = previous.scrollerStyle
                }
                scrollView.horizontalScroller = replacement
                scroller = replacement
                didChangeStructure = true
            }
            scroller.usesReadingSurfacePolarity = resolvedReadingPolarity
            scroller.style = style
        }

        if didChangeStructure {
            scrollView.tile()
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    static func applyRecursively(
        in rootView: NSView,
        palette: ThemePalette,
        forceReadingSurfacePolarity: Bool? = nil
    ) {
        if let scrollView = rootView as? NSScrollView {
            apply(
                to: scrollView,
                palette: palette,
                useReadingSurfacePolarity: forceReadingSurfacePolarity
            )
        }
        for child in rootView.subviews {
            applyRecursively(
                in: child,
                palette: palette,
                forceReadingSurfacePolarity: forceReadingSurfacePolarity
            )
        }
    }

    static func apply(to window: NSWindow, palette: ThemePalette) {
        guard let contentView = window.contentView else { return }
        applyRecursively(in: contentView, palette: palette)
    }
}

/// Zero-footprint SwiftUI introspector that installs and keeps `SlimThemedScroller`
/// synchronized across all descendant or enclosing `NSScrollView`s whenever the theme,
/// reading mode, active tab, or system scroller preference changes.
private struct ThemedSlimScrollbarEnforcer: NSViewRepresentable {
    let palette: ThemePalette
    let readingSurface: Bool
    let scopeToNearestScrollView: Bool
    let triggerToken: Int

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> IntrospectorNSView {
        let view = IntrospectorNSView()
        view.onAttachOrLayout = { [weak coordinator = context.coordinator] hostView in
            coordinator?.scheduleApply(from: hostView)
        }
        context.coordinator.update(
            palette: palette,
            readingSurface: readingSurface,
            scopeToNearestScrollView: scopeToNearestScrollView
        )
        return view
    }

    func updateNSView(_ nsView: IntrospectorNSView, context: Context) {
        _ = triggerToken
        context.coordinator.update(
            palette: palette,
            readingSurface: readingSurface,
            scopeToNearestScrollView: scopeToNearestScrollView
        )
        context.coordinator.scheduleApply(from: nsView)
    }

    @MainActor
    final class IntrospectorNSView: NSView {
        var onAttachOrLayout: ((NSView) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                onAttachOrLayout?(self)
            }
        }

        override func layout() {
            super.layout()
            if window != nil {
                onAttachOrLayout?(self)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        private var palette: ThemePalette = AppTheme.appleMonochrome.palette
        private var readingSurface: Bool = false
        private var scopeToNearestScrollView: Bool = false
        private weak var lastHostView: NSView?
        private var isApplyScheduled: Bool = false

        override init() {
            super.init()
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handlePreferredStyleChanged(_:)),
                name: NSScroller.preferredScrollerStyleDidChangeNotification,
                object: nil
            )
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        @objc
        private func handlePreferredStyleChanged(_ notification: Notification) {
            guard let host = lastHostView else { return }
            applyNow(from: host)
        }

        func update(
            palette: ThemePalette,
            readingSurface: Bool,
            scopeToNearestScrollView: Bool
        ) {
            self.palette = palette
            self.readingSurface = readingSurface
            self.scopeToNearestScrollView = scopeToNearestScrollView
        }

        func scheduleApply(from hostView: NSView) {
            lastHostView = hostView
            applyNow(from: hostView)
            guard !isApplyScheduled else { return }
            isApplyScheduled = true
            DispatchQueue.main.async { [weak self, weak hostView] in
                guard let self else { return }
                self.isApplyScheduled = false
                guard let hostView, hostView.window != nil else { return }
                self.applyNow(from: hostView)
            }
        }

        private func applyNow(from hostView: NSView) {
            if scopeToNearestScrollView {
                if let container = hostView.superview,
                   let descendant = findFirstScrollView(in: container) {
                    SlimScrollbarStyler.apply(
                        to: descendant,
                        palette: palette,
                        useReadingSurfacePolarity: readingSurface
                    )
                    return
                }
                var cursor: NSView? = hostView.superview
                while let current = cursor {
                    if let scrollView = current as? NSScrollView {
                        SlimScrollbarStyler.apply(
                            to: scrollView,
                            palette: palette,
                            useReadingSurfacePolarity: readingSurface
                        )
                        return
                    }
                    cursor = current.superview
                }
            } else if let contentView = hostView.window?.contentView {
                SlimScrollbarStyler.applyRecursively(
                    in: contentView,
                    palette: palette
                )
            }
        }

        private func findFirstScrollView(in root: NSView) -> NSScrollView? {
            if let sv = root as? NSScrollView { return sv }
            for sub in root.subviews {
                if let found = findFirstScrollView(in: sub) {
                    return found
                }
            }
            return nil
        }
    }
}

extension View {
    /// Installs slim, theme-adapted scrollbars on every `NSScrollView` in the enclosing window.
    func themedWindowSlimScrollbars(
        palette: ThemePalette,
        trigger: Int = 0
    ) -> some View {
        background(
            ThemedSlimScrollbarEnforcer(
                palette: palette,
                readingSurface: false,
                scopeToNearestScrollView: false,
                triggerToken: trigger
            )
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
        )
    }

    /// Marks the nearest enclosing/child `ScrollView` as a reading-surface scrollbar
    /// so its thumb polarity follows `palette.isReadSurfaceDark`.
    func themedReadingSlimScrollbar(
        palette: ThemePalette
    ) -> some View {
        background(
            ThemedSlimScrollbarEnforcer(
                palette: palette,
                readingSurface: true,
                scopeToNearestScrollView: true,
                triggerToken: palette.isReadSurfaceDark ? 1 : 0
            )
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
        )
    }
}
