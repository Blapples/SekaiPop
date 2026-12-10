// QML refuses to load a file that declares a property with the name of one of Item's FINAL
// properties: `readonly property real left: ...` inside an Item gives
//   Cannot override FINAL property
// and the whole type, and everything that uses it up the chain (the lockscreen: LockCalendar ->
// LockHost -> LockRing -> Lockscreen -> shell.qml), is "unavailable", so the shell does not
// start. Node cannot load QML, so this reads every .qml file for such a declaration.
//
// The names are Qt 6.12's FINAL members of QQuickItem (listed by loading
// `Item { readonly property real NAME: 1 }` for each of its properties). A newer Qt may
// add more; add them here when the shell says "Cannot override FINAL property" for a name
// that is not in the list.
//
// A declaration is only a problem in an object that is an Item (Rectangle, Text, Row, ...).
// In a QtObject / Scope / Singleton / Process / Timer the name is free: the check finds the
// object each declaration sits in (by its braces) and skips those types (NOT_ITEM below). Any
// other type, a component of the shell's own included, is taken to be an Item. A file that
// still needs an exception goes in `allow`, with the reason.
const fs = require("fs")
const path = require("path")
const assert = require("assert")

const FINAL = ["activeFocus", "activeFocusOnTab", "anchors", "baseline", "bottom", "childrenRect", "focus", "height",
    "horizontalCenter", "layer", "left", "opacity", "parent", "right", "top", "transform", "verticalCenter",
    "visible", "width", "x", "y", "z"]
const allow = {}   // "relative/path.qml": "reason"

// Types that are not Items: a declaration directly inside one of these may use any name.
const NOT_ITEM = ["QtObject", "Scope", "Singleton", "Process", "Timer", "Connections", "Binding", "Variants",
    "IpcHandler", "FileView", "PersistentProperties"]
const DECL = /^\s*(?:required\s+|readonly\s+|default\s+)*property\s+(?:alias\s+)?[\w.<>]+\s+(\w+)/

// Blanks out comments and string contents (keeping every newline, so line numbers hold).
function codeOnly(src) {
    return src.replace(/\/\*[\s\S]*?\*\/|\/\/[^\n]*|"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|`(?:[^`\\]|\\.)*`/g,
        m => m.replace(/[^\n]/g, " "))
}
// Every declaration of a FINAL name, with the type of the object it is declared in.
function finalDecls(src) {
    const out = [], stack = []     // stack: the type of each open `{` ("" = not an object: JS, a group)
    const code = codeOnly(src).split("\n")
    src.split("\n").forEach((line, i) => {
        const m = line.match(DECL)
        if (m && FINAL.includes(m[1])) out.push({ line: i + 1, name: m[1], type: stack.length ? stack[stack.length - 1] : "" })
        const c = code[i]
        for (let j = 0; j < c.length; j++) {
            if (c[j] === "{") {
                const t = /([A-Z][\w.]*)\s*$/.exec(c.slice(0, j))
                stack.push(t ? t[1].split(".").pop() : "")
            } else if (c[j] === "}") stack.pop()
        }
    })
    return out
}

const root = path.join(__dirname, "..", "..")
const found = []
function walk(dir) {
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
        if (e.name === "node_modules" || e.name.startsWith(".")) continue
        const p = path.join(dir, e.name)
        if (e.isDirectory()) walk(p)
        else if (e.name.endsWith(".qml")) {
            const rel = path.relative(root, p)
            for (const d of finalDecls(fs.readFileSync(p, "utf8")))
                if (!NOT_ITEM.includes(d.type) && !allow[rel]) found.push(rel + ":" + d.line + "  property " + d.name)
        }
    }
}
walk(root)
assert.deepStrictEqual(found, [], "these declare a FINAL property of Item (QML: \"Cannot override FINAL property\"), rename them:\n  " + found.join("\n  "))

// the check itself works: it finds the declaration that broke the lockscreen
const bad = "        readonly property real left: (width - 2) / 2"
assert.ok(DECL.exec(bad)[1] === "left")
// ...in an Item, a component of the shell's own, and an Item inside a Scope, but not in the Scope
// itself (KeybindsPanel.qml's `layer`) nor in a QtObject; braces in strings, comments and JS don't count
const kinds = finalDecls([
    "Scope {",                                   // 1
    "    property int layer: 1",                 // 2  free
    "    function f() { if (x) { return \"}\" } }",
    "    // } a brace in a comment",
    "    Rectangle {",                           // 5
    "        readonly property real left: 0",    // 6  clash
    "        QtObject { property int x: 0 }",    // 7  (one line: not at the start of the line)
    "        QtObject {",                        // 8
    "            property int top: 0",           // 9  free
    "        }",
    "        property int width: 2",             // 11 clash
    "    }",
    "    Pill {",                                // 13
    "        property bool visible: true",       // 14 clash (assumed an Item)
    "    }",
    "}"].join("\n")).map(d => d.line + ":" + d.name + ":" + (NOT_ITEM.includes(d.type) ? "free" : "clash"))
assert.deepStrictEqual(kinds, ["2:layer:free", "6:left:clash", "9:top:free", "11:width:clash", "14:visible:clash"])
console.log("final_names_test: all checks passed")
