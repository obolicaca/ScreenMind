import AppKit
import ScreenMindCore
import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

/// Programmatic vector renderer for ScreenMind's selectable flame brand logos across all 6 built-in themes:
/// - `.sFlowFlame` (灵流 S 焰): plump 2-tone living flame with a calligraphic tapered S-wisp;
///   18pt menu bar template glyph punches the S-wisp cleanly via even-odd winding.
/// - `.captureFlame` (取景灵焰): plump 2-tone living flame framed by subtle diagonal rounded viewfinder brackets;
///   18pt menu bar template glyph keeps only the pure central hollow-core flame silhouette (zero outer bracket lines).
@MainActor
enum BrandIcons {
    private struct ThemeIconSpec {
        let isDarkIcon: Bool
        let bgStops: [CGColor]
        let outerFlameStops: [CGColor]
        let innerFlameStops: [CGColor]
        let frameStroke: CGColor
        let rimColor: CGColor
        let rimWidth: CGFloat
    }

    static func menuBarTemplateImage(style: AppLogoStyle = .sFlowFlame) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: true) { rect in
            let scale = rect.width / 24.0
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            ctx.scaleBy(x: scale, y: scale)

            let combined = CGMutablePath()

            // Shared plump outer flame silhouette (24x24 optical grid)
            combined.move(to: CGPoint(x: 12.6, y: 2.8))
            combined.addCurve(to: CGPoint(x: 19.1, y: 13.4), control1: CGPoint(x: 12.6, y: 2.8), control2: CGPoint(x: 18.6, y: 7.8))
            combined.addCurve(to: CGPoint(x: 12.0, y: 21.2), control1: CGPoint(x: 19.5, y: 17.8), control2: CGPoint(x: 16.3, y: 21.2))
            combined.addCurve(to: CGPoint(x: 4.8, y: 14.0), control1: CGPoint(x: 7.7, y: 21.2), control2: CGPoint(x: 4.8, y: 18.0))
            combined.addCurve(to: CGPoint(x: 7.4, y: 7.5), control1: CGPoint(x: 4.8, y: 11.4), control2: CGPoint(x: 5.9, y: 9.1))
            combined.addCurve(to: CGPoint(x: 8.9, y: 10.3), control1: CGPoint(x: 7.6, y: 8.9), control2: CGPoint(x: 8.1, y: 9.8))
            combined.addCurve(to: CGPoint(x: 12.6, y: 2.8), control1: CGPoint(x: 8.7, y: 7.1), control2: CGPoint(x: 10.3, y: 4.5))
            combined.closeSubpath()

            switch style {
            case .sFlowFlame:
                // Calligraphic tapered S-wisp negative cutout
                combined.move(to: CGPoint(x: 13.6, y: 9.4))
                combined.addCurve(to: CGPoint(x: 11.4, y: 12.8), control1: CGPoint(x: 11.5, y: 10.2), control2: CGPoint(x: 10.4, y: 11.5))
                combined.addCurve(to: CGPoint(x: 14.7, y: 16.5), control1: CGPoint(x: 12.4, y: 14.0), control2: CGPoint(x: 14.8, y: 14.3))
                combined.addCurve(to: CGPoint(x: 10.3, y: 18.6), control1: CGPoint(x: 14.6, y: 18.1), control2: CGPoint(x: 12.7, y: 19.1))
                combined.addCurve(to: CGPoint(x: 12.6, y: 16.2), control1: CGPoint(x: 11.8, y: 18.1), control2: CGPoint(x: 12.7, y: 17.2))
                combined.addCurve(to: CGPoint(x: 9.5, y: 13.1), control1: CGPoint(x: 12.5, y: 15.1), control2: CGPoint(x: 10.2, y: 14.6))
                combined.addCurve(to: CGPoint(x: 13.6, y: 9.4), control1: CGPoint(x: 8.8, y: 11.5), control2: CGPoint(x: 10.6, y: 9.5))
                combined.closeSubpath()

            case .captureFlame:
                // Pure central hollow-core flame silhouette (no outer corner brackets in menu bar)
                combined.move(to: CGPoint(x: 12.1, y: 10.5))
                combined.addCurve(to: CGPoint(x: 15.6, y: 16.0), control1: CGPoint(x: 12.1, y: 10.5), control2: CGPoint(x: 15.5, y: 13.3))
                combined.addCurve(to: CGPoint(x: 12.0, y: 19.1), control1: CGPoint(x: 15.7, y: 18.0), control2: CGPoint(x: 14.2, y: 19.1))
                combined.addCurve(to: CGPoint(x: 8.4, y: 16.1), control1: CGPoint(x: 9.8, y: 19.1), control2: CGPoint(x: 8.4, y: 18.0))
                combined.addCurve(to: CGPoint(x: 12.1, y: 10.5), control1: CGPoint(x: 8.4, y: 14.0), control2: CGPoint(x: 10.2, y: 12.0))
                combined.closeSubpath()
            }

            ctx.setFillColor(NSColor.labelColor.cgColor)
            ctx.addPath(combined)
            ctx.fillPath(using: .evenOdd)

            ctx.restoreGState()
            return true
        }
        image.isTemplate = true
        return image
    }

    static func appIconImage(
        for theme: AppTheme,
        style: AppLogoStyle = .sFlowFlame,
        size: CGFloat = 128
    ) -> NSImage {
        let imgSize = NSSize(width: size, height: size)
        let image = NSImage(size: imgSize, flipped: true) { rect in
            let scale = rect.width / 64.0
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let spec = iconSpec(for: theme)
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

            ctx.saveGState()
            ctx.scaleBy(x: scale, y: scale)

            // 1. Squircle clip & background gradient
            let squircle = CGPath(roundedRect: CGRect(x: 0, y: 0, width: 64, height: 64), cornerWidth: 15, cornerHeight: 15, transform: nil)
            ctx.addPath(squircle)
            ctx.clip()

            if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: spec.bgStops as CFArray, locations: [0.0, 0.55, 1.0]) {
                ctx.drawLinearGradient(
                    bgGradient,
                    start: CGPoint(x: 10, y: 4),
                    end: CGPoint(x: 54, y: 60),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }

            // 2. Top studio glass sheen
            ctx.saveGState()
            let sheenPath = CGPath(ellipseIn: CGRect(x: -2, y: -10, width: 68, height: 32), transform: nil)
            ctx.addPath(sheenPath)
            ctx.clip()
            let sheenColors: [CGColor] = [
                srgb(0xFFFFFF, alpha: spec.isDarkIcon ? 0.28 : 0.55),
                srgb(0xFFFFFF, alpha: 0.0)
            ]
            if let sheenGradient = CGGradient(colorsSpace: colorSpace, colors: sheenColors as CFArray, locations: [0.0, 1.0]) {
                ctx.drawLinearGradient(
                    sheenGradient,
                    start: CGPoint(x: 32, y: 0),
                    end: CGPoint(x: 32, y: 26),
                    options: []
                )
            }
            ctx.restoreGState()

            // 3. Logo mark body
            switch style {
            case .sFlowFlame:
                drawDualToneFlame(ctx: ctx, spec: spec, colorSpace: colorSpace, innerAlpha: 0.68)

                // Tapered calligraphic S-wisp rising organically inside the flame heart
                let sWisp = makeSWispPath64()
                ctx.saveGState()
                ctx.setFillColor(srgb(0xFFFFFF, alpha: 0.96))
                ctx.addPath(sWisp)
                ctx.fillPath()
                ctx.restoreGState()

            case .captureFlame:
                // Whisper-clean diagonal rounded viewfinder brackets
                ctx.saveGState()
                ctx.setAlpha(spec.isDarkIcon ? 0.72 : 0.42)
                ctx.setStrokeColor(spec.frameStroke)
                ctx.setLineWidth(3.6)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)

                let topLeft = CGMutablePath()
                topLeft.move(to: CGPoint(x: 10.5, y: 23.5))
                topLeft.addLine(to: CGPoint(x: 10.5, y: 15.8))
                topLeft.addCurve(to: CGPoint(x: 15.8, y: 10.5), control1: CGPoint(x: 10.5, y: 12.87), control2: CGPoint(x: 12.87, y: 10.5))
                topLeft.addLine(to: CGPoint(x: 23.5, y: 10.5))
                ctx.addPath(topLeft)
                ctx.strokePath()

                let bottomRight = CGMutablePath()
                bottomRight.move(to: CGPoint(x: 53.5, y: 40.5))
                bottomRight.addLine(to: CGPoint(x: 53.5, y: 48.2))
                bottomRight.addCurve(to: CGPoint(x: 48.2, y: 53.5), control1: CGPoint(x: 53.5, y: 51.13), control2: CGPoint(x: 51.13, y: 53.5))
                bottomRight.addLine(to: CGPoint(x: 40.5, y: 53.5))
                ctx.addPath(bottomRight)
                ctx.strokePath()
                ctx.restoreGState()

                // Centered plump 2-tone living flame scaled cleanly inside brackets
                ctx.saveGState()
                ctx.translateBy(x: 32, y: 32)
                ctx.scaleBy(x: 0.84, y: 0.84)
                ctx.translateBy(x: -32, y: -32)
                drawDualToneFlame(ctx: ctx, spec: spec, colorSpace: colorSpace, innerAlpha: 1.0)
                ctx.restoreGState()
            }

            // 4. Specular inner bevel rim
            let rim = CGPath(roundedRect: CGRect(x: 0.85, y: 0.85, width: 62.3, height: 62.3), cornerWidth: 14.15, cornerHeight: 14.15, transform: nil)
            ctx.addPath(rim)
            ctx.setStrokeColor(spec.rimColor)
            ctx.setLineWidth(spec.rimWidth)
            ctx.strokePath()

            ctx.restoreGState()
            return true
        }
        image.isTemplate = false
        return image
    }

    // MARK: - Shared Dual-Tone Flame Renderer

    private static func drawDualToneFlame(
        ctx: CGContext,
        spec: ThemeIconSpec,
        colorSpace: CGColorSpace,
        innerAlpha: CGFloat
    ) {
        let outerFlame = makeOuterFlamePath64()
        ctx.saveGState()
        ctx.addPath(outerFlame)
        ctx.clip()
        if let outerGradient = CGGradient(colorsSpace: colorSpace, colors: spec.outerFlameStops as CFArray, locations: [0.0, 0.52, 1.0]) {
            ctx.drawLinearGradient(
                outerGradient,
                start: CGPoint(x: 32, y: 9),
                end: CGPoint(x: 32, y: 55),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        ctx.restoreGState()

        let innerFlame = makeInnerFlamePath64()
        ctx.saveGState()
        ctx.setAlpha(innerAlpha)
        ctx.addPath(innerFlame)
        ctx.clip()
        if let innerGradient = CGGradient(colorsSpace: colorSpace, colors: spec.innerFlameStops as CFArray, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                innerGradient,
                start: CGPoint(x: 32, y: 24),
                end: CGPoint(x: 32, y: 53),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        ctx.restoreGState()
    }

    // MARK: - Vector Paths (64x64 Logical Grid)

    private static func makeOuterFlamePath64() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 33.4, y: 9.5))
        p.addCurve(to: CGPoint(x: 49.4, y: 35.6), control1: CGPoint(x: 33.4, y: 9.5), control2: CGPoint(x: 48.2, y: 21.8))
        p.addCurve(to: CGPoint(x: 32.0, y: 54.6), control1: CGPoint(x: 50.3, y: 46.2), control2: CGPoint(x: 42.6, y: 54.6))
        p.addCurve(to: CGPoint(x: 14.2, y: 37.0), control1: CGPoint(x: 21.4, y: 54.6), control2: CGPoint(x: 14.2, y: 46.8))
        p.addCurve(to: CGPoint(x: 20.5, y: 21.1), control1: CGPoint(x: 14.2, y: 30.8), control2: CGPoint(x: 16.9, y: 25.0))
        p.addCurve(to: CGPoint(x: 24.1, y: 28.0), control1: CGPoint(x: 21.0, y: 24.4), control2: CGPoint(x: 22.3, y: 26.8))
        p.addCurve(to: CGPoint(x: 33.4, y: 9.5), control1: CGPoint(x: 23.6, y: 20.2), control2: CGPoint(x: 27.6, y: 13.8))
        p.closeSubpath()
        return p
    }

    private static func makeInnerFlamePath64() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 32.6, y: 25.2))
        p.addCurve(to: CGPoint(x: 42.8, y: 41.6), control1: CGPoint(x: 32.6, y: 25.2), control2: CGPoint(x: 42.4, y: 33.4))
        p.addCurve(to: CGPoint(x: 32.1, y: 52.2), control1: CGPoint(x: 43.1, y: 47.9), control2: CGPoint(x: 38.4, y: 52.2))
        p.addCurve(to: CGPoint(x: 21.6, y: 42.0), control1: CGPoint(x: 25.8, y: 52.2), control2: CGPoint(x: 21.6, y: 48.0))
        p.addCurve(to: CGPoint(x: 32.6, y: 25.2), control1: CGPoint(x: 21.6, y: 35.8), control2: CGPoint(x: 26.8, y: 29.8))
        p.closeSubpath()
        return p
    }

    private static func makeSWispPath64() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 36.6, y: 23.4))
        p.addCurve(to: CGPoint(x: 30.8, y: 32.8), control1: CGPoint(x: 30.8, y: 25.6), control2: CGPoint(x: 28.2, y: 29.2))
        p.addCurve(to: CGPoint(x: 39.8, y: 43.2), control1: CGPoint(x: 33.4, y: 36.2), control2: CGPoint(x: 40.2, y: 37.2))
        p.addCurve(to: CGPoint(x: 26.8, y: 49.4), control1: CGPoint(x: 39.4, y: 47.8), control2: CGPoint(x: 33.8, y: 50.8))
        p.addCurve(to: CGPoint(x: 33.6, y: 42.4), control1: CGPoint(x: 31.2, y: 47.8), control2: CGPoint(x: 33.8, y: 45.4))
        p.addCurve(to: CGPoint(x: 24.8, y: 33.6), control1: CGPoint(x: 33.4, y: 39.2), control2: CGPoint(x: 26.6, y: 37.8))
        p.addCurve(to: CGPoint(x: 36.6, y: 23.4), control1: CGPoint(x: 23.0, y: 29.2), control2: CGPoint(x: 28.2, y: 23.6))
        p.closeSubpath()
        return p
    }

    // MARK: - Six-Theme Material Specifications

    private static func iconSpec(for theme: AppTheme) -> ThemeIconSpec {
        switch theme {
        case .citrusFrost:
            return ThemeIconSpec(
                isDarkIcon: false,
                bgStops: [srgb(0xFFFFFF), srgb(0xFFFDFB), srgb(0xFFF5EE)],
                outerFlameStops: [srgb(0xFF7B29), srgb(0xFF4D14), srgb(0xE02805)],
                innerFlameStops: [srgb(0xFFBE7B), srgb(0xFF8E47)],
                frameStroke: srgb(0xFF5A1F),
                rimColor: srgb(0xEA580C, alpha: 0.14),
                rimWidth: 1.25
            )
        case .appleMonochrome:
            return ThemeIconSpec(
                isDarkIcon: false,
                bgStops: [srgb(0xFFFFFF), srgb(0xFAFAFC), srgb(0xF1F2F6)],
                outerFlameStops: [srgb(0x3A3B42), srgb(0x1F2024), srgb(0x0E0F12)],
                innerFlameStops: [srgb(0xB8BCC6), srgb(0x7A7F8C)],
                frameStroke: srgb(0x1D1D1F),
                rimColor: srgb(0x1D1D1F, alpha: 0.12),
                rimWidth: 1.25
            )
        case .liquidCrystal:
            return ThemeIconSpec(
                isDarkIcon: true,
                bgStops: [srgb(0x6B8D87), srgb(0x334E53), srgb(0x192B32)],
                outerFlameStops: [srgb(0x67E8F9), srgb(0x0EA5E9), srgb(0x0369A1)],
                innerFlameStops: [srgb(0xBAE6FD), srgb(0x38BDF8)],
                frameStroke: srgb(0xE0F2FE),
                rimColor: srgb(0xFFFFFF, alpha: 0.62),
                rimWidth: 1.75
            )
        case .mistFrosted:
            return ThemeIconSpec(
                isDarkIcon: false,
                bgStops: [srgb(0xFFFFFF), srgb(0xF5FAFF), srgb(0xE6F2FF)],
                outerFlameStops: [srgb(0x47AEFF), srgb(0x0A84FF), srgb(0x0056CC)],
                innerFlameStops: [srgb(0xC2E6FF), srgb(0x73C2FF)],
                frameStroke: srgb(0x0A84FF),
                rimColor: srgb(0x0A84FF, alpha: 0.16),
                rimWidth: 1.3
            )
        case .obsidianSmoked:
            return ThemeIconSpec(
                isDarkIcon: true,
                bgStops: [srgb(0x222F44), srgb(0x121A27), srgb(0x090D15)],
                outerFlameStops: [srgb(0x60D5FA), srgb(0x0EA5E9), srgb(0x0369A1)],
                innerFlameStops: [srgb(0xBAE6FD), srgb(0x38BDF8)],
                frameStroke: srgb(0x7DD3FC),
                rimColor: srgb(0x7DD3FC, alpha: 0.30),
                rimWidth: 1.4
            )
        case .sakuraMist:
            return ThemeIconSpec(
                isDarkIcon: false,
                bgStops: [srgb(0xFFFFFF), srgb(0xFFF6FA), srgb(0xFFE6F0)],
                outerFlameStops: [srgb(0xFB98BE), srgb(0xEA5B93), srgb(0xC42E68)],
                innerFlameStops: [srgb(0xFFE0EC), srgb(0xFBA8C8)],
                frameStroke: srgb(0xEA5B93),
                rimColor: srgb(0xE86A98, alpha: 0.20),
                rimWidth: 1.35
            )
        }
    }

    /// Renders a macOS HIG-compliant Dock icon (824/1024 ≈ 80.5% squircle inside a transparent canvas
    /// with Apple's standard subtle bottom drop shadow) backed by a concrete `NSBitmapImageRep` so
    /// `NSApp.dockTile` always renders and updates instantaneously across all 6 themes.
    static func dockIconImage(
        for theme: AppTheme,
        style: AppLogoStyle = .sFlowFlame,
        size: CGFloat = 512
    ) -> NSImage {
        let pixelDim = Int(round(size))
        let contentFraction: CGFloat = 824.0 / 1024.0
        let innerSize = round(size * contentFraction)
        let inset = round((size - innerSize) / 2.0)
        let baseIcon = appIconImage(for: theme, style: style, size: innerSize)

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelDim,
            pixelsHigh: pixelDim,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return baseIcon
        }
        rep.size = NSSize(width: size, height: size)

        NSGraphicsContext.saveGraphicsState()
        if let graphicsContext = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = graphicsContext
            let ctx = graphicsContext.cgContext
            ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
            ctx.saveGState()
            let shadowOffset = CGSize(width: 0, height: -round(size * 0.012))
            let shadowBlur = round(size * 0.024)
            ctx.setShadow(
                offset: shadowOffset,
                blur: shadowBlur,
                color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.24)
            )
            baseIcon.draw(
                in: NSRect(x: inset, y: inset, width: innerSize, height: innerSize),
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )
            ctx.restoreGState()
        }
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: NSSize(width: size, height: size))
        image.addRepresentation(rep)
        image.isTemplate = false
        return image
    }

    private static func srgb(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
        CGColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}
