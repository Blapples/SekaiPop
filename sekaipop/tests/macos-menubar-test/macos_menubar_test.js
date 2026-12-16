const fs = require("fs")
const path = require("path")
const assert = require("assert")
const { execFileSync } = require("child_process")

const root = path.join(__dirname, "../..")
const read = f => fs.readFileSync(path.join(root, f), "utf8")

// 1. Verify TraySource.qml contains macOS menubar and tray wiring
const ts = read("services/TraySource.qml")
assert.ok(/readonly property bool isMac: Qt\.platform\.os === "osx"/.test(ts), "TraySource detects macOS")
assert.ok(/readonly property string menubarScript: Directories\.script\("macos\/menubar\.swift"\)/.test(ts), "TraySource declares menubarScript")
assert.ok(/readonly property var items: isMac \? macItems : SystemTray\.items\.values/.test(ts), "TraySource uses macItems on macOS")
assert.ok(/signal menuBarPeekRequested\(\)/.test(ts), "TraySource declares menuBarPeekRequested signal")
assert.ok(/function peekMenuBar\(\)/.test(ts), "TraySource has peekMenuBar method")
assert.ok(/function toggleAutohide\(\)/.test(ts), "TraySource has toggleAutohide method")
assert.ok(/function openControlCenter\(\)/.test(ts), "TraySource has openControlCenter method")
assert.ok(/function parseMacItems\(jsonText\)/.test(ts), "TraySource implements parseMacItems")

// 2. Verify Bar.qml contains menu bar peeking and layer management
const bar = read("modules/sekai/bar/Bar.qml")
assert.ok(/property bool menuBarPeeking: false/.test(bar), "Bar.qml declares menuBarPeeking")
assert.ok(/function onMenuBarPeekRequested\(\)/.test(bar), "Bar.qml handles onMenuBarPeekRequested")
assert.ok(/margins\.top: \(Qt\.platform\.os === "osx" && win\.barPosition === "top" && win\.menuBarPeeking\) \? 36 : 0/.test(bar), "Bar.qml margins.top reveals macOS menu bar on peek")
assert.ok(/WlrLayershell\.layer: \(Qt\.platform\.os === "osx" && win\.barPosition === "top" && win\.menuBarPeeking\)\s*\?\s*WlrLayer\.Bottom\s*:\s*WlrLayer\.Top/.test(bar), "Bar.qml drops layer below macOS menu bar on peek")

// 3. Verify TrayPopups.qml and TrayMenu.qml support fallback item.entries
const tp = read("modules/sekai/bar/TrayPopups.qml")
const tm = read("modules/sekai/bar/TrayMenu.qml")
assert.ok(/menuItem && menuItem\.entries/.test(tp), "TrayPopups reads menuItem.entries")
assert.ok(/entries:\s*root\.activeMenuOpener\.children/.test(tp), "TrayPopups binds activeMenuOpener.children")
assert.ok(/fallbackEntries:\s*\(root\.menuItem && root\.menuItem\.entries\)\s*\?\s*root\.menuItem\.entries\s*:\s*null/.test(tp), "TrayPopups passes menuItem.entries fallback")
assert.ok(/root\.fallbackEntries \|\| root\.entries/.test(tm), "TrayMenu falls back to fallbackEntries")
assert.ok(/if \(entry && entry\.triggered\)\s*entry\.triggered\(\)/.test(tp), "TrayPopups triggers entry actions")

// 4. Verify Aqua settings page & SettingsService
const aqua = read("modules/sekai/settings/SettingsPageAqua.qml")
assert.ok(/title: "Menu bar & tray"/.test(aqua), "SettingsPageAqua has Menu bar & tray section")
assert.ok(/aqua\.menuBarAutoHide/.test(aqua), "SettingsPageAqua binds aqua.menuBarAutoHide")

const ss = read("services/SettingsService.qml")
assert.ok(/"aqua\.menuBarAutoHide": false/.test(ss), "SettingsService declares aqua.menuBarAutoHide default")

// 5. Test native execution on macOS
if (process.platform === "darwin") {
    const script = path.join(root, "scripts/macos/menubar.swift")
    assert.ok(fs.existsSync(script), "menubar.swift exists")

    // Test menubar.swift list
    const listOut = execFileSync("/usr/bin/swift", [script, "list"], { encoding: "utf8" })
    const items = JSON.parse(listOut.trim())
    assert.ok(Array.isArray(items), "menubar.swift list outputs JSON array")
    assert.ok(items.length > 0, "menubar.swift finds at least one item")

    const peek = items.find(i => i.id === "com.apple.menubar.peek")
    assert.ok(peek, "menubar.swift includes com.apple.menubar.peek")
    assert.strictEqual(peek.policy, "system")

    const cc = items.find(i => i.id === "com.apple.controlcenter")
    assert.ok(cc, "menubar.swift includes com.apple.controlcenter")

    for (const item of items) {
        assert.ok(item.id, "item has id")
        assert.ok(item.title, "item has title")
        assert.ok(item.icon, "item has icon")
        assert.ok(typeof item.pid === "number", "item has pid number")
    }

    // Test extraIds parameter
    const extraOut = execFileSync("/usr/bin/swift", [script, "list", "com.apple.Safari,test.fake.app"], { encoding: "utf8" })
    const extraItems = JSON.parse(extraOut.trim())
    assert.ok(Array.isArray(extraItems), "list with extraIds outputs JSON array")

    // Test autohide command
    const autoOut = execFileSync("/usr/bin/swift", [script, "autohide", "get"], { encoding: "utf8" })
    assert.ok(/^autohide=(true|false)$/m.test(autoOut.trim()), "autohide reports true or false")
}

console.log("macos_menubar_test: all passed")
