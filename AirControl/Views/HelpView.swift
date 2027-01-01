import SwiftUI

struct HelpFAQItem: Identifiable, Equatable, Sendable {
    let id: String
    let question: String
    let answer: String
    let category: String
}

enum HelpReferenceData {
    static let faqs: [HelpFAQItem] = [
        HelpFAQItem(
            id: "accessibility-rebuild",
            question: "Clicks or scrolling stopped working in other apps (like WhatsApp or Safari)",
            answer: "macOS ties Accessibility trust to your app signature. After rebuilding in Xcode, open System Settings → Privacy & Security → Accessibility, toggle AirControl off and back on (or re-add the debug app), then click Refresh Status.",
            category: "Permissions"
        ),
        HelpFAQItem(
            id: "pinch-calibration",
            question: "Pinch-to-click feels too sensitive or too hard to trigger",
            answer: "Open Gesture Control and watch the live Pinch distance readout while touching your thumb and index finger. Set Pinch Distance Threshold slightly above your natural touch distance (around 0.055–0.065) and keep Hold Time around 40–80 ms.",
            category: "Gestures"
        ),
        HelpFAQItem(
            id: "wake-word-nexus",
            question: "Voice commands are not triggering",
            answer: "When Require Wake Word is enabled, start every command with your wake word — for example, \"Nexus, open YouTube\" or \"Nexus, scroll down\". Watch for the floating Nexus bar at the top of your screen to confirm AirControl heard you.",
            category: "Voice"
        ),
        HelpFAQItem(
            id: "dictation-pause",
            question: "How does voice typing (dictation) work?",
            answer: "Click inside any text box (WhatsApp, Notes, Safari) and say \"Nexus, type <your message>\". Pause briefly after speaking so Apple Speech finalizes the full sentence, then AirControl types it directly.",
            category: "Voice"
        ),
        HelpFAQItem(
            id: "lighting-tracking",
            question: "Hand tracking jitters or loses my hand",
            answer: "Keep even front lighting on your hand and avoid bright windows directly behind you. Increase Cursor Smoothing slightly in Gesture Control if the pointer feels twitchy.",
            category: "Gestures"
        ),
        HelpFAQItem(
            id: "emergency-stop",
            question: "How do I stop AirControl immediately?",
            answer: "Press Cmd + Shift + . (period) anytime, say \"Nexus, stop listening\", or click Emergency Stop from the app window or the macOS Menu Bar icon. Your trackpad and keyboard always remain usable.",
            category: "Safety"
        )
    ]

    static let shortcuts: [(keys: String, action: String)] = [
        ("⌘ ⇧ R", "Start or Resume AirControl"),
        ("⌘ ⇧ P", "Pause Active Control"),
        ("⌘ ⇧ .", "Emergency Stop (Instant Halt)")
    ]

    static func filteredFAQs(query: String) -> [HelpFAQItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return faqs }
        return faqs.filter {
            $0.question.lowercased().contains(trimmed)
            || $0.answer.lowercased().contains(trimmed)
            || $0.category.lowercased().contains(trimmed)
        }
    }
}

struct HelpView: View {
    @Bindable var coordinator: AirControlCoordinator
    var onOpenOnboarding: () -> Void

    @State private var searchText: String = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerBar
                permissionDiagnosticsCard
                shortcutsAndCheatSheetCard
                troubleshootingCard
            }
            .padding(24)
        }
        .navigationTitle("Help")
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Help & Troubleshooting")
                    .font(.largeTitle.bold())
                Text("Setup guide, live macOS permission checks, shortcuts, and troubleshooting")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                onOpenOnboarding()
            } label: {
                Label("Open Setup & Calibration Guide", systemImage: "sparkles")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var permissionDiagnosticsCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("All four permissions should show Granted for full Gesture + Voice control across apps.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Refresh Status") {
                        coordinator.permissions.refreshStatuses()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Divider()

                ForEach(PermissionKind.allCases) { kind in
                    let status = coordinator.permissions.status(for: kind)
                    HStack(spacing: 12) {
                        Image(systemName: kind.symbolName)
                            .foregroundStyle(status.isGranted ? .green : .orange)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(kind.displayName)
                                .font(.subheadline.weight(.semibold))
                            Text(kind.purpose)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(status.rawValue)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background((status.isGranted ? Color.green : Color.orange).opacity(0.18), in: Capsule())
                            .foregroundStyle(status.isGranted ? .green : .orange)

                        if !status.isGranted {
                            Button("Open Settings") {
                                coordinator.permissions.openSystemSettings(for: kind)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(8)
        } label: {
            Label("Live Permission Diagnostics", systemImage: "checkmark.shield.fill")
                .font(.headline)
        }
    }

    private var shortcutsAndCheatSheetCard: some View {
        GroupBox {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Keyboard Shortcuts", systemImage: "command")
                        .font(.subheadline.weight(.semibold))
                    ForEach(HelpReferenceData.shortcuts, id: \.keys) { item in
                        HStack {
                            Text(item.keys)
                                .font(.caption.monospaced().weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                            Text(item.action)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Label("Essential Gestures & Voice", systemImage: "hand.wave.fill")
                        .font(.subheadline.weight(.semibold))
                    Text("• Point Index Finger: Move macOS cursor")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("• Quick Pinch (Thumb + Index): Left Click (Hold > 0.45s & move to Drag)")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("• Thumb + Middle Pinch: Right Click • Two Fingers Up/Down: Scroll")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("• \"\(coordinator.settings.wakeWord.capitalized), open/close <App>\", \"type <text>\", \"go back to AirControl\"")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
        } label: {
            Label("Quick Reference", systemImage: "book.fill")
                .font(.headline)
        }
    }

    private var troubleshootingCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Search troubleshooting topics (e.g. pinch, WhatsApp, Nexus)…", text: $searchText)
                    .textFieldStyle(.roundedBorder)

                let items = HelpReferenceData.filteredFAQs(query: searchText)
                if items.isEmpty {
                    Text("No matching troubleshooting articles.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    ForEach(items) { faq in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(faq.question)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(faq.category)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(.quaternary, in: Capsule())
                            }
                            Text(faq.answer)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .padding(8)
        } label: {
            Label("Troubleshooting FAQ", systemImage: "questionmark.circle.fill")
                .font(.headline)
        }
    }
}
