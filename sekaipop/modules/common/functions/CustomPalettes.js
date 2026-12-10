.pragma library

// Named custom palettes (issue #164; docs/CUSTOM-PALETTES.md): the Palette tool's Apply
// keeps any number of them, each a theme of its own in the pickers under "Custom".
// Pure functions on plain values, unit-tested with node:
// tests/custom-palettes-test/custom_palettes_unit.js. ThemeService.qml holds the store and
// saves it; nothing here reads or writes a file.
//
// The store, saved as ~/.local/state/sekaipop/custom-palettes.json:
//   { v: 1, next: 3, palettes: [{ id, name, colors: [five "#rrggbb"] }, ...] }
//
// Ids are the theme ids the shell saves (the theme file, theme.screens, presets, ipc):
//   "custom"      the one palette from before there were several (see migrate())
//   "custom-<n>"  every palette made since; `next` only ever goes up, so an id is never
//                 given to a different palette, even after its own was deleted
// Names are what people read, can be changed at any time, and are kept unique (case
// ignored), so two rows in a picker never read the same.

var LEGACY_ID = "custom"
var LEGACY_NAME = "Custom palette"
var NAME_MAX = 40
var SLOTS = 5

// Five valid colours from an array or a "a,b,c,d,e" string, else null. The same rules as
// PaletteMath.parse (the test holds them together); kept here so this file stands alone.
function norm(s) {
    var t = String(s === undefined || s === null ? "" : s).trim().toLowerCase()
    if (t.charAt(0) === "#") t = t.slice(1)
    if (/^[0-9a-f]{3}$/.test(t)) t = t.charAt(0) + t.charAt(0) + t.charAt(1) + t.charAt(1) + t.charAt(2) + t.charAt(2)
    return /^[0-9a-f]{6}$/.test(t) ? "#" + t : ""
}

function colors(v) {
    var arr = typeof v === "string" ? v.split(/[\s,;-]+/).filter(function (x) { return x !== "" }) : (Array.isArray(v) ? v : [])
    if (arr.length !== SLOTS) return null
    var out = []
    for (var i = 0; i < SLOTS; i++) {
        var h = norm(arr[i])
        if (h === "") return null
        out.push(h)
    }
    return out
}

function sameColors(a, b) {
    var x = colors(a), y = colors(b)
    return !!x && !!y && x.join(",") === y.join(",")
}

function isId(id) {
    return id === LEGACY_ID || (typeof id === "string" && /^custom-[1-9][0-9]{0,8}$/.test(id))
}

// The number in "custom-<n>" (0 for "custom" and anything else).
function idNumber(id) {
    return typeof id === "string" && /^custom-[1-9][0-9]{0,8}$/.test(id) ? parseInt(id.slice(7), 10) : 0
}

// A name as it is kept: one line, no control characters, spaces collapsed, at most
// NAME_MAX characters. "" when nothing is left.
function cleanName(s) {
    var t = String(s === undefined || s === null ? "" : s).replace(/[\u0000-\u001f\u007f]+/g, " ").replace(/\s+/g, " ").trim()
    return t.slice(0, NAME_MAX).trim()
}

function empty() {
    return { next: 1, palettes: [] }
}

function copy(store) {
    return { next: store.next, palettes: store.palettes.slice() }
}

// The store from the saved file's text, or, when there is no readable file, from the one
// palette of before (the `custom-palette` file, "c1,c2,c3,c4,c5"): that becomes the first
// named palette, "Custom palette", with the id "custom", so a theme, a monitor or a preset
// already wearing "custom" goes on wearing it.
function load(jsonText, legacyText) {
    var text = String(jsonText === undefined || jsonText === null ? "" : jsonText).trim()
    if (text !== "") {
        var j = null
        try {
            j = JSON.parse(text)
        } catch (e) {
            j = null
        }
        if (j && typeof j === "object" && !Array.isArray(j) && Array.isArray(j.palettes))
            return clean(j)
    }
    return migrate(legacyText)
}

function migrate(legacyText) {
    var c = colors(String(legacyText === undefined || legacyText === null ? "" : legacyText).trim())
    if (!c)
        return empty()
    return { next: 1, palettes: [{ id: LEGACY_ID, name: LEGACY_NAME, colors: c }] }
}

// A saved object made safe: entries with a bad id, a repeated id or bad colours are
// dropped, names are cleaned (an empty one gets "Custom <n>") and made unique, and `next`
// is past every id in use.
function clean(j) {
    var out = empty()
    var n = typeof j.next === "number" && isFinite(j.next) ? Math.max(1, Math.floor(j.next)) : 1
    for (var i = 0; i < j.palettes.length; i++) {
        var p = j.palettes[i]
        if (!p || typeof p !== "object" || !isId(p.id) || find(out, p.id))
            continue
        var c = colors(p.colors)
        if (!c)
            continue
        var nm = cleanName(p.name)
        nm = nm === "" ? nextName(out) : uniqueName(out, nm, "")
        out.palettes.push({ id: p.id, name: nm, colors: c })
        n = Math.max(n, idNumber(p.id) + 1)
    }
    out.next = n
    return out
}

function serialize(store) {
    return JSON.stringify({ v: 1, next: store.next, palettes: store.palettes })
}

function find(store, id) {
    for (var i = 0; i < store.palettes.length; i++)
        if (store.palettes[i].id === id)
            return store.palettes[i]
    return null
}

function findByColors(store, cs) {
    var c = colors(cs)
    if (!c)
        return null
    for (var i = 0; i < store.palettes.length; i++)
        if (store.palettes[i].colors.join(",") === c.join(","))
            return store.palettes[i]
    return null
}

// A palette by its name (case ignored), for `ipc call theme set <name>`.
function findByName(store, name) {
    var k = cleanName(name).toLowerCase()
    if (k === "")
        return null
    for (var i = 0; i < store.palettes.length; i++)
        if (store.palettes[i].name.toLowerCase() === k)
            return store.palettes[i]
    return null
}

function nameTaken(store, name, exceptId) {
    var k = cleanName(name).toLowerCase()
    for (var i = 0; i < store.palettes.length; i++) {
        var p = store.palettes[i]
        if (p.id !== exceptId && p.name.toLowerCase() === k)
            return true
    }
    return false
}

// `name`, or "name 2", "name 3"... when another palette has it.
function uniqueName(store, name, exceptId) {
    if (!nameTaken(store, name, exceptId))
        return name
    for (var n = 2; ; n++) {
        var tail = " " + n
        var t = name.slice(0, NAME_MAX - tail.length).trim() + tail
        if (!nameTaken(store, t, exceptId))
            return t
    }
}

// The name a new palette is offered: "Custom 1", or the first "Custom <n>" not in use.
function nextName(store) {
    for (var n = 1; ; n++) {
        if (!nameTaken(store, "Custom " + n, ""))
            return "Custom " + n
    }
}

// A new palette. { store, id }, or null when the colours aren't five colours. An empty
// name gets nextName(); a name in use gets a number after it.
function add(store, name, cs) {
    var c = colors(cs)
    if (!c)
        return null
    var nm = cleanName(name)
    nm = nm === "" ? nextName(store) : uniqueName(store, nm, "")
    var id = "custom-" + store.next
    var out = copy(store)
    out.next = store.next + 1
    out.palettes.push({ id: id, name: nm, colors: c })
    return { store: out, id: id }
}

// The store with palette `id` renamed, or null: no such palette, an empty name, or a
// name another palette has (case ignored; its own name in other case is fine).
function rename(store, id, name) {
    var nm = cleanName(name)
    if (nm === "" || !find(store, id) || nameTaken(store, nm, id))
        return null
    var out = copy(store)
    out.palettes = store.palettes.map(function (p) { return p.id === id ? { id: p.id, name: nm, colors: p.colors } : p })
    return out
}

// The store with palette `id` wearing new colours (the tool's "Replace"), or null.
function recolor(store, id, cs) {
    var c = colors(cs)
    if (!c || !find(store, id))
        return null
    var out = copy(store)
    out.palettes = store.palettes.map(function (p) { return p.id === id ? { id: p.id, name: p.name, colors: c } : p })
    return out
}

// The store without palette `id`, or null when there is no such palette. `next` stays.
function remove(store, id) {
    if (!find(store, id))
        return null
    var out = copy(store)
    out.palettes = store.palettes.filter(function (p) { return p.id !== id })
    return out
}

// What the shell wears once palette `removedId` is deleted: the default theme if it was
// wearing that one, else what it wears.
function fallback(current, removedId, defaultId) {
    return current === removedId ? defaultId : current
}

// theme.screens ({ monitor: theme id }) without the monitors wearing `id`: they follow the
// main monitor again. A new object.
function screensWithout(map, id) {
    var out = {}
    for (var k in map)
        if (map[k] !== id)
            out[k] = map[k]
    return out
}

// ===== desktop presets (DesktopPresetService.qml) =====
// A preset carries the colours of the palettes it wears (theme.palettes), as it carries
// its pictures, so it wears the same colours after a palette was renamed, recoloured or
// deleted, and on a machine that never had it.

// { id: { name, colors } } for the custom ids among `ids` that are in the store.
function presetPart(store, ids) {
    var out = {}
    for (var i = 0; i < ids.length; i++) {
        var p = find(store, ids[i])
        if (p && !out[p.id])
            out[p.id] = { name: p.name, colors: p.colors.slice() }
    }
    return out
}

// Make the palettes of a preset's part exist here. { store, map }, `map` taking each of the
// preset's ids to the id to wear here:
//   1. a palette here with the same colours: that one (whatever it is called now)
//   2. else, the preset's id is free here: the palette comes back under it (and `next`
//      moves past it, so it is never handed out again)
//   3. else (the id is another palette now): a new palette, with a new id
// Entries with a bad id or bad colours are left out of the map.
function adopt(store, part) {
    var out = copy(store)
    var map = {}
    if (!part || typeof part !== "object" || Array.isArray(part))
        return { store: out, map: map }
    var ids = Object.keys(part).sort()
    for (var i = 0; i < ids.length; i++) {
        var pid = ids[i]
        var e = part[pid]
        var c = e && typeof e === "object" ? colors(e.colors) : null
        if (!isId(pid) || !c)
            continue
        var same = findByColors(out, c)
        if (same) {
            map[pid] = same.id
            continue
        }
        if (!find(out, pid)) {
            var nm = cleanName(e.name)
            nm = nm === "" ? nextName(out) : uniqueName(out, nm, "")
            out.palettes = out.palettes.concat([{ id: pid, name: nm, colors: c }])
            out.next = Math.max(out.next, idNumber(pid) + 1)
            map[pid] = pid
            continue
        }
        var r = add(out, e.name, c)
        out = r.store
        map[pid] = r.id
    }
    return { store: out, map: map }
}

function mapId(map, id) {
    return map && typeof map[id] === "string" ? map[id] : id
}

function remapScreens(screens, map) {
    var out = {}
    for (var k in screens)
        out[k] = mapId(map, screens[k])
    return out
}

// The custom ids worn by the main theme and by the monitors, without repeats.
function usedIds(current, screens) {
    var out = []
    if (isId(current))
        out.push(current)
    for (var k in screens)
        if (isId(screens[k]) && out.indexOf(screens[k]) < 0)
            out.push(screens[k])
    return out
}

// ===== is this preset what the desktop wears? =====
// A custom id stands for its colours there: "custom:#..,#..". `part` (a preset's own
// palettes) is asked first, then the store; an id found in neither stays as it is.
function signature(id, part, store) {
    if (!isId(id))
        return id
    var c = part && typeof part === "object" && part[id] ? colors(part[id].colors) : null
    if (!c) {
        var p = find(store, id)
        c = p ? p.colors : null
    }
    return c ? "custom:" + c.join(",") : id
}

// A preset (or a capture()) as it is compared: `theme.palettes` left out, and the custom
// ids in theme.group and the theme.screens setting replaced by their colours, so a
// palette that was renamed, or came back under another id, still counts as the same look.
// A new object; `data` is not touched.
function forDigest(data, store) {
    if (!data || typeof data !== "object")
        return data
    var out = {}
    for (var k in data)
        out[k] = data[k]
    var part = data.theme && typeof data.theme === "object" ? data.theme.palettes : null
    if (data.theme && typeof data.theme === "object") {
        var t = {}
        for (var tk in data.theme)
            if (tk !== "palettes")
                t[tk] = data.theme[tk]
        if (typeof t.group === "string")
            t.group = signature(t.group, part, store)
        out.theme = t
    }
    if (data.settings && typeof data.settings === "object" && typeof data.settings["theme.screens"] === "string") {
        var s = {}
        for (var sk in data.settings)
            s[sk] = data.settings[sk]
        var m = null
        try {
            m = JSON.parse(s["theme.screens"])
        } catch (e) {
            m = null
        }
        if (m && typeof m === "object" && !Array.isArray(m)) {
            var names = Object.keys(m).sort()
            var mm = {}
            for (var i = 0; i < names.length; i++)
                mm[names[i]] = typeof m[names[i]] === "string" ? signature(m[names[i]], part, store) : m[names[i]]
            s["theme.screens"] = JSON.stringify(mm)
        }
        out.settings = s
    }
    return out
}
