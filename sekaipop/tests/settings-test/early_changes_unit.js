// A change made while the shell starts, before settings.json has been read, must not
// cost the user every other option. It used to: `ipc call bar hide` from an exec-once
// set `touched`, the load then skipped the file, and the save wrote a settings.json
// holding only {"bar.visible":false}. Now such a change is shown at once, saved only
// after the file is read, and made again on top of what the file says.
// The real functions are cut out of SettingsService.qml and run against a fake `root`.
//   node tests/settings-test/early_changes_unit.js
const fs = require("fs")
const path = require("path")
const assert = require("assert")

const src = fs.readFileSync(path.join(__dirname, "..", "..", "services", "SettingsService.qml"), "utf8")

function grab(name) {
    const start = src.indexOf("    function " + name + "(")
    assert(start >= 0, "no function " + name)
    const end = src.indexOf("\n    }\n", start)
    return src.slice(start, end + 7).replace(/^    function /, "function ")
}

const NAMES = ["get", "flag", "set", "toggle", "change", "persist", "applyPreset", "reset", "restore", "finishLoad"]

// A fresh service, as it is when the shell starts: nothing read, nothing saved.
// `saver.saves` holds every JSON the settings script would have been asked to write;
// `loadedSaw` the values at the moment `loaded` turned true.
function service() {
    const saver = { saves: [], save(json) { this.saves.push(JSON.parse(json)) } }
    const root = {
        defaults: { "bar.visible": true, "bar.weather": true, "bar.clock": true, "clock.24h": false, "panel.hotDwell": 300 },
        values: {}, fileRead: false, early: [], loadedSaw: null, _loaded: false,
        get loaded() { return this._loaded },
        set loaded(v) {
            if (v && !this._loaded)
                this.loadedSaw = Object.assign({}, this.values)
            this._loaded = v
        }
    }
    const console = { warn() {} }
    for (const n of NAMES)
        root[n] = eval("(" + grab(n) + ")")
    return { root, saver }
}

const SAVED = JSON.stringify({ "bar.weather": false, "clock.24h": true, "panel.hotDwell": 120 })

// ---- this morning's case: a hide before the file is read keeps everything else
{
    const { root, saver } = service()
    root.set("bar.visible", false)
    assert.strictEqual(root.flag("bar.visible"), false, "the change shows at once")
    assert.deepStrictEqual(saver.saves, [], "nothing is saved before the file is read")
    root.finishLoad(SAVED + "\n")
    const want = { "bar.weather": false, "clock.24h": true, "panel.hotDwell": 120, "bar.visible": false }
    assert.deepStrictEqual(root.values, want, "the file's values plus the early change")
    assert.deepStrictEqual(saver.saves[saver.saves.length - 1], want, "and that is what is saved")
    assert.strictEqual(root.loaded, true)
    assert.deepStrictEqual(root.loadedSaw, want, "`loaded` comes only once the early change is back on")
    assert.deepStrictEqual(root.early, [], "the queue is emptied")
}

// ---- setting an option back to its default before the load still wins over the file
{
    const { root, saver } = service()
    root.set("clock.24h", false)
    root.finishLoad(SAVED)
    assert.strictEqual(root.get("clock.24h"), false)
    assert.ok(!("clock.24h" in saver.saves[saver.saves.length - 1]), "saved as the default (left out)")
    assert.strictEqual(root.get("panel.hotDwell"), 120, "the rest of the file is kept")
}

// ---- an early toggle flips what the file says, not the default it flipped at first
{
    const { root } = service()
    root.toggle("bar.weather")          // default true -> shown false
    assert.strictEqual(root.flag("bar.weather"), false)
    root.finishLoad(SAVED)              // the file says false -> toggled again: true
    assert.strictEqual(root.flag("bar.weather"), true)
}

// ---- several early changes are made again in order
{
    const { root } = service()
    root.set("panel.hotDwell", 500)
    root.set("panel.hotDwell", 700)
    root.finishLoad(SAVED)
    assert.strictEqual(root.get("panel.hotDwell"), 700)
}

// ---- an early reset still resets, file or not
{
    const { root, saver } = service()
    root.reset()
    root.finishLoad(SAVED)
    assert.deepStrictEqual(root.values, {})
    assert.deepStrictEqual(saver.saves[saver.saves.length - 1], {})
}

// ---- an early preset is worn on top of the file, with the keys it keeps kept
{
    const { root } = service()
    root.applyPreset({ "bar.weather": true, "panel.hotDwell": 50 }, k => k === "clock.24h")
    root.finishLoad(SAVED)
    assert.deepStrictEqual(root.values, { "clock.24h": true, "panel.hotDwell": 50 })
}

// ---- no file yet: the early change is saved on its own, and nothing else changes
{
    const { root, saver } = service()
    root.set("bar.visible", false)
    root.finishLoad("")
    assert.deepStrictEqual(saver.saves, [{ "bar.visible": false }])
    assert.strictEqual(root.loaded, true)
}

// ---- an unreadable file: the early change is still saved (settings-state.sh keeps
// the unreadable one as settings.json.bak)
{
    const { root, saver } = service()
    root.set("bar.visible", false)
    root.finishLoad("{not json")
    assert.deepStrictEqual(saver.saves, [{ "bar.visible": false }])
}

// ---- no early change: reading the file saves nothing
{
    const { root, saver } = service()
    root.finishLoad(SAVED)
    assert.deepStrictEqual(saver.saves, [])
    assert.deepStrictEqual(root.loadedSaw, JSON.parse(SAVED))
}

// ---- after the load: the same value again saves nothing (sliders), a new one saves
{
    const { root, saver } = service()
    root.finishLoad(SAVED)
    root.set("panel.hotDwell", 120)
    assert.deepStrictEqual(saver.saves, [], "same value, no save")
    root.set("panel.hotDwell", 130)
    assert.strictEqual(saver.saves.length, 1)
    root.finishLoad(SAVED)
    assert.strictEqual(root.get("panel.hotDwell"), 130, "a second finishLoad does nothing")
}

// ---- wiring: the load finishes only from streamFinished, never from `exited`
{
    const loader = src.slice(src.indexOf('command: ["sh", root.script, "load"]'))
    const block = loader.slice(0, loader.indexOf("\n    }\n"))
    assert.ok(/onStreamFinished:\s*root\.finishLoad\(text\)/.test(block), "streamFinished finishes the load")
    assert.ok(!/onExited/.test(block), "exited can come before the text; it must not say loaded")
    assert.ok(!/\btouched\b/.test(src), "the old `touched` guard is gone")
}

console.log("ok - early settings changes keep the saved file")
