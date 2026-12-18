import AppKit
import QuartzCore
import ScreenMindCore
import SwiftUI

/// Theme-adaptive visual tokens for `SlimThemedScroller` across all 6 built-in themes
/// and both dark/light reading surface polarities.
struct SlimScrollbarStyle: Equatable {
    let restColor: NSColor
    let hoverColor: NSColor
    let appearanceName: NSAppearance.Name

    static func resolve(
        palette: ThemePalette,
        useReadingSurfacePolarity: Bool = false
    ) -> SlimScrollbarStyle {
        let isDarkSurface = useReadingSurfacePolarity ? palette.isReadSurfaceDark : palette.isDarkSurface

        if isDarkSurface {
            if palette.hasLuminousRim {
                // Liquid Crystal Glass: frosted luminous white capsule -> sky frost hover
                return SlimScrollbarStyle(
                    restColor: NSColor(hex: 0xFFFFFF, alpha: 0.30),
                    hoverColor: NSColor(hex: 0x7DD3FC, alpha: 0.72),
                    appearanceName: .darkAqua
                )
            } else {
                // Obsidian Smoked Glass: cool mist slate capsule -> aurora sky hover
                return SlimScrollbarStyle(
                    restColor: NSColor(hex: 0xF1F5F9, alpha: 0.24),
                    hoverColor: NSColor(hex: 0x38BDF8, alpha: 0.64),
                    appearanceName: .darkAqua
                )
            }
        }

        // Light themes & optional light reading sheets
        if palette.accentPrimaryHex == 0xEA580C {
            // Citrus Frost: warm stone capsule -> caramel citrus hover
            return SlimScrollbarStyle(
                restColor: NSColor(hex: 0x574B42, alpha: 0.24),
                hoverColor: NSColor(hex: 0xEA580C, alpha: 0.60),
                appearanceName: .aqua
            )
        } else if palette.accentPrimaryHex == 0x0A84FF {
            // Mist Frosted Light: cool ink capsule -> glacier blue hover
            return SlimScrollbarStyle(
                restColor: NSColor(hex: 0x141A1F, alpha: 0.22),
                hoverColor: NSColor(hex: 0x0A84FF, alpha: 0.56),
                appearanceName: .aqua
            )
        } else if palette.accentPrimaryHex == 0xF28BB0 {
            // Sakura Mist Frosted Pink: whisper blush-rose capsule -> tender sakura pink hover
            return SlimScrollbarStyle(
                restColor: NSColor(hex: 0xDB7098, alpha: 0.28),
                hoverColor: NSColor(hex: 0xE9749E, alpha: 0.72),
                appearanceName: .aqua
            )
        } else {
            // Apple Monochrome & neutral light reading sheet
            return SlimScrollbarStyle(
                restColor: NSColor(hex: 0x1D1D1F, alpha: 0.24),
                hoverColor: NSColor(hex: 0x1D1D1F, alpha: 0.50),
                appearanceName: .aqua
            )
        }
    }
}

/// Single-bar (`7pt` rest / `8.5pt` hover) native AppKit `NSScroller` rendered via a dedicated
/// `CALayer` capsule that suppresses AppKit's internal `NSRegularLegacyScrollerImp` /
/// `NSOverlayScrollerImp` ghost sublayers so there is strictly ONE clean, theme-adapted pill
/// with zero duplicate bars and zero opaque track gutter across all 6 themes.
@MainActor
final class SlimThemedScroller: NSScroller {
    var style: SlimScrollbarStyle = SlimScrollbarStyle.resolve(
        palette: AppTheme.appleMonochrome.palette
    ) {
        didSet {
            if oldValue != style {
                syncCustomLayer()
            }
        }
    }

    /// Preserves reading-surface polarity when window-wide theme re-scans visit this scroller.
    var usesReadingSurfacePolarity: Bool = false

    private let thumbLayer = CALayer()
    private var isHovering: Bool = false
    private var isDraggingThumb: Bool = false
    private var hoverTrackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    override class var isCompatibleWithOverlayScrollers: Bool { true }

    override class func scrollerWidth(
        for controlSize: NSControl.ControlSize,
        scrollerStyle: NSScroller.Style
    ) -> CGFloat {
        11.0
    }

    override var isOpaque: Bool { false }

    override var wantsUpdateLayer: Bool { true }

    override var doubleValue: Double {
        didSet { syncCustomLayer() }
    }

    override var floatValue: Float {
        didSet { syncCustomLayer() }
    }

    override var knobProportion: CGFloat {
        didSet { syncCustomLayer() }
    }

    override var isEnabled: Bool {
        didSet { syncCustomLayer() }
    }

    override var scrollerStyle: NSScroller.Style {
        didSet { syncCustomLayer() }
    }

    func refreshCustomLayer() {
        syncCustomLayer()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        wantsLayer = true
        syncCustomLayer()
    }

    override func layout() {
        super.layout()
        syncCustomLayer()
    }

    override func updateLayer() {
        super.updateLayer()
        syncCustomLayer()
    }

    override func draw(_ dirtyRect: NSRect) {
        syncCustomLayer()
    }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {
        // Intentionally empty: zero opaque legacy slot background.
    }

    override func drawKnob() {
        syncCustomLayer()
    }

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
        syncCustomLayer()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovering = false
        syncCustomLayer()
    }

    override func mouseDown(with event: NSEvent) {
        isDraggingThumb = true
        syncCustomLayer()
        super.mouseDown(with: event)
        isDraggingThumb = false
        syncCustomLayer()
    }

    private func syncCustomLayer() {
        if !wantsLayer {
            wantsLayer = true
        }
        guard let hostLayer = layer else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        hostLayer.backgroundColor = NSColor.clear.cgColor
        hostLayer.borderWidth = 0

        // Hide all AppKit-injected legacy/overlay scroller imp sublayers so strictly ONE bar renders.
        for sub in hostLayer.sublayers ?? [] where sub !== thumbLayer {
            sub.isHidden = true
            sub.opacity = 0
        }

        if thumbLayer.superlayer !== hostLayer {
            hostLayer.addSublayer(thumbLayer)
        }

        let shouldShow = isEnabled && knobProportion > 0.0 && knobProportion < 0.999
        guard shouldShow else {
            thumbLayer.isHidden = true
            return
        }

        let rawKnob = rect(for: .knob)
        guard !rawKnob.isEmpty else {
            thumbLayer.isHidden = true
            return
        }

        let active = isHovering || isDraggingThumb
        let thickness: CGFloat = active ? 8.5 : 7.0
        let edgeMargin: CGFloat = 1.5
        let endInset: CGFloat = 5.0
        let isVertical = bounds.height >= bounds.width
        // Use `contentsAreFlipped()` rather than `isGeometryFlipped`: inside SwiftUI's
        // `NSHostingView`, the ancestor layer is already geometry-flipped, so `hostLayer`
        // inherits top-down coordinates even while `hostLayer.isGeometryFlipped == false`.
        let isLayerTopDown = hostLayer.contentsAreFlipped()

        let pillFrame: CGRect
        if isVertical {
            guard let frame = SlimScrollbarLayoutMath.verticalThumbFrame(
                bounds: bounds,
                rawKnob: rawKnob,
                thickness: thickness,
                edgeMargin: edgeMargin,
                endInset: endInset,
                isLayerTopDown: isLayerTopDown
            ) else {
                thumbLayer.isHidden = true
                return
            }
            pillFrame = frame
        } else {
            guard let frame = SlimScrollbarLayoutMath.horizontalThumbFrame(
                bounds: bounds,
                rawKnob: rawKnob,
                thickness: thickness,
                edgeMargin: edgeMargin,
                endInset: endInset,
                isLayerTopDown: isLayerTopDown
            ) else {
                thumbLayer.isHidden = true
                return
            }
            pillFrame = frame
        }

        thumbLayer.isHidden = false
        thumbLayer.opacity = 1.0
        thumbLayer.frame = pillFrame
        thumbLayer.cornerRadius = thickness / 2.0
        thumbLayer.borderWidth = 0
        thumbLayer.backgroundColor = (active ? style.hoverColor : style.restColor).cgColor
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
        // Always use overlay scroller style so slim scrollers float cleanly over content
        // instead of carving an asymmetric 11pt right gutter into chat and reading panes.
        if scrollView.scrollerStyle != .overlay {
            scrollView.scrollerStyle = .overlay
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
                    frame: scrollView.verticalScroller?.frame ?? NSRect(x: 0, y: 0, width: 11.0, height: 100)
                )
                if let previous = scrollView.verticalScroller {
                    replacement.controlSize = previous.controlSize
                }
                replacement.scrollerStyle = .overlay
                scrollView.verticalScroller = replacement
                scroller = replacement
                didChangeStructure = true
            }
            if scroller.scrollerStyle != .overlay {
                scroller.scrollerStyle = .overlay
            }
            scroller.usesReadingSurfacePolarity = resolvedReadingPolarity
            scroller.style = style
            scroller.refreshCustomLayer()
        }

        if scrollView.hasHorizontalScroller {
            let scroller: SlimThemedScroller
            if let existing = scrollView.horizontalScroller as? SlimThemedScroller {
                scroller = existing
            } else {
                let replacement = SlimThemedScroller(
                    frame: scrollView.horizontalScroller?.frame ?? NSRect(x: 0, y: 0, width: 100, height: 11.0)
                )
                if let previous = scrollView.horizontalScroller {
                    replacement.controlSize = previous.controlSize
                }
                replacement.scrollerStyle = .overlay
                scrollView.horizontalScroller = replacement
                scroller = replacement
                didChangeStructure = true
            }
            if scroller.scrollerStyle != .overlay {
                scroller.scrollerStyle = .overlay
            }
            scroller.usesReadingSurfacePolarity = resolvedReadingPolarity
            scroller.style = style
            scroller.refreshCustomLayer()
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
                // 1. Prefer the exact enclosing NSScrollView when the introspector is placed inside a ScrollView.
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
                // 2. Otherwise walk the window's contentView recursively so newly mounted SwiftUI ScrollViews
                //    (such as detail panes or popovers) never fall back to thick system scrollbars.
                if let contentView = hostView.window?.contentView {
                    SlimScrollbarStyler.applyRecursively(
                        in: contentView,
                        palette: palette
                    )
                }
            } else if let contentView = hostView.window?.contentView {
                SlimScrollbarStyler.applyRecursively(
                    in: contentView,
                    palette: palette
                )
            }
        }
    }
}

extension View {
    /// Installs slim, theme-adapted single-bar scrollbars on every `NSScrollView` in the enclosing window.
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

    /// Ensures this `ScrollView` (and any sibling newly mounted `ScrollView`s) immediately uses
    /// the unified slim single-bar scrollbar matching the current theme.
    func themedSlimScrollbar(
        palette: ThemePalette,
        readingSurface: Bool = false
    ) -> some View {
        background(
            ThemedSlimScrollbarEnforcer(
                palette: palette,
                readingSurface: readingSurface,
                scopeToNearestScrollView: readingSurface,
                triggerToken: palette.isReadSurfaceDark ? 1 : 0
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
        themedSlimScrollbar(palette: palette, readingSurface: true)
    }
}
