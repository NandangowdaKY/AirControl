import SwiftUI

struct ContentView: View {
    @Bindable var coordinator: AirControlCoordinator

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $coordinator.selectedSection) { section in
                Label(section.rawValue, systemImage: section.symbolName)
                    .tag(section)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            detailView(for: coordinator.selectedSection)
        }
        .frame(minWidth: 920, minHeight: 620)
    }

    @ViewBuilder
    private func detailView(for section: AppSection) -> some View {
        switch section {
        case .dashboard:
            DashboardView(coordinator: coordinator)
        case .gestureControl:
            PhasePlaceholderView(
                section: .gestureControl,
                targetPhase: "Phase 2 – Hand Gesture Recognition",
                plannedItems: [
                    "Live built-in webcam preview (AVFoundation)",
                    "Vision hand-pose landmark detection & debug overlay",
                    "Smoothed index-finger cursor mapping & screen calibration",
                    "Deliberate pinch-to-click, right-click, and scrolling gestures"
                ]
            )
        case .voiceControl:
            PhasePlaceholderView(
                section: .voiceControl,
                targetPhase: "Phase 3 – Voice Recognition & Control",
                plannedItems: [
                    "Built-in microphone capture & Apple Speech recognition",
                    "Allow-listed command vocabulary (open apps, volume, scroll, screenshots)",
                    "Live transcription status & safe handling of unclear phrases"
                ]
            )
        case .commandCentre:
            PhasePlaceholderView(
                section: .commandCentre,
                targetPhase: "Phase 4 – Integrated Command Engine",
                plannedItems: [
                    "Unified Gesture + Voice routing through CommandEngine",
                    "Conflict resolution, cooldowns, and confirmation prompts",
                    "Active mode and activation-state rules"
                ]
            )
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
