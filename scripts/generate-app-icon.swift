#!/usr/bin/env swift
import AppKit
import Foundation

// Generates macOS AppIcon.icns (Scheme S3: Citrus Fold colorful macOS icon) using CoreGraphics + iconutil.
// Run from repo root: swift scripts/generate-app-icon.swift

let rootDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let tempIconset = FileManager.default.temporaryDirectory
    .appendingPathComponent("ScreenMind-\(UUID().uuidString).iconset", isDirectory: true)
let outputICNS = rootDir.appendingPathComponent("Resources/Assets/AppIcon.icns")

try FileManager.default.createDirectory(at: tempIconset, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: outputICNS.deletingLastPathComponent(), withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempIconset) }

func renderCitrusIconPNG(pixelSize: Int) -> Data {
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

    // Flip to top-left coordinate system and add macOS icon optical inset (~8.5% margin per Apple HIG)
    let full = CGFloat(pixelSize)
    ctx.translateBy(x: 0, y: full)
    ctx.scaleBy(x: 1, y: -1)

    let inset = full * 0.085
    let drawSide = full - inset * 2
    ctx.translateBy(x: inset, y: inset)
    let scale = drawSide / 64.0
    ctx.scaleBy(x: scale, y: scale)

    // Subtle macOS icon drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -1.8), blur: 3.2, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.24))
    let outerSquircle = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 64, height: 64), xRadius: 14.5, yRadius: 14.5)
    NSColor(srgbRed: 0xEA / 255.0, green: 0x58 / 255.0, blue: 0x0C / 255.0, alpha: 1).setFill()
    outerSquircle.fill()
    ctx.restoreGState()

    // Clip to squircle & draw warm citrus-coral velvet gradient (Scheme S3)
    ctx.saveGState()
    outerSquircle.addClip()
    let bgGrad = NSGradient(colors: [
        NSColor(srgbRed: 0xFB / 255.0, green: 0x92 / 255.0, blue: 0x3C / 255.0, alpha: 1),
        NSColor(srgbRed: 0xEA / 255.0, green: 0x58 / 255.0, blue: 0x0C / 255.0, alpha: 1),
        NSColor(srgbRed: 0xDC / 255.0, green: 0x26 / 255.0, blue: 0x26 / 255.0, alpha: 1)
    ])!
    bgGrad.draw(in: outerSquircle, angle: 45)

    // Specular rim
    let rim = NSBezierPath(roundedRect: NSRect(x: 0.75, y: 0.75, width: 62.5, height: 62.5), xRadius: 13.75, yRadius: 13.75)
    rim.lineWidth = 1.5
    NSColor.white.withAlphaComponent(0.30).setStroke()
    rim.stroke()

    // Back stacked translucent warm-white card
    let backCard = NSBezierPath(roundedRect: NSRect(x: 21, y: 10, width: 32, height: 33.5), xRadius: 6.8, yRadius: 6.8)
    NSColor.white.withAlphaComponent(0.28).setFill()
    backCard.fill()
    backCard.lineWidth = 1.35
    NSColor.white.withAlphaComponent(0.50).setStroke()
    backCard.stroke()

    // Foreground pure white folded card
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
    NSColor.white.setFill()
    page.fill()

    // Dual interior summary bars
    NSColor(srgbRed: 0xEA / 255.0, green: 0x58 / 255.0, blue: 0x0C / 255.0, alpha: 0.92).setFill()
    NSBezierPath(roundedRect: NSRect(x: 17.5, y: 26.5, width: 21, height: 4.2), xRadius: 2.1, yRadius: 2.1).fill()
    NSColor(srgbRed: 0xFE / 255.0, green: 0xD7 / 255.0, blue: 0xAA / 255.0, alpha: 1.0).setFill()
    NSBezierPath(roundedRect: NSRect(x: 17.5, y: 34.5, width: 13.5, height: 4.2), xRadius: 2.1, yRadius: 2.1).fill()

    // Soft fold shadow
    let foldShadow = NSBezierPath()
    foldShadow.move(to: NSPoint(x: 31.5, y: 52))
    foldShadow.line(to: NSPoint(x: 34.5, y: 39))
    foldShadow.line(to: NSPoint(x: 47.5, y: 39))
    foldShadow.line(to: NSPoint(x: 34.5, y: 52))
    foldShadow.close()
    NSColor.black.withAlphaComponent(0.11).setFill()
    foldShadow.fill()

    // Warm light-gold folded corner flap
    let fold = NSBezierPath()
    fold.move(to: NSPoint(x: 34.5, y: 52))
    fold.line(to: NSPoint(x: 34.5, y: 42))
    fold.curve(to: NSPoint(x: 37.5, y: 39), controlPoint1: NSPoint(x: 34.5, y: 40.3), controlPoint2: NSPoint(x: 35.8, y: 39))
    fold.line(to: NSPoint(x: 47.5, y: 39))
    fold.close()
    let foldGrad = NSGradient(colors: [
        NSColor(srgbRed: 0xFE / 255.0, green: 0xF0 / 255.0, blue: 0x8A / 255.0, alpha: 1),
        NSColor(srgbRed: 0xFB / 255.0, green: 0xBF / 255.0, blue: 0x24 / 255.0, alpha: 1)
    ])!
    foldGrad.draw(in: fold, angle: 45)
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
    let data = renderCitrusIconPNG(pixelSize: px)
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
