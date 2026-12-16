// node tests/calendar-test/disc_size_test.js
//
// The calendar card's third size, the disc: just today's date on a small round plate.
// The service's setSize / toggleSize are cut out of the QML and run here against a stand-in
// `root`; the rest (the card, the size key, Settings, the ipc, presets) is read as text.
const assert = require("assert")
const fs = require("fs")
const locate = require("../lib/locate")

const read = p => fs.readFileSync(locate(p), "utf8")
// Read raw, not through lib/themetext: the card's own `mt.` must stay as written here.
const card = read("modules/sekai/desktopWidgets/CalendarCardWidget.qml")
const service = read("services/CalendarCardService.qml")
const settings = read("modules/sekai/settings/SettingsPageDesktop.qml")
const shell = read("shell.qml")
const presets = read("services/PresetWidgets.qml")

// ---- the service, run for real ----

// The body of `function name(...) { ... }`, by brace counting.
function body(src, name) {
    const start = src.indexOf("function " + name + "(")
    assert.ok(start >= 0, name + " exists")
    const open = src.indexOf("{", start)
    let depth = 0
    for (let i = open; i < src.length; i++) {
        if (src[i] === "{") depth++
        else if (src[i] === "}" && --depth === 0) return src.slice(open + 1, i)
    }
    throw new Error("unbalanced " + name)
}

function makeService(size, tiny) {
    const root = { size, tiny, saves: 0, persist() { root.saves++ } }
    Object.defineProperty(root, "small", { get: () => root.size === "2x2" })
    Object.defineProperty(root, "face", { get: () => root.tiny ? "disc" : root.size })
    // `root` inside the QML functions is the service: give them this one.
    const setSize = new Function("root", "value", body(service, "setSize"))
    const toggleSize = new Function("root", body(service, "toggleSize"))
    root.setSize = v => setSize(root, v)
    root.toggleSize = () => toggleSize(root)
    return root
}

{
    const s = makeService("full", false)
    s.toggleSize(); assert.strictEqual(s.face, "2x2", "full -> 2 x 2")
    s.toggleSize(); assert.strictEqual(s.face, "disc", "2 x 2 -> disc")
    assert.strictEqual(s.size, "2x2", "a disc is saved as size 2x2 (older shells read it as 2 x 2)")
    s.toggleSize(); assert.strictEqual(s.face, "full", "disc -> full")
    assert.strictEqual(s.tiny, false)
    assert.strictEqual(s.saves, 3, "each step saves once")
}
{
    const s = makeService("2x2", true)
    s.setSize("2x2")
    assert.strictEqual(s.face, "2x2", "asking for 2x2 on a disc leaves the disc (same size, only tiny differs)")
    assert.strictEqual(s.saves, 1)
    s.setSize("2x2")
    assert.strictEqual(s.saves, 1, "asking for the size it already is saves nothing")
}
{
    const s = makeService("full", false)
    s.setSize("disc"); assert.strictEqual(s.face, "disc", "size disc from full")
    s.setSize("full"); assert.strictEqual(s.face, "full")
    s.setSize("tiny"); assert.strictEqual(s.face, "disc", "tiny is another name for it")
    s.setSize("small"); assert.strictEqual(s.face, "2x2", "small is 2x2")
    s.setSize("nonsense"); assert.strictEqual(s.face, "full", "anything else is full")
}

// Saved and restored with the size; a disc never comes back at full size.
assert.ok(/size: root\.size,\s*tiny: root\.tiny,/.test(service), "the disc is saved with the size")
assert.ok(/root\.tiny = s\.tiny === true && root\.size === "2x2"/.test(service), "and restored only with 2 x 2")
assert.ok(/readonly property string face: root\.tiny \? "disc" : root\.size/.test(service), "face names the three sizes")

// ---- the card ----

assert.ok(/readonly property bool tiny: CalendarCardService\.tiny/.test(card), "the disc is the service's saved state")
assert.ok(!/id: sizeBtn/.test(card) && !/function cycleSize/.test(card), "no size key on the normal desktop (SizeKey.qml's rule)")
assert.ok(/SizeKey \{\s*shown: chrome\.selected[\s\S]*?label: "SIZE  " \+ \(card\.tiny \? "DISC"[\s\S]*?onToggled: CalendarCardService\.toggleSize\(\)/.test(card),
    "Edit Desktop's size key names the disc and steps through all three")
assert.ok(/readonly property int contentW: card\.tiny \? 84 : \(card\.small \? 286 : 312\)/.test(card), "84 wide as a disc")
assert.ok(/readonly property int contentH: card\.tiny \? 84 : \(card\.small \? 238 : col\.implicitHeight\)/.test(card), "84 high as a disc")
assert.ok(/readonly property int inset: card\.tiny \? 0 :/.test(card), "no inset on the disc")
assert.ok(/Pill \{\s*visible: !card\.tiny\s*anchors\.fill: parent/.test(card), "the housing is not drawn on the disc")
assert.ok(/id: tinyFace\s*z: 2\s*visible: card\.tiny/.test(card), "the disc face shows only on the disc")
assert.ok(/id: content\s*z: 2\s*visible: !card\.small && !card\.tiny/.test(card), "the full content is hidden on the disc")
assert.ok(/active: card\.small && !card\.tiny\s*sourceComponent: miniFace/.test(card), "the 2 x 2 face is not loaded on the disc")
// The card reads its own monitor's theme, not the shell's.
assert.ok(!/\bTheme\.(pLine|chipFill|chipInk|accentMint|borderWidth|whiteLine|fontFamily|fontStyleBold)/.test(card), "the card uses mt., not Theme.")

// ---- Settings, the ipc, presets ----

assert.ok(/current: CalendarCardService\.face/.test(settings), "Settings shows Disc while it is one, not 2 x 2")
assert.ok(/\{ id: "disc", label: "Disc"/.test(settings), "Settings offers the disc")
const ipc = shell.slice(shell.indexOf('target: "calendarcard"'))
assert.ok(/function size\(mode: string\): void \{ CalendarCardService\.setSize\(mode\) \}/.test(ipc.slice(0, 1200)), "ipc size takes disc through setSize")
assert.ok(/id: "calendarcard", service: CalendarCardService, skip: \["events"\], before: \{ size: "full", tiny: false \}/.test(presets),
    "a preset saved before the disc existed is not a disc")

console.log("disc_size_test: ok")
