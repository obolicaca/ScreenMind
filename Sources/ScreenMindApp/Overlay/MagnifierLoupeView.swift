import AppKit
import CaptureEngine
import ScreenMindCore

/// High-contrast 60fps AppKit pixel magnifier loupe displaying an 11x11 pixel grid,
/// center crosshair, live pixel coordinates, and HEX / RGB readout with `C` copy hint.
@MainActor
final class MagnifierLoupeView: NSView {
    static let loupeSize = NSSize(width: 146, height: 184)

    var patch: MagnifierPatch? {
        didSet { needsDisplay = true }
    }
    var colorFormat: ColorCopyFormat = .hex {
        didSet { needsDisplay = true }
    }
    var palette: ThemePalette = AppTheme.appleMonochrome.palette {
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

        let cardRect = bounds.insetBy(dx: 3, dy: 3)
        let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 11, cornerHeight: 11, transform: nil)

        // Card drop shadow + obsidian surface
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 12, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.34))
        ctx.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 0.94))
        ctx.addPath(cardPath)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.16))
        ctx.setLineWidth(1)
        ctx.addPath(cardPath)
        ctx.strokePath()

        // 11x11 pixel grid area
        let gridSide: CGFloat = 121
        let gridOrigin = CGPoint(x: cardRect.minX + (cardRect.width - gridSide) / 2, y: cardRect.minY + 9)
        let gridRect = CGRect(origin: gridOrigin, size: CGSize(width: gridSide, height: gridSide))
        let cellSide = gridSide / CGFloat(patch.gridSize)

        ctx.saveGState()
        let gridClip = CGPath(roundedRect: gridRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.addPath(gridClip)
        ctx.clip()

        for row in 0..<patch.gridSize {
            for col in 0..<patch.gridSize {
                let sample = patch.pixels[row * patch.gridSize + col]
                let cellRect = CGRect(
                    x: gridRect.minX + CGFloat(col) * cellSide,
                    y: gridRect.minY + CGFloat(row) * cellSide,
                    width: cellSide + 0.25,
                    height: cellSide + 0.25
                )
                ctx.setFillColor(sample.nsColor.cgColor)
                ctx.fill(cellRect)
            }
        }

        // Subtle pixel grid lines
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.14))
        ctx.setLineWidth(0.5)
        for i in 1..<patch.gridSize {
            let offset = CGFloat(i) * cellSide
            ctx.move(to: CGPoint(x: gridRect.minX + offset, y: gridRect.minY))
            ctx.addLine(to: CGPoint(x: gridRect.minX + offset, y: gridRect.maxY))
            ctx.move(to: CGPoint(x: gridRect.minX, y: gridRect.minY + offset))
            ctx.addLine(to: CGPoint(x: gridRect.maxX, y: gridRect.minY + offset))
        }
        ctx.strokePath()

        // Center pixel highlight box
        let centerIdx = patch.gridSize / 2
        let centerCell = CGRect(
            x: gridRect.minX + CGFloat(centerIdx) * cellSide,
            y: gridRect.minY + CGFloat(centerIdx) * cellSide,
            width: cellSide,
            height: cellSide
        )
        let accent = AnnotationRGBA(hex: palette.selectionStrokeHex == 0x1D1D1F ? 0xFFFFFF : palette.selectionStrokeHex)
        ctx.setStrokeColor(accent.cgColor)
        ctx.setLineWidth(1.8)
        ctx.stroke(centerCell)
        ctx.restoreGState()

        // Border around grid
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.22))
        ctx.setLineWidth(1)
        ctx.addPath(gridClip)
        ctx.strokePath()

        // Metadata readout below grid
        let center = patch.centerColor
        let swatchRect = CGRect(x: gridRect.minX, y: gridRect.maxY + 9, width: 11, height: 11)
        ctx.setFillColor(center.nsColor.cgColor)
        ctx.addPath(CGPath(roundedRect: swatchRect, cornerWidth: 3, cornerHeight: 3, transform: nil))
        ctx.fillPath()
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.45))
        ctx.setLineWidth(0.8)
        ctx.addPath(CGPath(roundedRect: swatchRect, cornerWidth: 3, cornerHeight: 3, transform: nil))
        ctx.strokePath()

        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        NSAttributedString(string: center.formatted(as: colorFormat), attributes: valueAttrs)
            .draw(at: CGPoint(x: swatchRect.maxX + 6, y: swatchRect.minY - 1.5))

        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 9.2, weight: .regular),
            .foregroundColor: NSColor.white.withAlphaComponent(0.68)
        ]
        let coordText = "(\(Int(center.pixelPoint.x)), \(Int(center.pixelPoint.y))) · C复制 · Tab切换"
        NSAttributedString(string: coordText, attributes: subAttrs)
            .draw(at: CGPoint(x: gridRect.minX, y: swatchRect.maxY + 5))
    }
}
