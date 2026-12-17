#!/usr/bin/env swift
import AppKit
import Foundation

// Generates macOS AppIcon.icns ("S-Flow Flame" / 灵流 S 焰 signature Citrus Frost icon)
// using CoreGraphics + iconutil.
// Run from repo root: swift scripts/generate-app-icon.swift

let rootDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let tempIconset = FileManager.default.temporaryDirectory
    .appendingPathComponent("ScreenMind-\(UUID().uuidString).iconset", isDirectory: true)
let outputICNS = rootDir.appendingPathComponent("Resources/Assets/AppIcon.icns")

try FileManager.default.createDirectory(at: tempIconset, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: outputICNS.deletingLastPathComponent(), withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempIconset) }

func srgb(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
        green: CGFloat((hex >> 8) & 0xFF) / 255.0,
        blue: CGFloat(hex & 0xFF) / 255.0,
        alpha: alpha
    )
}

func renderSFlowFlameIconPNG(pixelSize: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .calibratedRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pixelSize, height: pixelSize)

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    // Flip to top-left coordinate system and add macOS icon optical inset (~8.5% margin per Apple HIG)
    let full = CGFloat(pixelSize)
    ctx.translateBy(x: 0, y: full)
    ctx.scaleBy(x: 1, y: -1)

    let inset = full * 0.085
    let drawSide = full - inset * 2
    ctx.translateBy(x: inset, y: inset)
    let scale = drawSide / 64.0
    ctx.scaleBy(x: scale, y: scale)

    let outerSquircle = CGPath(roundedRect: CGRect(x: 0, y: 0, width: 64, height: 64), cornerWidth: 15, cornerHeight: 15, transform: nil)

    // Subtle Apple HIG macOS icon drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -1.8),
        blur: 3.4,
        color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.22)
    )
    ctx.setFillColor(srgb(0xFFFFFF))
    ctx.addPath(outerSquircle)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle & draw warm pure-white foundation
    ctx.saveGState()
    ctx.addPath(outerSquircle)
    ctx.clip()

    let bgStops: [CGColor] = [srgb(0xFFFFFF), srgb(0xFFFDFB), srgb(0xFFF5EE)]
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgStops as CFArray, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: 10, y: 4),
            end: CGPoint(x: 54, y: 60),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    // Top studio glass sheen
    ctx.saveGState()
    ctx.addPath(CGPath(ellipseIn: CGRect(x: -2, y: -10, width: 68, height: 32), transform: nil))
    ctx.clip()
    let sheenColors: [CGColor] = [srgb(0xFFFFFF, alpha: 0.55), srgb(0xFFFFFF, alpha: 0.0)]
    if let sheenGrad = CGGradient(colorsSpace: colorSpace, colors: sheenColors as CFArray, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(sheenGrad, start: CGPoint(x: 32, y: 0), end: CGPoint(x: 32, y: 26), options: [])
    }
    ctx.restoreGState()

    // Outer sculptural flame body (Citrus Frost signature warm orange-red)
    let outerFlame = CGMutablePath()
    outerFlame.move(to: CGPoint(x: 33.4, y: 9.5))
    outerFlame.addCurve(to: CGPoint(x: 49.4, y: 35.6), control1: CGPoint(x: 33.4, y: 9.5), control2: CGPoint(x: 48.2, y: 21.8))
    outerFlame.addCurve(to: CGPoint(x: 32.0, y: 54.6), control1: CGPoint(x: 50.3, y: 46.2), control2: CGPoint(x: 42.6, y: 54.6))
    outerFlame.addCurve(to: CGPoint(x: 14.2, y: 37.0), control1: CGPoint(x: 21.4, y: 54.6), control2: CGPoint(x: 14.2, y: 46.8))
    outerFlame.addCurve(to: CGPoint(x: 20.5, y: 21.1), control1: CGPoint(x: 14.2, y: 30.8), control2: CGPoint(x: 16.9, y: 25.0))
    outerFlame.addCurve(to: CGPoint(x: 24.1, y: 28.0), control1: CGPoint(x: 21.0, y: 24.4), control2: CGPoint(x: 22.3, y: 26.8))
    outerFlame.addCurve(to: CGPoint(x: 33.4, y: 9.5), control1: CGPoint(x: 23.6, y: 20.2), control2: CGPoint(x: 27.6, y: 13.8))
    outerFlame.closeSubpath()

    ctx.saveGState()
    ctx.addPath(outerFlame)
    ctx.clip()
    let outerStops: [CGColor] = [srgb(0xFF7B29), srgb(0xFF4D14), srgb(0xE02805)]
    if let outerGrad = CGGradient(colorsSpace: colorSpace, colors: outerStops as CFArray, locations: [0.0, 0.52, 1.0]) {
        ctx.drawLinearGradient(
            outerGrad,
            start: CGPoint(x: 32, y: 9),
            end: CGPoint(x: 32, y: 55),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }
    ctx.restoreGState()

    // Inner warm peach flame core
    let innerFlame = CGMutablePath()
    innerFlame.move(to: CGPoint(x: 32.6, y: 25.2))
    innerFlame.addCurve(to: CGPoint(x: 42.8, y: 41.6), control1: CGPoint(x: 32.6, y: 25.2), control2: CGPoint(x: 42.4, y: 33.4))
    innerFlame.addCurve(to: CGPoint(x: 32.1, y: 52.2), control1: CGPoint(x: 43.1, y: 47.9), control2: CGPoint(x: 38.4, y: 52.2))
    innerFlame.addCurve(to: CGPoint(x: 21.6, y: 42.0), control1: CGPoint(x: 25.8, y: 52.2), control2: CGPoint(x: 21.6, y: 48.0))
    innerFlame.addCurve(to: CGPoint(x: 32.6, y: 25.2), control1: CGPoint(x: 21.6, y: 35.8), control2: CGPoint(x: 26.8, y: 29.8))
    innerFlame.closeSubpath()

    ctx.saveGState()
    ctx.setAlpha(0.68)
    ctx.addPath(innerFlame)
    ctx.clip()
    let innerStops: [CGColor] = [srgb(0xFFBE7B), srgb(0xFF8E47)]
    if let innerGrad = CGGradient(colorsSpace: colorSpace, colors: innerStops as CFArray, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            innerGrad,
            start: CGPoint(x: 32, y: 24),
            end: CGPoint(x: 32, y: 53),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }
    ctx.restoreGState()

    // Tapered calligraphic S-wisp rising inside the flame heart
    let sWisp = CGMutablePath()
    sWisp.move(to: CGPoint(x: 36.6, y: 23.4))
    sWisp.addCurve(to: CGPoint(x: 30.8, y: 32.8), control1: CGPoint(x: 30.8, y: 25.6), control2: CGPoint(x: 28.2, y: 29.2))
    sWisp.addCurve(to: CGPoint(x: 39.8, y: 43.2), control1: CGPoint(x: 33.4, y: 36.2), control2: CGPoint(x: 40.2, y: 37.2))
    sWisp.addCurve(to: CGPoint(x: 26.8, y: 49.4), control1: CGPoint(x: 39.4, y: 47.8), control2: CGPoint(x: 33.8, y: 50.8))
    sWisp.addCurve(to: CGPoint(x: 33.6, y: 42.4), control1: CGPoint(x: 31.2, y: 47.8), control2: CGPoint(x: 33.8, y: 45.4))
    sWisp.addCurve(to: CGPoint(x: 24.8, y: 33.6), control1: CGPoint(x: 33.4, y: 39.2), control2: CGPoint(x: 26.6, y: 37.8))
    sWisp.addCurve(to: CGPoint(x: 36.6, y: 23.4), control1: CGPoint(x: 23.0, y: 29.2), control2: CGPoint(x: 28.2, y: 23.6))
    sWisp.closeSubpath()

    ctx.saveGState()
    ctx.setFillColor(srgb(0xFFFFFF, alpha: 0.96))
    ctx.addPath(sWisp)
    ctx.fillPath()
    ctx.restoreGState()

    // Subtle specular rim
    let rim = CGPath(roundedRect: CGRect(x: 0.85, y: 0.85, width: 62.3, height: 62.3), cornerWidth: 14.15, cornerHeight: 14.15, transform: nil)
    ctx.addPath(rim)
    ctx.setStrokeColor(srgb(0xEA580C, alpha: 0.14))
    ctx.setLineWidth(1.25)
    ctx.strokePath()

    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in sizes {
    let data = renderSFlowFlameIconPNG(pixelSize: px)
    try data.write(to: tempIconset.appendingPathComponent(filename))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tempIconset.path, "-o", outputICNS.path]
try proc.run()
proc.waitUntilExit()
guard proc.terminationStatus == 0 else {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(1)
}
print("Generated \(outputICNS.path)")
