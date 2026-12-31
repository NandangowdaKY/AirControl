import Foundation
import AVFoundation
import CoreVideo
import Observation

enum CameraServiceError: LocalizedError {
    case noCameraAvailable
    case cannotAddInput
    case cannotAddOutput

    var errorDescription: String? {
        switch self {
        case .noCameraAvailable:
            return "No built-in or external webcam was found on this Mac."
        case .cannotAddInput:
            return "Could not attach the webcam input to the capture session."
        case .cannotAddOutput:
            return "Could not attach video frame output to the capture session."
        }
    }
}

/// Thread-safe box to pass CVPixelBuffer into the Vision worker queue without MainActor hopping.
final class SendablePixelBuffer: @unchecked Sendable {
    let buffer: CVPixelBuffer
    init(_ buffer: CVPixelBuffer) {
        self.buffer = buffer
    }
}

@MainActor
protocol CameraServiceProtocol: AnyObject {
    var isRunning: Bool { get }
    var previewSession: AVCaptureSession? { get }
    func setFrameHandler(_ handler: (@Sendable (SendablePixelBuffer, Date) -> Void)?)
    func start() async throws
    func pause()
    func stop()
}

private final class CaptureController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.nandan.aircontrol.camera.session", qos: .userInitiated)
    private let outputQueue = DispatchQueue(label: "com.nandan.aircontrol.camera.frames", qos: .userInteractive)
    private let lock = NSLock()

    private var isConfigured = false
    private var frameHandler: (@Sendable (SendablePixelBuffer, Date) -> Void)?
    private var lastDispatchedFrameTime: CFTimeInterval = 0
    /// Cap Vision processing to ~24 FPS to keep Intel Core i9 CPU/thermals quiet.
    private let minFrameInterval: CFTimeInterval = 1.0 / 24.0

    func setFrameHandler(_ handler: (@Sendable (SendablePixelBuffer, Date) -> Void)?) {
        lock.lock()
        frameHandler = handler
        lock.unlock()
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sessionQueue.async { [weak self] in
                guard let self else {
                    continuation.resume()
                    return
                }
                do {
                    if !self.isConfigured {
                        try self.configureSession()
                        self.isConfigured = true
                    }
                    if !self.session.isRunning {
                        self.session.startRunning()
                    }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    private func configureSession() throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if session.canSetSessionPreset(.vga640x480) {
            session.sessionPreset = .vga640x480
        } else if session.canSetSessionPreset(.medium) {
            session.sessionPreset = .medium
        }

        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external],
            mediaType: .video,
            position: .unspecified
        )
        guard let device = discovery.devices.first ?? AVCaptureDevice.default(for: .video) else {
            throw CameraServiceError.noCameraAvailable
        }

        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else {
            throw CameraServiceError.cannotAddInput
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        output.setSampleBufferDelegate(self, queue: outputQueue)

        guard session.canAddOutput(output) else {
            throw CameraServiceError.cannotAddOutput
        }
        session.addOutput(output)
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        let elapsed = now - lastDispatchedFrameTime
        let handler = frameHandler
        if elapsed >= minFrameInterval {
            lastDispatchedFrameTime = now
        }
        lock.unlock()

        guard elapsed >= minFrameInterval,
              let handler,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        handler(SendablePixelBuffer(pixelBuffer), Date())
    }
}

@MainActor
@Observable
final class CameraService: CameraServiceProtocol {
    private let controller = CaptureController()
    private(set) var isRunning: Bool = false

    var previewSession: AVCaptureSession? {
        controller.session
    }

    func setFrameHandler(_ handler: (@Sendable (SendablePixelBuffer, Date) -> Void)?) {
        controller.setFrameHandler(handler)
    }

    func start() async throws {
        try await controller.start()
        isRunning = true
    }

    func pause() {
        controller.stop()
        isRunning = false
    }

    func stop() {
        controller.stop()
        isRunning = false
    }
}
