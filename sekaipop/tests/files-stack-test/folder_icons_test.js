// Icon selection/defaults are plain metadata: these tests never browse the disk.
const fs = require("fs"), vm = require("vm"), assert = require("assert")
const base = __dirname + "/../../"
const read = path => fs.readFileSync(base + path, "utf8")
const FP = vm.runInNewContext(read("modules/common/functions/FilesPlaces.js").replace(".pragma library", "")
    + "\n;({custom, hidden, visible, isIcon, automaticIcon, iconOptions})", {})
const pairs = {
    "/mnt/Music": "music_note", "/mnt/Musics/": "music_note", "/mnt/Musiques": "music_note",
    "/mnt/Documents": "description", "/mnt/docs": "description",
    "/mnt/Pictures": "image", "/mnt/Photos": "image", "/mnt/Images": "image",
    "/mnt/Videos": "movie", "/mnt/Movies": "movie", "/mnt/Downloads": "download",
    "/mnt/Desktop": "desktop_windows", "/mnt/Games": "sports_esports",
    "/mnt/Projects": "code", "/mnt/whatever": "folder", "/": "folder",
    "/mnt/constructor": "folder", "/mnt/__proto__": "folder"
}
for (const [path, icon] of Object.entries(pairs))
    assert.equal(FP.automaticIcon(path), icon, path)
assert.equal(new Set(FP.iconOptions.map(option => option.id)).size, FP.iconOptions.length)
assert.equal(FP.isIcon("bad value"), false)
function parse(item) { return FP.custom(JSON.stringify([item]))[0] }
const sample = { key: "CUSTOM_EXAMPLE", label: "Example", path: "/mnt/Music" }
assert.equal(parse(sample).icon, "music_note")
assert.equal(parse({ ...sample, icon: "folder" }).iconChoice, "auto", "old generic metadata upgrades to automatic")
assert.equal(parse({ ...sample, iconChoice: "folder" }).icon, "folder", "new explicit generic choices are respected")
assert.equal(parse({ ...sample, iconChoice: "cloud" }).icon, "cloud")
assert.equal(parse({ ...sample, iconChoice: "invalid", icon: "invalid" }).icon, "music_note")
assert.equal(parse({ ...sample, icon: "star" }).icon, "star", "recognized older explicit icons are preserved")

const source = read("services/FilesStackService.qml")
function duplicateRootProperties(qml) {
    const seen = new Set(), duplicates = []
    for (const match of qml.matchAll(/^    (?:readonly )?property\s+[\w.<>]+\s+(\w+)\s*:/gm)) {
        if (seen.has(match[1])) duplicates.push(match[1])
        seen.add(match[1])
    }
    return duplicates
}
assert.deepEqual(duplicateRootProperties(source), [], "duplicate service properties prevent the entire shell from loading")
assert.ok(duplicateRootProperties(source.replace("folderIconChoices:", "folderIcons:")).includes("folderIcons"),
    "the regression check must catch the previous selector/type-icon name collision")
const values = { "dock.files.folderList": "", "dock.files.folder": "" }
const root = { home: "/home/test", trashPath: "/home/test/.local/share/Trash/files",
    userDirs: { MUSIC: "/mnt/remote audio", PICTURES: "/mnt/remote images" },
    placeNames: { DOWNLOAD: "Downloads", DOCUMENTS: "Documents", PICTURES: "Pictures",
        VIDEOS: "Videos", MUSIC: "Music", TRASH: "Trash" },
    legacyCustomFolders: [], hiddenFolders: [], placeOverride: () => "" }
const SettingsService = { set: (key, value) => { values[key] = value } }
Object.defineProperties(root, {
    folders: { get: () => values["dock.files.folderList"] === "" ? root.initialFolders()
        : FP.custom(values["dock.files.folderList"]) },
    configuredRoot: { get: () => values["dock.files.folder"] || root.folders[0]?.path || root.home }
})
const names = ["absolutePath", "titleFor", "legacyFolders", "defaultFolders", "initialFolders",
    "restoreDefaultFolders", "folderEntry", "replaceFolders", "clearFolders", "updateFolder",
    "setPlacePath", "removeFolder", "setFolderIcon"]
const body = names.map(name => {
    const match = source.match(new RegExp("    function " + name + "\\(([^)]*)\\) \\{\\n([\\s\\S]*?)\\n    \\}\\n"))
    assert.ok(match, name)
    return match[0].replace("function " + name, "root." + name + " = function")
}).join("\n")
new Function("root", "SettingsService", "FP", body)(root, SettingsService, FP)

assert.equal(root.folders.length, 6)
let music = root.folders.find(folder => folder.label === "Music")
assert.equal(music.path, "/mnt/remote audio", "defaults follow configured/mounted XDG locations")
assert.equal(music.icon, "music_note", "standard icons do not depend on a custom mount basename")
const beforeStart = root.configuredRoot
root.setFolderIcon(music.key, "cloud")
assert.equal(root.folders.find(folder => folder.key === music.key).icon, "cloud")
assert.equal(root.configuredRoot, beforeStart, "an icon edit must not change the starting folder")
root.setPlacePath(music.key, "/mnt/another location")
assert.equal(root.folders.find(folder => folder.key === music.key).icon, "cloud", "manual icon survives a path change")
let saved = values["dock.files.folderList"]
assert.equal(FP.custom(saved).find(folder => folder.key === music.key).icon, "cloud", "choice survives restart")
root.setFolderIcon("missing-key", "cloud")
root.setFolderIcon(music.key, "not-a-valid-icon")
assert.equal(values["dock.files.folderList"], saved, "invalid requests do not rewrite settings")
root.setFolderIcon(music.key, "auto")
root.setPlacePath(music.key, "/mnt/Documents")
assert.equal(root.folders.find(folder => folder.key === music.key).icon, "description", "automatic follows path changes")
root.setFolderIcon(music.key, "folder")
root.setPlacePath(music.key, "/mnt/Music")
assert.equal(root.folders.find(folder => folder.key === music.key).icon, "folder")
root.removeFolder(music.key)
assert.equal(root.folders.length, 5, "default entries are removable, not forced categories")
root.clearFolders()
assert.equal(root.folders.length, 0, "an intentionally empty saved list stays empty")
root.replaceFolders("/mnt/My own folder")
saved = values["dock.files.folderList"]
assert.equal(root.initialFolders().length, 6) // querying defaults does not save them
assert.equal(values["dock.files.folderList"], saved, "existing custom lists are not overwritten by default lookup")
assert.equal(root.folders.length, 1)
root.restoreDefaultFolders()
assert.equal(root.folders.length, 6)
assert.equal(root.configuredRoot, "/home/test/Downloads")
assert.equal(root.folders.find(folder => folder.label === "Music").icon, "music_note")
const editor = read("modules/sekai/settings/FilesPlaceEditor.qml")
assert.ok(editor.includes("options: FilesStackService.folderIconChoices"))
assert.ok(source.includes("return root.folderIcons[name]"), "the existing file type icon mapping remains separate")
assert.ok(editor.includes('tip: "Change icon"') && editor.includes("FilesStackService.setFolderIcon(key, id)"))
assert.ok(editor.includes("active: root.choosingIcon"), "icon choices are only constructed when needed")
assert.ok(read("modules/sekai/settings/SettingsPageDesktop.qml").includes("FilesStackService.restoreDefaultFolders()"))
console.log("folder icons: automatic/manual icons, editable defaults, persistence and restore passed")
