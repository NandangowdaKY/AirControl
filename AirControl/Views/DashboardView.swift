import SwiftUI

struct DashboardView: View {
    @Bindable var coordinator: AirControlCoordinator

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    headerSection
                    statusControlCard

                    HStack(alignment: .top, spacing: 16) {
                        inputModeCard
                        sessionMetricsCard
                    }

                    permissionsOverviewCard
                    recentActivityCard
                }
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .topLeading)
            }
        }
        .navigationTitle("Dashboard")
        .onAppear {
            coordinator.permissions.refreshStatuses()
        }
    }

    private var headerSection: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("AirControl")
                    .font(.largeTitle.bold())
                Text("Hands-free macOS control via built-in webcam and microphone")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            statusBadge
        }
    }

    private var statusBadge: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 10, height: 10)
            Text(coordinator.state.label)
                .font(.headline)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.6), in: Capsule())
    }

    private var statusControlCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 16) {
                Text(coordinator.state.detailText)
                    .font(.body)
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    if coordinator.state == .paused {
                        Button {
                            Task { await coordinator.resume() }
                        } label: {
                            Label("Resume", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button {
                            Task { await coordinator.start() }
                        } label: {
                            Label("Start", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(coordinator.state == .active || coordinator.state == .starting)
                    }

                    Button {
                        coordinator.pause()
                    } label: {
                        Label("Pause", systemImage: "pause.fill")
                    }
                    .buttonStyle(.bordered)
                    .disabled(coordinator.state != .active)

                    Button {
                        coordinator.stop()
                    } label: {
                        Label("Stop", systemImage: "stop.fill")
                    }
                    .buttonStyle(.bordered)
                    .disabled(!coordinator.state.isRunningOrPaused)

                    Spacer()

                    Button(role: .destructive) {
                        coordinator.emergencyStop()
                    } label: {
                        Label("Emergency Stop", systemImage: "exclamationmark.octagon.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }

                Divider()

                HStack(spacing: 24) {
                    indicatorPill(
                        title: "Camera",
                        isActive: coordinator.isCameraActive,
                        symbol: "video.fill"
                    )
                    indicatorPill(
                        title: "Microphone",
                        isActive: coordinator.isMicrophoneActive,
                        symbol: "mic.fill"
                    )
                    Spacer()
                    Text("Shortcut: Cmd + Shift + . for Emergency Stop")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
        } label: {
            Label("System Control", systemImage: "power")
                .font(.headline)
        }
    }

    private var inputModeCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Active Input Mode", selection: Binding(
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

                Text("Switch seamlessly between Gesture Only, Voice Only, or Combined mode at any time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
        } label: {
            Label("Input Mode", systemImage: "switch.2")
                .font(.headline)
        }
        .frame(maxWidth: .infinity)
    }

    private var sessionMetricsCard: some View {
        GroupBox {
            HStack(spacing: 12) {
                metricBox(
                    title: "Approved",
                    value: "\(coordinator.approvedCommandCount)",
                    color: .green
                )
                metricBox(
                    title: "Conflicts",
                    value: "\(coordinator.conflictSuppressedCount)",
                    color: .orange
                )
                metricBox(
                    title: "Wake Word",
                    value: coordinator.settings.wakeWord.capitalized,
                    color: .blue
                )
                metricBox(
                    title: "Custom",
                    value: "\(coordinator.settings.customVoiceMappings.count)",
                    color: .cyan
                )
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 86, alignment: .center)
        } label: {
            Label("Live Session Telemetry", systemImage: "chart.bar.fill")
                .font(.headline)
        }
        .frame(maxWidth: .infinity)
    }

    private var permissionsOverviewCard: some View {
        GroupBox {
            VStack(spacing: 10) {
                ForEach(PermissionKind.allCases) { kind in
                    PermissionRow(kind: kind, permissions: coordinator.permissions)
                    if kind != PermissionKind.allCases.last {
                        Divider()
                    }
                }
            }
            .padding(8)
        } label: {
            HStack {
                Label("macOS Permissions", systemImage: "lock.shield")
                    .font(.headline)
                Spacer()
                Button("Refresh") {
                    coordinator.permissions.refreshStatuses()
                }
                .buttonStyle(.link)
            }
        }
    }

    private var recentActivityCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                if coordinator.history.isEmpty {
                    VStack(spacing: 8) {
                        Spacer(minLength: 12)
                        Image(systemName: "waveform.path.ecg")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("No session events yet")
                            .font(.subheadline.weight(.semibold))
                        Text("Click Start above or speak a command with \"\(coordinator.settings.wakeWord.capitalized)\" to see live events here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 12)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ForEach(coordinator.history.prefix(10)) { entry in
                        HStack(spacing: 10) {
                            Image(systemName: icon(for: entry.source))
                                .foregroundStyle(color(for: entry.source))
                                .frame(width: 18)
                            Text(entry.summary)
                                .font(.body)
                                .lineLimit(1)
                            Spacer()
                            Text(entry.outcome)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Text(entry.timestamp, style: .time)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        if entry.id != coordinator.history.prefix(10).last?.id {
                            Divider()
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 160, maxHeight: .infinity, alignment: .topLeading)
        } label: {
            HStack {
                Label("Recent System Events", systemImage: "list.bullet.rectangle")
                    .font(.headline)
                Spacer()
                if !coordinator.history.isEmpty {
                    Text("\(coordinator.history.count) logged")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func metricBox(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.bold().monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
    }

    private func indicatorPill(title: String, isActive: Bool, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(isActive ? .green : .secondary)
            Text("\(title): \(isActive ? "Active" : "Standby")")
                .font(.subheadline)
        }
    }

    private func icon(for source: ActionSource) -> String {
        switch source {
        case .gesture: return "hand.raised.fill"
        case .voice: return "waveform.and.mic"
        case .system: return "gearshape.fill"
        }
    }

    private func color(for source: ActionSource) -> Color {
        switch source {
        case .gesture: return .blue
        case .voice: return .cyan
        case .system: return .secondary
        }
    }

    private var statusColor: Color {
        switch coordinator.state {
        case .idle: return .secondary
        case .starting: return .blue
        case .active: return .green
        case .paused: return .orange
        case .permissionNeeded, .error: return .red
        }
    }
}

struct PermissionRow: View {
    let kind: PermissionKind
    let permissions: PermissionProviding

    var body: some View {
        let currentStatus = permissions.status(for: kind)

        HStack(spacing: 12) {
            Image(systemName: kind.symbolName)
                .frame(width: 22)
                .foregroundStyle(currentStatus.isGranted ? .green : .orange)

            VStack(alignment: .leading, spacing: 2) {
                Text(kind.displayName)
                    .font(.body.weight(.medium))
                Text(kind.purpose)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(currentStatus.rawValue)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    (currentStatus.isGranted ? Color.green : Color.orange).opacity(0.15),
                    in: Capsule()
                )
                .foregroundStyle(currentStatus.isGranted ? .green : .orange)

            if !currentStatus.isGranted {
                Button(currentStatus == .denied ? "Open Settings" : "Grant") {
                    handlePermissionAction(currentStatus: currentStatus)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private func handlePermissionAction(currentStatus: PermissionStatus) {
        if currentStatus == .denied && kind != .accessibility {
            permissions.openSystemSettings(for: kind)
            return
        }

        switch kind {
        case .camera:
            Task { await permissions.requestCameraAccess() }
        case .microphone:
            Task { await permissions.requestMicrophoneAccess() }
        case .speechRecognition:
            Task { await permissions.requestSpeechAccess() }
        case .accessibility:
            permissions.promptAccessibilityAccess()
            permissions.openSystemSettings(for: .accessibility)
        }
    }
}
