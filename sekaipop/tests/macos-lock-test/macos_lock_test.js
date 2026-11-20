const fs = require("fs")
const path = require("path")
const assert = require("assert")
const { execFileSync } = require("child_process")

const root = path.join(__dirname, "../..")
const read = f => fs.readFileSync(path.join(root, f), "utf8")

// 1. Verify scripts/macos/lock.swift exists and has lock, status, watch subcommands
const lockSwiftPath = path.join(root, "scripts/macos/lock.swift")
assert.ok(fs.existsSync(lockSwiftPath), "scripts/macos/lock.swift exists")
const lockSwiftContent = read("scripts/macos/lock.swift")
assert.ok(/SACLockScreenImmediate/.test(lockSwiftContent), "lock.swift references SACLockScreenImmediate")
assert.ok(/CGSessionCopyCurrentDictionary/.test(lockSwiftContent), "lock.swift checks session lock status")
assert.ok(/com\.apple\.screenIsLocked/.test(lockSwiftContent), "lock.swift observes com.apple.screenIsLocked")
assert.ok(/com\.apple\.screenIsUnlocked/.test(lockSwiftContent), "lock.swift observes com.apple.screenIsUnlocked")

// 2. Test lock.swift execution on macOS
if (process.platform === "darwin") {
    const statusOut = execFileSync("/usr/bin/swift", [lockSwiftPath, "status"], { encoding: "utf8" })
    assert.ok(/^locked=(true|false)$/m.test(statusOut), "lock.swift reports lock status")
}

// 3. Verify Lockscreen.qml contains macOS lock watcher, transparent surface, and macLockWidgets
const ls = read("modules/sekai/lock/Lockscreen.qml")
assert.ok(/readonly property bool isMac: Qt\.platform\.os === "osx"/.test(ls), "Lockscreen detects macOS")
assert.ok(/readonly property string lockScript: Directories\.script\("macos\/lock\.swift"\)/.test(ls), "Lockscreen declares lockScript")
assert.ok(/id:\s*macLockWatcher/.test(ls), "Lockscreen declares macLockWatcher")
assert.ok(/running:\s*!root\.isMac/.test(ls), "Lockscreen disables logindWatcher on macOS")
assert.ok(/LockState\.onMacScreenLocked\(\)/.test(ls), "macLockWatcher relays screen locked event")
assert.ok(/LockState\.onMacScreenUnlocked\(\)/.test(ls), "macLockWatcher relays screen unlocked event")
assert.ok(/root\.isMac \? "transparent" : LockPalette\.cBorder/.test(ls), "Lockscreen surface is transparent on macOS")
assert.ok(/id:\s*macLockWidgets/.test(ls), "Lockscreen defines macLockWidgets component")

// 4. Verify LockWidgetsMac.qml exists and renders clock, battery and lyrics
const macWidgetsPath = path.join(root, "modules/sekai/lock/LockWidgetsMac.qml")
assert.ok(fs.existsSync(macWidgetsPath), "LockWidgetsMac.qml exists")
const lwm = read("modules/sekai/lock/LockWidgetsMac.qml")
assert.ok(/SystemClock/.test(lwm), "LockWidgetsMac has clock")
assert.ok(/BatterySource/.test(lwm), "LockWidgetsMac has battery")
assert.ok(/LockLyrics/.test(lwm), "LockWidgetsMac has lyrics")

// 5. Verify LockState.qml contains macOS lock state hand-off and triggers native lock
const state = read("services/LockState.qml")
assert.ok(/readonly property bool isMac: Qt\.platform\.os === "osx"/.test(state), "LockState detects macOS")
assert.ok(/readonly property string lockScript: Directories\.script\("macos\/lock\.swift"\)/.test(state), "LockState declares lockScript")
assert.ok(/function onMacScreenLocked\(\)/.test(state), "LockState handles onMacScreenLocked")
assert.ok(/function onMacScreenUnlocked\(\)/.test(state), "LockState handles onMacScreenUnlocked")
assert.ok(/if \(root\.isMac\)\s*\n?\s*Quickshell\.execDetached/.test(state), "LockState engage triggers native lock on macOS")

// 5. Verify LockContext.qml uses screensaver PAM on macOS and loginctl for power actions
const ctx = read("modules/sekai/lock/LockContext.qml")
assert.ok(/pamService:\s*root\.isMac \? "screensaver" : "login"/.test(ctx), "LockContext uses screensaver PAM on macOS")
assert.ok(/command:\s*root\.isMac \? \["loginctl", "reboot"\]/.test(ctx), "LockContext reboot uses loginctl on macOS")
assert.ok(/command:\s*root\.isMac \? \["loginctl", "poweroff"\]/.test(ctx), "LockContext poweroff uses loginctl on macOS")
assert.ok(/command:\s*root\.isMac \? \["loginctl", "suspend"\]/.test(ctx), "LockContext suspend uses loginctl on macOS")

// 6. Verify SettingsPageAqua.qml includes the Screen lock & security section
const aqua = read("modules/sekai/settings/SettingsPageAqua.qml")
assert.ok(/title:\s*"Screen lock & security"/.test(aqua), "SettingsPageAqua has Screen lock & security section")
assert.ok(/LockState\.lock\(\)/.test(aqua), "SettingsPageAqua provides lock screen action")

console.log("macos_lock_test: all passed")
