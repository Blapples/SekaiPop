// node tests/display-test/hyprmon_handler_sim.js   (run from the sekaipop folder)
// The display handler's files following the setting, run for real: the function bodies of
// services/HyprmonService.qml (useHandler, reconcile, apply and the command queue) against
// a fake SettingsService and Process, and a desktop preset worn through the real
// SettingsService.applyPreset with DesktopPresetService's real keep lists.
const fs = require("fs")
const locate = require("../lib/locate.js")
const read = f => fs.readFileSync(locate(f), "utf8")
const hmSrc = read("modules/common/functions/HyprmonMath.js").replace(".pragma library", "")
const HM = new Function(hmSrc + "; return { validName, nameProblem, chooseProfile, setKey }")()
const dmSrc = read("modules/common/functions/DisplayMath.js").replace(".pragma library", "")
const DM = new Function(dmSrc + "; return { parseModes, matchMode, spec }")()

function grabFrom(qml, name) {
    const i = qml.indexOf("    function " + name + "(")
    if (i < 0) throw new Error("no function " + name)
    let depth = 0, j = qml.indexOf("{", i)
    const start = j
    for (; j < qml.length; j++) {
        if (qml[j] === "{") depth++
        else if (qml[j] === "}" && --depth === 0) break
    }
    return qml.slice(i, start).replace("function ", "").trim() + " " + qml.slice(start, j + 1)
}

let fails = 0
const eq = (a, b, m) => { const x = JSON.stringify(a), y = JSON.stringify(b); if (x !== y) { fails++; console.log("FAIL " + m + "\n   got  " + x + "\n   want " + y) } }

// ===== a preset worn never carries display.* =====
const presets = read("services/DesktopPresetService.qml")
const listOf = name => JSON.parse(presets.match(new RegExp("readonly property var " + name + ": (\\[[^\\]]*\\])"))[1].replace(/\/\/.*$/gm, "").replace(/,\s*\]/, "]"))
const keepRoot = { keepExact: listOf("keepExact"), keepPrefix: listOf("keepPrefix") }
Object.assign(keepRoot, new Function("root", "return {\n" + grabFrom(presets, "keeps") + "\n}")(keepRoot))
const settingsQml = read("services/SettingsService.qml")
const sRoot = { defaults: { "display.handler": "sekaipop", "display.hyprmonAuto": true, "bar.clock": true }, values: {}, fileRead: true, early: [] }  // as after the saved file has been read
const saverLog = []
Object.assign(sRoot, new Function("root", "saver", "return {\n" + grabFrom(settingsQml, "applyPreset") + ",\n" + grabFrom(settingsQml, "persist") + "\n}")(sRoot, { save: j => saverLog.push(j) }))
sRoot.values = { "display.handler": "hyprmon", "display.hyprmonAuto": false, "bar.clock": false }
sRoot.applyPreset({ "bar.clock": true }, k => keepRoot.keeps(k))
eq(sRoot.values, { "display.handler": "hyprmon", "display.hyprmonAuto": false }, "a preset without display.* leaves the handler and its auto-switch alone")
eq(saverLog.map(j => JSON.parse(j)), [sRoot.values], "and that is what is saved")
sRoot.applyPreset({ "display.handler": "sekaipop", "display.hyprmonAuto": true }, k => keepRoot.keeps(k))
eq(sRoot.values["display.handler"], "hyprmon", "a preset that has display.handler does not change it either")

// ===== the service =====
const qml = read("services/HyprmonService.qml")
const grab = name => grabFrom(qml, name)
function qmlList(arr) { const o = { length: arr.length }; arr.forEach((v, i) => { o[i] = v }); return o }

// SettingsService as the service sees it; a change of display.handler fires the service's
// onWantedHandlerChanged, as the binding does in QML
const settings = { loaded: false, values: {}, get(k) { return k in this.values ? this.values[k] : { "display.handler": "sekaipop", "display.hyprmonAuto": true }[k] },
    flag(k) { return !!this.get(k) },
    set(k, v) { const before = root.wantedHandler; this.values[k] = v; if (root.wantedHandler !== before) root.reconcile() } }
const started = []
const runner = { running: false, command: null }
const runnerProxy = new Proxy(runner, { set(t, k, v) { if (k === "running" && v) started.push(t.command.join(" ")); t[k] = v; return true } })
const specReader = { running: false }
const guardSoon = { restarts: 0, restart() { this.restarts++ } }
const detached = []
const Quickshell = { execDetached: c => detached.push(c) }
const rootData = { available: true, checked: true, queue: [], pending: null, pendingJob: null, inCallback: false, busy: false, message: "",
    refreshes: 0, refresh() { this.refreshes++ }, filesHandler: "", reconciling: false, layoutMissing: [], lastSetKey: "x", lastApplied: "",
    checks: [], checkSoon(w) { this.checks.push(w) }, quietUntil: 0, quietMs: 5000, script: "hyprmon.sh", handlerScript: "display-handler.sh",
    rememberNow() {}, profile: n => null,
    get wantedHandler() { return settings.get("display.handler") === "hyprmon" ? "hyprmon" : "sekaipop" },
    get on() { return this.available && this.wantedHandler === "hyprmon" },
    get autoSwitch() { return this.on && settings.flag("display.hyprmonAuto") },
    get missing() { return this.checked && !this.available && this.wantedHandler === "hyprmon" } }
const root = new Proxy(rootData, { set(t, k, v) { t[k] = k === "queue" ? qmlList(Array.from(v)) : v; return true } })
root.queue = []
const names = ["run", "next", "finished", "retarget", "jobs", "useHandler", "switched", "settingsRead", "reconcile", "reconcileWith", "plainSpecs", "apply"]
Object.assign(rootData, new Function("root", "runner", "SettingsService", "HM", "DM", "specReader", "guardSoon", "Quickshell",
    "return {\n" + names.map(grab).join(",\n") + "\n}")(root, runnerProxy, settings, HM, DM, specReader, guardSoon, Quickshell))
const end = (ok, out) => { runnerProxy.running = false; root.finished(ok, out || "") }

// hyprctl -j monitors all, for the screens SekaiPop saves when it has no monitors.lua
const screensNow = JSON.stringify([
    { name: "eDP-1", disabled: true, width: 1920, height: 1200, refreshRate: 60, x: 0, y: 0, scale: 1, availableModes: ["1920x1200@60.00Hz"] },
    { name: "DP-3", disabled: false, width: 2560, height: 1440, refreshRate: 143.97, x: 0, y: 0, scale: 1.25, availableModes: ["2560x1440@143.97Hz", "2560x1440@60.00Hz"] },
    { name: "FALLBACK", disabled: false, width: 0, height: 0, refreshRate: 0, x: 0, y: 0, scale: 1, availableModes: [] }
])
const readScreens = () => { eq(specReader.running, true, "the screens are read first"); specReader.running = false; root.reconcileWith(root.plainSpecs(JSON.parse(screensNow))) }

// the settings file says hyprmon: read at start, the files are taken as they are
settings.set("display.handler", "hyprmon")
eq(started, [], "the settings' first read changes no file")
settings.loaded = true
root.settingsRead()
eq(root.filesHandler, "hyprmon", "the files are taken as they are once the settings are read")

// a preset / Settings > General's reset / `options set` puts SekaiPop back: the files follow
settings.set("display.handler", "sekaipop")
eq(root.reconciling, true, "a change from anywhere starts a reconcile")
readScreens()
eq(started, ["sh display-handler.sh use sekaipop eDP-1|off DP-3|on|2560x1440@143.97|0|0|1.25"], "display-handler.sh use sekaipop, with the screens now (no stand-ins)")
end(true, "")
eq([root.filesHandler, root.reconciling, root.message], ["sekaipop", false, "SekaiPop keeps your screens now (hyprmon's rules are set aside)"], "files put for SekaiPop, and it says so")
// ...and back to hyprmon (`options set display.handler hyprmon`)
started.length = 0; root.checks = []
settings.set("display.handler", "hyprmon")
eq(started, ["sh display-handler.sh use hyprmon"], "display-handler.sh use hyprmon, no screens needed")
end(true, "")
eq([root.filesHandler, root.lastSetKey, root.checks], ["hyprmon", "", ["choose"]], "and the profile for these screens is chosen, as from the card")

// changed again while the reconcile runs: once more, ending as the setting says
started.length = 0
settings.set("display.handler", "sekaipop")
readScreens()
settings.set("display.handler", "hyprmon")       // while `use sekaipop` runs
settings.set("display.handler", "sekaipop")
settings.set("display.handler", "hyprmon")
end(true, "")
eq([started, root.filesHandler], [["sh display-handler.sh use sekaipop eDP-1|off DP-3|on|2560x1440@143.97|0|0|1.25", "sh display-handler.sh use hyprmon"], "sekaipop"],
   "a change made meanwhile is reconciled next, not dropped")
end(true, "")
eq([root.filesHandler, root.busy], ["hyprmon", false], "ends as the setting says")

// a failed reconcile says so and keeps what the files were put for
started.length = 0
settings.set("display.handler", "sekaipop")
readScreens()
end(false, "mv: cannot move")
eq([root.filesHandler, root.message], ["hyprmon", "Couldn't put the monitor files right for SekaiPop: mv: cannot move"], "a failure is reported")
settings.values = { "display.handler": "hyprmon" }; root.filesHandler = "hyprmon"

// the card: the files first, then the setting, and no second run for the setting's change
started.length = 0
root.useHandler("sekaipop", ["DP-3|on|2560x1440@143.97|0|0|1.25"])
end(true, "missing DP-3")
eq([started, root.filesHandler, settings.get("display.handler"), root.layoutMissing], [["sh display-handler.sh use sekaipop DP-3|on|2560x1440@143.97|0|0|1.25"], "sekaipop", "sekaipop", ["DP-3"]],
   "the card's switch runs display-handler.sh once")
eq(specReader.running, false, "and nothing is read again")

// hyprmon not found: the card can't switch to it, and says why
root.available = false
started.length = 0
root.useHandler("hyprmon")
eq([started, settings.get("display.handler"), root.message], [[], "sekaipop", "hyprmon isn't found: install it (or put it on the PATH) first"], "no switch to a hyprmon that isn't there")
settings.values = { "display.handler": "hyprmon" }; root.filesHandler = "hyprmon"
eq(root.missing, true, "the setting says hyprmon, hyprmon isn't found: missing")
root.useHandler("sekaipop", [])
end(true, "")
eq([settings.get("display.handler"), root.missing], ["sekaipop", false], "the way back to SekaiPop works without hyprmon")
root.available = true
settings.values = { "display.handler": "hyprmon" }; root.filesHandler = "hyprmon"

// apply: a name made in hyprmon's own app goes through; a refused one still runs the
// no-screen check and says why
started.length = 0
root.apply("Laptop (solo)", "auto")
eq(started, ["sh hyprmon.sh apply Laptop (solo)"], "a profile named in hyprmon's app is applied (one argument)")
end(true, "")
const guards = guardSoon.restarts
started.length = 0
root.apply("Desk/2", "auto")
eq([started, guardSoon.restarts - guards, root.message], [[], 1, "Couldn't apply Desk/2: a profile name can't contain /"],
   "a refused apply runs no hyprmon, but the no-screen check, and says why")

if (fails) { console.log(fails + " failed"); process.exit(1) }
console.log("hyprmon_handler_sim: all passed")
