import Foundation
import CoreGraphics

/// Maps normalized hand coordinates into calibrated display-ready [0, 1] space
/// where (0, 0) is top-left and (1, 1) is bottom-right.
struct CalibrationMapper: Sendable {
    static func visionToDisplayNormalized(
        visionPoint: CGPoint,
        mirrored: Bool
    ) -> CGPoint {
        let x = mirrored ? (1.0 - visionPoint.x) : visionPoint.x
        let y = 1.0 - visionPoint.y
        return CGPoint(
            x: min(max(x, 0.0), 1.0),
            y: min(max(y, 0.0), 1.0)
        )
    }

    static func mapToCalibratedScreenNormalized(
        displayPoint: CGPoint,
        region: CalibrationRegion,
        pointerSpeed: Double = 1.0
    ) -> CGPoint {
        let spanX = max(region.maxX - region.minX, 0.05)
        let spanY = max(region.maxY - region.minY, 0.05)

        let rawX = (displayPoint.x - region.minX) / spanX
        let rawY = (displayPoint.y - region.minY) / spanY

        // Apply pointer speed around center (0.5, 0.5) so speed scaling feels natural
        let scaledX = 0.5 + (rawX - 0.5) * pointerSpeed
        let scaledY = 0.5 + (rawY - 0.5) * pointerSpeed

        return CGPoint(
            x: min(max(scaledX, 0.0), 1.0),
            y: min(max(scaledY, 0.0), 1.0)
        )
    }
}

/// Exponential moving average filter with micro-jitter deadzone.
struct CursorSmoother: Sendable {
    private var previousPoint: CGPoint?
    var alpha: Double
    var deadzone: Double

    init(alpha: Double = 0.35, deadzone: Double = 0.0025) {
        self.alpha = min(max(alpha, 0.05), 1.0)
        self.deadzone = max(deadzone, 0.0)
    }

    mutating func smooth(_ target: CGPoint) -> CGPoint {
        guard let prev = previousPoint else {
            previousPoint = target
            return target
        }

        let dx = target.x - prev.x
        let dy = target.y - prev.y
        let distance = hypot(dx, dy)

        if distance < deadzone {
            return prev
        }

        let smoothed = CGPoint(
            x: prev.x + alpha * dx,
            y: prev.y + alpha * dy
        )
        previousPoint = smoothed
        return smoothed
    }

    mutating func reset() {
        previousPoint = nil
    }
}
