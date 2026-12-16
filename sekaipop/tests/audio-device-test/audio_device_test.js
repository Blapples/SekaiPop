const fs = require("fs")
const path = require("path")
const assert = require("assert")

const root = path.join(__dirname, "../..")
const read = f => fs.readFileSync(path.join(root, f), "utf8")

const svc = read("services/AudioDeviceService.qml")
const ss = read("services/SettingsService.qml")
const dp = read("services/DesktopPresetService.qml")
const shell = read("shell.qml")
const page = read("modules/sekai/settings/SettingsPageGeneral.qml")
const nk = read("modules/common/functions/NotifyKinds.js")

assert.ok(/"audio\.outputNotify": true/.test(ss), "audio.outputNotify exists and defaults to on")
assert.ok(/SettingsService\.flag\("audio\.outputNotify"\)/.test(svc), "the service obeys the setting")
assert.ok(/SettingsService\.toggle\("audio\.outputNotify"\)/.test(page), "Settings > General has the switch")

const keep = dp.slice(dp.indexOf("property var keepExact"), dp.indexOf("]", dp.indexOf("property var keepExact")))
assert.ok(/"audio\.outputNotify"/.test(keep), "a preset leaves audio.outputNotify alone")

assert.ok(/^\s*AudioDeviceService \{\}/m.test(shell), "shell.qml builds one AudioDeviceService")
assert.strictEqual((shell.match(/AudioDeviceService \{/g) || []).length, 1, "only one of them")

assert.ok(/headset/.test(nk), "headset glyph has a colour in NotifyKinds.js")
assert.ok(/speaker/.test(nk), "speaker glyph has a colour in NotifyKinds.js")
assert.ok(/"-i", isBt \? "material:headset" : "material:speaker"/.test(svc), "notification carries the material glyph")
assert.ok(/target: "audiodevice"/.test(svc), "ipc call audiodevice exists for testing")

console.log("audio-device-test: all passed")
