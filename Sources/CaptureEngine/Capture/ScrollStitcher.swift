import Accelerate
import CoreGraphics
import Foundation

/// Configuration parameters for vertical scrolling screenshot stitching.
public struct ScrollStitcherConfig: Sendable, Equatable {
    /// Width of the right-hand scrollbar margin excluded from matching & sticky detection (in pixels).
    public var scrollbarExclusionPx: Int
    /// Maximum total stitched height in pixels before stopping to protect memory.
    public var maxHeightPx: Int
    /// Minimum vertical shift (in pixels) required to accept a new scrolled frame.
    public var minShiftPx: Int
    /// Maximum fraction of scrollable body height a single frame shift may span (leaves overlap for matching).
    public var maxShiftFraction: Double
    /// Maximum mean absolute luminance difference (0...255) to accept an overlap alignment.
    public var maxAcceptedMAD: Double
    /// Row mean absolute difference threshold below which a top/bottom row is considered stationary (sticky).
    public var stickyRowMADThreshold: Double
    /// Maximum fraction of frame height that can be classified as sticky header or sticky footer.
    public var maxStickyFraction: Double

    public init(
        scrollbarExclusionPx: Int = 36,
        maxHeightPx: Int = 24_000,
        minShiftPx: Int = 4,
        maxShiftFraction: Double = 0.85,
        maxAcceptedMAD: Double = 7.5,
        stickyRowMADThreshold: Double = 2.6,
        maxStickyFraction: Double = 0.36
    ) {
        self.scrollbarExclusionPx = scrollbarExclusionPx
        self.maxHeightPx = maxHeightPx
        self.minShiftPx = minShiftPx
        self.maxShiftFraction = maxShiftFraction
        self.maxAcceptedMAD = maxAcceptedMAD
        self.stickyRowMADThreshold = stickyRowMADThreshold
        self.maxStickyFraction = maxStickyFraction
    }
}

/// Outcome of attempting to stitch a newly captured frame into the running long screenshot.
public enum ScrollStitchOutcome: Equatable, Sendable {
    /// First frame seeded the stitcher.
    case initialized(totalHeightPx: Int)
    /// Frame aligned and appended `deltaY` new pixels.
    case appended(deltaY: Int, totalHeightPx: Int, stickyTop: Int, stickyBottom: Int, confidence: Double)
    /// Frame is identical (or nearly identical) to the previous frame — user paused or reached the bottom.
    case unchanged
    /// Frame shifted too fast or changed drastically; rejected to avoid tearing/corruption.
    case lowConfidence(bestMAD: Double)
    /// Output reached `maxHeightPx`; caller should stop capturing and let the user finish.
    case reachedMaxHeight(totalHeightPx: Int)
    /// Incoming frame dimensions did not match the initial frame.
    case dimensionMismatch
}

/// High-precision, zero-dependency vertical scrolling screenshot stitcher.
///
/// Uses coarse-to-fine multi-scale strip matching with automatic scrollbar exclusion,
/// sticky header/footer deduplication, slice-based O(1) per-frame memory accumulation,
/// and strict low-confidence rejection so fast scrolls never produce torn output.
public final class ScrollStitcher: @unchecked Sendable {
    public let config: ScrollStitcherConfig

    private struct FrameAnalysis {
        let width: Int
        let height: Int
        /// Active matching width after excluding the rightmost scrollbar strip.
        let activeWidth: Int
        /// Full-resolution grayscale luminance (`width * height`).
        let luma: [UInt8]
        /// 4x horizontally downsampled luminance (`coarseWidth * height`) for fast coarse search.
        let coarseWidth: Int
        let coarseLuma: [UInt8]
    }

    private struct SliceEntry {
        let image: CGImage
        let height: Int
    }

    private var frameWidth: Int = 0
    private var frameHeight: Int = 0
    private var lastAnalysis: FrameAnalysis?

    /// Accumulated image slices from top to bottom (excluding the live trailing sticky footer).
    private var slices: [SliceEntry] = []
    /// Height sum of `slices` in pixels.
    private var bodyHeightPx: Int = 0
    /// Currently active sticky footer image (if the target page has a fixed bottom bar).
    private var trailingFooter: SliceEntry?
    /// Sticky footer height carried over from the most recent frame.
    private var activeStickyBottom: Int = 0

    /// Total stitched output pixel dimensions.
    public var totalWidthPx: Int { frameWidth }
    public var totalHeightPx: Int { bodyHeightPx + (trailingFooter?.height ?? 0) }
    public var frameCount: Int { slices.count }
    public var hasReachedMaxHeight: Bool { totalHeightPx >= config.maxHeightPx }

    public init(config: ScrollStitcherConfig = ScrollStitcherConfig()) {
        self.config = config
    }

    /// Resets all accumulated slices and state so a new scrolling session can begin cleanly.
    public func reset() {
        frameWidth = 0
        frameHeight = 0
        lastAnalysis = nil
        slices.removeAll()
        bodyHeightPx = 0
        trailingFooter = nil
        activeStickyBottom = 0
    }

    /// Processes a new frame from the live capture region and appends only the newly revealed vertical strip.
    public func append(frame: CGImage) -> ScrollStitchOutcome {
        let width = frame.width
        let height = frame.height
        guard width >= 16, height >= 16 else {
            return .dimensionMismatch
        }

        // Seed with the initial frame
        guard let prev = lastAnalysis else {
            guard let analysis = analyze(frame: frame) else {
                return .dimensionMismatch
            }
            frameWidth = width
            frameHeight = height
            lastAnalysis = analysis
            slices = [SliceEntry(image: frame, height: height)]
            bodyHeightPx = height
            trailingFooter = nil
            activeStickyBottom = 0
            return .initialized(totalHeightPx: height)
        }

        guard width == frameWidth, height == frameHeight else {
            return .dimensionMismatch
        }

        if totalHeightPx >= config.maxHeightPx {
            return .reachedMaxHeight(totalHeightPx: totalHeightPx)
        }

        guard let curr = analyze(frame: frame) else {
            return .dimensionMismatch
        }

        // 1. Check whether the frame is stationary (unchanged / reached bottom)
        let overallMAD = computeOverallMAD(prev: prev, curr: curr)
        if overallMAD < 1.15 {
            return .unchanged
        }

        // 2. Detect stationary sticky header & sticky footer rows between consecutive frames
        let (stickyTop, stickyBottom) = detectStickyMargins(prev: prev, curr: curr)
        let bodyTop = stickyTop
        let bodyBottom = height - stickyBottom
        let bodyH = bodyBottom - bodyTop
        guard bodyH >= max(24, config.minShiftPx * 3) else {
            return .unchanged
        }

        // 3. Coarse-to-fine vertical shift search inside the scrolling body
        guard let match = findBestDownwardShift(
            prev: prev,
            curr: curr,
            bodyTop: bodyTop,
            bodyBottom: bodyBottom
        ) else {
            return .lowConfidence(bestMAD: 255.0)
        }

        if match.mad > config.maxAcceptedMAD {
            return .lowConfidence(bestMAD: match.mad)
        }

        // Uniqueness ratio guard: on mostly-white pages, unrelated frames can still have low average MAD (~8–12).
        // A true alignment must stand out sharply below the median coarse MAD unless it is a near-exact pixel match.
        if match.mad > 1.8 && match.medianCoarseMAD > 0 && match.mad > match.medianCoarseMAD * 0.55 {
            return .lowConfidence(bestMAD: match.mad)
        }

        // Guard against matching across a completely blank / uniform solid region
        if match.overlapVariance < 1.5 && match.mad > 0.5 {
            return .lowConfidence(bestMAD: match.mad)
        }

        let dy = match.dy
        let remainingBudget = max(0, config.maxHeightPx - totalHeightPx)
        if remainingBudget == 0 {
            return .reachedMaxHeight(totalHeightPx: totalHeightPx)
        }
        let clampedDY = min(dy, remainingBudget)
        guard clampedDY >= config.minShiftPx else {
            return .reachedMaxHeight(totalHeightPx: totalHeightPx)
        }

        // 4. Trim previous trailing sticky footer out of the initial full frame when first detected
        if stickyBottom > 0 && activeStickyBottom == 0 && trailingFooter == nil {
            trimBottomOfLastSlice(by: stickyBottom)
        } else if stickyBottom != activeStickyBottom && trailingFooter != nil {
            // If sticky footer height slightly shifted, adjust smoothly without duplicating rows
            if stickyBottom > activeStickyBottom {
                trimBottomOfLastSlice(by: stickyBottom - activeStickyBottom)
            }
        }

        // 5. Extract newly revealed scrolling body slice: rows [bodyBottom - clampedDY ..< bodyBottom]
        let sliceRect = CGRect(
            x: 0,
            y: bodyBottom - clampedDY,
            width: width,
            height: clampedDY
        )
        guard let newSliceImage = frame.cropping(to: sliceRect) else {
            return .lowConfidence(bestMAD: match.mad)
        }
        slices.append(SliceEntry(image: newSliceImage, height: clampedDY))
        bodyHeightPx += clampedDY

        // 6. Store latest sticky footer slice (rendered once at the very bottom)
        if stickyBottom > 0 {
            let footerRect = CGRect(x: 0, y: bodyBottom, width: width, height: stickyBottom)
            if let footerImg = frame.cropping(to: footerRect) {
                trailingFooter = SliceEntry(image: footerImg, height: stickyBottom)
                activeStickyBottom = stickyBottom
            }
        } else {
            trailingFooter = nil
            activeStickyBottom = 0
        }

        lastAnalysis = curr

        let confidence = max(0.0, min(1.0, 1.0 - (match.mad / max(1.0, config.maxAcceptedMAD * 2.0))))
        if totalHeightPx >= config.maxHeightPx {
            return .reachedMaxHeight(totalHeightPx: totalHeightPx)
        }
        return .appended(
            deltaY: clampedDY,
            totalHeightPx: totalHeightPx,
            stickyTop: stickyTop,
            stickyBottom: stickyBottom,
            confidence: confidence
        )
    }

    /// Renders the complete stitched Retina `CGImage` by compositing all accumulated slices plus the trailing footer.
    public func renderStitchedImage() -> CGImage? {
        let outW = totalWidthPx
        let outH = totalHeightPx
        guard outW > 0, outH > 0 else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: outW * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        // CoreGraphics origin is bottom-left; draw slices from top (y = outH) downward.
        var cursorFromTop = 0
        for entry in slices {
            let drawY = outH - cursorFromTop - entry.height
            ctx.draw(entry.image, in: CGRect(x: 0, y: drawY, width: outW, height: entry.height))
            cursorFromTop += entry.height
        }
        if let footer = trailingFooter {
            let drawY = outH - cursorFromTop - footer.height
            ctx.draw(footer.image, in: CGRect(x: 0, y: drawY, width: outW, height: footer.height))
        }
        return ctx.makeImage()
    }

    /// Renders a lightweight downscaled preview `CGImage` suitable for live side-panel display.
    public func renderPreviewImage(maxWidthPx: Int = 260) -> CGImage? {
        let outW = totalWidthPx
        let outH = totalHeightPx
        guard outW > 0, outH > 0 else { return nil }

        let scale = min(1.0, Double(maxWidthPx) / Double(outW))
        let dstW = max(1, Int((Double(outW) * scale).rounded()))
        let dstH = max(1, Int((Double(outH) * scale).rounded()))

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
        ctx.interpolationQuality = .low

        var cursorFromTop: Double = 0
        for entry in slices {
            let scaledH = Double(entry.height) * scale
            let drawY = Double(dstH) - cursorFromTop - scaledH
            ctx.draw(entry.image, in: CGRect(x: 0, y: drawY, width: Double(dstW), height: scaledH))
            cursorFromTop += scaledH
        }
        if let footer = trailingFooter {
            let scaledH = Double(footer.height) * scale
            let drawY = Double(dstH) - cursorFromTop - scaledH
            ctx.draw(footer.image, in: CGRect(x: 0, y: drawY, width: Double(dstW), height: scaledH))
        }
        return ctx.makeImage()
    }

    // MARK: - Internal Analysis & Matching

    private func trimBottomOfLastSlice(by pixels: Int) {
        guard pixels > 0, !slices.isEmpty else { return }
        var remaining = pixels
        while remaining > 0, let last = slices.last {
            if last.height <= remaining {
                slices.removeLast()
                bodyHeightPx -= last.height
                remaining -= last.height
            } else {
                let keptHeight = last.height - remaining
                if let cropped = last.image.cropping(to: CGRect(x: 0, y: 0, width: frameWidth, height: keptHeight)) {
                    slices[slices.count - 1] = SliceEntry(image: cropped, height: keptHeight)
                    bodyHeightPx -= remaining
                }
                remaining = 0
            }
        }
    }

    private func analyze(frame: CGImage) -> FrameAnalysis? {
        let width = frame.width
        let height = frame.height
        let bytesPerRow = width * 4
        var rgba = [UInt8](repeating: 0, count: bytesPerRow * height)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let rendered = rgba.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return nil }

        // Exclude rightmost scrollbar margin while keeping at least 75% of the width
        let exclusion = min(config.scrollbarExclusionPx, width / 4)
        let activeWidth = max(8, width - exclusion)

        var luma = [UInt8](repeating: 0, count: activeWidth * height)
        let coarseStep = 4
        let coarseWidth = max(1, (activeWidth + coarseStep - 1) / coarseStep)
        var coarseLuma = [UInt8](repeating: 0, count: coarseWidth * height)

        rgba.withUnsafeBufferPointer { src in
            luma.withUnsafeMutableBufferPointer { dst in
                coarseLuma.withUnsafeMutableBufferPointer { cDst in
                    for y in 0..<height {
                        let srcRowBase = y * bytesPerRow
                        let dstRowBase = y * activeWidth
                        let cRowBase = y * coarseWidth
                        var cIdx = 0
                        var x = 0
                        while x < activeWidth {
                            let p = srcRowBase + x * 4
                            let r = Int(src[p])
                            let g = Int(src[p + 1])
                            let b = Int(src[p + 2])
                            let yVal = UInt8((77 * r + 150 * g + 29 * b) >> 8)
                            dst[dstRowBase + x] = yVal
                            if (x & 3) == 0 {
                                cDst[cRowBase + cIdx] = yVal
                                cIdx += 1
                            }
                            x += 1
                        }
                    }
                }
            }
        }

        // Apply 3-row [1, 2, 1] vertical smoothing to coarseLuma so sharp 1–2px Retina text strokes
        // form smooth basins and never fall between coarse search steps.
        var smoothCoarse = coarseLuma
        if height >= 3 {
            coarseLuma.withUnsafeBufferPointer { src in
                smoothCoarse.withUnsafeMutableBufferPointer { dst in
                    for y in 1..<(height - 1) {
                        let prevRow = (y - 1) * coarseWidth
                        let currRow = y * coarseWidth
                        let nextRow = (y + 1) * coarseWidth
                        for x in 0..<coarseWidth {
                            let v = Int(src[prevRow + x]) + (Int(src[currRow + x]) << 1) + Int(src[nextRow + x])
                            dst[currRow + x] = UInt8(v >> 2)
                        }
                    }
                }
            }
        }

        return FrameAnalysis(
            width: width,
            height: height,
            activeWidth: activeWidth,
            luma: luma,
            coarseWidth: coarseWidth,
            coarseLuma: smoothCoarse
        )
    }

    private func computeOverallMAD(prev: FrameAnalysis, curr: FrameAnalysis) -> Double {
        let h = prev.height
        let cw = prev.coarseWidth
        let rowStep = max(1, h / 64)
        var totalDiff: Int64 = 0
        var count: Int64 = 0

        prev.coarseLuma.withUnsafeBufferPointer { pBuf in
            curr.coarseLuma.withUnsafeBufferPointer { cBuf in
                var y = 0
                while y < h {
                    let base = y * cw
                    for x in 0..<cw {
                        totalDiff += Int64(abs(Int(pBuf[base + x]) - Int(cBuf[base + x])))
                    }
                    count += Int64(cw)
                    y += rowStep
                }
            }
        }
        return count > 0 ? Double(totalDiff) / Double(count) : 0
    }

    private func rowMAD(prev: FrameAnalysis, curr: FrameAnalysis, y: Int) -> Double {
        let cw = prev.coarseWidth
        let base = y * cw
        var diff = 0
        prev.coarseLuma.withUnsafeBufferPointer { pBuf in
            curr.coarseLuma.withUnsafeBufferPointer { cBuf in
                for x in 0..<cw {
                    diff += abs(Int(pBuf[base + x]) - Int(cBuf[base + x]))
                }
            }
        }
        return Double(diff) / Double(cw)
    }

    private func detectStickyMargins(prev: FrameAnalysis, curr: FrameAnalysis) -> (top: Int, bottom: Int) {
        let h = prev.height
        let maxSticky = Int(Double(h) * config.maxStickyFraction)
        let threshold = config.stickyRowMADThreshold

        var stickyTop = 0
        while stickyTop < maxSticky {
            if rowMAD(prev: prev, curr: curr, y: stickyTop) > threshold {
                break
            }
            stickyTop += 1
        }
        // Require a meaningful stationary header (>= 6px) to avoid jitter on single uniform border lines
        if stickyTop < 6 { stickyTop = 0 }

        var stickyBottom = 0
        while stickyBottom < maxSticky && (h - 1 - stickyBottom) > stickyTop + 24 {
            if rowMAD(prev: prev, curr: curr, y: h - 1 - stickyBottom) > threshold {
                break
            }
            stickyBottom += 1
        }
        if stickyBottom < 6 { stickyBottom = 0 }

        return (stickyTop, stickyBottom)
    }

    private struct ShiftMatch {
        let dy: Int
        let mad: Double
        let medianCoarseMAD: Double
        let overlapVariance: Double
    }

    private func findBestDownwardShift(
        prev: FrameAnalysis,
        curr: FrameAnalysis,
        bodyTop: Int,
        bodyBottom: Int
    ) -> ShiftMatch? {
        let bodyH = bodyBottom - bodyTop
        let minOverlap = max(24, min(64, bodyH / 5))
        let minShift = config.minShiftPx
        let maxShift = min(bodyH - minOverlap, Int(Double(bodyH) * config.maxShiftFraction))
        guard maxShift >= minShift else { return nil }

        // Coarse pass: step by 2px using vertically-smoothed 4x horizontally downsampled luminance
        let coarseStep = 2
        var topCandidates: [(dy: Int, mad: Double)] = []
        topCandidates.reserveCapacity(8)
        var coarseMADs: [Double] = []
        coarseMADs.reserveCapacity((maxShift - minShift) / coarseStep + 2)

        var dy = minShift
        while dy <= maxShift {
            let mad = coarseOverlapMAD(
                prev: prev,
                curr: curr,
                bodyTop: bodyTop,
                bodyBottom: bodyBottom,
                dy: dy
            )
            coarseMADs.append(mad)
            insertTopCandidate(&topCandidates, dy: dy, mad: mad, limit: 6)
            dy += coarseStep
        }

        let sortedCoarse = coarseMADs.sorted()
        let medianCoarseMAD = sortedCoarse.isEmpty ? 0 : sortedCoarse[sortedCoarse.count / 2]

        // Fine pass: exact 1px refinement around the top coarse candidates
        var bestDy = minShift
        var bestMAD = Double.greatestFiniteMagnitude
        var evaluated = Set<Int>()

        for cand in topCandidates {
            let lo = max(minShift, cand.dy - coarseStep)
            let hi = min(maxShift, cand.dy + coarseStep)
            for candidateDy in lo...hi where !evaluated.contains(candidateDy) {
                evaluated.insert(candidateDy)
                let mad = fineOverlapMAD(
                    prev: prev,
                    curr: curr,
                    bodyTop: bodyTop,
                    bodyBottom: bodyBottom,
                    dy: candidateDy
                )
                if mad < bestMAD {
                    bestMAD = mad
                    bestDy = candidateDy
                }
            }
        }

        let variance = overlapRowVariance(
            curr: curr,
            bodyTop: bodyTop,
            overlapHeight: bodyH - bestDy
        )
        return ShiftMatch(dy: bestDy, mad: bestMAD, medianCoarseMAD: medianCoarseMAD, overlapVariance: variance)
    }

    private func insertTopCandidate(
        _ list: inout [(dy: Int, mad: Double)],
        dy: Int,
        mad: Double,
        limit: Int
    ) {
        if list.count < limit {
            list.append((dy, mad))
            list.sort { $0.mad < $1.mad }
        } else if let last = list.last, mad < last.mad {
            list[list.count - 1] = (dy, mad)
            list.sort { $0.mad < $1.mad }
        }
    }

    private func coarseOverlapMAD(
        prev: FrameAnalysis,
        curr: FrameAnalysis,
        bodyTop: Int,
        bodyBottom: Int,
        dy: Int
    ) -> Double {
        let overlapH = (bodyBottom - bodyTop) - dy
        guard overlapH > 0 else { return 255.0 }
        let cw = prev.coarseWidth
        let sampleCount = min(40, overlapH)
        let rowStep = max(1, overlapH / sampleCount)

        var totalDiff: Int64 = 0
        var totalSamples: Int64 = 0

        prev.coarseLuma.withUnsafeBufferPointer { pBuf in
            curr.coarseLuma.withUnsafeBufferPointer { cBuf in
                var offset = 0
                while offset < overlapH {
                    let pBase = (bodyTop + dy + offset) * cw
                    let cBase = (bodyTop + offset) * cw
                    for x in 0..<cw {
                        totalDiff += Int64(abs(Int(pBuf[pBase + x]) - Int(cBuf[cBase + x])))
                    }
                    totalSamples += Int64(cw)
                    offset += rowStep
                }
            }
        }
        return totalSamples > 0 ? Double(totalDiff) / Double(totalSamples) : 255.0
    }

    private func fineOverlapMAD(
        prev: FrameAnalysis,
        curr: FrameAnalysis,
        bodyTop: Int,
        bodyBottom: Int,
        dy: Int
    ) -> Double {
        let overlapH = (bodyBottom - bodyTop) - dy
        guard overlapH > 0 else { return 255.0 }
        let aw = prev.activeWidth
        let sampleCount = min(72, overlapH)
        let rowStep = max(1, overlapH / sampleCount)
        let colStep = aw > 800 ? 2 : 1

        var totalDiff: Int64 = 0
        var totalSamples: Int64 = 0

        prev.luma.withUnsafeBufferPointer { pBuf in
            curr.luma.withUnsafeBufferPointer { cBuf in
                var offset = 0
                while offset < overlapH {
                    let pBase = (bodyTop + dy + offset) * aw
                    let cBase = (bodyTop + offset) * aw
                    var x = 0
                    while x < aw {
                        totalDiff += Int64(abs(Int(pBuf[pBase + x]) - Int(cBuf[cBase + x])))
                        totalSamples += 1
                        x += colStep
                    }
                    offset += rowStep
                }
            }
        }
        return totalSamples > 0 ? Double(totalDiff) / Double(totalSamples) : 255.0
    }

    private func overlapRowVariance(curr: FrameAnalysis, bodyTop: Int, overlapHeight: Int) -> Double {
        guard overlapHeight > 0 else { return 0 }
        let cw = curr.coarseWidth
        let sampleCount = min(32, overlapHeight)
        let rowStep = max(1, overlapHeight / sampleCount)

        var sum: Double = 0
        var sumSq: Double = 0
        var count: Double = 0

        curr.coarseLuma.withUnsafeBufferPointer { cBuf in
            var offset = 0
            while offset < overlapHeight {
                let base = (bodyTop + offset) * cw
                for x in 0..<cw {
                    let v = Double(cBuf[base + x])
                    sum += v
                    sumSq += v * v
                }
                count += Double(cw)
                offset += rowStep
            }
        }
        guard count > 0 else { return 0 }
        let mean = sum / count
        return max(0, (sumSq / count) - (mean * mean))
    }
}
