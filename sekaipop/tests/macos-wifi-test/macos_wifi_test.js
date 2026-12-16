const fs = require("fs")
const path = require("path")
const assert = require("assert")
const { execFileSync } = require("child_process")

const root = path.join(__dirname, "../..")
const read = f => fs.readFileSync(path.join(root, f), "utf8")

// 1. Verify QuickSource.qml wires macOS Wi-Fi
const qs = read("services/QuickSource.qml")
assert.ok(/readonly property string wifiScript: Directories\.script\("macos\/wifi\.swift"\)/.test(qs), "QuickSource declares wifiScript")
assert.ok(/command: root\.isMac\s*\?\s*\["sh", root\.swiftRunner, root\.wifiScript, "power"/.test(qs), "wifiAction uses wifiScript via swiftRunner on macOS")
assert.ok(/readonly property string wifiListScript: root\.isMac\s*\?\s*\("sh '" \+ root\.swiftRunner \+ "' '" \+ root\.wifiScript \+ "' scan 2>\/dev\/null"\)/.test(qs), "wifiListScript uses wifiScript scan via swiftRunner on macOS")
assert.ok(/readonly property string wifiRescanScript: root\.isMac\s*\?\s*\("sh '" \+ root\.swiftRunner \+ "' '" \+ root\.wifiScript \+ "' scan --force 2>\/dev\/null"\)/.test(qs), "wifiRescanScript uses wifiScript scan --force via swiftRunner on macOS")
assert.ok(/command: root\.isMac\s*\?\s*\(root\.wifiConnectPassword !== ""\s*\?\s*\["sh", root\.swiftRunner, root\.wifiScript, "connect"/.test(qs), "wifiConnectAction uses wifiScript connect via swiftRunner on macOS")
assert.ok(/command: root\.isMac\s*\?\s*\["sh", root\.swiftRunner, root\.wifiScript, "disconnect"\]/.test(qs), "wifiDisconnectAction uses wifiScript disconnect via swiftRunner on macOS")
assert.ok(/ws=\$\(sh '" \+ root\.swiftRunner \+ "' '" \+ root\.wifiScript \+ "' status 2>\/dev\/null\)/.test(qs), "QuickSource poll script queries wifiScript status via swiftRunner on macOS")

// 2. Verify open-settings-app.sh handles Darwin
const oss = read("scripts/system/open-settings-app.sh")
assert.ok(/\[ "\$\(uname -s\)" = "Darwin" \] && exec open "x-apple\.systempreferences:com\.apple\.wifi-settings-extension"/.test(oss), "open-settings-app opens macOS Wi-Fi settings")
assert.ok(/\[ "\$\(uname -s\)" = "Darwin" \] && exec open "x-apple\.systempreferences:com\.apple\.BluetoothSettings"/.test(oss), "open-settings-app opens macOS Bluetooth settings")

// 3. Verify status-icons.sh handles Darwin
const si = read("scripts/system/status-icons.sh")
assert.ok(/if \[ "\$\(uname -s\)" = "Darwin" \]; then/.test(si), "status-icons.sh has Darwin branch")
assert.ok(/wifi_helper=".*\/wifi\.swift"/.test(si), "status-icons.sh references wifi.swift on Darwin")
assert.ok(/printf 'wifi=%s\\nssid=%s\\neth=%s\\nbt=%s\\nbtdev=%s\\n'/.test(si), "status-icons.sh formats outputs consistently")

// 4. Verify Extras.js handles Darwin Wi-Fi toggle
const ext = read("modules/common/functions/Extras.js")
assert.ok(/networksetup -setairportpower/.test(ext), "Extras.js toggles Wi-Fi via networksetup on Darwin")

// 5. Test native execution on macOS
if (process.platform === "darwin") {
    const wifiScript = path.join(root, "scripts/macos/wifi.swift")
    assert.ok(fs.existsSync(wifiScript), "wifi.swift exists")

    const runner = path.join(root, "scripts/macos/run-swift.sh")
    assert.ok(fs.existsSync(runner), "run-swift.sh exists")

    // Test status subcommand via run-swift.sh cached runner
    const statusOut = execFileSync("sh", [runner, wifiScript, "status"], { encoding: "utf8" })
    assert.ok(/^wifi=(enabled|disabled)$/m.test(statusOut), "wifi status reports wifi power")
    assert.ok(/^ssid=.*$/m.test(statusOut), "wifi status reports ssid key")
    assert.ok(/^interface=.*$/m.test(statusOut), "wifi status reports interface key")
    assert.ok(/^signal=\d+$/m.test(statusOut), "wifi status reports numeric signal")

    // Test scan output format compatibility with applyWifiList
    const scanOut = execFileSync(wifiScript, ["scan"], { encoding: "utf8" })
    const lines = scanOut.trim().split("\n").filter(l => l.length > 0)
    for (const line of lines) {
        const parts = line.split("|")
        assert.ok(parts.length >= 4, `line has at least 4 pipe-delimited fields: ${line}`)
        const signal = parseInt(parts[0], 10)
        assert.ok(!isNaN(signal) && signal >= 0 && signal <= 100, `valid signal percentage: ${parts[0]}`)
        assert.ok(parts[1] === "--" || parts[1].length > 0, `valid security string: ${parts[1]}`)
        assert.ok(parts[2] === "" || parts[2] === "*", `inuse is empty or asterisk: ${parts[2]}`)
        const ssid = parts.slice(3).join("|")
        assert.ok(ssid.length > 0, `ssid is non-empty: ${ssid}`)
    }

    // Test status-icons.sh execution on macOS
    const statusIconsScript = path.join(root, "scripts/system/status-icons.sh")
    const siOut = execFileSync("sh", [statusIconsScript], { encoding: "utf8" })
    assert.ok(/^wifi=(enabled|disabled)$/m.test(siOut), "status-icons.sh reports wifi state on macOS")
    assert.ok(/^ssid=.*$/m.test(siOut), "status-icons.sh reports ssid on macOS")
    assert.ok(/^eth=.*$/m.test(siOut), "status-icons.sh reports eth on macOS")
    assert.ok(/^bt=.*$/m.test(siOut), "status-icons.sh reports bt on macOS")
}

console.log("macos_wifi_test: all passed")
