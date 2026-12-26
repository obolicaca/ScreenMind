import CaptureEngine
import CoreGraphics
import Foundation
import Testing

@Suite("CaptureEngine ScrollStitcher Vertical Alignment & Deduplication")
struct ScrollStitcherTests {
    /// Builds a rich deterministic synthetic RGBA image where every row has unique high-contrast patterns
    /// so vertical alignment can be verified down to exact pixel accuracy.
    private func makeRichPage(width: Int, height: Int, seedOffset: Int = 0) -> CGImage {
        let bytesPerRow = width * 4
        var data = [UInt8](repeating: 255, count: bytesPerRow * height)

        for y in 0..<height {
            let rowPhase = y + seedOffset
            let band = (rowPhase / 18) % 6
            let baseR: UInt8
            let baseG: UInt8
            let baseB: UInt8
            switch band {
            case 0: (baseR, baseG, baseB) = (242, 246, 252)
            case 1: (baseR, baseG, baseB) = (255, 244, 232)
            case 2: (baseR, baseG, baseB) = (236, 250, 242)
            case 3: (baseR, baseG, baseB) = (248, 240, 252)
            case 4: (baseR, baseG, baseB) = (252, 252, 240)
            default: (baseR, baseG, baseB) = (238, 244, 248)
            }

            for x in 0..<width {
                let p = y * bytesPerRow + x * 4
                var r = baseR
                var g = baseG
                var b = baseB

                // Draw non-periodic "text-like" horizontal strokes varying by row
                let blockX = (rowPhase * 13) % max(1, width - 80) + 12
                let blockW = 28 + ((rowPhase * 7) % 44)
                if (rowPhase % 5) < 2 && x >= blockX && x < min(width - 28, blockX + blockW) {
                    r = UInt8((rowPhase * 19 + 40) % 160)
                    g = UInt8((rowPhase * 29 + 30) % 160)
                    b = UInt8((rowPhase * 37 + 50) % 160)
                }

                // Draw distinct colored left accent bar per 24px card
                if x >= 8 && x <= 14 && (rowPhase % 24) >= 4 && (rowPhase % 24) <= 18 {
                    r = UInt8(((rowPhase / 24) * 53 + 40) % 220)
                    g = UInt8(((rowPhase / 24) * 97 + 60) % 220)
                    b = UInt8(((rowPhase / 24) * 131 + 80) % 220)
                }

                data[p] = r
                data[p + 1] = g
                data[p + 2] = b
                data[p + 3] = 255
            }
        }

        return makeCGImage(rgba: data, width: width, height: height)
    }

    private func makeCGImage(rgba: [UInt8], width: Int, height: Int) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let provider = CGDataProvider(data: Data(rgba) as CFData)!
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
    }

    private func cropViewport(from page: CGImage, y: Int, height: Int) -> CGImage {
        page.cropping(to: CGRect(x: 0, y: y, width: page.width, height: height))!
    }

    /// Composes a frame with a fixed header, a scrolling body slice from `bodyPage`, a fixed footer,
    /// and an optional moving scrollbar thumb in the rightmost 16px.
    private func composeStickyFrame(
        width: Int,
        viewportHeight: Int,
        headerHeight: Int,
        footerHeight: Int,
        bodyPage: CGImage,
        scrollY: Int,
        scrollbarThumbY: Int? = nil
    ) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let ctx = CGContext(
            data: nil,
            width: width,
            height: viewportHeight,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )!

        let bodyH = viewportHeight - headerHeight - footerHeight
        let bodySlice = cropViewport(from: bodyPage, y: scrollY, height: bodyH)
        // CoreGraphics origin is bottom-left
        ctx.draw(bodySlice, in: CGRect(x: 0, y: footerHeight, width: width, height: bodyH))

        if headerHeight > 0 {
            ctx.setFillColor(CGColor(red: 0.14, green: 0.16, blue: 0.22, alpha: 1))
            ctx.fill(CGRect(x: 0, y: viewportHeight - headerHeight, width: width, height: headerHeight))
            ctx.setFillColor(CGColor(red: 0.92, green: 0.50, blue: 0.20, alpha: 1))
            ctx.fill(CGRect(x: 16, y: viewportHeight - headerHeight + 8, width: 48, height: 12))
        }

        if footerHeight > 0 {
            ctx.setFillColor(CGColor(red: 0.18, green: 0.20, blue: 0.24, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: footerHeight))
            ctx.setFillColor(CGColor(red: 0.35, green: 0.72, blue: 0.95, alpha: 1))
            ctx.fill(CGRect(x: 24, y: 8, width: 64, height: 10))
        }

        if let thumbY = scrollbarThumbY {
            // Paint a bright moving scrollbar thumb on the rightmost 12px
            ctx.setFillColor(CGColor(red: 0.25, green: 0.25, blue: 0.28, alpha: 1))
            ctx.fill(CGRect(x: width - 12, y: viewportHeight - thumbY - 36, width: 8, height: 36))
        }

        return ctx.makeImage()!
    }

    @Test("Continuously stitches overlapping scrolled frames with exact pixel deltaY and crisp output")
    func standardContinuousStitching() {
        let page = makeRichPage(width: 240, height: 600)
        let stitcher = ScrollStitcher(config: ScrollStitcherConfig(scrollbarExclusionPx: 20))

        let f0 = cropViewport(from: page, y: 0, height: 200)
        let f1 = cropViewport(from: page, y: 60, height: 200)
        let f2 = cropViewport(from: page, y: 140, height: 200)
        let f3 = cropViewport(from: page, y: 215, height: 200)

        #expect(stitcher.append(frame: f0) == .initialized(totalHeightPx: 200))

        if case let .appended(dy, totalH, _, _, conf) = stitcher.append(frame: f1) {
            #expect(dy == 60)
            #expect(totalH == 260)
            #expect(conf > 0.85)
        } else {
            Issue.record("Expected frame 1 to append cleanly")
        }

        if case let .appended(dy, totalH, _, _, _) = stitcher.append(frame: f2) {
            #expect(dy == 80)
            #expect(totalH == 340)
        } else {
            Issue.record("Expected frame 2 to append cleanly")
        }

        if case let .appended(dy, totalH, _, _, _) = stitcher.append(frame: f3) {
            #expect(dy == 75)
            #expect(totalH == 415)
        } else {
            Issue.record("Expected frame 3 to append cleanly")
        }

        let stitched = stitcher.renderStitchedImage()
        #expect(stitched != nil)
        #expect(stitched?.width == 240)
        #expect(stitched?.height == 415)

        let preview = stitcher.renderPreviewImage(maxWidthPx: 120)
        #expect(preview != nil)
        #expect(preview?.width == 120)
    }

    @Test("Detects and deduplicates sticky top header and sticky bottom footer without repeating bars")
    func stickyHeaderAndFooterDeduplication() {
        let bodyPage = makeRichPage(width: 240, height: 600)
        let stitcher = ScrollStitcher(config: ScrollStitcherConfig(scrollbarExclusionPx: 20))

        let f0 = composeStickyFrame(width: 240, viewportHeight: 220, headerHeight: 32, footerHeight: 28, bodyPage: bodyPage, scrollY: 0)
        let f1 = composeStickyFrame(width: 240, viewportHeight: 220, headerHeight: 32, footerHeight: 28, bodyPage: bodyPage, scrollY: 50)
        let f2 = composeStickyFrame(width: 240, viewportHeight: 220, headerHeight: 32, footerHeight: 28, bodyPage: bodyPage, scrollY: 100)

        #expect(stitcher.append(frame: f0) == .initialized(totalHeightPx: 220))

        if case let .appended(dy, totalH, stickyTop, stickyBottom, _) = stitcher.append(frame: f1) {
            #expect(dy == 50)
            #expect(stickyTop >= 30)
            #expect(stickyBottom >= 26)
            #expect(totalH == 270)
        } else {
            Issue.record("Expected sticky frame 1 to append with deduplication")
        }

        if case let .appended(dy, totalH, stickyTop, stickyBottom, _) = stitcher.append(frame: f2) {
            #expect(dy == 50)
            #expect(stickyTop >= 30)
            #expect(stickyBottom >= 26)
            #expect(totalH == 320)
        } else {
            Issue.record("Expected sticky frame 2 to append with deduplication")
        }

        let finalImage = stitcher.renderStitchedImage()
        #expect(finalImage?.height == 320)
    }

    @Test("Ignores moving right-edge scrollbar thumb while maintaining pixel-exact vertical alignment")
    func movingScrollbarImmunity() {
        let bodyPage = makeRichPage(width: 260, height: 500)
        let stitcher = ScrollStitcher(config: ScrollStitcherConfig(scrollbarExclusionPx: 24))

        let f0 = composeStickyFrame(width: 260, viewportHeight: 200, headerHeight: 0, footerHeight: 0, bodyPage: bodyPage, scrollY: 0, scrollbarThumbY: 10)
        let f1 = composeStickyFrame(width: 260, viewportHeight: 200, headerHeight: 0, footerHeight: 0, bodyPage: bodyPage, scrollY: 64, scrollbarThumbY: 74)

        #expect(stitcher.append(frame: f0) == .initialized(totalHeightPx: 200))
        if case let .appended(dy, totalH, _, _, _) = stitcher.append(frame: f1) {
            #expect(dy == 64)
            #expect(totalH == 264)
        } else {
            Issue.record("Expected scrollbar-masked frame to align accurately")
        }
    }

    @Test("Skips stationary / bottom-reached duplicate frames without inflating height")
    func unchangedFrameAutoSkip() {
        let page = makeRichPage(width: 220, height: 400)
        let stitcher = ScrollStitcher()
        let f0 = cropViewport(from: page, y: 0, height: 180)

        #expect(stitcher.append(frame: f0) == .initialized(totalHeightPx: 180))
        #expect(stitcher.append(frame: f0) == .unchanged)
        #expect(stitcher.totalHeightPx == 180)
    }

    @Test("Rejects ultra-fast non-overlapping jumps safely without corrupting stitched canvas")
    func fastJumpLowConfidenceRejected() {
        let pageA = makeRichPage(width: 240, height: 300, seedOffset: 0)
        let pageB = makeRichPage(width: 240, height: 300, seedOffset: 999)
        let stitcher = ScrollStitcher()

        let f0 = cropViewport(from: pageA, y: 0, height: 200)
        let unrelated = cropViewport(from: pageB, y: 0, height: 200)

        #expect(stitcher.append(frame: f0) == .initialized(totalHeightPx: 200))
        if case .lowConfidence = stitcher.append(frame: unrelated) {
            #expect(stitcher.totalHeightPx == 200)
        } else {
            Issue.record("Expected unrelated fast-jump frame to be rejected as lowConfidence")
        }
    }

    @Test("Enforces maxHeightPx safety cap and stops cleanly without exceeding memory budget")
    func maxHeightProtection() {
        let page = makeRichPage(width: 220, height: 600)
        let stitcher = ScrollStitcher(config: ScrollStitcherConfig(scrollbarExclusionPx: 16, maxHeightPx: 280))

        let f0 = cropViewport(from: page, y: 0, height: 200)
        let f1 = cropViewport(from: page, y: 60, height: 200)
        let f2 = cropViewport(from: page, y: 120, height: 200)

        #expect(stitcher.append(frame: f0) == .initialized(totalHeightPx: 200))
        if case let .appended(dy, totalH, _, _, _) = stitcher.append(frame: f1) {
            #expect(dy == 60)
            #expect(totalH == 260)
        } else {
            Issue.record("Expected frame 1 to append within budget")
        }

        #expect(stitcher.append(frame: f2) == .reachedMaxHeight(totalHeightPx: 280))
        #expect(stitcher.totalHeightPx == 280)
        #expect(stitcher.hasReachedMaxHeight == true)
    }

    @Test("Stitches horizontally scrolled frames accurately with exact pixel deltaX")
    func horizontalScrollStitching() {
        let widePage = makeRichPage(width: 600, height: 220)
        let stitcher = ScrollStitcher(
            config: ScrollStitcherConfig(direction: .horizontal, scrollbarExclusionPx: 18)
        )

        let f0 = widePage.cropping(to: CGRect(x: 0, y: 0, width: 200, height: 220))!
        let f1 = widePage.cropping(to: CGRect(x: 64, y: 0, width: 200, height: 220))!
        let f2 = widePage.cropping(to: CGRect(x: 140, y: 0, width: 200, height: 220))!

        #expect(stitcher.append(frame: f0) == .initialized(totalHeightPx: 200))

        if case let .appended(dx, totalW, _, _, _) = stitcher.append(frame: f1) {
            #expect(dx == 64)
            #expect(totalW == 264)
            #expect(stitcher.totalWidthPx == 264)
            #expect(stitcher.totalHeightPx == 220)
        } else {
            Issue.record("Expected horizontal frame 1 to append cleanly")
        }

        if case let .appended(dx, totalW, _, _, _) = stitcher.append(frame: f2) {
            #expect(dx == 76)
            #expect(totalW == 340)
            #expect(stitcher.totalWidthPx == 340)
        } else {
            Issue.record("Expected horizontal frame 2 to append cleanly")
        }

        let stitched = stitcher.renderStitchedImage()
        #expect(stitched?.width == 340)
        #expect(stitched?.height == 220)
    }

    @Test("Stitches split-pane page cleanly even when a 30% stationary sidebar stays fixed inside selection")
    func splitPaneStationarySidebarImmunity() {
        let mainPage = makeRichPage(width: 240, height: 500)
        let sidebar = makeRichPage(width: 100, height: 220, seedOffset: 777)

        func composeSplitFrame(scrollY: Int) -> CGImage {
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            let ctx = CGContext(
                data: nil,
                width: 340,
                height: 220,
                bitsPerComponent: 8,
                bytesPerRow: 340 * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )!
            let mainSlice = cropViewport(from: mainPage, y: scrollY, height: 220)
            ctx.draw(mainSlice, in: CGRect(x: 0, y: 0, width: 240, height: 220))
            ctx.draw(sidebar, in: CGRect(x: 240, y: 0, width: 100, height: 220))
            return ctx.makeImage()!
        }

        let stitcher = ScrollStitcher(config: ScrollStitcherConfig(scrollbarExclusionPx: 16))
        #expect(stitcher.append(frame: composeSplitFrame(scrollY: 0)) == .initialized(totalHeightPx: 220))

        if case let .appended(dy, totalH, _, _, _) = stitcher.append(frame: composeSplitFrame(scrollY: 70)) {
            #expect(dy == 70)
            #expect(totalH == 290)
        } else {
            Issue.record("Expected split-pane frame with stationary 30% sidebar to align cleanly without false lowConfidence")
        }
    }
}
