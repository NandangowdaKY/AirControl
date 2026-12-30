import SwiftUI

@main
struct AirControlApp: App {
    @State private var coordinator = AirControlCoordinator()

    var body: some Scene {
        WindowGroup {
            ContentView(coordinator: coordinator)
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
            }
        }
    }
}
