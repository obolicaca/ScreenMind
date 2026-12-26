import CaptureEngine
import CoreGraphics
import Foundation
import ScreenCaptureKit
import ScreenMindCore
import Testing

// MARK: - Helpers

private func makeSyntheticTestImage(width: Int, height: Int, painter: (CGContext) -> Void) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: space,
        bitmapInfo: bitmapInfo
    )!
    painter(ctx)
    return ctx.makeImage()!
}

// MARK: - T1: Core Models & Persistence

@Suite("CaptureEngine Core Models & Last Region")
struct CaptureModelsTests {
    @Test("SampledColor formats uppercase HEX and RGB accurately")
    func sampledColorFormatting() {
        let color = SampledColor(red: 234, green: 88, blue: 12, alpha: 255, pixelPoint: CGPoint(x: 10, y: 20))
        #expect(color.hexString == "#EA580C")
        #expect(color.rgbString == "rgb(234, 88, 12)")
        #expect(color.formatted(as: .hex) == "#EA580C")
        #expect(color.formatted(as: .rgb) == "rgb(234, 88, 12)")
    }

    @Test("CaptureRegionDescriptor computes Retina pixel size and persists across CaptureService instances")
    @MainActor
    func lastRegionPersistence() {
        let suiteName = "com.screenmind.tests.capture.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let service1 = CaptureService(userDefaults: defaults, lastRegionKey: "test.lastRegion")
        #expect(service1.loadLastRegion() == nil)

        let region = CaptureRegionDescriptor(
            displayID: 42,
            appKitRect: CGRect(x: 100, y: 200, width: 320, height: 180),
            displayLocalRect: CGRect(x: 100, y: 200, width: 320, height: 180),
            backingScaleFactor: 2.0
        )
        #expect(region.pixelSize == CGSize(width: 640, height: 360))
        service1.saveLastRegion(region)

        let service2 = CaptureService(userDefaults: defaults, lastRegionKey: "test.lastRegion")
        #expect(service2.loadLastRegion() == region)
    }
}

// MARK: - T2: Multi-display Coordinate Mapping, Window Snapping & Pixel Color Sampling

@Suite("CaptureEngine Multi-Display Coordinates, Window Hit & Color Sampling")
struct CaptureGeometryAndSamplingTests {
    @Test("Quartz <-> AppKit conversion handles secondary displays with negative coordinates")
    func multiDisplayQuartzAppKitRoundTrip() {
        let primaryHeight: CGFloat = 900

        // Secondary display placed to the left of primary (1920x1080, bottom-aligned with primary)
        // Window 20pt below top of secondary display (y_appkit = 760, h = 300 -> top = 1060)
        let quartzWindow = CGRect(x: -1900, y: -160, width: 400, height: 300)
        let appKitWindow = CoordinateMapper.quartzToAppKit(quartzWindow, primaryScreenHeight: primaryHeight)
        #expect(appKitWindow == CGRect(x: -1900, y: 760, width: 400, height: 300))
        #expect(CoordinateMapper.appKitToQuartz(appKitWindow, primaryScreenHeight: primaryHeight) == quartzWindow)

        // Secondary display placed directly above primary (1920x1080)
        let quartzAbove = CGRect(x: 0, y: -1080, width: 1920, height: 1080)
        let appKitAbove = CoordinateMapper.quartzToAppKit(quartzAbove, primaryScreenHeight: primaryHeight)
        #expect(appKitAbove == CGRect(x: 0, y: 900, width: 1920, height: 1080))
    }

    @Test("Display-local AppKit rect maps accurately to 2x Retina top-left CGImage pixel rect")
    func retinaPixelCropConversion() {
        let displaySize = CGSize(width: 1440, height: 900)
        let imageSize = CGSize(width: 2880, height: 1800)

        // 200x100 box located 50pt from left and 100pt below the TOP of the screen
        // In AppKit bottom-left coordinates: y = 900 - 100 - 100 = 700
        let localRect = CGRect(x: 50, y: 700, width: 200, height: 100)
        let pixelRect = CoordinateMapper.displayLocalToImagePixelRect(
            localRect,
            displaySize: displaySize,
            imagePixelSize: imageSize
        )
        #expect(pixelRect == CGRect(x: 100, y: 200, width: 400, height: 200))
    }

    @Test("WindowHitDetector picks topmost z-order window and clips overhang to display bounds")
    func windowHitDetectionRespectsZOrderAndBounds() {
        let displayFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let frontWindow = DetectedWindowInfo(
            id: 101,
            ownerName: "Cursor",
            title: "Editor",
            appKitFrame: CGRect(x: 100, y: 100, width: 600, height: 500),
            displayID: 1
        )
        let backWindow = DetectedWindowInfo(
            id: 102,
            ownerName: "Safari",
            title: "Docs",
            appKitFrame: CGRect(x: -50, y: 50, width: 1000, height: 800),
            displayID: 1
        )

        // Point inside both -> frontmost wins
        let hitFront = WindowHitDetector.hitTest(
            globalPoint: CGPoint(x: 200, y: 200),
            windowsFrontToBack: [frontWindow, backWindow],
            displayFrame: displayFrame
        )
        #expect(hitFront?.id == 101)

        // Point only inside back window -> back window wins and gets clipped to x >= 0
        let hitBack = WindowHitDetector.hitTest(
            globalPoint: CGPoint(x: 20, y: 200),
            windowsFrontToBack: [frontWindow, backWindow],
            displayFrame: displayFrame
        )
        #expect(hitBack?.id == 102)
        #expect(hitBack?.appKitFrame == CGRect(x: 0, y: 50, width: 950, height: 800))
    }

    @Test("PixelColorSampler reads exact sRGB pixels and builds 11x11 magnifier patch")
    func pixelColorSamplerReadsExactQuadrants() {
        // 20x20 image: top-left quadrant pure red (#FF0000), bottom-right pure citrus orange (#EA580C)
        let img = makeSyntheticTestImage(width: 20, height: 20) { ctx in
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            // CGContext origin is bottom-left: y in [10,20) is TOP half in image pixel coords
            ctx.setFillColor(CGColor(colorSpace: space, components: [1, 0, 0, 1])!)
            ctx.fill(CGRect(x: 0, y: 10, width: 10, height: 10))

            ctx.setFillColor(CGColor(colorSpace: space, components: [234.0 / 255.0, 88.0 / 255.0, 12.0 / 255.0, 1])!)
            ctx.fill(CGRect(x: 10, y: 0, width: 10, height: 10))
        }

        // Top-left pixel (2, 2) should be #FF0000
        let topLeft = PixelColorSampler.sampleColor(in: img, atPixel: CGPoint(x: 2, y: 2))
        #expect(topLeft?.hexString == "#FF0000")

        // Bottom-right pixel (15, 15) should be #EA580C
        let bottomRight = PixelColorSampler.sampleColor(in: img, atPixel: CGPoint(x: 15, y: 15))
        #expect(bottomRight?.hexString == "#EA580C")

        // Magnifier patch with radius 5 -> 11x11 = 121 pixels
        let patch = PixelColorSampler.sampleMagnifierPatch(in: img, centerPixel: CGPoint(x: 15, y: 15), radius: 5)
        #expect(patch?.gridSize == 11)
        #expect(patch?.pixels.count == 121)
        #expect(patch?.centerColor.hexString == "#EA580C")
    }

    @Test("WindowHitDetector filters Stage Manager / system chrome / off-display windows and prefers active frontmost app")
    func windowHitDetectorFiltersStageManagerAndPrefersFrontmostApp() {
        let displayBounds = [CGRect(x: 0, y: 0, width: 1512, height: 982)]

        // Stage Manager off-screen icon/gesture window (root cause of SCStreamError -3811) must be excluded
        #expect(
            WindowHitDetector.isEligibleUserWindow(
                ownerBundleID: "com.apple.WindowManager",
                ownerName: "WindowManager",
                title: "App Icon Window",
                appKitFrame: CGRect(x: -294, y: 271, width: 64, height: 64),
                displayFrames: displayBounds
            ) == false
        )
        #expect(
            WindowHitDetector.isEligibleUserWindow(
                ownerBundleID: "com.apple.WindowManager",
                ownerName: "WindowManager",
                title: "Gesture Blocking Overlay",
                appKitFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                displayFrames: displayBounds
            ) == false
        )
        #expect(
            WindowHitDetector.isEligibleUserWindow(
                ownerBundleID: "com.apple.UserNotificationCenter",
                ownerName: "UserNotificationCenter",
                title: "",
                appKitFrame: CGRect(x: 1100, y: 40, width: 340, height: 90),
                displayFrames: displayBounds
            ) == false
        )
        // Real user window on display is eligible
        #expect(
            WindowHitDetector.isEligibleUserWindow(
                ownerBundleID: "com.google.antigravity",
                ownerName: "Antigravity",
                title: "ScreenMind",
                appKitFrame: CGRect(x: 80, y: 60, width: 1200, height: 820),
                displayFrames: displayBounds
            ) == true
        )

        let candidates: [WindowHitDetector.CaptureWindowCandidate] = [
            .init(
                windowID: 1,
                ownerPID: 500,
                ownerBundleID: "com.apple.WindowManager",
                ownerName: "WindowManager",
                title: "App Icon Window",
                appKitFrame: CGRect(x: -294, y: 271, width: 64, height: 64),
                zOrderRank: 0
            ),
            .init(
                windowID: 2,
                ownerPID: 900,
                ownerBundleID: "com.apple.Safari",
                ownerName: "Safari",
                title: "Docs",
                appKitFrame: CGRect(x: 100, y: 80, width: 900, height: 700),
                zOrderRank: 1
            ),
            .init(
                windowID: 3,
                ownerPID: 777,
                ownerBundleID: "com.google.antigravity",
                ownerName: "Antigravity",
                title: "ScreenMind",
                appKitFrame: CGRect(x: 60, y: 50, width: 1200, height: 820),
                zOrderRank: 2
            )
        ]

        // When Antigravity (pid 777) is active frontmost app, select its window despite Stage Manager at rank 0
        let preferred = WindowHitDetector.selectFrontmostCaptureCandidate(
            from: candidates,
            preferredAppPID: 777,
            displayFrames: displayBounds
        )
        #expect(preferred?.windowID == 3)

        // When preferred app has no visible window, fall back to topmost eligible user window (Safari, windowID 2)
        let fallback = WindowHitDetector.selectFrontmostCaptureCandidate(
            from: candidates,
            preferredAppPID: 12345,
            displayFrames: displayBounds
        )
        #expect(fallback?.windowID == 2)
    }
}

// MARK: - T3: Vector Annotation Document, Wheel Stepper & 2x Retina Compositing

@Suite("CaptureEngine Vector Annotations, Undo Stack & Wheel Stepper")
struct AnnotationEngineTests {
    @Test("AnnotationDocument supports transient selection, handle resize, style update, delete & undo/redo")
    func documentLifecycleAndUndoRedo() {
        var doc = AnnotationDocument()
        let rect = CGRect(x: 20, y: 20, width: 100, height: 60)
        let shape = AnnotationElement(
            payload: .shape(geometry: .rectangle, fillMode: .solidStroke, rect: rect),
            color: AnnotationRGBA(hex: 0xE30000),
            opacity: 1.0,
            lineWidth: 3.0
        )

        let id = doc.addElement(shape)
        #expect(doc.selectedElementID == id)
        #expect(doc.canUndo)
        #expect(!doc.canRedo)

        // Resize via bottomRight handle and edit color live
        doc.updateElement(id: id, recordUndo: true) { elem in
            elem = elem.updatingHandle(.bottomRight, to: CGPoint(x: 180, y: 140))
        }
        #expect(doc.selectedElement?.boundingRect == CGRect(x: 20, y: 20, width: 160, height: 120))

        var updatedStyle = AnnotationStyle()
        updatedStyle.color = AnnotationRGBA(hex: 0x248A3D)
        updatedStyle.shapeGeometry = .ellipse
        updatedStyle.shapeFillMode = .filled
        doc.applyStyleToSelected(updatedStyle, recordUndo: true)
        #expect(doc.selectedElement?.color.hexString == "#248A3D")

        // Delete & undo twice
        let didDelete = doc.deleteSelectedElement()
        #expect(didDelete)
        #expect(doc.elements.isEmpty)
        let didUndo = doc.undo()
        #expect(didUndo)
        #expect(doc.elements.count == 1)
        let didRedo = doc.redo()
        #expect(didRedo)
        #expect(doc.elements.isEmpty)
    }

    @Test("Step counter auto-increments, reconciles on undo, and supports reset")
    func stepCounterSequence() {
        var doc = AnnotationDocument()
        let style = AnnotationStyle()
        let first = doc.addStepCounter(at: CGPoint(x: 30, y: 30), style: style)
        let second = doc.addStepCounter(at: CGPoint(x: 70, y: 30), style: style)
        if case let .stepCounter(n1, _, _) = first.payload { #expect(n1 == 1) } else { Issue.record("Expected step 1") }
        if case let .stepCounter(n2, _, _) = second.payload { #expect(n2 == 2) } else { Issue.record("Expected step 2") }
        #expect(doc.nextStepNumber == 3)

        let didUndo = doc.undo()
        #expect(didUndo)
        #expect(doc.nextStepNumber == 2)

        doc.resetStepCounter()
        #expect(doc.nextStepNumber == 1)
    }

    @Test("Whole-object eraser removes topmost hit element and is undoable")
    func wholeObjectEraserAndUndo() {
        var doc = AnnotationDocument()
        let line = AnnotationElement(
            payload: .lineArrow(style: .solidArrow, start: CGPoint(x: 10, y: 50), end: CGPoint(x: 110, y: 50)),
            color: AnnotationRGBA(hex: 0x1D1D1F),
            lineWidth: 4
        )
        let id = doc.addElement(line)
        let erased = doc.eraseWholeObject(at: CGPoint(x: 60, y: 52), tolerance: 8, recordUndo: true)
        #expect(erased == id)
        #expect(doc.isEmpty)
        let didUndo = doc.undo()
        #expect(didUndo)
        #expect(doc.elements.count == 1)
    }

    @Test("WheelStepperFilter suppresses trackpad micro-jitter and momentum inertia")
    func wheelStepperAntiJitter() {
        var filter = WheelStepperFilter(preciseThreshold: 8.0)
        // Sub-threshold micro-deltas do not fire
        #expect(filter.consume(deltaY: 3.0, isPrecise: true, isMomentum: false) == 0)
        #expect(filter.consume(deltaY: 3.0, isPrecise: true, isMomentum: false) == 0)
        // Crossing threshold fires exactly +1
        #expect(filter.consume(deltaY: 3.0, isPrecise: true, isMomentum: false) == 1)
        // Momentum inertia is strictly ignored
        #expect(filter.consume(deltaY: 24.0, isPrecise: true, isMomentum: true) == 0)
        // Discrete mouse wheel notch fires cleanly
        #expect(filter.consume(deltaY: -1.0, isPrecise: false, isMomentum: false) == -1)

        // Default eraser is 8px; clamps stay within PRD limits
        #expect(AnnotationStyle().eraserDiameter == 8.0)
        #expect(WheelStepperFilter.adjustLineWidth(18, steps: 5) == 18)
        #expect(WheelStepperFilter.adjustLineWidth(1, steps: -5) == 1)
        #expect(WheelStepperFilter.adjustEraserDiameter(8, steps: 25) == 48)
        #expect(WheelStepperFilter.adjustEraserDiameter(8, steps: -10) == 3)
    }

    @Test("ScrollWheelRouter resolves passthrough, Cmd-zoom override, annotation adjustment, and browse zoom without conflict")
    func scrollWheelRoutingContract() {
        // 1. Passthrough regions (property bar, split sidebar, titlebar, open popovers) always pass through
        #expect(
            ScrollWheelRouter.route(
                isOverPassthroughRegion: true,
                commandPressed: true,
                hasActiveAnnotationTool: true,
                hasSelectedAnnotation: true,
                supportsCanvasZoom: true
            ) == .passThrough
        )

        // 2. Cmd + Scroll always force-zooms zoomable surfaces even when a tool or annotation is active
        #expect(
            ScrollWheelRouter.route(
                isOverPassthroughRegion: false,
                commandPressed: true,
                hasActiveAnnotationTool: true,
                hasSelectedAnnotation: true,
                supportsCanvasZoom: true
            ) == .zoomCanvas
        )

        // 3. Active tool or selected annotation routes plain scroll to annotation adjustment
        #expect(
            ScrollWheelRouter.route(
                isOverPassthroughRegion: false,
                commandPressed: false,
                hasActiveAnnotationTool: true,
                hasSelectedAnnotation: false,
                supportsCanvasZoom: true
            ) == .adjustAnnotation
        )
        #expect(
            ScrollWheelRouter.route(
                isOverPassthroughRegion: false,
                commandPressed: false,
                hasActiveAnnotationTool: false,
                hasSelectedAnnotation: true,
                supportsCanvasZoom: true
            ) == .adjustAnnotation
        )

        // 4. Pure browse/pan mode zooms canvas on zoomable surfaces
        #expect(
            ScrollWheelRouter.route(
                isOverPassthroughRegion: false,
                commandPressed: false,
                hasActiveAnnotationTool: false,
                hasSelectedAnnotation: false,
                supportsCanvasZoom: true
            ) == .zoomCanvas
        )

        // 5. Fixed 1:1 surfaces (SelectionOverlay / Pin inline editing) never zoom canvas
        #expect(
            ScrollWheelRouter.route(
                isOverPassthroughRegion: false,
                commandPressed: true,
                hasActiveAnnotationTool: true,
                hasSelectedAnnotation: false,
                supportsCanvasZoom: false
            ) == .adjustAnnotation
        )
        #expect(
            ScrollWheelRouter.route(
                isOverPassthroughRegion: false,
                commandPressed: false,
                hasActiveAnnotationTool: false,
                hasSelectedAnnotation: false,
                supportsCanvasZoom: false
            ) == .passThrough
        )
    }

    @Test("AnnotationRenderer composites at 2x Retina and partial eraser preserves pristine base screenshot")
    func partialEraserPreservesBaseScreenshotAt2x() {
        // 200x200 pixel image representing a 100x100 logical canvas at 2x Retina filled with pure green (#00CC44)
        let base = makeSyntheticTestImage(width: 200, height: 200) { ctx in
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            ctx.setFillColor(CGColor(colorSpace: space, components: [0, 204.0 / 255.0, 68.0 / 255.0, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        }

        var doc = AnnotationDocument()
        // Red filled rectangle across (20, 20, 60, 60) logical -> (40, 40, 120, 120) pixel
        doc.addElement(
            AnnotationElement(
                payload: .shape(geometry: .rectangle, fillMode: .filled, rect: CGRect(x: 20, y: 20, width: 60, height: 60)),
                color: AnnotationRGBA(hex: 0xFF0000),
                opacity: 1.0,
                lineWidth: 2
            )
        )

        let renderer = AnnotationRenderer()
        let beforeErase = renderer.renderComposite(
            baseImage: base,
            logicalSize: CGSize(width: 100, height: 100),
            document: doc
        )!
        #expect(beforeErase.width == 200)
        #expect(beforeErase.height == 200)
        #expect(PixelColorSampler.sampleColor(in: beforeErase, atPixel: CGPoint(x: 100, y: 100))?.hexString == "#FF0000")

        // Partial eraser cuts across the center (50, 50) logical -> (100, 100) pixel
        doc.addElement(
            AnnotationElement(
                payload: .partialEraser(points: [CGPoint(x: 45, y: 50), CGPoint(x: 55, y: 50)], diameter: 14)
            )
        )

        let afterErase = renderer.renderComposite(
            baseImage: base,
            logicalSize: CGSize(width: 100, height: 100),
            document: doc
        )!
        // Center must revert to exact pristine green background (#00CC44)
        #expect(PixelColorSampler.sampleColor(in: afterErase, atPixel: CGPoint(x: 100, y: 100))?.hexString == "#00CC44")
        // Un-erased top-left corner of the red rectangle (25, 25 logical -> 50, 50 pixel) stays red (#FF0000)
        #expect(PixelColorSampler.sampleColor(in: afterErase, atPixel: CGPoint(x: 50, y: 50))?.hexString == "#FF0000")
    }

    @Test("Frosted Gaussian blur blends high-contrast stripes cleanly without opaque solid gray blocks")
    func frostedGaussianBlurProducesSmoothBlend() {
        // Left half pure black (#000000), right half pure white (#FFFFFF)
        let base = makeSyntheticTestImage(width: 120, height: 120) { ctx in
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            ctx.setFillColor(CGColor(colorSpace: space, components: [0, 0, 0, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: 60, height: 120))
            ctx.setFillColor(CGColor(colorSpace: space, components: [1, 1, 1, 1])!)
            ctx.fill(CGRect(x: 60, y: 0, width: 60, height: 120))
        }

        var doc = AnnotationDocument()
        doc.addElement(
            AnnotationElement(
                payload: .blur(rect: CGRect(x: 20, y: 20, width: 80, height: 80), radius: 14, blurStyle: .frostedGaussian)
            )
        )

        let renderer = AnnotationRenderer()
        let composite = renderer.renderComposite(
            baseImage: base,
            logicalSize: CGSize(width: 120, height: 120),
            document: doc
        )!

        // Seam inside blur at x=60, y=60 should be smoothly blended gray (between 80 and 190), while outside at x=5 remains pure black
        let seamPixel = PixelColorSampler.sampleColor(in: composite, atPixel: CGPoint(x: 60, y: 60))!
        let outsideBlack = PixelColorSampler.sampleColor(in: composite, atPixel: CGPoint(x: 5, y: 60))!
        let outsideWhite = PixelColorSampler.sampleColor(in: composite, atPixel: CGPoint(x: 115, y: 60))!

        #expect(seamPixel.red > 70 && seamPixel.red < 200)
        #expect(outsideBlack.hexString == "#000000")
        #expect(outsideWhite.hexString == "#FFFFFF")
    }

    @Test("Thin 1–3px shapes and blur rectangles render safely without CGPath corner-radius traps, and scroll scales selected shapes")
    func thinRectsAndScrollShapeScaling() {
        let base = makeSyntheticTestImage(width: 80, height: 80) { ctx in
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            ctx.setFillColor(CGColor(colorSpace: space, components: [0.2, 0.4, 0.8, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: 80, height: 80))
        }

        var doc = AnnotationDocument()
        // 2x40 razor-thin rectangle & 3x3 tiny blur rect (would crash unclamped CGPath roundedRect)
        doc.addElement(
            AnnotationElement(
                payload: .shape(geometry: .rectangle, fillMode: .solidStroke, rect: CGRect(x: 10, y: 10, width: 2, height: 40)),
                color: AnnotationRGBA(hex: 0xFF0000),
                lineWidth: 2
            )
        )
        doc.addElement(
            AnnotationElement(
                payload: .blur(rect: CGRect(x: 40, y: 40, width: 3, height: 3), radius: 8, blurStyle: .frostedGaussian)
            )
        )

        let renderer = AnnotationRenderer()
        let rendered = renderer.renderComposite(baseImage: base, logicalSize: CGSize(width: 80, height: 80), document: doc)
        #expect(rendered != nil)
        #expect(rendered?.width == 80)

        // Scroll-scaling selected shape grows around center cleanly
        let shapeID = doc.addElement(
            AnnotationElement(
                payload: .shape(geometry: .rectangle, fillMode: .solidStroke, rect: CGRect(x: 20, y: 20, width: 40, height: 20))
            )
        )
        #expect(doc.selectedElementID == shapeID)
        let didScale = doc.scaleSelectedShape(byFactor: 1.5, recordUndo: true)
        #expect(didScale)
        let scaledBounds = doc.selectedElement!.boundingRect
        #expect(abs(scaledBounds.width - 60) < 0.01)
        #expect(abs(scaledBounds.height - 30) < 0.01)
        #expect(abs(scaledBounds.midX - 40) < 0.01)
        #expect(abs(scaledBounds.midY - 30) < 0.01)
    }

    @Test("Elliptical blur clips to circle leaving bounding-box corners untouched and uses ellipse hit-testing")
    func ellipticalBlurClipsAndHitTestsAsEllipse() {
        let base = makeSyntheticTestImage(width: 120, height: 120) { ctx in
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            ctx.setFillColor(CGColor(colorSpace: space, components: [0, 0, 0, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: 60, height: 120))
            ctx.setFillColor(CGColor(colorSpace: space, components: [1, 1, 1, 1])!)
            ctx.fill(CGRect(x: 60, y: 0, width: 60, height: 120))
        }

        let elem = AnnotationElement(
            payload: .blur(
                rect: CGRect(x: 20, y: 20, width: 80, height: 80),
                radius: 14,
                blurStyle: .frostedGaussian,
                geometry: .ellipse
            )
        )
        #expect(elem.hitTest(point: CGPoint(x: 60, y: 60)))
        #expect(!elem.hitTest(point: CGPoint(x: 21, y: 21)))

        var doc = AnnotationDocument()
        doc.addElement(elem)
        let renderer = AnnotationRenderer()
        let composite = renderer.renderComposite(
            baseImage: base,
            logicalSize: CGSize(width: 120, height: 120),
            document: doc
        )!

        let centerPixel = PixelColorSampler.sampleColor(in: composite, atPixel: CGPoint(x: 60, y: 60))!
        let cornerInsideRectOutsideCircle = PixelColorSampler.sampleColor(in: composite, atPixel: CGPoint(x: 22, y: 22))!
        #expect(centerPixel.red > 70 && centerPixel.red < 200)
        #expect(cornerInsideRectOutsideCircle.hexString == "#000000")
    }

    @Test("Rich text style resolves CJK fonts with synthetic italic/bold/underline attributes and updates selected text")
    func richTextStyleAttributesAndDocumentSync() {
        let style = AnnotationTextStyle(fontFamily: .songti, isBold: true, isItalic: true, isUnderline: true)
        let attrs = style.attributedAttributes(
            fontSize: 24,
            color: AnnotationRGBA(hex: 0xE30000),
            opacity: 1.0,
            includeShadow: true
        )
        #expect(attrs[.font] != nil)
        #expect((attrs[.underlineStyle] as? Int) == NSUnderlineStyle.single.rawValue)
        // Songti SC has no native italic face on macOS, so synthetic obliqueness must be present
        #expect((attrs[.obliqueness] as? Double ?? 0) > 0.1)

        var doc = AnnotationDocument()
        doc.addElement(
            AnnotationElement(
                payload: .text(content: "测试文字", origin: CGPoint(x: 10, y: 10), fontSize: 16, textStyle: AnnotationTextStyle())
            )
        )
        var nextStyle = AnnotationStyle()
        nextStyle.fontSize = 32
        nextStyle.textStyle = style
        doc.applyStyleToSelected(nextStyle, recordUndo: true)

        if case let .text(_, _, fontSize, appliedStyle) = doc.selectedElement?.payload {
            #expect(fontSize == 32)
            #expect(appliedStyle == style)
        } else {
            Issue.record("Expected updated text payload")
        }

        let base = makeSyntheticTestImage(width: 200, height: 100) { ctx in
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            ctx.setFillColor(CGColor(colorSpace: space, components: [1, 1, 1, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        }
        let rendered = AnnotationRenderer().renderComposite(
            baseImage: base,
            logicalSize: CGSize(width: 200, height: 100),
            document: doc
        )
        #expect(rendered != nil)
    }

    @Test("AnnotationRenderer blur cache checks image identity across same-sized images and supports multi-blur + clearCache")
    func blurCacheIdentityIsolationAndMultiBlur() {
        let redBase = makeSyntheticTestImage(width: 80, height: 80) { ctx in
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            ctx.setFillColor(CGColor(colorSpace: space, components: [1, 0, 0, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: 80, height: 80))
        }
        let blueBase = makeSyntheticTestImage(width: 80, height: 80) { ctx in
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            ctx.setFillColor(CGColor(colorSpace: space, components: [0, 0, 1, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: 80, height: 80))
        }

        var doc = AnnotationDocument()
        doc.addElement(
            AnnotationElement(
                payload: .blur(rect: CGRect(x: 8, y: 8, width: 28, height: 28), radius: 10, blurStyle: .frostedGaussian)
            )
        )
        doc.addElement(
            AnnotationElement(
                payload: .blur(rect: CGRect(x: 44, y: 44, width: 28, height: 28), radius: 14, blurStyle: .pixelMosaic)
            )
        )

        let renderer = AnnotationRenderer()
        let renderedRed = renderer.renderComposite(
            baseImage: redBase,
            logicalSize: CGSize(width: 80, height: 80),
            document: doc
        )!
        let renderedBlue = renderer.renderComposite(
            baseImage: blueBase,
            logicalSize: CGSize(width: 80, height: 80),
            document: doc
        )!

        // Red blur must remain red-dominant and NEVER bleed into the identically sized blue base image
        let redSample1 = PixelColorSampler.sampleColor(in: renderedRed, atPixel: CGPoint(x: 20, y: 20))!
        let redSample2 = PixelColorSampler.sampleColor(in: renderedRed, atPixel: CGPoint(x: 56, y: 56))!
        let blueSample1 = PixelColorSampler.sampleColor(in: renderedBlue, atPixel: CGPoint(x: 20, y: 20))!
        let blueSample2 = PixelColorSampler.sampleColor(in: renderedBlue, atPixel: CGPoint(x: 56, y: 56))!

        #expect(redSample1.red > 200 && redSample1.blue < 40)
        #expect(redSample2.red > 200 && redSample2.blue < 40)
        #expect(blueSample1.blue > 200 && blueSample1.red < 40)
        #expect(blueSample2.blue > 200 && blueSample2.red < 40)

        renderer.clearCache()
        let afterClear = renderer.renderComposite(
            baseImage: blueBase,
            logicalSize: CGSize(width: 80, height: 80),
            document: doc
        )!
        let blueAfterClear = PixelColorSampler.sampleColor(in: afterClear, atPixel: CGPoint(x: 20, y: 20))!
        #expect(blueAfterClear.blue > 200 && blueAfterClear.red < 40)
    }

    @Test("AnnotationRenderer renders dark legible digits on bright white/yellow step counters and white digits on dark badges")
    func stepCounterDigitContrastAdaptsToBadgeLuminance() {
        let base = makeSyntheticTestImage(width: 120, height: 60) { ctx in
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            ctx.setFillColor(CGColor(colorSpace: space, components: [0.5, 0.5, 0.5, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: 120, height: 60))
        }

        var doc = AnnotationDocument()
        // Bright white badge at (30, 30) with digit "8" (dense glyph strokes near center)
        doc.addElement(
            AnnotationElement(
                payload: .stepCounter(number: 8, center: CGPoint(x: 30, y: 30), radius: 18),
                color: AnnotationRGBA(hex: 0xFFFFFF)
            )
        )
        // Dark obsidian badge at (90, 30) with digit "8"
        doc.addElement(
            AnnotationElement(
                payload: .stepCounter(number: 8, center: CGPoint(x: 90, y: 30), radius: 18),
                color: AnnotationRGBA(hex: 0x1D1D1F)
            )
        )

        let renderer = AnnotationRenderer()
        let rendered = renderer.renderComposite(
            baseImage: base,
            logicalSize: CGSize(width: 120, height: 60),
            document: doc
        )!

        // Scan interior of white badge (x: 22..38, y: 20..40) — must contain dark ink pixels (< 90)
        var foundDarkDigitOnWhiteBadge = false
        for y in 20...40 {
            for x in 22...38 {
                if let px = PixelColorSampler.sampleColor(in: rendered, atPixel: CGPoint(x: x, y: y)),
                   px.red < 90 && px.green < 90 && px.blue < 90 {
                    foundDarkDigitOnWhiteBadge = true
                    break
                }
            }
            if foundDarkDigitOnWhiteBadge { break }
        }
        #expect(foundDarkDigitOnWhiteBadge == true)

        // Scan interior of dark badge (x: 82..98, y: 20..40) — must contain bright white ink pixels (> 200)
        var foundWhiteDigitOnDarkBadge = false
        for y in 20...40 {
            for x in 82...98 {
                if let px = PixelColorSampler.sampleColor(in: rendered, atPixel: CGPoint(x: x, y: y)),
                   px.red > 200 && px.green > 200 && px.blue > 200 {
                    foundWhiteDigitOnDarkBadge = true
                    break
                }
            }
            if foundWhiteDigitOnDarkBadge { break }
        }
        #expect(foundWhiteDigitOnDarkBadge == true)
    }
}

// MARK: - T6: Pin Image Transforms (Rotation, Flip, Grayscale & Thumbnail Sizing)

@Suite("CaptureEngine Pin Image Transformer & Display Sizing")
struct PinImageTransformerTests {
    @Test("90-degree clockwise rotation swaps pixel dimensions and moves top-left quadrant to top-right")
    func rotationSwapsDimensionsAndPixels() {
        // 40x20 image: top-left 20x10 is red (#FF0000), rest is blue (#0000FF)
        let img = makeSyntheticTestImage(width: 40, height: 20) { ctx in
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            ctx.setFillColor(CGColor(colorSpace: space, components: [0, 0, 1, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
            // CGContext bottom-left origin: top-left is x:0..<20, y:10..<20
            ctx.setFillColor(CGColor(colorSpace: space, components: [1, 0, 0, 1])!)
            ctx.fill(CGRect(x: 0, y: 10, width: 20, height: 10))
        }

        let rotated = PinImageTransformer.applyTransform(
            to: img,
            rotationSteps: 1,
            flippedHorizontal: false,
            flippedVertical: false,
            isGrayscale: false
        )!
        #expect(rotated.width == 20)
        #expect(rotated.height == 40)

        // Original top-left quadrant rotates 90° CW into top-right of the 20x40 image (x:10..<20, y:0..<20 top-left pixels)
        let topRight = PixelColorSampler.sampleColor(in: rotated, atPixel: CGPoint(x: 15, y: 5))
        let bottomLeft = PixelColorSampler.sampleColor(in: rotated, atPixel: CGPoint(x: 5, y: 35))
        #expect(topRight?.hexString == "#FF0000")
        #expect(bottomLeft?.hexString == "#0000FF")
    }

    @Test("Horizontal flip mirrors pixels and grayscale collapses color saturation cleanly")
    func horizontalFlipAndGrayscale() {
        let img = makeSyntheticTestImage(width: 20, height: 20) { ctx in
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            ctx.setFillColor(CGColor(colorSpace: space, components: [1, 0, 0, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: 10, height: 20))
            ctx.setFillColor(CGColor(colorSpace: space, components: [0, 1, 0, 1])!)
            ctx.fill(CGRect(x: 10, y: 0, width: 10, height: 20))
        }

        let flipped = PinImageTransformer.applyTransform(
            to: img,
            rotationSteps: 0,
            flippedHorizontal: true,
            flippedVertical: false,
            isGrayscale: false
        )!
        // Left side is now green (#00FF00), right side is now red (#FF0000)
        #expect(PixelColorSampler.sampleColor(in: flipped, atPixel: CGPoint(x: 4, y: 10))?.hexString == "#00FF00")
        #expect(PixelColorSampler.sampleColor(in: flipped, atPixel: CGPoint(x: 16, y: 10))?.hexString == "#FF0000")

        let gray = PinImageTransformer.applyTransform(
            to: img,
            rotationSteps: 0,
            flippedHorizontal: false,
            flippedVertical: false,
            isGrayscale: true
        )!
        let sample = PixelColorSampler.sampleColor(in: gray, atPixel: CGPoint(x: 4, y: 10))!
        #expect(abs(Int(sample.red) - Int(sample.green)) <= 2)
        #expect(abs(Int(sample.green) - Int(sample.blue)) <= 2)
    }

    @Test("Displayed logical sizing respects rotation, 35%–200% zoom clamping, and thumbnail mode")
    func displayedLogicalSizing() {
        var state = PinTransformState()
        let base = CGSize(width: 400, height: 200)

        #expect(PinImageTransformer.displayedLogicalSize(baseLogicalSize: base, state: state) == CGSize(width: 400, height: 200))

        state.rotateClockwise()
        #expect(PinImageTransformer.displayedLogicalSize(baseLogicalSize: base, state: state) == CGSize(width: 200, height: 400))

        state.scale = 5.0 // clamps to 2.0
        #expect(PinImageTransformer.displayedLogicalSize(baseLogicalSize: base, state: state) == CGSize(width: 400, height: 800))

        state.isThumbnailMode = true
        #expect(PinImageTransformer.displayedLogicalSize(baseLogicalSize: base, state: state) == CGSize(width: 64, height: 128))

        state.resetImageTransforms()
        #expect(state.rotationSteps == 0)
        #expect(state.scale == 1.0)
        #expect(!state.isThumbnailMode)
    }

    @Test("ScreenSnapshotter maps ScreenCaptureKit userDeclined (-3801) to permissionDenied(.screenRecording)")
    func screenCaptureKitPermissionErrorMapping() {
        let declined = NSError(
            domain: SCStreamErrorDomain,
            code: SCStreamError.userDeclined.rawValue,
            userInfo: [NSLocalizedDescriptionKey: "The user declined TCCs for application, window, display capture"]
        )
        let mappedDeclined = ScreenSnapshotter.mapCaptureError(declined)
        #expect(mappedDeclined == .permissionDenied(.screenRecording))

        let failedStart = NSError(
            domain: SCStreamErrorDomain,
            code: SCStreamError.failedToStart.rawValue,
            userInfo: [NSLocalizedDescriptionKey: "Stream failed"]
        )
        let mappedOther = ScreenSnapshotter.mapCaptureError(failedStart)
        guard case .captureFailed = mappedOther else {
            Issue.record("Expected captureFailed for non-TCC SCStreamError, got \(mappedOther)")
            return
        }
    }

    @Test("AnnotationStyle.nearestStepBadgeFontSize always resolves to a single preset without dual highlight at default 16pt")
    func stepBadgeSizePresetSingleSelection() {
        let presets = [14, 18, 23]
        for pt in 10 ... 72 {
            let resolved = AnnotationStyle.nearestStepBadgeFontSize(for: CGFloat(pt))
            let matches = presets.filter { $0 == resolved }
            #expect(matches.count == 1)
        }
        // Default AnnotationStyle fontSize (16pt) sits halfway between 14 and 18 and must deterministically select medium (18pt).
        #expect(AnnotationStyle.nearestStepBadgeFontSize(for: AnnotationStyle().fontSize) == 18)
        #expect(AnnotationStyle.nearestStepBadgeFontSize(for: 14) == 14)
        #expect(AnnotationStyle.nearestStepBadgeFontSize(for: 15) == 14)
        #expect(AnnotationStyle.nearestStepBadgeFontSize(for: 23) == 23)
    }

    @Test("AnnotationFontFamily provides clean English labels without leaking CJK defaults")
    func annotationFontFamilyBilingualLabels() {
        #expect(AnnotationFontFamily.system.localizedDisplayName(for: .zhHans) == "系统默认")
        #expect(AnnotationFontFamily.system.localizedDisplayName(for: .en) == "System")
        for family in AnnotationFontFamily.allCases {
            let en = family.localizedDisplayName(for: .en)
            #expect(!en.isEmpty)
            #expect(en.unicodeScalars.allSatisfy { $0.isASCII })
        }
    }
}
