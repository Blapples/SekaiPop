// node tests/custom-palettes-test/custom_palettes_unit.js   (run from the sekaipop folder)
// CustomPalettes.js (issue #164; docs/CUSTOM-PALETTES.md): the store of named custom
// palettes, the move from the one palette of before, and what presets do with them.
const fs = require("fs"), assert = require("assert")
const locate = require("../lib/locate.js")
const load = (file, names) => new Function(fs.readFileSync(locate(file), "utf8").replace(".pragma library", "") + "; return { " + names.join(", ") + " }")()
const CP = load("modules/common/functions/CustomPalettes.js", ["LEGACY_ID", "LEGACY_NAME", "NAME_MAX", "colors", "sameColors", "isId", "idNumber", "cleanName", "empty", "load", "migrate", "clean", "serialize",
    "find", "findByColors", "findByName", "nameTaken", "uniqueName", "nextName", "add", "rename", "recolor", "remove", "fallback", "screensWithout",
    "presetPart", "adopt", "mapId", "remapScreens", "usedIds", "signature", "forDigest"])
const PM = load("modules/common/functions/PaletteMath.js", ["parse"])

const A = ["#111111", "#222222", "#333333", "#444444", "#555555"]
const B = ["#04feee", "#00ffcb", "#555473", "#232235", "#d9fff6"]
const C = ["#ff0000", "#00ff00", "#0000ff", "#ffff00", "#00ffff"]
const D = ["#abcdef", "#123456", "#fedcba", "#654321", "#0f0f0f"]

// ---------- colours: the same rules as PaletteMath.parse ----------
for (const v of [A, B, "#111,#222,#333,#444,#555", " #ABCDEF ,#123456;#fedcba-#654321 #0f0f0f", ["#1", "#2", "#3", "#4", "#5"], A.slice(0, 4), A.concat(["#666666"]), null, undefined, 5, "", ["zz", "#111111", "#111111", "#111111", "#111111"]])
    assert.deepStrictEqual(CP.colors(v), PM.parse(v), "colors() agrees with PaletteMath.parse for " + JSON.stringify(v))
assert.ok(CP.sameColors(A, "#111,#222,#333,#444,#555")); assert.ok(!CP.sameColors(A, B)); assert.ok(!CP.sameColors(null, null))

// ---------- ids and names ----------
for (const id of ["custom", "custom-1", "custom-42"]) assert.ok(CP.isId(id), id)
for (const id of ["custom-0", "custom-01", "custom-", "Custom", "vs", "matugen", "custom-1x", "", null, 3]) assert.ok(!CP.isId(id), String(id))
assert.strictEqual(CP.idNumber("custom-17"), 17); assert.strictEqual(CP.idNumber("custom"), 0)
assert.strictEqual(CP.cleanName("  Night\n\tdesk  "), "Night desk"); assert.strictEqual(CP.cleanName("\u0001\u0002"), "")
assert.strictEqual(CP.cleanName("x".repeat(90)).length, CP.NAME_MAX); assert.strictEqual(CP.cleanName(null), "")

// ---------- migration: the one palette of before becomes "Custom palette", id "custom" ----------
let s = CP.load("", A.join(","))
assert.deepStrictEqual(s, { next: 1, palettes: [{ id: "custom", name: "Custom palette", colors: A }] }, "legacy file migrates")
assert.deepStrictEqual(CP.load("", "#111,#222,#333,#444,#555\n"), s, "legacy short hex and newline")
assert.deepStrictEqual(CP.load(undefined, undefined), CP.empty(), "nothing saved: empty")
assert.deepStrictEqual(CP.load("", "garbage"), CP.empty(), "an unreadable legacy file: empty")
assert.deepStrictEqual(CP.load("{ not json", A.join(",")), s, "an unreadable new file falls back to the legacy one")
// once the new file exists, the legacy one is not read (a palette deleted there stays deleted)
const saved = CP.serialize({ next: 3, palettes: [{ id: "custom-2", name: "Night", colors: B }] })
assert.deepStrictEqual(CP.load(saved, A.join(",")), { next: 3, palettes: [{ id: "custom-2", name: "Night", colors: B }] }, "the new file wins")
assert.deepStrictEqual(CP.load(CP.serialize(CP.empty()), A.join(",")), CP.empty(), "an empty new file stays empty")
assert.deepStrictEqual(JSON.parse(saved).v, 1)
// a saved file is cleaned: bad ids, repeated ids, bad colours dropped; names fixed; next past every id
const messy = JSON.stringify({ next: 2, palettes: [
    { id: "custom-5", name: "  Day ", colors: A }, { id: "custom-5", name: "Twin", colors: B }, { id: "vs", name: "x", colors: B },
    { id: "custom-3", name: "day", colors: C }, { id: "custom-4", name: "", colors: D }, { id: "custom-6", name: "Bad", colors: ["#1"] }, null] })
assert.deepStrictEqual(CP.load(messy, ""), { next: 6, palettes: [
    { id: "custom-5", name: "Day", colors: A }, { id: "custom-3", name: "day 2", colors: C }, { id: "custom-4", name: "Custom 1", colors: D }] })

// ---------- add / rename / recolor / remove ----------
s = CP.load("", A.join(","))
assert.strictEqual(CP.nextName(s), "Custom 1")
let r = CP.add(s, "", B)
assert.strictEqual(r.id, "custom-1"); assert.strictEqual(CP.find(r.store, "custom-1").name, "Custom 1"); assert.strictEqual(r.store.next, 2)
assert.strictEqual(s.palettes.length, 1, "add does not edit the store it was given")
s = r.store
assert.strictEqual(CP.nextName(s), "Custom 2")
r = CP.add(s, "custom 1", C); assert.strictEqual(CP.find(r.store, r.id).name, "custom 1 2", "a taken name gets a number")
r = CP.add(s, "  Sunset  ", C); assert.strictEqual(r.id, "custom-2"); s = r.store
assert.strictEqual(CP.add(s, "x", ["#1"]), null, "not five colours")
assert.strictEqual(CP.findByColors(s, "#04feee,#00ffcb,#555473,#232235,#d9fff6").id, "custom-1")
assert.strictEqual(CP.findByColors(s, D), null)
assert.strictEqual(CP.findByName(s, "sunset").id, "custom-2"); assert.strictEqual(CP.findByName(s, ""), null)

assert.strictEqual(CP.rename(s, "custom-2", "Custom palette"), null, "another palette's name")
assert.strictEqual(CP.rename(s, "custom-2", "  "), null, "empty")
assert.strictEqual(CP.rename(s, "custom-9", "X"), null, "no such palette")
let s2 = CP.rename(s, "custom-2", "SUNSET"); assert.strictEqual(CP.find(s2, "custom-2").name, "SUNSET", "its own name in other capitals")
s2 = CP.rename(s, "custom", "Old faithful")
assert.deepStrictEqual(CP.find(s2, "custom"), { id: "custom", name: "Old faithful", colors: A }, "renaming keeps the id and colours")
assert.strictEqual(CP.find(s, "custom").name, "Custom palette", "not edited in place")

s2 = CP.recolor(s, "custom-2", D); assert.deepStrictEqual(CP.find(s2, "custom-2").colors, D); assert.strictEqual(CP.find(s2, "custom-2").name, "Sunset")
assert.strictEqual(CP.recolor(s, "nope", D), null); assert.strictEqual(CP.recolor(s, "custom-2", ["x"]), null)

s2 = CP.remove(s, "custom-1")
assert.deepStrictEqual(s2.palettes.map(p => p.id), ["custom", "custom-2"]); assert.strictEqual(s2.next, 3, "next never goes back")
assert.strictEqual(CP.add(s2, "", D).id, "custom-3", "a deleted id is not handed out again")
assert.strictEqual(CP.remove(s, "nope"), null)
assert.strictEqual(CP.fallback("custom-1", "custom-1", "vs"), "vs"); assert.strictEqual(CP.fallback("mmj", "custom-1", "vs"), "mmj")
assert.deepStrictEqual(CP.screensWithout({ "DP-1": "custom-1", "HDMI-A-1": "mmj", "DP-3": "custom-1" }, "custom-1"), { "HDMI-A-1": "mmj" })

// the store survives a save and a load unchanged
assert.deepStrictEqual(CP.load(CP.serialize(s), ""), s)

// ---------- presets ----------
assert.deepStrictEqual(CP.usedIds("custom-2", { "DP-1": "custom", "DP-2": "mmj", "DP-3": "custom-2" }), ["custom-2", "custom"])
assert.deepStrictEqual(CP.usedIds("vs", {}), [])
const part = CP.presetPart(s, ["custom-2", "custom", "custom-7"])
assert.deepStrictEqual(part, { "custom-2": { name: "Sunset", colors: C }, custom: { name: "Custom palette", colors: A } }, "only palettes that exist")

// 1. same colours here (under another id and name): that one
let here = { next: 9, palettes: [{ id: "custom-8", name: "Mine", colors: C }] }
let ad = CP.adopt(here, { "custom-2": { name: "Sunset", colors: C } })
assert.deepStrictEqual(ad.map, { "custom-2": "custom-8" }); assert.deepStrictEqual(ad.store, here, "nothing new made")
// 2. the id is free here (deleted, or another machine): it comes back under it, and next moves past it
here = { next: 1, palettes: [] }
ad = CP.adopt(here, { "custom-4": { name: "Sunset", colors: C } })
assert.deepStrictEqual(ad.map, { "custom-4": "custom-4" }); assert.deepStrictEqual(ad.store, { next: 5, palettes: [{ id: "custom-4", name: "Sunset", colors: C }] })
assert.strictEqual(CP.add(ad.store, "", D).id, "custom-5", "and is never handed out again")
// 3. the id is another palette here: a new palette, new id, name kept unique
here = { next: 5, palettes: [{ id: "custom-4", name: "Sunset", colors: D }] }
ad = CP.adopt(here, { "custom-4": { name: "Sunset", colors: C } })
assert.deepStrictEqual(ad.map, { "custom-4": "custom-5" }); assert.deepStrictEqual(CP.find(ad.store, "custom-5"), { id: "custom-5", name: "Sunset 2", colors: C })
assert.deepStrictEqual(CP.find(ad.store, "custom-4").colors, D, "the palette here is untouched")
// the legacy id travels too
ad = CP.adopt(CP.empty(), { custom: { name: "Custom palette", colors: A } }); assert.deepStrictEqual(ad.map, { custom: "custom" })
// junk in a preset is left out
ad = CP.adopt(CP.empty(), { vs: { name: "x", colors: A }, "custom-2": { name: "x", colors: ["#1"] }, "custom-3": null })
assert.deepStrictEqual(ad.map, {}); assert.deepStrictEqual(ad.store, CP.empty())
assert.deepStrictEqual(CP.adopt(CP.empty(), null).map, {}); assert.deepStrictEqual(CP.adopt(CP.empty(), [1]).map, {})
assert.strictEqual(CP.mapId({ "custom-2": "custom-8" }, "custom-2"), "custom-8"); assert.strictEqual(CP.mapId({}, "vs"), "vs")
assert.deepStrictEqual(CP.remapScreens({ "DP-1": "custom-2", "DP-2": "mmj" }, { "custom-2": "custom-8" }), { "DP-1": "custom-8", "DP-2": "mmj" })

// ---------- is this preset what the desktop wears? ----------
// A preset made on another machine, worn here under another id, still matches the live look.
const preset = { _meta: { name: "P" }, theme: { group: "custom-2", mode: "dark", palettes: { "custom-2": { name: "Sunset", colors: C }, custom: { name: "Old", colors: A } } },
    settings: { "theme.screens": JSON.stringify({ "DP-2": "custom", "DP-1": "mmj" }), "bar.x": 1 } }
const store = { next: 10, palettes: [{ id: "custom-8", name: "Mine", colors: C }, { id: "custom-9", name: "Old", colors: A }] }
const live = { theme: { group: "custom-8", mode: "dark", palettes: CP.presetPart(store, ["custom-8", "custom-9"]) },
    settings: { "theme.screens": JSON.stringify({ "DP-1": "mmj", "DP-2": "custom-9" }), "bar.x": 1 } }
const dp = CP.forDigest(preset, store), dl = CP.forDigest(live, store)
assert.deepStrictEqual(dp.theme, dl.theme, "same colours, same theme part"); assert.ok(!("palettes" in dp.theme))
assert.strictEqual(dp.settings["theme.screens"], dl.settings["theme.screens"], "monitors compared by colours, keys sorted")
assert.strictEqual(dp.theme.group, "custom:" + C.join(","))
assert.ok(preset.theme.palettes && typeof preset.settings["theme.screens"] === "string" && preset.theme.group === "custom-2", "forDigest does not edit its input")
// different colours: different
assert.notDeepStrictEqual(CP.forDigest({ theme: { group: "custom-2", palettes: { "custom-2": { colors: D } } } }, store).theme, dl.theme)
// a preset from before (no palettes): "custom" stands for the palette that id is here
const oldStore = { next: 1, palettes: [{ id: "custom", name: "Custom palette", colors: A }] }
assert.deepStrictEqual(CP.forDigest({ theme: { group: "custom", mode: "light" } }, oldStore).theme, CP.forDigest({ theme: { group: "custom", mode: "light", palettes: CP.presetPart(oldStore, ["custom"]) } }, oldStore).theme)
// other themes and odd settings pass through
assert.deepStrictEqual(CP.forDigest({ theme: { group: "vs", mode: "dark" }, settings: { "theme.screens": "" } }, store), { theme: { group: "vs", mode: "dark" }, settings: { "theme.screens": "" } })
assert.strictEqual(CP.signature("custom-77", null, store), "custom-77", "an id found nowhere stays")
assert.strictEqual(CP.forDigest(null, store), null)

console.log("custom_palettes_unit: all checks passed")
