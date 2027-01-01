import Foundation
import ApplicationServices
import CoreGraphics
import AppKit

enum MacActionError: LocalizedError {
    case accessibilityNotGranted
    case eventCreationFailed
    case applicationNotFound(String)
    case actionFailed(String)

    var errorDescription: String? {
        switch self {
        case .accessibilityNotGranted:
            return "Accessibility permission is required to control other apps (enable AirControl in System Settings → Privacy & Security → Accessibility)."
        case .eventCreationFailed:
            return "Could not construct a Core Graphics system event."
        case .applicationNotFound(let name):
            return "Could not find application \"\(name)\" on this Mac."
        case .actionFailed(let message):
            return message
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

    private var eventSource: CGEventSource? {
        CGEventSource(stateID: .hidSystemState)
    }

    private var currentFrontApp: NSRunningApplication?
    private var previousFrontApp: NSRunningApplication?
    private var workspaceObserver: NSObjectProtocol?

    init() {
        currentFrontApp = NSWorkspace.shared.frontmostApplication
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let activated = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let current = self.currentFrontApp,
                   current.processIdentifier != activated.processIdentifier {
                    self.previousFrontApp = current
                }
                self.currentFrontApp = activated
            }
        }
    }

    func perform(_ action: MacAction) throws {
        switch action {
        case .movePointer(let normalizedPoint):
            try requireAccessibility()
            try postMouseEvent(type: .mouseMoved, normalizedPoint: normalizedPoint, button: .left)
        case .leftClick:
            try requireAccessibility()
            try performClick(button: .left, clickCount: 1)
        case .doubleClick:
            try requireAccessibility()
            try performClick(button: .left, clickCount: 2)
        case .rightClick:
            try requireAccessibility()
            try performClick(button: .right, clickCount: 1)
        case .dragStart(let point):
            try requireAccessibility()
            try postMouseEvent(type: .leftMouseDown, normalizedPoint: point, button: .left)
        case .dragMove(let point):
            try requireAccessibility()
            try postMouseEvent(type: .leftMouseDragged, normalizedPoint: point, button: .left)
        case .dragEnd(let point):
            try requireAccessibility()
            try postMouseEvent(type: .leftMouseUp, normalizedPoint: point, button: .left)
        case .scroll(let deltaY):
            try requireAccessibility()
            try performPixelScroll(deltaY: deltaY)
        case .lineScroll(let lines):
            try requireAccessibility()
            try performLineScroll(lines: lines)
        case .openApplication(let name):
            try openApplication(named: name)
        case .closeApplication(let name):
            try closeApplication(named: name)
        case .openURL(let urlString):
            guard let url = URL(string: urlString) else {
                throw MacActionError.actionFailed("Invalid URL: \(urlString)")
            }
            NSWorkspace.shared.open(url)
        case .typeText(let text):
            try requireAccessibility()
            try typeUnicodeText(text)
        case .returnToPreviousApp:
            try activatePreviousApplication()
        case .navigateAppSection, .showAirControl, .pauseControl, .stopControl, .confirmPendingAction, .cancelPendingAction:
            break
        case .adjustVolume(let delta):
            runAppleScript("set volume output volume ((output volume of (get volume settings)) + (\(delta)))")
        case .setMute(let muted):
            runAppleScript("set volume output muted \(muted ? "true" : "false")")
        case .playPauseMedia:
            try performPlayPauseMedia()
        case .missionControl:
            try requireAccessibility()
            try postKeyCombo(keyCode: 126, flags: .maskControl) // Ctrl + Up
        case .newTab:
            try requireAccessibility()
            try postKeyCombo(keyCode: 17, flags: .maskCommand) // Cmd + T
        case .zoomIn:
            try requireAccessibility()
            try postKeyCombo(keyCode: 24, flags: .maskCommand) // Cmd + =
        case .zoomOut:
            try requireAccessibility()
            try postKeyCombo(keyCode: 27, flags: .maskCommand) // Cmd + -
        case .navigateBack:
            try requireAccessibility()
            try postKeyCombo(keyCode: 33, flags: .maskCommand)
        case .navigateForward:
            try requireAccessibility()
            try postKeyCombo(keyCode: 30, flags: .maskCommand)
        case .pressEnter:
            try requireAccessibility()
            try postKeyCombo(keyCode: 36, flags: [])
        case .pressEscape:
            try requireAccessibility()
            try postKeyCombo(keyCode: 53, flags: [])
        case .copySelection:
            try requireAccessibility()
            try postKeyCombo(keyCode: 8, flags: .maskCommand)
        case .pasteClipboard:
            try requireAccessibility()
            try postKeyCombo(keyCode: 9, flags: .maskCommand)
        case .undoAction:
            try requireAccessibility()
            try postKeyCombo(keyCode: 6, flags: .maskCommand)
        case .selectAll:
            try requireAccessibility()
            try postKeyCombo(keyCode: 0, flags: .maskCommand)
        case .closeWindow:
            try requireAccessibility()
            try postKeyCombo(keyCode: 13, flags: .maskCommand)
        case .minimizeWindow:
            try requireAccessibility()
            try postKeyCombo(keyCode: 46, flags: .maskCommand)
        case .switchApp:
            try activatePreviousApplication()
        case .takeScreenshot:
            takeScreenshot()
        case .webSearch(let query):
            try performWebSearch(query: query)
        case .switchWindow:
            try requireAccessibility()
            try postKeyCombo(keyCode: 50, flags: .maskCommand)
        case .deleteItem:
            try requireAccessibility()
            try postKeyCombo(keyCode: 51, flags: .maskCommand)
        }
    }

    private func requireAccessibility() throws {
        guard isAccessibilityTrusted else {
            throw MacActionError.accessibilityNotGranted
        }
    }

    private func displayPoint(from normalized: CGPoint) -> CGPoint {
        let bounds = CGDisplayBounds(CGMainDisplayID())
        let clampedX = min(max(normalized.x, 0.0), 1.0)
        let clampedY = min(max(normalized.y, 0.0), 1.0)
        return CGPoint(
            x: bounds.origin.x + clampedX * bounds.width,
            y: bounds.origin.y + clampedY * bounds.height
        )
    }

    private func postMouseEvent(type: CGEventType, normalizedPoint: CGPoint, button: CGMouseButton) throws {
        let target = displayPoint(from: normalizedPoint)
        guard let event = CGEvent(
            mouseEventSource: eventSource,
            mouseType: type,
            mouseCursorPosition: target,
            mouseButton: button
        ) else {
            throw MacActionError.eventCreationFailed
        }
        event.post(tap: .cghidEventTap)
    }

    private func performClick(button: CGMouseButton, clickCount: Int64) throws {
        let currentPos = CGEvent(source: nil)?.location ?? .zero
        let downType: CGEventType = (button == .left) ? .leftMouseDown : .rightMouseDown
        let upType: CGEventType = (button == .left) ? .leftMouseUp : .rightMouseUp

        for step in 1...clickCount {
            guard let down = CGEvent(
                mouseEventSource: eventSource,
                mouseType: downType,
                mouseCursorPosition: currentPos,
                mouseButton: button
            ),
            let up = CGEvent(
                mouseEventSource: eventSource,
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

    private func performPixelScroll(deltaY: Double) throws {
        let pixels = Int32((deltaY * 95.0).rounded())
        guard let scrollEvent = CGEvent(
            scrollWheelEvent2Source: eventSource,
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

    private func performLineScroll(lines: Int) throws {
        guard let scrollEvent = CGEvent(
            scrollWheelEvent2Source: eventSource,
            units: .line,
            wheelCount: 1,
            wheel1: Int32(lines),
            wheel2: 0,
            wheel3: 0
        ) else {
            throw MacActionError.eventCreationFailed
        }
        scrollEvent.post(tap: .cghidEventTap)
    }

    private func postKeyCombo(keyCode: CGKeyCode, flags: CGEventFlags) throws {
        guard let down = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: false) else {
            throw MacActionError.eventCreationFailed
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    /// Injects Unicode text directly into the focused app (WhatsApp, Safari, Notes, etc.) without touching the clipboard.
    private func typeUnicodeText(_ text: String) throws {
        let utf16Units = Array(text.utf16)
        guard !utf16Units.isEmpty else { return }

        let chunkSize = 18
        var offset = 0
        while offset < utf16Units.count {
            let end = min(offset + chunkSize, utf16Units.count)
            var slice = Array(utf16Units[offset..<end])

            guard let down = CGEvent(keyboardEventSource: eventSource, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: eventSource, virtualKey: 0, keyDown: false) else {
                throw MacActionError.eventCreationFailed
            }
            down.keyboardSetUnicodeString(stringLength: slice.count, unicodeString: &slice)
            up.keyboardSetUnicodeString(stringLength: slice.count, unicodeString: &slice)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)

            offset = end
        }
    }

    private func performPlayPauseMedia() throws {
        let runningNames = Set(NSWorkspace.shared.runningApplications.compactMap { $0.localizedName?.lowercased() })
        if runningNames.contains("spotify") {
            runAppleScript("tell application \"Spotify\" to playpause")
            return
        }
        if runningNames.contains("music") {
            runAppleScript("tell application \"Music\" to playpause")
            return
        }
        // Fallback for YouTube / browsers / video players in foreground: Spacebar
        try requireAccessibility()
        try postKeyCombo(keyCode: 49, flags: [])
    }

    private func openApplication(named appName: String) throws {
        if let app = InstalledAppCatalog.shared.resolve(spokenName: appName) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: app.url, configuration: config, completionHandler: nil)
            return
        }

        if let webApp = InstalledAppCatalog.shared.resolveWebApp(spokenName: appName) {
            NSWorkspace.shared.open(webApp.url)
            return
        }

        throw MacActionError.applicationNotFound(appName)
    }

    private func closeApplication(named appName: String) throws {
        let normalized = InstalledAppCatalog.normalize(appName)
        if normalized == "aircontrol" || normalized == "air control" {
            throw MacActionError.actionFailed("Say \"Nexus, stop listening\" or press Cmd + Shift + . to stop AirControl.")
        }

        if let runningApp = InstalledAppCatalog.shared.resolveRunningApp(spokenName: appName) {
            if !runningApp.terminate() {
                let targetName = runningApp.localizedName ?? appName
                runAppleScript("tell application \"\(targetName)\" to quit")
            }
            return
        }

        if InstalledAppCatalog.shared.resolveWebApp(spokenName: appName) != nil {
            try requireAccessibility()
            try postKeyCombo(keyCode: 13, flags: .maskCommand)
            return
        }

        throw MacActionError.actionFailed("\"\(appName)\" is not currently running.")
    }

    private func activatePreviousApplication() throws {
        if let prev = previousFrontApp, !prev.isTerminated {
            prev.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            return
        }
        try requireAccessibility()
        try postKeyCombo(keyCode: 48, flags: .maskCommand)
    }

    private func performWebSearch(query: String) throws {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.google.com/search?q=\(encoded)") else {
            throw MacActionError.actionFailed("Could not encode search query.")
        }
        NSWorkspace.shared.open(url)
    }

    private func takeScreenshot() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let filename = "AirControl_Screenshot_\(formatter.string(from: Date())).png"
        let desktopURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop")
            .appendingPathComponent(filename)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", desktopURL.path]
        try? process.run()
    }

    private func runAppleScript(_ source: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        try? process.run()
    }
}
