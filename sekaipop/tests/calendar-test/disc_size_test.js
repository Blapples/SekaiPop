// node tests/calendar-card-test/disc_size_test.js
//
// The calendar card's third size, the disc: just today's date on a small round plate.
// The corner key steps full -> 2 x 2 -> disc -> full; the disc has no housing, no inset
// and no content. This is a source check (nothing here runs QML).
const assert = require("assert")
const fs = require("fs")
const locate = require("../lib/locate")

const card = require("../lib/themetext")(fs.readFileSync(locate("modules/sekai/desktopWidgets/CalendarCardWidget.qml"), "utf8"))
const service = fs.readFileSync(locate("services/CalendarCardService.qml"), "utf8")

// The cycle: from the disc back to full, from 2 x 2 to the disc, from full to 2 x 2.
const cycle = card.slice(card.indexOf("function cycleSize()"))
const body = cycle.slice(0, cycle.indexOf("\n    }\n"))
const toFull = body.indexOf("if (win.tiny)")
const toDisc = body.indexOf("else if (CalendarCardService.small)")
const toSmall = body.lastIndexOf("else")
assert.ok(toFull >= 0 && toDisc > toFull && toSmall > toDisc, "cycleSize asks tiny first, then 2 x 2, then full")
assert.ok(/if \(win\.tiny\)\s*CalendarCardService\.toggleSize\(\)/.test(body), "disc -> full")
assert.ok(/else if \(CalendarCardService\.small\)\s*CalendarCardService\.setTiny\(true\)/.test(body), "2 x 2 -> disc")
assert.ok(/\belse\s*CalendarCardService\.toggleSize\(\)\s*(\/\/[^\n]*)?$/.test(body.trim()), "full -> 2 x 2")
assert.ok(/readonly property bool tiny: CalendarCardService\.tiny/.test(card), "the disc is the service's saved state")

// The corner key is what steps it.
assert.ok(/id: sizeBtn[\s\S]*?onClicked: win\.cycleSize\(\)/.test(card), "the corner key calls cycleSize")

// The disc's size: 84 x 84, and no housing around it.
assert.ok(/readonly property int contentW: card\.tiny \? 84 : \(card\.small \? 286 : 312\)/.test(card), "84 wide as a disc")
assert.ok(/readonly property int contentH: card\.tiny \? 84 : \(card\.small \? 238 : col\.implicitHeight\)/.test(card), "84 high as a disc")
assert.ok(/readonly property int inset: card\.tiny \? 0 :/.test(card), "no inset on the disc")
assert.ok(/Pill \{\s*visible: !card\.tiny\s*anchors\.fill: parent/.test(card), "the housing is not drawn on the disc")

// What shows on the disc, and what does not.
assert.ok(/id: tinyFace\s*z: 2\s*visible: card\.tiny/.test(card), "the disc face shows only on the disc")
assert.ok(/id: content\s*z: 2\s*visible: !card\.small && !card\.tiny/.test(card), "the full content is hidden on the disc")
assert.ok(/active: card\.small && !card\.tiny\s*sourceComponent: miniFace/.test(card), "the 2 x 2 face is not loaded on the disc")

// The service keeps the disc: only on the 2 x 2 size, saved and restored with it.
assert.ok(/property bool tiny: false/.test(service), "the disc is off until asked for")
assert.ok(/function setTiny\(value\) \{\s*const v = !!value && root\.small/.test(service), "the disc needs the 2 x 2 size")
assert.ok(/function setTiny[\s\S]*?root\.tiny = v\s*root\.persist\(\)/.test(service), "setTiny saves")
assert.ok(/root\.size = v\s*root\.tiny = false/.test(service), "any change between full and 2 x 2 leaves the disc")
assert.ok(/size: root\.size,\s*tiny: root\.tiny,/.test(service), "the disc is saved with the size")
assert.ok(/root\.tiny = s\.tiny === true && root\.size === "2x2"/.test(service), "and restored only with 2 x 2, so an old or edited file cannot show a disc at full size")
assert.ok(!/googleAgenda|googleSyncedAt/.test(service), "the Google Calendar state is not part of this change")

// The shell's per-monitor theme, not the global one, inside the card.
assert.ok(!/\bTheme\.(pLine|chipFill|chipInk|accentMint|borderWidth|whiteLine|fontFamily|fontStyleBold)/.test(card), "the card reads its own monitor's theme (mt.)")

console.log("disc_size_test: ok")
