import SwiftUI
import AVFoundation

struct CameraPreviewRepresentable: NSViewRepresentable {
    let session: AVCaptureSession
    let mirrored: Bool

    func makeNSView(context: Context) -> PreviewHostNSView {
        let view = PreviewHostNSView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.setMirrored(mirrored)
        return view
    }

    func updateNSView(_ nsView: PreviewHostNSView, context: Context) {
        if nsView.previewLayer.session !== session {
            nsView.previewLayer.session = session
        }
        nsView.setMirrored(mirrored)
    }
}

final class PreviewHostNSView: NSView {
    let previewLayer = AVCaptureVideoPreviewLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor
        previewLayer.frame = bounds
        previewLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer?.addSublayer(previewLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        previewLayer.frame = bounds
    }

    func setMirrored(_ mirrored: Bool) {
        if let connection = previewLayer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = mirrored
        }
    }
}

struct HandLandmarkOverlayView: View {
    let snapshot: HandPoseSnapshot
    let calibrationRegion: CalibrationRegion
    let showLandmarks: Bool

    var body: some View {
        Canvas { context, size in
            // 1. Draw calibrated active tracking zone
            let boxRect = CGRect(
                x: calibrationRegion.minX * size.width,
                y: calibrationRegion.minY * size.height,
                width: (calibrationRegion.maxX - calibrationRegion.minX) * size.width,
                height: (calibrationRegion.maxY - calibrationRegion.minY) * size.height
            )
            let boxPath = Path(roundedRect: boxRect, cornerRadius: 12)
            context.stroke(
                boxPath,
                with: .color(.cyan.opacity(0.65)),
                style: StrokeStyle(lineWidth: 2, dash: [8, 6])
            )

            guard showLandmarks, snapshot.isHandDetected else { return }

            // 2. Draw all detected hand landmarks
            for landmark in snapshot.landmarks {
                let pt = CGPoint(
                    x: landmark.point.x * size.width,
                    y: landmark.point.y * size.height
                )
                let dotRect = CGRect(x: pt.x - 3.5, y: pt.y - 3.5, width: 7, height: 7)
                context.fill(Path(ellipseIn: dotRect), with: .color(.green.opacity(0.85)))
            }

            // 3. Highlight index finger tip (pointer anchor)
            if let indexTip = snapshot.indexTip {
                let pt = CGPoint(x: indexTip.x * size.width, y: indexTip.y * size.height)
                let ringColor: Color = {
                    switch snapshot.poseState {
                    case .pinchClick, .pinchHolding: return .yellow
                    case .rightClick, .rightClickHolding: return .purple
                    case .scrolling: return .orange
                    case .dragging: return .cyan
                    default: return .cyan
                    }
                }()
                let outer = CGRect(x: pt.x - 12, y: pt.y - 12, width: 24, height: 24)
                context.stroke(Path(ellipseIn: outer), with: .color(ringColor), lineWidth: 3)
            }

            // 4. Draw pinch indicator line between thumb & index when both visible
            if let thumb = snapshot.thumbTip, let index = snapshot.indexTip {
                var line = Path()
                line.move(to: CGPoint(x: thumb.x * size.width, y: thumb.y * size.height))
                line.addLine(to: CGPoint(x: index.x * size.width, y: index.y * size.height))
                context.stroke(line, with: .color(.yellow.opacity(0.7)), lineWidth: 2)
            }
        }
        .allowsHitTesting(false)
    }
}
