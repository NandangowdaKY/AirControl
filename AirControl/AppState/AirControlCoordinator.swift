import Foundation
import Observation
import AVFoundation
import AppKit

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
    private let nexusOverlay = NexusOverlayController()

    private(set) var state: SystemState = .idle
    private(set) var history: [CommandHistoryEntry] = []
    private(set) var lastActionLabel: String = "None"
    private var activityToken: NSObjectProtocol?

    var selectedSection: AppSection = .dashboard

    var isCameraActive: Bool { cameraService.isRunning }
    var isMicrophoneActive: Bool { speechService.isListening }
    var previewSession: AVCaptureSession? { cameraService.previewSession }
    var latestHandPose: HandPoseSnapshot { gestureEngine.latestSnapshot }
    var trackingFPS: Double { gestureEngine.currentFPS }
    var voiceStatus: VoiceStatusSnapshot { voiceEngine.latestSnapshot }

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

        wirePipelines()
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

    func start(modeOverride: InputMode? = nil) async {
        if let modeOverride, settings.activeMode != modeOverride {
            if state.isRunningOrPaused {
                stop()
            }
            settings.activeMode = modeOverride
        }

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
                try await speechService.start(preferOnDevice: settings.preferOnDeviceSpeech)
                voiceEngine.activate(
                    usingOnDevice: speechService.usingOnDeviceRecognition,
                    requireWakeWord: settings.requireWakeWord,
                    wakeWord: settings.wakeWord
                )
            }
            beginBackgroundActivity()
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
        nexusOverlay.hideImmediately()
        endBackgroundActivity()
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

    private func bringAirControlToFront() {
        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows where window.canBecomeMain {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
        }
    }

    private func wirePipelines() {
        let gEngine = gestureEngine
        cameraService.setFrameHandler { pixelBuffer, timestamp in
            gEngine.processFrame(pixelBuffer, timestamp: timestamp)
        }

        gestureEngine.setOutputHandler { [weak self] output in
            guard let self, self.state == .active else { return }
            self.handleGestureEvents(output.events)
        }

        speechService.setHandlers(
            onTranscript: { [weak self] update in
                guard let self, self.state == .active else { return }
                self.handleTranscriptUpdate(update)
            },
            onAudioLevel: { [weak self] level in
                self?.voiceEngine.updateAudioLevel(level)
                self?.nexusOverlay.updateAudioLevel(level)
            },
            onError: { [weak self] message in
                self?.voiceEngine.reportError(message)
            }
        )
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
                        // Continuous pointer motion does not flood command history
                    } else {
                        lastActionLabel = request.action.displayName
                        appendHistory(source: .gesture, summary: request.action.displayName, outcome: "Executed")
                    }
                } catch {
                    state = .error(message: error.localizedDescription)
                    stopAllModules()
                    appendHistory(source: .system, summary: request.action.displayName, outcome: "Error: \(error.localizedDescription)")
                    return
                }

            case .requiresConfirmation(let request):
                appendHistory(source: .gesture, summary: request.action.displayName, outcome: "Awaiting confirmation")

            case .rejected:
                break
            }
        }
    }

    private func handleTranscriptUpdate(_ update: SpeechTranscriptUpdate) {
        let normalizedTranscript = VoiceCommandParser.normalize(update.transcript)
        let afterWakeWord = settings.requireWakeWord
            ? VoiceCommandParser.extractAfterWakeWord(in: normalizedTranscript, wakeWord: settings.wakeWord)
            : nil

        // Pop open the floating Siri-style Nexus bar as soon as "Nexus" is heard
        if let partialAfterWake = afterWakeWord {
            nexusOverlay.showListening(wakeWord: settings.wakeWord, partialCommand: partialAfterWake)
        }

        let parsed = voiceEngine.processTranscript(
            update,
            requireWakeWord: settings.requireWakeWord,
            wakeWord: settings.wakeWord
        )

        switch parsed {
        case .matched(let command):
            guard settings.voiceControlEnabled else {
                voiceEngine.markFeedback(
                    status: .commandRecognised,
                    message: "Dry-run matched: \"\(command.phrase)\" (execution disabled)"
                )
                nexusOverlay.showExecuted(actionName: "Dry-run: \(command.phrase)")
                return
            }

            let decision = commandEngine.evaluate(
                voiceCommand: command,
                systemState: state,
                settings: settings
            )

            switch decision {
            case .approved(let request):
                do {
                    switch request.action {
                    case .navigateAppSection(let section):
                        selectedSection = section
                        bringAirControlToFront()
                    case .showAirControl:
                        bringAirControlToFront()
                    case .pauseControl:
                        pause()
                        return
                    case .stopControl:
                        stop()
                        return
                    default:
                        try actionEngine.execute(request)
                    }

                    lastActionLabel = request.action.displayName
                    voiceEngine.markFeedback(
                        status: .commandRecognised,
                        message: "Executed: \(request.action.displayName)"
                    )
                    nexusOverlay.showExecuted(actionName: request.action.displayName)
                    appendHistory(source: .voice, summary: request.action.displayName, outcome: "Executed")
                    if settings.voiceAudioFeedback {
                        NSSound(named: "Pop")?.play()
                    }
                    speechService.restartRecognitionSegment()
                } catch {
                    voiceEngine.markFeedback(status: .error, message: error.localizedDescription)
                    nexusOverlay.showError(message: error.localizedDescription)
                    appendHistory(source: .voice, summary: request.action.displayName, outcome: "Error: \(error.localizedDescription)")
                }

            case .requiresConfirmation(let request):
                voiceEngine.markFeedback(
                    status: .unclearIgnored,
                    message: "Blocked sensitive action \"\(request.action.displayName)\" (confirmation required)"
                )
                nexusOverlay.showError(message: "Confirmation required: \(request.action.displayName)")
                appendHistory(source: .voice, summary: request.action.displayName, outcome: "Confirmation required")

            case .rejected(let reason):
                voiceEngine.markFeedback(status: .unclearIgnored, message: "Ignored safely: \(reason)")
                if afterWakeWord != nil {
                    nexusOverlay.showError(message: reason)
                }
            }

        case .unclear(let raw):
            appendHistory(source: .voice, summary: "\"\(raw)\"", outcome: "Ignored safely (not allow-listed)")
            if afterWakeWord != nil {
                nexusOverlay.showError(message: "Unknown command")
            }

        case .waitingForQuery, .noNewInput:
            break
        }
    }

    private func beginBackgroundActivity() {
        if activityToken == nil {
            activityToken = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                reason: "AirControl active hands-free control across apps"
            )
        }
    }

    private func endBackgroundActivity() {
        if let token = activityToken {
            ProcessInfo.processInfo.endActivity(token)
            activityToken = nil
        }
    }

    private func stopAllModules() {
        nexusOverlay.hideImmediately()
        endBackgroundActivity()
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
