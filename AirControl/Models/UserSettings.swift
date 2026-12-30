import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class UserSettings {
    private enum Keys {
        static let activeMode = "aircontrol.activeMode"
        static let appearance = "aircontrol.appearance"
        static let pointerSpeed = "aircontrol.pointerSpeed"
        static let gestureSensitivity = "aircontrol.gestureSensitivity"
        static let scrollSpeed = "aircontrol.scrollSpeed"
        static let minimumConfidence = "aircontrol.minimumConfidence"
        static let gestureHoldDurationMs = "aircontrol.gestureHoldDurationMs"
        static let actionCooldownMs = "aircontrol.actionCooldownMs"
        static let requireConfirmationForSensitive = "aircontrol.requireConfirmationForSensitive"
        static let showActiveIndicators = "aircontrol.showActiveIndicators"
        static let preferOnDeviceSpeech = "aircontrol.preferOnDeviceSpeech"
    }

    private let defaults: UserDefaults

    var activeMode: InputMode {
        didSet { defaults.set(activeMode.rawValue, forKey: Keys.activeMode) }
    }

    var appearance: AppearanceMode {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    var pointerSpeed: Double {
        didSet { defaults.set(pointerSpeed, forKey: Keys.pointerSpeed) }
    }

    var gestureSensitivity: Double {
        didSet { defaults.set(gestureSensitivity, forKey: Keys.gestureSensitivity) }
    }

    var scrollSpeed: Double {
        didSet { defaults.set(scrollSpeed, forKey: Keys.scrollSpeed) }
    }

    var minimumConfidence: Double {
        didSet { defaults.set(minimumConfidence, forKey: Keys.minimumConfidence) }
    }

    var gestureHoldDurationMs: Int {
        didSet { defaults.set(gestureHoldDurationMs, forKey: Keys.gestureHoldDurationMs) }
    }

    var actionCooldownMs: Int {
        didSet { defaults.set(actionCooldownMs, forKey: Keys.actionCooldownMs) }
    }

    var requireConfirmationForSensitive: Bool {
        didSet { defaults.set(requireConfirmationForSensitive, forKey: Keys.requireConfirmationForSensitive) }
    }

    var showActiveIndicators: Bool {
        didSet { defaults.set(showActiveIndicators, forKey: Keys.showActiveIndicators) }
    }

    var preferOnDeviceSpeech: Bool {
        didSet { defaults.set(preferOnDeviceSpeech, forKey: Keys.preferOnDeviceSpeech) }
    }

    var preferredColorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let rawMode = defaults.string(forKey: Keys.activeMode),
           let mode = InputMode(rawValue: rawMode) {
            self.activeMode = mode
        } else {
            self.activeMode = .gestureOnly
        }

        if let rawAppearance = defaults.string(forKey: Keys.appearance),
           let mode = AppearanceMode(rawValue: rawAppearance) {
            self.appearance = mode
        } else {
            self.appearance = .system
        }

        self.pointerSpeed = defaults.object(forKey: Keys.pointerSpeed) as? Double ?? 1.0
        self.gestureSensitivity = defaults.object(forKey: Keys.gestureSensitivity) as? Double ?? 0.75
        self.scrollSpeed = defaults.object(forKey: Keys.scrollSpeed) as? Double ?? 1.0
        self.minimumConfidence = defaults.object(forKey: Keys.minimumConfidence) as? Double ?? 0.75
        self.gestureHoldDurationMs = defaults.object(forKey: Keys.gestureHoldDurationMs) as? Int ?? 180
        self.actionCooldownMs = defaults.object(forKey: Keys.actionCooldownMs) as? Int ?? 350
        self.requireConfirmationForSensitive = defaults.object(forKey: Keys.requireConfirmationForSensitive) as? Bool ?? true
        self.showActiveIndicators = defaults.object(forKey: Keys.showActiveIndicators) as? Bool ?? true
        self.preferOnDeviceSpeech = defaults.object(forKey: Keys.preferOnDeviceSpeech) as? Bool ?? true
    }

    func resetToDefaults() {
        activeMode = .gestureOnly
        appearance = .system
        pointerSpeed = 1.0
        gestureSensitivity = 0.75
        scrollSpeed = 1.0
        minimumConfidence = 0.75
        gestureHoldDurationMs = 180
        actionCooldownMs = 350
        requireConfirmationForSensitive = true
        showActiveIndicators = true
        preferOnDeviceSpeech = true
    }
}
