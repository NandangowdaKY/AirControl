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
    private(set) var pendingConfirmation: PendingConfirmation?

    private var activityToken: NSObjectProtocol?
    private var confirmationTimeoutTask: Task<Void, Never>?

    var selectedSection: AppSection = .dashboard

    var isCameraActive: Bool { cameraService.isRunning }
    var isMicrophoneActive: Bool { speechService.isListening }
    var previewSession: AVCaptureSession? { cameraService.previewSession }
    var latestHandPose: HandPoseSnapshot { gestureEngine.latestSnapshot }
    var trackingFPS: Double { gestureEngine.currentFPS }
    var voiceStatus: VoiceStatusSnapshot { voiceEngine.latestSnapshot }

    var approvedCommandCount: Int { commandEngine.approvedCount }
    var conflictSuppressedCount: Int { commandEngine.conflictSuppressedCount }
    var confirmationPromptCount: Int { commandEngine.confirmationPromptCount }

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
            scrollSensitivity: settings.scrollSpeed,
            dragEnabled: settings.dragAndDropEnabled
        )
        gestureEngine.updateConfig(config, mirrored: settings.mirrorCamera)
    }

    func switchMode(to newMode: InputMode) async {
        guard settings.activeMode != newMode else { return }
        let wasActive = (state == .active)
        settings.activeMode = newMode
        if wasActive {
            stopAllModules()
            commandEngine.resetCooldowns()
            await start()
        }
    }

    func start(modeOverride: InputMode? = nil) async {
        if let modeOverride, settings.activeMode != modeOverride {
            if state.isRunningOrPaused {
                stopAllModules()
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
        cancelPendingConfirmation(reason: "Paused")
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
        cancelPendingConfirmation(reason: "Stopped")
        stopAllModules()
        commandEngine.resetCooldowns()
        state = .idle
        lastActionLabel = "None"
        appendHistory(source: .system, summary: "Stopped control", outcome: "Idle")
    }

    func emergencyStop() {
        cancelPendingConfirmation(reason: "Emergency Stop")
        stopAllModules()
        commandEngine.resetCooldowns()
        state = .idle
        lastActionLabel = "Emergency Stopped"
        appendHistory(source: .system, summary: "Emergency Stop triggered", outcome: "Halted immediately")
    }

    func clearHistory() {
        history.removeAll()
    }

    /// Confirms and executes the currently pending sensitive action.
    func confirmPendingAction() {
        guard let pending = pendingConfirmation else { return }
        confirmationTimeoutTask?.cancel()
        pendingConfirmation = nil

        let confirmedRequest = ActionRequest(
            action: pending.request.action,
            source: pending.request.source,
            requiresConfirmation: false,
            timestamp: Date()
        )
        do {
            try actionEngine.execute(confirmedRequest)
            lastActionLabel = confirmedRequest.action.displayName
            voiceEngine.markFeedback(
                status: .commandRecognised,
                message: "Confirmed & executed: \(confirmedRequest.action.displayName)"
            )
            nexusOverlay.showExecuted(actionName: "Confirmed: \(confirmedRequest.action.displayName)")
            appendHistory(source: confirmedRequest.source, summary: confirmedRequest.action.displayName, outcome: "Confirmed & Executed")
            if settings.voiceAudioFeedback {
                NSSound(named: "Pop")?.play()
            }
        } catch {
            voiceEngine.markFeedback(status: .error, message: error.localizedDescription)
            nexusOverlay.showError(message: error.localizedDescription)
            appendHistory(source: confirmedRequest.source, summary: confirmedRequest.action.displayName, outcome: "Error: \(error.localizedDescription)")
        }
    }

    /// Cancels the pending sensitive action without executing it.
    func cancelPendingConfirmation(reason: String = "Cancelled") {
        guard let pending = pendingConfirmation else { return }
        confirmationTimeoutTask?.cancel()
        pendingConfirmation = nil
        voiceEngine.markFeedback(status: .unclearIgnored, message: "\(pending.request.action.displayName) cancelled (\(reason))")
        nexusOverlay.showError(message: "Cancelled: \(pending.request.action.displayName)")
        appendHistory(source: pending.request.source, summary: pending.request.action.displayName, outcome: "Cancelled (\(reason))")
    }

    /// Lets the user test an allow-listed command or confirmation workflow from Command Centre.
    func triggerCommandCentreAction(_ phrase: String) {
        let synthetic = VoiceCommand(phrase: phrase, confidence: 1.0, timestamp: Date())
        let decision = commandEngine.evaluate(
            voiceCommand: synthetic,
            systemState: .active,
            settings: settings
        )
        handleVoiceDecision(decision, hadWakeWord: false)
    }

    private func queuePendingConfirmation(for request: ActionRequest) {
        confirmationTimeoutTask?.cancel()
        let confirmation = PendingConfirmation(request: request, timeoutSeconds: 10.0)
        pendingConfirmation = confirmation

        let wake = settings.wakeWord.capitalized
        voiceEngine.markFeedback(
            status: .unclearIgnored,
            message: "Confirm \"\(request.action.displayName)\"? Say \"\(wake), confirm\" or \"\(wake), cancel\"."
        )
        nexusOverlay.showListening(
            wakeWord: settings.wakeWord,
            partialCommand: "Confirm \(request.action.displayName)? Say \"\(wake), confirm\""
        )
        appendHistory(source: request.source, summary: request.action.displayName, outcome: "Awaiting confirmation")

        confirmationTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard let self, !Task.isCancelled else { return }
            if self.pendingConfirmation?.id == confirmation.id {
                self.cancelPendingConfirmation(reason: "Timed out")
            }
        }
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
                    } else if case .dragMove = request.action {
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
                queuePendingConfirmation(for: request)

            case .rejected(let reason):
                if reason.contains("conflict policy") {
                    appendHistory(source: .gesture, summary: event.type.rawValue, outcome: reason)
                }
            }
        }
    }

    private func handleTranscriptUpdate(_ update: SpeechTranscriptUpdate) {
        let normalizedTranscript = VoiceCommandParser.normalize(update.transcript)
        let afterWakeWord = settings.requireWakeWord
            ? VoiceCommandParser.extractAfterWakeWord(in: normalizedTranscript, wakeWord: settings.wakeWord)
            : nil

        if let partialAfterWake = afterWakeWord {
            nexusOverlay.showListening(wakeWord: settings.wakeWord, partialCommand: partialAfterWake)
        }

        let enabledCustomPhrases = settings.customVoiceMappings
            .filter(\.isEnabled)
            .map(\.phrase)
        let parsed = voiceEngine.processTranscript(
            update,
            requireWakeWord: settings.requireWakeWord,
            wakeWord: settings.wakeWord,
            customPhrases: enabledCustomPhrases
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
            handleVoiceDecision(decision, hadWakeWord: afterWakeWord != nil)

        case .unclear(let raw):
            appendHistory(source: .voice, summary: "\"\(raw)\"", outcome: "Ignored safely (not allow-listed)")
            if afterWakeWord != nil {
                nexusOverlay.showError(message: "Unknown command")
            }

        case .waitingForQuery, .noNewInput:
            break
        }
    }

    private func handleVoiceDecision(_ decision: CommandDecision, hadWakeWord: Bool) {
        switch decision {
        case .approved(let request):
            do {
                switch request.action {
                case .confirmPendingAction:
                    confirmPendingAction()
                    speechService.restartRecognitionSegment()
                    return
                case .cancelPendingAction:
                    cancelPendingConfirmation(reason: "Voice cancelled")
                    speechService.restartRecognitionSegment()
                    return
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
            queuePendingConfirmation(for: request)
            speechService.restartRecognitionSegment()

        case .rejected(let reason):
            voiceEngine.markFeedback(status: .unclearIgnored, message: "Ignored safely: \(reason)")
            if hadWakeWord {
                nexusOverlay.showError(message: reason)
            }
            if reason.contains("conflict policy") {
                appendHistory(source: .voice, summary: "Voice command", outcome: reason)
            }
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
        confirmationTimeoutTask?.cancel()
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
