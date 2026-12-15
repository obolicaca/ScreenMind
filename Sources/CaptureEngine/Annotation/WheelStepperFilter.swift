import CoreGraphics
import Foundation

/// Anti-jitter scroll-wheel accumulator tuned for macOS trackpads and discrete mouse wheels.
/// Prevents rapid jitter or momentum overshoot when adjusting brush thickness, eraser diameter, or blur strength.
public struct WheelStepperFilter: Sendable {
    public let preciseThreshold: CGFloat
    private var accumulator: CGFloat = 0

    public init(preciseThreshold: CGFloat = 8.0) {
        self.preciseThreshold = max(1.0, preciseThreshold)
    }

    /// Consumes a scroll delta and returns integer step delta (`-N ... +N`).
    /// Returns `0` during trackpad momentum inertia or sub-threshold micro-jitters.
    public mutating func consume(
        deltaY: CGFloat,
        isPrecise: Bool,
        isMomentum: Bool = false
    ) -> Int {
        if isMomentum {
            accumulator = 0
            return 0
        }
        guard abs(deltaY) > 0.001 else { return 0 }

        if !isPrecise {
            accumulator = 0
            return deltaY > 0 ? 1 : -1
        }

        // Flip direction resets residual accumulation so directional reversals feel crisp.
        if (accumulator > 0 && deltaY < 0) || (accumulator < 0 && deltaY > 0) {
            accumulator = 0
        }

        accumulator += deltaY
        var steps = 0
        while abs(accumulator) >= preciseThreshold {
            if accumulator > 0 {
                steps += 1
                accumulator -= preciseThreshold
            } else {
                steps -= 1
                accumulator += preciseThreshold
            }
        }
        return steps
    }

    public mutating func reset() {
        accumulator = 0
    }

    // MARK: - Domain Clamps

    public static func adjustLineWidth(_ current: CGFloat, steps: Int) -> CGFloat {
        min(18.0, max(1.0, (current + CGFloat(steps)).rounded()))
    }

    public static func adjustEraserDiameter(_ current: CGFloat, steps: Int) -> CGFloat {
        min(48.0, max(3.0, (current + CGFloat(steps * 2)).rounded()))
    }

    public static func adjustBlurRadius(_ current: CGFloat, steps: Int) -> CGFloat {
        min(42.0, max(4.0, (current + CGFloat(steps * 2)).rounded()))
    }

    public static func adjustPinScale(_ current: CGFloat, steps: Int) -> CGFloat {
        let next = current + CGFloat(steps) * 0.06
        return min(2.0, max(0.35, (next * 100).rounded() / 100))
    }

    public static func adjustPinOpacity(_ current: CGFloat, steps: Int) -> CGFloat {
        let next = current + CGFloat(steps) * 0.05
        return min(1.0, max(0.25, (next * 100).rounded() / 100))
    }
}
