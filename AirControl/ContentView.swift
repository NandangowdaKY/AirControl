import SwiftUI

struct ContentView: View {
    @Bindable var coordinator: AirControlCoordinator

    var body: some View {
        NavigationSplitView {
            List(selection: $coordinator.selectedSection) {
                Section("AirControl") {
                    ForEach(AppSection.allCases) { section in
                        Label(section.rawValue, systemImage: section.symbolName)
                            .tag(section)
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            VStack(spacing: 0) {
                if let pending = coordinator.pendingConfirmation {
                    pendingConfirmationBanner(pending)
                }
                detailView(for: coordinator.selectedSection)
            }
        }
        .frame(minWidth: 980, minHeight: 660)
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
            PhasePlaceholderView(
                section: .customisation,
                targetPhase: "Phase 5 – Advanced Features",
                plannedItems: [
                    "Custom gesture assignments and activation poses",
                    "Custom voice command phrases",
                    "Drag-and-drop, window/app switching, and dictation options"
                ]
            )
        case .settings:
            SettingsView(settings: coordinator.settings, permissions: coordinator.permissions)
        case .help:
            PhasePlaceholderView(
                section: .help,
                targetPhase: "Phase 6 – Complete Application Interface",
                plannedItems: [
                    "Interactive onboarding & camera calibration guide",
                    "macOS Privacy & Accessibility permission troubleshooting",
                    "Keyboard shortcuts and emergency-stop reference"
                ]
            )
        }
    }
}

#Preview {
    ContentView(coordinator: AirControlCoordinator())
}
