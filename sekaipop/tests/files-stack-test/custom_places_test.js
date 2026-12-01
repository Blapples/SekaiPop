// Pure helper + real service functions: no shell, dialog or mounted path is opened.
const fs = require("fs"), vm = require("vm"), assert = require("assert")
const rootPath = __dirname + "/../../"
const read = path => fs.readFileSync(rootPath + path, "utf8")
const FP = vm.runInNewContext(read("modules/common/functions/FilesPlaces.js").replace(".pragma library", "")
    + "\n;({array, custom, hidden, visible, page, isIcon})", {})
const plain = value => JSON.parse(JSON.stringify(value))
const sample = { key: "CUSTOM_TEST", label: "Server music", path: "/mnt/music" }
assert.deepEqual(plain(FP.custom("broken")), [])
assert.deepEqual(plain(FP.custom("{}")), [])
assert.deepEqual(plain(FP.custom(JSON.stringify([null, {}, { ...sample, path: "relative" },
    { ...sample, key: "MUSIC" }, sample, sample]))).map(row => row.key), ["CUSTOM_TEST"])
assert.equal(FP.custom(JSON.stringify([{ ...sample, label: "a\nb\tc" }]))[0].label, "a b c")
assert.equal(FP.custom(JSON.stringify([{ ...sample, label: "" }]))[0].label, "music")
assert.equal(FP.custom(JSON.stringify([{ ...sample, label: "x".repeat(100) }]))[0].label.length, 80)
assert.deepEqual(plain(FP.page([], 6, 100)), { count: 1, index: 0, items: [] })
const many = Array.from({ length: 31 }, (_, i) => ({ key: "CUSTOM_" + i }))
assert.equal(FP.page(many, 3, 99).index, 10)
assert.equal(FP.page(many, 3, 10).items.length, 1)
assert.equal(FP.page(many, 99, 0).items.length, 10)
assert.equal(FP.page(many, -5, 0).items.length, 1)
assert.deepEqual(plain(Array.from({ length: 11 }, (_, i) => FP.page(many, 3, i).items).flat()), many)

const source = read("services/FilesStackService.qml")
const defaults = {
    "dock.files.folderList": "", "dock.files.customPlaces": "[]", "dock.files.hiddenPlaces": "[]",
    "dock.files.folder": "", "dock.files.places.music": "", "files.chooser": "kdialog"
}
const values = { ...defaults }
const SettingsService = { defaults, get: key => values[key], set: (key, value) => {
    assert.ok(key in defaults, "only declared settings are changed: " + key)
    values[key] = value
} }
const root = { home: "/home/test", trashPath: "/home/test/.local/share/Trash/files",
    placeNames: { MUSIC: "Music", DOWNLOAD: "Downloads", TRASH: "Trash", DOCUMENTS: "Documents",
        PICTURES: "Pictures", VIDEOS: "Videos" },
    userDirs: { MUSIC: "/mnt/music" }, placeSlots: 3,
    pickingFor: "", folderNote: "", pickedFolder: "" }
Object.defineProperties(root, {
    legacyCustomFolders: { get: () => FP.custom(values["dock.files.customPlaces"]) },
    hiddenFolders: { get: () => FP.hidden(values["dock.files.hiddenPlaces"]) },
    folders: { get: () => values["dock.files.folderList"] === ""
        ? root.initialFolders() : FP.custom(values["dock.files.folderList"]) },
    allPlaces: { get: () => root.folders },
    places: { get: () => root.folders },
    configuredRoot: { get: () => root.resolve(values["dock.files.folder"]) },
    folderPicking: { get: () => root.pickingFor !== "" }
})
const commands = []
const folderPicker = { exec: command => commands.push(command) }
const body = ["absolutePath", "placeOverride", "placePath", "placeKeyOf", "titleFor", "resolve",
    "legacyFolders", "defaultFolders", "initialFolders", "restoreDefaultFolders", "folderPage", "folderEntry", "addFolder", "replaceFolders",
    "clearFolders", "updateFolder", "removeFolder", "setPlacePath", "isTrashPlace", "pickFolder"].map(name => {
    const match = source.match(new RegExp("    function " + name + "\\(([^)]*)\\) \\{\\n([\\s\\S]*?)\\n    \\}\\n"))
    assert.ok(match, name)
    return match[0].replace("function " + name, "root." + name + " = function")
}).join("\n")
new Function("root", "SettingsService", "FP", "folderPicker", "Directories", body)(
    root, SettingsService, FP, folderPicker, { script: path => "/source/" + path })

assert.equal(root.folders.length, 6, "fresh defaults are standard folders, but are ordinary editable entries")
assert.equal(root.configuredRoot, root.home + "/Downloads")
assert.equal(root.folders.find(folder => folder.label === "Music").icon, "music_note")
assert.equal(root.folders.find(folder => folder.label === "Documents").icon, "description")
values["dock.files.places.music"] = "/mnt/old override"
values["dock.files.customPlaces"] = JSON.stringify([sample])
assert.equal(root.folders.length, 2, "only explicit old choices are imported")
assert.equal(root.folders[0].label, "old override", "migration labels paths, not static categories")
values["dock.files.hiddenPlaces"] = '["MUSIC"]'
assert.equal(root.folders.length, 1, "old hidden categories stay excluded")
root.clearFolders()
assert.equal(root.folders.length, 0, "[] never resurrects old default or custom entries")

root.addFolder("")
assert.equal(root.folders.length, 0)
root.addFolder("~/Projects/")
root.addFolder("/home/test/Projects")
assert.equal(root.folders.length, 1, "adding the same normalized path is idempotent")
let folder = root.folders[0]
assert.equal(root.configuredRoot, "/home/test/Projects", "first selected folder is what the stack opens")
assert.equal(root.placePath(folder.key), folder.path)
root.setPlacePath(folder.key, "/mnt/My films")
assert.equal(root.folders[0].label, "My films", "changing a path also replaces its former category/name")
assert.equal(root.configuredRoot, "/mnt/My films", "changing a selected start folder follows the choice")
root.updateFolder(folder.key, "Anything I want", "/mnt/My films")
assert.equal(root.folders[0].label, "Anything I want", "every folder name can be edited")
root.addFolder("/mnt/another")
root.removeFolder(folder.key)
assert.equal(root.folders.length, 1, "any entry can be removed, not only extra custom entries")
assert.equal(root.configuredRoot, "/mnt/another")
root.removeFolder(root.folders[0].key)
assert.equal(root.folders.length, 0)
assert.equal(root.configuredRoot, root.home, "removing the last entry does not leave a static category selected")
assert.equal(commands.length, 0, "editing/removing shortcuts never invokes a file operation")

root.replaceFolders("/mnt/my only folder")
assert.equal(root.folders.length, 1)
assert.equal(root.folders[0].path, "/mnt/my only folder")
assert.equal(root.configuredRoot, "/mnt/my only folder")
const saved = values["dock.files.folderList"]
assert.equal(FP.custom(saved)[0].path, "/mnt/my only folder", "the complete chosen list survives a restart")

root.pickFolder("replace")
root.pickFolder("add")
assert.equal(commands.length, 1, "only one folder dialog at a time")
assert.deepEqual(commands[0], ["env", "SEKAIPOP_CHOOSER=kdialog", "sh",
    "/source/system/pick-folder.sh", "/home/test"])
const pickerSource = source.slice(source.indexOf("id: folderPicker"))
const callback = pickerSource.match(/onExited: \(code, status\) => \{([\s\S]*?)\n        \}\n    \}/)
assert.ok(callback)
const finish = new Function("root", "SettingsService", "code", callback[1])
root.pickedFolder = "/mnt/must-not-be-saved"
finish(root, SettingsService, 1)
assert.equal(values["dock.files.folderList"], saved, "cancelling Replace keeps the full previous list")
root.pickFolder("replace"); root.pickedFolder = "/mnt/chosen"
finish(root, SettingsService, 0)
assert.equal(root.folders.length, 1)
assert.equal(root.configuredRoot, "/mnt/chosen")
root.pickFolder("add"); root.pickedFolder = "/mnt/added"
finish(root, SettingsService, 0)
assert.equal(root.folders.length, 2)
root.pickFolder(root.folders[0].key); root.pickedFolder = "/mnt/replacement"
finish(root, SettingsService, 0)
assert.equal(root.folders[0].path, "/mnt/replacement")
assert.equal(root.folders[0].label, "replacement")
assert.equal(root.configuredRoot, "/mnt/replacement")
root.replaceFolders(root.trashPath)
const trash = root.folders[0].key
assert.equal(root.isTrashPlace(trash), true)
root.setPlacePath(trash, "/mnt/not trash")
assert.equal(root.isTrashPlace(trash), false, "changing an old trash entry must not retain destructive Trash actions")
root.replaceFolders("/")
assert.equal(root.placeKeyOf("/etc"), root.folders[0].key, "the filesystem root is a valid chosen folder")
root.pickFolder("add")
finish(root, SettingsService, 127)
assert.ok(root.folderNote.includes("enter its path"))

const card = read("modules/sekai/dock/DockFilesCard.qml")
const page = read("modules/sekai/settings/SettingsPageDesktop.qml")
const editor = read("modules/sekai/settings/FilesPlaceEditor.qml")
const dock = read("modules/sekai/dock/Dock.qml")
assert.ok(card.includes("model: placesRow.page.items"))
assert.ok(card.includes('icon: "chevron_left"') && card.includes('icon: "chevron_right"'))
assert.ok(page.includes('FilesStackService.pickFolder("replace")') && page.includes("FilesStackService.clearFolders()"))
assert.ok(page.includes("model: FilesStackService.allPlaces"))
assert.ok(!editor.includes("visible: root.custom") && !editor.includes('"TRASH"'), "all entries have the same editable controls")
assert.ok(editor.includes("textFormat: Text.PlainText"))
assert.ok(dock.includes("for (const place of FilesStackService.places)"), "right-click menu uses the chosen list too")
assert.ok(dock.includes("FilesStackService.openInManager(FilesStackService.placePath(key))"), "manager mode honors chosen paths")
assert.ok(read("services/DesktopPresetService.qml").includes('"dock.files."'))
console.log("chosen folders: editable defaults, full-list selection, replacement, removal, migration and picker tests passed")
