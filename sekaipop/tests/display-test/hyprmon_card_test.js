// node tests/display-test/hyprmon_card_test.js   (run from the sekaipop folder)
// The Displays card's hyprmon wiring (modules/sekai/settings/SettingsPageHyprland.qml),
// read from the source (no Qt here): what it does is in HyprmonMath.js (keepTarget,
// tested in hyprmon_unit.js) and the services; this checks the card uses them.
const fs = require("fs")
const locate = require("../lib/locate.js")
const card = fs.readFileSync(locate("modules/sekai/settings/SettingsPageHyprland.qml"), "utf8")

let fails = 0
const ok = (cond, msg) => { if (!cond) { fails++; console.log("FAIL " + msg) } }

// the block of a handler / element, by its opening text, up to its closing brace
function block(from) {
    const i = card.indexOf(from)
    if (i < 0) return ""
    let depth = 0, j = card.indexOf("{", i)
    for (; j < card.length; j++) {
        if (card[j] === "{") depth++
        else if (card[j] === "}" && --depth === 0) break
    }
    return card.slice(i, j + 1)
}

// "Keep saves to": a hand-picked target stays, and nothing moves it during the countdown
const onCurrent = block("function onCurrentChanged()")
ok(onCurrent !== "", "the card follows the profile on now")
ok(!/targetPicked\s*=\s*false/.test(onCurrent), "a switch of profile does not forget a hand-picked \"Keep saves to\"")
ok(/HM\.keepTarget\([^)]*targetPicked[^)]*DisplayService\.confirming\)/.test(onCurrent), "it goes through HM.keepTarget (picked by hand, countdown)")
const timer = block("// Look again while the page is open")
ok(/HM\.keepTarget\([^)]*targetPicked[^)]*DisplayService\.confirming\)/.test(timer), "the page's timer goes through HM.keepTarget too")
ok(!/targetPicked\s*=\s*false/.test(card), "nothing clears a hand-picked target")

// Rename: the pick moves only once the rename has worked
const rename = block('label: "Rename"')
ok(rename !== "" && !/profilePick\s*=/.test(rename), "Rename does not move the pick before the rename has worked")
const renamed = block("function onProfileRenamed(oldName, newName)")
ok(/profilePick === oldName/.test(renamed) && /profilePick = newName/.test(renamed), "the pick follows a rename that worked")

// hyprmon not found while it is the handler: the choice stays, with a note
const handler = card.slice(card.indexOf('label: "Display handler"') - 200, card.indexOf('label: "Display handler"'))
ok(/visible: HyprmonService\.available \|\| HyprmonService\.missing/.test(handler), "the handler choice stays visible when hyprmon is missing")
ok(/current: HyprmonService\.wantedHandler/.test(card), "and shows what the setting says")
ok(/visible: HyprmonService\.missing\s*\n[\s\S]{0,200}text: "hyprmon is the display handler, but it isn't found/.test(card), "a note says hyprmon isn't found")

if (fails) { console.log(fails + " failed"); process.exit(1) }
console.log("hyprmon_card_test: all passed")
