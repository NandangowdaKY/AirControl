import Foundation

enum CommandDecision: Equatable, Sendable {
    case approved(ActionRequest)
    case requiresConfirmation(ActionRequest)
    case rejected(reason: String)
}

@MainActor
protocol CommandEngineProtocol: AnyObject {
    func evaluate(
        gesture: GestureEvent,
        systemState: SystemState,
        settings: UserSettings
    ) -> CommandDecision

    func evaluate(
        voiceCommand: VoiceCommand,
        systemState: SystemState,
        settings: UserSettings
    ) -> CommandDecision

    func resetCooldowns()
}

/// Central gatekeeper enforcing confidence thresholds, active state, cooldowns, and confirmation rules.
/// Input engines never trigger macOS actions directly.
@MainActor
final class CommandEngine: CommandEngineProtocol {
    private var lastDiscreteActionTime: Date?

    func evaluate(
        gesture: GestureEvent,
        systemState: SystemState,
        settings: UserSettings
    ) -> CommandDecision {
        guard systemState == .active else {
            return .rejected(reason: "System is not active.")
        }

        guard gesture.confidence >= settings.minimumConfidence else {
            return .rejected(reason: "Confidence below threshold.")
        }

        let mappedAction: MacAction
        switch gesture.type {
        case .pointerMove:
            guard let point = gesture.normalizedPosition else {
                return .rejected(reason: "Missing pointer coordinates.")
            }
            return .approved(ActionRequest(action: .movePointer(point), source: .gesture, timestamp: gesture.timestamp))
        case .pinchClick:
            mappedAction = .leftClick
        case .doubleClick:
            mappedAction = .doubleClick
        case .rightClick:
            mappedAction = .rightClick
        case .scrollUp:
            mappedAction = .scroll(deltaY: settings.scrollSpeed)
        case .scrollDown:
            mappedAction = .scroll(deltaY: -settings.scrollSpeed)
        }

        return applyCooldownAndSafety(
            action: mappedAction,
            source: .gesture,
            timestamp: gesture.timestamp,
            settings: settings
        )
    }

    func evaluate(
        voiceCommand: VoiceCommand,
        systemState: SystemState,
        settings: UserSettings
    ) -> CommandDecision {
        guard systemState == .active else {
            return .rejected(reason: "System is not active.")
        }

        guard voiceCommand.confidence >= settings.minimumConfidence else {
            return .rejected(reason: "Voice confidence below threshold.")
        }

        let normalized = voiceCommand.phrase
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        let mappedAction: MacAction
        switch normalized {
        case "open safari":
            mappedAction = .openApplication(name: "Safari")
        case "scroll down":
            mappedAction = .scroll(deltaY: -settings.scrollSpeed)
        case "scroll up":
            mappedAction = .scroll(deltaY: settings.scrollSpeed)
        case "increase volume":
            mappedAction = .adjustVolume(delta: 1)
        case "decrease volume":
            mappedAction = .adjustVolume(delta: -1)
        case "switch window":
            mappedAction = .switchWindow
        case "delete item":
            mappedAction = .deleteItem
        default:
            return .rejected(reason: "Command not in allow-list.")
        }

        return applyCooldownAndSafety(
            action: mappedAction,
            source: .voice,
            timestamp: voiceCommand.timestamp,
            settings: settings
        )
    }

    func resetCooldowns() {
        lastDiscreteActionTime = nil
    }

    private func applyCooldownAndSafety(
        action: MacAction,
        source: ActionSource,
        timestamp: Date,
        settings: UserSettings
    ) -> CommandDecision {
        let cooldownSeconds = Double(settings.actionCooldownMs) / 1000.0
        if let lastTime = lastDiscreteActionTime,
           timestamp.timeIntervalSince(lastTime) < cooldownSeconds {
            return .rejected(reason: "Cooldown active.")
        }

        lastDiscreteActionTime = timestamp
        let needsConfirm = action.isSensitive && settings.requireConfirmationForSensitive
        let request = ActionRequest(
            action: action,
            source: source,
            requiresConfirmation: needsConfirm,
            timestamp: timestamp
        )
        return needsConfirm ? .requiresConfirmation(request) : .approved(request)
    }
}
