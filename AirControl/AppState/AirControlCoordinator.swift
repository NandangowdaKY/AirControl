import Foundation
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

    var selectedSection: AppSection = .dashboard

    var isCameraActive: Bool { cameraService.isRunning }
    var isMicrophoneActive: Bool { speechService.isListening }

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
        appendHistory(source: .system, summary: "Stopped control", outcome: "Idle")
    }

    func emergencyStop() {
        stopAllModules()
        commandEngine.resetCooldowns()
        state = .idle
        appendHistory(source: .system, summary: "Emergency Stop triggered", outcome: "Halted immediately")
    }

    func clearHistory() {
        history.removeAll()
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
