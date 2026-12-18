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
        let displayFrames = screenMetrics.entries.map(\.appKitFrame)

        // Filter and order visible application windows front-to-back (excluding Stage Manager & system chrome)
        let allWindows: [DetectedWindowInfo] = shareableContent.windows
            .compactMap { window -> (Int, DetectedWindowInfo)? in
                guard window.isOnScreen else { return nil }
                guard window.windowLayer == 0 else { return nil }
                if let app = window.owningApplication, app.processID == ownPID {
                    return nil
                }
                let appKitFrame = CoordinateMapper.quartzToAppKit(window.frame, primaryScreenHeight: primaryHeight)
                let ownerName = window.owningApplication?.applicationName ?? ""
                let ownerBundleID = window.owningApplication?.bundleIdentifier
                let title = window.title ?? ""
                guard WindowHitDetector.isEligibleUserWindow(
                    ownerBundleID: ownerBundleID,
                    ownerName: ownerName,
                    title: title,
                    appKitFrame: appKitFrame,
                    displayFrames: displayFrames,
                    minimumVisibleDimension: WindowHitDetector.minimumWindowDimension
                ) else {
                    return nil
                }
                let rank = zOrderRank[window.windowID] ?? Int.max
                let matchedDisplayID = screenMetrics.entries
                    .max(by: {
                        let a = appKitFrame.intersection($0.appKitFrame)
                        let b = appKitFrame.intersection($1.appKitFrame)
                        let areaA = a.isNull ? 0 : a.width * a.height
                        let areaB = b.isNull ? 0 : b.width * b.height
                        return areaA < areaB
                    })?.displayID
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
        let displayFrames = screenMetrics.entries.map(\.appKitFrame)
        let preferredAppPID: pid_t? = {
            guard let frontApp = NSWorkspace.shared.frontmostApplication,
                  frontApp.processIdentifier != ownPID,
                  !WindowHitDetector.isSystemChromeApp(
                      bundleID: frontApp.bundleIdentifier,
                      ownerName: frontApp.localizedName
                  ) else {
                return nil
            }
            return frontApp.processIdentifier
        }()

        var scWindowsByID: [CGWindowID: SCWindow] = [:]
        let candidates: [WindowHitDetector.CaptureWindowCandidate] = content.windows.compactMap { window in
            guard window.isOnScreen,
                  window.windowLayer == 0,
                  let owningApp = window.owningApplication,
                  owningApp.processID != ownPID else {
                return nil
            }
            let appKitFrame = CoordinateMapper.quartzToAppKit(window.frame, primaryScreenHeight: primaryHeight)
            scWindowsByID[window.windowID] = window
            return WindowHitDetector.CaptureWindowCandidate(
                windowID: window.windowID,
                ownerPID: owningApp.processID,
                ownerBundleID: owningApp.bundleIdentifier,
                ownerName: owningApp.applicationName,
                title: window.title ?? "",
                appKitFrame: appKitFrame,
                zOrderRank: zOrderRank[window.windowID] ?? Int.max
            )
        }

        guard let selected = WindowHitDetector.selectFrontmostCaptureCandidate(
            from: candidates,
            preferredAppPID: preferredAppPID,
            displayFrames: displayFrames
        ), let targetWindow = scWindowsByID[selected.windowID] else {
            return nil
        }

        let appKitFrame = selected.appKitFrame
        let matched = screenMetrics.entries.max { lhs, rhs in
            let a = appKitFrame.intersection(lhs.appKitFrame)
            let b = appKitFrame.intersection(rhs.appKitFrame)
            let areaA = a.isNull ? 0 : a.width * a.height
            let areaB = b.isNull ? 0 : b.width * b.height
            return areaA < areaB
        } ?? screenMetrics.entries.first
        let scale = matched?.backingScaleFactor ?? 2.0
        let displayID = matched?.displayID ?? CGMainDisplayID()
        let displayFrame = matched?.appKitFrame ?? appKitFrame

        let filter = SCContentFilter(desktopIndependentWindow: targetWindow)
        let config = SCStreamConfiguration()
        config.width = max(2, Int((appKitFrame.width * scale).rounded()) & ~1)
        config.height = max(2, Int((appKitFrame.height * scale).rounded()) & ~1)
        config.showsCursor = false
        config.scalesToFit = true
        config.captureResolution = .best
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.ignoreShadowsSingleWindow = true

        var resolvedAppKitFrame = appKitFrame
        let image: CGImage
        do {
            image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            AppLogger.capture.warning("captureFrontmostWindow single-window capture failed (\(error.localizedDescription, privacy: .public)); attempting display-crop fallback")
            if let fallback = try await captureWindowViaDisplayCropFallback(
                targetAppKitFrame: appKitFrame,
                displayID: displayID,
                displayFrame: displayFrame,
                scale: scale,
                shareableContent: content,
                ownPID: ownPID
            ) {
                image = fallback.image
                resolvedAppKitFrame = fallback.croppedAppKitFrame
            } else {
                AppLogger.capture.error("captureFrontmostWindow captureImage failed: \(error.localizedDescription, privacy: .public)")
                throw Self.mapCaptureError(error)
            }
        }
        let localRect = CoordinateMapper.globalToDisplayLocal(resolvedAppKitFrame, displayAppKitFrame: displayFrame)
        let descriptor = CaptureRegionDescriptor(
            displayID: displayID,
            appKitRect: resolvedAppKitFrame,
            displayLocalRect: localRect,
            backingScaleFactor: scale
        )
        let owner = targetWindow.owningApplication?.applicationName ?? "活动窗口"
        let title = (targetWindow.title?.isEmpty == false) ? "\(owner) — \(targetWindow.title!)" : owner

        return CapturedImageAsset(
            cgImage: image,
            logicalSize: resolvedAppKitFrame.size,
            backingScaleFactor: scale,
            region: descriptor,
            sourceTitle: title
        )
    }

    private func captureWindowViaDisplayCropFallback(
        targetAppKitFrame: CGRect,
        displayID: CGDirectDisplayID,
        displayFrame: CGRect,
        scale: CGFloat,
        shareableContent: SCShareableContent,
        ownPID: pid_t
    ) async throws -> (image: CGImage, croppedAppKitFrame: CGRect)? {
        guard let scDisplay = shareableContent.displays.first(where: { $0.displayID == displayID })
            ?? shareableContent.displays.first else {
            return nil
        }
        let visibleAppKit = targetAppKitFrame.intersection(displayFrame)
        guard !visibleAppKit.isNull, visibleAppKit.width >= 2, visibleAppKit.height >= 2 else {
            return nil
        }

        let excludedApps = shareableContent.applications.filter { $0.processID == ownPID }
        let displayFilter = SCContentFilter(
            display: scDisplay,
            excludingApplications: excludedApps,
            exceptingWindows: []
        )
        let config = SCStreamConfiguration()
        config.width = max(2, Int((displayFrame.width * scale).rounded()) & ~1)
        config.height = max(2, Int((displayFrame.height * scale).rounded()) & ~1)
        config.showsCursor = false
        config.scalesToFit = true
        config.captureResolution = .best
        config.pixelFormat = kCVPixelFormatType_32BGRA

        let displayImage = try await SCScreenshotManager.captureImage(contentFilter: displayFilter, configuration: config)
        let localAppKit = CoordinateMapper.globalToDisplayLocal(visibleAppKit, displayAppKitFrame: displayFrame)
        let pixelRect = CoordinateMapper.displayLocalToImagePixelRect(
            localAppKit,
            displaySize: displayFrame.size,
            imagePixelSize: CGSize(width: displayImage.width, height: displayImage.height)
        )
        guard pixelRect.width >= 2, pixelRect.height >= 2,
              let cropped = displayImage.cropping(to: pixelRect) else {
            return nil
        }
        return (cropped, visibleAppKit)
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
