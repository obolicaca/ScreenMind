import AppKit
import CaptureEngine
import ScreenMindCore

/// High-contrast 60fps light Apple-minimalist pixel magnifier loupe matching prototype Image 2:
/// Edge-to-edge top pixel zoom grid with subtle gridlines and centered target square,
/// paired with a crisp white 3-row metadata footer (`POS`, `HEX/RGB` swatch, and `C` / `Tab` hint).
@MainActor
final class MagnifierLoupeView: NSView {
    static let loupeSize = NSSize(width: 168, height: 170)

    var patch: MagnifierPatch? {
        didSet { needsDisplay = true }
    }
    var colorFormat: ColorCopyFormat = .hex {
        didSet { needsDisplay = true }
    }
    var palette: ThemePalette = AppTheme.appleMonochrome.palette {
        didSet { needsDisplay = true }
    }
    var language: AppLanguage = .zhHans {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(origin: frameRect.origin, size: Self.loupeSize))
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let patch else { return }

        let cardRect = bounds.insetBy(dx: 4, dy: 4)
        let cardCorner: CGFloat = 10
        let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cardCorner, cornerHeight: cardCorner, transform: nil)

        // 1. Theme-adaptive loupe card with subtle soft elevation
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -3),
            blur: 10,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: palette.isDarkSurface ? 0.32 : 0.16)
        )
        let cardFill = palette.isDarkSurface
            ? NSColor(hex: palette.chromeTintHex, alpha: 0.94).cgColor
            : CGColor(srgbRed: 0.99, green: 0.99, blue: 0.995, alpha: 0.97)
        ctx.setFillColor(cardFill)
        ctx.addPath(cardPath)
        ctx.fillPath()
        ctx.restoreGState()

        // 2. Top edge-to-edge magnified pixel grid clipped cleanly to card corners
        let gridHeight: CGFloat = 92
        let gridRect = CGRect(x: cardRect.minX, y: cardRect.minY, width: cardRect.width, height: gridHeight)

        ctx.saveGState()
        ctx.addPath(cardPath)
        ctx.clip()
        ctx.clip(to: gridRect)

        // Square cells filling full card width, vertically centered on the exact sampled pixel (centerIdx, centerIdx)
        let gridCount = max(1, patch.gridSize)
        let cellSide = cardRect.width / CGFloat(gridCount)
        let centerIdx = gridCount / 2
        let originX = gridRect.minX
        let originY = gridRect.midY - (CGFloat(centerIdx) + 0.5) * cellSide

        for row in 0 ..< gridCount {
            let y = originY + CGFloat(row) * cellSide
            if y + cellSide < gridRect.minY || y > gridRect.maxY { continue }
            for col in 0 ..< gridCount {
                let sample = patch.pixels[row * gridCount + col]
                let cellRect = CGRect(
                    x: originX + CGFloat(col) * cellSide,
                    y: y,
                    width: cellSide + 0.35,
                    height: cellSide + 0.35
                )
                ctx.setFillColor(sample.nsColor.cgColor)
                ctx.fill(cellRect)
            }
        }

        // Subtle crisp pixel grid lines
        ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.08))
        ctx.setLineWidth(0.5)
        for col in 1 ..< gridCount {
            let x = (originX + CGFloat(col) * cellSide).rounded() + 0.5
            ctx.move(to: CGPoint(x: x, y: gridRect.minY))
            ctx.addLine(to: CGPoint(x: x, y: gridRect.maxY))
        }
        for row in 0 ... gridCount {
            let y = (originY + CGFloat(row) * cellSide).rounded() + 0.5
            if y > gridRect.minY && y < gridRect.maxY {
                ctx.move(to: CGPoint(x: gridRect.minX, y: y))
                ctx.addLine(to: CGPoint(x: gridRect.maxX, y: y))
            }
        }
        ctx.strokePath()

        // High-contrast centered target pixel square (white inner halo + crisp dark border)
        let centerCell = CGRect(
            x: originX + CGFloat(centerIdx) * cellSide,
            y: originY + CGFloat(centerIdx) * cellSide,
            width: cellSide,
            height: cellSide
        ).integral

        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.92))
        ctx.setLineWidth(2.6)
        ctx.stroke(centerCell.insetBy(dx: 0.5, dy: 0.5))

        ctx.setStrokeColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 0.95))
        ctx.setLineWidth(1.5)
        ctx.stroke(centerCell)
        ctx.restoreGState()

        // Horizontal divider between pixel viewport and metadata footer
        ctx.setStrokeColor(palette.isDarkSurface ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.16) : CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.08))
        ctx.setLineWidth(1)
        let divY = gridRect.maxY + 0.5
        ctx.move(to: CGPoint(x: cardRect.minX, y: divY))
        ctx.addLine(to: CGPoint(x: cardRect.maxX, y: divY))
        ctx.strokePath()

        // 3. Clean 3-row metadata footer
        let center = patch.centerColor
        let leftX = cardRect.minX + 10
        let rightEdge = cardRect.maxX - 10

        let keyColor = palette.isDarkSurface ? NSColor(hex: palette.textSecondaryHex, alpha: 0.85) : NSColor(calibratedWhite: 0.44, alpha: 1.0)
        let valueColor = palette.isDarkSurface ? NSColor(hex: palette.textPrimaryHex, alpha: 1.0) : NSColor(calibratedWhite: 0.12, alpha: 1.0)
        let hintColor = palette.isDarkSurface ? NSColor(hex: palette.textTertiaryHex, alpha: 0.82) : NSColor(calibratedWhite: 0.54, alpha: 1.0)

        let keyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10.0, weight: .regular),
            .foregroundColor: keyColor
        ]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10.2, weight: .semibold),
            .foregroundColor: valueColor
        ]
        let hintAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.2, weight: .regular),
            .foregroundColor: hintColor
        ]

        // Row 1: POS  |  351, 34
        let row1Y = gridRect.maxY + 8
        NSAttributedString(string: "POS", attributes: keyAttrs)
            .draw(at: CGPoint(x: leftX, y: row1Y))

        let posStr = NSAttributedString(
            string: "\(Int(center.pixelPoint.x)), \(Int(center.pixelPoint.y))",
            attributes: valueAttrs
        )
        let posSize = posStr.size()
        posStr.draw(at: CGPoint(x: rightEdge - posSize.width, y: row1Y))

        // Row 2: HEX / RGB  |  [swatch] #EA580C
        let row2Y = gridRect.maxY + 26
        let formatLabel = colorFormat == .hex ? "HEX" : "RGB"
        NSAttributedString(string: formatLabel, attributes: keyAttrs)
            .draw(at: CGPoint(x: leftX, y: row2Y))

        let rawColorText = center.formatted(as: colorFormat)
        let colorText = colorFormat == .hex
            ? rawColorText
            : rawColorText
                .replacingOccurrences(of: "rgb(", with: "")
                .replacingOccurrences(of: ")", with: "")
                .replacingOccurrences(of: ", ", with: ",")
        let colorAttrStr = NSAttributedString(string: colorText, attributes: valueAttrs)
        let colorTextSize = colorAttrStr.size()
        let colorTextX = rightEdge - colorTextSize.width
        colorAttrStr.draw(at: CGPoint(x: colorTextX, y: row2Y))

        let swatchSize: CGFloat = 10
        let swatchRect = CGRect(
            x: colorTextX - swatchSize - 5,
            y: row2Y + (colorTextSize.height - swatchSize) / 2.0,
            width: swatchSize,
            height: swatchSize
        )
        let swatchPath = CGPath(roundedRect: swatchRect, cornerWidth: 2.8, cornerHeight: 2.8, transform: nil)
        ctx.setFillColor(center.nsColor.cgColor)
        ctx.addPath(swatchPath)
        ctx.fillPath()
        ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.16))
        ctx.setLineWidth(0.75)
        ctx.addPath(swatchPath)
        ctx.strokePath()

        // Row 3: Centered subtle footer hint
        let row3Y = gridRect.maxY + 46
        let hintText = L10n.text("按 C 复制色值 · Tab 切格式", "C to copy · Tab to toggle", language: language)
        let hintStr = NSAttributedString(string: hintText, attributes: hintAttrs)
        let hintSize = hintStr.size()
        hintStr.draw(at: CGPoint(x: cardRect.midX - hintSize.width / 2.0, y: row3Y))

        // Outer crisp 1px border around entire card
        ctx.setStrokeColor(palette.isDarkSurface ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.34) : CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.14))
        ctx.setLineWidth(1)
        ctx.addPath(cardPath)
        ctx.strokePath()
    }
}
