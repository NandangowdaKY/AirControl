# AirControl — Phase 7 Final Verification Checklist

## 1. Automated Unit Tests
- [ ] Run **`Cmd + U`** in Xcode and confirm all **37 / 37** unit tests pass with 0 failures.

## 2. Gesture Control & Calibration
- [ ] Start **Gesture Only** mode and verify smooth cursor movement inside the cyan calibration zone.
- [ ] Test **Left Click** (thumb + index), **Right Click** (thumb + middle), **Two-Finger Scroll**, and **Pinch & Hold Drag**.
- [ ] Test in normal room lighting and dimmer lighting; verify no accidental clicks when resting hand.

## 3. Voice Control & Dictation
- [ ] Start **Voice Only** mode and verify the floating wake-word activation bar appears cleanly.
- [ ] Test opening and closing apps (`"Nexus, open Safari"`, `"Nexus, close Safari"`).
- [ ] Test foreground navigation (`"Nexus, scroll down"`, `"Nexus, volume up"`, `"Nexus, take screenshot"`).
- [ ] Test hands-free typing (`"Nexus, type hello from AirControl"`) inside Notes or a text field.

## 4. Combined Mode, Safety & Customisation
- [ ] Switch to **Combined (Gesture + Voice)** mode while running and verify simultaneous tracking + listening.
- [ ] Verify conflict arbitration counters increment cleanly in **Command Centre**.
- [ ] Trigger **Test Sensitive Delete** and verify confirmation banner + `"Nexus, confirm"` / `"Nexus, cancel"`.
- [ ] Add a custom voice command in **Customisation**, test it live, and confirm persistence after relaunch.
- [ ] Verify **Emergency Stop (`Cmd + Shift + .`)** immediately halts camera & microphone from any app.

## 5. Interface, Menu Bar & Packaging
- [ ] Verify all 8 sidebar sections render cleanly at both default and full-screen sizes.
- [ ] Verify the macOS Menu Bar icon controls Start/Pause, Input Mode, and Emergency Stop.
- [ ] Run `bash scripts/build_release_dmg.sh`, mount `dist/AirControl-1.0.0-Universal.dmg`, and launch the packaged app.
