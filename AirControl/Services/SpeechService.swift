import Foundation
import AVFoundation
import Speech
import Observation

enum SpeechServiceError: LocalizedError {
    case recognizerUnavailable
    case audioEngineFailed(String)

    var errorDescription: String? {
        switch self {
        case .recognizerUnavailable:
            return "Apple Speech Recognizer is not available for the current locale."
        case .audioEngineFailed(let detail):
            return "Microphone audio capture failed: \(detail)"
        }
    }
}

@MainActor
protocol SpeechServiceProtocol: AnyObject {
    var isListening: Bool { get }
    var usingOnDeviceRecognition: Bool { get }
    func setHandlers(
        onTranscript: (@MainActor (SpeechTranscriptUpdate) -> Void)?,
        onAudioLevel: (@MainActor (Float) -> Void)?,
        onError: (@MainActor (String) -> Void)?
    )
    func start(preferOnDevice: Bool) async throws
    func restartRecognitionSegment()
    func pause()
    func stop()
}

private final class SpeechCaptureController: @unchecked Sendable {
    private let lock = NSLock()
    private let controlQueue = DispatchQueue(label: "com.nandan.aircontrol.speech.control")
    private let audioEngine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private var isRunningFlag = false
    private var isRestartingFlag = false
    private var preferOnDeviceFlag = true
    private var lastLevelEmitTime: CFTimeInterval = 0
    private var renewalTimer: DispatchSourceTimer?
    private var generationID: UInt64 = 0

    var onTranscript: (@Sendable (SpeechTranscriptUpdate) -> Void)?
    var onAudioLevel: (@Sendable (Float) -> Void)?
    var onError: (@Sendable (String) -> Void)?

    private(set) var usingOnDevice = false

    func start(preferOnDevice: Bool) throws {
        stopInternal()

        guard let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
                ?? SFSpeechRecognizer(),
              speechRecognizer.isAvailable else {
            throw SpeechServiceError.recognizerUnavailable
        }

        lock.lock()
        recognizer = speechRecognizer
        preferOnDeviceFlag = preferOnDevice
        isRunningFlag = true
        isRestartingFlag = false
        lock.unlock()

        try startAudioTap()
        try startRecognitionTask()
        scheduleAutoRenewal()
    }

    func restartRecognitionSegment() {
        lock.lock()
        guard isRunningFlag, !isRestartingFlag else {
            lock.unlock()
            return
        }
        isRestartingFlag = true
        lock.unlock()

        cancelRecognitionTaskOnly()

        controlQueue.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let active = self.isRunningFlag
            self.isRestartingFlag = false
            self.lock.unlock()
            guard active else { return }

            do {
                try self.startRecognitionTask()
                self.scheduleAutoRenewal()
            } catch {
                self.onError?(error.localizedDescription)
            }
        }
    }

    func stop() {
        stopInternal()
    }

    private func startAudioTap() throws {
        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        guard recordingFormat.sampleRate > 0, recordingFormat.channelCount > 0 else {
            throw SpeechServiceError.audioEngineFailed("No active microphone input format detected.")
        }

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            guard let self else { return }

            self.lock.lock()
            let request = self.recognitionRequest
            let now = CFAbsoluteTimeGetCurrent()
            let shouldEmitLevel = (now - self.lastLevelEmitTime) >= 0.065
            if shouldEmitLevel {
                self.lastLevelEmitTime = now
            }
            let levelCallback = self.onAudioLevel
            self.lock.unlock()

            request?.append(buffer)

            if shouldEmitLevel, let levelCallback {
                let rms = Self.computeNormalizedRMS(buffer: buffer)
                levelCallback(rms)
            }
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            throw SpeechServiceError.audioEngineFailed(error.localizedDescription)
        }
    }

    private func startRecognitionTask() throws {
        lock.lock()
        guard let recognizer else {
            lock.unlock()
            throw SpeechServiceError.recognizerUnavailable
        }
        let preferOnDevice = preferOnDeviceFlag
        generationID &+= 1
        let activeGeneration = generationID
        lock.unlock()

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .confirmation
        request.contextualStrings = [
            "Nexus",
            "AirControl",
            "Air Control",
            "WhatsApp",
            "YouTube",
            "Safari",
            "Chrome",
            "Xcode",
            "Settings",
            "System Settings",
            "Dashboard",
            "Gesture Control",
            "Voice Control",
            "Previous App"
        ]

        let canUseOnDevice = preferOnDevice && recognizer.supportsOnDeviceRecognition
        request.requiresOnDeviceRecognition = canUseOnDevice

        lock.lock()
        recognitionRequest = request
        usingOnDevice = canUseOnDevice
        lock.unlock()

        let task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }

            self.lock.lock()
            let isCurrent = self.isRunningFlag && (self.generationID == activeGeneration)
            let transcriptHandler = self.onTranscript
            let errorHandler = self.onError
            self.lock.unlock()

            guard isCurrent else { return }

            if let result {
                let text = result.bestTranscription.formattedString
                let confidences = result.bestTranscription.segments.map(\.confidence).filter { $0 > 0 }
                let avgConf = confidences.isEmpty ? 0.85 : Double(confidences.reduce(0, +)) / Double(confidences.count)

                transcriptHandler?(
                    SpeechTranscriptUpdate(
                        transcript: text,
                        isFinal: result.isFinal,
                        confidence: avgConf,
                        timestamp: Date()
                    )
                )

                if result.isFinal {
                    self.restartRecognitionSegment()
                }
                return
            }

            if let error {
                let nsError = error as NSError
                if [203, 209, 216, 1110].contains(nsError.code) {
                    self.restartRecognitionSegment()
                } else {
                    errorHandler?(error.localizedDescription)
                }
            }
        }

        lock.lock()
        recognitionTask = task
        lock.unlock()
    }

    private func scheduleAutoRenewal() {
        renewalTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: controlQueue)
        timer.schedule(deadline: .now() + 48.0)
        timer.setEventHandler { [weak self] in
            self?.restartRecognitionSegment()
        }
        timer.resume()
        renewalTimer = timer
    }

    private func cancelRecognitionTaskOnly() {
        lock.lock()
        generationID &+= 1
        let req = recognitionRequest
        let task = recognitionTask
        recognitionRequest = nil
        recognitionTask = nil
        lock.unlock()

        req?.endAudio()
        task?.cancel()
    }

    private func stopInternal() {
        lock.lock()
        isRunningFlag = false
        isRestartingFlag = false
        generationID &+= 1
        let req = recognitionRequest
        let task = recognitionTask
        recognitionRequest = nil
        recognitionTask = nil
        let timer = renewalTimer
        renewalTimer = nil
        lock.unlock()

        timer?.cancel()
        req?.endAudio()
        task?.cancel()

        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
    }

    private static func computeNormalizedRMS(buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0] else { return 0 }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return 0 }

        var sum: Float = 0
        for i in 0..<frameCount {
            let sample = channelData[i]
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(frameCount))
        return min(max(rms * 9.0, 0.0), 1.0)
    }
}

@MainActor
@Observable
final class SpeechService: SpeechServiceProtocol {
    private let controller = SpeechCaptureController()

    private(set) var isListening: Bool = false
    private(set) var usingOnDeviceRecognition: Bool = false

    private var onTranscript: (@MainActor (SpeechTranscriptUpdate) -> Void)?
    private var onAudioLevel: (@MainActor (Float) -> Void)?
    private var onError: (@MainActor (String) -> Void)?

    init() {
        controller.onTranscript = { [weak self] update in
            Task { @MainActor [weak self] in
                guard let self, self.isListening else { return }
                self.onTranscript?(update)
            }
        }
        controller.onAudioLevel = { [weak self] level in
            Task { @MainActor [weak self] in
                guard let self, self.isListening else { return }
                self.onAudioLevel?(level)
            }
        }
        controller.onError = { [weak self] message in
            Task { @MainActor [weak self] in
                guard let self, self.isListening else { return }
                self.onError?(message)
            }
        }
    }

    func setHandlers(
        onTranscript: (@MainActor (SpeechTranscriptUpdate) -> Void)?,
        onAudioLevel: (@MainActor (Float) -> Void)?,
        onError: (@MainActor (String) -> Void)?
    ) {
        self.onTranscript = onTranscript
        self.onAudioLevel = onAudioLevel
        self.onError = onError
    }

    func start(preferOnDevice: Bool) async throws {
        try controller.start(preferOnDevice: preferOnDevice)
        usingOnDeviceRecognition = controller.usingOnDevice
        isListening = true
    }

    func restartRecognitionSegment() {
        controller.restartRecognitionSegment()
    }

    func pause() {
        controller.stop()
        isListening = false
    }

    func stop() {
        controller.stop()
        isListening = false
    }
}
