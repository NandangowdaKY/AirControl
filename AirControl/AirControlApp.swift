import SwiftUI
import AppKit

@main
struct AirControlApp: App {
    @State private var coordinator = AirControlCoordinator()
    @State private var showingOnboarding = false

    var body: some Scene {
        WindowGroup {
            ContentView(coordinator: coordinator, showingOnboarding: $showingOnboarding)
                .preferredColorScheme(coordinator.settings.preferredColorScheme)
        }
        .commands {
            CommandMenu("AirControl") {
                Button("Start / Resume Control") {
                    Task {
                        if coordinator.state == .paused {
                            await coordinator.resume()
                        } else {
                            await coordinator.start()
                        }
                    }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Button("Pause Control") {
                    coordinator.pause()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(coordinator.state != .active)

                Divider()

                Button("Emergency Stop") {
                    coordinator.emergencyStop()
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])

                Divider()

                Button("Show Setup & Calibration Guide…") {
                    showingOnboarding = true
                }
            }
        }

        MenuBarExtra {
            Text("AirControl — \(coordinator.state.label)")
                .font(.headline)

            Divider()

            if coordinator.state == .active {
                Button("Pause Control") {
                    coordinator.pause()
                }
            } else if coordinator.state == .paused {
                Button("Resume Control") {
                    Task { await coordinator.resume() }
                }
            } else {
                Button("Start (\(coordinator.settings.activeMode.rawValue))") {
                    Task { await coordinator.start() }
                }
            }

            Menu("Switch Input Mode") {
                ForEach(InputMode.allCases) { mode in
                    Button {
                        Task { await coordinator.switchMode(to: mode) }
                    } label: {
                        if coordinator.settings.activeMode == mode {
                            Label(mode.rawValue, systemImage: "checkmark")
                        } else {
                            Text(mode.rawValue)
                        }
                    }
                }
            }

            Divider()

            Button("Open AirControl Window") {
                NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
                NSApp.activate(ignoringOtherApps: true)
                for window in NSApp.windows where window.canBecomeMain {
                    window.deminiaturize(nil)
                    window.makeKeyAndOrderFront(nil)
                }
            }

            Button("Emergency Stop (⌘⇧.)") {
                coordinator.emergencyStop()
            }

            Divider()

            Button("Quit AirControl") {
                coordinator.stop()
                NSApp.terminate(nil)
            }
        } label: {
            Image(systemName: coordinator.state == .active ? "hand.raised.fill" : "hand.raised")
        }
    }
}
