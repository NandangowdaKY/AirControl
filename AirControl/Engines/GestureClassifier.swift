import Foundation
import CoreGraphics

struct GestureClassifierConfig: Sendable {
    var pinchThreshold: Double
    var holdDurationSeconds: Double
    var pointerSpeed: Double
    var smoothingFactor: Double
    var calibrationRegion: CalibrationRegion
    var scrollSensitivity: Double
    var dragEnabled: Bool

    init(
        pinchThreshold: Double,
        holdDurationSeconds: Double,
        pointerSpeed: Double,
        smoothingFactor: Double,
        calibrationRegion: CalibrationRegion,
        scrollSensitivity: Double,
        dragEnabled: Bool = false
    ) {
        self.pinchThreshold = pinchThreshold
        self.holdDurationSeconds = holdDurationSeconds
        self.pointerSpeed = pointerSpeed
        self.smoothingFactor = smoothingFactor
        self.calibrationRegion = calibrationRegion
        self.scrollSensitivity = scrollSensitivity
        self.dragEnabled = dragEnabled
    }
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
/// pinch-and-hold drag-and-drop, and forgiving two-finger vertical scrolling.
struct GestureClassifier: Sendable {
    private var smoother = CursorSmoother()

    private var pinchStartTime: Date?
    private var pinchLatched = false
    private var isDragging = false
    private var dragOrigin: CGPoint?

    private var rightClickStartTime: Date?
    private var rightClickLatched = false

    private var lastScrollY: Double?
    private var lastScrollEmitTime: Date?

    mutating func reset() {
        smoother.reset()
        pinchStartTime = nil
        pinchLatched = false
        isDragging = false
        dragOrigin = nil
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

        // 1. Check Left Pinch (Thumb + Index) & optional Drag-and-Drop
        if let d = thumbIndexDist, d < config.pinchThreshold {
            rightClickStartTime = nil
            lastScrollY = nil

            if pinchLatched {
                if config.dragEnabled, let start = pinchStartTime {
                    let calibrated = CalibrationMapper.mapToCalibratedScreenNormalized(
                        displayPoint: indexTip,
                        region: config.calibrationRegion,
                        pointerSpeed: config.pointerSpeed
                    )
                    let smoothed = smoother.smooth(calibrated)

                    if isDragging {
                        events.append(
                            GestureEvent(
                                type: .dragMove,
                                confidence: features.confidence,
                                normalizedPosition: smoothed,
                                timestamp: features.timestamp
                            )
                        )
                        return GestureClassifierOutput(poseState: .dragging, events: events)
                    } else if features.timestamp.timeIntervalSince(start) >= 0.45 {
                        let origin = dragOrigin ?? smoothed
                        dragOrigin = origin
                        if hypot(smoothed.x - origin.x, smoothed.y - origin.y) >= 0.025 {
                            isDragging = true
                            events.append(
                                GestureEvent(
                                    type: .dragStart,
                                    confidence: features.confidence,
                                    normalizedPosition: smoothed,
                                    timestamp: features.timestamp
                                )
                            )
                            return GestureClassifierOutput(poseState: .dragging, events: events)
                        }
                    }
                }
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
        } else if thumbIndexDist == nil || (thumbIndexDist ?? 1.0) > releaseThreshold {
            if isDragging {
                let calibrated = CalibrationMapper.mapToCalibratedScreenNormalized(
                    displayPoint: indexTip,
                    region: config.calibrationRegion,
                    pointerSpeed: config.pointerSpeed
                )
                let smoothed = smoother.smooth(calibrated)
                events.append(
                    GestureEvent(
                        type: .dragEnd,
                        confidence: features.confidence,
                        normalizedPosition: smoothed,
                        timestamp: features.timestamp
                    )
                )
                isDragging = false
                dragOrigin = nil
                pinchStartTime = nil
                pinchLatched = false
                return GestureClassifierOutput(poseState: .pointer, events: events)
            }
            pinchStartTime = nil
            pinchLatched = false
            dragOrigin = nil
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
        } else if thumbMiddleDist == nil || (thumbMiddleDist ?? 1.0) > releaseThreshold {
            rightClickStartTime = nil
            rightClickLatched = false
        }

        // 3. Check Two-Finger Scroll Pose (forgiving tuned pose)
        if isTwoFingerScrollPose(features), let middleTip = features.middleTip {
            let midY = (indexTip.y + middleTip.y) * 0.5
            defer { lastScrollY = midY }

            if let prevY = lastScrollY {
                let deltaY = midY - prevY
                let minDelta = max(0.008 / max(config.scrollSensitivity, 0.5), 0.004)
                let canEmit = lastScrollEmitTime.map {
                    features.timestamp.timeIntervalSince($0) >= 0.06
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

        let indexExtended = indexTip.y < (indexMCP.y - 0.035)
        let middleExtended = middleTip.y < (middleMCP.y - 0.035)
        let fingersClose = hypot(indexTip.x - middleTip.x, indexTip.y - middleTip.y) < 0.13

        let ringCurled: Bool = {
            guard let tip = f.ringTip, let mcp = f.ringMCP else { return true }
            return tip.y > (mcp.y - 0.04)
        }()

        let littleCurled: Bool = {
            guard let tip = f.littleTip, let mcp = f.littleMCP else { return true }
            return tip.y > (mcp.y - 0.04)
        }()

        return indexExtended && middleExtended && fingersClose && ringCurled && littleCurled
    }

    private func distance(_ a: CGPoint?, _ b: CGPoint?) -> Double? {
        guard let a, let b else { return nil }
        return hypot(a.x - b.x, a.y - b.y)
    }
}
