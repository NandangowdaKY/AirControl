import SwiftUI

enum HistorySourceFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case gesture = "Gesture"
    case voice = "Voice"
    case system = "System"

    var id: String { rawValue }

    static func filter(
        entries: [CommandHistoryEntry],
        source: HistorySourceFilter,
        query: String
    ) -> [CommandHistoryEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return entries.filter { entry in
            let matchesSource: Bool
            switch source {
            case .all: matchesSource = true
            case .gesture: matchesSource = (entry.source == .gesture)
            case .voice: matchesSource = (entry.source == .voice)
            case .system: matchesSource = (entry.source == .system)
            }
            guard matchesSource else { return false }
            guard !trimmed.isEmpty else { return true }
            return entry.summary.lowercased().contains(trimmed)
                || entry.outcome.lowercased().contains(trimmed)
                || entry.source.rawValue.lowercased().contains(trimmed)
        }
    }
}

struct HistoryView: View {
    let coordinator: AirControlCoordinator

    @State private var selectedFilter: HistorySourceFilter = .all
    @State private var searchQuery: String = ""

    private var filteredEntries: [CommandHistoryEntry] {
        HistorySourceFilter.filter(
            entries: coordinator.history,
            source: selectedFilter,
            query: searchQuery
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Picker("Source", selection: $selectedFilter) {
                    ForEach(HistorySourceFilter.allCases) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)

                TextField("Filter history…", text: $searchQuery)
                    .textFieldStyle(.roundedBorder)

                Button("Clear") {
                    coordinator.clearHistory()
                }
                .buttonStyle(.bordered)
                .disabled(coordinator.history.isEmpty)
            }
            .padding(16)

            Divider()

            if filteredEntries.isEmpty {
                ContentUnavailableView(
                    coordinator.history.isEmpty ? "No Command History Yet" : "No Matching History",
                    systemImage: "clock.arrow.circlepath",
                    description: Text(
                        coordinator.history.isEmpty
                            ? "System events and recognised gesture or voice commands will appear here."
                            : "Try changing the source filter or search term."
                    )
                )
            } else {
                List(filteredEntries) { entry in
                    HStack(spacing: 12) {
                        Image(systemName: icon(for: entry.source))
                            .foregroundStyle(color(for: entry.source))
                            .frame(width: 22)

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
}
