import SwiftUI

struct OnboardingSheetView: View {
    @Bindable var coordinator: AirControlCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var step: Int = 0
    @State private var wakeWordDraft: String = ""

    private let totalSteps = 4

    var body: some View {
        VStack(spacing: 0) {
            // Top step indicator
            HStack {
                Label("AirControl Setup Guide", systemImage: "hand.raised.fingers.spread.fill")
                    .font(.headline)
                Spacer()
                Text("Step \(step + 1) of \(totalSteps)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(20)

            Divider()

            // Step content
            Group {
                switch step {
                case 0: welcomeStep
                case 1: permissionsStep
                case 2: calibrationStep
                default: voiceAndSafetyStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)

            Divider()

            // Navigation footer
            HStack {
                if step > 0 {
                    Button("Back") {
                        step -= 1
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button("Skip") {
                        finishOnboarding()
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if step < totalSteps - 1 {
                    Button("Continue") {
                        step += 1
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button("Get Started") {
                        finishOnboarding()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
        }
        .frame(width: 620, height: 470)
        .onAppear {
            wakeWordDraft = coordinator.settings.wakeWord
            coordinator.permissions.refreshStatuses()
        }
    }

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "hand.raised.fingers.spread.fill")
                .font(.system(size: 44))
                .foregroundStyle(.blue)

            Text("Welcome to AirControl")
                .font(.largeTitle.bold())

            Text("Control your Mac hands-free using your built-in webcam and microphone—no extra hardware needed.")
                .font(.body)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                Label("Local-first privacy: hand tracking and voice processing stay on your Mac.", systemImage: "lock.shield.fill")
                Label("Safe by design: normal keyboard and trackpad remain active at all times.", systemImage: "keyboard")
                Label("Instant Emergency Stop anytime with ⌘ + ⇧ + .", systemImage: "exclamationmark.octagon.fill")
            }
            .font(.subheadline)
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Check macOS Permissions")
                .font(.title2.bold())
            Text("Grant these four native macOS permissions so gestures and voice commands work across all apps.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            ForEach(PermissionKind.allCases) { kind in
                let status = coordinator.permissions.status(for: kind)
                HStack {
                    Image(systemName: kind.symbolName)
                        .foregroundStyle(status.isGranted ? .green : .orange)
                        .frame(width: 24)
                    Text(kind.displayName)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(status.rawValue)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(status.isGranted ? .green : .orange)

                    if !status.isGranted {
                        Button("Grant") {
                            Task {
                                switch kind {
                                case .camera: await coordinator.permissions.requestCameraAccess()
                                case .microphone: await coordinator.permissions.requestMicrophoneAccess()
                                case .speechRecognition: await coordinator.permissions.requestSpeechAccess()
                                case .accessibility: coordinator.permissions.promptAccessibilityAccess()
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(8)
                .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
            }

            Button("Refresh Permission Status") {
                coordinator.permissions.refreshStatuses()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var calibrationStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Camera Calibration & Gestures")
                .font(.title2.bold())
            Text("Adjust your comfortable hand zone and pinch sensitivity. You can fine-tune these live with camera preview in Gesture Control.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Calibration Active Zone Inset")
                    Spacer()
                    Text("\(Int((coordinator.settings.calibrationPadding * 100).rounded()))%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { coordinator.settings.calibrationPadding },
                        set: {
                            coordinator.settings.calibrationPadding = $0
                            coordinator.syncGestureSettings()
                        }
                    ),
                    in: 0.05...0.30
                )

                HStack {
                    Text("Pinch Distance Threshold")
                    Spacer()
                    Text(String(format: "%.3f", coordinator.settings.pinchThreshold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { coordinator.settings.pinchThreshold },
                        set: {
                            coordinator.settings.pinchThreshold = $0
                            coordinator.syncGestureSettings()
                        }
                    ),
                    in: 0.030...0.095
                )

                Toggle("Enable Pinch-and-Hold Drag & Drop", isOn: Binding(
                    get: { coordinator.settings.dragAndDropEnabled },
                    set: {
                        coordinator.settings.dragAndDropEnabled = $0
                        coordinator.syncGestureSettings()
                    }
                ))
                .toggleStyle(.switch)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var voiceAndSafetyStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Voice Wake Word & Safety")
                .font(.title2.bold())
            Text("Start voice commands with your wake word so background conversation never triggers unintended actions.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Text("Wake Word:")
                    .font(.subheadline.weight(.semibold))
                TextField("nexus", text: $wakeWordDraft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                Button("Apply") {
                    let cleaned = VoiceCommandParser.normalize(wakeWordDraft)
                    if !cleaned.isEmpty {
                        coordinator.settings.wakeWord = cleaned
                        wakeWordDraft = cleaned
                    }
                }
                .buttonStyle(.bordered)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Try saying:")
                    .font(.subheadline.weight(.semibold))
                Text("• \"\(coordinator.settings.wakeWord.capitalized), open YouTube\" / \"close WhatsApp\"")
                Text("• \"\(coordinator.settings.wakeWord.capitalized), type Hello from AirControl\"")
                Text("• \"\(coordinator.settings.wakeWord.capitalized), go back to AirControl\"")
                Text("• \"\(coordinator.settings.wakeWord.capitalized), delete item\" → prompts confirmation first")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func finishOnboarding() {
        let cleaned = VoiceCommandParser.normalize(wakeWordDraft)
        if !cleaned.isEmpty {
            coordinator.settings.wakeWord = cleaned
        }
        coordinator.settings.hasCompletedOnboarding = true
        dismiss()
    }
}
