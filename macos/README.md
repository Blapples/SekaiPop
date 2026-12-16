# macOS Setup Guide for SekaiPop

Starter configuration files for running SekaiPop on macOS with `quickshell-macos`, `yabai`, and `skhd`.

## 1. Prerequisites

1. Build and install `quickshell-macos` (`qs`, `Quickshell.app`, and helper tools in `~/.local/bin`):
   ```sh
   git clone https://github.com/biennvops/quickshell-macos.git ~/Projects/quickshell-macos
   cd ~/Projects/quickshell-macos && ./install.sh
   ```
2. Install SekaiPop macOS dependencies and verify readiness:
   ```sh
   ./install-deps.sh
   ./check-deps.sh
   ./install.sh
   ```

## 2. Code Signing (`"Quickshell Dev"` Certificate)

macOS TCC permissions (Screen Recording, Accessibility, Full Disk Access, Location, Automation) are tied to the app's designated code-signing identity. Ad-hoc signatures break grants on every rebuild.

1. Open **Keychain Access** -> **Certificate Assistant** -> **Create a Certificate…**
2. Name: `Quickshell Dev`, Identity Type: `Self Signed Root`, Certificate Type: `Code Signing`.
3. Rebuild/sign `Quickshell.app` with:
   ```sh
   QS_CODESIGN_IDENTITY="Quickshell Dev" ~/Projects/quickshell-macos/bin/qs-bundle
   ```

## 3. Starter Configs (`LaunchAgent`, `yabai`, `skhd`)

### LaunchAgent (auto-start at login)
Launching via `launchd` anchors TCC permissions to `Quickshell.app` instead of your terminal:
```sh
mkdir -p ~/Library/LaunchAgents
sed "s|__HOME__|$HOME|g" macos/org.quickshell.sekaipop.plist > ~/Library/LaunchAgents/org.quickshell.sekaipop.plist
launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/org.quickshell.sekaipop.plist
```

### yabai & skhd
```sh
mkdir -p ~/.config/yabai ~/.config/skhd
cp macos/yabairc ~/.config/yabai/yabairc && chmod +x ~/.config/yabai/yabairc
cp macos/skhdrc ~/.config/skhd/skhdrc
yabai --start-service
skhd --start-service
```

## 4. macOS System Settings & Permissions

- **Hide native Menu Bar & Dock** (recommended so SekaiPop's bar and dock don't overlap):
  - **System Settings -> Control Center -> Automatically hide and show the menu bar -> Always** (or toggle in **Settings -> Aqua -> Menu bar & tray**).
  - **System Settings -> Desktop & Dock -> Automatically hide and show the Dock -> On**.
- **Privacy & Security TCC Grants** (for `Quickshell.app` and/or `qs`):
  - **Screen & System Audio Recording**: required for region screenshots, screen recording, and `ScreencopyView` previews.
  - **Accessibility**: required for `Cocoa.MediaKeys` hardware key interception, `Cocoa.Hotkeys`, and `menus` menu bar actions.
  - **Full Disk Access**: required for `qs-notify-bridge` to read macOS Notification Center (`group.com.apple.usernoted`).
  - **Location Services**: required by CoreWLAN to read unredacted Wi-Fi SSIDs and local weather.
  - **Automation -> System Events**: required for Dark Mode sync, logout, restart, and shut down actions.

## 5. Optional Privileged Helpers

- **Passwordless Low/High Power Mode (`qs-power-mode`)**:
  ```sh
  qs-power-mode --setup
  ```
- **Native macOS Orange/Green Privacy Dot Suppression (`qs-privacy-probe`, optional)**:
  Suppressing macOS's native orange/green privacy dots when using SekaiPop's privacy indicator requires `qs-privacy-probe` to be setuid root (note: `WindowServer` memory patching also requires SIP configuration and may break across macOS updates; without it, switch **Settings -> Bar -> Privacy indicator** to **macOS Native** or use hardware mic/camera state only):
  ```sh
  sudo chown root:wheel ~/Projects/quickshell-macos/bin/qs-privacy-probe
  sudo chmod u+s ~/Projects/quickshell-macos/bin/qs-privacy-probe
  ```
