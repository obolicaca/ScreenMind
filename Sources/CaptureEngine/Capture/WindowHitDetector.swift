import CoreGraphics
import Foundation

/// Resolves the topmost visible window under a cursor point using pre-ordered z-order window metadata.
public enum WindowHitDetector {
    /// Minimum valid window dimension (in points) eligible for hover auto-snapping.
    public static let minimumWindowDimension: CGFloat = 24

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
