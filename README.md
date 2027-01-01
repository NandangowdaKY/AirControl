# AirControl

**Hands-free macOS desktop control using only your Mac's built-in webcam and microphone.**

AirControl is a native, local-first macOS SwiftUI application that combines real-time Apple Vision hand-gesture tracking with Apple Speech voice command control. No external sensors, dongles, or cloud backends are required.

---

## Key Features

- **Hand Gesture Control (Webcam + Apple Vision):**
  - Calibrated, smoothed Core Graphics cursor tracking inside an adjustable active zone
  - Deliberate thumb + index pinch (Left Click) and thumb + middle pinch (Right Click)
  - Pinch-and-hold **Drag & Drop** for moving windows and files
  - Two-finger vertical scrolling
- **Voice Control (Microphone + Apple Speech):**
  - Customisable wake word (default: **Nexus**) with a floating non-activating status bar
  - Open and close installed macOS apps, Chrome Web Apps, and web destinations
  - Foreground app navigation (`scroll up/down`, `copy`, `paste`, `undo`, `new tab`, `mission control`, `zoom in/out`, `play/pause`, `volume up/down`, `take screenshot`)
  - Hands-free Unicode **Voice Dictation** (`"Nexus, type <text>"` / `"Nexus, dictate <text>"`) without overwriting your clipboard
- **Unified Command Centre & Safety:**
  - Live switching between **Gesture Only**, **Voice Only**, and **Combined (Gesture + Voice)** modes
  - Configurable cross-channel conflict resolution (**Voice Priority**, **Gesture Priority**, **First Input Wins**) and cooldown windows
  - Sensitive-action confirmation banner with hands-free `"confirm"` / `"cancel"` support
  - Global **Emergency Stop** (`Cmd + Shift + .`) and native macOS Menu Bar quick controls
- **Personal Customisation & Onboarding:**
  - Create custom voice commands to open URLs, launch apps, insert text snippets, or trigger built-in actions
  - Remap thumb + index and thumb + middle pinch gestures
  - 4-step Onboarding & Calibration Wizard, searchable History, and built-in Help & live permission diagnostics

---

## Architecture

AirControl enforces a strict separation between input recognition and system execution:

```text
GestureEngine (AVFoundation + Vision) ──┐
                                        ├──► CommandEngine ──► ActionEngine / MacActionProvider
VoiceEngine (AVAudioEngine + Speech) ───┘    (Mode, Cooldowns,   (Core Graphics, NSWorkspace,
                                              Conflict Policy,    Accessibility APIs)
                                              Confirmation)
```

Input recognisers never execute macOS actions directly. Every recognised gesture or voice phrase passes through `CommandEngine` for allow-list validation, conflict arbitration, and safety confirmation before execution.

---

## Requirements

- **macOS 15.0** or later (Apple Silicon or Intel Mac — Universal Binary)
- Built-in webcam and microphone
- **To build from source:** Xcode 16+ / Xcode 26+ (Swift 6)

---

## Installation

### Option 1: Download Pre-Built Release (`.dmg`)
1. Download the latest `AirControl-1.0.0-Universal.dmg` from the **Releases** page.
2. Open the `.dmg` and drag **AirControl.app** into your **Applications** folder.
3. Because this open-source build is not Apple-notarized, macOS Gatekeeper may ask for confirmation on first launch:
   - Right-click **AirControl.app** in Applications → **Open**, or go to **System Settings → Privacy & Security** and click **Open Anyway**.

### Option 2: Build from Source in Xcode
1. Clone this repository:
   ```bash
   git clone https://github.com/NandangowdaKY/AirControl.git
   cd AirControl
   ```
2. Open `AirControl.xcodeproj` in Xcode.
3. Select the **AirControl** scheme and your personal development team under **Signing & Capabilities**.
4. Press **`Cmd + U`** to run all **37 unit tests**.
5. Press **`Cmd + R`** to build and run AirControl.

---

## Required macOS Permissions

AirControl guides you through granting all four permissions during first-launch onboarding and in **Settings / Help**:

| Permission | Purpose |
| :--- | :--- |
| **Camera** | Real-time hand landmark tracking via Apple Vision |
| **Microphone** | Live audio capture for voice commands |
| **Speech Recognition** | On-device / Apple Speech transcription |
| **Accessibility** | Moving the cursor, clicking, scrolling, dictation, and keyboard shortcuts |

---

## Building a Universal `.dmg` Release

Run the included packaging script from the repository root:

```bash
bash scripts/build_release_dmg.sh
```

This compiles a Universal Binary (`arm64` + `x86_64`) Release build, verifies both architectures via `lipo`, and outputs `dist/AirControl-1.0.0-Universal.dmg`.

---

## License

Released under the [MIT License](LICENSE).
