import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit
import ScreenMindCore

/// Captures crisp, frozen multi-display Retina snapshots and front-to-back window lists via `ScreenCaptureKit`.
@MainActor
public final class ScreenSnapshotter {
    public init() {}

    /// Maps raw ScreenCaptureKit errors to domain errors, reliably detecting TCC denial (`-3801`).
    public nonisolated static func mapCaptureError(_ error: Error) -> ScreenMindError {
        if let existing = error as? ScreenMindError {
            return existing
        }
        let nsError = error as NSError
        if nsError.domain == SCStreamErrorDomain,
           nsError.code == SCStreamError.userDeclined.rawValue || nsError.code == SCStreamError.missingEntitlements.rawValue {
            return .permissionDenied(.screenRecording)
        }
        let lower = nsError.localizedDescription.lowercased()
        if lower.contains("declined") || lower.contains("tcc") || lower.contains("permission") {
            return .permissionDenied(.screenRecording)
        }
        return .captureFailed(nsError.localizedDescription)
    }

    /// Captures all connected displays simultaneously so dynamic screen contents freeze immediately on trigger.
    /// Deliberately queries `SCShareableContent` directly rather than gating on `CGPreflightScreenCaptureAccess()`,
    /// because `CGPreflightScreenCaptureAccess()` caches `false` for the process lifetime and prevents macOS 15+
    /// ScreenCaptureKit authorization prompts from firing.
    public func captureAllDisplays() async throws -> [DisplaySnapshot] {
        let startedAt = CFAbsoluteTimeGetCurrent()
        let screenMetrics = collectScreenMetrics()
        guard let primaryHeight = screenMetrics.primaryHeight else {
            throw ScreenMindError.captureFailed("未检测到可用显示器。")
        }

        let shareableContent: SCShareableContent
        do {
            shareableContent = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            AppLogger.capture.error("SCShareableContent failed: \(error.localizedDescription, privacy: .public)")
            throw Self.mapCaptureError(error)
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let excludedApps = shareableContent.applications.filter { $0.processID == ownPID }
        let zOrderRank = fetchFrontToBackWindowRanks()

        // Filter and order visible application windows front-to-back
        let allWindows: [DetectedWindowInfo] = shareableContent.windows
            .compactMap { window -> (Int, DetectedWindowInfo)? in
                guard window.isOnScreen else { return nil }
                guard window.windowLayer == 0 else { return nil }
                if let app = window.owningApplication, app.processID == ownPID {
                    return nil
                }
                let appKitFrame = CoordinateMapper.quartzToAppKit(window.frame, primaryScreenHeight: primaryHeight)
                guard appKitFrame.width >= WindowHitDetector.minimumWindowDimension,
                      appKitFrame.height >= WindowHitDetector.minimumWindowDimension else {
                    return nil
                }
                let rank = zOrderRank[window.windowID] ?? Int.max
                let ownerName = window.owningApplication?.applicationName ?? ""
                let title = window.title ?? ""
                let center = CGPoint(x: appKitFrame.midX, y: appKitFrame.midY)
                let matchedDisplayID = screenMetrics.entries.first(where: { $0.appKitFrame.contains(center) })?.displayID
                    ?? screenMetrics.entries.first?.displayID
                    ?? CGMainDisplayID()

                return (
                    rank,
                    DetectedWindowInfo(
                        id: window.windowID,
                        ownerName: ownerName,
                        title: title,
                        appKitFrame: appKitFrame,
                        displayID: matchedDisplayID
                    )
                )
            }
            .sorted { $0.0 < $1.0 }
            .map(\.1)

        var snapshots: [DisplaySnapshot] = []
        snapshots.reserveCapacity(shareableContent.displays.count)

        for display in shareableContent.displays {
            let metric = screenMetrics.entries.first { $0.displayID == display.displayID }
            let appKitFrame = metric?.appKitFrame ?? CoordinateMapper.quartzToAppKit(display.frame, primaryScreenHeight: primaryHeight)
            let scale = metric?.backingScaleFactor ?? 2.0

            let filter = SCContentFilter(
                display: display,
                excludingApplications: excludedApps,
                exceptingWindows: []
            )
            let config = SCStreamConfiguration()
            config.width = max(1, Int((appKitFrame.width * scale).rounded()))
            config.height = max(1, Int((appKitFrame.height * scale).rounded()))
            config.showsCursor = false
            config.scalesToFit = true
            config.captureResolution = .best
            config.pixelFormat = kCVPixelFormatType_32BGRA

            do {
                let image = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: config
                )
                let displayWindows = allWindows.filter { !$0.appKitFrame.intersection(appKitFrame).isNull }
                snapshots.append(
                    DisplaySnapshot(
                        id: display.displayID,
                        appKitFrame: appKitFrame,
                        backingScaleFactor: scale,
                        cgImage: image,
                        windows: displayWindows
                    )
                )
            } catch {
                AppLogger.capture.error("SCScreenshotManager failed for display \(display.displayID): \(error.localizedDescription, privacy: .public)")
                throw Self.mapCaptureError(error)
            }
        }

        let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - startedAt) * 1000)
        AppLogger.capture.info("Captured \(snapshots.count) display(s) in \(elapsedMs)ms")
        return snapshots
    }

    /// Captures the frontmost visible non-ScreenMind window (used by `⌥⌘A` and window capture flows).
    public func captureFrontmostWindow() async throws -> CapturedImageAsset? {
        let screenMetrics = collectScreenMetrics()
        guard let primaryHeight = screenMetrics.primaryHeight else { return nil }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            AppLogger.capture.error("captureFrontmostWindow shareable content failed: \(error.localizedDescription, privacy: .public)")
            throw Self.mapCaptureError(error)
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let zOrderRank = fetchFrontToBackWindowRanks()

        let frontmost = content.windows
            .filter { window in
                window.isOnScreen
                    && window.windowLayer == 0
                    && window.owningApplication?.processID != ownPID
                    && window.frame.width >= WindowHitDetector.minimumWindowDimension
                    && window.frame.height >= WindowHitDetector.minimumWindowDimension
            }
            .min { (zOrderRank[$0.windowID] ?? Int.max) < (zOrderRank[$1.windowID] ?? Int.max) }

        guard let targetWindow = frontmost else { return nil }

        let appKitFrame = CoordinateMapper.quartzToAppKit(targetWindow.frame, primaryScreenHeight: primaryHeight)
        let center = CGPoint(x: appKitFrame.midX, y: appKitFrame.midY)
        let matched = screenMetrics.entries.first(where: { $0.appKitFrame.contains(center) }) ?? screenMetrics.entries.first
        let scale = matched?.backingScaleFactor ?? 2.0
        let displayID = matched?.displayID ?? CGMainDisplayID()
        let displayFrame = matched?.appKitFrame ?? appKitFrame

        let filter = SCContentFilter(desktopIndependentWindow: targetWindow)
        let config = SCStreamConfiguration()
        config.width = max(1, Int((appKitFrame.width * scale).rounded()))
        config.height = max(1, Int((appKitFrame.height * scale).rounded()))
        config.showsCursor = false
        config.scalesToFit = true
        config.captureResolution = .best

        let image: CGImage
        do {
            image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            AppLogger.capture.error("captureFrontmostWindow captureImage failed: \(error.localizedDescription, privacy: .public)")
            throw Self.mapCaptureError(error)
        }
        let localRect = CoordinateMapper.globalToDisplayLocal(appKitFrame, displayAppKitFrame: displayFrame)
        let descriptor = CaptureRegionDescriptor(
            displayID: displayID,
            appKitRect: appKitFrame,
            displayLocalRect: localRect,
            backingScaleFactor: scale
        )
        let owner = targetWindow.owningApplication?.applicationName ?? "活动窗口"
        let title = (targetWindow.title?.isEmpty == false) ? "\(owner) — \(targetWindow.title!)" : owner

        return CapturedImageAsset(
            cgImage: image,
            logicalSize: appKitFrame.size,
            backingScaleFactor: scale,
            region: descriptor,
            sourceTitle: title
        )
    }

    // MARK: - Helpers

    private struct ScreenMetricEntry {
        let displayID: CGDirectDisplayID
        let appKitFrame: CGRect
        let backingScaleFactor: CGFloat
    }

    private struct ScreenMetricsSnapshot {
        let primaryHeight: CGFloat?
        let entries: [ScreenMetricEntry]
    }

    private func collectScreenMetrics() -> ScreenMetricsSnapshot {
        let screens = NSScreen.screens
        let primaryHeight = screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? screens.first?.frame.height
        let entries: [ScreenMetricEntry] = screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            return ScreenMetricEntry(
                displayID: CGDirectDisplayID(number.uint32Value),
                appKitFrame: screen.frame,
                backingScaleFactor: screen.backingScaleFactor
            )
        }
        return ScreenMetricsSnapshot(primaryHeight: primaryHeight, entries: entries)
    }

    private func fetchFrontToBackWindowRanks() -> [CGWindowID: Int] {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return [:]
        }
        var ranks: [CGWindowID: Int] = [:]
        ranks.reserveCapacity(list.count)
        for (index, dict) in list.enumerated() {
            if let num = dict[kCGWindowNumber as String] as? NSNumber {
                ranks[CGWindowID(num.uint32Value)] = index
            }
        }
        return ranks
    }
}
