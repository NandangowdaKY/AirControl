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
        static let cursorControlEnabled = "aircontrol.cursorControlEnabled"
        static let showLandmarkOverlay = "aircontrol.showLandmarkOverlay"
        static let mirrorCamera = "aircontrol.mirrorCamera"
        static let calibrationPadding = "aircontrol.calibrationPadding"
        static let smoothingFactor = "aircontrol.smoothingFactor"
        static let pinchThreshold = "aircontrol.pinchThreshold"
        static let voiceControlEnabled = "aircontrol.voiceControlEnabled"
        static let voiceAudioFeedback = "aircontrol.voiceAudioFeedback"
        static let requireWakeWord = "aircontrol.requireWakeWord"
        static let wakeWord = "aircontrol.wakeWord"
        static let conflictPolicy = "aircontrol.conflictPolicy"
        static let conflictWindowMs = "aircontrol.conflictWindowMs"
        static let dragAndDropEnabled = "aircontrol.dragAndDropEnabled"
        static let indexPinchBinding = "aircontrol.indexPinchBinding"
        static let middlePinchBinding = "aircontrol.middlePinchBinding"
        static let customVoiceMappings = "aircontrol.customVoiceMappings"
        static let hasCompletedOnboarding = "aircontrol.hasCompletedOnboarding"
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

    var cursorControlEnabled: Bool {
        didSet { defaults.set(cursorControlEnabled, forKey: Keys.cursorControlEnabled) }
    }

    var showLandmarkOverlay: Bool {
        didSet { defaults.set(showLandmarkOverlay, forKey: Keys.showLandmarkOverlay) }
    }

    var mirrorCamera: Bool {
        didSet { defaults.set(mirrorCamera, forKey: Keys.mirrorCamera) }
    }

    var calibrationPadding: Double {
        didSet { defaults.set(calibrationPadding, forKey: Keys.calibrationPadding) }
    }

    var smoothingFactor: Double {
        didSet { defaults.set(smoothingFactor, forKey: Keys.smoothingFactor) }
    }

    var pinchThreshold: Double {
        didSet { defaults.set(pinchThreshold, forKey: Keys.pinchThreshold) }
    }

    var voiceControlEnabled: Bool {
        didSet { defaults.set(voiceControlEnabled, forKey: Keys.voiceControlEnabled) }
    }

    var voiceAudioFeedback: Bool {
        didSet { defaults.set(voiceAudioFeedback, forKey: Keys.voiceAudioFeedback) }
    }

    var requireWakeWord: Bool {
        didSet { defaults.set(requireWakeWord, forKey: Keys.requireWakeWord) }
    }

    var wakeWord: String {
        didSet { defaults.set(wakeWord, forKey: Keys.wakeWord) }
    }

    var conflictPolicy: ConflictPolicy {
        didSet { defaults.set(conflictPolicy.rawValue, forKey: Keys.conflictPolicy) }
    }

    var conflictWindowMs: Int {
        didSet { defaults.set(conflictWindowMs, forKey: Keys.conflictWindowMs) }
    }

    // Phase 5 Customisation & Advanced Features
    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
    }

    var dragAndDropEnabled: Bool {
        didSet { defaults.set(dragAndDropEnabled, forKey: Keys.dragAndDropEnabled) }
    }

    var indexPinchBinding: GestureActionBinding {
        didSet { defaults.set(indexPinchBinding.rawValue, forKey: Keys.indexPinchBinding) }
    }

    var middlePinchBinding: GestureActionBinding {
        didSet { defaults.set(middlePinchBinding.rawValue, forKey: Keys.middlePinchBinding) }
    }

    var customVoiceMappings: [CustomVoiceMapping] {
        didSet {
            if let data = try? JSONEncoder().encode(customVoiceMappings) {
                defaults.set(data, forKey: Keys.customVoiceMappings)
            }
        }
    }

    var calibrationRegion: CalibrationRegion {
        CalibrationRegion(padding: calibrationPadding)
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
            self.activeMode = .combined
        }

        if let rawAppearance = defaults.string(forKey: Keys.appearance),
           let mode = AppearanceMode(rawValue: rawAppearance) {
            self.appearance = mode
        } else {
            self.appearance = .system
        }

        if let rawPolicy = defaults.string(forKey: Keys.conflictPolicy),
           let policy = ConflictPolicy(rawValue: rawPolicy) {
            self.conflictPolicy = policy
        } else {
            self.conflictPolicy = .voicePriority
        }

        if let rawIndex = defaults.string(forKey: Keys.indexPinchBinding),
           let binding = GestureActionBinding(rawValue: rawIndex) {
            self.indexPinchBinding = binding
        } else {
            self.indexPinchBinding = .leftClick
        }

        if let rawMiddle = defaults.string(forKey: Keys.middlePinchBinding),
           let binding = GestureActionBinding(rawValue: rawMiddle) {
            self.middlePinchBinding = binding
        } else {
            self.middlePinchBinding = .rightClick
        }

        if let data = defaults.data(forKey: Keys.customVoiceMappings),
           let decoded = try? JSONDecoder().decode([CustomVoiceMapping].self, from: data) {
            self.customVoiceMappings = decoded
        } else {
            self.customVoiceMappings = []
        }

        self.pointerSpeed = defaults.object(forKey: Keys.pointerSpeed) as? Double ?? 1.0
        self.gestureSensitivity = defaults.object(forKey: Keys.gestureSensitivity) as? Double ?? 0.75
        self.scrollSpeed = defaults.object(forKey: Keys.scrollSpeed) as? Double ?? 1.0
        self.minimumConfidence = defaults.object(forKey: Keys.minimumConfidence) as? Double ?? 0.45
        self.gestureHoldDurationMs = defaults.object(forKey: Keys.gestureHoldDurationMs) as? Int ?? 40
        self.actionCooldownMs = defaults.object(forKey: Keys.actionCooldownMs) as? Int ?? 350
        self.requireConfirmationForSensitive = defaults.object(forKey: Keys.requireConfirmationForSensitive) as? Bool ?? true
        self.showActiveIndicators = defaults.object(forKey: Keys.showActiveIndicators) as? Bool ?? true
        self.preferOnDeviceSpeech = defaults.object(forKey: Keys.preferOnDeviceSpeech) as? Bool ?? true

        self.cursorControlEnabled = defaults.object(forKey: Keys.cursorControlEnabled) as? Bool ?? true
        self.showLandmarkOverlay = defaults.object(forKey: Keys.showLandmarkOverlay) as? Bool ?? true
        self.mirrorCamera = defaults.object(forKey: Keys.mirrorCamera) as? Bool ?? true
        self.calibrationPadding = defaults.object(forKey: Keys.calibrationPadding) as? Double ?? 0.18
        self.smoothingFactor = defaults.object(forKey: Keys.smoothingFactor) as? Double ?? 0.45
        self.pinchThreshold = defaults.object(forKey: Keys.pinchThreshold) as? Double ?? 0.060

        self.voiceControlEnabled = defaults.object(forKey: Keys.voiceControlEnabled) as? Bool ?? true
        self.voiceAudioFeedback = defaults.object(forKey: Keys.voiceAudioFeedback) as? Bool ?? true
        self.requireWakeWord = defaults.object(forKey: Keys.requireWakeWord) as? Bool ?? true
        self.wakeWord = defaults.string(forKey: Keys.wakeWord) ?? "nexus"

        self.conflictWindowMs = defaults.object(forKey: Keys.conflictWindowMs) as? Int ?? 650
        self.dragAndDropEnabled = defaults.object(forKey: Keys.dragAndDropEnabled) as? Bool ?? true
        self.hasCompletedOnboarding = defaults.object(forKey: Keys.hasCompletedOnboarding) as? Bool ?? false
    }

    func resetToDefaults() {
        activeMode = .combined
        appearance = .system
        pointerSpeed = 1.0
        gestureSensitivity = 0.75
        scrollSpeed = 1.0
        minimumConfidence = 0.45
        gestureHoldDurationMs = 40
        actionCooldownMs = 350
        requireConfirmationForSensitive = true
        showActiveIndicators = true
        preferOnDeviceSpeech = true
        cursorControlEnabled = true
        showLandmarkOverlay = true
        mirrorCamera = true
        calibrationPadding = 0.18
        smoothingFactor = 0.45
        pinchThreshold = 0.060
        voiceControlEnabled = true
        voiceAudioFeedback = true
        requireWakeWord = true
        wakeWord = "nexus"
        conflictPolicy = .voicePriority
        conflictWindowMs = 650
        dragAndDropEnabled = true
        indexPinchBinding = .leftClick
        middlePinchBinding = .rightClick
        customVoiceMappings = []
        hasCompletedOnboarding = false
    }
}
