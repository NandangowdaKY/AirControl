import Foundation

enum VoiceRecognitionStatus: String, Equatable, Sendable {
    case standby = "Standby"
    case listening = "Listening…"
    case commandRecognised = "Command Recognised"
    case unclearIgnored = "Unclear Phrase (Ignored Safely)"
    case error = "Speech Error"
}

struct SpeechTranscriptUpdate: Equatable, Sendable {
    let transcript: String
    let isFinal: Bool
    let confidence: Double
    let timestamp: Date
}

struct VoiceStatusSnapshot: Equatable, Sendable {
    let isListening: Bool
    let liveTranscript: String
    let audioLevel: Float
    let status: VoiceRecognitionStatus
    let lastFeedback: String
    let usingOnDeviceRecognition: Bool
    let timestamp: Date

    static let empty = VoiceStatusSnapshot(
        isListening: false,
        liveTranscript: "",
        audioLevel: 0,
        status: .standby,
        lastFeedback: "Voice recognition is stopped.",
        usingOnDeviceRecognition: true,
        timestamp: .distantPast
    )
}
