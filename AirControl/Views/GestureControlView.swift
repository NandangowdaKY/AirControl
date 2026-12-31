import SwiftUI

struct GestureControlView: View {
    @Bindable var coordinator: AirControlCoordinator

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerBar
                cameraPreviewCard
                HStack(alignment: .top, spacing: 16) {
                    calibrationAndSensitivityCard
                    gestureGuideCard
                }
            }
            .padding(24)
        }
        .navigationTitle("Gesture Control")
        .onChange(of: coordinator.settings.calibrationPadding) { _, _ in coordinator.syncGestureSettings() }
        .onChange(of: coordinator.settings.smoothingFactor) { _, _ in coordinator.syncGestureSettings() }
        .onChange(of: coordinator.settings.pointerSpeed) { _, _ in coordinator.syncGestureSettings() }
        .onChange(of: coordinator.settings.pinchThreshold) { _, _ in coordinator.syncGestureSettings() }
        .onChange(of: coordinator.settings.gestureHoldDurationMs) { _, _ in coordinator.syncGestureSettings() }
        .onChange(of: coordinator.settings.scrollSpeed) { _, _ in coordinator.syncGestureSettings() }
        .onChange(of: coordinator.settings.mirrorCamera) { _, _ in coordinator.syncGestureSettings() }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Gesture Control")
                    .font(.largeTitle.bold())
                Text("Live webcam hand tracking, cursor calibration, and deliberate gestures")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            HStack(spacing: 10) {
                if coordinator.state == .active {
                    Button {
                        coordinator.pause()
                    } label: {
                        Label("Pause", systemImage: "pause.fill")
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        Task { await coordinator.start() }
                    } label: {
                        Label("Start Camera", systemImage: "video.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button(role: .destructive) {
                    coordinator.emergencyStop()
                } label: {
                    Label("Emergency Stop", systemImage: "exclamationmark.octagon.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
    }

    private var cameraPreviewCard: some View {
        GroupBox {
            VStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.black)

                    if coordinator.isCameraActive, let session = coordinator.previewSession {
                        CameraPreviewRepresentable(
                            session: session,
                            mirrored: coordinator.settings.mirrorCamera
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                        HandLandmarkOverlayView(
                            snapshot: coordinator.latestHandPose,
                            calibrationRegion: coordinator.settings.calibrationRegion,
                            showLandmarks: coordinator.settings.showLandmarkOverlay
                        )
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "video.slash.fill")
                                .font(.system(size: 36))
                                .foregroundStyle(.secondary)
                            Text("Camera is in standby")
                                .font(.headline)
                            Text("Click Start Camera to activate the built-in webcam and Vision hand tracking.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    // Live pose HUD badge
                    VStack {
                        HStack {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(coordinator.latestHandPose.isHandDetected ? Color.green : Color.secondary)
                                    .frame(width: 8, height: 8)
                                Text(coordinator.latestHandPose.poseState.rawValue)
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())

                            Spacer()

                            if coordinator.isCameraActive {
                                if let t = coordinator.latestHandPose.thumbTip,
                                   let i = coordinator.latestHandPose.indexTip {
                                    let d = hypot(t.x - i.x, t.y - i.y)
                                    Text(String(format: "Pinch: %.3f / %.3f", d, coordinator.settings.pinchThreshold))
                                        .font(.caption.monospacedDigit().weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(
                                            (d < coordinator.settings.pinchThreshold ? Color.yellow.opacity(0.45) : Color.black.opacity(0.25)),
                                            in: Capsule()
                                        )
                                }
                                Text(String(format: "%.0f FPS", coordinator.trackingFPS))
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(.ultraThinMaterial, in: Capsule())
                            }
                        }
                        Spacer()
                    }
                    .padding(12)
                }
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .frame(maxHeight: 380)

                HStack(spacing: 20) {
                    Toggle("Move & Click Mac Cursor", isOn: Binding(
                        get: { coordinator.settings.cursorControlEnabled },
                        set: { coordinator.settings.cursorControlEnabled = $0 }
                    ))
                    .toggleStyle(.switch)

                    Toggle("Show Landmarks", isOn: Binding(
                        get: { coordinator.settings.showLandmarkOverlay },
                        set: { coordinator.settings.showLandmarkOverlay = $0 }
                    ))
                    .toggleStyle(.switch)

                    Toggle("Mirror Preview", isOn: Binding(
                        get: { coordinator.settings.mirrorCamera },
                        set: { coordinator.settings.mirrorCamera = $0 }
                    ))
                    .toggleStyle(.switch)

                    Spacer()

                    Text("Last Action: \(coordinator.lastActionLabel)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
        } label: {
            Label("Live Camera & Tracking Preview", systemImage: "camera.viewfinder")
                .font(.headline)
        }
    }

    private var calibrationAndSensitivityCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                sliderRow(
                    title: "Calibration Active Zone Inset",
                    valueText: "\(Int(coordinator.settings.calibrationPadding * 100))%",
                    value: Binding(
                        get: { coordinator.settings.calibrationPadding },
                        set: { coordinator.settings.calibrationPadding = $0 }
                    ),
                    range: 0.05...0.35,
                    step: 0.01
                )

                sliderRow(
                    title: "Cursor Smoothing (Lower = Smoother)",
                    valueText: String(format: "%.2f", coordinator.settings.smoothingFactor),
                    value: Binding(
                        get: { coordinator.settings.smoothingFactor },
                        set: { coordinator.settings.smoothingFactor = $0 }
                    ),
                    range: 0.15...0.85,
                    step: 0.05
                )

                sliderRow(
                    title: "Pointer Speed",
                    valueText: String(format: "%.2fx", coordinator.settings.pointerSpeed),
                    value: Binding(
                        get: { coordinator.settings.pointerSpeed },
                        set: { coordinator.settings.pointerSpeed = $0 }
                    ),
                    range: 0.5...2.0,
                    step: 0.05
                )

                sliderRow(
                    title: "Pinch Distance Threshold",
                    valueText: String(format: "%.3f", coordinator.settings.pinchThreshold),
                    value: Binding(
                        get: { coordinator.settings.pinchThreshold },
                        set: { coordinator.settings.pinchThreshold = $0 }
                    ),
                    range: 0.03...0.10,
                    step: 0.004
                )

                Stepper(
                    "Pinch Hold Time: \(coordinator.settings.gestureHoldDurationMs) ms",
                    value: Binding(
                        get: { coordinator.settings.gestureHoldDurationMs },
                        set: { coordinator.settings.gestureHoldDurationMs = $0 }
                    ),
                    in: 60...450,
                    step: 20
                )

                Text("Keep your index finger inside the cyan dashed box to reach every corner of your display comfortably.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(8)
        } label: {
            Label("Calibration & Sensitivity", systemImage: "scope")
                .font(.headline)
        }
        .frame(maxWidth: .infinity)
    }

    private var gestureGuideCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                gestureRow(
                    icon: "hand.point.up.left.fill",
                    title: "Move Cursor",
                    detail: "Point your index finger inside the cyan calibration box."
                )
                Divider()
                gestureRow(
                    icon: "cursorarrow.click",
                    title: "Left Click",
                    detail: "Pinch thumb and index finger together briefly until the ring turns yellow."
                )
                Divider()
                gestureRow(
                    icon: "cursorarrow.click.2",
                    title: "Right Click",
                    detail: "Pinch thumb and middle finger together briefly until the ring turns purple."
                )
                Divider()
                gestureRow(
                    icon: "arrow.up.and.down",
                    title: "Scroll Vertically",
                    detail: "Hold index and middle fingers together upright (ring & little curled) and move up or down."
                )
                Divider()
                gestureRow(
                    icon: "exclamationmark.octagon.fill",
                    title: "Instant Safety Stop",
                    detail: "Press Cmd + Shift + . anytime to stop camera & cursor control immediately."
                )
            }
            .padding(8)
        } label: {
            Label("Phase 2 Gesture Guide", systemImage: "hand.raised.fill")
                .font(.headline)
        }
        .frame(maxWidth: 340)
    }

    private func sliderRow(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(valueText)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
        }
    }

    private func gestureRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .frame(width: 20)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
