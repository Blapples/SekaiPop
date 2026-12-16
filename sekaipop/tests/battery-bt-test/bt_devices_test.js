// The battery popup's Bluetooth Devices list: its helpers
// (modules/sekai/bar/BtDevices.js, loaded for real), the bluetoothctl list it shares
// with the Quick Panel's Bluetooth dialog (QuickSource.qml's script, run for real
// against a stand-in bluetoothctl, and its parser cut out of the .qml), and the wiring
// (read from the source, since node cannot load QML). docs/BATTERY-BT-DEVICES.md.
//   node tests/battery-bt-test/bt_devices_test.js
const fs = require("fs")
const os = require("os")
const path = require("path")
const assert = require("assert")
const { execFileSync } = require("child_process")
const locate = require("../lib/locate")

const read = f => fs.readFileSync(locate(f), "utf8")
const src = read("modules/sekai/bar/BtDevices.js").replace(".pragma library", "")
const BD = new Function(src + "\nreturn { iconFor, macKey, upowerLevel, rows, addresses, arrived }")()
const eq = (got, want, what) => assert.deepStrictEqual(got, want, what + ": got " + JSON.stringify(got))

// ---- icons: BlueZ's device class names, the ones the first version missed included
eq(BD.iconFor("input-gaming"), "sports_esports", "gamepad")
eq(BD.iconFor("audio-headset"), "headset_mic", "headset")
eq(BD.iconFor("audio-headphones"), "headphones", "headphones")
eq(BD.iconFor("audio-card"), "speaker", "speaker")
eq(BD.iconFor("input-mouse"), "mouse", "mouse")
eq(BD.iconFor("input-keyboard"), "keyboard", "keyboard")
eq(BD.iconFor("input-tablet"), "stylus", "tablet")
eq(BD.iconFor("phone"), "smartphone", "phone")
eq(BD.iconFor("Input-Gaming"), "sports_esports", "case does not matter")
eq(BD.iconFor(""), "bluetooth", "no icon")
eq(BD.iconFor(undefined), "bluetooth", "missing icon")
eq(BD.iconFor("something-new"), "bluetooth", "an unknown class")
eq(BD.iconFor("my-headphones"), "bluetooth", "matched at the start only")

// ---- the UPower fallback
const laptop = { nativePath: "BAT0", model: "Laptop", percentage: 0.5, isLaptopBattery: true }
const pad = { nativePath: "/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF", model: "Pad", percentage: 0.42, isLaptopBattery: false }
const receiver = { nativePath: "hidpp_battery_0", model: "MX Master 3", percentage: 0.871, isLaptopBattery: false }
eq(BD.macKey("AA:BB:CC:DD:EE:FF"), "aa_bb_cc_dd_ee_ff", "macKey")
eq(BD.upowerLevel({ address: "AA:BB:CC:DD:EE:FF", name: "Whatever" }, [laptop, pad]), 42, "by address in the native path")
eq(BD.upowerLevel({ address: "11:22:33:44:55:66", name: " mx master 3 " }, [receiver]), 87, "by model = name, trimmed, any case")
eq(BD.upowerLevel({ address: "11:22:33:44:55:66", name: "Laptop" }, [laptop]), -1, "the laptop's battery is never a match")
eq(BD.upowerLevel({ address: "11:22:33:44:55:66", name: "Nope" }, [laptop, pad, receiver]), -1, "nothing matches")
eq(BD.upowerLevel({ address: "AA:BB:CC:DD:EE:FF", name: "MX Master 3" }, [receiver, pad]), 42, "the address beats a name match")
eq(BD.upowerLevel({ address: "AA:BB:CC:DD:EE:FF", name: "x" }, [{ nativePath: "dev_aa_bb_cc_dd_ee_ff", percentage: NaN }]), -1, "no number, no level")
eq(BD.upowerLevel({ address: "AA:BB:CC:DD:EE:FF", name: "x" }, null), -1, "no UPower list")

// ---- rows: connected only; BlueZ's level first, UPower's when BlueZ has none
const devices = [
    { address: "AA:BB:CC:DD:EE:FF", name: "Pad", connected: true, battery: -1, icon: "input-gaming" },
    { address: "11:11:11:11:11:11", name: "Buds", connected: true, battery: 15, icon: "audio-headset" },
    { address: "22:22:22:22:22:22", name: "Old speaker", connected: false, battery: -1, icon: "" },
    { address: "33:33:33:33:33:33", name: "Mystery", connected: true, battery: -1, icon: "" }
]
eq(BD.rows(devices, [laptop, pad]), [
    { address: "AA:BB:CC:DD:EE:FF", name: "Pad", icon: "sports_esports", battery: 42, from: "upower" },
    { address: "11:11:11:11:11:11", name: "Buds", icon: "headset_mic", battery: 15, from: "bluez" },
    { address: "33:33:33:33:33:33", name: "Mystery", icon: "bluetooth", battery: -1, from: "" }
], "rows")
eq(BD.rows([], [pad]), [], "no devices")
eq(BD.rows(null, null), [], "no source")

// ---- reopening: only a device that wasn't there before
eq(BD.addresses(BD.rows(devices, [])), ["AA:BB:CC:DD:EE:FF", "11:11:11:11:11:11", "33:33:33:33:33:33"], "addresses")
eq(BD.arrived(["a", "b"], ["a", "b"]), false, "same devices")
eq(BD.arrived(["a", "b"], ["a"]), false, "one left")
eq(BD.arrived(["a"], ["b", "a"]), true, "one arrived")
eq(BD.arrived([], ["a"]), true, "the first one")
eq(BD.arrived(["a"], []), false, "all gone")

// ---- QuickSource's list: the real script, against a stand-in bluetoothctl
const qs = read("services/QuickSource.qml")
const scriptSrc = /readonly property string bluetoothListScript: (\[[\s\S]*?\])\.join\("\\n"\)/.exec(qs)
assert.ok(scriptSrc, "bluetoothListScript found")
const script = new Function("return " + scriptSrc[1])().join("\n")
const tmp = fs.mkdtempSync(path.join(process.env.TMPDIR || os.tmpdir(), "bt-devices-"))
try {
    const bin = path.join(tmp, "bin")
    fs.mkdirSync(bin)
    fs.writeFileSync(path.join(bin, "bluetoothctl"), [
        "#!/bin/sh",
        'case "$1 $2" in',
        '  "devices Paired") printf "Device AA:BB:CC:DD:EE:FF Pad | Pro\\nDevice 11:11:11:11:11:11 Buds\\nDevice 22:22:22:22:22:22 Old speaker\\n" ;;',
        '  "devices Connected") printf "Device AA:BB:CC:DD:EE:FF Pad | Pro\\nDevice 11:11:11:11:11:11 Buds\\n" ;;',
        '  "info AA:BB:CC:DD:EE:FF") printf "Device AA:BB:CC:DD:EE:FF (public)\\n\\tName: Pad\\n\\tIcon: input-gaming\\n\\tConnected: yes\\n" ;;',
        '  "info 11:11:11:11:11:11") printf "Device 11:11:11:11:11:11 (public)\\n\\tIcon: audio-headset\\n\\tBattery Percentage: 0x0f (15)\\n" ;;',
        "esac"
    ].join("\n") + "\n", { mode: 0o755 })
    const out = execFileSync("sh", ["-c", script], { env: { ...process.env, PATH: bin + ":" + process.env.PATH }, encoding: "utf8" })
    eq(out.trim().split("\n"), [
        "AA:BB:CC:DD:EE:FF|1||input-gaming|Pad | Pro",
        "11:11:11:11:11:11|1|15|audio-headset|Buds",
        "22:22:22:22:22:22|0|||Old speaker"
    ], "the script's lines: mac|connected|battery|icon|name")

    // The parser, cut out of the .qml and run on those lines.
    const fn = /function applyBluetoothList\(text\) \{([\s\S]*?)\n    \}\n/.exec(qs)
    assert.ok(fn, "applyBluetoothList found")
    const holder = { bluetoothDevices: null }
    new Function("text", "root", fn[1].replace(/\bbluetoothDevices = /, "root.bluetoothDevices = "))(out, holder)
    eq(holder.bluetoothDevices, [
        { address: "AA:BB:CC:DD:EE:FF", name: "Pad | Pro", connected: true, battery: -1, icon: "input-gaming" },
        { address: "11:11:11:11:11:11", name: "Buds", connected: true, battery: 15, icon: "audio-headset" },
        { address: "22:22:22:22:22:22", name: "Old speaker", connected: false, battery: -1, icon: "" }
    ], "parsed, a `|` in a name kept")
    eq(BD.rows(holder.bluetoothDevices, []).map(r => [r.icon, r.battery]), [["sports_esports", -1], ["headset_mic", 15]], "end to end")
} finally {
    fs.rmSync(tmp, { recursive: true, force: true })
}

// ---- the wiring
const popup = read("modules/sekai/bar/BatteryPopup.qml")
assert.ok(!/import Quickshell\.Bluetooth/.test(popup), "no second Bluetooth source in the popup")
assert.ok(/bluetoothSource\.bluetoothDevices/.test(popup), "the popup reads QuickSource's list")
assert.ok(/Behavior on height/.test(popup.slice(popup.indexOf("id: devicesPanel"))), "the Devices panel animates its height")
assert.ok(/BD\.arrived\(/.test(popup), "a manual close lasts until a new device arrives")
assert.ok(/bluetoothBatteryWatchers \+= on \? 1 : -1/.test(popup), "the popup counts itself in while open")
assert.ok(/root\.bluetoothBatteryWatchers > 0/.test(qs), "the live refresh runs for an open popup")
assert.ok(/bluetoothSource: win\.quickPanel \? win\.quickPanel\.source : null/.test(read("modules/sekai/bar/Bar.qml")), "Bar.qml hands it the Quick Panel's source")

console.log("bt devices: ok")
