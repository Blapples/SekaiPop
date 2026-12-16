const fs = require("fs")
const path = require("path")
const assert = require("assert")

const root = path.join(__dirname, "../..")
const read = f => fs.readFileSync(path.join(root, f), "utf8")

// 1. Check SettingsService has aqua.colorProfile default
const ss = read("services/SettingsService.qml")
assert.ok(/"aqua\.colorProfile":\s*""/.test(ss), "SettingsService defines aqua.colorProfile default")

// 2. Check MacColorProfile.qml exists and implements IpcHandler target 'colorprofile'
const mcpPath = path.join(root, "modules/sekai/settings/MacColorProfile.qml")
assert.ok(fs.existsSync(mcpPath), "MacColorProfile.qml exists")
const mcpContent = read("modules/sekai/settings/MacColorProfile.qml")
assert.ok(/IpcHandler\s*\{[\s\S]*target:\s*"colorprofile"/.test(mcpContent), "MacColorProfile has IpcHandler for colorprofile")
assert.ok(/Cocoa\.ColorProfile\.activeProfile/.test(mcpContent), "MacColorProfile references activeProfile")
assert.ok(/Cocoa\.ColorProfile\.setProfile/.test(mcpContent), "MacColorProfile references setProfile")
assert.ok(/Cocoa\.ColorProfile\.resetProfile/.test(mcpContent), "MacColorProfile references resetProfile")

// 3. Check shell.qml conditionally loads MacColorProfile.qml on macOS
const shell = read("shell.qml")
assert.ok(/modules\/sekai\/settings\/MacColorProfile\.qml/.test(shell), "shell.qml loads MacColorProfile.qml")

// 4. Check SettingsPageAqua.qml exposes Display & color profiles section
const aqua = read("modules/sekai/settings/SettingsPageAqua.qml")
assert.ok(/title:\s*"Display & color profiles"/.test(aqua), "SettingsPageAqua has Display & color profiles section")
assert.ok(/Cocoa\.ColorProfile\.setProfile/.test(aqua), "SettingsPageAqua wires setProfile")
assert.ok(/Cocoa\.ColorProfile\.resetProfile/.test(aqua), "SettingsPageAqua wires resetProfile")

// 5. Check SectionCard.qml maps display & color profiles
const sc = read("modules/sekai/settings/SectionCard.qml")
assert.ok(/"display & color profiles"/.test(sc), "SectionCard maps display & color profiles icon")

console.log("macos-colorprofile-test: all passed")
