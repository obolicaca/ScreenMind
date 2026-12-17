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

/// Programmatic vector renderer for ScreenMind's locked brand icons:
/// - Menu Bar 18pt template glyph (double-layer folded card + dual bars + solid corner fold)
/// - Apple Monochrome Light App Icon (G1: Obsidian dark squircle + white layered folded card)
/// - Citrus Frost App Icon (S3: Warm citrus coral gradient squircle + white layered folded card)
/// - Liquid Glass & Frosted Series App Icon (G2: Ice crystal teal/sky squircle + frosted glass folded card)
@MainActor
enum BrandIcons {
    static func menuBarTemplateImage() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: true) { rect in
            let scale = rect.width / 24.0
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            ctx.scaleBy(x: scale, y: scale)

            NSColor.labelColor.setStroke()
            NSColor.labelColor.setFill()

            // Back stacked card top-right bracket
            let backPath = NSBezierPath()
            backPath.lineWidth = 1.65
            backPath.lineCapStyle = .round
            backPath.lineJoinStyle = .round
            backPath.move(to: NSPoint(x: 9.0, y: 4.8))
            backPath.line(to: NSPoint(x: 9.0, y: 4.2))
            backPath.curve(to: NSPoint(x: 10.8, y: 2.5), controlPoint1: NSPoint(x: 9.0, y: 3.2), controlPoint2: NSPoint(x: 9.8, y: 2.5))
            backPath.line(to: NSPoint(x: 18.4, y: 2.5))
            backPath.curve(to: NSPoint(x: 20.2, y: 4.3), controlPoint1: NSPoint(x: 19.4, y: 2.5), controlPoint2: NSPoint(x: 20.2, y: 3.3))
            backPath.line(to: NSPoint(x: 20.2, y: 11.9))
            backPath.curve(to: NSPoint(x: 18.4, y: 13.7), controlPoint1: NSPoint(x: 20.2, y: 12.9), controlPoint2: NSPoint(x: 19.4, y: 13.7))
            backPath.line(to: NSPoint(x: 17.9, y: 13.7))
            NSColor.labelColor.withAlphaComponent(0.75).setStroke()
            backPath.stroke()

            // Front folded card outline
            let frontPath = NSBezierPath()
            frontPath.lineWidth = 1.85
            frontPath.lineJoinStyle = .round
            frontPath.move(to: NSPoint(x: 5.8, y: 5.8))
            frontPath.line(to: NSPoint(x: 15.2, y: 5.8))
            frontPath.curve(to: NSPoint(x: 17.4, y: 8.0), controlPoint1: NSPoint(x: 16.4, y: 5.8), controlPoint2: NSPoint(x: 17.4, y: 6.8))
            frontPath.line(to: NSPoint(x: 17.4, y: 14.8))
            frontPath.line(to: NSPoint(x: 11.8, y: 20.4))
            frontPath.line(to: NSPoint(x: 5.8, y: 20.4))
            frontPath.curve(to: NSPoint(x: 3.6, y: 18.2), controlPoint1: NSPoint(x: 4.6, y: 20.4), controlPoint2: NSPoint(x: 3.6, y: 19.4))
            frontPath.line(to: NSPoint(x: 3.6, y: 8.0))
            frontPath.curve(to: NSPoint(x: 5.8, y: 5.8), controlPoint1: NSPoint(x: 3.6, y: 6.8), controlPoint2: NSPoint(x: 4.6, y: 5.8))
            frontPath.close()
            NSColor.labelColor.setStroke()
            frontPath.stroke()

            // Dual crisp interior content bars
            let bar1 = NSBezierPath(roundedRect: NSRect(x: 6.5, y: 9.0, width: 7.8, height: 2.0), xRadius: 1.0, yRadius: 1.0)
            bar1.fill()

            let bar2 = NSBezierPath(roundedRect: NSRect(x: 6.5, y: 12.6, width: 4.8, height: 1.9), xRadius: 0.95, yRadius: 0.95)
            NSColor.labelColor.withAlphaComponent(0.84).setFill()
            bar2.fill()

            // Solid filled folded corner triangle
            let fold = NSBezierPath()
            fold.move(to: NSPoint(x: 11.6, y: 20.2))
            fold.line(to: NSPoint(x: 11.6, y: 15.8))
            fold.curve(to: NSPoint(x: 12.8, y: 14.6), controlPoint1: NSPoint(x: 11.6, y: 15.1), controlPoint2: NSPoint(x: 12.1, y: 14.6))
            fold.line(to: NSPoint(x: 17.2, y: 14.6))
            fold.close()
            NSColor.labelColor.setFill()
            fold.fill()

            ctx.restoreGState()
            return true
        }
        image.isTemplate = true
        return image
    }

    static func appIconImage(for theme: AppTheme, size: CGFloat = 128) -> NSImage {
        let imgSize = NSSize(width: size, height: size)
        let image = NSImage(size: imgSize, flipped: true) { rect in
            let scale = rect.width / 64.0
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            ctx.scaleBy(x: scale, y: scale)

            // 1. Squircle background gradient
            let bgPath = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 64, height: 64), xRadius: 15, yRadius: 15)
            bgPath.addClip()

            let bgColors: [NSColor] = switch theme {
            case .appleMonochrome:
                [NSColor(srgbRed: 0x2C / 255.0, green: 0x2C / 255.0, blue: 0x32 / 255.0, alpha: 1),
                 NSColor(srgbRed: 0x11 / 255.0, green: 0x11 / 255.0, blue: 0x15 / 255.0, alpha: 1)]
            case .citrusFrost:
                [NSColor(srgbRed: 0xFB / 255.0, green: 0x92 / 255.0, blue: 0x3C / 255.0, alpha: 1),
                 NSColor(srgbRed: 0xEA / 255.0, green: 0x58 / 255.0, blue: 0x0C / 255.0, alpha: 1),
                 NSColor(srgbRed: 0xDC / 255.0, green: 0x26 / 255.0, blue: 0x26 / 255.0, alpha: 1)]
            case .liquidCrystal:
                [NSColor(srgbRed: 0x7A / 255.0, green: 0x9A / 255.0, blue: 0x92 / 255.0, alpha: 1),
                 NSColor(srgbRed: 0x3A / 255.0, green: 0x56 / 255.0, blue: 0x59 / 255.0, alpha: 1),
                 NSColor(srgbRed: 0x1F / 255.0, green: 0x33 / 255.0, blue: 0x3B / 255.0, alpha: 1)]
            case .mistFrosted:
                [NSColor(srgbRed: 0x60 / 255.0, green: 0xA5 / 255.0, blue: 0xFA / 255.0, alpha: 1),
                 NSColor(srgbRed: 0x0A / 255.0, green: 0x84 / 255.0, blue: 0xFF / 255.0, alpha: 1),
                 NSColor(srgbRed: 0x03 / 255.0, green: 0x69 / 255.0, blue: 0xA1 / 255.0, alpha: 1)]
            case .obsidianSmoked:
                [NSColor(srgbRed: 0x24 / 255.0, green: 0x34 / 255.0, blue: 0x4C / 255.0, alpha: 1),
                 NSColor(srgbRed: 0x13 / 255.0, green: 0x1C / 255.0, blue: 0x2A / 255.0, alpha: 1),
                 NSColor(srgbRed: 0x0B / 255.0, green: 0x11 / 255.0, blue: 0x1B / 255.0, alpha: 1)]
            case .sakuraMist:
                [NSColor(srgbRed: 0xFF / 255.0, green: 0xC4 / 255.0, blue: 0xDA / 255.0, alpha: 1),
                 NSColor(srgbRed: 0xF2 / 255.0, green: 0x8B / 255.0, blue: 0xB0 / 255.0, alpha: 1),
                 NSColor(srgbRed: 0xDF / 255.0, green: 0x67 / 255.0, blue: 0x95 / 255.0, alpha: 1)]
            }
            if let gradient = NSGradient(colors: bgColors) {
                gradient.draw(in: bgPath, angle: 45)
            }

            // Inner specular rim
            let rim = NSBezierPath(roundedRect: NSRect(x: 0.75, y: 0.75, width: 62.5, height: 62.5), xRadius: 14.25, yRadius: 14.25)
            rim.lineWidth = theme == .liquidCrystal ? 1.85 : 1.5
            let rimAlpha: CGFloat = switch theme {
            case .liquidCrystal: 0.62
            case .mistFrosted: 0.44
            case .sakuraMist: 0.56
            case .obsidianSmoked: 0.34
            case .citrusFrost: 0.28
            case .appleMonochrome: 0.16
            }
            NSColor.white.withAlphaComponent(rimAlpha).setStroke()
            rim.stroke()

            // 2. Back stacked translucent card
            let backCard = NSBezierPath(roundedRect: NSRect(x: 21, y: 10, width: 32, height: 33.5), xRadius: 6.8, yRadius: 6.8)
            NSColor.white.withAlphaComponent(theme.isGlass ? 0.24 : (theme == .citrusFrost ? 0.25 : 0.16)).setFill()
            backCard.fill()
            backCard.lineWidth = 1.35
            NSColor.white.withAlphaComponent(theme.isGlass ? 0.56 : (theme == .citrusFrost ? 0.46 : 0.34)).setStroke()
            backCard.stroke()

            // 3. Foreground folded sheet
            let page = NSBezierPath()
            page.move(to: NSPoint(x: 16.5, y: 17))
            page.line(to: NSPoint(x: 42, y: 17))
            page.curve(to: NSPoint(x: 47.5, y: 22.5), controlPoint1: NSPoint(x: 45, y: 17), controlPoint2: NSPoint(x: 47.5, y: 19.5))
            page.line(to: NSPoint(x: 47.5, y: 39))
            page.line(to: NSPoint(x: 34.5, y: 52))
            page.line(to: NSPoint(x: 16.5, y: 52))
            page.curve(to: NSPoint(x: 11, y: 46.5), controlPoint1: NSPoint(x: 13.5, y: 52), controlPoint2: NSPoint(x: 11, y: 49.5))
            page.line(to: NSPoint(x: 11, y: 22.5))
            page.curve(to: NSPoint(x: 16.5, y: 17), controlPoint1: NSPoint(x: 11, y: 19.5), controlPoint2: NSPoint(x: 13.5, y: 17))
            page.close()
            if theme == .liquidCrystal {
                NSColor(srgbRed: 0xF6 / 255.0, green: 0xFB / 255.0, blue: 0xF8 / 255.0, alpha: 0.94).setFill()
            } else {
                NSColor.white.setFill()
            }
            page.fill()

            // 4. Interior details
            switch theme {
            case .appleMonochrome:
                let dotOpacities: [CGFloat] = [0.28, 0.20, 0.14]
                for (idx, alpha) in dotOpacities.enumerated() {
                    let cx = 17.0 + CGFloat(idx) * 5.0
                    let dot = NSBezierPath(ovalIn: NSRect(x: cx - 1.6, y: 23 - 1.6, width: 3.2, height: 3.2))
                    NSColor(srgbRed: 0x1D / 255.0, green: 0x1D / 255.0, blue: 0x1F / 255.0, alpha: alpha).setFill()
                    dot.fill()
                }
                let sep = NSBezierPath()
                sep.move(to: NSPoint(x: 11, y: 27.5))
                sep.line(to: NSPoint(x: 47.5, y: 27.5))
                sep.lineWidth = 1.1
                NSColor.black.withAlphaComponent(0.08).setStroke()
                sep.stroke()

                NSColor(srgbRed: 0x1D / 255.0, green: 0x1D / 255.0, blue: 0x1F / 255.0, alpha: 0.74).setFill()
                NSBezierPath(roundedRect: NSRect(x: 17, y: 32, width: 21, height: 3.3), xRadius: 1.65, yRadius: 1.65).fill()
                NSColor(srgbRed: 0x1D / 255.0, green: 0x1D / 255.0, blue: 0x1F / 255.0, alpha: 0.26).setFill()
                NSBezierPath(roundedRect: NSRect(x: 17, y: 38.5, width: 13, height: 3.3), xRadius: 1.65, yRadius: 1.65).fill()

            case .citrusFrost:
                NSColor(srgbRed: 0xEA / 255.0, green: 0x58 / 255.0, blue: 0x0C / 255.0, alpha: 0.90).setFill()
                NSBezierPath(roundedRect: NSRect(x: 17.5, y: 26.5, width: 21, height: 4.2), xRadius: 2.1, yRadius: 2.1).fill()
                NSColor(srgbRed: 0xFE / 255.0, green: 0xD7 / 255.0, blue: 0xAA / 255.0, alpha: 1.0).setFill()
                NSBezierPath(roundedRect: NSRect(x: 17.5, y: 34.5, width: 13.5, height: 4.2), xRadius: 2.1, yRadius: 2.1).fill()

            case .liquidCrystal, .mistFrosted, .obsidianSmoked:
                // G2 Ice Crystal interior: sky-blue crystalline bar + soft glacier bar
                NSColor(srgbRed: 0x02 / 255.0, green: 0x84 / 255.0, blue: 0xC7 / 255.0, alpha: 0.88).setFill()
                NSBezierPath(roundedRect: NSRect(x: 17.5, y: 26.5, width: 21, height: 4.0), xRadius: 2.0, yRadius: 2.0).fill()
                NSColor(srgbRed: 0x7D / 255.0, green: 0xD3 / 255.0, blue: 0xFC / 255.0, alpha: 0.92).setFill()
                NSBezierPath(roundedRect: NSRect(x: 17.5, y: 34.5, width: 13.5, height: 4.0), xRadius: 2.0, yRadius: 2.0).fill()

            case .sakuraMist:
                // G3 Sakura Fold interior: clean sakura-rose bar + soft petal blush bar
                NSColor(srgbRed: 0xC8 / 255.0, green: 0x46 / 255.0, blue: 0x76 / 255.0, alpha: 0.88).setFill()
                NSBezierPath(roundedRect: NSRect(x: 17.5, y: 26.5, width: 21, height: 4.0), xRadius: 2.0, yRadius: 2.0).fill()
                NSColor(srgbRed: 0xF2 / 255.0, green: 0x8B / 255.0, blue: 0xB0 / 255.0, alpha: 0.92).setFill()
                NSBezierPath(roundedRect: NSRect(x: 17.5, y: 34.5, width: 13.5, height: 4.0), xRadius: 2.0, yRadius: 2.0).fill()
            }

            // 5. Fold shadow + corner flap
            let shadow = NSBezierPath()
            shadow.move(to: NSPoint(x: 31.5, y: 52))
            shadow.line(to: NSPoint(x: 34.5, y: 39))
            shadow.line(to: NSPoint(x: 47.5, y: 39))
            shadow.line(to: NSPoint(x: 34.5, y: 52))
            shadow.close()
            NSColor.black.withAlphaComponent(0.11).setFill()
            shadow.fill()

            let fold = NSBezierPath()
            fold.move(to: NSPoint(x: 34.5, y: 52))
            fold.line(to: NSPoint(x: 34.5, y: 42))
            fold.curve(to: NSPoint(x: 37.5, y: 39), controlPoint1: NSPoint(x: 34.5, y: 40.3), controlPoint2: NSPoint(x: 35.8, y: 39))
            fold.line(to: NSPoint(x: 47.5, y: 39))
            fold.close()

            switch theme {
            case .citrusFrost:
                let foldGrad = NSGradient(colors: [
                    NSColor(srgbRed: 0xFE / 255.0, green: 0xF0 / 255.0, blue: 0x8A / 255.0, alpha: 1),
                    NSColor(srgbRed: 0xFB / 255.0, green: 0xBF / 255.0, blue: 0x24 / 255.0, alpha: 1)
                ])
                foldGrad?.draw(in: fold, angle: 45)
            case .liquidCrystal, .mistFrosted, .obsidianSmoked:
                let foldGrad = NSGradient(colors: [
                    NSColor(srgbRed: 0xBA / 255.0, green: 0xE6 / 255.0, blue: 0xFD / 255.0, alpha: 1),
                    NSColor(srgbRed: 0x38 / 255.0, green: 0xBD / 255.0, blue: 0xF8 / 255.0, alpha: 1)
                ])
                foldGrad?.draw(in: fold, angle: 45)
            case .sakuraMist:
                let foldGrad = NSGradient(colors: [
                    NSColor(srgbRed: 0xFF / 255.0, green: 0xDF / 255.0, blue: 0xEB / 255.0, alpha: 1),
                    NSColor(srgbRed: 0xF2 / 255.0, green: 0x8B / 255.0, blue: 0xB0 / 255.0, alpha: 1)
                ])
                foldGrad?.draw(in: fold, angle: 45)
            case .appleMonochrome:
                NSColor(srgbRed: 0x1D / 255.0, green: 0x1D / 255.0, blue: 0x1F / 255.0, alpha: 1.0).setFill()
                fold.fill()
            }

            ctx.restoreGState()
            return true
        }
        image.isTemplate = false
        return image
    }
}
