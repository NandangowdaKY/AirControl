import Foundation
import ApplicationServices
import CoreGraphics

enum MacActionError: LocalizedError {
    case accessibilityNotGranted
    case eventCreationFailed

    var errorDescription: String? {
        switch self {
        case .accessibilityNotGranted:
            return "Accessibility permission is required to move or click the Mac cursor."
        case .eventCreationFailed:
            return "Could not construct a Core Graphics system event."
        }
    }
}

@MainActor
protocol MacActionProviderProtocol: AnyObject {
    var isAccessibilityTrusted: Bool { get }
    func perform(_ action: MacAction) throws
}

@MainActor
final class MacActionProvider: MacActionProviderProtocol {
    var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    func perform(_ action: MacAction) throws {
        guard isAccessibilityTrusted else {
            throw MacActionError.accessibilityNotGranted
        }

        switch action {
        case .movePointer(let normalizedPoint):
            try movePointer(toNormalized: normalizedPoint)
        case .leftClick:
            try performClick(button: .left, clickCount: 1)
        case .doubleClick:
            try performClick(button: .left, clickCount: 2)
        case .rightClick:
            try performClick(button: .right, clickCount: 1)
        case .scroll(let deltaY):
            try performScroll(deltaY: deltaY)
        case .openApplication, .adjustVolume, .switchWindow, .deleteItem:
            // Implemented in Phase 3 (Voice & App Automation)
            break
        }
    }

    private func movePointer(toNormalized point: CGPoint) throws {
        let bounds = CGDisplayBounds(CGMainDisplayID())
        let clampedX = min(max(point.x, 0.0), 1.0)
        let clampedY = min(max(point.y, 0.0), 1.0)
        let target = CGPoint(
            x: bounds.origin.x + clampedX * bounds.width,
            y: bounds.origin.y + clampedY * bounds.height
        )

        guard let moveEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: target,
            mouseButton: .left
        ) else {
            throw MacActionError.eventCreationFailed
        }

        moveEvent.post(tap: .cghidEventTap)
    }

    private func performClick(button: CGMouseButton, clickCount: Int64) throws {
        let currentPos = CGEvent(source: nil)?.location ?? .zero
        let downType: CGEventType = (button == .left) ? .leftMouseDown : .rightMouseDown
        let upType: CGEventType = (button == .left) ? .leftMouseUp : .rightMouseUp

        for step in 1...clickCount {
            guard let down = CGEvent(
                mouseEventSource: nil,
                mouseType: downType,
                mouseCursorPosition: currentPos,
                mouseButton: button
            ),
            let up = CGEvent(
                mouseEventSource: nil,
                mouseType: upType,
                mouseCursorPosition: currentPos,
                mouseButton: button
            ) else {
                throw MacActionError.eventCreationFailed
            }

            down.setIntegerValueField(.mouseEventClickState, value: step)
            up.setIntegerValueField(.mouseEventClickState, value: step)

            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }

    private func performScroll(deltaY: Double) throws {
        let pixels = Int32((deltaY * 36.0).rounded())
        guard let scrollEvent = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 1,
            wheel1: pixels,
            wheel2: 0,
            wheel3: 0
        ) else {
            throw MacActionError.eventCreationFailed
        }
        scrollEvent.post(tap: .cghidEventTap)
    }
}
