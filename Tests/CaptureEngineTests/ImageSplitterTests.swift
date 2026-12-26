import CaptureEngine
import CoreGraphics
import Foundation
import Testing

@Suite("CaptureEngine ImageSplitter & Transform")
struct ImageSplitterTests {
    private func makeTestImageWithBlankSeam(width: Int, height: Int, blankSeamY: Int) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        // Paint high-contrast dark text-like stripes everywhere except a 12px blank band around blankSeamY (top-left coords)
        ctx.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.15, alpha: 1))
        for y in stride(from: 4, to: height - 4, by: 6) {
            if abs(y - blankSeamY) <= 6 { continue }
            let cgY = height - y - 3
            ctx.fill(CGRect(x: 16, y: cgY, width: width - 32, height: 3))
        }
        return ctx.makeImage()!
    }

    @Test("Computes vertical, horizontal, grid, exact, and overlap split plans accurately")
    func splitPlanModesAndOverlap() {
        let img = makeTestImageWithBlankSeam(width: 400, height: 300, blankSeamY: 150)

        // Vertical equal (2 columns) with 20px overlap
        let vPlan = ImageSplitter.computePlan(
            for: img,
            spec: ImageSplitSpec(direction: .vertical, splitType: .equal, overlapPx: 20, pieceCount: 2)
        )
        #expect(vPlan.verticalCuts == [200])
        #expect(vPlan.tiles.count == 2)
        #expect(vPlan.tiles[0].pixelRect == CGRect(x: 0, y: 0, width: 210, height: 300))
        #expect(vPlan.tiles[1].pixelRect == CGRect(x: 190, y: 0, width: 210, height: 300))

        // Grid 2x2 -> 4 tiles
        let gPlan = ImageSplitter.computePlan(
            for: img,
            spec: ImageSplitSpec(direction: .grid, overlapPx: 0, gridRows: 2, gridCols: 2)
        )
        #expect(gPlan.tiles.count == 4)
        #expect(gPlan.verticalCuts == [200])
        #expect(gPlan.horizontalCuts == [150])

        // Exact pixel split (100px per slice on 300px height -> 3 tiles)
        let ePlan = ImageSplitter.computePlan(
            for: img,
            spec: ImageSplitSpec(direction: .horizontal, splitType: .exact, overlapPx: 0, exactSize: 100, exactUnit: .pixels)
        )
        #expect(ePlan.horizontalCuts == [100, 200])
        #expect(ePlan.tiles.count == 3)
    }

    @Test("Smart split snaps cut line into blank margin instead of slicing through dark text")
    func smartSplitSnapsToBlankSeam() {
        let img = makeTestImageWithBlankSeam(width: 320, height: 400, blankSeamY: 218)
        let plan = ImageSplitter.computePlan(
            for: img,
            spec: ImageSplitSpec(direction: .horizontal, splitType: .smart, overlapPx: 0, pieceCount: 2)
        )
        #expect(plan.horizontalCuts.count == 1)
        let cut = plan.horizontalCuts[0]
        #expect(abs(cut - 218) <= 6)
    }

    @Test("Crops tiles, generates valid multi-page PDF, and rotates/crops cleanly")
    func cropPdfAndTransform() {
        let img = makeTestImageWithBlankSeam(width: 300, height: 200, blankSeamY: 100)
        let plan = ImageSplitter.computePlan(
            for: img,
            spec: ImageSplitSpec(direction: .grid, overlapPx: 0, gridRows: 2, gridCols: 2)
        )
        let tiles = ImageSplitter.cropTiles(from: img, plan: plan)
        #expect(tiles.count == 4)
        #expect(tiles[0].width == 150 && tiles[0].height == 100)

        let pdfData = ImageSplitter.makePDFData(from: tiles, backingScaleFactor: 2.0)
        #expect(pdfData != nil)
        let header = String(data: pdfData!.prefix(5), encoding: .ascii)
        #expect(header == "%PDF-")

        let rotated = ImageSplitter.transformImage(img, rotateQuarterTurns: 1)
        #expect(rotated?.width == 200 && rotated?.height == 300)

        let cropped = ImageSplitter.transformImage(img, cropNormalizedRect: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        #expect(cropped?.width == 150 && cropped?.height == 100)
    }
}
