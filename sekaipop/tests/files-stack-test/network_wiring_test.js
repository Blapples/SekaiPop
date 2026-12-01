// The real service/model JavaScript, exercised without starting a desktop shell.
const fs = require("fs"), assert = require("assert")
const root = __dirname + "/../../"
const service = fs.readFileSync(root + "services/FilesStackService.qml", "utf8")
const model = fs.readFileSync(root + "modules/sekai/dock/RemoteFilesModel.qml", "utf8")
const card = fs.readFileSync(root + "modules/sekai/dock/DockFilesCard.qml", "utf8")
const icon = fs.readFileSync(root + "modules/sekai/dock/DockFilesIcon.qml", "utf8")
const defaults = fs.readFileSync(root + "services/SettingsService.qml", "utf8")
const presets = fs.readFileSync(root + "services/DesktopPresetService.qml", "utf8")
const page = fs.readFileSync(root + "modules/sekai/settings/SettingsPageDesktop.qml", "utf8")

function functions(source, names, env) {
    const body = names.map(name => {
        const match = source.match(new RegExp("    function " + name + "\\(([^)]*)\\) \\{\\n([\\s\\S]*?)\\n    \\}\\n"))
        assert.ok(match, name)
        return match[0].replace("function " + name, "root." + name + " = function")
    }).join("\n")
    new Function(...Object.keys(env), body)(...Object.values(env))
}

const settings = {}
const SettingsService = { defaults: { "dock.files.places.music": "" }, get: key => settings[key] || "" }
const r = { home: "/home/test", readMode: "auto", thumbnails: "auto", pathsKnown: true,
    networkMounts: ["/home/test/Musics", "/mnt/my files"], userDirs: { MUSIC: "/home/test/Musics" }, folders: [],
    placeNames: { MUSIC: "Music" }, trashPath: "/home/test/.local/share/Trash/files" }
functions(service, ["absolutePath", "placeOverride", "placePath", "isNetworkPath", "safeReadFor", "thumbnailsFor"],
    { root: r, SettingsService })
assert.equal(r.placePath("MUSIC"), "/home/test/Musics")
settings["dock.files.places.music"] = "~/network music/"
assert.equal(r.placePath("MUSIC"), "/home/test/network music")
assert.equal(r.isNetworkPath("/mnt/my files/a/b"), true)
assert.equal(r.isNetworkPath("/mnt/my files2"), false, "path boundary, not just prefix")
assert.equal(r.safeReadFor("/home/test/Musics/song"), true)
assert.equal(r.safeReadFor("/home/test/Downloads"), false)
assert.equal(r.thumbnailsFor("/home/test/Musics/song"), false)
assert.equal(r.thumbnailsFor("/home/test/Downloads/photo"), true)
r.thumbnails = "all"
assert.equal(r.thumbnailsFor("/home/test/Musics/song"), true)
r.thumbnails = "off"
assert.equal(r.thumbnailsFor("/home/test/Downloads/photo"), false)
r.readMode = "safe"
assert.equal(r.safeReadFor("/home/test/Downloads"), true)
r.readMode = "live"
assert.equal(r.safeReadFor("/home/test/Musics"), false)
r.readMode = "auto"; r.pathsKnown = false
assert.equal(r.safeReadFor("/home/test/Musics"), true, "safe until mount metadata is known")
r.thumbnails = "auto"
assert.equal(r.thumbnailsFor("/home/test/Downloads/photo"), false)

const calls = [], later = []
const reader = { running: false, signal: n => calls.push(["signal", n]),
    exec: command => { calls.push(command); reader.running = true } }
const entries = { rows: [], clear: () => { calls.push(["clear"]); entries.rows = [] },
    append: row => entries.rows.push(row) }
const deadline = { restart: () => calls.push(["deadline"]) }
const remote = { revision: 0, path: "/mnt/a", active: true }
functions(model, ["reload", "start"], {
    root: remote, reader, entries, deadline,
    Qt: { callLater: fn => later.push(fn) },
    Directories: { script: p => "/source/" + p },
    FilesStackService: { showHidden: false, sortBy: "name", reverse: false, foldersFirst: false, entryLimit: 5000 }
})
remote.reload()
later.shift()()
assert.equal(reader.revision, remote.revision)
assert.deepEqual(calls.find(c => c[0] === "python3"), [
    "python3", "/source/system/files-stack.py", "list", "/mnt/a", "0", "name", "0", "0", "5000"])
remote.path = "/mnt/b"
remote.reload()
assert.ok(calls.some(c => c[0] === "signal" && c[1] === 9), "navigation kills an old stalled read")
assert.notEqual(reader.revision, remote.revision, "old results cannot overwrite a new path")
remote.active = false
remote.reload()
assert.equal(remote.pending, false, "closing the card doesn't queue more work")

// Execute the real stream and timeout handlers, not copies of their logic.
function handler(marker, env) {
    const from = model.indexOf(marker)
    assert.ok(from >= 0, marker)
    const begin = model.indexOf("{", from)
    let depth = 1, end = begin + 1
    while (depth > 0) {
        if (model[end] === "{") depth++
        if (model[end] === "}") depth--
        end++
    }
    return new Function(...Object.keys(env), model.slice(begin + 1, end - 1)).bind(null, ...Object.values(env))
}
remote.active = true; remote.state = "loading"
reader.revision = remote.revision
const payload = { rows: [{ fileName: "song.mp3" }], state: "ready", note: "" }
handler("onStreamFinished:", { root: remote, reader, entries, text: JSON.stringify(payload) })()
assert.equal(remote.state, "ready")
assert.equal(entries.rows[0].fileName, "song.mp3")
reader.revision--
handler("onStreamFinished:", { root: remote, reader, entries, text: "invalid stale response" })()
assert.equal(remote.state, "ready", "stale responses are ignored before parsing")
remote.state = "loading"; reader.revision = remote.revision
handler("onTriggered:", { root: remote, reader, FilesStackService: { readTimeout: 15 } })()
assert.equal(remote.state, "timeout")
assert.ok(remote.note.includes("15 seconds"))
handler("onStreamFinished:", { root: remote, reader, entries, text: JSON.stringify(payload) })()
assert.equal(remote.state, "timeout", "a late successful response cannot erase a timeout")

assert.ok(model.includes("reader.revision !== root.revision"), "stale stdout is rejected")
assert.ok(model.includes('root.state = "timeout"') && model.includes("reader.signal(9)"), "deadline kills a hung reader")
assert.ok(model.includes("Component.onDestruction"), "destroying the card also cancels work")
assert.ok(card.includes("active: !stack.safeListing"), "Qt folder watcher is not loaded on a known remote mount")
assert.ok(card.includes("active: stack.safeListing && root.open"), "remote reads only run while open")
assert.ok(icon.includes("FilesStackService.thumbnailsFor(root.path)"), "images and videos honor preview policy")
assert.ok(card.includes('label: "Retry"'), "failed reads have a way back")
assert.ok(presets.includes('"dock.files."'), "presets preserve machine-specific remote settings")
assert.ok(defaults.includes('"dock.files.readMode": "auto"'), "automatic mount detection remains the default")
assert.ok(!page.includes('"dock.files.readMode"'), "the unnecessary Auto / Safe / Live selector is not shown")
for (const key of ["readTimeout", "entryLimit", "thumbnails"]) {
    assert.ok(defaults.includes('"dock.files.' + key + '"'))
    assert.ok(page.includes('"dock.files.' + key + '"'))
}
for (const place of ["download", "documents", "pictures", "videos", "music"])
    assert.ok(defaults.includes('"dock.files.places.' + place + '"'))
console.log("network files: paths, preview policy, cancellation and wiring passed")
