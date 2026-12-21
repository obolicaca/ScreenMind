import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit
import ScreenMindCore

/// High-frequency live region capturer backed by `ScreenCaptureKit` (`SCScreenshotManager`).
/// Caches the `SCContentFilter` excluding ScreenMind's own process so scrolling capture can grab
/// clean Retina region frames at ~8–12 FPS without capturing ScreenMind's border, preview, or HUD.
@MainActor
public final class LiveRegionCapturer {
    private let region: CaptureRegionDescriptor
    private var contentFilter: SCContentFilter?
    private var streamConfig: SCStreamConfiguration?
    private var displayFrameAppKit: CGRect = .zero
    private var isPrepared: Bool = false

    public init(region: CaptureRegionDescriptor) {
        self.region = region
    }

    /// Queries `SCShareableContent` once and builds a cached display filter excluding ScreenMind's own windows.
    public func prepare() async throws {
        let shareableContent: SCShareableContent
        do {
            shareableContent = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            AppLogger.capture.error("LiveRegionCapturer SCShareableContent failed: \(error.localizedDescription, privacy: .public)")
            throw ScreenSnapshotter.mapCaptureError(error)
        }

        guard let scDisplay = shareableContent.displays.first(where: { $0.displayID == region.displayID })
            ?? shareableContent.displays.first else {
            throw ScreenMindError.captureFailed("未检测到目标显示器。")
        }

        let matchedScreen = NSScreen.screens.first { screen in
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return false
            }
            return CGDirectDisplayID(num.uint32Value) == scDisplay.displayID
        }
        let screenFrame = matchedScreen?.frame ?? CGRect(origin: .zero, size: CGSize(width: scDisplay.width, height: scDisplay.height))
        let scale = matchedScreen?.backingScaleFactor ?? max(1.0, region.backingScaleFactor)

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let excludedApps = shareableContent.applications.filter { $0.processID == ownPID }
        let filter = SCContentFilter(
            display: scDisplay,
            excludingApplications: excludedApps,
            exceptingWindows: []
        )

        // Compute display-local top-left (Quartz) sourceRect in points
        let clampedAppKit = region.appKitRect.intersection(screenFrame)
        guard !clampedAppKit.isNull, clampedAppKit.width >= 16, clampedAppKit.height >= 16 else {
            throw ScreenMindError.captureFailed("选区尺寸过小，无法进行滚动截图。")
        }

        let localX = clampedAppKit.minX - screenFrame.minX
        let localTopY = screenFrame.maxY - clampedAppKit.maxY
        let sourceRect = CGRect(
            x: localX,
            y: localTopY,
            width: clampedAppKit.width,
            height: clampedAppKit.height
        )

        let config = SCStreamConfiguration()
        config.sourceRect = sourceRect
        config.width = max(16, Int((clampedAppKit.width * scale).rounded()))
        config.height = max(16, Int((clampedAppKit.height * scale).rounded()))
        config.showsCursor = false
        config.scalesToFit = true
        config.captureResolution = .best
        config.pixelFormat = kCVPixelFormatType_32BGRA

        self.displayFrameAppKit = screenFrame
        self.contentFilter = filter
        self.streamConfig = config
        self.isPrepared = true
    }

    /// Captures one crisp Retina frame of the target region, excluding ScreenMind's own overlays.
    public func captureFrame() async throws -> CGImage {
        if !isPrepared {
            try await prepare()
        }
        guard let filter = contentFilter, let config = streamConfig else {
            throw ScreenMindError.captureFailed("滚动截图采集会话尚未就绪。")
        }
        do {
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            throw ScreenSnapshotter.mapCaptureError(error)
        }
    }

    public func invalidate() {
        contentFilter = nil
        streamConfig = nil
        isPrepared = false
    }
}
