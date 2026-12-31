import Foundation
import Vision
import CoreGraphics
import Observation

struct VisionDetectionOutput: Sendable {
    let snapshot: HandPoseSnapshot
    let events: [GestureEvent]
}

@MainActor
protocol GestureEngineProtocol: AnyObject {
    var isActive: Bool { get }
    var latestSnapshot: HandPoseSnapshot { get }
    var currentFPS: Double { get }
    func activate()
    func deactivate()
    func updateConfig(_ config: GestureClassifierConfig, mirrored: Bool)
    func setOutputHandler(_ handler: (@MainActor (VisionDetectionOutput) -> Void)?)
    nonisolated func processFrame(_ pixelBuffer: SendablePixelBuffer, timestamp: Date)
}

private final class VisionHandWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.nandan.aircontrol.vision", qos: .userInteractive)
    private let stateLock = NSLock()

    private var isActiveFlag = false
    private var isBusy = false
    private var mirrored = true
    private var config = GestureClassifierConfig(
        pinchThreshold: 0.058,
        holdDurationSeconds: 0.16,
        pointerSpeed: 1.0,
        smoothingFactor: 0.35,
        calibrationRegion: CalibrationRegion(padding: 0.18),
        scrollSensitivity: 1.0
    )
    private var classifier = GestureClassifier()
    private var onResult: (@Sendable (VisionDetectionOutput) -> Void)?

    private let handPoseRequest: VNDetectHumanHandPoseRequest = {
        let req = VNDetectHumanHandPoseRequest()
        req.maximumHandCount = 1
        return req
    }()

    func setActive(_ active: Bool) {
        stateLock.lock()
        isActiveFlag = active
        if !active {
            classifier.reset()
        }
        stateLock.unlock()
    }

    func update(config: GestureClassifierConfig, mirrored: Bool) {
        stateLock.lock()
        self.config = config
        self.mirrored = mirrored
        stateLock.unlock()
    }

    func setResultHandler(_ handler: (@Sendable (VisionDetectionOutput) -> Void)?) {
        stateLock.lock()
        onResult = handler
        stateLock.unlock()
    }

    func submit(_ box: SendablePixelBuffer, timestamp: Date) {
        stateLock.lock()
        guard isActiveFlag, !isBusy else {
            stateLock.unlock()
            return
        }
        isBusy = true
        let activeConfig = config
        let isMirrored = mirrored
        let callback = onResult
        stateLock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            defer {
                self.stateLock.lock()
                self.isBusy = false
                self.stateLock.unlock()
            }

            let output = self.analyze(
                pixelBuffer: box.buffer,
                timestamp: timestamp,
                config: activeConfig,
                mirrored: isMirrored
            )
            callback?(output)
        }
    }

    private func analyze(
        pixelBuffer: CVPixelBuffer,
        timestamp: Date,
        config: GestureClassifierConfig,
        mirrored: Bool
    ) -> VisionDetectionOutput {
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([handPoseRequest])
        } catch {
            return VisionDetectionOutput(snapshot: .empty, events: [])
        }

        guard let observation = handPoseRequest.results?.first,
              let allPoints = try? observation.recognizedPoints(.all) else {
            stateLock.lock()
            classifier.reset()
            stateLock.unlock()
            return VisionDetectionOutput(snapshot: .empty, events: [])
        }

        func convert(_ joint: VNHumanHandPoseObservation.JointName, minConfidence: Float = 0.25) -> CGPoint? {
            guard let pt = allPoints[joint], pt.confidence >= minConfidence else { return nil }
            return CalibrationMapper.visionToDisplayNormalized(
                visionPoint: pt.location,
                mirrored: mirrored
            )
        }

        var landmarks: [HandLandmarkPoint] = []
        landmarks.reserveCapacity(allPoints.count)
        for (joint, pt) in allPoints where pt.confidence >= 0.2 {
            let displayPt = CalibrationMapper.visionToDisplayNormalized(
                visionPoint: pt.location,
                mirrored: mirrored
            )
            landmarks.append(
                HandLandmarkPoint(
                    id: joint.rawValue.rawValue,
                    point: displayPt,
                    confidence: pt.confidence
                )
            )
        }

        let indexTip = convert(.indexTip, minConfidence: 0.12)
        let thumbTip = convert(.thumbTip, minConfidence: 0.12)
        let middleTip = convert(.middleTip, minConfidence: 0.12)
        let tipConf = Double(allPoints[.indexTip]?.confidence ?? 0)
        let confidence = max(Double(observation.confidence), tipConf)

        let features = HandFrameFeatures(
            indexTip: indexTip,
            thumbTip: thumbTip,
            middleTip: middleTip,
            indexMCP: convert(.indexMCP),
            middleMCP: convert(.middleMCP),
            ringTip: convert(.ringTip),
            ringMCP: convert(.ringMCP),
            littleTip: convert(.littleTip),
            littleMCP: convert(.littleMCP),
            confidence: confidence,
            timestamp: timestamp
        )

        stateLock.lock()
        let classified = classifier.process(features: features, config: config)
        stateLock.unlock()

        let snapshot = HandPoseSnapshot(
            isHandDetected: indexTip != nil,
            landmarks: landmarks,
            indexTip: indexTip,
            thumbTip: thumbTip,
            middleTip: middleTip,
            confidence: confidence,
            poseState: classified.poseState,
            timestamp: timestamp
        )

        return VisionDetectionOutput(snapshot: snapshot, events: classified.events)
    }
}

@MainActor
@Observable
final class GestureEngine: GestureEngineProtocol {
    private let worker = VisionHandWorker()

    private(set) var isActive: Bool = false
    private(set) var latestSnapshot: HandPoseSnapshot = .empty
    private(set) var currentFPS: Double = 0

    private var frameCountWindow = 0
    private var fpsWindowStart = Date()
    private var outputHandler: (@MainActor (VisionDetectionOutput) -> Void)?

    init() {
        worker.setResultHandler { [weak self] output in
            Task { @MainActor [weak self] in
                guard let self, self.isActive else { return }
                self.handleWorkerOutput(output)
            }
        }
    }

    func activate() {
        isActive = true
        frameCountWindow = 0
        fpsWindowStart = Date()
        worker.setActive(true)
    }

    func deactivate() {
        isActive = false
        worker.setActive(false)
        latestSnapshot = .empty
        currentFPS = 0
    }

    func updateConfig(_ config: GestureClassifierConfig, mirrored: Bool) {
        worker.update(config: config, mirrored: mirrored)
    }

    func setOutputHandler(_ handler: (@MainActor (VisionDetectionOutput) -> Void)?) {
        outputHandler = handler
    }

    nonisolated func processFrame(_ pixelBuffer: SendablePixelBuffer, timestamp: Date) {
        worker.submit(pixelBuffer, timestamp: timestamp)
    }

    private func handleWorkerOutput(_ output: VisionDetectionOutput) {
        latestSnapshot = output.snapshot
        frameCountWindow += 1
        let elapsed = Date().timeIntervalSince(fpsWindowStart)
        if elapsed >= 0.5 {
            currentFPS = Double(frameCountWindow) / elapsed
            frameCountWindow = 0
            fpsWindowStart = Date()
        }
        outputHandler?(output)
    }
}
