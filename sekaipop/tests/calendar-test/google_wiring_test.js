// node tests/calendar-test/google_wiring_test.js
//
// Google Calendar is something people switch on, and it lives in its own service and its own
// file. This is a source check (nothing here runs QML): off by default, nothing runs until it
// is on, no path of one person's machine, the popup's event hint can show, and the new
// parts use the monitor's theme (mt.).
const assert = require("assert")
const fs = require("fs")
const locate = require("../lib/locate")

const read = rel => require("../lib/themetext")(fs.readFileSync(locate(rel), "utf8"))
const service = read("services/GoogleCalendarService.qml")
const settings = read("services/SettingsService.qml")
const popup = read("modules/sekai/bar/CalendarPopup.qml")
const card = read("modules/sekai/desktopWidgets/CalendarCardWidget.qml")
const cardService = read("services/CalendarCardService.qml")
const script = fs.readFileSync(locate("scripts/state/google-agenda-state.sh"), "utf8")

// ---- off by default, with the settings the review asked for ----
assert.ok(/"google\.enabled": false,/.test(settings), "Google Calendar is off until it is switched on")
assert.ok(/"google\.calendars": "",/.test(settings), "the calendar names are a setting")
assert.ok(/"google\.gcalcliPath": "",/.test(settings), "so is the gcalcli path")
assert.ok(/readonly property bool enabled: SettingsService\.flag\("google\.enabled"\)/.test(service), "the service reads the switch")
assert.ok(/SettingsService\.get\("google\.calendars"\)/.test(service) && /SettingsService\.get\("google\.gcalcliPath"\)/.test(service),
          "and the names and the path, not a value to edit in GoogleCalendarService.qml (Update overwrites it)")

// ---- nothing runs while it is off ----
assert.ok(/function start\(\) \{\s*if \(!root\.enabled \|\| root\.cacheLoaded/.test(service), "startup does nothing when off")
assert.ok(/Component\.onCompleted: root\.start\(\)/.test(service), "startup only asks start()")
assert.ok(/function refresh\(\) \{\s*if \(!root\.enabled/.test(service), "a refresh does nothing when off")
assert.ok(/running: root\.enabled && root\.refreshMinutes > 0/.test(service), "the 30 minute timer runs only when on")
assert.ok(!/Component\.onCompleted: root\.refresh\(\)/.test(service), "no fetch at startup for everyone")
assert.ok(/readonly property var agenda: root\.enabled \? root\.held : \(\{\}\)/.test(service), "off shows nothing")

// ---- its own file, not calendarcard.json ----
assert.ok(!/googleAgenda|googleSyncedAt|setGoogleAgenda/.test(cardService), "the card's own state file holds only the card's own entries")
assert.ok(/google-agenda\.tsv/.test(script), "the Google copy has its own file")
assert.ok(!/calendarcard\.json/.test(script.replace(/#.*$/gm, "")), "and the script never writes calendarcard.json")
assert.ok(!/save "\$2"|\$2/.test(script), "the answer is never an argument (Linux caps one at 128 KB)")
assert.ok(!/GoogleCalendarService|calendar-events\.json|FileView/.test(card.replace(/\/\/.*$/gm, "").replace(/GoogleCalendarService\.(entries|syncError|syncing|enabled|refresh\(\))/g, "")),
          "the card keeps no cache of its own, it asks the service")

// ---- nothing of one person's machine ----
for (const [name, text] of [["service", service], ["card", card], ["popup", popup], ["script", script]])
    assert.ok(!/\/home\/[a-z]/i.test(text), name + " has no path under a home folder")

// ---- the popup's event hint can show ----
const hint = popup.slice(popup.indexOf("let hint"), popup.indexOf("return [CM.longDay(root.fY"))
assert.ok(/if \(!root\.focusCell\.inMonth\)[\s\S]*else if \(evs\.length > 0\)[\s\S]*else if \(m > 0\)[\s\S]*else\s*hint/.test(hint),
          "the event hint is a branch of the same if / else chain, so nothing overwrites it")
assert.ok(!/^\s*if \(evs\.length > 0\)/m.test(hint), "it is not a separate if before the chain")

// ---- the monitor's theme ----
assert.ok(!/\bTheme\.(?!of\b|classicFor\b)/.test(popup), "the popup reads mt., not Theme.")
assert.ok(!/\bTheme\.(?!of\b|classicFor\b)/.test(card), "the card reads mt., not Theme.")

// ---- the refresh keys are there only when it is on ----
assert.ok(/id: refreshKey\s*visible: root\.googleOn/.test(popup), "the popup's refresh key needs it on")
assert.ok(/id: gRefresh\s*visible: !win\.forming && GoogleCalendarService\.enabled/.test(card), "the card's refresh key needs it on")

console.log("google_wiring_test: ok")
