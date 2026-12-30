import Foundation

enum AppSection: String, CaseIterable, Identifiable, Sendable {
    case dashboard = "Dashboard"
    case gestureControl = "Gesture Control"
    case voiceControl = "Voice Control"
    case commandCentre = "Command Centre"
    case history = "History"
    case customisation = "Customisation"
    case settings = "Settings"
    case help = "Help"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.bottom.50percent"
        case .gestureControl: return "hand.raised.fill"
        case .voiceControl: return "waveform.and.mic"
        case .commandCentre: return "terminal.fill"
        case .history: return "clock.arrow.circlepath"
        case .customisation: return "slider.horizontal.3"
        case .settings: return "gearshape.fill"
        case .help: return "questionmark.circle.fill"
        }
    }

    var subtitle: String {
        switch self {
        case .dashboard: return "Overall control and system status"
        case .gestureControl: return "Camera and hand-gesture configuration"
        case .voiceControl: return "Microphone and voice command controls"
        case .commandCentre: return "Allow-listed actions and execution rules"
        case .history: return "Previously recognised commands"
        case .customisation: return "Personal gesture and voice mappings"
        case .settings: return "Permissions, preferences and appearance"
        case .help: return "Instructions and troubleshooting"
        }
    }
}
