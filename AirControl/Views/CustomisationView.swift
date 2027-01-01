import SwiftUI

struct CustomisationView: View {
    @Bindable var coordinator: AirControlCoordinator

    @State private var draftWakeWord: String = ""
    @State private var newPhrase: String = ""
    @State private var newKind: CustomVoiceActionKind = .openURL
    @State private var newPayload: String = ""
    @State private var selectedBuiltIn: BuiltInQuickAction = .takeScreenshot

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerBar
                wakeWordAndDictationCard
                gestureRemappingCard
                customVoiceCommandsCard
            }
            .padding(24)
        }
        .navigationTitle("Customisation")
        .onAppear {
            draftWakeWord = coordinator.settings.wakeWord
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Customisation")
                    .font(.largeTitle.bold())
                Text("Personalise your wake word, gesture bindings, drag-and-drop, and custom voice commands")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Reset Customisations") {
                coordinator.settings.wakeWord = "nexus"
                coordinator.settings.requireWakeWord = true
                coordinator.settings.dragAndDropEnabled = true
                coordinator.settings.indexPinchBinding = .leftClick
                coordinator.settings.middlePinchBinding = .rightClick
                coordinator.settings.customVoiceMappings = []
                draftWakeWord = "nexus"
                coordinator.syncGestureSettings()
            }
            .buttonStyle(.bordered)
        }
    }

    private var wakeWordAndDictationCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Text("Wake Word")
                        .font(.subheadline.weight(.semibold))
                    TextField("e.g. nexus", text: $draftWakeWord)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 180)
                    Button("Save Wake Word") {
                        let cleaned = VoiceCommandParser.normalize(draftWakeWord)
                        if !cleaned.isEmpty {
                            coordinator.settings.wakeWord = cleaned
                            draftWakeWord = cleaned
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                }

                Toggle("Require Wake Word Before Voice Commands", isOn: Binding(
                    get: { coordinator.settings.requireWakeWord },
                    set: { coordinator.settings.requireWakeWord = $0 }
                ))
                .toggleStyle(.switch)

                Divider()

                Label(
                    "Voice Typing (Dictation) is ready: say \"\(coordinator.settings.wakeWord.capitalized), type <your message>\" in WhatsApp, Notes, or any text box.",
                    systemImage: "keyboard.badge.ellipsis"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(8)
        } label: {
            Label("Wake Word & Voice Dictation", systemImage: "person.wave.2.fill")
                .font(.headline)
        }
    }

    private var gestureRemappingCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Enable Pinch Drag-and-Drop (hold Thumb + Index pinch > 0.45s and move)", isOn: Binding(
                    get: { coordinator.settings.dragAndDropEnabled },
                    set: {
                        coordinator.settings.dragAndDropEnabled = $0
                        coordinator.syncGestureSettings()
                    }
                ))
                .toggleStyle(.switch)

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Thumb + Index Pinch")
                            .font(.subheadline.weight(.semibold))
                        Text("Primary quick pinch gesture")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: Binding(
                        get: { coordinator.settings.indexPinchBinding },
                        set: { coordinator.settings.indexPinchBinding = $0 }
                    )) {
                        ForEach(GestureActionBinding.allCases) { binding in
                            Text(binding.rawValue).tag(binding)
                        }
                    }
                    .frame(width: 210)
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Thumb + Middle Pinch")
                            .font(.subheadline.weight(.semibold))
                        Text("Secondary pinch gesture")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: Binding(
                        get: { coordinator.settings.middlePinchBinding },
                        set: { coordinator.settings.middlePinchBinding = $0 }
                    )) {
                        ForEach(GestureActionBinding.allCases) { binding in
                            Text(binding.rawValue).tag(binding)
                        }
                    }
                    .frame(width: 210)
                }
            }
            .padding(8)
        } label: {
            Label("Gesture Remapping & Drag-and-Drop", systemImage: "hand.pinch.fill")
                .font(.headline)
        }
    }

    private var customVoiceCommandsCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 16) {
                // Add new custom command form
                VStack(alignment: .leading, spacing: 10) {
                    Text("Add Custom Voice Command")
                        .font(.subheadline.weight(.semibold))

                    HStack(spacing: 10) {
                        TextField("Spoken phrase (e.g. open github)", text: $newPhrase)
                            .textFieldStyle(.roundedBorder)

                        Picker("Action", selection: $newKind) {
                            ForEach(CustomVoiceActionKind.allCases) { kind in
                                Text(kind.rawValue).tag(kind)
                            }
                        }
                        .frame(width: 185)
                    }

                    HStack(spacing: 10) {
                        if newKind == .builtIn {
                            Picker("Built-in Action", selection: $selectedBuiltIn) {
                                ForEach(BuiltInQuickAction.allCases) { act in
                                    Text(act.rawValue).tag(act)
                                }
                            }
                        } else {
                            TextField(payloadPlaceholder, text: $newPayload)
                                .textFieldStyle(.roundedBorder)
                        }

                        Button {
                            addCustomMapping()
                        } label: {
                            Label("Add Command", systemImage: "plus.circle.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!canAddMapping)
                    }
                }

                Divider()

                if coordinator.settings.customVoiceMappings.isEmpty {
                    Text("No custom voice commands yet. Create one above — for example, map \"my linkedin\" to open https://linkedin.com or \"my email\" to type your email address.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    VStack(spacing: 8) {
                        ForEach(coordinator.settings.customVoiceMappings) { mapping in
                            HStack(spacing: 12) {
                                Toggle("", isOn: Binding(
                                    get: { mapping.isEnabled },
                                    set: { newValue in
                                        if let idx = coordinator.settings.customVoiceMappings.firstIndex(where: { $0.id == mapping.id }) {
                                            coordinator.settings.customVoiceMappings[idx].isEnabled = newValue
                                        }
                                    }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\"\(coordinator.settings.wakeWord.capitalized), \(mapping.phrase)\"")
                                        .font(.subheadline.weight(.semibold))
                                    Text("\(mapping.kind.rawValue): \(mapping.payload)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Button("Test") {
                                    coordinator.triggerCommandCentreAction("custom phrase \(mapping.normalizedPhrase)")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button(role: .destructive) {
                                    coordinator.settings.customVoiceMappings.removeAll { $0.id == mapping.id }
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(10)
                            .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
            .padding(8)
        } label: {
            Label("Custom Voice Commands", systemImage: "text.badge.plus")
                .font(.headline)
        }
    }

    private var payloadPlaceholder: String {
        switch newKind {
        case .openURL: return "Website URL (e.g. https://github.com)"
        case .openApp: return "Mac App Name (e.g. Spotify)"
        case .typeText: return "Text to type (e.g. Thanks, talk soon!)"
        case .builtIn: return ""
        }
    }

    private var canAddMapping: Bool {
        let phraseOk = !VoiceCommandParser.normalize(newPhrase).isEmpty
        if newKind == .builtIn { return phraseOk }
        return phraseOk && !newPayload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func addCustomMapping() {
        let cleanedPhrase = newPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload = (newKind == .builtIn) ? selectedBuiltIn.rawValue : newPayload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedPhrase.isEmpty, !payload.isEmpty else { return }

        let mapping = CustomVoiceMapping(
            phrase: cleanedPhrase,
            kind: newKind,
            payload: payload,
            isEnabled: true
        )
        coordinator.settings.customVoiceMappings.insert(mapping, at: 0)
        newPhrase = ""
        newPayload = ""
    }
}
