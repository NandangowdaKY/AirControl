import SwiftUI
import AppKit
import Observation

enum NexusBarPhase: Equatable, Sendable {
    case hidden
    case listening
    case executed
    case feedbackError
}

@MainActor
@Observable
final class NexusBarState {
    var phase: NexusBarPhase = .hidden
    var wakeWord: String = "Nexus"
    var displayText: String = "Listening…"
    var audioLevel: Float = 0.0

    var isVisible: Bool {
        phase != .hidden
    }

    func showListening(wakeWord: String, partialCommand: String) {
        self.wakeWord = wakeWord.capitalized
        self.phase = .listening
        let trimmed = partialCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        self.displayText = trimmed.isEmpty ? "Listening…" : trimmed
    }

    func showExecuted(actionName: String) {
        self.phase = .executed
        self.displayText = actionName
    }

    func showError(message: String) {
        self.phase = .feedbackError
        self.displayText = message
    }

    func hide() {
        self.phase = .hidden
        self.audioLevel = 0.0
    }
}

struct NexusActivationBarView: View {
    var state: NexusBarState

    @State private var glowRotation: Double = 0

    var body: some View {
        HStack(spacing: 12) {
            // Animated Siri-style glowing orb + waveform
            ZStack {
                Circle()
                    .fill(
                        AngularGradient(
                            colors: orbColors,
                            center: .center,
                            angle: .degrees(glowRotation)
                        )
                    )
                    .frame(width: 30, height: 30)
                    .blur(radius: 3)
                    .opacity(0.85)

                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 24, height: 24)
                    .overlay(
                        Image(systemName: statusIcon)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(iconColor)
                    )
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(state.wakeWord)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.8)

                Text(state.displayText)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 8)

            // Live 5-bar Siri-style audio level visualizer
            if state.phase == .listening {
                HStack(spacing: 3) {
                    ForEach(0..<5, id: \.self) { index in
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [.cyan, .blue, .purple],
                                    startPoint: .bottom,
                                    endPoint: .top
                                )
                            )
                            .frame(width: 3, height: barHeight(for: index))
                            .animation(.easeOut(duration: 0.08), value: state.audioLevel)
                    }
                }
                .frame(height: 22)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(width: 340, height: 54)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(
                    AngularGradient(
                        colors: borderColors,
                        center: .center,
                        angle: .degrees(glowRotation)
                    ),
                    lineWidth: 2.0
                )
        )
        .shadow(color: shadowColor.opacity(0.45), radius: 14, x: 0, y: 6)
        .padding(14)
        .onAppear {
            withAnimation(.linear(duration: 3.0).repeatForever(autoreverses: false)) {
                glowRotation = 360
            }
        }
    }

    private func barHeight(for index: Int) -> CGFloat {
        let weights: [CGFloat] = [0.45, 0.85, 1.0, 0.78, 0.50]
        let level = CGFloat(max(state.audioLevel, 0.12))
        let base: CGFloat = 5
        let dynamic = level * 17 * weights[index]
        return min(max(base + dynamic, 5), 22)
    }

    private var orbColors: [Color] {
        switch state.phase {
        case .listening, .hidden:
            return [.cyan, .blue, .purple, .pink, .cyan]
        case .executed:
            return [.green, .mint, .cyan, .green]
        case .feedbackError:
            return [.orange, .red, .pink, .orange]
        }
    }

    private var borderColors: [Color] {
        switch state.phase {
        case .listening, .hidden:
            return [.cyan.opacity(0.9), .blue.opacity(0.9), .purple.opacity(0.9), .pink.opacity(0.85), .cyan.opacity(0.9)]
        case .executed:
            return [.green.opacity(0.95), .mint.opacity(0.9), .green.opacity(0.95)]
        case .feedbackError:
            return [.orange.opacity(0.95), .red.opacity(0.9), .orange.opacity(0.95)]
        }
    }

    private var statusIcon: String {
        switch state.phase {
        case .listening, .hidden: return "waveform"
        case .executed: return "checkmark"
        case .feedbackError: return "exclamationmark"
        }
    }

    private var iconColor: Color {
        switch state.phase {
        case .listening, .hidden: return .cyan
        case .executed: return .green
        case .feedbackError: return .orange
        }
    }

    private var shadowColor: Color {
        switch state.phase {
        case .listening, .hidden: return .blue
        case .executed: return .green
        case .feedbackError: return .orange
        }
    }
}

/// Manages a floating, non-activating macOS HUD panel that stays above all apps
/// (including full-screen spaces) without stealing keyboard/mouse focus.
@MainActor
final class NexusOverlayController {
    let state = NexusBarState()

    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?
    private let isRunningUnitTests: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    func showListening(wakeWord: String, partialCommand: String) {
        dismissTask?.cancel()
        state.showListening(wakeWord: wakeWord, partialCommand: partialCommand)
        presentPanelIfNeeded()

        // Auto-hide after 4 seconds if user only said "Nexus" and stopped talking
        scheduleDismiss(afterSeconds: 4.0)
    }

    func showExecuted(actionName: String) {
        dismissTask?.cancel()
        state.showExecuted(actionName: actionName)
        presentPanelIfNeeded()
        scheduleDismiss(afterSeconds: 1.4)
    }

    func showError(message: String) {
        dismissTask?.cancel()
        state.showError(message: message)
        presentPanelIfNeeded()
        scheduleDismiss(afterSeconds: 1.9)
    }

    func updateAudioLevel(_ level: Float) {
        guard state.isVisible else { return }
        state.audioLevel = level
    }

    func hideImmediately() {
        dismissTask?.cancel()
        state.hide()
        panel?.orderOut(nil)
    }

    private func scheduleDismiss(afterSeconds delay: Double) {
        dismissTask?.cancel()
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.hideImmediately()
        }
    }

    private func presentPanelIfNeeded() {
        guard !isRunningUnitTests else { return }

        if panel == nil {
            let panelSize = NSSize(width: 368, height: 82)
            let created = NSPanel(
                contentRect: NSRect(origin: .zero, size: panelSize),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.isFloatingPanel = true
            created.level = .statusBar
            created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            created.backgroundColor = .clear
            created.isOpaque = false
            created.hasShadow = false
            created.ignoresMouseEvents = true
            created.hidesOnDeactivate = false
            created.contentView = NSHostingView(rootView: NexusActivationBarView(state: state))
            panel = created
        }

        guard let panel else { return }
        positionTopCenter(panel)
        panel.orderFrontRegardless()
    }

    private func positionTopCenter(_ panel: NSPanel) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let visibleFrame = screen?.visibleFrame else { return }
        let x = visibleFrame.midX - (panel.frame.width / 2.0)
        let y = visibleFrame.maxY - panel.frame.height - 10.0
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}
