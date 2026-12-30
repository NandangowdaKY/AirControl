import SwiftUI

struct HistoryView: View {
    let coordinator: AirControlCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if coordinator.history.isEmpty {
                ContentUnavailableView(
                    "No Command History Yet",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("System events and recognised gesture or voice commands will appear here.")
                )
            } else {
                List(coordinator.history) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.summary)
                                .font(.body.weight(.medium))
                            Text("\(entry.source.rawValue) • \(entry.outcome)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(entry.timestamp, style: .time)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("History")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button("Clear") {
                    coordinator.clearHistory()
                }
                .disabled(coordinator.history.isEmpty)
            }
        }
    }
}

struct PhasePlaceholderView: View {
    let section: AppSection
    let targetPhase: String
    let plannedItems: [String]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: section.symbolName)
                        .font(.system(size: 32))
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(section.rawValue)
                            .font(.title.bold())
                        Text(section.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Scheduled for \(targetPhase)")
                            .font(.headline)
                        Text("This module is intentionally stubbed in Phase 1 so the core shell, permissions, and state machine can be tested independently first.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        Divider()

                        ForEach(plannedItems, id: \.self) { item in
                            Label(item, systemImage: "circle")
                                .font(.body)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
            }
            .padding(24)
        }
        .navigationTitle(section.rawValue)
    }
}
