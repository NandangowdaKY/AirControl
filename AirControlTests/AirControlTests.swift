import Foundation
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
            permissions: MockPermissionManager()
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
        let coordinator = AirControlCoordinator(settings: settings, permissions: permissions)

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
            permissions: MockPermissionManager()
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
