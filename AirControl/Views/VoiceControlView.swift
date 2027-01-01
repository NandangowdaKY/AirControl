import SwiftUI

struct VoiceControlView: View {
    @Bindable var coordinator: AirControlCoordinator

    private var wakePrefix: String {
        coordinator.settings.requireWakeWord ? "\(coordinator.settings.wakeWord.capitalized), " : ""
    }

    private var recentVoiceHistory: [CommandHistoryEntry] {
        coordinator.history.filter { $0.source == .voice }
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    headerBar
                    liveListeningCard
                    allowListedCommandsCard
                    recentVoiceActivityCard
                }
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .topLeading)
            }
        }
        .navigationTitle("Voice Control")
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Voice Control")
                    .font(.largeTitle.bold())
                Text("Say \"\(coordinator.settings.wakeWord.capitalized), <command>\" to control any Mac app or AirControl hands-free")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            HStack(spacing: 10) {
                if coordinator.isMicrophoneActive {
                    Button {
                        coordinator.pause()
                    } label: {
                        Label("Pause Mic", systemImage: "pause.fill")
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        Task { await coordinator.start(modeOverride: .voiceOnly) }
                    } label: {
                        Label("Start Listening", systemImage: "mic.fill")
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

    private var liveListeningCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(statusDotColor)
                            .frame(width: 10, height: 10)
                        Text(coordinator.voiceStatus.status.rawValue)
                            .font(.headline)
                    }

                    Spacer()

                    if coordinator.settings.requireWakeWord {
                        Label("Wake Word: \(coordinator.settings.wakeWord.capitalized)", systemImage: "person.wave.2.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.blue.opacity(0.18), in: Capsule())
                    }

                    if coordinator.isMicrophoneActive {
                        Label(
                            coordinator.voiceStatus.usingOnDeviceRecognition ? "On-Device Speech" : "Apple Speech Service",
                            systemImage: coordinator.voiceStatus.usingOnDeviceRecognition ? "lock.fill" : "waveform"
                        )
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.quaternary.opacity(0.6), in: Capsule())
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Microphone Level")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(coordinator.isMicrophoneActive ? "Live" : "Standby")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.secondary.opacity(0.2))
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [.green, .cyan, .blue],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(6, geo.size.width * CGFloat(coordinator.voiceStatus.audioLevel)))
                                .animation(.easeOut(duration: 0.08), value: coordinator.voiceStatus.audioLevel)
                        }
                    }
                    .frame(height: 10)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Live Transcript")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(coordinator.voiceStatus.liveTranscript.isEmpty
                         ? (coordinator.isMicrophoneActive ? "Try saying \"\(wakePrefix)open YouTube\" or \"\(wakePrefix)open setting\"…" : "Click Start Listening to test voice commands.")
                         : coordinator.voiceStatus.liveTranscript)
                        .font(.title3)
                        .foregroundStyle(coordinator.voiceStatus.liveTranscript.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
                }

                HStack {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                    Text(coordinator.voiceStatus.lastFeedback)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                Divider()

                HStack(spacing: 24) {
                    Toggle("Require Wake Word (\"\(coordinator.settings.wakeWord.capitalized)\")", isOn: Binding(
                        get: { coordinator.settings.requireWakeWord },
                        set: { coordinator.settings.requireWakeWord = $0 }
                    ))
                    .toggleStyle(.switch)

                    Toggle("Execute Matched Commands", isOn: Binding(
                        get: { coordinator.settings.voiceControlEnabled },
                        set: { coordinator.settings.voiceControlEnabled = $0 }
                    ))
                    .toggleStyle(.switch)

                    Toggle("Sound Feedback", isOn: Binding(
                        get: { coordinator.settings.voiceAudioFeedback },
                        set: { coordinator.settings.voiceAudioFeedback = $0 }
                    ))
                    .toggleStyle(.switch)

                    Toggle("Prefer On-Device Speech", isOn: Binding(
                        get: { coordinator.settings.preferOnDeviceSpeech },
                        set: { coordinator.settings.preferOnDeviceSpeech = $0 }
                    ))
                    .toggleStyle(.switch)
                }
            }
            .padding(8)
        } label: {
            Label("Live Voice Recognition", systemImage: "waveform.and.mic")
                .font(.headline)
        }
    }

    private var allowListedCommandsCard: some View {
        GroupBox {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 14) {
                commandCategory(
                    title: "Open & Close Any App or Web App",
                    icon: "app.badge.fill",
                    phrases: [
                        "\"\(wakePrefix)open <Any App>\" (WhatsApp, Safari, YouTube, Chrome, Notes…)",
                        "\"\(wakePrefix)close <Any App>\" (closes running app or browser tab)",
                        "\"\(wakePrefix)open System Settings\""
                    ]
                )

                commandCategory(
                    title: "Inside AirControl & Switching Back",
                    icon: "macwindow",
                    phrases: [
                        "\"\(wakePrefix)go back to AirControl\" / \"\(wakePrefix)show AirControl\"",
                        "\"\(wakePrefix)go back to previous app\" / \"\(wakePrefix)previous app\"",
                        "\"\(wakePrefix)open setting\" / \"\(wakePrefix)open Dashboard\" / \"\(wakePrefix)open History\"",
                        "\"\(wakePrefix)pause control\" / \"\(wakePrefix)stop listening\""
                    ]
                )

                commandCategory(
                    title: "Inside Any Foreground App",
                    icon: "arrow.up.arrow.down.circle.fill",
                    phrases: [
                        "\"\(wakePrefix)scroll down\" / \"\(wakePrefix)scroll up\" / \"\(wakePrefix)click\" / \"\(wakePrefix)right click\"",
                        "\"\(wakePrefix)go back\" / \"\(wakePrefix)go forward\" / \"\(wakePrefix)press enter\" / \"\(wakePrefix)escape\"",
                        "\"\(wakePrefix)copy\" / \"\(wakePrefix)paste\" / \"\(wakePrefix)undo\" / \"\(wakePrefix)select all\"",
                        "\"\(wakePrefix)new tab\" / \"\(wakePrefix)close tab\" / \"\(wakePrefix)mission control\" / \"\(wakePrefix)zoom in\""
                    ]
                )

                commandCategory(
                    title: "Dictation, Media & System",
                    icon: "speaker.wave.2.fill",
                    phrases: [
                        "\"\(wakePrefix)type <text>\" or \"\(wakePrefix)dictate <text>\" (hands-free typing)",
                        "\"\(wakePrefix)play\" / \"\(wakePrefix)pause\" / \"\(wakePrefix)volume up\" / \"\(wakePrefix)volume down\" / \"\(wakePrefix)mute\"",
                        "\"\(wakePrefix)take screenshot\" / \"\(wakePrefix)search <topic>\"",
                        "\"\(wakePrefix)confirm\" / \"\(wakePrefix)cancel\" (for sensitive actions)"
                    ]
                )
            }
            .padding(8)
        } label: {
            HStack {
                Label("Supported Voice Commands", systemImage: "checklist")
                    .font(.headline)
                Spacer()
                if !coordinator.settings.customVoiceMappings.isEmpty {
                    Text("+ \(coordinator.settings.customVoiceMappings.count) Custom Mapping(s)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.cyan)
                }
            }
        }
    }

    private var recentVoiceActivityCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                if recentVoiceHistory.isEmpty {
                    VStack(spacing: 8) {
                        Spacer(minLength: 10)
                        Image(systemName: "waveform")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("No voice commands recognised yet")
                            .font(.subheadline.weight(.semibold))
                        Text("Start listening and say \"\(wakePrefix)volume up\" or \"\(wakePrefix)open Safari\" to see your live voice log here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 10)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ForEach(recentVoiceHistory.prefix(8)) { entry in
                        HStack(spacing: 10) {
                            Image(systemName: "waveform.and.mic")
                                .foregroundStyle(.cyan)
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
                        if entry.id != recentVoiceHistory.prefix(8).last?.id {
                            Divider()
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 150, maxHeight: .infinity, alignment: .topLeading)
        } label: {
            HStack {
                Label("Recent Voice Commands", systemImage: "clock.arrow.circlepath")
                    .font(.headline)
                Spacer()
                if !recentVoiceHistory.isEmpty {
                    Text("\(recentVoiceHistory.count) recognised")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func commandCategory(title: String, icon: String, phrases: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
            ForEach(phrases, id: \.self) { phrase in
                Text("• \(phrase)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
    }

    private var statusDotColor: Color {
        switch coordinator.voiceStatus.status {
        case .standby: return .secondary
        case .listening: return .green
        case .commandRecognised: return .cyan
        case .unclearIgnored: return .orange
        case .error: return .red
        }
    }
}
