import Accelerate
import CoreGraphics
import Foundation

/// Scrolling direction for `ScrollStitcher`.
public enum ScrollStitchDirection: String, CaseIterable, Sendable, Equatable {
    /// Scroll vertically downward (accumulates height).
    case vertical
    /// Scroll horizontally (content moves leftwards to reveal new content on the right; accumulates width).
    case horizontal
}

/// Configuration parameters for scrolling screenshot stitching (vertical or horizontal).
public struct ScrollStitcherConfig: Sendable, Equatable {
    /// Stitching direction (`.vertical` default, or `.horizontal`).
    public var direction: ScrollStitchDirection
    /// Width of the scrollbar margin excluded from matching & sticky detection (right edge in vertical mode, bottom edge in horizontal mode).
    public var scrollbarExclusionPx: Int
    /// Maximum total stitched extent (height in vertical mode, width in horizontal mode) in pixels before stopping to protect memory.
    public var maxHeightPx: Int
    /// Minimum shift (in pixels) required to accept a new scrolled frame.
    public var minShiftPx: Int
    /// Maximum fraction of scrollable body extent a single frame shift may span (leaves overlap for matching).
    public var maxShiftFraction: Double
    /// Maximum mean absolute luminance difference (0...255) to accept an overlap alignment.
    public var maxAcceptedMAD: Double
    /// Row/column mean absolute difference threshold below which a leading/trailing margin is considered stationary (sticky).
    public var stickyRowMADThreshold: Double
    /// Maximum fraction of frame extent that can be classified as sticky header/footer or left/right sidebar.
    public var maxStickyFraction: Double

    public init(
        direction: ScrollStitchDirection = .vertical,
        scrollbarExclusionPx: Int = 36,
        maxHeightPx: Int = 24_000,
        minShiftPx: Int = 4,
        maxShiftFraction: Double = 0.85,
        maxAcceptedMAD: Double = 8.0,
        stickyRowMADThreshold: Double = 2.6,
        maxStickyFraction: Double = 0.36
    ) {
        self.direction = direction
        self.scrollbarExclusionPx = scrollbarExclusionPx
        self.maxHeightPx = maxHeightPx
        self.minShiftPx = minShiftPx
        self.maxShiftFraction = maxShiftFraction
        self.maxAcceptedMAD = maxAcceptedMAD
        self.stickyRowMADThreshold = stickyRowMADThreshold
        self.maxStickyFraction = maxStickyFraction
    }
}

/// Outcome of attempting to stitch a newly captured frame into the running scrolling screenshot.
public enum ScrollStitchOutcome: Equatable, Sendable {
    /// First frame seeded the stitcher.
    case initialized(totalHeightPx: Int)
    /// Frame aligned and appended `deltaY` new pixels along the active scroll axis.
    case appended(deltaY: Int, totalHeightPx: Int, stickyTop: Int, stickyBottom: Int, confidence: Double)
    /// Frame is identical (or nearly identical) to the previous frame — user paused or reached the end.
    case unchanged
    /// Frame shifted too fast or changed drastically; rejected to avoid tearing/corruption.
    case lowConfidence(bestMAD: Double)
    /// Output reached `maxHeightPx`; caller should stop capturing and let the user finish.
    case reachedMaxHeight(totalHeightPx: Int)
    /// Incoming frame dimensions did not match the initial frame.
    case dimensionMismatch
}

/// High-precision, zero-dependency scrolling screenshot stitcher supporting both vertical and horizontal scrolling.
///
/// Uses coarse-to-fine multi-scale strip matching with automatic scrollbar exclusion,
/// sticky header/footer (or left/right sidebar) deduplication, slice-based O(1) per-frame memory accumulation,
/// and strict low-confidence rejection so fast scrolls never produce torn output.
public final class ScrollStitcher: @unchecked Sendable {
    public let config: ScrollStitcherConfig

    private struct FrameAnalysis {
        let width: Int
        let height: Int
        /// Primary axis extent (`height` in vertical mode, `width` in horizontal mode).
        let primaryExtent: Int
        /// Cross-axis active extent after excluding the scrollbar strip.
        let activeCross: Int
        /// Full-resolution grayscale luminance laid out as `[primary * activeCross + cross]`.
        let luma: [UInt8]
        /// 4x cross-axis downsampled & 3-line primary-smoothed luminance `[primary * coarseCross + c]`.
        let coarseCross: Int
        let coarseLuma: [UInt8]
    }

    private struct SliceEntry {
        let image: CGImage
        /// Extent along the stitching axis (`height` in vertical mode, `width` in horizontal mode).
        let extent: Int
    }

    private var frameWidth: Int = 0
    private var frameHeight: Int = 0
    private var lastAnalysis: FrameAnalysis?

    /// Accumulated image slices along the stitching axis (excluding live trailing sticky footer/sidebar).
    private var slices: [SliceEntry] = []
    /// Accumulated extent sum of `slices` along the stitching axis.
    private var bodyExtentPx: Int = 0
    /// Currently active trailing sticky margin slice (bottom footer in vertical, right sidebar in horizontal).
    private var trailingSticky: SliceEntry?
    /// Trailing sticky extent carried over from the most recent frame.
    private var activeStickyTrailing: Int = 0

    /// Total stitched output pixel dimensions.
    public var totalWidthPx: Int {
        config.direction == .horizontal ? (bodyExtentPx + (trailingSticky?.extent ?? 0)) : frameWidth
    }
    public var totalHeightPx: Int {
        config.direction == .vertical ? (bodyExtentPx + (trailingSticky?.extent ?? 0)) : frameHeight
    }
    public var totalPrimaryExtentPx: Int {
        bodyExtentPx + (trailingSticky?.extent ?? 0)
    }
    public var frameCount: Int { slices.count }
    public var hasReachedMaxHeight: Bool { totalPrimaryExtentPx >= config.maxHeightPx }

    public init(config: ScrollStitcherConfig = ScrollStitcherConfig()) {
        self.config = config
    }

    /// Resets all accumulated slices and state so a new scrolling session can begin cleanly.
    public func reset() {
        frameWidth = 0
        frameHeight = 0
        lastAnalysis = nil
        slices.removeAll()
        bodyExtentPx = 0
        trailingSticky = nil
        activeStickyTrailing = 0
    }

    /// Processes a new frame from the live capture region and appends only the newly revealed strip.
    public func append(frame: CGImage) -> ScrollStitchOutcome {
        let width = frame.width
        let height = frame.height
        guard width >= 16, height >= 16 else {
            return .dimensionMismatch
        }

        let framePrimary = config.direction == .vertical ? height : width

        guard let prev = lastAnalysis else {
            guard let analysis = analyze(frame: frame) else {
                return .dimensionMismatch
            }
            frameWidth = width
            frameHeight = height
            lastAnalysis = analysis
            slices = [SliceEntry(image: frame, extent: framePrimary)]
            bodyExtentPx = framePrimary
            trailingSticky = nil
            activeStickyTrailing = 0
            return .initialized(totalHeightPx: totalPrimaryExtentPx)
        }

        guard width == frameWidth, height == frameHeight else {
            return .dimensionMismatch
        }

        if totalPrimaryExtentPx >= config.maxHeightPx {
            return .reachedMaxHeight(totalHeightPx: totalPrimaryExtentPx)
        }

        guard let curr = analyze(frame: frame) else {
            return .dimensionMismatch
        }

        // 1. Stationary / bottom-reached check
        let overallMAD = computeOverallMAD(prev: prev, curr: curr)
        if overallMAD < 1.15 {
            return .unchanged
        }

        // 2. Sticky leading & trailing margins (header/footer or left/right sidebar)
        let (stickyLead, stickyTrail) = detectStickyMargins(prev: prev, curr: curr)
        let bodyStart = stickyLead
        let bodyEnd = framePrimary - stickyTrail
        let bodyLen = bodyEnd - bodyStart
        guard bodyLen >= max(24, config.minShiftPx * 3) else {
            return .unchanged
        }

        // 3. Coarse-to-fine forward shift search inside scrolling body
        guard let match = findBestForwardShift(
            prev: prev,
            curr: curr,
            bodyStart: bodyStart,
            bodyEnd: bodyEnd
        ) else {
            return .lowConfidence(bestMAD: 255.0)
        }

        if match.mad > config.maxAcceptedMAD {
            return .lowConfidence(bestMAD: match.mad)
        }

        // Uniqueness ratio guard for mostly-white pages
        if match.mad > 1.8 && match.medianCoarseMAD > 0 && match.mad > match.medianCoarseMAD * 0.55 {
            return .lowConfidence(bestMAD: match.mad)
        }

        if match.overlapVariance < 1.5 && match.mad > 0.5 {
            return .lowConfidence(bestMAD: match.mad)
        }

        let delta = match.dy
        let remainingBudget = max(0, config.maxHeightPx - totalPrimaryExtentPx)
        if remainingBudget == 0 {
            return .reachedMaxHeight(totalHeightPx: totalPrimaryExtentPx)
        }
        let clampedDelta = min(delta, remainingBudget)
        guard clampedDelta >= config.minShiftPx else {
            return .reachedMaxHeight(totalHeightPx: totalPrimaryExtentPx)
        }

        // 4. Trim previous trailing sticky margin when first detected
        if stickyTrail > 0 && activeStickyTrailing == 0 && trailingSticky == nil {
            trimTrailingOfLastSlice(by: stickyTrail)
        } else if stickyTrail != activeStickyTrailing && trailingSticky != nil {
            if stickyTrail > activeStickyTrailing {
                trimTrailingOfLastSlice(by: stickyTrail - activeStickyTrailing)
            }
        }

        // 5. Extract newly revealed scrolling body slice
        let sliceRect: CGRect
        switch config.direction {
        case .vertical:
            sliceRect = CGRect(x: 0, y: bodyEnd - clampedDelta, width: width, height: clampedDelta)
        case .horizontal:
            sliceRect = CGRect(x: bodyEnd - clampedDelta, y: 0, width: clampedDelta, height: height)
        }
        guard let newSliceImage = frame.cropping(to: sliceRect) else {
            return .lowConfidence(bestMAD: match.mad)
        }
        slices.append(SliceEntry(image: newSliceImage, extent: clampedDelta))
        bodyExtentPx += clampedDelta

        // 6. Store latest trailing sticky margin slice (rendered once at the very end)
        if stickyTrail > 0 {
            let trailRect: CGRect
            switch config.direction {
            case .vertical:
                trailRect = CGRect(x: 0, y: bodyEnd, width: width, height: stickyTrail)
            case .horizontal:
                trailRect = CGRect(x: bodyEnd, y: 0, width: stickyTrail, height: height)
            }
            if let trailImg = frame.cropping(to: trailRect) {
                trailingSticky = SliceEntry(image: trailImg, extent: stickyTrail)
                activeStickyTrailing = stickyTrail
            }
        } else {
            trailingSticky = nil
            activeStickyTrailing = 0
        }

        lastAnalysis = curr

        let confidence = max(0.0, min(1.0, 1.0 - (match.mad / max(1.0, config.maxAcceptedMAD * 2.0))))
        if totalPrimaryExtentPx >= config.maxHeightPx {
            return .reachedMaxHeight(totalHeightPx: totalPrimaryExtentPx)
        }
        return .appended(
            deltaY: clampedDelta,
            totalHeightPx: totalPrimaryExtentPx,
            stickyTop: stickyLead,
            stickyBottom: stickyTrail,
            confidence: confidence
        )
    }

    /// Appends the current frame directly and re-anchors matching when the user intentionally jumped
    /// past a full viewport (e.g. PageDown or fast scrollbar drag) so capture never permanently stalls.
    public func forceAppendAndReanchor(frame: CGImage) -> ScrollStitchOutcome {
        guard frame.width == frameWidth, frame.height == frameHeight else {
            return .dimensionMismatch
        }
        guard let curr = analyze(frame: frame) else {
            return .dimensionMismatch
        }
        let framePrimary = config.direction == .vertical ? frame.height : frame.width
        let remainingBudget = max(0, config.maxHeightPx - totalPrimaryExtentPx)
        guard remainingBudget >= config.minShiftPx else {
            return .reachedMaxHeight(totalHeightPx: totalPrimaryExtentPx)
        }
        let appendExtent = min(framePrimary, remainingBudget)
        let sliceRect: CGRect = config.direction == .vertical
            ? CGRect(x: 0, y: frame.height - appendExtent, width: frame.width, height: appendExtent)
            : CGRect(x: frame.width - appendExtent, y: 0, width: appendExtent, height: frame.height)
        guard let sliceImg = frame.cropping(to: sliceRect) else {
            return .lowConfidence(bestMAD: 255.0)
        }
        slices.append(SliceEntry(image: sliceImg, extent: appendExtent))
        bodyExtentPx += appendExtent
        lastAnalysis = curr
        if totalPrimaryExtentPx >= config.maxHeightPx {
            return .reachedMaxHeight(totalHeightPx: totalPrimaryExtentPx)
        }
        return .appended(
            deltaY: appendExtent,
            totalHeightPx: totalPrimaryExtentPx,
            stickyTop: 0,
            stickyBottom: activeStickyTrailing,
            confidence: 0.5
        )
    }

    /// Renders the complete stitched Retina `CGImage` by compositing all accumulated slices plus trailing sticky margin.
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

        switch config.direction {
        case .vertical:
            var cursorFromTop = 0
            for entry in slices {
                let drawY = outH - cursorFromTop - entry.extent
                ctx.draw(entry.image, in: CGRect(x: 0, y: drawY, width: outW, height: entry.extent))
                cursorFromTop += entry.extent
            }
            if let footer = trailingSticky {
                let drawY = outH - cursorFromTop - footer.extent
                ctx.draw(footer.image, in: CGRect(x: 0, y: drawY, width: outW, height: footer.extent))
            }
        case .horizontal:
            var cursorFromLeft = 0
            for entry in slices {
                ctx.draw(entry.image, in: CGRect(x: cursorFromLeft, y: 0, width: entry.extent, height: outH))
                cursorFromLeft += entry.extent
            }
            if let sidebar = trailingSticky {
                ctx.draw(sidebar.image, in: CGRect(x: cursorFromLeft, y: 0, width: sidebar.extent, height: outH))
            }
        }
        return ctx.makeImage()
    }

    /// Renders a lightweight downscaled preview `CGImage` suitable for live side-panel display.
    public func renderPreviewImage(maxWidthPx: Int = 260) -> CGImage? {
        let outW = totalWidthPx
        let outH = totalHeightPx
        guard outW > 0, outH > 0 else { return nil }

        let scale: Double
        switch config.direction {
        case .vertical:
            scale = min(1.0, Double(maxWidthPx) / Double(outW))
        case .horizontal:
            scale = min(1.0, Double(maxWidthPx) / Double(outH))
        }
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

        switch config.direction {
        case .vertical:
            var cursorFromTop: Double = 0
            for entry in slices {
                let scaledH = Double(entry.extent) * scale
                let drawY = Double(dstH) - cursorFromTop - scaledH
                ctx.draw(entry.image, in: CGRect(x: 0, y: drawY, width: Double(dstW), height: scaledH))
                cursorFromTop += scaledH
            }
            if let footer = trailingSticky {
                let scaledH = Double(footer.extent) * scale
                let drawY = Double(dstH) - cursorFromTop - scaledH
                ctx.draw(footer.image, in: CGRect(x: 0, y: drawY, width: Double(dstW), height: scaledH))
            }
        case .horizontal:
            var cursorFromLeft: Double = 0
            for entry in slices {
                let scaledW = Double(entry.extent) * scale
                ctx.draw(entry.image, in: CGRect(x: cursorFromLeft, y: 0, width: scaledW, height: Double(dstH)))
                cursorFromLeft += scaledW
            }
            if let sidebar = trailingSticky {
                let scaledW = Double(sidebar.extent) * scale
                ctx.draw(sidebar.image, in: CGRect(x: cursorFromLeft, y: 0, width: scaledW, height: Double(dstH)))
            }
        }
        return ctx.makeImage()
    }

    // MARK: - Internal Analysis & Matching

    private func trimTrailingOfLastSlice(by pixels: Int) {
        guard pixels > 0, !slices.isEmpty else { return }
        var remaining = pixels
        while remaining > 0, let last = slices.last {
            if last.extent <= remaining {
                slices.removeLast()
                bodyExtentPx -= last.extent
                remaining -= last.extent
            } else {
                let kept = last.extent - remaining
                let cropRect: CGRect = config.direction == .vertical
                    ? CGRect(x: 0, y: 0, width: frameWidth, height: kept)
                    : CGRect(x: 0, y: 0, width: kept, height: frameHeight)
                if let cropped = last.image.cropping(to: cropRect) {
                    slices[slices.count - 1] = SliceEntry(image: cropped, extent: kept)
                    bodyExtentPx -= remaining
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

        let primaryExtent = config.direction == .vertical ? height : width
        let crossExtent = config.direction == .vertical ? width : height
        let exclusion = min(config.scrollbarExclusionPx, crossExtent / 4)
        let activeCross = max(8, crossExtent - exclusion)

        var luma = [UInt8](repeating: 0, count: activeCross * primaryExtent)
        let coarseStep = 4
        let coarseCross = max(1, (activeCross + coarseStep - 1) / coarseStep)
        var coarseLuma = [UInt8](repeating: 0, count: coarseCross * primaryExtent)

        rgba.withUnsafeBufferPointer { src in
            luma.withUnsafeMutableBufferPointer { dst in
                coarseLuma.withUnsafeMutableBufferPointer { cDst in
                    switch config.direction {
                    case .vertical:
                        for y in 0..<height {
                            let srcRowBase = y * bytesPerRow
                            let dstRowBase = y * activeCross
                            let cRowBase = y * coarseCross
                            var cIdx = 0
                            var x = 0
                            while x < activeCross {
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
                    case .horizontal:
                        for x in 0..<width {
                            let dstColBase = x * activeCross
                            let cColBase = x * coarseCross
                            var cIdx = 0
                            var y = 0
                            while y < activeCross {
                                let p = y * bytesPerRow + x * 4
                                let r = Int(src[p])
                                let g = Int(src[p + 1])
                                let b = Int(src[p + 2])
                                let yVal = UInt8((77 * r + 150 * g + 29 * b) >> 8)
                                dst[dstColBase + y] = yVal
                                if (y & 3) == 0 {
                                    cDst[cColBase + cIdx] = yVal
                                    cIdx += 1
                                }
                                y += 1
                            }
                        }
                    }
                }
            }
        }

        // 3-line [1, 2, 1] smoothing along the primary scroll axis so sharp 1–2px Retina strokes form smooth basins
        var smoothCoarse = coarseLuma
        if primaryExtent >= 3 {
            coarseLuma.withUnsafeBufferPointer { src in
                smoothCoarse.withUnsafeMutableBufferPointer { dst in
                    for p in 1..<(primaryExtent - 1) {
                        let prevLine = (p - 1) * coarseCross
                        let currLine = p * coarseCross
                        let nextLine = (p + 1) * coarseCross
                        for c in 0..<coarseCross {
                            let v = Int(src[prevLine + c]) + (Int(src[currLine + c]) << 1) + Int(src[nextLine + c])
                            dst[currLine + c] = UInt8(v >> 2)
                        }
                    }
                }
            }
        }

        return FrameAnalysis(
            width: width,
            height: height,
            primaryExtent: primaryExtent,
            activeCross: activeCross,
            luma: luma,
            coarseCross: coarseCross,
            coarseLuma: smoothCoarse
        )
    }

    private func computeOverallMAD(prev: FrameAnalysis, curr: FrameAnalysis) -> Double {
        let pLen = prev.primaryExtent
        let cc = prev.coarseCross
        let step = max(1, pLen / 64)
        var totalDiff: Int64 = 0
        var count: Int64 = 0

        prev.coarseLuma.withUnsafeBufferPointer { pBuf in
            curr.coarseLuma.withUnsafeBufferPointer { cBuf in
                var p = 0
                while p < pLen {
                    let base = p * cc
                    for c in 0..<cc {
                        totalDiff += Int64(abs(Int(pBuf[base + c]) - Int(cBuf[base + c])))
                    }
                    count += Int64(cc)
                    p += step
                }
            }
        }
        return count > 0 ? Double(totalDiff) / Double(count) : 0
    }

    private func lineMAD(prev: FrameAnalysis, curr: FrameAnalysis, index: Int) -> Double {
        let cc = prev.coarseCross
        let base = index * cc
        var diff = 0
        prev.coarseLuma.withUnsafeBufferPointer { pBuf in
            curr.coarseLuma.withUnsafeBufferPointer { cBuf in
                for c in 0..<cc {
                    diff += abs(Int(pBuf[base + c]) - Int(cBuf[base + c]))
                }
            }
        }
        return Double(diff) / Double(cc)
    }

    private func detectStickyMargins(prev: FrameAnalysis, curr: FrameAnalysis) -> (lead: Int, trail: Int) {
        let pLen = prev.primaryExtent
        let maxSticky = Int(Double(pLen) * config.maxStickyFraction)
        let threshold = config.stickyRowMADThreshold

        var stickyLead = 0
        while stickyLead < maxSticky {
            if lineMAD(prev: prev, curr: curr, index: stickyLead) > threshold {
                break
            }
            stickyLead += 1
        }
        if stickyLead < 6 { stickyLead = 0 }

        var stickyTrail = 0
        while stickyTrail < maxSticky && (pLen - 1 - stickyTrail) > stickyLead + 24 {
            if lineMAD(prev: prev, curr: curr, index: pLen - 1 - stickyTrail) > threshold {
                break
            }
            stickyTrail += 1
        }
        if stickyTrail < 6 { stickyTrail = 0 }

        return (stickyLead, stickyTrail)
    }

    private struct ShiftMatch {
        let dy: Int
        let mad: Double
        let medianCoarseMAD: Double
        let overlapVariance: Double
    }

    private func findBestForwardShift(
        prev: FrameAnalysis,
        curr: FrameAnalysis,
        bodyStart: Int,
        bodyEnd: Int
    ) -> ShiftMatch? {
        let bodyLen = bodyEnd - bodyStart
        let minOverlap = max(24, min(64, bodyLen / 5))
        let minShift = config.minShiftPx
        let maxShift = min(bodyLen - minOverlap, Int(Double(bodyLen) * config.maxShiftFraction))
        guard maxShift >= minShift else { return nil }

        let coarseStep = 2
        var topCandidates: [(dy: Int, mad: Double)] = []
        topCandidates.reserveCapacity(8)
        var coarseMADs: [Double] = []
        coarseMADs.reserveCapacity((maxShift - minShift) / coarseStep + 2)

        // Identify moving cross-axis columns so stationary sidebars (e.g. IDE/chat/Notion side panels)
        // never pollute overlap alignment MAD when the main pane scrolls.
        let movingCoarseCols = computeMovingCoarseColumns(prev: prev, curr: curr, bodyStart: bodyStart, bodyEnd: bodyEnd)

        var delta = minShift
        while delta <= maxShift {
            let mad = coarseOverlapMAD(
                prev: prev,
                curr: curr,
                bodyStart: bodyStart,
                bodyEnd: bodyEnd,
                delta: delta,
                movingCols: movingCoarseCols
            )
            coarseMADs.append(mad)
            insertTopCandidate(&topCandidates, dy: delta, mad: mad, limit: 6)
            delta += coarseStep
        }

        let sortedCoarse = coarseMADs.sorted()
        let medianCoarseMAD = sortedCoarse.isEmpty ? 0 : sortedCoarse[sortedCoarse.count / 2]

        var bestDelta = minShift
        var bestMAD = Double.greatestFiniteMagnitude
        var evaluated = Set<Int>()

        for cand in topCandidates {
            let lo = max(minShift, cand.dy - coarseStep)
            let hi = min(maxShift, cand.dy + coarseStep)
            for candidateDelta in lo...hi where !evaluated.contains(candidateDelta) {
                evaluated.insert(candidateDelta)
                let mad = fineOverlapMAD(
                    prev: prev,
                    curr: curr,
                    bodyStart: bodyStart,
                    bodyEnd: bodyEnd,
                    delta: candidateDelta,
                    movingCoarseCols: movingCoarseCols
                )
                if mad < bestMAD {
                    bestMAD = mad
                    bestDelta = candidateDelta
                }
            }
        }

        let variance = overlapVariance(
            curr: curr,
            bodyStart: bodyStart,
            overlapLength: bodyLen - bestDelta
        )
        return ShiftMatch(dy: bestDelta, mad: bestMAD, medianCoarseMAD: medianCoarseMAD, overlapVariance: variance)
    }

    /// Returns a boolean mask of coarse cross-axis columns that actually changed between `prev` and `curr`.
    /// If at least 25% of columns are moving and at least 10% are stationary (e.g. a fixed sidebar),
    /// matching focuses exclusively on the moving columns. Otherwise returns `nil` (use all columns).
    private func computeMovingCoarseColumns(
        prev: FrameAnalysis,
        curr: FrameAnalysis,
        bodyStart: Int,
        bodyEnd: Int
    ) -> [Bool]? {
        let cc = prev.coarseCross
        let bodyLen = bodyEnd - bodyStart
        guard cc >= 12, bodyLen >= 16 else { return nil }

        let sampleCount = min(32, bodyLen)
        let step = max(1, bodyLen / sampleCount)
        var colDiff = [Int](repeating: 0, count: cc)
        var rowsSampled = 0

        prev.coarseLuma.withUnsafeBufferPointer { pBuf in
            curr.coarseLuma.withUnsafeBufferPointer { cBuf in
                var p = bodyStart
                while p < bodyEnd {
                    let base = p * cc
                    for c in 0..<cc {
                        colDiff[c] += abs(Int(pBuf[base + c]) - Int(cBuf[base + c]))
                    }
                    rowsSampled += 1
                    p += step
                }
            }
        }
        guard rowsSampled > 0 else { return nil }

        var movingMask = [Bool](repeating: false, count: cc)
        var movingCount = 0
        for c in 0..<cc {
            let mad = Double(colDiff[c]) / Double(rowsSampled)
            if mad >= 2.0 {
                movingMask[c] = true
                movingCount += 1
            }
        }
        let movingRatio = Double(movingCount) / Double(cc)
        // Only apply column mask when there is a meaningful mix of stationary sidebar + moving content
        if movingRatio >= 0.25 && movingRatio <= 0.90 {
            return movingMask
        }
        return nil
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
        bodyStart: Int,
        bodyEnd: Int,
        delta: Int,
        movingCols: [Bool]?
    ) -> Double {
        let overlapLen = (bodyEnd - bodyStart) - delta
        guard overlapLen > 0 else { return 255.0 }
        let cc = prev.coarseCross
        let sampleCount = min(40, overlapLen)
        let step = max(1, overlapLen / sampleCount)

        var totalDiff: Int64 = 0
        var totalSamples: Int64 = 0

        prev.coarseLuma.withUnsafeBufferPointer { pBuf in
            curr.coarseLuma.withUnsafeBufferPointer { cBuf in
                var offset = 0
                while offset < overlapLen {
                    let pBase = (bodyStart + delta + offset) * cc
                    let cBase = (bodyStart + offset) * cc
                    if let mask = movingCols {
                        for c in 0..<cc where mask[c] {
                            totalDiff += Int64(abs(Int(pBuf[pBase + c]) - Int(cBuf[cBase + c])))
                            totalSamples += 1
                        }
                    } else {
                        for c in 0..<cc {
                            totalDiff += Int64(abs(Int(pBuf[pBase + c]) - Int(cBuf[cBase + c])))
                        }
                        totalSamples += Int64(cc)
                    }
                    offset += step
                }
            }
        }
        return totalSamples > 0 ? Double(totalDiff) / Double(totalSamples) : 255.0
    }

    private func fineOverlapMAD(
        prev: FrameAnalysis,
        curr: FrameAnalysis,
        bodyStart: Int,
        bodyEnd: Int,
        delta: Int,
        movingCoarseCols: [Bool]?
    ) -> Double {
        let overlapLen = (bodyEnd - bodyStart) - delta
        guard overlapLen > 0 else { return 255.0 }
        let ac = prev.activeCross
        let sampleCount = min(72, overlapLen)
        let step = max(1, overlapLen / sampleCount)
        let crossStep = ac > 800 ? 2 : 1

        var totalDiff: Int64 = 0
        var totalSamples: Int64 = 0

        prev.luma.withUnsafeBufferPointer { pBuf in
            curr.luma.withUnsafeBufferPointer { cBuf in
                var offset = 0
                while offset < overlapLen {
                    let pBase = (bodyStart + delta + offset) * ac
                    let cBase = (bodyStart + offset) * ac
                    var c = 0
                    if let mask = movingCoarseCols {
                        let maskCount = mask.count
                        while c < ac {
                            let coarseIdx = min(maskCount - 1, c >> 2)
                            if mask[coarseIdx] {
                                totalDiff += Int64(abs(Int(pBuf[pBase + c]) - Int(cBuf[cBase + c])))
                                totalSamples += 1
                            }
                            c += crossStep
                        }
                    } else {
                        while c < ac {
                            totalDiff += Int64(abs(Int(pBuf[pBase + c]) - Int(cBuf[cBase + c])))
                            totalSamples += 1
                            c += crossStep
                        }
                    }
                    offset += step
                }
            }
        }
        return totalSamples > 0 ? Double(totalDiff) / Double(totalSamples) : 255.0
    }

    private func overlapVariance(curr: FrameAnalysis, bodyStart: Int, overlapLength: Int) -> Double {
        guard overlapLength > 0 else { return 0 }
        let cc = curr.coarseCross
        let sampleCount = min(32, overlapLength)
        let step = max(1, overlapLength / sampleCount)

        var sum: Double = 0
        var sumSq: Double = 0
        var count: Double = 0

        curr.coarseLuma.withUnsafeBufferPointer { cBuf in
            var offset = 0
            while offset < overlapLength {
                let base = (bodyStart + offset) * cc
                for c in 0..<cc {
                    let v = Double(cBuf[base + c])
                    sum += v
                    sumSq += v * v
                }
                count += Double(cc)
                offset += step
            }
        }
        guard count > 0 else { return 0 }
        let mean = sum / count
        return max(0, (sumSq / count) - (mean * mean))
    }
}
