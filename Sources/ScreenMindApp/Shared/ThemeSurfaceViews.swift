import AppKit
import ScreenMindCore
import SwiftUI

// MARK: - AppKit Hex Color Helper

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

// MARK: - AppTheme AppKit & SwiftUI Extensions

extension AppTheme {
    var nsAppearance: NSAppearance? {
        NSAppearance(named: isDarkSurface ? .darkAqua : .aqua)
    }

    var swiftUIColorScheme: ColorScheme {
        isDarkSurface ? .dark : .light
    }

    var visualEffectMaterial: NSVisualEffectView.Material {
        switch self {
        case .appleMonochrome, .citrusFrost:
            return .windowBackground
        case .liquidCrystal, .obsidianSmoked:
            return .hudWindow
        case .mistFrosted, .sakuraMist:
            return .popover
        }
    }

    var floatingVisualEffectMaterial: NSVisualEffectView.Material {
        switch self {
        case .appleMonochrome, .citrusFrost:
            return .popover
        case .liquidCrystal, .obsidianSmoked:
            return .hudWindow
        case .mistFrosted, .sakuraMist:
            return .popover
        }
    }
}

// MARK: - Semantic ThemePalette SwiftUI Color Accessors

extension ThemePalette {
    var windowTintColor: Color {
        Color(hex: bgWindowHex, opacity: windowTintAlpha)
    }

    var paneAltTintColor: Color {
        Color(hex: bgPaneAltHex, opacity: paneAltTintAlpha)
    }

    var chromeTintColor: Color {
        Color(hex: chromeTintHex, opacity: chromeTintAlpha)
    }

    var cardSurfaceColor: Color {
        Color(hex: cardSurfaceHex, opacity: cardSurfaceAlpha)
    }

    var cardHoverColor: Color {
        Color(hex: cardHoverHex, opacity: cardHoverAlpha)
    }

    var controlFillColor: Color {
        Color(hex: controlFillHex, opacity: controlFillAlpha)
    }

    var controlActiveColor: Color {
        Color(hex: controlActiveHex, opacity: controlActiveAlpha)
    }

    var surfaceReadColor: Color {
        Color(hex: surfaceReadHex, opacity: surfaceReadAlpha)
    }

    var surfaceReadBorderColor: Color {
        Color(hex: surfaceReadBorderHex, opacity: surfaceReadBorderAlpha)
    }

    var readTextPrimaryColor: Color {
        Color(hex: readTextPrimaryHex)
    }

    var readTextSecondaryColor: Color {
        Color(hex: readTextSecondaryHex, opacity: readTextSecondaryAlpha)
    }

    var codeBlockColor: Color {
        Color(hex: codeBlockHex, opacity: codeBlockAlpha)
    }

    var bubbleUserColor: Color {
        Color(hex: bubbleUserHex, opacity: bubbleUserAlpha)
    }

    var bubbleUserTextColor: Color {
        Color(hex: bubbleUserTextHex)
    }

    var bubbleAIColor: Color {
        Color(hex: bubbleAIHex, opacity: bubbleAIAlpha)
    }

    var bubbleAITextColor: Color {
        Color(hex: bubbleAITextHex)
    }

    var textPrimaryColor: Color {
        Color(hex: textPrimaryHex)
    }

    var textSecondaryColor: Color {
        Color(hex: textSecondaryHex, opacity: textSecondaryAlpha)
    }

    var textTertiaryColor: Color {
        Color(hex: textTertiaryHex, opacity: textTertiaryAlpha)
    }

    var accentPrimaryColor: Color {
        Color(hex: accentPrimaryHex)
    }

    /// High-contrast accent ink for foreground text, icons, checkmarks, and links on chrome & cards.
    var accentInkColor: Color {
        Color(hex: accentInkHex)
    }

    var accentForegroundColor: Color {
        Color(hex: accentForegroundHex)
    }

    var accentSoftColor: Color {
        Color(hex: accentSoftHex, opacity: accentSoftAlpha)
    }

    var statusSuccessColor: Color {
        Color(hex: statusSuccessHex)
    }

    var statusDangerColor: Color {
        Color(hex: statusDangerHex)
    }

    var statusWarningColor: Color {
        Color(hex: statusWarningHex)
    }

    var outerBorderColor: Color {
        Color(hex: borderOuterHex, opacity: borderOuterAlpha)
    }

    var cardBorderColor: Color {
        Color(hex: borderCardHex, opacity: borderCardAlpha)
    }

    var subtleBorderColor: Color {
        Color(hex: borderSubtleHex, opacity: borderSubtleAlpha)
    }

    var strongBorderColor: Color {
        Color(hex: borderStrongHex, opacity: borderStrongAlpha)
    }

    /// Crisp subtle stroke used inside reading sheets (e.g. code blocks, separators) matching read surface polarity.
    var readSubtleBorderColor: Color {
        isReadSurfaceDark ? Color.white.opacity(0.14) : Color.black.opacity(0.08)
    }

    /// High-contrast solid danger button fill paired with pure white foreground across all 5 themes.
    var dangerButtonFillColor: Color {
        Color(hex: dangerButtonFillHex)
    }

    /// Accent and semantic status colors calibrated for reading sheets (`surfaceReadColor` / `bubbleAIColor` / `codeBlockColor`).
    var readAccentColor: Color {
        Color(hex: readAccentHex)
    }

    var readStatusSuccessColor: Color {
        Color(hex: readStatusSuccessHex)
    }

    var readStatusWarningColor: Color {
        Color(hex: readStatusWarningHex)
    }

    var readStatusDangerColor: Color {
        Color(hex: readStatusDangerHex)
    }

    /// Spinner / control color scheme guaranteed to stay crisp when placed directly on `accentPrimaryColor`.
    var accentControlColorScheme: ColorScheme {
        isAccentForegroundDark ? .light : .dark
    }

    /// True when `selectionStrokeHex` is a dark ink (e.g. Apple Monochrome `#1D1D1F`) that needs a light halo on dark backdrops.
    var isSelectionStrokeDark: Bool {
        let r = Double((selectionStrokeHex >> 16) & 0xFF) / 255.0
        let g = Double((selectionStrokeHex >> 8) & 0xFF) / 255.0
        let b = Double(selectionStrokeHex & 0xFF) / 255.0
        return (0.2126 * r + 0.7152 * g + 0.0722 * b) < 0.18
    }

    /// Theme-matched stroke color for capture/recording selection boxes, resize handles, and live recording borders.
    var selectionStrokeColor: Color {
        Color(hex: selectionStrokeHex)
    }

    var selectionStrokeNSColor: NSColor {
        NSColor(hex: selectionStrokeHex)
    }

    /// Subtle outer contrast halo paired with `selectionStrokeColor` so frames stay crisp on both bright and dark wallpapers.
    var selectionHaloColor: Color {
        isSelectionStrokeDark ? Color.white.opacity(0.64) : Color.black.opacity(0.34)
    }

    var selectionHaloNSColor: NSColor {
        isSelectionStrokeDark ? NSColor.white.withAlphaComponent(0.64) : NSColor.black.withAlphaComponent(0.34)
    }

    /// Live recording dot color visible on dark HUD pills (`● REC 00:xx`), keeping dark monochrome strokes legible.
    var liveBadgeDotColor: Color {
        isSelectionStrokeDark ? Color(hex: tooltipForegroundHex) : accentPrimaryColor
    }

    /// Menu bar status item tint during active recording; monochrome adapts to light/dark menu bars,
    /// and light-pastel accents (e.g. Sakura Mist) switch to high-contrast ink on light menu bars.
    var menuBarRecordingNSColor: NSColor {
        if isSelectionStrokeDark {
            return NSColor.labelColor
        }
        if !isDarkSurface && accentInkHex != accentPrimaryHex {
            let lightTint = NSColor(hex: accentInkHex)
            let darkTint = NSColor(hex: accentPrimaryHex)
            return NSColor(name: nil) { appearance in
                let match = appearance.bestMatch(from: [.darkAqua, .aqua])
                return match == .darkAqua ? darkTint : lightTint
            }
        }
        if isDarkSurface && accentPrimaryHex == 0x38BDF8 {
            let lightTint = NSColor(hex: 0x0284C7)
            let darkTint = NSColor(hex: accentPrimaryHex)
            return NSColor(name: nil) { appearance in
                let match = appearance.bestMatch(from: [.darkAqua, .aqua])
                return match == .darkAqua ? darkTint : lightTint
            }
        }
        return NSColor(hex: accentPrimaryHex)
    }
}

// MARK: - Native macOS 14+ NSVisualEffectView Bridge

struct VisualEffectBackdropView: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var isEmphasized: Bool = false
    var appearance: NSAppearance? = nil

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = isEmphasized
        view.appearance = appearance
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material {
            nsView.material = material
        }
        if nsView.blendingMode != blendingMode {
            nsView.blendingMode = blendingMode
        }
        if nsView.state != .active {
            nsView.state = .active
        }
        if nsView.isEmphasized != isEmphasized {
            nsView.isEmphasized = isEmphasized
        }
        nsView.appearance = appearance
    }
}

// MARK: - Window & Floating Surface Backdrops

/// Full-window backdrop rendering native macOS `NSVisualEffectView` + calibrated optical tint/sheen
/// for glass themes, or exact solid surfaces for classic monochrome/citrus themes.
struct ThemeWindowBackdrop: View {
    let theme: AppTheme
    let palette: ThemePalette
    var usePaneAltForSolid: Bool = false

    var body: some View {
        if palette.isGlass {
            ZStack {
                VisualEffectBackdropView(
                    material: theme.visualEffectMaterial,
                    blendingMode: .behindWindow,
                    appearance: theme.nsAppearance
                )
                palette.windowTintColor
                glassSheenOverlay
            }
        } else {
            Color(hex: usePaneAltForSolid ? palette.bgPaneAltHex : palette.bgWindowHex)
        }
    }

    @ViewBuilder
    private var glassSheenOverlay: some View {
        switch theme {
        case .liquidCrystal:
            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(0.09), location: 0.0),
                    .init(color: Color.white.opacity(0.01), location: 0.34),
                    .init(color: Color(hex: 0x141C1A, opacity: 0.11), location: 0.74),
                    .init(color: Color.white.opacity(0.06), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .mistFrosted:
            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(0.42), location: 0.0),
                    .init(color: Color.white.opacity(0.08), location: 0.48),
                    .init(color: Color.white.opacity(0.22), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .obsidianSmoked:
            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(0.10), location: 0.0),
                    .init(color: Color.white.opacity(0.02), location: 0.45),
                    .init(color: Color(hex: 0x7DD3FC, opacity: 0.05), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .sakuraMist:
            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(0.46), location: 0.0),
                    .init(color: Color(hex: 0xFFEEF5, opacity: 0.12), location: 0.44),
                    .init(color: Color(hex: 0xFFB2D0, opacity: 0.18), location: 0.78),
                    .init(color: Color.white.opacity(0.32), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .appleMonochrome, .citrusFrost:
            EmptyView()
        }
    }
}

/// Floating pill / toolbar / HUD surface backdrop preserving zero dirty drop-shadows
/// while adding crisp 1.25pt optical refractive rims on Liquid Glass themes.
struct ThemeFloatingSurface: View {
    let theme: AppTheme
    let palette: ThemePalette
    var cornerRadius: CGFloat = 12
    var solidHex: UInt32? = nil

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if palette.isGlass {
            ZStack {
                VisualEffectBackdropView(
                    material: theme.floatingVisualEffectMaterial,
                    blendingMode: .behindWindow,
                    appearance: theme.nsAppearance
                )
                palette.chromeTintColor
                if palette.hasLuminousRim {
                    LinearGradient(
                        colors: [Color.white.opacity(0.14), Color.clear, Color.white.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    palette.hasLuminousRim
                        ? LinearGradient(
                            colors: [
                                Color.white.opacity(0.84),
                                Color.white.opacity(0.32),
                                Color.white.opacity(0.56)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        : LinearGradient(
                            colors: [palette.outerBorderColor, palette.cardBorderColor],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                    lineWidth: palette.hasLuminousRim ? 1.25 : 1.0
                )
            )
        } else {
            shape
                .fill(Color(hex: solidHex ?? palette.bgWindowHex))
                .overlay(
                    shape.strokeBorder(palette.outerBorderColor, lineWidth: 1)
                )
        }
    }
}

/// Subtle luminous border overlay for rounded glass windows & panels.
struct ThemeWindowRimOverlay: View {
    let palette: ThemePalette
    var cornerRadius: CGFloat = 12

    var body: some View {
        if palette.isGlass {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            shape
                .strokeBorder(
                    palette.hasLuminousRim
                        ? LinearGradient(
                            colors: [
                                Color.white.opacity(0.76),
                                Color.white.opacity(0.28),
                                Color.white.opacity(0.48)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        : LinearGradient(
                            colors: [
                                palette.outerBorderColor,
                                palette.cardBorderColor
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                    lineWidth: palette.hasLuminousRim ? 1.25 : 1.0
                )
                .allowsHitTesting(false)
        }
    }
}

extension View {
    @ViewBuilder
    func glassTextShadow(_ palette: ThemePalette) -> some View {
        if palette.usesGlassTextShadow {
            shadow(color: Color(hex: 0x0A1210, opacity: 0.34), radius: 1.5, x: 0, y: 1)
        } else {
            self
        }
    }

    /// Applies unified 6-theme color scheme and accent tint for popover content hosted inside `CompactPopover`.
    func themedPopoverChrome(palette: ThemePalette) -> some View {
        preferredColorScheme(palette.isDarkSurface ? .dark : .light)
            .tint(palette.accentPrimaryColor)
    }

        /// Safely pushes/pops `NSCursor.resizeLeftRight` on hover AND guarantees cleanup on view disappearance.
    func hoverResizeLeftRightCursor() -> some View {
        modifier(HoverResizeLeftRightCursorModifier())
    }
}

/// Reusable icon button with crisp, restrained 6-theme hover feedback for window toolbars & titlebars.
struct ThemedToolbarIconButton: View {
    let symbol: String
    let palette: ThemePalette
    var isActive: Bool = false
    var isDisabled: Bool = false
    var isDestructive: Bool = false
    var size: CGFloat = 24
    var iconFontSize: CGFloat = 12.4
    var cornerRadius: CGFloat = 6.5
    let action: () -> Void

    @State private var isHovered: Bool = false

    private var effectiveHover: Bool {
        isHovered && !isDisabled
    }

    private var foregroundColor: Color {
        let base: Color
        if isDestructive {
            base = palette.statusDangerColor.opacity(effectiveHover ? 1.0 : 0.88)
        } else if isActive {
            base = palette.accentInkColor
        } else {
            base = effectiveHover ? palette.textPrimaryColor : palette.textPrimaryColor.opacity(0.84)
        }
        return base.opacity(isDisabled ? 0.36 : 1.0)
    }

    private var backgroundColor: Color {
        if isDestructive {
            return (isActive || effectiveHover) ? palette.statusDangerColor.opacity(0.12) : Color.clear
        }
        if isActive {
            return palette.accentSoftColor
        }
        return effectiveHover ? palette.cardHoverColor : Color.clear
    }

    var body: some View {
        Button(action: action) {
            Group {
                if symbol == "doc.on.doc" {
                    CopySquaresIcon()
                        .stroke(
                            foregroundColor,
                            style: StrokeStyle(lineWidth: isActive ? 1.5 : 1.35, lineCap: .round, lineJoin: .round)
                        )
                        .frame(width: iconFontSize + 1.5, height: iconFontSize + 1.5)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: iconFontSize, weight: isActive ? .semibold : .regular))
                        .foregroundStyle(foregroundColor)
                }
            }
            .frame(width: size, height: size)
            .background(backgroundColor)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.10)) {
                isHovered = hovering
            }
        }
    }
}

/// App-wide unified overlapping rounded-squares copy icon matching the annotation toolbar style.
struct CopySquaresIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let x: (CGFloat) -> CGFloat = { rect.minX + $0 * w }
        let y: (CGFloat) -> CGFloat = { rect.minY + $0 * h }

        var path = Path()
        let front = CGRect(x: x(0.36), y: y(0.36), width: 0.56 * w, height: 0.56 * h)
        let corner = min(w, h) * 0.12
        path.addRoundedRect(in: front, cornerSize: CGSize(width: corner, height: corner))

        path.move(to: CGPoint(x: x(0.22), y: y(0.64)))
        path.addLine(to: CGPoint(x: x(0.18), y: y(0.64)))
        path.addQuadCurve(to: CGPoint(x: x(0.08), y: y(0.52)), control: CGPoint(x: x(0.08), y: y(0.64)))
        path.addLine(to: CGPoint(x: x(0.08), y: y(0.20)))
        path.addQuadCurve(to: CGPoint(x: x(0.20), y: y(0.08)), control: CGPoint(x: x(0.08), y: y(0.08)))
        path.addLine(to: CGPoint(x: x(0.52), y: y(0.08)))
        path.addQuadCurve(to: CGPoint(x: x(0.64), y: y(0.18)), control: CGPoint(x: x(0.64), y: y(0.08)))
        path.addLine(to: CGPoint(x: x(0.64), y: y(0.22)))
        return path
    }
}

private struct HoverResizeLeftRightCursorModifier: ViewModifier {
    @State private var isPushed: Bool = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                if hovering && !isPushed {
                    NSCursor.resizeLeftRight.push()
                    isPushed = true
                } else if !hovering && isPushed {
                    NSCursor.pop()
                    isPushed = false
                }
            }
            .onDisappear {
                if isPushed {
                    NSCursor.pop()
                    isPushed = false
                }
            }
    }
}

// MARK: - Dynamic Window & Popover Styler

@MainActor
enum ThemeWindowStyler {
    static func applyGlobalAppearance(for theme: AppTheme) {
        if let app = NSApp {
            app.appearance = theme.nsAppearance
        }
    }

    static func apply(
        theme: AppTheme,
        palette: ThemePalette? = nil,
        to window: NSWindow,
        customTitlebar: Bool = false
    ) {
        let resolved = palette ?? theme.palette
        window.appearance = theme.nsAppearance
        if theme.isGlass {
            window.isOpaque = false
            window.backgroundColor = .clear
            window.titlebarAppearsTransparent = true
        } else {
            window.isOpaque = true
            window.backgroundColor = NSColor(hex: customTitlebar ? resolved.bgWindowHex : resolved.bgPaneAltHex)
            window.titlebarAppearsTransparent = customTitlebar
        }
        SlimScrollbarStyler.apply(to: window, palette: resolved)
        if customTitlebar {
            if window.toolbar == nil {
                let toolbar = NSToolbar(identifier: "ScreenMindUnifiedTitlebarToolbar")
                toolbar.showsBaselineSeparator = false
                toolbar.allowsUserCustomization = false
                window.toolbar = toolbar
            }
            window.toolbarStyle = .unifiedCompact
            centerTrafficLights(in: window, titlebarHeight: 44)
            DispatchQueue.main.async { [weak window] in
                guard let window else { return }
                centerTrafficLights(in: window, titlebarHeight: 44)
            }
        }
        window.invalidateShadow()
    }

    /// Vertically centers the three native macOS traffic-light buttons inside a custom titlebar height.
    static func centerTrafficLights(in window: NSWindow, titlebarHeight: CGFloat = 44) {
        let types: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        let buttons = types.compactMap { window.standardWindowButton($0) }
        guard let titlebarView = buttons.first?.superview, !buttons.isEmpty else { return }
        let containerHeight = titlebarView.bounds.height
        guard containerHeight > 0 else { return }
        let isFlipped = titlebarView.isFlipped
        for button in buttons {
            let h = button.frame.height
            let newY = isFlipped
                ? (titlebarHeight - h) / 2.0
                : containerHeight - (titlebarHeight + h) / 2.0
            button.setFrameOrigin(NSPoint(x: button.frame.origin.x, y: round(newY)))
        }
    }

    static func apply(theme: AppTheme, palette: ThemePalette? = nil, to popover: NSPopover) {
        let resolved = palette ?? theme.palette
        let appearance = theme.nsAppearance
        popover.appearance = appearance

        guard let contentView = popover.contentViewController?.view else { return }
        contentView.appearance = appearance
        contentView.window?.appearance = appearance

        // Fill `NSPopoverFrame` (superview of contentView, which includes the top pointing arrow)
        // so light themes never show a dark-gray arrow triangle when macOS runs in Dark Mode.
        guard let frameView = contentView.superview else { return }
        frameView.appearance = appearance

        let backdrop: PopoverFrameBackdropView
        if let existing = frameView.subviews.first(where: { $0 is PopoverFrameBackdropView }) as? PopoverFrameBackdropView {
            backdrop = existing
        } else {
            let created = PopoverFrameBackdropView(frame: frameView.bounds)
            created.autoresizingMask = [.width, .height]
            frameView.addSubview(created, positioned: .below, relativeTo: contentView)
            backdrop = created
        }
        backdrop.frame = frameView.bounds
        backdrop.configure(theme: theme, palette: resolved)
    }
}

/// Seamless single-layer backdrop inserted beneath `NSPopover`'s content view inside `NSPopoverFrame`
/// so the popover's top arrow and body share one continuous `ThemeWindowBackdrop` (or solid fill)
/// across all 6 themes with zero double-stacked glass tint and zero dark-mode arrow seam.
@MainActor
private final class PopoverFrameBackdropView: NSView {
    private var hostingView: NSHostingView<ThemeWindowBackdrop>?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    func configure(theme: AppTheme, palette: ThemePalette) {
        appearance = theme.nsAppearance
        if palette.isGlass {
            layer?.backgroundColor = NSColor.clear.cgColor
            let backdropRoot = ThemeWindowBackdrop(theme: theme, palette: palette)
            if let existing = hostingView {
                existing.rootView = backdropRoot
                existing.appearance = theme.nsAppearance
                existing.isHidden = false
                existing.frame = bounds
            } else {
                let created = NSHostingView(rootView: backdropRoot)
                created.frame = bounds
                created.autoresizingMask = [.width, .height]
                created.appearance = theme.nsAppearance
                addSubview(created)
                hostingView = created
            }
        } else {
            hostingView?.isHidden = true
            layer?.backgroundColor = NSColor(hex: palette.bgCanvasHex).cgColor
        }
    }
}
