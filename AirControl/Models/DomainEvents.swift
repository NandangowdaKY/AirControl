import Foundation
import CoreGraphics

enum GestureType: String, Codable, Sendable {
    case pointerMove
    case pinchClick
    case doubleClick
    case rightClick
    case scrollUp
    case scrollDown
}

struct GestureEvent: Equatable, Sendable {
    let type: GestureType
    let confidence: Double
    let normalizedPosition: CGPoint?
    let timestamp: Date

    init(
        type: GestureType,
        confidence: Double,
        normalizedPosition: CGPoint? = nil,
        timestamp: Date = Date()
    ) {
        self.type = type
        self.confidence = confidence
        self.normalizedPosition = normalizedPosition
        self.timestamp = timestamp
    }
}

struct VoiceCommand: Equatable, Sendable {
    let phrase: String
    let confidence: Double
    let timestamp: Date

    init(phrase: String, confidence: Double, timestamp: Date = Date()) {
        self.phrase = phrase
        self.confidence = confidence
        self.timestamp = timestamp
    }
}

enum ActionSource: String, Codable, Sendable {
    case gesture = "Gesture"
    case voice = "Voice"
    case system = "System"
}

enum MacAction: Equatable, Sendable {
    case movePointer(CGPoint)
    case leftClick
    case doubleClick
    case rightClick
    case scroll(deltaY: Double)
    case openApplication(name: String)
    case adjustVolume(delta: Int)
    case switchWindow
    case deleteItem

    var displayName: String {
        switch self {
        case .movePointer: return "Move Pointer"
        case .leftClick: return "Left Click"
        case .doubleClick: return "Double Click"
        case .rightClick: return "Right Click"
        case .scroll(let deltaY): return deltaY >= 0 ? "Scroll Up" : "Scroll Down"
        case .openApplication(let name): return "Open \(name)"
        case .adjustVolume(let delta): return delta >= 0 ? "Increase Volume" : "Decrease Volume"
        case .switchWindow: return "Switch Window"
        case .deleteItem: return "Delete Item"
        }
    }

    var isSensitive: Bool {
        switch self {
        case .deleteItem: return true
        default: return false
        }
    }
}

struct ActionRequest: Equatable, Sendable {
    let action: MacAction
    let source: ActionSource
    let requiresConfirmation: Bool
    let timestamp: Date

    init(
        action: MacAction,
        source: ActionSource,
        requiresConfirmation: Bool = false,
        timestamp: Date = Date()
    ) {
        self.action = action
        self.source = source
        self.requiresConfirmation = requiresConfirmation
        self.timestamp = timestamp
    }
}

struct CommandHistoryEntry: Identifiable, Equatable, Sendable {
    let id: UUID
    let timestamp: Date
    let source: ActionSource
    let summary: String
    let outcome: String

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        source: ActionSource,
        summary: String,
        outcome: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.source = source
        self.summary = summary
        self.outcome = outcome
    }
}
