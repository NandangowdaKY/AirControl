import Foundation

@MainActor
protocol CameraServiceProtocol: AnyObject {
    var isRunning: Bool { get }
    func start() async throws
    func pause()
    func stop()
}

/// Phase 1 foundation stub. Real AVFoundation webcam capture is implemented in Phase 2.
@MainActor
final class CameraService: CameraServiceProtocol {
    private(set) var isRunning: Bool = false

    func start() async throws {
        isRunning = true
    }

    func pause() {
        isRunning = false
    }

    func stop() {
        isRunning = false
    }
}
