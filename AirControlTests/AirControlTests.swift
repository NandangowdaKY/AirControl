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
final class MockSpeechService: SpeechServiceProtocol {
    private(set) var isListening = false
    private(set) var usingOnDeviceRecognition = true
    func setHandlers(
        onTranscript: (@MainActor (SpeechTranscriptUpdate) -> Void)?,
        onAudioLevel: (@MainActor (Float) -> Void)?,
        onError: (@MainActor (String) -> Void)?
    ) {}
    func start(preferOnDevice: Bool) async throws { isListening = true }
    func restartRecognitionSegment() {}
    func pause() { isListening = false }
    func stop() { isListening = false }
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
            cameraService: MockCameraService(),
            speechService: MockSpeechService()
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
            cameraService: MockCameraService(),
            speechService: MockSpeechService()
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
            cameraService: MockCameraService(),
            speechService: MockSpeechService()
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
        settings.requireWakeWord = false
        settings.wakeWord = "jarvis"

        let reloaded = UserSettings(defaults: defaults)
        #expect(reloaded.pointerSpeed == 1.75)
        #expect(reloaded.actionCooldownMs == 500)
        #expect(reloaded.appearance == .dark)
        #expect(reloaded.requireWakeWord == false)
        #expect(reloaded.wakeWord == "jarvis")

        reloaded.resetToDefaults()
        #expect(reloaded.pointerSpeed == 1.0)
        #expect(reloaded.actionCooldownMs == 350)
        #expect(reloaded.appearance == .system)
        #expect(reloaded.requireWakeWord == true)
        #expect(reloaded.wakeWord == "nexus")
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

        let pJitter = smoother.smooth(CGPoint(x: 0.503, y: 0.502))
        #expect(pJitter == CGPoint(x: 0.5, y: 0.5))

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

        let out1 = classifier.process(features: makePinchFrame(at: t0, dist: 0.02), config: config)
        #expect(out1.poseState == .pinchHolding)
        #expect(out1.events.isEmpty)

        let out2 = classifier.process(features: makePinchFrame(at: t0.addingTimeInterval(0.20), dist: 0.02), config: config)
        #expect(out2.poseState == .pinchClick)
        #expect(out2.events.count == 1)
        #expect(out2.events.first?.type == .pinchClick)

        let out3 = classifier.process(features: makePinchFrame(at: t0.addingTimeInterval(0.35), dist: 0.02), config: config)
        #expect(out3.poseState == .pinchClick)
        #expect(out3.events.isEmpty)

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

@MainActor
struct AirControlPhase3VoiceTests {

    private func makeIsolatedSettings() -> (UserSettings, UserDefaults, String) {
        let suiteName = "com.nandan.AirControl.voiceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let settings = UserSettings(defaults: defaults)
        return (settings, defaults, suiteName)
    }

    @Test("VoiceCommandParser deduplicates rolling partial transcripts so a command fires once")
    func rollingTranscriptDeduplication() {
        var parser = VoiceCommandParser()
        let t0 = Date(timeIntervalSince1970: 4_000)

        let p1 = parser.consume(update: SpeechTranscriptUpdate(transcript: "Open", isFinal: false, confidence: 0.9, timestamp: t0))
        #expect(p1 == .noNewInput)

        let p2 = parser.consume(
            update: SpeechTranscriptUpdate(transcript: "Open Safari", isFinal: false, confidence: 0.92, timestamp: t0.addingTimeInterval(0.2)),
            resolveInstalledApp: { $0 == "safari" ? "Safari" : nil }
        )
        if case .matched(let cmd) = p2 {
            #expect(cmd.phrase == "open app Safari")
        } else {
            Issue.record("Expected open app Safari match")
        }

        let p3 = parser.consume(update: SpeechTranscriptUpdate(transcript: "Open Safari", isFinal: true, confidence: 0.95, timestamp: t0.addingTimeInterval(0.4)))
        #expect(p3 == .noNewInput)
    }

    @Test("VoiceCommandParser extracts search queries only once finalized")
    func searchQueryParsing() {
        var parser = VoiceCommandParser()
        let t0 = Date(timeIntervalSince1970: 4_100)

        let partial = parser.consume(update: SpeechTranscriptUpdate(transcript: "Search SwiftUI", isFinal: false, confidence: 0.9, timestamp: t0))
        #expect(partial == .waitingForQuery)

        let finalResult = parser.consume(update: SpeechTranscriptUpdate(transcript: "Search SwiftUI tutorials", isFinal: true, confidence: 0.93, timestamp: t0.addingTimeInterval(0.5)))
        if case .matched(let cmd) = finalResult {
            #expect(cmd.phrase == "search swiftui tutorials")
        } else {
            Issue.record("Expected search command on final transcript")
        }
    }

    @Test("VoiceCommandParser safely flags unclear conversational speech without matching")
    func unclearSpeechHandledSafely() {
        var parser = VoiceCommandParser()
        let result = parser.consume(
            update: SpeechTranscriptUpdate(
                transcript: "Hey what is the weather like today",
                isFinal: true,
                confidence: 0.95,
                timestamp: Date()
            )
        )
        #expect(result == .unclear(rawPhrase: "hey what is the weather like today"))
    }

    @Test("CommandEngine maps Phase 3 allow-listed voice actions cleanly")
    func phase3CommandEngineMapping() {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        settings.actionCooldownMs = 100

        let engine = CommandEngine()
        var t = Date(timeIntervalSince1970: 5_000)

        let cases: [(String, MacAction)] = [
            ("open app Notes", .openApplication(name: "Notes")),
            ("close app WhatsApp", .closeApplication(name: "WhatsApp")),
            ("volume up", .adjustVolume(delta: 10)),
            ("mute", .setMute(true)),
            ("take screenshot", .takeScreenshot),
            ("search swift macos", .webSearch(query: "swift macos"))
        ]

        for (phrase, expected) in cases {
            t = t.addingTimeInterval(0.25)
            let decision = engine.evaluate(
                voiceCommand: VoiceCommand(phrase: phrase, confidence: 0.95, timestamp: t),
                systemState: .active,
                settings: settings
            )
            if case .approved(let req) = decision {
                #expect(req.action == expected)
            } else {
                Issue.record("Expected \(phrase) to map to \(expected)")
            }
        }
    }

    @Test("VoiceEngine activates, processes transcripts, and deactivates cleanly")
    func voiceEngineLifecycle() {
        let engine = VoiceEngine()
        #expect(!engine.isActive)

        engine.activate(usingOnDevice: true, requireWakeWord: true, wakeWord: "nexus")
        #expect(engine.isActive)
        #expect(engine.latestSnapshot.status == .listening)

        let result = engine.processTranscript(
            SpeechTranscriptUpdate(transcript: "Nexus, scroll down", isFinal: false, confidence: 0.96, timestamp: Date()),
            requireWakeWord: true,
            wakeWord: "nexus"
        )
        if case .matched(let cmd) = result {
            #expect(cmd.phrase == "scroll down")
        } else {
            Issue.record("Expected 'Nexus, scroll down' to match")
        }

        engine.deactivate()
        #expect(!engine.isActive)
        #expect(engine.latestSnapshot.status == .standby)
    }

    @Test("VoiceCommandParser matches in-app AirControl navigation and pause/stop commands")
    func inAppAirControlVoiceNavigation() {
        var parser = VoiceCommandParser()
        let t0 = Date(timeIntervalSince1970: 6_000)

        let nav = parser.consume(update: SpeechTranscriptUpdate(transcript: "Open Gesture Control", isFinal: false, confidence: 0.95, timestamp: t0))
        if case .matched(let cmd) = nav {
            #expect(cmd.phrase == "aircontrol section gesture control")
        } else {
            Issue.record("Expected in-app Gesture Control navigation match")
        }

        parser.reset()
        let pauseCmd = parser.consume(update: SpeechTranscriptUpdate(transcript: "Pause control", isFinal: false, confidence: 0.95, timestamp: t0))
        if case .matched(let cmd) = pauseCmd {
            #expect(cmd.phrase == "pause control")
        } else {
            Issue.record("Expected pause control match")
        }
    }

    @Test("VoiceCommandParser dynamically matches any installed Mac app via resolver")
    func dynamicInstalledAppMatching() {
        var parser = VoiceCommandParser()
        let t0 = Date(timeIntervalSince1970: 6_100)

        let result = parser.consume(
            update: SpeechTranscriptUpdate(transcript: "Open Visual Studio Code", isFinal: false, confidence: 0.94, timestamp: t0),
            resolveInstalledApp: { $0 == "visual studio code" ? "Visual Studio Code" : nil }
        )
        if case .matched(let cmd) = result {
            #expect(cmd.phrase == "open app Visual Studio Code")
        } else {
            Issue.record("Expected dynamic app match for Visual Studio Code")
        }
    }

    @Test("Saying 'open setting' opens AirControl Settings while 'open system settings' opens macOS System Settings")
    func singularOpenSettingRoutesToAirControl() {
        var parser = VoiceCommandParser()
        let t0 = Date(timeIntervalSince1970: 7_000)

        let r1 = parser.consume(update: SpeechTranscriptUpdate(transcript: "Open setting", isFinal: false, confidence: 0.95, timestamp: t0))
        if case .matched(let cmd) = r1 {
            #expect(cmd.phrase == "aircontrol section setting")
        } else {
            Issue.record("Expected 'open setting' to route to AirControl Settings")
        }

        parser.reset()
        let r2 = parser.consume(update: SpeechTranscriptUpdate(transcript: "Open system settings", isFinal: false, confidence: 0.95, timestamp: t0))
        if case .matched(let cmd) = r2 {
            #expect(cmd.phrase == "open app System Settings")
        } else {
            Issue.record("Expected 'open system settings' to route to macOS System Settings")
        }
    }

    @Test("CommandEngine maps universal cross-app voice commands cleanly")
    func crossAppVoiceCommands() {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        settings.actionCooldownMs = 50

        let engine = CommandEngine()
        var t = Date(timeIntervalSince1970: 8_000)
        let checks: [(String, MacAction)] = [
            ("press enter", .pressEnter),
            ("escape", .pressEscape),
            ("copy", .copySelection),
            ("paste", .pasteClipboard),
            ("switch app", .switchApp),
            ("go back to previous app", .returnToPreviousApp),
            ("go back to aircontrol", .showAirControl)
        ]

        for (phrase, expected) in checks {
            t = t.addingTimeInterval(0.2)
            let decision = engine.evaluate(
                voiceCommand: VoiceCommand(phrase: phrase, confidence: 0.95, timestamp: t),
                systemState: .active,
                settings: settings
            )
            if case .approved(let req) = decision {
                #expect(req.action == expected)
            } else {
                Issue.record("Expected \(phrase) to map to \(expected)")
            }
        }
    }

    @Test("Wake word 'nexus' gates commands so speech without 'nexus' is ignored")
    func nexusWakeWordGating() {
        var parser = VoiceCommandParser()
        let t0 = Date(timeIntervalSince1970: 9_000)

        // Without "nexus", "Open YouTube" must NOT trigger
        let ignored = parser.consume(
            update: SpeechTranscriptUpdate(transcript: "Open YouTube", isFinal: true, confidence: 0.96, timestamp: t0),
            requireWakeWord: true,
            wakeWord: "nexus",
            resolveInstalledApp: { $0 == "youtube" ? "YouTube" : nil }
        )
        #expect(ignored == .noNewInput)

        // With "nexus", "Nexus, open YouTube" MUST trigger
        parser.reset()
        let matched = parser.consume(
            update: SpeechTranscriptUpdate(transcript: "Nexus, open YouTube", isFinal: false, confidence: 0.96, timestamp: t0.addingTimeInterval(1.0)),
            requireWakeWord: true,
            wakeWord: "nexus",
            resolveInstalledApp: { $0 == "youtube" ? "YouTube" : nil }
        )
        if case .matched(let cmd) = matched {
            #expect(cmd.phrase == "open app YouTube")
        } else {
            Issue.record("Expected 'Nexus, open YouTube' to match")
        }
    }

    @Test("Wake word 'nexus' supports closing any app")
    func nexusCloseAnyApp() {
        var parser = VoiceCommandParser()
        let t0 = Date(timeIntervalSince1970: 9_200)

        let result = parser.consume(
            update: SpeechTranscriptUpdate(transcript: "Nexus, close WhatsApp", isFinal: false, confidence: 0.95, timestamp: t0),
            requireWakeWord: true,
            wakeWord: "nexus",
            resolveInstalledApp: { $0 == "whatsapp" ? "WhatsApp" : nil }
        )
        if case .matched(let cmd) = result {
            #expect(cmd.phrase == "close app WhatsApp")
        } else {
            Issue.record("Expected 'Nexus, close WhatsApp' to match 'close app WhatsApp'")
        }
    }

    @Test("'Nexus, go back to Air Control' and 'previous app' are not hijacked by 'go back'")
    func goBackToAirControlAndPreviousApp() {
        var parser = VoiceCommandParser()
        let t0 = Date(timeIntervalSince1970: 9_400)

        // Partial "Nexus go back" should wait instead of firing early
        let partial = parser.consume(
            update: SpeechTranscriptUpdate(transcript: "Nexus go back", isFinal: false, confidence: 0.95, timestamp: t0),
            requireWakeWord: true,
            wakeWord: "nexus"
        )
        #expect(partial == .waitingForQuery)

        // Completing "Nexus go back to Air Control" matches return to AirControl
        let full = parser.consume(
            update: SpeechTranscriptUpdate(transcript: "Nexus go back to Air Control", isFinal: false, confidence: 0.95, timestamp: t0.addingTimeInterval(0.3)),
            requireWakeWord: true,
            wakeWord: "nexus"
        )
        if case .matched(let cmd) = full {
            #expect(cmd.phrase == "go back to air control")
        } else {
            Issue.record("Expected 'Nexus go back to Air Control' to match")
        }

        // "Nexus go back to previous app" matches previous app
        parser.reset()
        let prev = parser.consume(
            update: SpeechTranscriptUpdate(transcript: "Nexus, go back to previous app", isFinal: false, confidence: 0.95, timestamp: t0.addingTimeInterval(1.0)),
            requireWakeWord: true,
            wakeWord: "nexus"
        )
        if case .matched(let cmd) = prev {
            #expect(cmd.phrase == "go back to previous app")
        } else {
            Issue.record("Expected 'Nexus, go back to previous app' to match")
        }
    }

    @Test("Nexus activation bar state transitions cleanly across listening, executed, and hidden")
    func nexusBarStateTransitions() {
        let barState = NexusBarState()
        #expect(!barState.isVisible)
        #expect(barState.phase == .hidden)

        barState.showListening(wakeWord: "nexus", partialCommand: "")
        #expect(barState.isVisible)
        #expect(barState.phase == .listening)
        #expect(barState.wakeWord == "Nexus")
        #expect(barState.displayText == "Listening…")

        barState.showListening(wakeWord: "nexus", partialCommand: "open YouTube")
        #expect(barState.displayText == "open YouTube")

        barState.showExecuted(actionName: "Open YouTube")
        #expect(barState.phase == .executed)
        #expect(barState.displayText == "Open YouTube")

        barState.hide()
        #expect(!barState.isVisible)
        #expect(barState.phase == .hidden)
    }
}


@MainActor
final class MockActionProvider: MacActionProviderProtocol {
    var isAccessibilityTrusted: Bool = true
    private(set) var executedActions: [MacAction] = []

    func perform(_ action: MacAction) throws {
        executedActions.append(action)
    }
}

@MainActor
struct AirControlPhase4IntegrationTests {

    private func makeIsolatedSettings() -> (UserSettings, UserDefaults, String) {
        let suiteName = "com.nandan.AirControl.phase4Tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let settings = UserSettings(defaults: defaults)
        return (settings, defaults, suiteName)
    }

    @Test("Combined mode runs camera and microphone simultaneously and live mode switch transitions cleanly")
    func combinedModeAndLiveSwitch() async {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        settings.activeMode = .combined
        let coordinator = AirControlCoordinator(
            settings: settings,
            permissions: MockPermissionManager(),
            cameraService: MockCameraService(),
            speechService: MockSpeechService(),
            actionEngine: ActionEngine(actionProvider: MockActionProvider())
        )

        await coordinator.start()
        #expect(coordinator.state == .active)
        #expect(coordinator.isCameraActive)
        #expect(coordinator.isMicrophoneActive)

        await coordinator.switchMode(to: .voiceOnly)
        #expect(coordinator.state == .active)
        #expect(!coordinator.isCameraActive)
        #expect(coordinator.isMicrophoneActive)

        await coordinator.switchMode(to: .gestureOnly)
        #expect(coordinator.state == .active)
        #expect(coordinator.isCameraActive)
        #expect(!coordinator.isMicrophoneActive)
    }

    @Test("Voice Priority suppresses overlapping gesture clicks while keeping pointer motion smooth")
    func voicePriorityConflictResolution() {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        settings.conflictPolicy = .voicePriority
        settings.conflictWindowMs = 600
        settings.actionCooldownMs = 100

        let engine = CommandEngine()
        let t0 = Date(timeIntervalSince1970: 10_000)

        let voiceDecision = engine.evaluate(
            voiceCommand: VoiceCommand(phrase: "volume up", confidence: 0.95, timestamp: t0),
            systemState: .active,
            settings: settings
        )
        if case .approved(let req) = voiceDecision {
            #expect(req.action == .adjustVolume(delta: 10))
        } else {
            Issue.record("Expected voice command to be approved")
        }

        // Overlapping gesture click 200ms later is suppressed by Voice Priority
        let gestureClick = engine.evaluate(
            gesture: GestureEvent(type: .pinchClick, confidence: 0.95, timestamp: t0.addingTimeInterval(0.2)),
            systemState: .active,
            settings: settings
        )
        #expect(gestureClick == .rejected(reason: "Suppressed by Voice Priority conflict policy."))
        #expect(engine.conflictSuppressedCount == 1)

        // Continuous pointer motion is NEVER blocked during voice priority window
        let pointerMove = engine.evaluate(
            gesture: GestureEvent(type: .pointerMove, confidence: 0.95, normalizedPosition: CGPoint(x: 0.5, y: 0.5), timestamp: t0.addingTimeInterval(0.25)),
            systemState: .active,
            settings: settings
        )
        if case .approved(let req) = pointerMove {
            #expect(req.action == .movePointer(CGPoint(x: 0.5, y: 0.5)))
        } else {
            Issue.record("Expected pointerMove to remain unblocked")
        }
    }

    @Test("Gesture Priority suppresses overlapping voice scroll while allowing safety stop command")
    func gesturePriorityConflictResolution() {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        settings.conflictPolicy = .gesturePriority
        settings.conflictWindowMs = 600
        settings.actionCooldownMs = 100

        let engine = CommandEngine()
        let t0 = Date(timeIntervalSince1970: 11_000)

        let gestureDecision = engine.evaluate(
            gesture: GestureEvent(type: .pinchClick, confidence: 0.95, timestamp: t0),
            systemState: .active,
            settings: settings
        )
        if case .approved = gestureDecision {} else {
            Issue.record("Expected gesture click to be approved")
        }

        let voiceScroll = engine.evaluate(
            voiceCommand: VoiceCommand(phrase: "scroll down", confidence: 0.95, timestamp: t0.addingTimeInterval(0.2)),
            systemState: .active,
            settings: settings
        )
        #expect(voiceScroll == .rejected(reason: "Suppressed by Gesture Priority conflict policy."))

        // Safety/control command still bypasses conflict window
        let stopDecision = engine.evaluate(
            voiceCommand: VoiceCommand(phrase: "stop control", confidence: 0.95, timestamp: t0.addingTimeInterval(0.25)),
            systemState: .active,
            settings: settings
        )
        if case .approved(let req) = stopDecision {
            #expect(req.action == .stopControl)
        } else {
            Issue.record("Expected stopControl to bypass conflict suppression")
        }
    }

    @Test("Sensitive action queues confirmation and executes only when explicitly confirmed")
    func sensitiveConfirmationApproveFlow() {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        settings.requireConfirmationForSensitive = true

        let mockProvider = MockActionProvider()
        let coordinator = AirControlCoordinator(
            settings: settings,
            permissions: MockPermissionManager(),
            cameraService: MockCameraService(),
            speechService: MockSpeechService(),
            actionEngine: ActionEngine(actionProvider: mockProvider)
        )

        coordinator.triggerCommandCentreAction("delete item")
        #expect(coordinator.pendingConfirmation?.request.action == .deleteItem)
        #expect(mockProvider.executedActions.isEmpty)

        coordinator.confirmPendingAction()
        #expect(coordinator.pendingConfirmation == nil)
        #expect(mockProvider.executedActions == [.deleteItem])
    }

    @Test("Cancelling pending sensitive action clears state without executing")
    func sensitiveConfirmationCancelFlow() {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        settings.requireConfirmationForSensitive = true

        let mockProvider = MockActionProvider()
        let coordinator = AirControlCoordinator(
            settings: settings,
            permissions: MockPermissionManager(),
            cameraService: MockCameraService(),
            speechService: MockSpeechService(),
            actionEngine: ActionEngine(actionProvider: mockProvider)
        )

        coordinator.triggerCommandCentreAction("delete item")
        #expect(coordinator.pendingConfirmation != nil)

        coordinator.cancelPendingConfirmation(reason: "Test cancel")
        #expect(coordinator.pendingConfirmation == nil)
        #expect(mockProvider.executedActions.isEmpty)
    }

    @Test("VoiceCommandParser parses 'Nexus, confirm' and 'Nexus, cancel' cleanly")
    func voiceConfirmAndCancelParsing() {
        var parser = VoiceCommandParser()
        let t0 = Date(timeIntervalSince1970: 12_000)

        let confirmRes = parser.consume(
            update: SpeechTranscriptUpdate(transcript: "Nexus, confirm", isFinal: false, confidence: 0.95, timestamp: t0),
            requireWakeWord: true,
            wakeWord: "nexus"
        )
        if case .matched(let cmd) = confirmRes {
            #expect(cmd.phrase == "confirm")
        } else {
            Issue.record("Expected 'Nexus, confirm' to match")
        }

        parser.reset()
        let cancelRes = parser.consume(
            update: SpeechTranscriptUpdate(transcript: "Nexus, cancel", isFinal: false, confidence: 0.95, timestamp: t0.addingTimeInterval(1.0)),
            requireWakeWord: true,
            wakeWord: "nexus"
        )
        if case .matched(let cmd) = cancelRes {
            #expect(cmd.phrase == "cancel")
        } else {
            Issue.record("Expected 'Nexus, cancel' to match")
        }
    }
}


@MainActor
struct AirControlPhase5AdvancedTests {

    private func makeIsolatedSettings() -> (UserSettings, UserDefaults, String) {
        let suiteName = "com.nandan.AirControl.phase5Tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let settings = UserSettings(defaults: defaults)
        return (settings, defaults, suiteName)
    }

    @Test("Custom voice mappings match through VoiceCommandParser and resolve in CommandEngine")
    func customVoiceMappingEndToEnd() {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        settings.customVoiceMappings = [
            CustomVoiceMapping(phrase: "open my portfolio", kind: .openURL, payload: "github.com/nandan")
        ]

        var parser = VoiceCommandParser()
        let t0 = Date(timeIntervalSince1970: 13_000)
        let parsed = parser.consume(
            update: SpeechTranscriptUpdate(transcript: "Nexus, open my portfolio", isFinal: false, confidence: 0.95, timestamp: t0),
            requireWakeWord: true,
            wakeWord: "nexus",
            customPhrases: settings.customVoiceMappings.map(\.phrase)
        )

        guard case .matched(let cmd) = parsed else {
            Issue.record("Expected custom voice phrase to match")
            return
        }
        #expect(cmd.phrase == "custom phrase open my portfolio")

        let engine = CommandEngine()
        let decision = engine.evaluate(voiceCommand: cmd, systemState: .active, settings: settings)
        if case .approved(let req) = decision {
            #expect(req.action == .openURL("https://github.com/nandan"))
        } else {
            Issue.record("Expected custom phrase to map to openURL")
        }
    }

    @Test("Voice dictation waits for final transcript and maps to typeText action")
    func voiceDictationTyping() {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var parser = VoiceCommandParser()
        let t0 = Date(timeIntervalSince1970: 14_000)

        let partial = parser.consume(
            update: SpeechTranscriptUpdate(transcript: "Nexus, type Hello", isFinal: false, confidence: 0.95, timestamp: t0),
            requireWakeWord: true,
            wakeWord: "nexus"
        )
        #expect(partial == .waitingForQuery)

        let finalRes = parser.consume(
            update: SpeechTranscriptUpdate(transcript: "Nexus, type Hello Nandan!", isFinal: true, confidence: 0.95, timestamp: t0.addingTimeInterval(0.4)),
            requireWakeWord: true,
            wakeWord: "nexus"
        )
        guard case .matched(let cmd) = finalRes else {
            Issue.record("Expected final dictation to match")
            return
        }

        let engine = CommandEngine()
        let decision = engine.evaluate(voiceCommand: cmd, systemState: .active, settings: settings)
        if case .approved(let req) = decision {
            #expect(req.action == .typeText("Hello Nandan!"))
        } else {
            Issue.record("Expected dictation to map to .typeText")
        }
    }

    @Test("Custom gesture bindings remap pinch actions in CommandEngine")
    func customGestureBindings() {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        settings.indexPinchBinding = .doubleClick
        settings.middlePinchBinding = .missionControl
        settings.actionCooldownMs = 50

        let engine = CommandEngine()
        let t0 = Date(timeIntervalSince1970: 15_000)

        let leftRes = engine.evaluate(
            gesture: GestureEvent(type: .pinchClick, confidence: 0.95, timestamp: t0),
            systemState: .active,
            settings: settings
        )
        if case .approved(let req) = leftRes {
            #expect(req.action == .doubleClick)
        } else {
            Issue.record("Expected remapped index pinch to trigger .doubleClick")
        }

        let rightRes = engine.evaluate(
            gesture: GestureEvent(type: .rightClick, confidence: 0.95, timestamp: t0.addingTimeInterval(0.2)),
            systemState: .active,
            settings: settings
        )
        if case .approved(let req) = rightRes {
            #expect(req.action == .missionControl)
        } else {
            Issue.record("Expected remapped middle pinch to trigger .missionControl")
        }
    }

    @Test("GestureClassifier drag-and-drop emits dragStart, dragMove, and dragEnd when enabled")
    func gestureDragAndDropLifecycle() {
        var classifier = GestureClassifier()
        let config = GestureClassifierConfig(
            pinchThreshold: 0.06,
            holdDurationSeconds: 0.05,
            pointerSpeed: 1.0,
            smoothingFactor: 1.0,
            calibrationRegion: CalibrationRegion(padding: 0.0),
            scrollSensitivity: 1.0,
            dragEnabled: true
        )
        let t0 = Date(timeIntervalSince1970: 16_000)

        func frame(at t: Date, x: Double, dist: Double) -> HandFrameFeatures {
            HandFrameFeatures(
                indexTip: CGPoint(x: x, y: 0.5),
                thumbTip: CGPoint(x: x - dist, y: 0.5),
                middleTip: CGPoint(x: x + 0.2, y: 0.5),
                indexMCP: CGPoint(x: x, y: 0.7),
                middleMCP: CGPoint(x: x + 0.15, y: 0.7),
                ringTip: CGPoint(x: x + 0.1, y: 0.75),
                ringMCP: CGPoint(x: x + 0.1, y: 0.7),
                littleTip: CGPoint(x: x + 0.15, y: 0.75),
                littleMCP: CGPoint(x: x + 0.15, y: 0.7),
                confidence: 0.95,
                timestamp: t
            )
        }

        _ = classifier.process(features: frame(at: t0, x: 0.4, dist: 0.02), config: config)
        let clickOut = classifier.process(features: frame(at: t0.addingTimeInterval(0.08), x: 0.4, dist: 0.02), config: config)
        #expect(clickOut.events.first?.type == .pinchClick)

        // Hold past 0.45s at initial position to anchor dragOrigin
        _ = classifier.process(features: frame(at: t0.addingTimeInterval(0.46), x: 0.4, dist: 0.02), config: config)

        // Move > 0.025 while still pinched -> dragStart
        let dragStartOut = classifier.process(features: frame(at: t0.addingTimeInterval(0.55), x: 0.5, dist: 0.02), config: config)
        #expect(dragStartOut.poseState == .dragging)
        #expect(dragStartOut.events.first?.type == .dragStart)

        // Continue moving -> dragMove
        let dragMoveOut = classifier.process(features: frame(at: t0.addingTimeInterval(0.60), x: 0.6, dist: 0.02), config: config)
        #expect(dragMoveOut.events.first?.type == .dragMove)

        // Release pinch -> dragEnd
        let dragEndOut = classifier.process(features: frame(at: t0.addingTimeInterval(0.65), x: 0.6, dist: 0.15), config: config)
        #expect(dragEndOut.events.first?.type == .dragEnd)
    }

    @Test("UserSettings persists custom voice mappings, gesture bindings, and dragAndDropEnabled")
    func customisationSettingsPersistence() {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        settings.dragAndDropEnabled = false
        settings.indexPinchBinding = .playPauseMedia
        settings.middlePinchBinding = .switchApp
        settings.customVoiceMappings = [
            CustomVoiceMapping(phrase: "quick note", kind: .typeText, payload: "Hello!")
        ]

        let reloaded = UserSettings(defaults: defaults)
        #expect(reloaded.dragAndDropEnabled == false)
        #expect(reloaded.indexPinchBinding == .playPauseMedia)
        #expect(reloaded.middlePinchBinding == .switchApp)
        #expect(reloaded.customVoiceMappings.count == 1)
        #expect(reloaded.customVoiceMappings.first?.payload == "Hello!")

        reloaded.resetToDefaults()
        #expect(reloaded.dragAndDropEnabled == true)
        #expect(reloaded.indexPinchBinding == .leftClick)
        #expect(reloaded.middlePinchBinding == .rightClick)
        #expect(reloaded.customVoiceMappings.isEmpty)
    }

    @Test("CommandEngine maps Phase 5 media and window voice commands cleanly")
    func phase5MediaAndWindowCommands() {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        settings.actionCooldownMs = 50

        let engine = CommandEngine()
        var t = Date(timeIntervalSince1970: 17_000)
        let checks: [(String, MacAction)] = [
            ("mission control", .missionControl),
            ("play pause", .playPauseMedia),
            ("new tab", .newTab),
            ("zoom in", .zoomIn),
            ("zoom out", .zoomOut)
        ]

        for (phrase, expected) in checks {
            t = t.addingTimeInterval(0.2)
            let decision = engine.evaluate(
                voiceCommand: VoiceCommand(phrase: phrase, confidence: 0.95, timestamp: t),
                systemState: .active,
                settings: settings
            )
            if case .approved(let req) = decision {
                #expect(req.action == expected)
            } else {
                Issue.record("Expected \(phrase) to map to \(expected)")
            }
        }
    }
}


@MainActor
struct AirControlPhase6InterfaceTests {

    private func makeIsolatedSettings() -> (UserSettings, UserDefaults, String) {
        let suiteName = "com.nandan.AirControl.phase6Tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let settings = UserSettings(defaults: defaults)
        return (settings, defaults, suiteName)
    }

    @Test("Onboarding completion state persists and resets cleanly")
    func onboardingCompletionPersistence() {
        let (settings, defaults, suiteName) = makeIsolatedSettings()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(settings.hasCompletedOnboarding == false)
        settings.hasCompletedOnboarding = true

        let reloaded = UserSettings(defaults: defaults)
        #expect(reloaded.hasCompletedOnboarding == true)

        reloaded.resetToDefaults()
        #expect(reloaded.hasCompletedOnboarding == false)
    }

    @Test("HistorySourceFilter filters entries accurately by source and search query")
    func historyFilteringLogic() {
        let entries = [
            CommandHistoryEntry(source: .voice, summary: "Open YouTube", outcome: "Executed"),
            CommandHistoryEntry(source: .gesture, summary: "Left Click", outcome: "Executed"),
            CommandHistoryEntry(source: .system, summary: "Started (Combined)", outcome: "Active")
        ]

        #expect(HistorySourceFilter.filter(entries: entries, source: .all, query: "").count == 3)
        #expect(HistorySourceFilter.filter(entries: entries, source: .voice, query: "").count == 1)
        #expect(HistorySourceFilter.filter(entries: entries, source: .gesture, query: "").count == 1)
        #expect(HistorySourceFilter.filter(entries: entries, source: .all, query: "youtube").first?.summary == "Open YouTube")
        #expect(HistorySourceFilter.filter(entries: entries, source: .gesture, query: "youtube").isEmpty)
    }

    @Test("HelpReferenceData provides searchable troubleshooting items and shortcuts")
    func helpDiagnosticsReference() {
        #expect(!HelpReferenceData.faqs.isEmpty)
        #expect(!HelpReferenceData.shortcuts.isEmpty)
        let nexusMatches = HelpReferenceData.filteredFAQs(query: "nexus")
        #expect(!nexusMatches.isEmpty)
        let emptyMatches = HelpReferenceData.filteredFAQs(query: "zzznonexistenttopic999")
        #expect(emptyMatches.isEmpty)
    }
}
