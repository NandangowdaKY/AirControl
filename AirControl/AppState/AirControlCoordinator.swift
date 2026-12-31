import Foundation
import AVFoundation
import Observation

@MainActor
@Observable
final class AirControlCoordinator {
    let settings: UserSettings
    let permissions: PermissionProviding

    private let cameraService: CameraServiceProtocol
    private let speechService: SpeechServiceProtocol
    private let gestureEngine: GestureEngineProtocol
    private let voiceEngine: VoiceEngineProtocol
    private let commandEngine: CommandEngineProtocol
    private let actionEngine: ActionEngineProtocol

    private(set) var state: SystemState = .idle
    private(set) var history: [CommandHistoryEntry] = []
    private(set) var lastActionLabel: String = "None"

    var selectedSection: AppSection = .dashboard

    var isCameraActive: Bool { cameraService.isRunning }
    var isMicrophoneActive: Bool { speechService.isListening }
    var previewSession: AVCaptureSession? { cameraService.previewSession }
    var latestHandPose: HandPoseSnapshot { gestureEngine.latestSnapshot }
    var trackingFPS: Double { gestureEngine.currentFPS }

    init(
        settings: UserSettings? = nil,
        permissions: PermissionProviding? = nil,
        cameraService: CameraServiceProtocol? = nil,
        speechService: SpeechServiceProtocol? = nil,
        gestureEngine: GestureEngineProtocol? = nil,
        voiceEngine: VoiceEngineProtocol? = nil,
        commandEngine: CommandEngineProtocol? = nil,
        actionEngine: ActionEngineProtocol? = nil
    ) {
        self.settings = settings ?? UserSettings()
        self.permissions = permissions ?? PermissionManager()
        self.cameraService = cameraService ?? CameraService()
        self.speechService = speechService ?? SpeechService()
        self.gestureEngine = gestureEngine ?? GestureEngine()
        self.voiceEngine = voiceEngine ?? VoiceEngine()
        self.commandEngine = commandEngine ?? CommandEngine()
        self.actionEngine = actionEngine ?? ActionEngine(actionProvider: MacActionProvider())

        wirePhase2Pipeline()
    }

    func syncGestureSettings() {
        let config = GestureClassifierConfig(
            pinchThreshold: settings.pinchThreshold,
            holdDurationSeconds: Double(settings.gestureHoldDurationMs) / 1000.0,
            pointerSpeed: settings.pointerSpeed,
            smoothingFactor: settings.smoothingFactor,
            calibrationRegion: settings.calibrationRegion,
            scrollSensitivity: settings.scrollSpeed
        )
        gestureEngine.updateConfig(config, mirrored: settings.mirrorCamera)
    }

    func start() async {
        permissions.refreshStatuses()
        let missing = permissions.missingPermissions(for: settings.activeMode)
        guard missing.isEmpty else {
            state = .permissionNeeded(missing: missing)
            appendHistory(source: .system, summary: "Start blocked", outcome: "Missing required permissions")
            return
        }

        state = .starting
        syncGestureSettings()

        do {
            if settings.activeMode.requiresCamera {
                try await cameraService.start()
                gestureEngine.activate()
            }
            if settings.activeMode.requiresVoice {
                try await speechService.start()
                voiceEngine.activate()
            }
            state = .active
            appendHistory(
                source: .system,
                summary: "Started (\(settings.activeMode.rawValue))",
                outcome: "Active"
            )
        } catch {
            stopAllModules()
            state = .error(message: "Failed to start: \(error.localizedDescription)")
            appendHistory(source: .system, summary: "Start failed", outcome: error.localizedDescription)
        }
    }

    func pause() {
        guard state == .active else { return }
        cameraService.pause()
        speechService.pause()
        gestureEngine.deactivate()
        voiceEngine.deactivate()
        state = .paused
        appendHistory(source: .system, summary: "Paused control", outcome: "Paused")
    }

    func resume() async {
        guard state == .paused else { return }
        await start()
    }

    func stop() {
        stopAllModules()
        commandEngine.resetCooldowns()
        state = .idle
        lastActionLabel = "None"
        appendHistory(source: .system, summary: "Stopped control", outcome: "Idle")
    }

    func emergencyStop() {
        stopAllModules()
        commandEngine.resetCooldowns()
        state = .idle
        lastActionLabel = "Emergency Stopped"
        appendHistory(source: .system, summary: "Emergency Stop triggered", outcome: "Halted immediately")
    }

    func clearHistory() {
        history.removeAll()
    }

    private func wirePhase2Pipeline() {
        let engine = gestureEngine
        cameraService.setFrameHandler { pixelBuffer, timestamp in
            engine.processFrame(pixelBuffer, timestamp: timestamp)
        }

        gestureEngine.setOutputHandler { [weak self] output in
            guard let self, self.state == .active else { return }
            self.handleGestureEvents(output.events)
        }
    }

    private func handleGestureEvents(_ events: [GestureEvent]) {
        guard settings.cursorControlEnabled else { return }

        for event in events {
            let decision = commandEngine.evaluate(
                gesture: event,
                systemState: state,
                settings: settings
            )

            switch decision {
            case .approved(let request):
                do {
                    try actionEngine.execute(request)
                    if case .movePointer = request.action {
                        // Do not spam history for continuous cursor motion
                    } else {
                        lastActionLabel = request.action.displayName
                        appendHistory(
                            source: .gesture,
                            summary: request.action.displayName,
                            outcome: "Executed"
                        )
                    }
                } catch {
                    state = .error(message: error.localizedDescription)
                    stopAllModules()
                    appendHistory(
                        source: .system,
                        summary: request.action.displayName,
                        outcome: "Error: \(error.localizedDescription)"
                    )
                    return
                }

            case .requiresConfirmation(let request):
                appendHistory(
                    source: .gesture,
                    summary: request.action.displayName,
                    outcome: "Awaiting confirmation"
                )

            case .rejected:
                break
            }
        }
    }

    private func stopAllModules() {
        cameraService.stop()
        speechService.stop()
        gestureEngine.deactivate()
        voiceEngine.deactivate()
    }

    private func appendHistory(source: ActionSource, summary: String, outcome: String) {
        let entry = CommandHistoryEntry(source: source, summary: summary, outcome: outcome)
        history.insert(entry, at: 0)
        if history.count > 100 {
            history.removeLast(history.count - 100)
        }
    }
}
