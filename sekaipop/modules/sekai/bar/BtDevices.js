.pragma library

// Pure helpers for the battery popup's Devices list (BatteryPopup.qml) — no
// QML, so tests/battery-bt-test/ runs them in node. docs/BATTERY-BT-DEVICES.md
// has the whole picture.
//
// The devices come from QuickSource.bluetoothDevices, the same bluetoothctl
// list the Quick Panel's Bluetooth dialog shows, so the two never disagree.
// A device whose level BlueZ doesn't know may still have one in UPower (a
// Logitech receiver, some controllers): that is the fallback.

// BlueZ's icon name (the device class, "input-gaming", "audio-headset"...) ->
// a Material Symbols name. Matched by prefix, most specific first, because
// BlueZ only ever reports the freedesktop names below; anything else (or no
// icon at all, as for a device that isn't connected) is the plain glyph.
var ICONS = [
    ["audio-headset", "headset_mic"],
    ["audio-headphones", "headphones"],
    ["audio-card", "speaker"],
    ["audio", "speaker"],
    ["input-gaming", "sports_esports"],
    ["input-mouse", "mouse"],
    ["input-keyboard", "keyboard"],
    ["input-tablet", "stylus"],
    ["phone", "smartphone"],
    ["computer", "computer"],
    ["camera", "photo_camera"],
    ["printer", "print"],
    ["video-display", "tv"],
    ["multimedia-player", "music_note"]
];

function iconFor(icon) {
    var i = String(icon || "").toLowerCase();
    for (var k = 0; k < ICONS.length; k++) {
        if (i.indexOf(ICONS[k][0]) === 0)
            return ICONS[k][1];
    }
    return "bluetooth";
}

// "AA:BB:CC:DD:EE:FF" -> "aa_bb_cc_dd_ee_ff", how the address appears in the
// object path of a UPower device that BlueZ provides
// (/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF).
function macKey(address) {
    return String(address || "").toLowerCase().replace(/:/g, "_");
}

// The level UPower has for a Bluetooth device, 0-100, or -1. `upower` is a list
// of {nativePath, model, percentage (0-1), isLaptopBattery}. Matched by
// address in the native path first, then by the model being the device's
// name (a receiver's own battery shows under its product name); the laptop's
// battery is never a match.
function upowerLevel(device, upower) {
    var list = upower || [];
    var key = macKey(device && device.address);
    var name = String((device && device.name) || "").trim().toLowerCase();
    var byName = -1;
    for (var k = 0; k < list.length; k++) {
        var u = list[k];
        if (!u || u.isLaptopBattery)
            continue;
        var pct = Math.round(Number(u.percentage) * 100);
        if (isNaN(pct))
            continue;
        pct = Math.max(0, Math.min(100, pct));
        if (key !== "" && String(u.nativePath || "").toLowerCase().indexOf(key) >= 0)
            return pct;
        if (byName < 0 && name !== "" && String(u.model || "").trim().toLowerCase() === name)
            byName = pct;
    }
    return byName;
}

// The rows to show: connected devices only, each {address, name, icon,
// battery (-1 = none known), from ("bluez" | "upower" | "")}.
function rows(devices, upower) {
    var out = [];
    var list = devices || [];
    for (var k = 0; k < list.length; k++) {
        var d = list[k];
        if (!d || !d.connected)
            continue;
        var battery = typeof d.battery === "number" ? d.battery : -1;
        var from = battery >= 0 ? "bluez" : "";
        if (battery < 0) {
            battery = upowerLevel(d, upower);
            if (battery >= 0)
                from = "upower";
        }
        out.push({ address: d.address, name: d.name || d.address, icon: iconFor(d.icon), battery: battery, from: from });
    }
    return out;
}

// The addresses in a row list, for spotting a new arrival.
function addresses(rowList) {
    var out = [];
    for (var k = 0; k < (rowList || []).length; k++)
        out.push(rowList[k].address);
    return out;
}

// True when `now` holds an address `before` didn't: a device just connected.
// The list opening by itself again is for that, not for a device leaving or a
// level changing, so a list the user closed stays closed until something new
// turns up.
function arrived(before, now) {
    var seen = before || [];
    for (var k = 0; k < (now || []).length; k++) {
        if (seen.indexOf(now[k]) < 0)
            return true;
    }
    return false;
}
