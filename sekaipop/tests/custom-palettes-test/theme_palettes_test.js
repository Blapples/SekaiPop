// node tests/custom-palettes-test/theme_palettes_test.js   (run from the sekaipop folder)
// Named custom palettes (issue #164; docs/CUSTOM-PALETTES.md) in the shell: theme-state.sh's
// save-palettes / load-palettes run for real in a temp folder, ThemeService's palette
// functions are cut out of the .qml and run against fakes, and the wiring (startup order,
// pickers, Palette tool, presets, ipc) is checked as text. Quickshell can't run here.
const fs = require("fs"), os = require("os"), path = require("path"), assert = require("assert")
const { spawnSync } = require("child_process")
const locate = require("../lib/locate.js")
const read = f => fs.readFileSync(locate(f), "utf8")
const code = s => s.replace(/\/\*[\s\S]*?\*\//g, "").replace(/(^|[^:"'])\/\/.*$/gm, "$1")
const lib = (file, names) => new Function(read(file).replace(".pragma library", "") + "; return { " + names.join(", ") + " }")()
const CP = lib("modules/common/functions/CustomPalettes.js", ["empty", "load", "serialize", "find", "findByColors", "findByName", "add", "rename", "recolor", "remove",
    "fallback", "screensWithout", "adopt", "remapScreens", "usedIds", "presetPart", "mapId", "forDigest", "nextName"])
const PM = lib("modules/common/functions/PaletteMath.js", ["parse", "toShell", "sameColors"])

const A = ["#111111", "#222222", "#333333", "#444444", "#555555"]
const B = ["#04feee", "#00ffcb", "#555473", "#232235", "#d9fff6"]
const C = ["#ff0000", "#00ff00", "#0000ff", "#ffff00", "#00ffff"]

// ---------- the script ----------
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "palettes-"))
try {
    const env = Object.assign({}, process.env, { XDG_STATE_HOME: path.join(tmp, "state") })
    const dir = path.join(tmp, "state", "sekaipop")
    const sh = (...a) => spawnSync("sh", [locate("scripts/state/theme-state.sh"), ...a], { env, encoding: "utf8" })
    assert.strictEqual(sh("load-palettes").stdout, "", "nothing saved: nothing printed")
    assert.strictEqual(sh("load-palettes").status, 0)
    fs.mkdirSync(dir, { recursive: true })
    fs.writeFileSync(path.join(dir, "custom-palette"), A.join(",") + "\n")
    const json = CP.serialize({ next: 2, palettes: [{ id: "custom-1", name: "It's 50% \"night\" \\ $HOME", colors: B }] })
    let r = sh("save-palettes", json)
    assert.strictEqual(r.status, 0, r.stderr)
    assert.strictEqual(sh("load-palettes").stdout.trim(), json, "saved and read back byte for byte (quotes, %, $, backslash)")
    assert.deepStrictEqual(CP.load(sh("load-palettes").stdout, sh("load-custom").stdout).palettes[0].name, "It's 50% \"night\" \\ $HOME")
    assert.strictEqual(sh("load-custom").stdout.trim(), A.join(","), "the legacy file is left as it was")
    for (const bad of ["", "nope", "[1,2]", "{ unterminated"]) {
        assert.strictEqual(sh("save-palettes", bad).status, 2, "refused: " + bad)
        assert.strictEqual(sh("load-palettes").stdout.trim(), json, "a refused save changes nothing")
    }
    assert.ok(!fs.readdirSync(dir).some(f => f.endsWith(".tmp")), "no temp files left")
    assert.strictEqual(sh("save-custom", A.join(",")).status, 2, "the old single-palette save is gone (nothing writes custom-palette any more)")
} finally {
    fs.rmSync(tmp, { recursive: true, force: true })
}

// ---------- ThemeService's functions, against fakes ----------
const src = read("services/ThemeService.qml")
function grab(name) {
    const start = src.indexOf("    function " + name + "(")
    assert(start >= 0, "no function " + name)
    return src.slice(start, src.indexOf("\n    }\n", start) + 7).replace(/^    function /, "function ")
}
function makeShell(legacy, json, settings) {
    const saves = [], themeSaves = [], hooks = [], sets = []
    const customSaver = { save: j => saves.push(j) }
    const saver = { save: id => themeSaves.push(id) }
    const HookService = { emit: (k, a) => hooks.push([k, a]) }
    const SettingsService = { values: Object.assign({ "theme.screens": "" }, settings || {}), set(k, v) { this.values[k] = v; sets.push([k, v]) } }
    const customBoot = { text: () => { if (json === null) throw new Error("no file"); return json } }
    const legacyCustomBoot = { text: () => { if (legacy === null) throw new Error("no file"); return legacy } }
    const root = {
        current: "vs", touched: false, customStore: CP.empty(),
        baseGroups: [{ id: "vs", name: "Virtual Singer", c: {} }, { id: "mmj", name: "MMJ", c: {} }],
        get customList() { return this.customStore.palettes },
        get groups() { return this.baseGroups.concat([{ id: "matugen" }], this.customList.map(p => ({ id: p.id, name: p.name, c: PM.toShell(p.colors), custom: true }))) },
        get screenGroups() { try { const j = JSON.parse(SettingsService.values["theme.screens"]); return j && typeof j === "object" ? j : {} } catch (e) { return {} } },
        get customColors() { const p = CP.find(this.customStore, this.current); return p ? p.colors : null }
    }
    for (const n of ["bootCustom", "isCustom", "customIdFor", "customName", "storeCustom", "applyPalette", "renameCustom", "deleteCustom", "adoptPalettes", "has", "setTheme"])
        root[n] = eval("(" + grab(n) + ")")
    root.bootCustom()
    return { root, saves, themeSaves, hooks, sets, SettingsService }
}

// Migration at startup: an existing user's palette is still there, still "custom", and a saved
// "custom" theme id is accepted (the restore at startup checks has()).
let t = makeShell(A.join(",") + "\n", null)
assert.deepStrictEqual(t.root.customList, [{ id: "custom", name: "Custom palette", colors: A }])
assert.ok(t.root.has("custom"), "a saved \"custom\" theme id is found at startup")
assert.deepStrictEqual(t.saves, [], "starting up writes nothing")
t.root.setTheme("custom"); assert.deepStrictEqual(t.root.customColors, A, "wearing it gives the same colours as before")
// no palettes ever: no custom rows, "custom" is not a theme
t = makeShell(null, null); assert.deepStrictEqual(t.root.customList, []); assert.ok(!t.root.has("custom"))
// the new file wins over the legacy one
t = makeShell(A.join(","), CP.serialize({ next: 3, palettes: [{ id: "custom-2", name: "Night", colors: B }] }))
assert.deepStrictEqual(t.root.customList.map(p => p.id), ["custom-2"])

// Apply: a new palette, named; the same colours again wear the same palette; Replace recolours.
t = makeShell(A.join(","), null)
t.root.setTheme("mmj")
let id = t.root.applyPalette(B, "  Night ", "")
assert.strictEqual(id, "custom-1"); assert.strictEqual(t.root.current, "custom-1"); assert.strictEqual(t.root.customName("custom-1"), "Night")
assert.deepStrictEqual(JSON.parse(t.saves.at(-1)).palettes.map(p => p.id), ["custom", "custom-1"], "saved with the old palette kept")
assert.deepStrictEqual(t.themeSaves.at(-1), "custom-1", "the theme id is remembered")
assert.deepStrictEqual(t.hooks.at(-1), ["theme", ["mmj", "custom-1"]])
assert.strictEqual(t.root.applyPalette(B.map(h => h.toUpperCase()), "Other", ""), "custom-1", "same colours: no copy")
assert.strictEqual(t.root.customList.length, 2)
id = t.root.applyPalette(C, "", ""); assert.strictEqual(id, "custom-2"); assert.strictEqual(t.root.customName(id), "Custom 1", "no name: Custom <n>")
assert.strictEqual(t.root.applyPalette(A.slice(0, 3), "x", ""), "", "not five colours: nothing")
assert.strictEqual(t.root.current, "custom-2")
const n = t.saves.length
assert.strictEqual(t.root.applyPalette(["#abcdef", "#123456", "#fedcba", "#654321", "#0f0f0f"], "ignored", "custom-1"), "custom-1", "Replace")
assert.deepStrictEqual(CP.find(t.root.customStore, "custom-1").colors, ["#abcdef", "#123456", "#fedcba", "#654321", "#0f0f0f"]); assert.strictEqual(t.root.customName("custom-1"), "Night")
assert.strictEqual(t.root.customList.length, 3); assert.strictEqual(t.saves.length, n + 1)

// Rename keeps the id (and so every place wearing it).
t.root.setTheme("custom-1")
assert.ok(t.root.renameCustom("custom-1", "Late night")); assert.strictEqual(t.root.current, "custom-1"); assert.strictEqual(t.root.customName("custom-1"), "Late night")
assert.ok(!t.root.renameCustom("custom-1", "custom palette"), "another palette's name is refused")
assert.ok(!t.root.renameCustom("custom-9", "x"))

// Delete: the main theme falls back to the default, monitors wearing it follow the main one.
t.SettingsService.values["theme.screens"] = JSON.stringify({ "DP-2": "custom-1", "HDMI-A-1": "custom-2" })
assert.ok(t.root.deleteCustom("custom-1"))
assert.strictEqual(t.root.current, "vs", "the shell wore it: back to Virtual Singer")
assert.deepStrictEqual(t.root.screenGroups, { "HDMI-A-1": "custom-2" }, "the monitor that wore it follows the main one again")
assert.ok(!t.root.has("custom-1")); assert.strictEqual(t.root.customName("custom-1"), "")
assert.ok(!JSON.parse(t.saves.at(-1)).palettes.some(p => p.id === "custom-1"), "saved without it")
t.root.setTheme("mmj"); assert.ok(t.root.deleteCustom("custom-2")); assert.strictEqual(t.root.current, "mmj", "not worn: the theme stays")
assert.strictEqual(t.SettingsService.values["theme.screens"], "", "no monitor left with its own: the setting is cleared")
assert.ok(!t.root.deleteCustom("custom-2"), "twice: nothing")
assert.strictEqual(t.root.applyPalette(C, "", ""), "custom-3", "a deleted id (custom-1, custom-2) is not reused")

// A preset's palettes made to exist here (machine with nothing; then one where the id is taken).
t = makeShell(null, null, { "theme.screens": JSON.stringify({ "DP-2": "custom-3" }) })
let map = t.root.adoptPalettes({ "custom-3": { name: "Sunset", colors: C }, custom: { name: "Custom palette", colors: A } })
assert.deepStrictEqual(map, { "custom-3": "custom-3", custom: "custom" }); assert.deepStrictEqual(t.root.customList.map(p => p.id).sort(), ["custom", "custom-3"])
assert.strictEqual(t.saves.length, 1, "made and saved")
assert.deepStrictEqual(t.root.adoptPalettes({ "custom-3": { name: "Sunset", colors: C } }), { "custom-3": "custom-3" }); assert.strictEqual(t.saves.length, 1, "already here: nothing saved")
t = makeShell(null, CP.serialize({ next: 4, palettes: [{ id: "custom-3", name: "Mine", colors: B }] }), { "theme.screens": JSON.stringify({ "DP-2": "custom-3", "DP-3": "mmj" }) })
map = t.root.adoptPalettes({ "custom-3": { name: "Sunset", colors: C } })
assert.deepStrictEqual(map, { "custom-3": "custom-4" }, "the id is another palette here: a new one")
assert.deepStrictEqual(t.root.screenGroups, { "DP-2": "custom-4", "DP-3": "mmj" }, "a monitor wearing the preset's id is moved to the new one")
assert.deepStrictEqual(CP.find(t.root.customStore, "custom-3").colors, B, "yours is untouched")

// ---------- a preset saved on one machine, worn on another ----------
const presetSrc = read("services/DesktopPresetService.qml")
const grabFrom = (text, name) => {
    const start = text.indexOf("    function " + name + "(")
    assert(start >= 0, "no function " + name)
    return text.slice(start, text.indexOf("\n    }\n", start) + 7).replace(/^    function /, "function ")
}
function presetSide(shell) {
    const ThemeService = Object.assign(shell.root, { get mode() { return "dark" } })
    const root = {}
    for (const n of ["themePart", "stable", "digestOf"])
        root[n] = eval("(" + grabFrom(presetSrc, n) + ")")
    return root
}
// Machine A: an old palette (migrated) on a monitor, a new one on the main theme.
const a = makeShell(A.join(","), null, { "theme.screens": JSON.stringify({ "DP-2": "custom" }) })
a.root.applyPalette(C, "Sunset", "")
const pa = presetSide(a)
const savedTheme = pa.themePart()
assert.deepStrictEqual(savedTheme, { group: "custom-1", mode: "dark", palettes: { "custom-1": { name: "Sunset", colors: C }, custom: { name: "Custom palette", colors: A } } },
    "the preset carries the colours of every custom palette it wears")
const savedPreset = { theme: savedTheme, settings: { "theme.screens": a.SettingsService.values["theme.screens"] } }
assert.strictEqual(pa.digestOf(savedPreset), pa.digestOf({ theme: pa.themePart(), settings: { "theme.screens": a.SettingsService.values["theme.screens"] } }), "worn on A: it is the current look")
// a preset without custom palettes reads exactly as before
a.root.setTheme("mmj"); a.SettingsService.values["theme.screens"] = ""
assert.deepStrictEqual(pa.themePart(), { group: "mmj", mode: "dark" })
// Machine B: has its own custom-1 (other colours), nothing else. Wearing the preset the way
// DesktopPresetService.wear() does: settings first, then the palettes, then the theme.
const b = makeShell(null, CP.serialize({ next: 2, palettes: [{ id: "custom-1", name: "Sunset", colors: B }] }))
b.SettingsService.values["theme.screens"] = savedPreset.settings["theme.screens"]
const ids = b.root.adoptPalettes(savedPreset.theme.palettes)
b.root.setTheme(CP.mapId(ids, savedPreset.theme.group))
assert.deepStrictEqual(b.root.customColors, C, "B wears the preset's colours")
assert.deepStrictEqual(CP.find(b.root.customStore, "custom-1").colors, B, "B's own custom-1 is untouched")
assert.deepStrictEqual(CP.find(b.root.customStore, b.root.screenGroups["DP-2"]).colors, A, "the monitor wears the preset's other palette")
const pb = presetSide(b)
assert.strictEqual(pb.digestOf(savedPreset), pb.digestOf({ theme: pb.themePart(), settings: { "theme.screens": b.SettingsService.values["theme.screens"] } }),
    "and the preset counts as worn there, under B's ids")
// Machine A again, after deleting the palette the preset wears: wearing it brings it back.
a.root.deleteCustom("custom-1")
const back = a.root.adoptPalettes(savedPreset.theme.palettes)
assert.strictEqual(CP.mapId(back, "custom-1"), "custom-1", "back under its own id (it was free)")
assert.strictEqual(a.root.customName("custom-1"), "Sunset")

// ---------- the wiring ----------
const th = code(src)
assert.ok(/id: customBoot[\s\S]{0,120}custom-palettes\.json"[\s\S]{0,60}blockLoading: true/.test(th), "the palettes are read synchronously")
assert.ok(/id: legacyCustomBoot[\s\S]{0,120}"\/custom-palette"[\s\S]{0,60}blockLoading: true/.test(th), "and the one palette of before")
assert.ok(/root\.bootCustom\(\); root\.bootSaved\(\)/.test(th), "bootCustom runs before bootSaved / the async theme load")
assert.ok(/readonly property var groups:[\s\S]{0,300}root\.customGroups\)/.test(th), "every custom palette is a row of groups, after Matugen")
assert.ok(/customGroups: root\.customList\.map\(p => \(\{ id: p\.id, name: p\.name, c: PM\.toShell\(p\.colors\), custom: true \}\)\)/.test(th))
assert.ok(/"save-palettes", json\]/.test(th), "saved through theme-state.sh")
const ipc = th.slice(th.indexOf('target: "theme"'))
assert.ok(/function set\(id: string\): void \{[\s\S]*?CP\.findByName\(root\.customStore, id\)/.test(ipc), "ipc set takes a palette's name too")
assert.ok(/function palettes\(\): string/.test(ipc), "ipc palettes lists them")

const ps = code(read("services/PaletteService.qml"))
assert.ok(/function apply\(name, replaceId\)/.test(ps) && /ThemeService\.applyPalette\(root\.colors,/.test(ps))
assert.ok(/ThemeService\.renameCustom\(id, name\)/.test(ps) && /ThemeService\.deleteCustom\(id\)/.test(ps))
assert.ok(!/=== "custom"/.test(ps), "no single \"custom\" id is assumed any more")

const tool = code(read("PaletteTool.qml"))
assert.ok(/function startApply\(\) \{[\s\S]*?PaletteService\.matchId !== ""[\s\S]*?PaletteService\.apply\(\)[\s\S]*?root\.naming = true[\s\S]*?PaletteService\.nextName/.test(tool), "Apply: wear the saved one, or ask for a name with Custom <n> ready")
assert.ok(/primary: true[\s\S]{0,400}onClicked: root\.startApply\(\)/.test(tool))
assert.ok(/PaletteService\.apply\(nameField\.text\)/.test(tool), "Apply as new uses the typed name")
assert.ok(/visible: PaletteService\.wornId !== ""[\s\S]{0,600}PaletteService\.apply\("", PaletteService\.wornId\)/.test(tool), "Replace gives the colours to the worn palette")
assert.ok(/model: PaletteService\.saved[\s\S]{0,200}delegate: PaletteSaved \{/.test(tool), "YOUR PALETTES lists them")
const chip = code(read("PaletteSaved.qml"))
assert.ok(!/ThemeService/.test(chip), "the chip never names ThemeService")
assert.ok(/if \(root\.armed\) \{\s*root\.disarm\(\)\s*PaletteService\.deleteSaved\(root\.paletteId\)/.test(chip), "delete only on the second press")
assert.ok(/onClicked: root\.arm\(\)/.test(chip), "the bin only asks")
assert.ok(/PaletteService\.renameSaved\(root\.paletteId, nameInput\.text\)/.test(chip))

const board = code(read("EditThemeBoard.qml"))
assert.ok(/model: ThemeService\.groups\.filter\(g => g\.custom !== true\)/.test(board) && /text: "CUSTOM"/.test(board) && /model: ThemeService\.customGroups/.test(board), "Edit Desktop lists them under CUSTOM")
assert.ok(/options: ThemeService\.groups\.map/.test(code(read("SettingsPageQuick.qml"))), "Settings > Quick > Colours lists every row, custom ones included")

const pre = code(read("services/DesktopPresetService.qml"))
assert.ok(/theme: root\.themePart\(\)/.test(pre), "a preset saves the theme with its palettes")
assert.ok(/function themePart\(\) \{[\s\S]*?CP\.usedIds\(ThemeService\.current, ThemeService\.screenGroups\)[\s\S]*?t\.palettes = part/.test(pre))
assert.ok(/ThemeService\.adoptPalettes\(d\.theme\.palettes\)[\s\S]{0,200}ThemeService\.setTheme\(CP\.mapId\(ids, d\.theme\.group\)\)/.test(pre), "wearing a preset makes its palettes exist first")
assert.ok(pre.indexOf("SettingsService.applyPreset(d.settings") < pre.indexOf("ThemeService.adoptPalettes("), "after the settings, which hold the monitors' choices")
assert.ok(/digestsOf\(CP\.forDigest\(root\.capture\(\), ThemeService\.customStore\)\)/.test(pre) && /function digestOf\(data\) \{[\s\S]{0,200}CP\.forDigest\(data, ThemeService\.customStore\)/.test(pre), "the worn tick compares palettes by colour")
assert.ok(/tile\.themeInfo\.palettes \? tile\.themeInfo\.palettes\[tile\.themeInfo\.group\]/.test(code(read("EditPresetBoard.qml"))), "a preset tile is drawn in the colours it carries")

console.log("theme_palettes_test: all checks passed")
