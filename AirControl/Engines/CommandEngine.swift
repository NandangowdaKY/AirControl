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

        let trimmed = voiceCommand.phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.lowercased()

        let mappedAction: MacAction?
        if normalized.hasPrefix("aircontrol section ") {
            let key = String(normalized.dropFirst("aircontrol section ".count))
            if let section = VoiceCommandParser.inAppSectionPhrases[key] {
                mappedAction = .navigateAppSection(section)
            } else {
                mappedAction = nil
            }
        } else if normalized.hasPrefix("close app ") {
            let appName = String(trimmed.dropFirst("close app ".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            mappedAction = appName.isEmpty ? nil : .closeApplication(name: appName)
        } else if normalized.hasPrefix("open app ") {
            let appName = String(trimmed.dropFirst("open app ".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            mappedAction = appName.isEmpty ? nil : .openApplication(name: appName)
        } else if normalized.hasPrefix("open ") {
            let spokenApp = String(trimmed.dropFirst("open ".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if spokenApp.lowercased() == "system settings" || spokenApp.lowercased() == "system setting" {
                mappedAction = .openApplication(name: "System Settings")
            } else if let section = VoiceCommandParser.inAppSectionPhrases[spokenApp.lowercased()] {
                mappedAction = .navigateAppSection(section)
            } else if let resolvedName = InstalledAppCatalog.shared.resolveOpenableName(spokenName: spokenApp) {
                mappedAction = .openApplication(name: resolvedName)
            } else {
                mappedAction = nil
            }
        } else if normalized.hasPrefix("search ") {
            let query = String(normalized.dropFirst("search ".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            mappedAction = query.isEmpty ? nil : .webSearch(query: query)
        } else {
            switch normalized {
            case "go back to aircontrol", "go back to air control",
                 "back to aircontrol", "back to air control",
                 "return to aircontrol", "return to air control",
                 "switch to aircontrol", "switch to air control",
                 "show aircontrol", "show air control",
                 "open aircontrol", "open air control":
                mappedAction = .showAirControl
            case "go back to previous app", "back to previous app",
                 "return to previous app", "go to previous app",
                 "switch to previous app", "previous app",
                 "last app", "switch back":
                mappedAction = .returnToPreviousApp
            case "pause control", "pause aircontrol", "pause air control":
                mappedAction = .pauseControl
            case "stop control", "stop listening", "stop aircontrol", "stop air control":
                mappedAction = .stopControl
            case "scroll down":
                mappedAction = .lineScroll(lines: -Int(max((settings.scrollSpeed * 7.0).rounded(), 4)))
            case "scroll up":
                mappedAction = .lineScroll(lines: Int(max((settings.scrollSpeed * 7.0).rounded(), 4)))
            case "increase volume", "volume up":
                mappedAction = .adjustVolume(delta: 10)
            case "decrease volume", "volume down":
                mappedAction = .adjustVolume(delta: -10)
            case "mute", "mute volume":
                mappedAction = .setMute(true)
            case "unmute", "unmute volume":
                mappedAction = .setMute(false)
            case "go back", "navigate back":
                mappedAction = .navigateBack
            case "go forward", "navigate forward":
                mappedAction = .navigateForward
            case "click", "left click":
                mappedAction = .leftClick
            case "double click":
                mappedAction = .doubleClick
            case "right click":
                mappedAction = .rightClick
            case "press enter", "hit enter":
                mappedAction = .pressEnter
            case "press escape", "escape":
                mappedAction = .pressEscape
            case "copy":
                mappedAction = .copySelection
            case "paste":
                mappedAction = .pasteClipboard
            case "undo":
                mappedAction = .undoAction
            case "select all":
                mappedAction = .selectAll
            case "close window", "close tab":
                mappedAction = .closeWindow
            case "minimize window", "minimise window":
                mappedAction = .minimizeWindow
            case "switch app", "next app":
                mappedAction = .switchApp
            case "take screenshot", "take a screenshot", "screenshot":
                mappedAction = .takeScreenshot
            case "switch window", "next window":
                mappedAction = .switchWindow
            case "delete item":
                mappedAction = .deleteItem
            default:
                mappedAction = nil
            }
        }

        guard let action = mappedAction else {
            return .rejected(reason: "Command not in allow-list.")
        }

        return applyCooldownAndSafety(
            action: action,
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
