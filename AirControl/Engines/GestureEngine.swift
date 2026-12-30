import Foundation

@MainActor
protocol GestureEngineProtocol: AnyObject {
    var isActive: Bool { get }
    func activate()
    func deactivate()
}

/// Phase 1 foundation stub. Vision hand-pose detection and gesture classification are implemented in Phase 2.
@MainActor
final class GestureEngine: GestureEngineProtocol {
    private(set) var isActive: Bool = false

    func activate() {
        isActive = true
    }

    func deactivate() {
        isActive = false
    }
}
