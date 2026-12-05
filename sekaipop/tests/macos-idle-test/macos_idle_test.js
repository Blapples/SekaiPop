const fs = require("fs")
const path = require("path")
const assert = require("assert")
const { execFileSync, spawnSync } = require("child_process")

const root = path.join(__dirname, "../..")
const read = f => fs.readFileSync(path.join(root, f), "utf8")

let checks = 0
const ok = (cond, msg) => {
    assert.ok(cond, msg)
    checks++
}

// 1. Verify scripts/macos/idle.swift exists and implements status + watch
const idleSwiftPath = path.join(root, "scripts/macos/idle.swift")
ok(fs.existsSync(idleSwiftPath), "scripts/macos/idle.swift exists")
const idleSwift = read("scripts/macos/idle.swift")
ok(/HIDIdleTime/.test(idleSwift), "idle.swift reads IOHIDSystem HIDIdleTime")
ok(/IOPMCopyAssertionsByProcess/.test(idleSwift), "idle.swift reads IOKit power assertions")
ok(/PreventUserIdleDisplaySleep/.test(idleSwift), "idle.swift honours display sleep assertions (caffeinate / video)")
ok(/case "status":/.test(idleSwift) && /case "watch":/.test(idleSwift), "idle.swift supports status and watch")

// 2. Run idle.swift status and validate argument errors on macOS
if (process.platform === "darwin") {
    const out = execFileSync("/usr/bin/swift", [idleSwiftPath, "status"], { encoding: "utf8" })
    ok(/^displaysleep=-?\d+$/m.test(out), "idle.swift status reports displaysleep")
    ok(/^sleep=-?\d+$/m.test(out), "idle.swift status reports sleep")
    ok(/^idle=\d+$/m.test(out), "idle.swift status reports idle seconds")
    ok(/^displayInhibited=(true|false)$/m.test(out), "idle.swift status reports displayInhibited")
    ok(/^sleepInhibited=(true|false)$/m.test(out), "idle.swift status reports sleepInhibited")

    const bad = spawnSync("/usr/bin/swift", [idleSwiftPath, "watch", "bad"], { encoding: "utf8" })
    ok(bad.status === 2, "idle.swift rejects invalid watch arguments")
}

// 3. Verify IdleService.qml macOS path
const idleSvc = read("services/IdleService.qml")
ok(/readonly property bool isMac: Qt\.platform\.os === "osx"/.test(idleSvc), "IdleService detects macOS")
ok(/macIdleScript:\s*Directories\.script\("macos\/idle\.swift"\)/.test(idleSvc), "IdleService points to scripts/macos/idle.swift")
ok(/if \(root\.isMac\)[\s\S]*restartMacWatcher\(\)/.test(idleSvc), "IdleService write() uses macWatcher on macOS")
ok(/if \(root\.isMac \|\| root\.linking\)/.test(idleSvc), "IdleService link() is a no-op on macOS")
ok(/command: \["pmset", "displaysleepnow"\]/.test(idleSvc), "IdleService turns screen off with pmset displaysleepnow")
ok(/command: \["pmset", "sleepnow"\]/.test(idleSvc), "IdleService sleeps with pmset sleepnow")
ok(/event=lock[\s\S]*LockState\.lock\(\)/.test(idleSvc), "IdleService locks via LockState.lock() on event=lock")
ok(/event=sleep[\s\S]*sleepFromIdle\(\)/.test(idleSvc), "IdleService handles event=sleep with lock-then-sleep")

// 4. Verify SettingsPageGeneral.qml hides Linux-only hypridle UI on macOS
const general = read("modules/sekai/settings/SettingsPageGeneral.qml")
ok(/readonly property bool isMac: Qt\.platform\.os === "osx"/.test(general), "SettingsPageGeneral detects macOS")
ok(/visible: !page\.isMac && \(IdleService\.linked === "no" \|\| IdleService\.linked === "missing"\)/.test(general), "SettingsPageGeneral hides hypridle link action on macOS")
ok(/visible: !page\.isMac && IdleService\.linked === "yes" && !IdleService\.running/.test(general), "SettingsPageGeneral hides hypridle warning on macOS")
ok(/SettingChoice\s*\{\s*\n\s*visible: !page\.isMac\s*\n\s*label: "Sleep by"/.test(general), "SettingsPageGeneral hides Linux Suspend/Hibernate choice on macOS")
ok(/visible: page\.isMac[\s\S]*Lock-Screen-Settings\.extension/.test(general), "SettingsPageGeneral exposes macOS Lock Screen settings action")

// 5. Verify QuickSource.qml, PowerMenu.qml, session-logout.sh, and PowerBusyService.qml macOS support
const qs = read("services/QuickSource.qml")
ok(/id: sleepAction[\s\S]*?root\.isMac[\s\S]*?\["pmset", "sleepnow"\]/.test(qs), "QuickSource sleepAction uses pmset sleepnow on macOS")
ok(/id: powerOffAction[\s\S]*?root\.isMac[\s\S]*?"osascript"[\s\S]*?shut down/.test(qs), "QuickSource powerOffAction uses System Events on macOS")
ok(/id: rebootAction[\s\S]*?root\.isMac[\s\S]*?"osascript"[\s\S]*?restart/.test(qs), "QuickSource rebootAction uses System Events on macOS")
ok(/id: monitorAction[\s\S]*?root\.isMac[\s\S]*?\["open", "-a", "Activity Monitor"\]/.test(qs), "QuickSource monitorAction opens Activity Monitor on macOS")

const pm = read("modules/sekai/quickPanel/PowerMenu.qml")
ok(/readonly property bool isMac: Qt\.platform\.os === "osx"/.test(pm), "PowerMenu detects macOS")
ok(/if \(!root\.isMac\)\s*\{[\s\S]*?hibernate[\s\S]*?firmware/.test(pm), "PowerMenu omits Hibernate and Reboot to firmware on macOS")

const logout = read("scripts/system/session-logout.sh")
ok(/uname -s.*=.*"Darwin"[\s\S]*osascript[\s\S]*log out/.test(logout), "session-logout.sh handles macOS logout")

const busy = read("services/PowerBusyService.qml")
ok(/"brew"/.test(busy) && /"softwareupdate"/.test(busy), "PowerBusyService includes macOS package tools")

// 5b. Verify Extras.js + ExtrasSource.qml omit Hibernate / Reboot to firmware on macOS
const extrasJs = read("modules/common/functions/Extras.js")
const extrasCleaned = extrasJs.replace(/^\.pragma library\s*\n/, "").replace(/^\.import [^\n]+\n/, "")
const extrasMod = {}
new Function("exports", extrasCleaned + "\nexports.matchActions = matchActions; exports.ACTIONS = ACTIONS;")(extrasMod)
ok(extrasMod.matchActions("hibernate").some(m => m.action.id === "hibernate"), "Extras.matchActions includes hibernate on Linux")
ok(extrasMod.matchActions("firmware").some(m => m.action.id === "firmware"), "Extras.matchActions includes firmware on Linux")
ok(extrasMod.matchActions("hibernate", { isMac: true }).length === 0, "Extras.matchActions omits hibernate on macOS")
ok(extrasMod.matchActions("firmware", { isMac: true }).length === 0, "Extras.matchActions omits firmware on macOS")
ok(extrasMod.matchActions("reboot", { isMac: true }).some(m => m.action.id === "reboot" && Array.isArray(m.action.macArgv)), "Extras.matchActions keeps reboot with macArgv on macOS")
ok(extrasMod.matchActions("sleep", { isMac: true }).some(m => m.action.id === "sleep" && m.action.macArgv[0] === "pmset"), "Extras.matchActions keeps sleep with pmset on macOS")

const extrasSvc = read("services/ExtrasSource.qml")
ok(/X\.matchActions\(root\.query,\s*\{\s*isMac:\s*root\.isMac\s*\}\)/.test(extrasSvc), "ExtrasSource passes isMac to X.matchActions")
ok(/root\.isMac && a\.macArgv/.test(extrasSvc), "ExtrasSource runs a.macArgv on macOS")

// 6. Verify bracket balance in modified QML files
for (const f of [
    "services/IdleService.qml",
    "modules/sekai/settings/SettingsPageGeneral.qml",
    "services/QuickSource.qml",
    "services/ExtrasSource.qml",
    "modules/sekai/lock/LockContext.qml",
    "modules/sekai/quickPanel/PowerMenu.qml",
    "services/PowerBusyService.qml"
]) {
    const src = read(f)
    const strip = src
        .replace(/"(?:[^"\\\n]|\\.)*"/g, '""')
        .replace(/'(?:[^'\\\n]|\\.)*'/g, "''")
        .replace(/\/\/[^\n]*/g, "")
    for (const [a, b] of [["{", "}"], ["(", ")"], ["[", "]"]]) {
        ok(strip.split(a).length === strip.split(b).length, f + ": " + a + b + " balance")
    }
}

console.log(`macos-idle: ${checks} checks passed`)
