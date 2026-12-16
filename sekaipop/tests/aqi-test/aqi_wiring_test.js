// node tests/aqi-test/aqi_wiring_test.js
//
// How the air quality is wired into WeatherSource.qml, the popup and the card, read as text
// (Quickshell can't run here; docs/TESTS.md):
//   - a save of ANY setting must not refetch the air. SettingsService.change() replaces its
//     whole `values` object, so a binding that reads SettingsService.get and builds an object
//     re-runs at every save and its Changed handler fires. The override goes through two
//     string properties, which only signal when their text changes.
//   - Settings -> General -> Weather -> Air quality off: no request, no tab, no air key.
const assert = require("assert")
const fs = require("fs")
const locate = require("../lib/locate")

const read = rel => fs.readFileSync(locate(rel), "utf8")
const src = read("services/WeatherSource.qml")

// ---- the override: through strings, never an object straight off SettingsService ----
assert.ok(/readonly property string airLatitudeText:\s*String\(SettingsService\.get\("aqi\.latitude"\)/.test(src),
    "the latitude is a string property")
assert.ok(/readonly property string airLongitudeText:\s*String\(SettingsService\.get\("aqi\.longitude"\)/.test(src),
    "the longitude is a string property")
const ov = src.match(/readonly property var airOverride:([^\n]*)/)
assert.ok(ov, "airOverride is declared")
assert.ok(!/SettingsService/.test(ov[1]), "airOverride reads the two strings, not SettingsService (any save would refetch)")
assert.ok(/AM\.override\(root\.airLatitudeText,\s*root\.airLongitudeText\)/.test(ov[1]))

// ---- the off switch ----
const settings = read("services/SettingsService.qml")
assert.ok(/"weather\.air":\s*true/.test(settings), "on by default")
assert.ok(/readonly property bool airEnabled:\s*SettingsService\.flag\("weather\.air"\)/.test(src))
const fetchAir = src.match(/function fetchAir\(\) \{[\s\S]*?\n    \}/)[0]
assert.ok(/if \(!root\.airEnabled \|\| !root\.airPlace\)\s*return/.test(fetchAir), "off: fetchAir asks nothing")
assert.ok(/onAirEnabledChanged:[\s\S]*?airFetch\.running = false[\s\S]*?airState\.clear\(\)/.test(src),
    "switched off: a running request stops and the reading is forgotten")
assert.ok(/onExited:[\s\S]*?root\.airEnabled && root\.airAsked === root\.airUrl/.test(src),
    "a request killed by switching off is not reported as a failure")

const popup = read("modules/sekai/bar/WeatherPopup.qml")
assert.ok(/readonly property bool airTab:\s*root\.airOn && root\.tab === "air"/.test(popup), "no air tab while off")
assert.ok(/visible: root\.airOn\s*\n\s*width: root\.innerW\s*\n\s*height: 30/.test(popup), "the tab switch is hidden while off")

const card = read("modules/sekai/desktopWidgets/WeatherCardWidget.qml")
assert.ok(/readonly property bool airOn:[^\n]*wx\.airEnabled/.test(card), "no air view on the card while off")
assert.ok(/\/\/ The air key: Weather <-> Air quality[\s\S]{0,400}visible: wx\.airEnabled/.test(card), "the air key is hidden while off")

const page = read("modules/sekai/settings/SettingsPageGeneral.qml")
assert.ok(/SettingToggle \{[\s\S]{0,120}label: "Air quality"[\s\S]{0,300}SettingsService\.toggle\("weather\.air"\)/.test(page),
    "Settings has the switch")

// ---- a missing index never shows as a number ----
for (const [rel, text] of [["AqiPanel", read("modules/sekai/bar/AqiPanel.qml")], ["WeatherCardWidget", card]]) {
    assert.ok(!/String\((root\.source|wx\.air)\.aqi\)/.test(text), rel + " shows aqiText, not String(aqi) (\"null\")")
    assert.ok(!/\.value\.toFixed/.test(text), rel + " shows valueText (a missing value has no toFixed)")
    assert.ok(/visible:[^\n]*\.aqi !== null/.test(text), rel + " hides the scale's marker with no index")
}

console.log("aqi_wiring_test: ok")
