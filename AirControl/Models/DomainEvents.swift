import Foundation
import CoreGraphics

enum GestureType: String, Codable, Sendable {
    case pointerMove
    case pinchClick
    case doubleClick
    case rightClick
    case scrollUp
    case scrollDown
    case dragStart
    case dragMove
    case dragEnd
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
    case dragStart(CGPoint)
    case dragMove(CGPoint)
    case dragEnd(CGPoint)
    case scroll(deltaY: Double)
    case lineScroll(lines: Int)
    case openApplication(name: String)
    case closeApplication(name: String)
    case openURL(String)
    case typeText(String)
    case navigateAppSection(AppSection)
    case showAirControl
    case returnToPreviousApp
    case pauseControl
    case stopControl
    case confirmPendingAction
    case cancelPendingAction
    case adjustVolume(delta: Int)
    case setMute(Bool)
    case playPauseMedia
    case missionControl
    case newTab
    case zoomIn
    case zoomOut
    case navigateBack
    case navigateForward
    case pressEnter
    case pressEscape
    case copySelection
    case pasteClipboard
    case undoAction
    case selectAll
    case closeWindow
    case minimizeWindow
    case switchApp
    case takeScreenshot
    case webSearch(query: String)
    case switchWindow
    case deleteItem

    var displayName: String {
        switch self {
        case .movePointer: return "Move Pointer"
        case .leftClick: return "Left Click"
        case .doubleClick: return "Double Click"
        case .rightClick: return "Right Click"
        case .dragStart: return "Drag Start"
        case .dragMove: return "Dragging"
        case .dragEnd: return "Drag Drop"
        case .scroll(let deltaY): return deltaY >= 0 ? "Scroll Up" : "Scroll Down"
        case .lineScroll(let lines): return lines >= 0 ? "Scroll Up" : "Scroll Down"
        case .openApplication(let name): return "Open \(name)"
        case .closeApplication(let name): return "Close \(name)"
        case .openURL(let url): return "Open \(url)"
        case .typeText(let text):
            let preview = text.count > 26 ? String(text.prefix(26)) + "…" : text
            return "Type \"\(preview)\""
        case .navigateAppSection(let section): return "AirControl → \(section.rawValue)"
        case .showAirControl: return "Show AirControl"
        case .returnToPreviousApp: return "Previous App"
        case .pauseControl: return "Pause AirControl"
        case .stopControl: return "Stop AirControl"
        case .confirmPendingAction: return "Confirm Pending Action"
        case .cancelPendingAction: return "Cancel Pending Action"
        case .adjustVolume(let delta): return delta >= 0 ? "Increase Volume" : "Decrease Volume"
        case .setMute(let muted): return muted ? "Mute Volume" : "Unmute Volume"
        case .playPauseMedia: return "Play / Pause Media"
        case .missionControl: return "Mission Control"
        case .newTab: return "New Tab"
        case .zoomIn: return "Zoom In"
        case .zoomOut: return "Zoom Out"
        case .navigateBack: return "Navigate Back"
        case .navigateForward: return "Navigate Forward"
        case .pressEnter: return "Press Enter"
        case .pressEscape: return "Press Escape"
        case .copySelection: return "Copy"
        case .pasteClipboard: return "Paste"
        case .undoAction: return "Undo"
        case .selectAll: return "Select All"
        case .closeWindow: return "Close Window"
        case .minimizeWindow: return "Minimize Window"
        case .switchApp: return "Switch App"
        case .takeScreenshot: return "Take Screenshot"
        case .webSearch(let query): return "Search \"\(query)\""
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

    var bypassesConflictAndCooldown: Bool {
        switch self {
        case .pauseControl, .stopControl, .confirmPendingAction, .cancelPendingAction, .showAirControl,
             .dragStart, .dragMove, .dragEnd:
            return true
        default:
            return false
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
