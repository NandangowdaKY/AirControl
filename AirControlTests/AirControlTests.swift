import Foundation
import CoreGraphics
import AVFoundation
import Testing
@testable import AirControl

@MainActor
final class MockPermissionManager: PermissionProviding {
    var cameraStatus: PermissionStatus
    var microphoneStatus: PermissionStatus
    var speechStatus: PermissionStatus
    var accessibilityStatus: PermissionStatus

    init(
        camera: PermissionStatus = .granted,
        microphone: PermissionStatus = .granted,
        speech: PermissionStatus = .granted,
        accessibility: PermissionStatus = .granted
    ) {
        self.cameraStatus = camera
        self.microphoneStatus = microphone
        self.speechStatus = speech
        self.accessibilityStatus = accessibility
    }

    func refreshStatuses() {}

    func status(for kind: PermissionKind) -> PermissionStatus {
        switch kind {
        case .camera: return cameraStatus
        case .microphone: return microphoneStatus
        case .speechRecognition: return speechStatus
        case .accessibility: return accessibilityStatus
        }
    }

    func missingPermissions(for mode: InputMode) -> [PermissionKind] {
        var missing: [PermissionKind] = []
        if mode.requiresCamera && !cameraStatus.isGranted { missing.append(.camera) }
        if mode.requiresVoice {
            if !microphoneStatus.isGranted { missing.append(.microphone) }
            if !speechStatus.isGranted { missing.append(.speechRecognition) }
        }
        return missing
    }

    func requestCameraAccess() async {}
    func requestMicrophoneAccess() async {}
    func requestSpeechAccess() async {}
    func promptAccessibilityAccess() {}
    func openSystemSettings(for kind: PermissionKind) {}
}

@MainActor
final class MockCameraService: CameraServiceProtocol {
    private(set) var isRunning = false
    var previewSession: AVCaptureSession? { nil }
    func setFrameHandler(_ handler: (@Sendable (SendablePixelBuffer, Date) -> Void)?) {}
    func start() async throws { isRunning = true }
    func pause() { isRunning = false }
    func stop() { isRunning = false }
}

@MainActor
struct AirControlPhase1Tests {

    private func makeIsolatedSettings() -> (UserSettings, UserDefaults, String) {
        let suiteName = "com.nandan.AirControl.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let settings = UserSettings(defaults: defaults)
        return (settings, defaults, suiteName)
    }

    @Test("Coordinator starts, pauses, resumes, and stops cleanly when permissions are granted")
    func lifecycleTransitions() async {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        settings.activeMode = .combined
        let coordinator = AirControlCoordinator(
            settings: settings,
            permissions: MockPermissionManager(),
            cameraService: MockCameraService()
        )

        #expect(coordinator.state == .idle)

        await coordinator.start()
        #expect(coordinator.state == .active)
        #expect(coordinator.isCameraActive)
        #expect(coordinator.isMicrophoneActive)

        coordinator.pause()
        #expect(coordinator.state == .paused)
        #expect(!coordinator.isCameraActive)
        #expect(!coordinator.isMicrophoneActive)

        await coordinator.resume()
        #expect(coordinator.state == .active)

        coordinator.stop()
        #expect(coordinator.state == .idle)
    }

    @Test("Coordinator blocks start when required camera permission is denied")
    func permissionGating() async {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        settings.activeMode = .gestureOnly
        let permissions = MockPermissionManager(camera: .denied)
        let coordinator = AirControlCoordinator(
            settings: settings,
            permissions: permissions,
            cameraService: MockCameraService()
        )

        await coordinator.start()
        #expect(coordinator.state == .permissionNeeded(missing: [.camera]))
        #expect(!coordinator.isCameraActive)
    }

    @Test("Emergency Stop halts active session immediately")
    func emergencyStopHaltsImmediately() async {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let coordinator = AirControlCoordinator(
            settings: settings,
            permissions: MockPermissionManager(),
            cameraService: MockCameraService()
        )

        await coordinator.start()
        #expect(coordinator.state == .active)

        coordinator.emergencyStop()
        #expect(coordinator.state == .idle)
        #expect(!coordinator.isCameraActive)
        #expect(!coordinator.isMicrophoneActive)
    }

    @Test("UserSettings persists values and resets cleanly")
    func settingsPersistence() {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        settings.pointerSpeed = 1.75
        settings.actionCooldownMs = 500
        settings.appearance = .dark

        let reloaded = UserSettings(defaults: defaults)
        #expect(reloaded.pointerSpeed == 1.75)
        #expect(reloaded.actionCooldownMs == 500)
        #expect(reloaded.appearance == .dark)

        reloaded.resetToDefaults()
        #expect(reloaded.pointerSpeed == 1.0)
        #expect(reloaded.actionCooldownMs == 350)
        #expect(reloaded.appearance == .system)
    }

    @Test("CommandEngine enforces confidence, cooldown, allow-list, and sensitive confirmation")
    func commandEngineSafetyRules() {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        settings.minimumConfidence = 0.8
        settings.actionCooldownMs = 500
        settings.requireConfirmationForSensitive = true

        let engine = CommandEngine()
        let t0 = Date(timeIntervalSince1970: 1_000)

        let lowConfidence = GestureEvent(type: .pinchClick, confidence: 0.4, timestamp: t0)
        #expect(engine.evaluate(gesture: lowConfidence, systemState: .active, settings: settings) == .rejected(reason: "Confidence below threshold."))

        let validClick = GestureEvent(type: .pinchClick, confidence: 0.95, timestamp: t0)
        if case .approved(let req) = engine.evaluate(gesture: validClick, systemState: .active, settings: settings) {
            #expect(req.action == .leftClick)
        } else {
            Issue.record("Expected valid click to be approved")
        }

        let rapidRepeat = GestureEvent(type: .pinchClick, confidence: 0.95, timestamp: t0.addingTimeInterval(0.1))
        #expect(engine.evaluate(gesture: rapidRepeat, systemState: .active, settings: settings) == .rejected(reason: "Cooldown active."))

        let unknownVoice = VoiceCommand(phrase: "rm -rf everything", confidence: 0.99, timestamp: t0.addingTimeInterval(1.0))
        #expect(engine.evaluate(voiceCommand: unknownVoice, systemState: .active, settings: settings) == .rejected(reason: "Command not in allow-list."))

        let sensitiveVoice = VoiceCommand(phrase: "delete item", confidence: 0.99, timestamp: t0.addingTimeInterval(2.0))
        if case .requiresConfirmation(let req) = engine.evaluate(voiceCommand: sensitiveVoice, systemState: .active, settings: settings) {
            #expect(req.action == .deleteItem)
            #expect(req.requiresConfirmation)
        } else {
            Issue.record("Expected sensitive action to require confirmation")
        }
    }
}

struct AirControlPhase2GestureTests {

    @Test("CalibrationMapper converts mirrored Vision bottom-left to screen top-left and clamps edges")
    func calibrationCoordinateMapping() {
        // Vision bottom-right (1, 0) mirrored becomes display top-left? No: x = 1-1 = 0, y = 1-0 = 1 (bottom-left)
        let mirroredPoint = CalibrationMapper.visionToDisplayNormalized(
            visionPoint: CGPoint(x: 0.2, y: 0.8),
            mirrored: true
        )
        #expect(abs(mirroredPoint.x - 0.8) < 0.0001)
        #expect(abs(mirroredPoint.y - 0.2) < 0.0001)

        let region = CalibrationRegion(minX: 0.2, maxX: 0.8, minY: 0.2, maxY: 0.8)
        let topRight = CalibrationMapper.mapToCalibratedScreenNormalized(
            displayPoint: CGPoint(x: 0.8, y: 0.2),
            region: region,
            pointerSpeed: 1.0
        )
        #expect(abs(topRight.x - 1.0) < 0.0001)
        #expect(abs(topRight.y - 0.0) < 0.0001)

        // Out-of-bounds clamps safely to [0, 1]
        let clamped = CalibrationMapper.mapToCalibratedScreenNormalized(
            displayPoint: CGPoint(x: 0.99, y: 0.01),
            region: region,
            pointerSpeed: 1.0
        )
        #expect(clamped.x == 1.0)
        #expect(clamped.y == 0.0)
    }

    @Test("CursorSmoother filters micro-jitter and smoothly interpolates larger motion")
    func cursorSmoothingBehavior() {
        var smoother = CursorSmoother(alpha: 0.5, deadzone: 0.01)
        let p0 = smoother.smooth(CGPoint(x: 0.5, y: 0.5))
        #expect(p0 == CGPoint(x: 0.5, y: 0.5))

        // Tiny jitter within deadzone should be ignored
        let pJitter = smoother.smooth(CGPoint(x: 0.503, y: 0.502))
        #expect(pJitter == CGPoint(x: 0.5, y: 0.5))

        // Larger jump moves halfway with alpha = 0.5
        let pMoved = smoother.smooth(CGPoint(x: 0.7, y: 0.5))
        #expect(abs(pMoved.x - 0.6) < 0.0001)
        #expect(abs(pMoved.y - 0.5) < 0.0001)
    }

    @Test("GestureClassifier enforces pinch hold duration and fires once until released")
    func pinchHoldAndLatchSafety() {
        var classifier = GestureClassifier()
        let config = GestureClassifierConfig(
            pinchThreshold: 0.06,
            holdDurationSeconds: 0.15,
            pointerSpeed: 1.0,
            smoothingFactor: 0.5,
            calibrationRegion: CalibrationRegion(padding: 0.15),
            scrollSensitivity: 1.0
        )
        let t0 = Date(timeIntervalSince1970: 2_000)

        func makePinchFrame(at time: Date, dist: Double) -> HandFrameFeatures {
            HandFrameFeatures(
                indexTip: CGPoint(x: 0.5, y: 0.5),
                thumbTip: CGPoint(x: 0.5 - dist, y: 0.5),
                middleTip: CGPoint(x: 0.7, y: 0.5),
                indexMCP: CGPoint(x: 0.5, y: 0.7),
                middleMCP: CGPoint(x: 0.65, y: 0.7),
                ringTip: CGPoint(x: 0.6, y: 0.75),
                ringMCP: CGPoint(x: 0.6, y: 0.7),
                littleTip: CGPoint(x: 0.65, y: 0.75),
                littleMCP: CGPoint(x: 0.65, y: 0.7),
                confidence: 0.95,
                timestamp: time
            )
        }

        // Frame 1: pinch begins -> holding, no click yet
        let out1 = classifier.process(features: makePinchFrame(at: t0, dist: 0.02), config: config)
        #expect(out1.poseState == .pinchHolding)
        #expect(out1.events.isEmpty)

        // Frame 2: held past 150ms -> fires exactly 1 pinchClick
        let out2 = classifier.process(features: makePinchFrame(at: t0.addingTimeInterval(0.20), dist: 0.02), config: config)
        #expect(out2.poseState == .pinchClick)
        #expect(out2.events.count == 1)
        #expect(out2.events.first?.type == .pinchClick)

        // Frame 3: still pinched -> latched, must NOT repeat click
        let out3 = classifier.process(features: makePinchFrame(at: t0.addingTimeInterval(0.35), dist: 0.02), config: config)
        #expect(out3.poseState == .pinchClick)
        #expect(out3.events.isEmpty)

        // Frame 4: fingers open -> resets latch back to pointer mode
        let out4 = classifier.process(features: makePinchFrame(at: t0.addingTimeInterval(0.50), dist: 0.15), config: config)
        #expect(out4.poseState == .pointer)
    }

    @Test("GestureClassifier triggers rightClick on thumb-middle pinch")
    func rightClickGesture() {
        var classifier = GestureClassifier()
        let config = GestureClassifierConfig(
            pinchThreshold: 0.06,
            holdDurationSeconds: 0.12,
            pointerSpeed: 1.0,
            smoothingFactor: 0.5,
            calibrationRegion: CalibrationRegion(padding: 0.15),
            scrollSensitivity: 1.0
        )
        let t0 = Date(timeIntervalSince1970: 3_000)

        let frame1 = HandFrameFeatures(
            indexTip: CGPoint(x: 0.4, y: 0.4),
            thumbTip: CGPoint(x: 0.55, y: 0.5),
            middleTip: CGPoint(x: 0.57, y: 0.5),
            indexMCP: CGPoint(x: 0.4, y: 0.65),
            middleMCP: CGPoint(x: 0.55, y: 0.65),
            ringTip: CGPoint(x: 0.65, y: 0.7),
            ringMCP: CGPoint(x: 0.65, y: 0.65),
            littleTip: CGPoint(x: 0.7, y: 0.7),
            littleMCP: CGPoint(x: 0.7, y: 0.65),
            confidence: 0.92,
            timestamp: t0
        )
        _ = classifier.process(features: frame1, config: config)

        let frame2 = HandFrameFeatures(
            indexTip: frame1.indexTip,
            thumbTip: frame1.thumbTip,
            middleTip: frame1.middleTip,
            indexMCP: frame1.indexMCP,
            middleMCP: frame1.middleMCP,
            ringTip: frame1.ringTip,
            ringMCP: frame1.ringMCP,
            littleTip: frame1.littleTip,
            littleMCP: frame1.littleMCP,
            confidence: 0.92,
            timestamp: t0.addingTimeInterval(0.18)
        )
        let out2 = classifier.process(features: frame2, config: config)
        #expect(out2.poseState == .rightClick)
        #expect(out2.events.first?.type == .rightClick)
    }
}
