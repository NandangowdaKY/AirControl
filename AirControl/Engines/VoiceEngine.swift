import Foundation
import Observation

enum VoiceParseResult: Equatable, Sendable {
    case matched(VoiceCommand)
    case waitingForQuery
    case unclear(rawPhrase: String)
    case noNewInput
}

struct VoiceCommandParser: Sendable {
    static let inAppSectionPhrases: [String: AppSection] = [
        "dashboard": .dashboard,
        "home": .dashboard,
        "gesture control": .gestureControl,
        "gestures": .gestureControl,
        "gesture": .gestureControl,
        "voice control": .voiceControl,
        "voice": .voiceControl,
        "command centre": .commandCentre,
        "command center": .commandCentre,
        "history": .history,
        "customisation": .customisation,
        "customization": .customisation,
        "settings": .settings,
        "setting": .settings,
        "preferences": .settings,
        "preference": .settings,
        "aircontrol settings": .settings,
        "aircontrol setting": .settings,
        "air control settings": .settings,
        "air control setting": .settings,
        "app settings": .settings,
        "app setting": .settings,
        "help": .help
    ]

    static let fixedCommandPhrases: [String] = [
        "go back to aircontrol",
        "go back to air control",
        "back to aircontrol",
        "back to air control",
        "return to aircontrol",
        "return to air control",
        "switch to aircontrol",
        "switch to air control",
        "show aircontrol",
        "show air control",
        "open aircontrol",
        "open air control",
        "go back to previous app",
        "back to previous app",
        "return to previous app",
        "go to previous app",
        "switch to previous app",
        "previous app",
        "last app",
        "switch back",
        "confirm action",
        "yes confirm",
        "confirm",
        "cancel action",
        "no cancel",
        "cancel",
        "pause control",
        "pause aircontrol",
        "pause air control",
        "stop control",
        "stop listening",
        "stop aircontrol",
        "stop air control",
        "mission control",
        "show all windows",
        "play pause",
        "play music",
        "pause music",
        "resume music",
        "new tab",
        "zoom in",
        "zoom out",
        "increase volume",
        "volume up",
        "decrease volume",
        "volume down",
        "mute volume",
        "mute",
        "unmute volume",
        "unmute",
        "scroll down",
        "scroll up",
        "navigate back",
        "go back",
        "navigate forward",
        "go forward",
        "double click",
        "right click",
        "left click",
        "click",
        "press enter",
        "hit enter",
        "press escape",
        "escape",
        "select all",
        "copy",
        "paste",
        "undo",
        "close window",
        "close tab",
        "minimize window",
        "minimise window",
        "switch app",
        "next app",
        "take a screenshot",
        "take screenshot",
        "screenshot",
        "switch window",
        "next window",
        "delete item"
    ].sorted { $0.count > $1.count }

    private static let waitForFinalShortPhrases: Set<String> = [
        "go back"
    ]

    private var consumedWordCount: Int = 0
    private var lastTranscriptLength: Int = 0

    mutating func reset() {
        consumedWordCount = 0
        lastTranscriptLength = 0
    }

    mutating func consume(
        update: SpeechTranscriptUpdate,
        requireWakeWord: Bool = false,
        wakeWord: String = "nexus",
        customPhrases: [String] = [],
        resolveInstalledApp: (String) -> String? = { InstalledAppCatalog.shared.resolveOpenableName(spokenName: $0) }
    ) -> VoiceParseResult {
        let cleaned = Self.normalize(update.transcript)
        if cleaned.count < lastTranscriptLength {
            consumedWordCount = 0
        }
        lastTranscriptLength = cleaned.count

        let words = cleaned.split(separator: " ").map(String.init)
        guard words.count > consumedWordCount else {
            return .noNewInput
        }

        let suffixWords = Array(words[consumedWordCount...])
        let rawSuffix = suffixWords.joined(separator: " ")

        let suffix: String
        if requireWakeWord {
            guard let afterWakeWord = Self.extractAfterWakeWord(in: rawSuffix, wakeWord: wakeWord) else {
                if update.isFinal {
                    consumedWordCount = words.count
                }
                return .noNewInput
            }
            if afterWakeWord.isEmpty {
                return .waitingForQuery
            }
            suffix = afterWakeWord
        } else {
            suffix = rawSuffix
        }

        // 0a. Check user-defined custom voice phrases first (highest user priority)
        let sortedCustom = customPhrases
            .map { Self.normalize($0) }
            .filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }
        for custom in sortedCustom {
            if suffix == custom || suffix.hasSuffix(" " + custom) {
                consumedWordCount = words.count
                return .matched(VoiceCommand(phrase: "custom phrase \(custom)", confidence: update.confidence, timestamp: update.timestamp))
            }
        }

        // 0b. Explicit macOS System Settings takes precedence over AirControl Settings
        if suffix == "open system settings" || suffix.hasSuffix(" open system settings")
            || suffix == "open system setting" || suffix.hasSuffix(" open system setting")
            || suffix == "open mac settings" || suffix.hasSuffix(" open mac settings") {
            consumedWordCount = words.count
            return .matched(VoiceCommand(phrase: "open app System Settings", confidence: update.confidence, timestamp: update.timestamp))
        }

        // 1. Check in-app AirControl navigation
        if let sectionPhrase = matchInAppSection(in: suffix) {
            consumedWordCount = words.count
            return .matched(VoiceCommand(phrase: sectionPhrase, confidence: update.confidence, timestamp: update.timestamp))
        }

        // 2. Check voice typing / dictation ("type <text>" or "dictate <text>") — waits for final
        if let dictateText = extractTarget(from: suffix, prefixes: ["dictate ", "type "]) {
            if update.isFinal {
                consumedWordCount = words.count
                // Preserve original punctuation/casing after "type "/"dictate " from update.transcript if possible
                let rawPreserved = Self.extractRawAfterKeyword(in: update.transcript, keywords: ["dictate ", "type "]) ?? dictateText
                return .matched(VoiceCommand(phrase: "type text \(rawPreserved)", confidence: update.confidence, timestamp: update.timestamp))
            }
            return .waitingForQuery
        }

        // 3. Check fixed allow-listed phrases (longest first)
        for phrase in Self.fixedCommandPhrases {
            if suffix == phrase || suffix.hasSuffix(" " + phrase) {
                if Self.waitForFinalShortPhrases.contains(phrase) && !update.isFinal {
                    return .waitingForQuery
                }
                consumedWordCount = words.count
                return .matched(VoiceCommand(phrase: phrase, confidence: update.confidence, timestamp: update.timestamp))
            }
        }

        // 4. Check "close <any app>" / "quit <any app>" / "exit <any app>"
        if let closeTarget = extractTarget(from: suffix, prefixes: ["close ", "quit ", "exit "]) {
            if let resolvedAppName = resolveInstalledApp(closeTarget) {
                consumedWordCount = words.count
                return .matched(VoiceCommand(phrase: "close app \(resolvedAppName)", confidence: update.confidence, timestamp: update.timestamp))
            }
            if update.isFinal {
                consumedWordCount = words.count
                return .matched(VoiceCommand(phrase: "close app \(closeTarget)", confidence: update.confidence, timestamp: update.timestamp))
            }
            return .waitingForQuery
        }

        // 5. Check "open <any installed Mac app or web app>" / "launch <app>"
        if let openTarget = extractTarget(from: suffix, prefixes: ["open ", "launch "]) {
            if let resolvedAppName = resolveInstalledApp(openTarget) {
                consumedWordCount = words.count
                return .matched(VoiceCommand(phrase: "open app \(resolvedAppName)", confidence: update.confidence, timestamp: update.timestamp))
            }
            if update.isFinal {
                consumedWordCount = words.count
                return .unclear(rawPhrase: suffix)
            }
            return .waitingForQuery
        }

        // 6. Check "search <query>" or "search for <query>"
        if let searchPrefixRange = suffix.range(of: "search for ") ?? suffix.range(of: "search ") {
            let query = String(suffix[searchPrefixRange.upperBound...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if query.isEmpty {
                return .waitingForQuery
            }
            if update.isFinal {
                consumedWordCount = words.count
                return .matched(VoiceCommand(phrase: "search \(query)", confidence: update.confidence, timestamp: update.timestamp))
            }
            return .waitingForQuery
        }

        if update.isFinal {
            consumedWordCount = words.count
            return .unclear(rawPhrase: suffix)
        }

        return .noNewInput
    }

    static func extractAfterWakeWord(in text: String, wakeWord: String) -> String? {
        let normalizedWake = normalize(wakeWord)
        guard !normalizedWake.isEmpty else { return text }

        var variants: [String] = [normalizedWake]
        if normalizedWake == "nexus" {
            variants.append(contentsOf: ["nexis", "nexas", "nex us", "nexxus"])
        }

        var bestEndIndex: String.Index?
        for variant in variants {
            let paddedText = " " + text + " "
            let paddedVariant = " " + variant + " "
            if let range = paddedText.range(of: paddedVariant, options: .backwards) {
                let distanceFromStart = paddedText.distance(from: paddedText.startIndex, to: range.upperBound) - 1
                let clampedDistance = min(max(distanceFromStart, 0), text.count)
                let idx = text.index(text.startIndex, offsetBy: clampedDistance)
                if bestEndIndex == nil || idx > bestEndIndex! {
                    bestEndIndex = idx
                }
            }
        }

        guard let endIdx = bestEndIndex else { return nil }
        return String(text[endIdx...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractRawAfterKeyword(in rawTranscript: String, keywords: [String]) -> String? {
        let lower = rawTranscript.lowercased()
        for keyword in keywords {
            if let range = lower.range(of: keyword, options: .backwards) {
                let startOffset = lower.distance(from: lower.startIndex, to: range.upperBound)
                if startOffset < rawTranscript.count {
                    let idx = rawTranscript.index(rawTranscript.startIndex, offsetBy: startOffset)
                    let text = String(rawTranscript[idx...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty {
                        return text
                    }
                }
            }
        }
        return nil
    }

    private func matchInAppSection(in suffix: String) -> String? {
        let verbs = ["open ", "go to ", "show ", "switch to "]
        let sortedKeys = Self.inAppSectionPhrases.keys.sorted { $0.count > $1.count }

        for verb in verbs {
            for key in sortedKeys {
                let target = verb + key
                if suffix == target || suffix.hasSuffix(" " + target) {
                    return "aircontrol section \(key)"
                }
            }
        }
        return nil
    }

    private func extractTarget(from suffix: String, prefixes: [String]) -> String? {
        for prefix in prefixes {
            if let range = suffix.range(of: prefix, options: .backwards) {
                let candidate = String(suffix[range.upperBound...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty {
                    return candidate
                }
            }
        }
        return nil
    }

    static func normalize(_ text: String) -> String {
        let lower = text.lowercased()
        let allowed = lower.map { ch -> Character in
            (ch.isLetter || ch.isNumber || ch == " ") ? ch : " "
        }
        return String(allowed)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}

@MainActor
protocol VoiceEngineProtocol: AnyObject {
    var isActive: Bool { get }
    var latestSnapshot: VoiceStatusSnapshot { get }
    func activate(usingOnDevice: Bool, requireWakeWord: Bool, wakeWord: String)
    func deactivate()
    func updateAudioLevel(_ level: Float)
    func reportError(_ message: String)
    func processTranscript(_ update: SpeechTranscriptUpdate, requireWakeWord: Bool, wakeWord: String, customPhrases: [String]) -> VoiceParseResult
    func markFeedback(status: VoiceRecognitionStatus, message: String)
}

@MainActor
@Observable
final class VoiceEngine: VoiceEngineProtocol {
    private var parser = VoiceCommandParser()
    private(set) var isActive: Bool = false
    private(set) var latestSnapshot: VoiceStatusSnapshot = .empty

    func activate(usingOnDevice: Bool, requireWakeWord: Bool = true, wakeWord: String = "nexus") {
        isActive = true
        parser.reset()
        InstalledAppCatalog.shared.refreshIfNeeded()
        let displayWake = wakeWord.capitalized
        let feedback = requireWakeWord
            ? "Listening… say \"\(displayWake), <command>\" (e.g. \"\(displayWake), type hello\")"
            : "Listening across all apps & AirControl…"
        latestSnapshot = VoiceStatusSnapshot(
            isListening: true,
            liveTranscript: "",
            audioLevel: 0,
            status: .listening,
            lastFeedback: feedback,
            usingOnDeviceRecognition: usingOnDevice,
            timestamp: Date()
        )
    }

    func deactivate() {
        isActive = false
        parser.reset()
        latestSnapshot = .empty
    }

    func updateAudioLevel(_ level: Float) {
        guard isActive else { return }
        latestSnapshot = VoiceStatusSnapshot(
            isListening: true,
            liveTranscript: latestSnapshot.liveTranscript,
            audioLevel: level,
            status: latestSnapshot.status,
            lastFeedback: latestSnapshot.lastFeedback,
            usingOnDeviceRecognition: latestSnapshot.usingOnDeviceRecognition,
            timestamp: latestSnapshot.timestamp
        )
    }

    func reportError(_ message: String) {
        latestSnapshot = VoiceStatusSnapshot(
            isListening: isActive,
            liveTranscript: latestSnapshot.liveTranscript,
            audioLevel: 0,
            status: .error,
            lastFeedback: message,
            usingOnDeviceRecognition: latestSnapshot.usingOnDeviceRecognition,
            timestamp: Date()
        )
    }

    func processTranscript(
        _ update: SpeechTranscriptUpdate,
        requireWakeWord: Bool = true,
        wakeWord: String = "nexus",
        customPhrases: [String] = []
    ) -> VoiceParseResult {
        guard isActive else { return .noNewInput }

        let result = parser.consume(
            update: update,
            requireWakeWord: requireWakeWord,
            wakeWord: wakeWord,
            customPhrases: customPhrases
        )

        let displayWake = wakeWord.capitalized
        let nextStatus: VoiceRecognitionStatus
        let nextFeedback: String
        switch result {
        case .matched(let cmd):
            nextStatus = .commandRecognised
            nextFeedback = "Recognised: \"\(cmd.phrase)\""
        case .waitingForQuery:
            nextStatus = .listening
            nextFeedback = requireWakeWord
                ? "Heard \"\(displayWake)\" — listening for command…"
                : "Listening for complete command…"
        case .unclear(let raw):
            nextStatus = .unclearIgnored
            nextFeedback = "Ignored safely: \"\(raw)\""
        case .noNewInput:
            nextStatus = .listening
            nextFeedback = requireWakeWord
                ? "Say \"\(displayWake), <command>\" to trigger an action"
                : latestSnapshot.lastFeedback
        }

        latestSnapshot = VoiceStatusSnapshot(
            isListening: true,
            liveTranscript: update.transcript,
            audioLevel: latestSnapshot.audioLevel,
            status: nextStatus,
            lastFeedback: nextFeedback,
            usingOnDeviceRecognition: latestSnapshot.usingOnDeviceRecognition,
            timestamp: update.timestamp
        )

        return result
    }

    func markFeedback(status: VoiceRecognitionStatus, message: String) {
        guard isActive else { return }
        latestSnapshot = VoiceStatusSnapshot(
            isListening: true,
            liveTranscript: latestSnapshot.liveTranscript,
            audioLevel: latestSnapshot.audioLevel,
            status: status,
            lastFeedback: message,
            usingOnDeviceRecognition: latestSnapshot.usingOnDeviceRecognition,
            timestamp: Date()
        )
    }
}
