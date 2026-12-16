// The shell's own font (issue #162; docs/SHELL-FONT.md): the rules in ShellFont.js, the
// wiring (Quickshell can't run here, so the QML is read as text), and two guards that fail
// when a text stops following the shell font: a font family written out by hand, and a
// text that names no family at all (it would be drawn in Qt's default, not the shell font).
//   node tests/shell-font-test/shell_font_test.js
const fs = require("fs"), path = require("path"), assert = require("assert")
const top = path.join(__dirname, "..", "..")
const read = f => fs.readFileSync(require("../lib/locate")(f), "utf8")

let checks = 0
const ok = (c, m) => { assert.ok(c, m); checks++ }
const eq = (a, b, m) => { assert.deepStrictEqual(a, b, m); checks++ }

// ---------- the rules ----------
const SF = {}
new Function("SF", read("modules/common/functions/ShellFont.js").replace(".pragma library", "")
    + ";Object.assign(SF,{DEFAULT_FAMILY,DEFAULT_BOLD_STYLE,clean,find,resolve,missing,boldStyle})")(SF)
const installed = ["Google Sans Flex", "Inter", "Noto Sans", "JetBrains Mono", "Material Symbols Rounded"]

eq(SF.DEFAULT_FAMILY, "Google Sans Flex", "the default is the font the shell was designed in")
eq(SF.DEFAULT_BOLD_STYLE, "ExtraBold")
eq(SF.resolve("", installed), "Google Sans Flex", "nothing chosen: the default")
eq(SF.resolve("   ", installed), "Google Sans Flex", "spaces only: the default")
eq(SF.resolve(undefined, installed), "Google Sans Flex", "no setting: the default")
eq(SF.resolve(42, installed), "Google Sans Flex", "not a string: the default")
eq(SF.resolve("Inter", installed), "Inter", "an installed font is used")
eq(SF.resolve("  noto sans ", installed), "Noto Sans", "any case and spaces: spelled as installed")
eq(SF.resolve("Comic Neue", installed), "Google Sans Flex", "not installed: the default")
eq(SF.resolve("Comic Neue", installed, "Fallback"), "Fallback", "the fallback can be given")
eq(SF.resolve("Inter", []), "Google Sans Flex", "no list: the default")
eq(SF.resolve("Inter", null), "Google Sans Flex")
eq(SF.resolve("Int", installed), "Google Sans Flex", "a part of a name is not a font")
ok(!SF.missing("", installed), "nothing chosen is not missing")
ok(!SF.missing("inter", installed), "an installed one is not missing")
ok(SF.missing("Comic Neue", installed), "a font that isn't there is")
eq(SF.boldStyle("Google Sans Flex"), "ExtraBold", "the default font keeps its named bold style")
eq(SF.boldStyle("google sans flex"), "ExtraBold")
eq(SF.boldStyle("Inter"), "", "another font: no style name, the weight picks")
eq(SF.boldStyle("Inter", "Inter", "Black"), "Black", "the defaults can be given")

// ---------- the wiring ----------
const themeSet = read("modules/common/ThemeSet.qml")
ok(themeSet.includes('import "functions/ShellFont.js" as SF'), "ThemeSet imports ShellFont.js")
ok(/readonly property string fontFamily: SF\.resolve\(SettingsService\.get\("appearance\.shellFont"\), Qt\.fontFamilies\(\), defaultFontFamily\)/.test(themeSet),
    "ThemeSet.fontFamily is the chosen font when Qt has it, else the default")
ok(/readonly property string defaultFontFamily: SF\.DEFAULT_FAMILY/.test(themeSet), "ThemeSet names the default")
ok(/readonly property string fontStyleBold: SF\.boldStyle\(fontFamily,/.test(themeSet), "the bold style follows the font")
ok(/maker: Component \{\s*ThemeSet \{\}/.test(read("modules/common/Theme.qml")), "a monitor's own theme is a ThemeSet too, so it follows the same setting")

const settings = read("services/SettingsService.qml")
ok(/"appearance\.shellFont": "",/.test(settings), "the setting exists, empty (the default font) out of the box")
// ipc call options set appearance.shellFont "<family>": a string default takes the text as it is.
const ipc = settings.slice(settings.indexOf('target: "options"'))
ok(/function set\(key: string, value: string\)[\s\S]*?else\s+root\.set\(key, value\)/.test(ipc), "options set passes a string setting through")

// A preset is a look, so the font travels with it: it must not be one of the keys a preset leaves alone.
const presets = read("services/DesktopPresetService.qml")
const list = name => {
    const s = presets.slice(presets.indexOf("readonly property var " + name))
    return [...s.slice(0, s.indexOf("]")).matchAll(/"([^"]+)"/g)].map(m => m[1])
}
const keepExact = list("keepExact"), keepPrefix = list("keepPrefix")
ok(keepExact.length > 10 && keepPrefix.length > 3, "found the preset's keep lists")
ok(!keepExact.includes("appearance.shellFont") && !keepPrefix.some(p => "appearance.shellFont".startsWith(p)),
    "a preset carries the shell font")
ok(keepPrefix.includes("appFonts."), "the app fonts stay out of presets, as before")

const page = read("modules/sekai/settings/SettingsPageDesktop.qml")
const card = page.slice(page.indexOf('title: "Shell font"'), page.indexOf('title: "App fonts"'))
ok(card.length > 0 && page.indexOf('title: "Shell font"') < page.indexOf('title: "App fonts"'), "Settings > Desktop has Shell font, before App fonts")
ok(card.includes("AppFontService.matches(page.shellFontQuery, false, 8)"), "it searches the App fonts' list of installed fonts")
ok(card.includes("AppFontService.exact(text, false)"), "a whole name typed and Enter picks it")
ok((card.match(/SettingsService\.set\("appearance\.shellFont", /g) || []).length >= 3, "picking, Enter, clearing and Use the shell's own set it")
ok(card.includes("SF.missing(chosen, Qt.fontFamilies())"), "it says when the chosen font can't be used")

ok(/Type: `fontFamily`/.test(fs.readFileSync(path.join(top, "..", "docs", "PLUGINS.md"), "utf8")), "plugins read the font from the theme")

// ---------- guard 1: no font family written out by hand ----------
// A text's family comes from the theme (fontFamily, or iconFont for icon glyphs). These are
// the only families allowed written out, each for a reason docs/SHELL-FONT.md gives.
const ALLOWED_FAMILIES = new Set(["monospace"])
// Where a family name may be a string: the theme's own definitions.
const DEFINES_FONTS = new Set(["modules/common/functions/ShellFont.js", "modules/common/ThemeSet.qml"])

function walk(dir, out) {
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
        if (e.name === "tests" || e.name.startsWith(".")) continue
        const p = path.join(dir, e.name)
        if (e.isDirectory()) walk(p, out)
        else if (/\.(qml|js)$/.test(e.name)) out.push(p)
    }
    return out
}
const files = walk(top, []).concat(walk(path.join(top, "..", "examples"), []))
const rel = f => path.relative(top, f).split(path.sep).join("/")
ok(files.length > 150, "found the shell's files (" + files.length + ")")

const strip = line => line.replace(/(^|\s)\/\/.*$/, "")
const literals = line => [...line.matchAll(/"((?:[^"\\]|\\.)*)"/g)].map(m => m[1])
const bad = []
for (const f of files) {
    const r = rel(f)
    if (DEFINES_FONTS.has(r)) continue
    fs.readFileSync(f, "utf8").split("\n").forEach((raw, i) => {
        const line = strip(raw)
        const where = r + ":" + (i + 1) + ": " + raw.trim()
        // The code around the strings, so a word inside one (an emoji's name) isn't a property.
        const code = line.replace(/"(?:[^"\\]|\\.)*"/g, '""')
        if (/\bfamily\s*[:=]/.test(code)) {
            if (literals(line).some(l => !ALLOWED_FAMILIES.has(l))) bad.push(where)
        }
        // A canvas font is CSS text ("700 11px 'Family'"): it has to take the family from the theme.
        else if (/\.font\s*=/.test(code) && literals(line).length > 0 && !/\.(fontFamily|iconFont)\b/.test(code))
            bad.push(where)
        else if (/Qt\.font\(/.test(code)) bad.push(where + "  (Qt.font: use font.family: mt.fontFamily)")
        // A family kept in a property of its own and handed on later.
        else if (/property\s+string\s+\w*(font|Font|family|Family)\w*\s*:/.test(code) && literals(line).some(l => l !== ""))
            bad.push(where)
        // The default's name on its own, wherever it is kept (a credit that mentions it is fine).
        if (literals(line).includes("Google Sans Flex")) bad.push(where + "  (the default lives in ShellFont.js)")
    })
}
eq(bad, [], "no font family written out by hand (route it through the theme's fontFamily, or add it to the allowed list with a reason in docs/SHELL-FONT.md)")

// The deliberate ones are still where docs/SHELL-FONT.md says they are.
const monoFiles = files.filter(f => /family:\s*[^\n]*("monospace"|\bfontMono\b)/.test(fs.readFileSync(f, "utf8"))).map(rel).sort()
ok(monoFiles.length >= 10, "the monospace texts (" + monoFiles.length + " files)")
ok(read("modules/common/ThemeSet.qml").includes('readonly property string iconFont: "Material Symbols Rounded"'), "the icon font is the theme's iconFont")

// ---------- guard 2: no text that names no family ----------
// A Text that sets no font.family is drawn in Qt's default font and doesn't follow the shell
// font. These are the ones allowed, by file, and why:
const NO_FAMILY_OK = {
    // ◀ ▶ ⚙: symbols, drawn by whichever installed font has them.
    "modules/sekai/equalizer/PadScreen.qml": 3,
    // the emoji themselves, drawn by the emoji font.
    "modules/sekai/launcher/EmojiCard.qml": 2,
    // its font is an alias: each SettingsMarquee sets font.family where it is used.
    "modules/sekai/quickPanel/SettingsMarquee.qml": 1
}
const TEXTS = /^\s*(Text|TextInput|TextField|TextEdit|TextArea|TextMetrics|FontMetrics)\s*\{/
// Only the element's own lines (depth 1), not its children's.
function ownBody(src, open) {
    let d = 0, out = ""
    for (let j = open; j < src.length; j++) {
        const c = src[j]
        if (c === "{") { d++; if (d === 1) continue }
        else if (c === "}") { d--; if (d === 0) break }
        if (d === 1) out += c
    }
    return out
}
const noFamily = {}
for (const f of files) {
    if (!f.endsWith(".qml")) continue
    const src = fs.readFileSync(f, "utf8")
    let at = 0
    for (const line of src.split("\n")) {
        if (TEXTS.test(line)) {
            const body = ownBody(src, at + line.indexOf("{"))
            if (!/\bfont\.family\s*:|\bfamily\s*:|\bfont\s*:/.test(body))
                noFamily[rel(f)] = (noFamily[rel(f)] || 0) + 1
        }
        at += line.length + 1
    }
}
eq(noFamily, NO_FAMILY_OK, "every text names its font (font.family: mt.fontFamily), except the ones listed with a reason")

console.log("shell_font_test: ok (" + checks + " checks)")
