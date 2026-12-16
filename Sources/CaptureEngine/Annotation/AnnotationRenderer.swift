import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ScreenMindCore

/// High-DPI (2x Retina) vector annotation compositor and live canvas renderer.
/// Uses a two-stage compositing pipeline:
/// 1. Original screenshot (`baseImage`) stays 100% untouched on the bottom layer;
/// 2. All blur patches + vector strokes + partial erasers (`CGBlendMode.clear`) render on an isolated transparent layer
///    before compositing onto `baseImage` — guaranteeing partial erasing NEVER damages the underlying screenshot.
public final class AnnotationRenderer: @unchecked Sendable {
    private struct BlurCacheEntry {
        let sourceImage: CGImage
        let blurStyle: MaskBlurStyle
        let roundedRadius: Int
        let blurredImage: CGImage
    }

    private let ciContext: CIContext
    private let cacheLock = NSLock()
    private var blurCache: [BlurCacheEntry] = []
    private static let maxBlurCacheEntries = 4

    public init() {
        self.ciContext = CIContext(options: [.useSoftwareRenderer: false])
    }

    /// Releases cached blurred images (e.g. when a capture/pin session ends).
    public func clearCache() {
        cacheLock.lock()
        blurCache.removeAll()
        cacheLock.unlock()
    }

    /// Renders `baseImage` + all annotations in `document` into a crisp Backing-Scale-accurate `CGImage`.
    /// Output pixel dimensions match `baseImage` (2x Retina natively).
    public func renderComposite(
        baseImage: CGImage,
        logicalSize: CGSize,
        document: AnnotationDocument,
        activeDraft: AnnotationElement? = nil
    ) -> CGImage? {
        let pixelWidth = max(1, baseImage.width)
        let pixelHeight = max(1, baseImage.height)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let ctx = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        // 1. Draw untouched pristine base screenshot
        ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))

        var allElements = document.elements
        if let activeDraft {
            allElements.append(activeDraft)
        }
        guard !allElements.isEmpty else {
            return ctx.makeImage()
        }

        // 2. Render all annotations + partial erasers on an isolated transparent offscreen layer
        if let overlayImage = renderAnnotationOverlayImage(
            baseImage: baseImage,
            logicalSize: logicalSize,
            pixelSize: CGSize(width: pixelWidth, height: pixelHeight),
            elements: allElements
        ) {
            ctx.draw(overlayImage, in: CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        }

        return ctx.makeImage()
    }

    /// Renders only the transparent annotation layer (including frosted blur patches & partial erasers)
    /// for live 60fps overlay display over a base screenshot view.
    public func renderAnnotationOverlayImage(
        baseImage: CGImage,
        logicalSize: CGSize,
        pixelSize: CGSize,
        elements: [AnnotationElement]
    ) -> CGImage? {
        guard !elements.isEmpty else { return nil }
        let pw = max(1, Int(pixelSize.width.rounded()))
        let ph = max(1, Int(pixelSize.height.rounded()))
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let overlayCtx = CGContext(
            data: nil,
            width: pw,
            height: ph,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        let scaleX = CGFloat(pw) / max(1, logicalSize.width)
        let scaleY = CGFloat(ph) / max(1, logicalSize.height)

        // Flip to top-left logical canvas coordinate system (0,0 top-left, Y downward)
        overlayCtx.translateBy(x: 0, y: CGFloat(ph))
        overlayCtx.scaleBy(x: scaleX, y: -scaleY)
        overlayCtx.setAllowsAntialiasing(true)
        overlayCtx.setShouldAntialias(true)

        for element in elements {
            drawElement(
                element,
                in: overlayCtx,
                baseImage: baseImage,
                logicalSize: logicalSize,
                pixelScale: max(scaleX, scaleY)
            )
        }

        return overlayCtx.makeImage()
    }

    // MARK: - Element Drawing (Top-Left Logical Coordinates)

    private func drawElement(
        _ element: AnnotationElement,
        in ctx: CGContext,
        baseImage: CGImage,
        logicalSize: CGSize,
        pixelScale: CGFloat
    ) {
        ctx.saveGState()
        defer { ctx.restoreGState() }

        let strokeColor = element.color.withAlpha(Double(element.opacity)).cgColor

        switch element.payload {
        case let .shape(geometry, fillMode, rawRect):
            let rect = rawRect.standardized
            guard rect.width >= 0.5, rect.height >= 0.5 else { return }
            ctx.setLineWidth(element.lineWidth)
            ctx.setLineJoin(.round)
            ctx.setLineCap(.round)
            if fillMode == .dashedStroke {
                ctx.setLineDash(phase: 0, lengths: [max(6, element.lineWidth * 2.5), max(4, element.lineWidth * 1.6)])
            }
            let path: CGPath = (geometry == .ellipse)
                ? CGPath(ellipseIn: rect, transform: nil)
                : Self.safeRoundedRectPath(rect, desiredCorner: 2)
            ctx.addPath(path)
            if fillMode == .filled {
                ctx.setFillColor(strokeColor)
                ctx.fillPath()
            } else {
                ctx.setStrokeColor(strokeColor)
                ctx.strokePath()
            }

        case let .lineArrow(style, start, end):
            drawLineArrow(style: style, start: start, end: end, width: element.lineWidth, color: strokeColor, in: ctx)

        case let .pen(points):
            guard let first = points.first else { return }
            ctx.setStrokeColor(strokeColor)
            ctx.setLineWidth(element.lineWidth)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.beginPath()
            ctx.move(to: first)
            if points.count == 1 {
                ctx.addLine(to: CGPoint(x: first.x + 0.5, y: first.y + 0.5))
            } else {
                for idx in 1..<points.count {
                    let prev = points[idx - 1]
                    let cur = points[idx]
                    let mid = CGPoint(x: (prev.x + cur.x) / 2, y: (prev.y + cur.y) / 2)
                    ctx.addQuadCurve(to: mid, control: prev)
                }
                if let last = points.last {
                    ctx.addLine(to: last)
                }
            }
            ctx.strokePath()

        case let .highlighter(points):
            guard let first = points.first else { return }
            let hiAlpha = min(0.45, Double(element.opacity) * 0.42)
            ctx.setStrokeColor(element.color.withAlpha(hiAlpha).cgColor)
            ctx.setLineWidth(max(12, element.lineWidth * 3.8))
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.beginPath()
            ctx.move(to: first)
            for p in points.dropFirst() {
                ctx.addLine(to: p)
            }
            ctx.strokePath()

        case let .blur(rawRect, radius, blurStyle, geometry):
            let rect = rawRect.standardized
            guard rect.width >= 2, rect.height >= 2 else { return }
            if let blurred = cachedBlurredImage(
                for: baseImage,
                radius: radius * pixelScale,
                blurStyle: blurStyle
            ) {
                ctx.saveGState()
                let clipPath: CGPath = (geometry == .ellipse)
                    ? CGPath(ellipseIn: rect, transform: nil)
                    : Self.safeRoundedRectPath(rect, desiredCorner: 4)
                ctx.addPath(clipPath)
                ctx.clip()

                // Unflip locally for `ctx.draw(CGImage)` so blurred image aligns 1:1 with underlying screenshot
                ctx.translateBy(x: 0, y: logicalSize.height)
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(blurred, in: CGRect(origin: .zero, size: logicalSize))
                ctx.restoreGState()

                // Subtle frosted-glass specular veil (zero ugly opaque gray blocks)
                if blurStyle == .frostedGaussian {
                    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.06))
                    ctx.addPath(clipPath)
                    ctx.fillPath()
                }
            }

        case let .stepCounter(number, center, radius):
            let circleRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            let luminance = 0.2126 * element.color.red + 0.7152 * element.color.green + 0.0722 * element.color.blue
            let isLightBadge = luminance > 0.62

            ctx.setFillColor(strokeColor)
            ctx.fillEllipse(in: circleRect)
            ctx.setStrokeColor(
                isLightBadge
                    ? CGColor(srgbRed: 0.114, green: 0.114, blue: 0.122, alpha: 0.36)
                    : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.9)
            )
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: circleRect)

            let text = "\(number)"
            let font = NSFont.systemFont(ofSize: radius * 1.15, weight: .bold)
            let digitColor: NSColor = isLightBadge
                ? NSColor(srgbRed: 0.114, green: 0.114, blue: 0.122, alpha: 1.0)
                : NSColor.white
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: digitColor
            ]
            let attrStr = NSAttributedString(string: text, attributes: attrs)
            let size = attrStr.size()
            let drawPoint = CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
            drawAttributedString(attrStr, at: drawPoint, in: ctx)

        case let .text(content, origin, fontSize, textStyle):
            guard !content.isEmpty else { return }
            let attrs = textStyle.attributedAttributes(
                fontSize: fontSize,
                color: element.color,
                opacity: element.opacity,
                includeShadow: true
            )
            let attrStr = NSAttributedString(string: content, attributes: attrs)
            drawAttributedString(attrStr, at: origin, in: ctx)

        case let .partialEraser(points, diameter):
            guard let first = points.first else { return }
            ctx.setBlendMode(.clear)
            ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            ctx.setLineWidth(diameter)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.beginPath()
            ctx.move(to: first)
            if points.count == 1 {
                ctx.addLine(to: CGPoint(x: first.x + 0.5, y: first.y + 0.5))
            } else {
                for p in points.dropFirst() {
                    ctx.addLine(to: p)
                }
            }
            ctx.strokePath()
        }
    }

    private func drawLineArrow(
        style: LineArrowStyle,
        start: CGPoint,
        end: CGPoint,
        width: CGFloat,
        color: CGColor,
        in ctx: CGContext
    ) {
        let angle = atan2(end.y - start.y, end.x - start.x)
        let length = hypot(end.x - start.x, end.y - start.y)
        let headLen = max(10, min(28, width * 3.8))
        let headAngle: CGFloat = .pi / 6.5

        let hasEndArrow = (style == .solidArrow || style == .dashedArrow || style == .doubleArrow)
        let hasStartArrow = (style == .doubleArrow)
        let isDashed = (style == .dashedArrow || style == .dashedLine)

        let shaftStart: CGPoint = hasStartArrow && length > headLen * 2
            ? CGPoint(x: start.x + cos(angle) * (headLen * 0.65), y: start.y + sin(angle) * (headLen * 0.65))
            : start
        let shaftEnd: CGPoint = hasEndArrow && length > headLen * 1.2
            ? CGPoint(x: end.x - cos(angle) * (headLen * 0.65), y: end.y - sin(angle) * (headLen * 0.65))
            : end

        ctx.saveGState()
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        if isDashed {
            ctx.setLineDash(phase: 0, lengths: [max(7, width * 2.6), max(5, width * 1.8)])
        }
        ctx.beginPath()
        ctx.move(to: shaftStart)
        ctx.addLine(to: shaftEnd)
        ctx.strokePath()
        ctx.restoreGState()

        if hasEndArrow {
            fillArrowHead(tip: end, angle: angle, headLen: headLen, headAngle: headAngle, color: color, in: ctx)
        }
        if hasStartArrow {
            fillArrowHead(tip: start, angle: angle + .pi, headLen: headLen, headAngle: headAngle, color: color, in: ctx)
        }
    }

    private func fillArrowHead(
        tip: CGPoint,
        angle: CGFloat,
        headLen: CGFloat,
        headAngle: CGFloat,
        color: CGColor,
        in ctx: CGContext
    ) {
        let p1 = CGPoint(x: tip.x - headLen * cos(angle - headAngle), y: tip.y - headLen * sin(angle - headAngle))
        let p2 = CGPoint(x: tip.x - headLen * cos(angle + headAngle), y: tip.y - headLen * sin(angle + headAngle))
        let notch = CGPoint(x: tip.x - headLen * 0.72 * cos(angle), y: tip.y - headLen * 0.72 * sin(angle))
        ctx.setFillColor(color)
        ctx.beginPath()
        ctx.move(to: tip)
        ctx.addLine(to: p1)
        ctx.addLine(to: notch)
        ctx.addLine(to: p2)
        ctx.closePath()
        ctx.fillPath()
    }

    private func drawAttributedString(_ attrString: NSAttributedString, at origin: CGPoint, in ctx: CGContext) {
        NSGraphicsContext.saveGraphicsState()
        let graphicsContext = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.current = graphicsContext
        attrString.draw(at: origin)
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func safeRoundedRectPath(_ rect: CGRect, desiredCorner: CGFloat) -> CGPath {
        let maxAllowed = min(rect.width, rect.height) / 2.0
        let corner = min(desiredCorner, maxAllowed)
        if corner < 0.5 {
            return CGPath(rect: rect, transform: nil)
        }
        return CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
    }

    private func cachedBlurredImage(
        for baseImage: CGImage,
        radius: CGFloat,
        blurStyle: MaskBlurStyle
    ) -> CGImage? {
        let roundedRadius = Int(radius.rounded())
        cacheLock.lock()
        if let idx = blurCache.firstIndex(where: {
            $0.sourceImage === baseImage &&
            $0.blurStyle == blurStyle &&
            $0.roundedRadius == roundedRadius
        }) {
            let entry = blurCache.remove(at: idx)
            blurCache.append(entry)
            cacheLock.unlock()
            return entry.blurredImage
        }
        cacheLock.unlock()

        let input = CIImage(cgImage: baseImage)
        let extent = input.extent
        let output: CIImage?

        switch blurStyle {
        case .frostedGaussian:
            let clamped = input.clampedToExtent()
            let filter = CIFilter(name: "CIGaussianBlur")
            filter?.setValue(clamped, forKey: kCIInputImageKey)
            filter?.setValue(max(2.0, radius), forKey: kCIInputRadiusKey)
            output = filter?.outputImage?.cropped(to: extent)

        case .pixelMosaic:
            let filter = CIFilter(name: "CIPixellate")
            filter?.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
            filter?.setValue(max(6.0, radius * 0.9), forKey: kCIInputScaleKey)
            output = filter?.outputImage?.cropped(to: extent)
        }

        guard let outputImage = output,
              let rendered = ciContext.createCGImage(outputImage, from: extent) else {
            return nil
        }

        cacheLock.lock()
        // Drop entries referencing a different base image so memory never accumulates across captures.
        blurCache.removeAll { $0.sourceImage !== baseImage }
        blurCache.removeAll { $0.blurStyle == blurStyle && $0.roundedRadius == roundedRadius }
        blurCache.append(BlurCacheEntry(
            sourceImage: baseImage,
            blurStyle: blurStyle,
            roundedRadius: roundedRadius,
            blurredImage: rendered
        ))
        if blurCache.count > Self.maxBlurCacheEntries {
            blurCache.removeFirst(blurCache.count - Self.maxBlurCacheEntries)
        }
        cacheLock.unlock()
        return rendered
    }
}
