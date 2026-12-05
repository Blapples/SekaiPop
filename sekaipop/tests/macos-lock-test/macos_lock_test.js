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

// 3. Verify Lockscreen.qml contains macOS lock controller loader and disables logindWatcher on macOS
const ls = read("modules/sekai/lock/Lockscreen.qml")
assert.ok(/readonly property bool isMac: Qt\.platform\.os === "osx"/.test(ls), "Lockscreen detects macOS")
assert.ok(/id:\s*macLockController/.test(ls), "Lockscreen declares macLockController")
assert.ok(/running:\s*!root\.isMac/.test(ls), "Lockscreen disables logindWatcher on macOS")
assert.ok(/LockHost\s*\{/.test(ls), "Lockscreen hosts LockHost directly")

// 4. Verify LockRing.qml uses Top layer on macOS to separate desktop ring from lock space
const lr = read("modules/sekai/lock/LockRing.qml")
assert.ok(/WlrLayershell\.layer:\s*Qt\.platform\.os === "osx" \? WlrLayer\.Top : WlrLayer\.Overlay/.test(lr), "LockRing uses Top layer on macOS")

// 5. Verify LockState.qml contains macOS lock state hand-off and triggers native lock
const state = read("services/LockState.qml")
assert.ok(/readonly property bool isMac: Qt\.platform\.os === "osx"/.test(state), "LockState detects macOS")
assert.ok(/signal requestNativeLock\(\)/.test(state), "LockState declares requestNativeLock signal")
assert.ok(/function onMacScreenLocked\(\)/.test(state), "LockState handles onMacScreenLocked")
assert.ok(/function onMacScreenUnlocked\(\)/.test(state), "LockState handles onMacScreenUnlocked")
assert.ok(/root\.requestNativeLock\(\)/.test(state), "LockState engage triggers native lock on macOS")

// 5. Verify LockContext.qml uses screensaver PAM and macOS power actions on macOS
const ctx = read("modules/sekai/lock/LockContext.qml")
assert.ok(/pamService:\s*root\.isMac \? "screensaver" : "login"/.test(ctx), "LockContext uses screensaver PAM on macOS")
assert.ok(/id:\s*rebootAction[\s\S]*?root\.isMac[\s\S]*?"osascript"[\s\S]*?restart/.test(ctx), "LockContext reboot uses System Events on macOS")
assert.ok(/id:\s*powerOffAction[\s\S]*?root\.isMac[\s\S]*?"osascript"[\s\S]*?shut down/.test(ctx), "LockContext poweroff uses System Events on macOS")
assert.ok(/id:\s*sleepAction[\s\S]*?root\.isMac[\s\S]*?\["pmset", "sleepnow"\]/.test(ctx), "LockContext sleep uses pmset sleepnow on macOS")

// 6. Verify SettingsPageAqua.qml includes the Screen lock & security section
const aqua = read("modules/sekai/settings/SettingsPageAqua.qml")
assert.ok(/title:\s*"Screen lock & security"/.test(aqua), "SettingsPageAqua has Screen lock & security section")
assert.ok(/LockState\.lock\(\)/.test(aqua), "SettingsPageAqua provides lock screen action")

console.log("macos_lock_test: all passed")
