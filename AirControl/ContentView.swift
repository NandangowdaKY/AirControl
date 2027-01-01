import SwiftUI

struct ContentView: View {
    @Bindable var coordinator: AirControlCoordinator
    @Binding var showingOnboarding: Bool

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(selection: $coordinator.selectedSection) {
                    Section("AirControl") {
                        ForEach(AppSection.allCases) { section in
                            Label(section.rawValue, systemImage: section.symbolName)
                                .tag(section)
                        }
                    }
                }
                .listStyle(.sidebar)

                Divider()

                sidebarStatusFooter
            }
            .navigationSplitViewColumnWidth(min: 205, ideal: 225, max: 260)
        } detail: {
            VStack(spacing: 0) {
                if let pending = coordinator.pendingConfirmation {
                    pendingConfirmationBanner(pending)
                }
                detailView(for: coordinator.selectedSection)
            }
        }
        .frame(minWidth: 980, minHeight: 660)
        .sheet(isPresented: $showingOnboarding) {
            OnboardingSheetView(coordinator: coordinator)
        }
        .onAppear {
            let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            if !isTesting && !coordinator.settings.hasCompletedOnboarding {
                showingOnboarding = true
            }
        }
    }

    private var sidebarStatusFooter: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(stateColor)
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(coordinator.state.label)
                    .font(.caption.weight(.semibold))
                Text(coordinator.settings.activeMode.rawValue)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if coordinator.state == .active {
                Button {
                    coordinator.emergencyStop()
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .help("Emergency Stop (⌘⇧.)")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.quaternary.opacity(0.2))
    }

    private var stateColor: Color {
        switch coordinator.state {
        case .active: return .green
        case .paused: return .orange
        case .starting: return .blue
        case .permissionNeeded, .error: return .red
        case .idle: return .secondary
        }
    }

    private func pendingConfirmationBanner(_ pending: PendingConfirmation) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.title2)
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Confirm Sensitive Action: \(pending.request.action.displayName)")
                    .font(.headline)
                Text("Click Confirm or say \"\(coordinator.settings.wakeWord.capitalized), confirm\" — or say \"\(coordinator.settings.wakeWord.capitalized), cancel\" (auto-cancels in 10s).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Cancel") {
                coordinator.cancelPendingConfirmation(reason: "User clicked Cancel")
            }
            .buttonStyle(.bordered)

            Button("Confirm") {
                coordinator.confirmPendingAction()
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.orange.opacity(0.14))
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    @ViewBuilder
    private func detailView(for section: AppSection) -> some View {
        switch section {
        case .dashboard:
            DashboardView(coordinator: coordinator)
        case .gestureControl:
            GestureControlView(coordinator: coordinator)
        case .voiceControl:
            VoiceControlView(coordinator: coordinator)
        case .commandCentre:
            CommandCentreView(coordinator: coordinator)
        case .history:
            HistoryView(coordinator: coordinator)
        case .customisation:
            CustomisationView(coordinator: coordinator)
        case .settings:
            SettingsView(settings: coordinator.settings, permissions: coordinator.permissions)
        case .help:
            HelpView(coordinator: coordinator) {
                showingOnboarding = true
            }
        }
    }
}

#Preview {
    ContentView(coordinator: AirControlCoordinator(), showingOnboarding: .constant(false))
}
