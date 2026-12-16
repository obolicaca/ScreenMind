import AppKit
import CoreGraphics
import Foundation
import ScreenMindCore

// MARK: - Color & Palette

public struct AnnotationRGBA: Equatable, Codable, Sendable, Hashable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = min(1, max(0, red))
        self.green = min(1, max(0, green))
        self.blue = min(1, max(0, blue))
        self.alpha = min(1, max(0, alpha))
    }

    public init(hex: UInt32, alpha: Double = 1.0) {
        self.red = Double((hex >> 16) & 0xFF) / 255.0
        self.green = Double((hex >> 8) & 0xFF) / 255.0
        self.blue = Double(hex & 0xFF) / 255.0
        self.alpha = min(1, max(0, alpha))
    }

    public init?(hexString: String) {
        let cleaned = hexString
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else {
            return nil
        }
        self.init(hex: value)
    }

    public var hexString: String {
        let r = Int((red * 255).rounded())
        let g = Int((green * 255).rounded())
        let b = Int((blue * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    public var cgColor: CGColor {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return CGColor(colorSpace: space, components: [red, green, blue, alpha])!
    }

    public var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    public func withAlpha(_ newAlpha: Double) -> AnnotationRGBA {
        AnnotationRGBA(red: red, green: green, blue: blue, alpha: newAlpha)
    }
}

public enum AnnotationPalette {
    /// 5 high-frequency quick colors displayed directly on the secondary property bar.
    public static let quickPresets: [AnnotationRGBA] = [
        AnnotationRGBA(hex: 0xE30000), // Crimson Red
        AnnotationRGBA(hex: 0xEA580C), // Citrus Orange
        AnnotationRGBA(hex: 0xF59E0B), // Amber Yellow
        AnnotationRGBA(hex: 0x248A3D), // Forest Green
        AnnotationRGBA(hex: 0x1D1D1F)  // Obsidian Black
    ]

    /// 18 curated colors displayed inside the color palette popover.
    public static let curatedColors: [AnnotationRGBA] = [
        AnnotationRGBA(hex: 0xE30000),
        AnnotationRGBA(hex: 0xF84840),
        AnnotationRGBA(hex: 0xEA580C),
        AnnotationRGBA(hex: 0xF59E0B),
        AnnotationRGBA(hex: 0xEAB308),
        AnnotationRGBA(hex: 0x84CC16),

        AnnotationRGBA(hex: 0x248A3D),
        AnnotationRGBA(hex: 0x10B981),
        AnnotationRGBA(hex: 0x06B6D4),
        AnnotationRGBA(hex: 0x0EA5E9),
        AnnotationRGBA(hex: 0x2563EB),
        AnnotationRGBA(hex: 0x6366F1),

        AnnotationRGBA(hex: 0x8B5CF6),
        AnnotationRGBA(hex: 0xEC4899),
        AnnotationRGBA(hex: 0x1D1D1F),
        AnnotationRGBA(hex: 0x6E6E73),
        AnnotationRGBA(hex: 0xD1D5DB),
        AnnotationRGBA(hex: 0xFFFFFF)
    ]

    /// Unified obsidian ink color for both partial & whole-object eraser ring cursors.
    public static let eraserInk = AnnotationRGBA(hex: 0x1D1D1F)
}

// MARK: - Tool Subtypes & Style

public enum ShapeGeometry: String, CaseIterable, Codable, Sendable {
    case rectangle
    case ellipse
}

public enum ShapeFillMode: String, CaseIterable, Codable, Sendable {
    case solidStroke
    case dashedStroke
    case filled
}

public enum LineArrowStyle: String, CaseIterable, Codable, Sendable {
    case solidArrow
    case dashedArrow
    case solidLine
    case dashedLine
    case doubleArrow
}

public enum EraserMode: String, CaseIterable, Codable, Sendable {
    case partial
    case wholeObject

    public var displayName: String {
        switch self {
        case .partial: "局部擦除"
        case .wholeObject: "整条擦除"
        }
    }
}

public enum BlurIntensityPreset: String, CaseIterable, Codable, Sendable {
    case light
    case standard
    case strong

    public var displayName: String {
        switch self {
        case .light: "轻度"
        case .standard: "标准"
        case .strong: "强模糊"
        }
    }

    public var radius: CGFloat {
        switch self {
        case .light: 8
        case .standard: 16
        case .strong: 28
        }
    }
}

public enum AnnotationFontFamily: String, CaseIterable, Codable, Sendable, Hashable {
    case system
    case yahei
    case songti
    case heiti
    case kaiti
    case fangsong
    case yuanti
    case helvetica
    case georgia
    case menlo

    public var displayName: String {
        localizedDisplayName(for: .zhHans)
    }

    public func localizedDisplayName(for language: AppLanguage) -> String {
        switch self {
        case .system: L10n.text("系统默认", "System", language: language)
        case .yahei: L10n.text("微软雅黑", "YaHei", language: language)
        case .songti: L10n.text("宋体", "Songti", language: language)
        case .heiti: L10n.text("黑体", "Heiti", language: language)
        case .kaiti: L10n.text("楷体", "Kaiti", language: language)
        case .fangsong: L10n.text("仿宋", "FangSong", language: language)
        case .yuanti: L10n.text("圆体", "Yuanti", language: language)
        case .helvetica: "Helvetica"
        case .georgia: "Georgia"
        case .menlo: L10n.text("Menlo 等宽", "Menlo Mono", language: language)
        }
    }

    /// Preferred macOS font family candidates in priority order.
    public var candidateFamilies: [String] {
        switch self {
        case .system: []
        case .yahei: ["Microsoft YaHei", "PingFang SC", "Hiragino Sans GB"]
        case .songti: ["Songti SC", "STSong", "SimSong"]
        case .heiti: ["Heiti SC", "STHeiti", "Hiragino Sans GB"]
        case .kaiti: ["Kaiti SC", "STKaiti"]
        case .fangsong: ["STFangsong", "Songti SC"]
        case .yuanti: ["Yuanti SC", "Hiragino Maru Gothic ProN"]
        case .helvetica: ["Helvetica Neue", "Helvetica"]
        case .georgia: ["Georgia", "Times New Roman"]
        case .menlo: ["Menlo", "SF Mono", "Courier New"]
        }
    }

    public func resolvedBaseFont(size: CGFloat, preferBold: Bool) -> NSFont {
        if self == .system {
            return NSFont.systemFont(ofSize: size, weight: preferBold ? .bold : .regular)
        }
        for family in candidateFamilies {
            if let font = NSFontManager.shared.font(
                withFamily: family,
                traits: preferBold ? .boldFontMask : [],
                weight: preferBold ? 9 : 5,
                size: size
            ) {
                return font
            }
            if let named = NSFont(name: family, size: size) {
                return preferBold ? NSFontManager.shared.convert(named, toHaveTrait: .boldFontMask) : named
            }
        }
        return NSFont.systemFont(ofSize: size, weight: preferBold ? .bold : .regular)
    }
}

public struct AnnotationTextStyle: Equatable, Codable, Sendable, Hashable {
    public var fontFamily: AnnotationFontFamily
    public var isBold: Bool
    public var isItalic: Bool
    public var isUnderline: Bool

    public init(
        fontFamily: AnnotationFontFamily = .system,
        isBold: Bool = false,
        isItalic: Bool = false,
        isUnderline: Bool = false
    ) {
        self.fontFamily = fontFamily
        self.isBold = isBold
        self.isItalic = isItalic
        self.isUnderline = isUnderline
    }

    /// Builds `NSAttributedString` attributes with genuine + synthetic Bold/Italic/Underline support
    /// so CJK fonts without native oblique or bold faces (e.g. Songti/Kaiti/PingFang/STFangsong) render reliably.
    public func attributedAttributes(
        fontSize: CGFloat,
        color: AnnotationRGBA,
        opacity: CGFloat = 1.0,
        includeShadow: Bool = true
    ) -> [NSAttributedString.Key: Any] {
        var font = fontFamily.resolvedBaseFont(size: fontSize, preferBold: isBold)
        var needsSyntheticBold = false
        if isBold {
            if !font.fontDescriptor.symbolicTraits.contains(.bold) {
                let converted = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
                if converted.fontDescriptor.symbolicTraits.contains(.bold) {
                    font = converted
                } else {
                    needsSyntheticBold = true
                }
            }
        }

        var needsSyntheticItalic = false
        if isItalic {
            let converted = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            if converted.fontDescriptor.symbolicTraits.contains(.italic) {
                font = converted
            } else {
                needsSyntheticItalic = true
            }
        }

        let fgColor = color.withAlpha(Double(opacity)).nsColor
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: fgColor
        ]

        if needsSyntheticBold {
            attrs[.strokeWidth] = NSNumber(value: -3.2)
            attrs[.strokeColor] = fgColor
        }
        if needsSyntheticItalic {
            attrs[.obliqueness] = NSNumber(value: 0.22)
        }
        if isUnderline {
            attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            attrs[.underlineColor] = fgColor
        }
        if includeShadow {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 2
            attrs[.shadow] = shadow
        }

        return attrs
    }
}

public struct AnnotationStyle: Equatable, Codable, Sendable {
    public var color: AnnotationRGBA
    public var opacity: CGFloat
    public var lineWidth: CGFloat
    public var shapeGeometry: ShapeGeometry
    public var shapeFillMode: ShapeFillMode
    public var lineArrowStyle: LineArrowStyle
    public var blurRadius: CGFloat
    public var blurStyle: MaskBlurStyle
    public var blurGeometry: ShapeGeometry
    public var eraserMode: EraserMode
    public var eraserDiameter: CGFloat
    public var fontSize: CGFloat
    public var textStyle: AnnotationTextStyle

    public init(
        color: AnnotationRGBA = AnnotationPalette.quickPresets[0],
        opacity: CGFloat = 1.0,
        lineWidth: CGFloat = 3.0,
        shapeGeometry: ShapeGeometry = .rectangle,
        shapeFillMode: ShapeFillMode = .solidStroke,
        lineArrowStyle: LineArrowStyle = .solidArrow,
        blurRadius: CGFloat = BlurIntensityPreset.standard.radius,
        blurStyle: MaskBlurStyle = .frostedGaussian,
        blurGeometry: ShapeGeometry = .rectangle,
        eraserMode: EraserMode = .partial,
        eraserDiameter: CGFloat = 8.0,
        fontSize: CGFloat = 16.0,
        textStyle: AnnotationTextStyle = AnnotationTextStyle()
    ) {
        self.color = color
        self.opacity = min(1.0, max(0.15, opacity))
        self.lineWidth = min(18.0, max(1.0, lineWidth))
        self.shapeGeometry = shapeGeometry
        self.shapeFillMode = shapeFillMode
        self.lineArrowStyle = lineArrowStyle
        self.blurRadius = min(42.0, max(4.0, blurRadius))
        self.blurStyle = blurStyle
        self.blurGeometry = blurGeometry
        self.eraserMode = eraserMode
        self.eraserDiameter = min(48.0, max(3.0, eraserDiameter))
        self.fontSize = min(72.0, max(10.0, fontSize))
        self.textStyle = textStyle
    }

    /// Resolves a continuous font size to the single closest Step Counter preset (`14`, `18`, or `23`),
    /// deterministically breaking mid-point ties (e.g. default `16pt`) toward medium (`18pt`)
    /// so the `S / M / L` selector never highlights two pills at once.
    public static func nearestStepBadgeFontSize(for fontSize: CGFloat) -> Int {
        let presets = [14, 18, 23]
        var best = 18
        var bestDistance = abs(fontSize - CGFloat(best))
        for pt in presets {
            let distance = abs(fontSize - CGFloat(pt))
            if distance < bestDistance {
                best = pt
                bestDistance = distance
            }
        }
        return best
    }
}

// MARK: - Element Handles & Geometry

public enum ElementHandle: Equatable, Sendable, CaseIterable {
    case topLeft
    case top
    case topRight
    case right
    case bottomRight
    case bottom
    case bottomLeft
    case left
    case lineStart
    case lineEnd
}

public enum AnnotationElementPayload: Equatable, Sendable {
    case shape(geometry: ShapeGeometry, fillMode: ShapeFillMode, rect: CGRect)
    case lineArrow(style: LineArrowStyle, start: CGPoint, end: CGPoint)
    case pen(points: [CGPoint])
    case highlighter(points: [CGPoint])
    case blur(rect: CGRect, radius: CGFloat, blurStyle: MaskBlurStyle, geometry: ShapeGeometry = .rectangle)
    case stepCounter(number: Int, center: CGPoint, radius: CGFloat)
    case text(content: String, origin: CGPoint, fontSize: CGFloat, textStyle: AnnotationTextStyle = AnnotationTextStyle())
    case partialEraser(points: [CGPoint], diameter: CGFloat)
}

/// A single vector annotation or partial-eraser operation in logical top-left-origin canvas coordinates.
public struct AnnotationElement: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var payload: AnnotationElementPayload
    public var color: AnnotationRGBA
    public var opacity: CGFloat
    public var lineWidth: CGFloat

    public init(
        id: UUID = UUID(),
        payload: AnnotationElementPayload,
        color: AnnotationRGBA = AnnotationPalette.quickPresets[0],
        opacity: CGFloat = 1.0,
        lineWidth: CGFloat = 3.0
    ) {
        self.id = id
        self.payload = payload
        self.color = color
        self.opacity = min(1.0, max(0.1, opacity))
        self.lineWidth = min(18.0, max(1.0, lineWidth))
    }

    public var isPartialEraser: Bool {
        if case .partialEraser = payload { return true }
        return false
    }

    /// Whether this element automatically enters transient selection after being drawn (`FR-02.3`).
    public var supportsTransientSelection: Bool {
        switch payload {
        case .shape, .lineArrow, .blur, .stepCounter, .text:
            return true
        case .pen, .highlighter, .partialEraser:
            return false
        }
    }

    /// Bounding rectangle in logical top-left canvas coordinates.
    public var boundingRect: CGRect {
        switch payload {
        case let .shape(_, _, rect), let .blur(rect, _, _, _):
            return rect.standardized
        case let .lineArrow(_, start, end):
            let minX = min(start.x, end.x)
            let minY = min(start.y, end.y)
            return CGRect(x: minX, y: minY, width: abs(end.x - start.x), height: abs(end.y - start.y))
        case let .pen(points), let .highlighter(points):
            return Self.pointsBounds(points)
        case let .partialEraser(points, diameter):
            return Self.pointsBounds(points).insetBy(dx: -diameter / 2, dy: -diameter / 2)
        case let .stepCounter(_, center, radius):
            return CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        case let .text(content, origin, fontSize, textStyle):
            let attrs = textStyle.attributedAttributes(
                fontSize: fontSize,
                color: color,
                opacity: opacity,
                includeShadow: false
            )
            let measured = NSAttributedString(string: content.isEmpty ? " " : content, attributes: attrs).size()
            let estW = max(fontSize * 0.8, ceil(measured.width))
            let estH = max(fontSize * 1.05, ceil(measured.height))
            return CGRect(x: origin.x, y: origin.y, width: estW, height: estH)
        }
    }

    /// Interactive handles shown while this element is selected.
    public var handles: [(ElementHandle, CGPoint)] {
        switch payload {
        case let .shape(_, _, rawRect), let .blur(rawRect, _, _, _):
            let r = rawRect.standardized
            return [
                (.topLeft, CGPoint(x: r.minX, y: r.minY)),
                (.top, CGPoint(x: r.midX, y: r.minY)),
                (.topRight, CGPoint(x: r.maxX, y: r.minY)),
                (.right, CGPoint(x: r.maxX, y: r.midY)),
                (.bottomRight, CGPoint(x: r.maxX, y: r.maxY)),
                (.bottom, CGPoint(x: r.midX, y: r.maxY)),
                (.bottomLeft, CGPoint(x: r.minX, y: r.maxY)),
                (.left, CGPoint(x: r.minX, y: r.midY))
            ]
        case let .lineArrow(_, start, end):
            return [
                (.lineStart, start),
                (.lineEnd, end)
            ]
        default:
            return []
        }
    }

    public func hitTestHandle(at point: CGPoint, tolerance: CGFloat = 8.0) -> ElementHandle? {
        for (handle, pos) in handles {
            if hypot(point.x - pos.x, point.y - pos.y) <= tolerance {
                return handle
            }
        }
        return nil
    }

    public func hitTest(point: CGPoint, tolerance: CGFloat = 7.0) -> Bool {
        switch payload {
        case let .shape(geometry, fillMode, rawRect):
            let r = rawRect.standardized
            let pad = max(tolerance, lineWidth / 2 + 4)
            guard r.insetBy(dx: -pad, dy: -pad).contains(point) else { return false }
            if fillMode == .filled {
                return geometry == .ellipse ? Self.pointInEllipse(point, rect: r.insetBy(dx: -pad, dy: -pad)) : true
            }
            if geometry == .ellipse {
                let outer = Self.pointInEllipse(point, rect: r.insetBy(dx: -pad, dy: -pad))
                let innerRect = r.insetBy(dx: pad, dy: pad)
                let inner = (innerRect.width > 0 && innerRect.height > 0) && Self.pointInEllipse(point, rect: innerRect)
                return outer && !inner
            } else {
                let inner = r.insetBy(dx: pad, dy: pad)
                return inner.width <= 0 || inner.height <= 0 || !inner.contains(point)
            }

        case let .blur(rawRect, _, _, geometry):
            let expanded = rawRect.standardized.insetBy(dx: -4, dy: -4)
            return geometry == .ellipse ? Self.pointInEllipse(point, rect: expanded) : expanded.contains(point)

        case let .lineArrow(_, start, end):
            let threshold = max(tolerance, lineWidth / 2 + 5)
            return Self.distanceFromPoint(point, toSegmentStart: start, end: end) <= threshold

        case let .pen(points):
            return Self.hitTestPolyline(point: point, points: points, threshold: max(tolerance, lineWidth / 2 + 4))

        case let .highlighter(points):
            return Self.hitTestPolyline(point: point, points: points, threshold: max(tolerance, lineWidth * 2.2))

        case let .stepCounter(_, center, radius):
            return hypot(point.x - center.x, point.y - center.y) <= radius + tolerance

        case .text:
            return boundingRect.insetBy(dx: -4, dy: -4).contains(point)

        case .partialEraser:
            return false
        }
    }

    public func translated(by delta: CGSize) -> AnnotationElement {
        var copy = self
        switch payload {
        case let .shape(geometry, fillMode, rect):
            copy.payload = .shape(geometry: geometry, fillMode: fillMode, rect: rect.offsetBy(dx: delta.width, dy: delta.height))
        case let .lineArrow(style, start, end):
            copy.payload = .lineArrow(
                style: style,
                start: CGPoint(x: start.x + delta.width, y: start.y + delta.height),
                end: CGPoint(x: end.x + delta.width, y: end.y + delta.height)
            )
        case let .pen(points):
            copy.payload = .pen(points: points.map { CGPoint(x: $0.x + delta.width, y: $0.y + delta.height) })
        case let .highlighter(points):
            copy.payload = .highlighter(points: points.map { CGPoint(x: $0.x + delta.width, y: $0.y + delta.height) })
        case let .blur(rect, radius, blurStyle, geometry):
            copy.payload = .blur(rect: rect.offsetBy(dx: delta.width, dy: delta.height), radius: radius, blurStyle: blurStyle, geometry: geometry)
        case let .stepCounter(number, center, radius):
            copy.payload = .stepCounter(
                number: number,
                center: CGPoint(x: center.x + delta.width, y: center.y + delta.height),
                radius: radius
            )
        case let .text(content, origin, fontSize, textStyle):
            copy.payload = .text(
                content: content,
                origin: CGPoint(x: origin.x + delta.width, y: origin.y + delta.height),
                fontSize: fontSize,
                textStyle: textStyle
            )
        case let .partialEraser(points, diameter):
            copy.payload = .partialEraser(
                points: points.map { CGPoint(x: $0.x + delta.width, y: $0.y + delta.height) },
                diameter: diameter
            )
        }
        return copy
    }

    public func updatingHandle(_ handle: ElementHandle, to point: CGPoint) -> AnnotationElement {
        var copy = self
        switch payload {
        case let .shape(geometry, fillMode, rawRect):
            copy.payload = .shape(geometry: geometry, fillMode: fillMode, rect: Self.resizeRect(rawRect.standardized, handle: handle, to: point))
        case let .blur(rawRect, radius, blurStyle, geometry):
            copy.payload = .blur(rect: Self.resizeRect(rawRect.standardized, handle: handle, to: point), radius: radius, blurStyle: blurStyle, geometry: geometry)
        case let .lineArrow(style, start, end):
            if handle == .lineStart {
                copy.payload = .lineArrow(style: style, start: point, end: end)
            } else if handle == .lineEnd {
                copy.payload = .lineArrow(style: style, start: start, end: point)
            }
        default:
            break
        }
        return copy
    }

    // MARK: - Geometry Helpers

    private static func pointsBounds(_ points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .zero }
        var minX = first.x
        var maxX = first.x
        var minY = first.y
        var maxY = first.y
        for p in points.dropFirst() {
            minX = min(minX, p.x)
            maxX = max(maxX, p.x)
            minY = min(minY, p.y)
            maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private static func pointInEllipse(_ p: CGPoint, rect: CGRect) -> Bool {
        let rx = rect.width / 2
        let ry = rect.height / 2
        guard rx > 0, ry > 0 else { return false }
        let dx = (p.x - rect.midX) / rx
        let dy = (p.y - rect.midY) / ry
        return (dx * dx + dy * dy) <= 1.0
    }

    private static func hitTestPolyline(point: CGPoint, points: [CGPoint], threshold: CGFloat) -> Bool {
        guard let first = points.first else { return false }
        if points.count == 1 {
            return hypot(point.x - first.x, point.y - first.y) <= threshold
        }
        for index in 0..<(points.count - 1) {
            if distanceFromPoint(point, toSegmentStart: points[index], end: points[index + 1]) <= threshold {
                return true
            }
        }
        return false
    }

    private static func distanceFromPoint(_ p: CGPoint, toSegmentStart a: CGPoint, end b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        guard lenSq > 0.0001 else {
            return hypot(p.x - a.x, p.y - a.y)
        }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let projX = a.x + t * dx
        let projY = a.y + t * dy
        return hypot(p.x - projX, p.y - projY)
    }

    private static func resizeRect(_ r: CGRect, handle: ElementHandle, to p: CGPoint) -> CGRect {
        var minX = r.minX
        var maxX = r.maxX
        var minY = r.minY
        var maxY = r.maxY

        switch handle {
        case .topLeft:
            minX = p.x; minY = p.y
        case .top:
            minY = p.y
        case .topRight:
            maxX = p.x; minY = p.y
        case .right:
            maxX = p.x
        case .bottomRight:
            maxX = p.x; maxY = p.y
        case .bottom:
            maxY = p.y
        case .bottomLeft:
            minX = p.x; maxY = p.y
        case .left:
            minX = p.x
        case .lineStart, .lineEnd:
            break
        }

        let normMinX = min(minX, maxX)
        let normMaxX = max(minX, maxX)
        let normMinY = min(minY, maxY)
        let normMaxY = max(minY, maxY)
        return CGRect(
            x: normMinX,
            y: normMinY,
            width: max(8, normMaxX - normMinX),
            height: max(8, normMaxY - normMinY)
        )
    }
}
