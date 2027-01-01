import Foundation

enum GestureActionBinding: String, CaseIterable, Identifiable, Codable, Sendable {
    case leftClick = "Left Click"
    case doubleClick = "Double Click"
    case rightClick = "Right Click"
    case playPauseMedia = "Play / Pause Media"
    case missionControl = "Mission Control"
    case switchApp = "Switch App"

    var id: String { rawValue }

    var macAction: MacAction {
        switch self {
        case .leftClick: return .leftClick
        case .doubleClick: return .doubleClick
        case .rightClick: return .rightClick
        case .playPauseMedia: return .playPauseMedia
        case .missionControl: return .missionControl
        case .switchApp: return .switchApp
        }
    }
}

enum CustomVoiceActionKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case openURL = "Open Website URL"
    case openApp = "Open Mac App"
    case typeText = "Type Text Snippet"
    case builtIn = "Built-in Action"

    var id: String { rawValue }
}

enum BuiltInQuickAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case takeScreenshot = "Take Screenshot"
    case playPauseMedia = "Play / Pause Media"
    case missionControl = "Mission Control"
    case volumeUp = "Volume Up"
    case volumeDown = "Volume Down"
    case mute = "Mute Audio"
    case newTab = "New Browser Tab"
    case zoomIn = "Zoom In"
    case zoomOut = "Zoom Out"

    var id: String { rawValue }

    var macAction: MacAction {
        switch self {
        case .takeScreenshot: return .takeScreenshot
        case .playPauseMedia: return .playPauseMedia
        case .missionControl: return .missionControl
        case .volumeUp: return .adjustVolume(delta: 10)
        case .volumeDown: return .adjustVolume(delta: -10)
        case .mute: return .setMute(true)
        case .newTab: return .newTab
        case .zoomIn: return .zoomIn
        case .zoomOut: return .zoomOut
        }
    }
}

struct CustomVoiceMapping: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var phrase: String
    var kind: CustomVoiceActionKind
    var payload: String
    var isEnabled: Bool

    init(
        id: UUID = UUID(),
        phrase: String,
        kind: CustomVoiceActionKind,
        payload: String,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.phrase = phrase
        self.kind = kind
        self.payload = payload
        self.isEnabled = isEnabled
    }

    var normalizedPhrase: String {
        VoiceCommandParser.normalize(phrase)
    }

    var resolvedAction: MacAction? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        switch kind {
        case .openURL:
            let urlString = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
            return .openURL(urlString)
        case .openApp:
            return .openApplication(name: trimmed)
        case .typeText:
            return .typeText(trimmed)
        case .builtIn:
            return BuiltInQuickAction(rawValue: trimmed)?.macAction
        }
    }
}
