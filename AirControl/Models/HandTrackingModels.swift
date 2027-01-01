import Foundation
import CoreGraphics

struct HandLandmarkPoint: Identifiable, Equatable, Sendable {
    let id: String
    /// Normalized coordinates in display-ready view space:
    /// x in [0, 1] left-to-right (mirrored if enabled), y in [0, 1] top-to-bottom.
    let point: CGPoint
    let confidence: Float
}

struct CalibrationRegion: Equatable, Codable, Sendable {
    var minX: Double
    var maxX: Double
    var minY: Double
    var maxY: Double

    init(padding: Double) {
        let clamped = min(max(padding, 0.05), 0.35)
        self.minX = clamped
        self.maxX = 1.0 - clamped
        self.minY = clamped
        self.maxY = 1.0 - clamped
    }

    init(minX: Double, maxX: Double, minY: Double, maxY: Double) {
        self.minX = minX
        self.maxX = maxX
        self.minY = minY
        self.maxY = maxY
    }
}

enum DetectedPoseState: String, Equatable, Sendable {
    case noHand = "No Hand Detected"
    case pointer = "Pointer Tracking"
    case pinchHolding = "Pinch Holding…"
    case pinchClick = "Left Click (Pinch)"
    case rightClickHolding = "Right-Click Holding…"
    case rightClick = "Right Click"
    case scrolling = "Two-Finger Scroll"
    case dragging = "Dragging"
}

struct HandPoseSnapshot: Equatable, Sendable {
    let isHandDetected: Bool
    let landmarks: [HandLandmarkPoint]
    let indexTip: CGPoint?
    let thumbTip: CGPoint?
    let middleTip: CGPoint?
    let confidence: Double
    let poseState: DetectedPoseState
    let timestamp: Date

    static let empty = HandPoseSnapshot(
        isHandDetected: false,
        landmarks: [],
        indexTip: nil,
        thumbTip: nil,
        middleTip: nil,
        confidence: 0,
        poseState: .noHand,
        timestamp: .distantPast
    )
}
