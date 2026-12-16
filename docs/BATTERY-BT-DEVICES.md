# Bluetooth devices in the battery popup

The battery popup (click the battery in the bar) lists the connected Bluetooth devices,
each with its battery level. First written by Anurag-J2004 in
[PR #185](https://github.com/Blapples/SekaiPop/pull/185).

## Using it

- The **Bluetooth key** at the right of the *Life gauge* heading opens and closes the
  *Devices* list, below the gauge.
- Each row: the device's icon, its name, and its battery on a small gauge with the
  percentage, red at 20% and under. A device that reports no level says *No battery
  info*.
- The list **opens by itself** when a device connects. Close it with the key and it stays
  closed, across levels changing and devices leaving, until a device that wasn't there
  before connects. Every time the popup opens it starts again from that rule.
- It grows and shrinks smoothly as devices come and go, instead of jumping a row at once.

**Laptops only.** The battery popup exists only on a machine with a laptop battery
(`BatterySource.available`). On a desktop, the same levels are in the Quick Panel's
Bluetooth dialog: right-click the Bluetooth tile.

## Where the data comes from

**One list for the whole shell.** The rows are `QuickSource.bluetoothDevices`, the list the
Quick Panel's Bluetooth dialog already shows (`bluetoothctl devices Paired/Connected`, and
one `bluetoothctl info` per connected device for its `Battery Percentage` and `Icon`).
`Bar.qml` hands the popup the Quick Panel's `source`. The first version read
`Quickshell.Bluetooth` instead; a second reader could show a different level from the
dialog for the same device, so it was dropped.

- **Kept fresh while open.** `QuickSource.bluetoothLiveRefresh` re-reads the list every
  3 s while the Bluetooth dialog is open, and now also while any battery popup is open
  (`bluetoothBatteryWatchers`, a count, so one bar's popup closing doesn't stop the
  refresh another bar's popup is using). Opening the popup also reads it once at once.
  Nothing runs while both are closed.
- **Icons.** BlueZ's device class (`Icon:` in `bluetoothctl info`, read from the same call
  as the battery, so no extra process) is mapped to a Material Symbol by
  `BtDevices.js` `iconFor()`: `audio-headset`, `audio-headphones`, `audio-card` (speakers),
  `input-gaming` (gamepads), `input-mouse`, `input-keyboard`, `input-tablet`, `phone`, and a
  few more; anything else is the Bluetooth glyph.
- **UPower fallback.** Some devices give BlueZ no level but UPower has one: a Logitech
  receiver's mouse, some controllers. For a connected device with no BlueZ level,
  `upowerLevel()` looks through `UPower.devices` for one whose native path holds the
  device's address (`/org/bluez/hci0/dev_AA_BB_…`), then for one whose model is the
  device's name. The laptop's own battery is never a match.

The list's line format changed for the icon: `mac|connected|battery|icon|name` (the name
last, since it can hold a `|`). The Bluetooth dialog ignores the icon.

## Files

- `modules/sekai/bar/BatteryPopup.qml`: the key and the *Devices* panel.
- `modules/sekai/bar/BtDevices.js`: the pure parts (icons, the UPower fallback, which rows
  to show, when the list reopens).
- `services/QuickSource.qml`: the device list, its script and parser, the refresh.
- `modules/sekai/bar/Bar.qml`: hands the popup `bluetoothSource`.
- `tests/battery-bt-test/bt_devices_test.js`: the helpers, the real list script against a
  stand-in `bluetoothctl`, the parser, and the wiring.
