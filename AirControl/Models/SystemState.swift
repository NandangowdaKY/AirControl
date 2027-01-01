import Foundation

enum SystemState: Equatable, Sendable {
    case idle
    case starting
    case active
    case paused
    case permissionNeeded(missing: [PermissionKind])
    case error(message: String)

    var label: String {
        switch self {
        case .idle: return "Idle"
        case .starting: return "Starting…"
        case .active: return "Active"
        case .paused: return "Paused"
        case .permissionNeeded: return "Permission Needed"
        case .error: return "Error"
        }
    }

    var detailText: String {
        switch self {
        case .idle:
            return "AirControl is stopped. Standard keyboard and trackpad remain unaffected."
        case .starting:
            return "Checking permissions and initializing input modules…"
        case .active:
            return "AirControl is active and routing inputs through CommandEngine."
        case .paused:
            return "Control is paused. No system actions will be executed."
        case .permissionNeeded(let missing):
            let names = missing.map(\.displayName).joined(separator: ", ")
            return "Grant required access before starting: \(names)."
        case .error(let message):
            return message
        }
    }

    var isRunningOrPaused: Bool {
        switch self {
        case .active, .paused, .starting: return true
        default: return false
        }
    }
}

enum InputMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case gestureOnly = "Gesture Only"
    case voiceOnly = "Voice Only"
    case combined = "Combined (Gesture + Voice)"

    var id: String { rawValue }

    var requiresCamera: Bool {
        self == .gestureOnly || self == .combined
    }

    var requiresVoice: Bool {
        self == .voiceOnly || self == .combined
    }
}

enum ConflictPolicy: String, CaseIterable, Identifiable, Codable, Sendable {
    case voicePriority = "Voice Priority"
    case gesturePriority = "Gesture Priority"
    case firstWins = "First Input Wins"

    var id: String { rawValue }

    var explanation: String {
        switch self {
        case .voicePriority:
            return "When a voice command fires, overlapping gesture clicks/scrolls are briefly suppressed (pointer motion stays smooth)."
        case .gesturePriority:
            return "When a gesture click/scroll fires, overlapping voice actions are briefly suppressed (safety/control voice commands still work)."
        case .firstWins:
            return "Both channels share a strict cooldown; whichever deliberate input arrives first executes."
        }
    }
}

struct PendingConfirmation: Identifiable, Equatable, Sendable {
    let id: UUID
    let request: ActionRequest
    let createdAt: Date
    let expiresAt: Date

    init(
        id: UUID = UUID(),
        request: ActionRequest,
        createdAt: Date = Date(),
        timeoutSeconds: TimeInterval = 10.0
    ) {
        self.id = id
        self.request = request
        self.createdAt = createdAt
        self.expiresAt = createdAt.addingTimeInterval(timeoutSeconds)
    }
}

enum PermissionKind: String, CaseIterable, Identifiable, Equatable, Sendable {
    case camera
    case microphone
    case speechRecognition
    case accessibility

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .camera: return "Camera"
        case .microphone: return "Microphone"
        case .speechRecognition: return "Speech Recognition"
        case .accessibility: return "Accessibility"
        }
    }

    var symbolName: String {
        switch self {
        case .camera: return "video.fill"
        case .microphone: return "mic.fill"
        case .speechRecognition: return "waveform"
        case .accessibility: return "accessibility"
        }
    }

    var purpose: String {
        switch self {
        case .camera:
            return "Reads hand position and gestures locally from the built-in webcam."
        case .microphone:
            return "Captures audio locally when voice control is enabled."
        case .speechRecognition:
            return "Converts spoken commands into allow-listed Mac actions."
        case .accessibility:
            return "Allows approved pointer, scroll, and window interactions across macOS."
        }
    }
}

enum PermissionStatus: String, Equatable, Sendable {
    case notDetermined = "Not Requested"
    case granted = "Granted"
    case denied = "Denied"
    case restricted = "Restricted"

    var isGranted: Bool { self == .granted }
}

enum AppearanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }
}
