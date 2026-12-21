import CoreGraphics
import Foundation

public enum ImageSplitDirection: String, CaseIterable, Sendable, Equatable, Identifiable {
    /// Vertical cut lines splitting the image left-to-right into columns.
    case vertical
    /// Horizontal cut lines splitting the image top-to-bottom into slices.
    case horizontal
    /// Grid cut lines splitting the image into `rows × cols` tiles.
    case grid

    public var id: String { rawValue }
}

public enum ImageSplitType: String, CaseIterable, Sendable, Equatable, Identifiable {
    /// Automatically snaps cut lines toward nearby low-variance blank seams so text lines are not sliced through.
    case smart
    /// Splits evenly into N equal pieces.
    case equal
    /// Splits by exact pixel or percentage chunk size.
    case exact

    public var id: String { rawValue }
}

public enum ImageSplitUnit: String, CaseIterable, Sendable, Equatable, Identifiable {
    case pixels
    case percent

    public var id: String { rawValue }
}

public struct ImageSplitSpec: Equatable, Sendable {
    public var direction: ImageSplitDirection
    public var splitType: ImageSplitType
    public var overlapPx: Int
    public var pieceCount: Int
    public var exactSize: Double
    public var exactUnit: ImageSplitUnit
    public var gridRows: Int
    public var gridCols: Int
    /// Optional manually dragged vertical cut X coordinates (in pixels).
    public var manualVerticalCuts: [Int]?
    /// Optional manually dragged horizontal cut Y coordinates (in pixels).
    public var manualHorizontalCuts: [Int]?

    public init(
        direction: ImageSplitDirection = .horizontal,
        splitType: ImageSplitType = .smart,
        overlapPx: Int = 0,
        pieceCount: Int = 2,
        exactSize: Double = 50,
        exactUnit: ImageSplitUnit = .percent,
        gridRows: Int = 2,
        gridCols: Int = 2,
        manualVerticalCuts: [Int]? = nil,
        manualHorizontalCuts: [Int]? = nil
    ) {
        self.direction = direction
        self.splitType = splitType
        self.overlapPx = max(0, overlapPx)
        self.pieceCount = max(1, min(32, pieceCount))
        self.exactSize = max(1, exactSize)
        self.exactUnit = exactUnit
        self.gridRows = max(1, min(16, gridRows))
        self.gridCols = max(1, min(16, gridCols))
        self.manualVerticalCuts = manualVerticalCuts
        self.manualHorizontalCuts = manualHorizontalCuts
    }
}

public struct ImageSplitTile: Equatable, Sendable, Identifiable {
    /// 1-based tile index shown on the split preview badge (`1`, `2`, `3`...).
    public let index: Int
    /// Crop rect in top-left image pixel coordinates (includes overlap clamped to image bounds).
    public let pixelRect: CGRect
    /// Non-overlapping base cell rect in top-left image pixel coordinates (used for badge placement).
    public let cellRect: CGRect

    public var id: Int { index }
}

public struct ImageSplitPlan: Equatable, Sendable {
    public let imageWidth: Int
    public let imageHeight: Int
    /// Sorted X pixel positions of vertical cut lines strictly inside `1..<(imageWidth - 1)`.
    public let verticalCuts: [Int]
    /// Sorted Y pixel positions of horizontal cut lines strictly inside `1..<(imageHeight - 1)`.
    public let horizontalCuts: [Int]
    public let tiles: [ImageSplitTile]
}

/// Pure Swift 6 + CoreGraphics engine for splitting long screenshots (Smart / Equal / Exact / Grid),
/// exporting multi-page PDF documents, and applying lossless rotate/flip/crop transforms.
public enum ImageSplitter {
    public static func computePlan(for image: CGImage, spec: ImageSplitSpec) -> ImageSplitPlan {
        let w = max(1, image.width)
        let h = max(1, image.height)

        let vCuts: [Int]
        let hCuts: [Int]

        switch spec.direction {
        case .vertical:
            hCuts = []
            if let manual = spec.manualVerticalCuts {
                vCuts = sanitizeCuts(manual, limit: w)
            } else {
                vCuts = computeCuts(
                    image: image,
                    axisLength: w,
                    isVerticalCut: true,
                    splitType: spec.splitType,
                    pieceCount: spec.pieceCount,
                    exactSize: spec.exactSize,
                    exactUnit: spec.exactUnit
                )
            }

        case .horizontal:
            vCuts = []
            if let manual = spec.manualHorizontalCuts {
                hCuts = sanitizeCuts(manual, limit: h)
            } else {
                hCuts = computeCuts(
                    image: image,
                    axisLength: h,
                    isVerticalCut: false,
                    splitType: spec.splitType,
                    pieceCount: spec.pieceCount,
                    exactSize: spec.exactSize,
                    exactUnit: spec.exactUnit
                )
            }

        case .grid:
            if let manualV = spec.manualVerticalCuts {
                vCuts = sanitizeCuts(manualV, limit: w)
            } else {
                vCuts = equalCuts(axisLength: w, count: spec.gridCols)
            }
            if let manualH = spec.manualHorizontalCuts {
                hCuts = sanitizeCuts(manualH, limit: h)
            } else {
                hCuts = equalCuts(axisLength: h, count: spec.gridRows)
            }
        }

        let xBounds = [0] + vCuts + [w]
        let yBounds = [0] + hCuts + [h]
        let overlap = max(0, spec.overlapPx)
        let halfBefore = overlap / 2
        let halfAfter = overlap - halfBefore

        var tiles: [ImageSplitTile] = []
        tiles.reserveCapacity((xBounds.count - 1) * (yBounds.count - 1))
        var idx = 1

        for row in 0..<(yBounds.count - 1) {
            for col in 0..<(xBounds.count - 1) {
                let rawMinX = xBounds[col]
                let rawMaxX = xBounds[col + 1]
                let rawMinY = yBounds[row]
                let rawMaxY = yBounds[row + 1]

                let padMinX = col > 0 ? max(0, rawMinX - halfBefore) : rawMinX
                let padMaxX = col < (xBounds.count - 2) ? min(w, rawMaxX + halfAfter) : rawMaxX
                let padMinY = row > 0 ? max(0, rawMinY - halfBefore) : rawMinY
                let padMaxY = row < (yBounds.count - 2) ? min(h, rawMaxY + halfAfter) : rawMaxY

                let cellRect = CGRect(
                    x: rawMinX,
                    y: rawMinY,
                    width: max(1, rawMaxX - rawMinX),
                    height: max(1, rawMaxY - rawMinY)
                )
                let pixelRect = CGRect(
                    x: padMinX,
                    y: padMinY,
                    width: max(1, padMaxX - padMinX),
                    height: max(1, padMaxY - padMinY)
                )
                tiles.append(ImageSplitTile(index: idx, pixelRect: pixelRect, cellRect: cellRect))
                idx += 1
            }
        }

        return ImageSplitPlan(
            imageWidth: w,
            imageHeight: h,
            verticalCuts: vCuts,
            horizontalCuts: hCuts,
            tiles: tiles
        )
    }

    public static func cropTiles(from image: CGImage, plan: ImageSplitPlan) -> [CGImage] {
        plan.tiles.compactMap { tile in
            image.cropping(to: tile.pixelRect)
        }
    }

    /// Generates a multi-page PDF document where each split tile becomes one crisp page sized to logical points.
    public static func makePDFData(from tiles: [CGImage], backingScaleFactor: CGFloat = 2.0) -> Data? {
        guard !tiles.isEmpty else { return nil }
        let scale = max(1.0, backingScaleFactor)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { return nil }

        var initialBox = CGRect(
            x: 0,
            y: 0,
            width: CGFloat(tiles[0].width) / scale,
            height: CGFloat(tiles[0].height) / scale
        )
        guard let pdfContext = CGContext(consumer: consumer, mediaBox: &initialBox, nil) else {
            return nil
        }

        for tile in tiles {
            let pageW = max(1, CGFloat(tile.width) / scale)
            let pageH = max(1, CGFloat(tile.height) / scale)
            let box = CGRect(x: 0, y: 0, width: pageW, height: pageH)
            let pageInfo: [CFString: Any] = [
                kCGPDFContextMediaBox: Data(bytes: [box], count: MemoryLayout<CGRect>.size)
            ]
            pdfContext.beginPDFPage(pageInfo as CFDictionary)
            pdfContext.draw(tile, in: box)
            pdfContext.endPDFPage()
        }
        pdfContext.closePDF()
        return data as Data
    }

    /// Applies 90° rotations, horizontal/vertical flips, and optional normalized crop rect (in top-left coordinates).
    public static func transformImage(
        _ image: CGImage,
        rotateQuarterTurns: Int = 0,
        flipHorizontal: Bool = false,
        flipVertical: Bool = false,
        cropNormalizedRect: CGRect? = nil
    ) -> CGImage? {
        var working = image

        if let norm = cropNormalizedRect {
            let clamped = norm.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            if !clamped.isNull, clamped.width > 0.01, clamped.height > 0.01 {
                let pxRect = CGRect(
                    x: (clamped.minX * CGFloat(working.width)).rounded(),
                    y: (clamped.minY * CGFloat(working.height)).rounded(),
                    width: max(2, (clamped.width * CGFloat(working.width)).rounded()),
                    height: max(2, (clamped.height * CGFloat(working.height)).rounded())
                )
                if let cropped = working.cropping(to: pxRect) {
                    working = cropped
                }
            }
        }

        let turns = ((rotateQuarterTurns % 4) + 4) % 4
        if turns == 0 && !flipHorizontal && !flipVertical {
            return working
        }

        let srcW = working.width
        let srcH = working.height
        let dstW = (turns % 2 == 1) ? srcH : srcW
        let dstH = (turns % 2 == 1) ? srcW : srcH

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: dstW * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.translateBy(x: CGFloat(dstW) * 0.5, y: CGFloat(dstH) * 0.5)
        if flipHorizontal { ctx.scaleBy(x: -1, y: 1) }
        if flipVertical { ctx.scaleBy(x: 1, y: -1) }
        if turns != 0 {
            // CoreGraphics positive angle is counter-clockwise; negate for clockwise quarter turns
            ctx.rotate(by: -CGFloat(turns) * (.pi * 0.5))
        }
        ctx.draw(
            working,
            in: CGRect(
                x: -CGFloat(srcW) * 0.5,
                y: -CGFloat(srcH) * 0.5,
                width: CGFloat(srcW),
                height: CGFloat(srcH)
            )
        )
        return ctx.makeImage()
    }

    // MARK: - Internal Cut Computation

    private static func sanitizeCuts(_ cuts: [Int], limit: Int) -> [Int] {
        let minGap = max(8, limit / 100)
        let sorted = cuts.map { max(minGap, min(limit - minGap, $0)) }.sorted()
        var result: [Int] = []
        for c in sorted {
            if let last = result.last, c - last < minGap { continue }
            result.append(c)
        }
        return result
    }

    private static func equalCuts(axisLength: Int, count: Int) -> [Int] {
        guard count > 1, axisLength > count * 4 else { return [] }
        var cuts: [Int] = []
        cuts.reserveCapacity(count - 1)
        for i in 1..<count {
            let pos = Int((Double(axisLength) * Double(i) / Double(count)).rounded())
            cuts.append(max(1, min(axisLength - 1, pos)))
        }
        return cuts
    }

    private static func computeCuts(
        image: CGImage,
        axisLength: Int,
        isVerticalCut: Bool,
        splitType: ImageSplitType,
        pieceCount: Int,
        exactSize: Double,
        exactUnit: ImageSplitUnit
    ) -> [Int] {
        switch splitType {
        case .equal:
            return equalCuts(axisLength: axisLength, count: pieceCount)

        case .exact:
            let stepPx: Double
            switch exactUnit {
            case .pixels:
                stepPx = max(16.0, exactSize)
            case .percent:
                stepPx = max(16.0, Double(axisLength) * max(2.0, min(100.0, exactSize)) / 100.0)
            }
            var cuts: [Int] = []
            var cursor = stepPx
            while cursor < Double(axisLength) - 8.0 && cuts.count < 32 {
                cuts.append(Int(cursor.rounded()))
                cursor += stepPx
            }
            return sanitizeCuts(cuts, limit: axisLength)

        case .smart:
            let baseCuts = equalCuts(axisLength: axisLength, count: pieceCount)
            guard !baseCuts.isEmpty else { return [] }
            let energyProfile = lineEnergyProfile(image: image, isVerticalCut: isVerticalCut)
            guard energyProfile.count == axisLength else { return baseCuts }

            let pieceSpan = axisLength / max(1, pieceCount)
            let searchRadius = max(8, min(96, Int(Double(pieceSpan) * 0.14)))

            var snapped: [Int] = []
            snapped.reserveCapacity(baseCuts.count)
            for ideal in baseCuts {
                let lo = max(8, ideal - searchRadius)
                let hi = min(axisLength - 8, ideal + searchRadius)
                var bestPos = ideal
                var bestScore = Double.greatestFiniteMagnitude
                if lo <= hi {
                    for pos in lo...hi {
                        // Average over a 7px neighborhood so Smart Split strongly prefers wide paragraph/card margins
                        // over narrow 1-2px line gaps.
                        let wLo = max(0, pos - 3)
                        let wHi = min(axisLength - 1, pos + 3)
                        var localSum = 0.0
                        for k in wLo...wHi { localSum += energyProfile[k] }
                        let localEnergy = localSum / Double(wHi - wLo + 1)

                        let distPenalty = Double(abs(pos - ideal)) / Double(max(1, searchRadius)) * 0.8
                        let score = localEnergy + distPenalty
                        if score < bestScore {
                            bestScore = score
                            bestPos = pos
                        }
                    }
                }
                snapped.append(bestPos)
            }
            return sanitizeCuts(snapped, limit: axisLength)
        }
    }

    /// Computes per-row (for horizontal cuts) or per-column (for vertical cuts) visual complexity score.
    /// Blank margins between paragraphs or cards yield near-zero energy so Smart Split avoids cutting text.
    private static func lineEnergyProfile(image: CGImage, isVerticalCut: Bool) -> [Double] {
        let w = image.width
        let h = image.height
        let bytesPerRow = w * 4
        var rgba = [UInt8](repeating: 0, count: bytesPerRow * h)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        let ok = rgba.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return [] }

        if isVerticalCut {
            let yStep = max(1, h / 160)
            var scores = [Double](repeating: 0, count: w)
            rgba.withUnsafeBufferPointer { buf in
                for x in 0..<w {
                    var sum = 0.0
                    var sumSq = 0.0
                    var count = 0.0
                    var y = 0
                    while y < h {
                        let p = y * bytesPerRow + x * 4
                        let l = Double((77 * Int(buf[p]) + 150 * Int(buf[p + 1]) + 29 * Int(buf[p + 2])) >> 8)
                        sum += l
                        sumSq += l * l
                        count += 1
                        y += yStep
                    }
                    let mean = count > 0 ? sum / count : 0
                    let variance = max(0, (sumSq / max(1, count)) - mean * mean)
                    scores[x] = sqrt(variance)
                }
            }
            return scores
        } else {
            let xStep = max(1, w / 160)
            var scores = [Double](repeating: 0, count: h)
            rgba.withUnsafeBufferPointer { buf in
                for y in 0..<h {
                    let rowBase = y * bytesPerRow
                    var sum = 0.0
                    var sumSq = 0.0
                    var count = 0.0
                    var x = 0
                    while x < w {
                        let p = rowBase + x * 4
                        let l = Double((77 * Int(buf[p]) + 150 * Int(buf[p + 1]) + 29 * Int(buf[p + 2])) >> 8)
                        sum += l
                        sumSq += l * l
                        count += 1
                        x += xStep
                    }
                    let mean = count > 0 ? sum / count : 0
                    let variance = max(0, (sumSq / max(1, count)) - mean * mean)
                    scores[y] = sqrt(variance)
                }
            }
            return scores
        }
    }
}
