import SwiftUI

struct SettingsView: View {
    @Bindable var settings: UserSettings
    let permissions: PermissionProviding

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $settings.appearance) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Toggle("Show visible camera & microphone indicators", isOn: $settings.showActiveIndicators)
            }

            Section("Gesture & Pointer Defaults") {
                VStack(alignment: .leading) {
                    HStack {
                        Text("Pointer Speed")
                        Spacer()
                        Text(String(format: "%.2fx", settings.pointerSpeed))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.pointerSpeed, in: 0.4...2.5, step: 0.05)
                }

                VStack(alignment: .leading) {
                    HStack {
                        Text("Gesture Sensitivity")
                        Spacer()
                        Text("\(Int(settings.gestureSensitivity * 100))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.gestureSensitivity, in: 0.3...1.0, step: 0.05)
                }

                VStack(alignment: .leading) {
                    HStack {
                        Text("Scroll Speed")
                        Spacer()
                        Text(String(format: "%.2fx", settings.scrollSpeed))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.scrollSpeed, in: 0.5...3.0, step: 0.1)
                }
            }

            Section("Safety & Reliability Thresholds") {
                Stepper(
                    "Gesture Hold Time: \(settings.gestureHoldDurationMs) ms",
                    value: $settings.gestureHoldDurationMs,
                    in: 50...600,
                    step: 10
                )
                Stepper(
                    "Action Cooldown: \(settings.actionCooldownMs) ms",
                    value: $settings.actionCooldownMs,
                    in: 100...1500,
                    step: 50
                )
                Toggle("Require confirmation for sensitive actions", isOn: $settings.requireConfirmationForSensitive)
                Toggle("Prefer on-device speech processing", isOn: $settings.preferOnDeviceSpeech)
            }

            Section("Permissions") {
                ForEach(PermissionKind.allCases) { kind in
                    PermissionRow(kind: kind, permissions: permissions)
                }
            }

            Section {
                Button("Reset All Settings to Defaults", role: .destructive) {
                    settings.resetToDefaults()
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
    }
}
