import CoreGraphics
import Foundation

/// Resolves the topmost visible window under a cursor point using pre-ordered z-order window metadata,
/// and filters out non-user macOS system/Stage Manager chrome windows (`WindowManager`, off-screen strips, etc.).
public enum WindowHitDetector {
    /// Minimum valid window dimension (in points) eligible for hover auto-snapping.
    public static let minimumWindowDimension: CGFloat = 24

    /// Minimum visible on-display intersection (in points) required for frontmost active-window capture (`⌥⌘A`).
    public static let minimumCaptureWindowDimension: CGFloat = 60

    /// Non-user macOS system chrome & Stage Manager bundle IDs that must never be treated as the frontmost user window.
    public static let excludedSystemBundleIDs: Set<String> = [
        "com.apple.WindowManager",
        "com.apple.dock",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.UserNotificationCenter",
        "com.apple.systemuiserver",
        "com.apple.Spotlight",
        "com.apple.loginwindow",
        "com.apple.Wallpaper",
        "com.apple.wallpaper.agent"
    ]

    /// Fallback owner-name exclusions when bundle ID is unavailable (e.g. `CGWindowListCopyWindowInfo` dicts).
    public static let excludedSystemOwnerNames: Set<String> = [
        "WindowManager",
        "Window Server",
        "Dock",
        "程序坞",
        "Control Center",
        "控制中心",
        "Notification Center",
        "通知中心",
        "UserNotificationCenter",
        "SystemUIServer",
        "Spotlight",
        "聚焦",
        "Wallpaper",
        "墙纸"
    ]

    /// Returns `true` if a bundle ID or owner name represents non-user macOS system chrome / Stage Manager UI.
    public static func isSystemChromeApp(bundleID: String?, ownerName: String?) -> Bool {
        if let bundleID, !bundleID.isEmpty, excludedSystemBundleIDs.contains(bundleID) {
            return true
        }
        if let ownerName, !ownerName.isEmpty, excludedSystemOwnerNames.contains(ownerName) {
            return true
        }
        return false
    }

    /// Returns `true` if the window is an eligible, visibly on-display user window (excluding Stage Manager
    /// off-screen strips such as `frame.x = -294`, `Gesture Blocking Overlay`, and `App Icon Window`).
    public static func isEligibleUserWindow(
        ownerBundleID: String?,
        ownerName: String?,
        title: String?,
        appKitFrame: CGRect,
        displayFrames: [CGRect],
        minimumVisibleDimension: CGFloat = minimumWindowDimension
    ) -> Bool {
        guard !isSystemChromeApp(bundleID: ownerBundleID, ownerName: ownerName) else {
            return false
        }
        if let title, title == "Gesture Blocking Overlay" || title == "App Icon Window" {
            return false
        }
        guard appKitFrame.width >= minimumVisibleDimension,
              appKitFrame.height >= minimumVisibleDimension else {
            return false
        }
        guard !displayFrames.isEmpty else { return true }
        return displayFrames.contains { display in
            let visible = appKitFrame.intersection(display)
            return !visible.isNull
                && visible.width >= minimumVisibleDimension
                && visible.height >= minimumVisibleDimension
        }
    }

    /// Lightweight metadata used to deterministically pick the frontmost capturable user window.
    public struct CaptureWindowCandidate: Equatable, Sendable {
        public let windowID: CGWindowID
        public let ownerPID: pid_t
        public let ownerBundleID: String?
        public let ownerName: String
        public let title: String
        public let appKitFrame: CGRect
        public let zOrderRank: Int

        public init(
            windowID: CGWindowID,
            ownerPID: pid_t,
            ownerBundleID: String?,
            ownerName: String,
            title: String,
            appKitFrame: CGRect,
            zOrderRank: Int
        ) {
            self.windowID = windowID
            self.ownerPID = ownerPID
            self.ownerBundleID = ownerBundleID
            self.ownerName = ownerName
            self.title = title
            self.appKitFrame = appKitFrame
            self.zOrderRank = zOrderRank
        }
    }

    /// Picks the best frontmost eligible user window, preferring visible windows owned by `preferredAppPID`
    /// (typically `NSWorkspace.shared.frontmostApplication`) before falling back to highest z-order eligible window.
    public static func selectFrontmostCaptureCandidate(
        from candidates: [CaptureWindowCandidate],
        preferredAppPID: pid_t?,
        displayFrames: [CGRect]
    ) -> CaptureWindowCandidate? {
        let eligible = candidates.filter { candidate in
            isEligibleUserWindow(
                ownerBundleID: candidate.ownerBundleID,
                ownerName: candidate.ownerName,
                title: candidate.title,
                appKitFrame: candidate.appKitFrame,
                displayFrames: displayFrames,
                minimumVisibleDimension: minimumCaptureWindowDimension
            )
        }
        if let preferredAppPID,
           let frontAppMatch = eligible
            .filter({ $0.ownerPID == preferredAppPID })
            .min(by: { $0.zOrderRank < $1.zOrderRank }) {
            return frontAppMatch
        }
        return eligible.min(by: { $0.zOrderRank < $1.zOrderRank })
    }

    /// Returns the frontmost window containing `globalPoint` (in AppKit screen coordinates),
    /// clamped to `displayFrame` so highlight borders stay strictly within the active display.
    public static func hitTest(
        globalPoint: CGPoint,
        windowsFrontToBack: [DetectedWindowInfo],
        displayFrame: CGRect
    ) -> DetectedWindowInfo? {
        for window in windowsFrontToBack {
            guard window.appKitFrame.width >= minimumWindowDimension,
                  window.appKitFrame.height >= minimumWindowDimension else {
                continue
            }
            let clipped = CoordinateMapper.clampedRect(window.appKitFrame, inside: displayFrame)
            guard clipped.width >= minimumWindowDimension,
                  clipped.height >= minimumWindowDimension else {
                continue
            }
            if clipped.contains(globalPoint) {
                return DetectedWindowInfo(
                    id: window.id,
                    ownerName: window.ownerName,
                    title: window.title,
                    appKitFrame: clipped,
                    displayID: window.displayID
                )
            }
        }
        return nil
    }
}
