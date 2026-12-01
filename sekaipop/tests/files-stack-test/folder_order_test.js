// Execute the actual reorder function against persisted folder metadata.
const fs = require("fs"), vm = require("vm"), assert = require("assert")
const base = __dirname + "/../../"
const read = path => fs.readFileSync(base + path, "utf8")
const FP = vm.runInNewContext(read("modules/common/functions/FilesPlaces.js").replace(".pragma library", "")
    + "\n;({custom, page})", {})
const source = read("services/FilesStackService.qml")
const initial = ["A", "B", "C", "D"].map((name, index) => ({
    key: "CUSTOM_" + name, path: "/mnt/" + name, label: "Folder " + name,
    iconChoice: ["cloud", "star", "music_note", "auto"][index]
}))
const values = { "dock.files.folderList": JSON.stringify(initial), "dock.files.folder": "/mnt/C" }
let writes = 0
const SettingsService = { set: (key, value) => {
    assert.equal(key, "dock.files.folderList", "reordering only writes the list, not paths or the explicit starting folder")
    values[key] = value
    writes++
} }
const root = {}
Object.defineProperty(root, "folders", { get: () => FP.custom(values["dock.files.folderList"]) })
const match = source.match(/    function moveFolder\(([^)]*)\) \{\n([\s\S]*?)\n    \}\n/)
assert.ok(match)
new Function("root", "SettingsService", match[0].replace("function moveFolder", "root.moveFolder = function"))(root, SettingsService)
const keys = () => Array.from(root.folders, folder => folder.key)
const expected = names => names.map(name => "CUSTOM_" + name)
root.moveFolder("CUSTOM_C", -1)
assert.deepEqual(keys(), expected(["A", "C", "B", "D"]))
root.moveFolder("CUSTOM_A", 1)
assert.deepEqual(keys(), expected(["C", "A", "B", "D"]))
for (let i = 0; i < 3; i++) root.moveFolder("CUSTOM_D", -1)
assert.deepEqual(keys(), expected(["D", "C", "A", "B"]), "an entry can move across page boundaries")
const saved = values["dock.files.folderList"], before = writes
root.moveFolder("CUSTOM_D", -1) // already first
root.moveFolder("CUSTOM_B", 1)  // already last
root.moveFolder("missing", 1)
for (const invalid of [0, 2, -2, "1", undefined, NaN])
    root.moveFolder("CUSTOM_A", invalid)
assert.equal(writes, before, "invalid/boundary requests are no-ops")
assert.equal(values["dock.files.folderList"], saved)
assert.equal(values["dock.files.folder"], "/mnt/C", "explicit starting folder is unchanged")
for (const original of initial) {
    const folder = root.folders.find(item => item.key === original.key)
    assert.equal(folder.path, original.path)
    assert.equal(folder.label, original.label)
    assert.equal(folder.iconChoice, original.iconChoice)
}
assert.deepEqual(Array.from(FP.custom(saved), item => item.key), keys(), "order survives a settings reload")
assert.deepEqual(Array.from(FP.page(root.folders, 2, 0).items, item => item.key), expected(["D", "C"]))
assert.deepEqual(Array.from(FP.page(root.folders, 2, 1).items, item => item.key), expected(["A", "B"]))
values["dock.files.folderList"] = "[]"
root.moveFolder("CUSTOM_A", 1)
assert.equal(writes, before, "empty list is safe")
values["dock.files.folderList"] = JSON.stringify([initial[0]])
root.moveFolder("CUSTOM_A", 1)
root.moveFolder("CUSTOM_A", -1)
assert.equal(writes, before, "single-entry list is safe")
const editor = read("modules/sekai/settings/FilesPlaceEditor.qml")
assert.ok(editor.includes('tip: "Move up"') && editor.includes('tip: "Move down"'))
assert.ok(editor.includes("FilesStackService.moveFolder(root.place.key, -1)"))
assert.ok(editor.includes("FilesStackService.moveFolder(root.place.key, 1)"))
assert.ok(editor.includes("enabled: root.folderIndex > 0"))
assert.ok(editor.includes("root.folderIndex < FilesStackService.folders.length - 1"))
assert.ok(source.includes("readonly property var places: root.folders"))
assert.ok(read("modules/sekai/dock/Dock.qml").includes("for (const place of FilesStackService.places)"))
console.log("folder order: move up/down, boundaries, persistence, metadata and pagination passed")
