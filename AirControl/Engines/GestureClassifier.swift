import Foundation
import CoreGraphics

struct GestureClassifierConfig: Sendable {
    var pinchThreshold: Double
    var holdDurationSeconds: Double
    var pointerSpeed: Double
    var smoothingFactor: Double
    var calibrationRegion: CalibrationRegion
    var scrollSensitivity: Double
}

struct HandFrameFeatures: Sendable {
    let indexTip: CGPoint?
    let thumbTip: CGPoint?
    let middleTip: CGPoint?
    let indexMCP: CGPoint?
    let middleMCP: CGPoint?
    let ringTip: CGPoint?
    let ringMCP: CGPoint?
    let littleTip: CGPoint?
    let littleMCP: CGPoint?
    let confidence: Double
    let timestamp: Date
}

struct GestureClassifierOutput: Sendable {
    let poseState: DetectedPoseState
    let events: [GestureEvent]
}

/// Stateful gesture classifier with hold-time debouncing, latch-until-release click safety,
/// and two-finger vertical scrolling.
struct GestureClassifier: Sendable {
    private var smoother = CursorSmoother()

    private var pinchStartTime: Date?
    private var pinchLatched = false

    private var rightClickStartTime: Date?
    private var rightClickLatched = false

    private var lastScrollY: Double?
    private var lastScrollEmitTime: Date?

    mutating func reset() {
        smoother.reset()
        pinchStartTime = nil
        pinchLatched = false
        rightClickStartTime = nil
        rightClickLatched = false
        lastScrollY = nil
        lastScrollEmitTime = nil
    }

    mutating func process(
        features: HandFrameFeatures,
        config: GestureClassifierConfig
    ) -> GestureClassifierOutput {
        guard let indexTip = features.indexTip else {
            reset()
            return GestureClassifierOutput(poseState: .noHand, events: [])
        }

        smoother.alpha = config.smoothingFactor

        var events: [GestureEvent] = []
        let releaseThreshold = config.pinchThreshold * 1.45

        let thumbIndexDist = distance(features.thumbTip, indexTip)
        let thumbMiddleDist = distance(features.thumbTip, features.middleTip)

        // 1. Check Left Pinch (Thumb + Index)
        if let d = thumbIndexDist, d < config.pinchThreshold {
            rightClickStartTime = nil
            lastScrollY = nil

            if pinchLatched {
                return GestureClassifierOutput(poseState: .pinchClick, events: [])
            }

            if let start = pinchStartTime {
                if features.timestamp.timeIntervalSince(start) >= config.holdDurationSeconds {
                    pinchLatched = true
                    events.append(
                        GestureEvent(
                            type: .pinchClick,
                            confidence: features.confidence,
                            normalizedPosition: nil,
                            timestamp: features.timestamp
                        )
                    )
                    return GestureClassifierOutput(poseState: .pinchClick, events: events)
                }
                return GestureClassifierOutput(poseState: .pinchHolding, events: [])
            } else {
                pinchStartTime = features.timestamp
                return GestureClassifierOutput(poseState: .pinchHolding, events: [])
            }
        } else if let d = thumbIndexDist, d > releaseThreshold {
            pinchStartTime = nil
            pinchLatched = false
        }

        // 2. Check Right-Click Pinch (Thumb + Middle)
        if let d = thumbMiddleDist, d < config.pinchThreshold {
            lastScrollY = nil

            if rightClickLatched {
                return GestureClassifierOutput(poseState: .rightClick, events: [])
            }

            if let start = rightClickStartTime {
                if features.timestamp.timeIntervalSince(start) >= config.holdDurationSeconds {
                    rightClickLatched = true
                    events.append(
                        GestureEvent(
                            type: .rightClick,
                            confidence: features.confidence,
                            normalizedPosition: nil,
                            timestamp: features.timestamp
                        )
                    )
                    return GestureClassifierOutput(poseState: .rightClick, events: events)
                }
                return GestureClassifierOutput(poseState: .rightClickHolding, events: [])
            } else {
                rightClickStartTime = features.timestamp
                return GestureClassifierOutput(poseState: .rightClickHolding, events: [])
            }
        } else if let d = thumbMiddleDist, d > releaseThreshold {
            rightClickStartTime = nil
            rightClickLatched = false
        }

        // 3. Check Two-Finger Scroll Pose (Index + Middle extended & close together, Ring & Little curled)
        if isTwoFingerScrollPose(features), let middleTip = features.middleTip {
            let midY = (indexTip.y + middleTip.y) * 0.5
            defer { lastScrollY = midY }

            if let prevY = lastScrollY {
                let deltaY = midY - prevY
                let minDelta = max(0.012 / max(config.scrollSensitivity, 0.5), 0.006)
                let canEmit = lastScrollEmitTime.map {
                    features.timestamp.timeIntervalSince($0) >= 0.08
                } ?? true

                if abs(deltaY) >= minDelta && canEmit {
                    lastScrollEmitTime = features.timestamp
                    let scrollType: GestureType = deltaY > 0 ? .scrollDown : .scrollUp
                    events.append(
                        GestureEvent(
                            type: scrollType,
                            confidence: features.confidence,
                            normalizedPosition: nil,
                            timestamp: features.timestamp
                        )
                    )
                }
            }
            return GestureClassifierOutput(poseState: .scrolling, events: events)
        } else {
            lastScrollY = nil
        }

        // 4. Default: Pointer tracking using calibrated & smoothed index tip
        let calibrated = CalibrationMapper.mapToCalibratedScreenNormalized(
            displayPoint: indexTip,
            region: config.calibrationRegion,
            pointerSpeed: config.pointerSpeed
        )
        let smoothed = smoother.smooth(calibrated)
        events.append(
            GestureEvent(
                type: .pointerMove,
                confidence: features.confidence,
                normalizedPosition: smoothed,
                timestamp: features.timestamp
            )
        )
        return GestureClassifierOutput(poseState: .pointer, events: events)
    }

    private func isTwoFingerScrollPose(_ f: HandFrameFeatures) -> Bool {
        guard let indexTip = f.indexTip,
              let middleTip = f.middleTip,
              let indexMCP = f.indexMCP,
              let middleMCP = f.middleMCP else {
            return false
        }

        // In display-ready normalized coordinates (y = 0 at top), extended finger has tip.y < mcp.y
        let indexExtended = indexTip.y < (indexMCP.y - 0.05)
        let middleExtended = middleTip.y < (middleMCP.y - 0.05)
        let fingersClose = hypot(indexTip.x - middleTip.x, indexTip.y - middleTip.y) < 0.09

        let ringCurled: Bool = {
            guard let tip = f.ringTip, let mcp = f.ringMCP else { return true }
            return tip.y > (mcp.y - 0.03)
        }()

        let littleCurled: Bool = {
            guard let tip = f.littleTip, let mcp = f.littleMCP else { return true }
            return tip.y > (mcp.y - 0.03)
        }()

        return indexExtended && middleExtended && fingersClose && ringCurled && littleCurled
    }

    private func distance(_ a: CGPoint?, _ b: CGPoint?) -> Double? {
        guard let a, let b else { return nil }
        return hypot(a.x - b.x, a.y - b.y)
    }
}
