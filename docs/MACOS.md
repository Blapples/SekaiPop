# SekaiPop on macOS (Aqua)

SekaiPop runs on macOS via [`quickshell-macos`](https://github.com/Blapples/quickshell-macos) and [`yabai`](https://github.com/koekeishiya/yabai), bridging Wayland/Hyprland shell expectations to native Cocoa/AppKit APIs.

## Setup & Turnkey Configs

1. Install Homebrew dependencies and Qt/tools:
   ```bash
   ./install-deps.sh
   ./check-deps.sh
   ./install.sh
   ```
   Or install directly with `curl -fsSL https://raw.githubusercontent.com/Blapples/SekaiPop/macos-support/get.sh | bash`.
2. See [`macos/README.md`](../macos/README.md) for turnkey starter configurations:
   - `macos/org.quickshell.sekaipop.plist` — `launchd` user agent for `qs-start`
   - `macos/yabairc` — `yabai` window-manager setup and bar space reservation (`external_bar`)
   - `macos/skhdrc` — `skhd` hotkey starter calling `qs ipc`

## Native Cocoa Integrations (`Quickshell.Cocoa.*`)

- **Aqua settings page**: Exposes macOS-specific controls including CoreText vs. Qt font rasterization, ColorSync display profiles, bar/dock outer gap (`aqua.padding`), and optional `yabai` animation/overview settings.
- **App icons (`AppIcons`)**: Reads app bundle icons via LaunchServices (`image://appicon/`) and supports macOS 26+ `SLSIconAppearanceConfiguration` appearance modes.
- **ColorSync profiles (`ColorProfile`)**: Switches display reference presets and ColorSync profiles from Aqua settings (see [DISPLAYS.md](DISPLAYS.md)).
- **Session lock (`SessionLock`) & Touch ID**: Uses `SACLockScreenImmediate` to lock the macOS session (`loginwindow`) and Unlock via OpenPAM/Touch ID in `LockContext` without replacing the macOS lock screen.
- **Audio visualizer (`AudioTap`)**: Captures system audio via `AudioHardwareCreateProcessTap` with vDSP FFT/onset analysis (no PipeWire/PulseAudio monitor needed).
- **Privacy indicator (`Privacy`)**: Observes CoreAudio and CoreMediaIO mic/camera activity and optionally reads `qs-privacy-bridge` / `qs-privacy-probe` indicator state.
  > [!WARNING]
  > `qs-privacy-probe` inspects `WindowServer` via `task_for_pid` and requires being installed setuid root alongside compatible SIP settings. On locked-down SIP configurations or unsupported macOS builds it is unavailable and the shell falls back to CoreAudio/CoreMediaIO monitoring.
- **Menu Bar / Dock**: `SystemStatus` exposes `NSRunningApplication` / tray metadata, CoreWLAN Wi-Fi, `SCDynamicStore`, and `IOBluetooth`; Dock window management (`minimize`/`deminimize`/`focus`) and `hyprctl clients -j` route through `yabai`.
- **Wallpapers & Theme**: `ThemeService` syncs macOS Dark/Light appearance via `osascript` and applies `matugen` colours to `kitty`, Discord, and `~/Library/Application Support` targets.

## TCC Permissions & Code Signing

macOS isolates screen capture, accessibility, input monitoring, and Bluetooth behind TCC prompts tied to the app bundle's signing identity (`Quickshell.app`).

- Sign `Quickshell.app` consistently with a stable local certificate (for example `"Quickshell Dev"` or an Apple Development identity — see [`macos/README.md`](../macos/README.md) and `quickshell-macos/PLATFORM.md`) so rebuilds do not invalidate Screen Recording, Accessibility, or Input Monitoring grants.
- Region screenshots and screen recordings require **Screen Recording** permission for `Quickshell.app` (and your terminal when running scripts manually).
- Global shortcuts (`CGEventTap`) and `skhd`/`yabai` bindings require **Accessibility** / **Input Monitoring**.

## Known Linux-Only Differences

The following Linux/Wayland features are hidden or adapted on macOS:

- **EasyEffects Equalizer & Anti-Flashbang**: Hidden on macOS (`PipeWire`/EasyEffects and Wayland shader hooks are Linux-only).
- **Per-app Audio Mixer**: macOS CoreAudio exposes default sink/source volume and mute (`Services.Pipewire` shim); per-app stream mixing requires a virtual HAL audio plugin and is not shimmed.
- **On-Screen Keyboard (`wtype`)**: Disabled on macOS (`ydotool` shim does not support `wtype` key/modifier flags); macOS System Settings Accessibility Keyboard is recommended instead.
- **Night Light**: Routed through `nightlight` (`hyprctl hyprsunset` shim) when installed.
