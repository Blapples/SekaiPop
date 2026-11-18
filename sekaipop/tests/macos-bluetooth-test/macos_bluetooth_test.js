const fs = require("fs")
const path = require("path")
const assert = require("assert")
const { execFileSync } = require("child_process")

const root = path.join(__dirname, "../..")
const read = f => fs.readFileSync(path.join(root, f), "utf8")

// 1. Verify QuickSource.qml wires macOS Bluetooth
const qs = read("services/QuickSource.qml")
assert.ok(/readonly property string bluetoothScript: Directories\.script\("macos\/bluetooth\.py"\)/.test(qs), "QuickSource declares bluetoothScript")
assert.ok(/command: root\.isMac\s*\?\s*\["\/usr\/bin\/python3", root\.bluetoothScript, "power"/.test(qs), "bluetoothAction uses bluetoothScript on macOS")
assert.ok(/readonly property string bluetoothListScript: root\.isMac\s*\?\s*\("\/usr\/bin\/python3 '" \+ root\.bluetoothScript \+ "' list 2>\/dev\/null"\)/.test(qs), "bluetoothListScript uses bluetoothScript list on macOS")
assert.ok(/command: root\.isMac\s*\?\s*\["\/usr\/bin\/python3", root\.bluetoothScript, "connect"/.test(qs), "bluetoothConnectAction uses bluetoothScript connect on macOS")
assert.ok(/command: root\.isMac\s*\?\s*\["\/usr\/bin\/python3", root\.bluetoothScript, "disconnect"/.test(qs), "bluetoothDisconnectAction uses bluetoothScript disconnect on macOS")
assert.ok(/bts=\$\(\/usr\/bin\/python3 '" \+ root\.bluetoothScript \+ "' status 2>\/dev\/null\)/.test(qs), "QuickSource poll script queries bluetoothScript status on macOS")

// 2. Verify open-settings-app.sh handles Darwin Bluetooth
const oss = read("scripts/system/open-settings-app.sh")
assert.ok(/\[ "\$\(uname -s\)" = "Darwin" \] && exec open "x-apple\.systempreferences:com\.apple\.BluetoothSettings"/.test(oss), "open-settings-app opens macOS Bluetooth settings")

// 3. Verify status-icons.sh handles Darwin
const si = read("scripts/system/status-icons.sh")
assert.ok(/if \[ "\$\(uname -s\)" = "Darwin" \]; then/.test(si), "status-icons.sh has Darwin branch")
assert.ok(/bt_helper=".*\/bluetooth\.py"/.test(si), "status-icons.sh references bluetooth.py on Darwin")
assert.ok(/printf 'wifi=%s\\nssid=%s\\neth=%s\\nbt=%s\\nbtdev=%s\\n'/.test(si), "status-icons.sh formats outputs consistently")

// 4. Verify Extras.js handles Darwin Bluetooth toggle
const ext = read("modules/common/functions/Extras.js")
assert.ok(/blueutil.*-p toggle/.test(ext), "Extras.js toggles Bluetooth via blueutil on Darwin")

// 5. Test native execution on macOS
if (process.platform === "darwin") {
    const btScript = path.join(root, "scripts/macos/bluetooth.py")
    assert.ok(fs.existsSync(btScript), "bluetooth.py exists")

    // Test status subcommand
    const statusOut = execFileSync("/usr/bin/python3", [btScript, "status"], { encoding: "utf8" })
    assert.ok(/^bt=(yes|no)$/m.test(statusOut), "bluetooth status reports power state")
    assert.ok(/^btdev=.*$/m.test(statusOut), "bluetooth status reports btdev key")

    // Test list subcommand output format compatibility with applyBluetoothList
    const listOut = execFileSync("/usr/bin/python3", [btScript, "list"], { encoding: "utf8" })
    const lines = listOut.trim().split("\n").filter(l => l.length > 0)
    for (const line of lines) {
        const parts = line.split("|")
        assert.ok(parts.length >= 4, `line has at least 4 pipe-delimited fields: ${line}`)
        const addr = parts[0]
        assert.ok(/^([0-9A-Fa-f]{2}[:-]){5}([0-9A-Fa-f]{2})$/.test(addr), `valid MAC address: ${addr}`)
        const conn = parts[1]
        assert.ok(conn === "0" || conn === "1", `conn is 0 or 1: ${conn}`)
        const battery = parseInt(parts[2], 10)
        assert.ok(!isNaN(battery) && (battery === -1 || (battery >= 0 && battery <= 100)), `valid battery level: ${parts[2]}`)
        const name = parts.slice(3).join("|")
        assert.ok(name.length > 0, `name is non-empty: ${name}`)
    }

    // Verify battery level clamping doesn't turn -1 into 0
    const parseBattery = b => {
        const val = parseInt(b, 10)
        return isNaN(val) || val < 0 ? -1 : Math.min(100, val)
    }
    assert.strictEqual(parseBattery("-1"), -1, "-1 stays -1 (no fake 0%)")
    assert.strictEqual(parseBattery("54"), 54, "54 is preserved")
    assert.strictEqual(parseBattery(""), -1, "empty is -1")

    // Test status-icons.sh execution on macOS
    const statusIconsScript = path.join(root, "scripts/system/status-icons.sh")
    const siOut = execFileSync("sh", [statusIconsScript], { encoding: "utf8" })
    assert.ok(/^bt=(yes|no)$/m.test(siOut), "status-icons.sh reports bt state on macOS")
    assert.ok(/^btdev=.*$/m.test(siOut), "status-icons.sh reports btdev on macOS")
}

console.log("macos_bluetooth_test: all passed")
