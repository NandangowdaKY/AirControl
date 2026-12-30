import Foundation

@MainActor
protocol SpeechServiceProtocol: AnyObject {
    var isListening: Bool { get }
    func start() async throws
    func pause()
    func stop()
}

/// Phase 1 foundation stub. Real Apple Speech recognition is implemented in Phase 3.
@MainActor
final class SpeechService: SpeechServiceProtocol {
    private(set) var isListening: Bool = false

    func start() async throws {
        isListening = true
    }

    func pause() {
        isListening = false
    }

    func stop() {
        isListening = false
    }
}
