import Foundation
import AVFoundation
import Speech
import ApplicationServices
import AppKit
import Observation

@MainActor
protocol PermissionProviding: AnyObject {
    var cameraStatus: PermissionStatus { get }
    var microphoneStatus: PermissionStatus { get }
    var speechStatus: PermissionStatus { get }
    var accessibilityStatus: PermissionStatus { get }

    func refreshStatuses()
    func status(for kind: PermissionKind) -> PermissionStatus
    func missingPermissions(for mode: InputMode) -> [PermissionKind]
    func requestCameraAccess() async
    func requestMicrophoneAccess() async
    func requestSpeechAccess() async
    func promptAccessibilityAccess()
    func openSystemSettings(for kind: PermissionKind)
}

@MainActor
@Observable
final class PermissionManager: PermissionProviding {
    private(set) var cameraStatus: PermissionStatus = .notDetermined
    private(set) var microphoneStatus: PermissionStatus = .notDetermined
    private(set) var speechStatus: PermissionStatus = .notDetermined
    private(set) var accessibilityStatus: PermissionStatus = .denied

    init() {
        refreshStatuses()
    }

    func refreshStatuses() {
        cameraStatus = mapAVStatus(AVCaptureDevice.authorizationStatus(for: .video))
        microphoneStatus = mapAVStatus(AVCaptureDevice.authorizationStatus(for: .audio))
        speechStatus = mapSpeechStatus(SFSpeechRecognizer.authorizationStatus())
        accessibilityStatus = AXIsProcessTrusted() ? .granted : .denied
    }

    func status(for kind: PermissionKind) -> PermissionStatus {
        switch kind {
        case .camera: return cameraStatus
        case .microphone: return microphoneStatus
        case .speechRecognition: return speechStatus
        case .accessibility: return accessibilityStatus
        }
    }

    func missingPermissions(for mode: InputMode) -> [PermissionKind] {
        var missing: [PermissionKind] = []
        if mode.requiresCamera && !cameraStatus.isGranted {
            missing.append(.camera)
        }
        if mode.requiresVoice {
            if !microphoneStatus.isGranted {
                missing.append(.microphone)
            }
            if !speechStatus.isGranted {
                missing.append(.speechRecognition)
            }
        }
        return missing
    }

    func requestCameraAccess() async {
        _ = await AVCaptureDevice.requestAccess(for: .video)
        refreshStatuses()
    }

    func requestMicrophoneAccess() async {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        refreshStatuses()
    }

    func requestSpeechAccess() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            SFSpeechRecognizer.requestAuthorization { _ in
                continuation.resume()
            }
        }
        refreshStatuses()
    }

    func promptAccessibilityAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refreshStatuses()
    }

    func openSystemSettings(for kind: PermissionKind) {
        let urlString: String
        switch kind {
        case .camera:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
        case .microphone:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        case .speechRecognition:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition"
        case .accessibility:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        }
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }

    private func mapAVStatus(_ status: AVAuthorizationStatus) -> PermissionStatus {
        switch status {
        case .notDetermined: return .notDetermined
        case .authorized: return .granted
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .denied
        }
    }

    private func mapSpeechStatus(_ status: SFSpeechRecognizerAuthorizationStatus) -> PermissionStatus {
        switch status {
        case .notDetermined: return .notDetermined
        case .authorized: return .granted
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .denied
        }
    }
}
