import SwiftUI

struct CommandCentreView: View {
    @Bindable var coordinator: AirControlCoordinator

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerBar
                modeAndChannelsCard
                conflictAndSafetyCard
                quickActionsCard
            }
            .padding(24)
        }
        .navigationTitle("Command Centre")
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Command Centre")
                    .font(.largeTitle.bold())
                Text("Unified Gesture + Voice orchestration, conflict arbitration, and sensitive-action safety")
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
                        Label("Start \(shortModeLabel)", systemImage: "play.fill")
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

    private var modeAndChannelsCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Control Mode", selection: Binding(
                    get: { coordinator.settings.activeMode },
                    set: { newMode in
                        Task { await coordinator.switchMode(to: newMode) }
                    }
                )) {
                    ForEach(InputMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 14) {
                    channelStatusTile(
                        title: "Gesture Engine (Camera)",
                        icon: "hand.raised.fill",
                        isActive: coordinator.isCameraActive,
                        detail: coordinator.isCameraActive
                            ? "\(coordinator.latestHandPose.poseState.rawValue) • \(Int(coordinator.trackingFPS.rounded())) FPS"
                            : "Standby"
                    )

                    channelStatusTile(
                        title: "Voice Engine (Microphone)",
                        icon: "waveform.and.mic",
                        isActive: coordinator.isMicrophoneActive,
                        detail: coordinator.isMicrophoneActive
                            ? "Wake: \"\(coordinator.settings.wakeWord.capitalized)\" • \(coordinator.voiceStatus.status.rawValue)"
                            : "Standby"
                    )
                }

                HStack(spacing: 14) {
                    statPill(title: "Approved Actions", value: "\(coordinator.approvedCommandCount)", color: .green)
                    statPill(title: "Conflicts Resolved", value: "\(coordinator.conflictSuppressedCount)", color: .orange)
                    statPill(title: "Confirmations Triggered", value: "\(coordinator.confirmationPromptCount)", color: .blue)
                }
            }
            .padding(8)
        } label: {
            Label("Dual-Channel Status & Mode", systemImage: "cpu")
                .font(.headline)
        }
    }

    private var conflictAndSafetyCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Conflict Resolution Policy")
                        .font(.subheadline.weight(.semibold))

                    Picker("Conflict Policy", selection: Binding(
                        get: { coordinator.settings.conflictPolicy },
                        set: { coordinator.settings.conflictPolicy = $0 }
                    )) {
                        ForEach(ConflictPolicy.allCases) { policy in
                            Text(policy.rawValue).tag(policy)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(coordinator.settings.conflictPolicy.explanation)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Conflict Suppression Window")
                        Spacer()
                        Text("\(coordinator.settings.conflictWindowMs) ms")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(coordinator.settings.conflictWindowMs) },
                            set: { coordinator.settings.conflictWindowMs = Int($0.rounded()) }
                        ),
                        in: 200...1500,
                        step: 50
                    )

                    HStack {
                        Text("Action Cooldown")
                        Spacer()
                        Text("\(coordinator.settings.actionCooldownMs) ms")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(coordinator.settings.actionCooldownMs) },
                            set: { coordinator.settings.actionCooldownMs = Int($0.rounded()) }
                        ),
                        in: 100...1000,
                        step: 50
                    )

                    Toggle("Require Confirmation Before Sensitive Actions (e.g. Delete Item)", isOn: Binding(
                        get: { coordinator.settings.requireConfirmationForSensitive },
                        set: { coordinator.settings.requireConfirmationForSensitive = $0 }
                    ))
                    .toggleStyle(.switch)
                }
            }
            .padding(8)
        } label: {
            Label("Conflict Arbitration & Safety Rules", systemImage: "shield.lefthalf.filled")
                .font(.headline)
        }
    }

    private var quickActionsCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Text("Run any allow-listed command directly through CommandEngine to verify routing and confirmation safety:")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    quickTestButton("Volume Up", icon: "speaker.plus.fill", phrase: "volume up")
                    quickTestButton("Volume Down", icon: "speaker.minus.fill", phrase: "volume down")
                    quickTestButton("Take Screenshot", icon: "camera.viewfinder", phrase: "take screenshot")
                    quickTestButton("Open Safari", icon: "safari.fill", phrase: "open app Safari")
                    quickTestButton("Previous App", icon: "arrow.uturn.backward.square", phrase: "previous app")
                    Button {
                        coordinator.triggerCommandCentreAction("delete item")
                    } label: {
                        Label("Test Sensitive Delete", systemImage: "exclamationmark.triangle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                }
            }
            .padding(8)
        } label: {
            Label("Quick Command Verification", systemImage: "bolt.circle.fill")
                .font(.headline)
        }
    }

    private func quickTestButton(_ title: String, icon: String, phrase: String) -> some View {
        Button {
            coordinator.triggerCommandCentreAction(phrase)
        } label: {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }

    private func channelStatusTile(title: String, icon: String, isActive: Bool, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(isActive ? .green : .secondary)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Circle()
                        .fill(isActive ? .green : .secondary.opacity(0.4))
                        .frame(width: 8, height: 8)
                }
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
    }

    private func statPill(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.bold().monospacedDigit())
                .foregroundStyle(color)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
    }

    private var shortModeLabel: String {
        switch coordinator.settings.activeMode {
        case .gestureOnly: return "Gestures"
        case .voiceOnly: return "Voice"
        case .combined: return "Combined"
        }
    }
}
