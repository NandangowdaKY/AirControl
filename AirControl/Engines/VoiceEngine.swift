import Foundation

@MainActor
protocol VoiceEngineProtocol: AnyObject {
    var isActive: Bool { get }
    func activate()
    func deactivate()
}

/// Phase 1 foundation stub. Allow-listed voice command parsing is implemented in Phase 3.
@MainActor
final class VoiceEngine: VoiceEngineProtocol {
    private(set) var isActive: Bool = false

    func activate() {
        isActive = true
    }

    func deactivate() {
        isActive = false
    }
}
