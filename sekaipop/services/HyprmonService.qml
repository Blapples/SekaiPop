pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common
import "../modules/common/functions/HyprmonMath.js" as HM
import "../modules/common/functions/DisplayMath.js" as DM

// hyprmon as the display handler (Settings > Hyprland > Displays: "Display handler").
// hyprmon (github.com/erans/hyprmon) keeps monitor profiles and writes the one in use to
// ~/.config/hypr/hyprmon.lua; this service lists its profiles, applies them (always with
// hyprmon's own `-profile`), saves the Displays card's screens into one, renames, deletes
// and reorders them (scripts/hyprland/hyprmon.sh, on hyprmon's own files), and adds what
// hyprmon has no part for: switching profile by itself when screens are plugged in or
// out, and never leaving you with no screen on.
//
// Picking a profile (modules/common/functions/HyprmonMath.js): only profiles that turn
// on at least one screen and whose screens that are on are all plugged in; the one that
// knows exactly the screens plugged in first; a tie goes to the profile used last on
// these screens (remembered here), then to the first in your order.
//
//     HyprmonService.apply("Work-3")
//     HyprmonService.saveProfile("Desk 4", monitors)   // monitors in hyprmon's shape
//
// Only does anything while the handler is hyprmon (`on`). State (the profile used last on
// each set of screens): ~/.local/state/sekaipop/hyprmon.json.
//
// The files follow the setting wherever it is changed from: the card (useHandler), but
// also a desktop preset worn, Settings > General's reset, or `qs ipc call options set
// display.handler ...`. When `display.handler` changes and the files were put for the
// other handler, display-handler.sh is run here (reconcile()), so hyprmon.lua is never
// left loaded while SekaiPop is said to keep the screens, nor the other way round.
Singleton {
    id: root

    // hyprmon is installed (on the PATH, or in Go's bin folder: hyprmon.sh which).
    property bool available: false
    // Whether hyprmon was looked for yet.
    property bool checked: false
    // The handler the setting names ("hyprmon", or "sekaipop" for anything else).
    readonly property string wantedHandler: SettingsService.get("display.handler") === "hyprmon" ? "hyprmon" : "sekaipop"
    // The handler is hyprmon (and it is there).
    readonly property bool on: root.available && root.wantedHandler === "hyprmon"
    // The setting says hyprmon, but hyprmon is not found (uninstalled, or out of the
    // shell's PATH): the card says so and keeps the way back to SekaiPop. Nothing is
    // saved to monitors.lua meanwhile (hyprmon.lua would override it).
    readonly property bool missing: root.checked && !root.available && root.wantedHandler === "hyprmon"
    readonly property bool autoSwitch: root.on && SettingsService.flag("display.hyprmonAuto")

    // [{ name, monitors, created_at, updated_at }] in the user's order.
    property var profiles: []
    // The profile hyprmon says is on now ("" = none matches the screens exactly).
    property string active: ""
    // The profile put on last from here (by hand or automatically).
    property string lastApplied: ""
    // The profile the card calls "on now": hyprmon's own answer, or, when hyprmon finds
    // none (it compares a screen that is off by its position too, which Hyprland and the
    // profile may not agree on), the one put on last.
    readonly property string current: root.active !== "" ? root.active
        : (root.profile(root.lastApplied) ? root.lastApplied : "")
    // { setKey: profileName }: the profile used last on each set of screens.
    property var remembered: ({})
    // A command is running (the card shows it and does not start another).
    property bool busy: false
    // What happened last, for the card ("Switched to Work-3", "Couldn't save ...").
    property string message: ""
    // The Displays card is in the middle of a change (Apply, then the "keep these?"
    // countdown): never switch profile under it (DisplayService sets it).
    property bool held: false
    // The screens plugged in changed while switching was held: choose once it is let go.
    property bool pendingPlug: false
    onHeldChanged: if (!root.held && root.pendingPlug) root.checkSoon(root.autoSwitch ? "choose" : "guard")
    // The screens plugged in at the last look (HM.setKey): a switch is only chosen when
    // they change. Turning a screen off or on sends Hyprland's monitorremoved /
    // monitoradded too, but plugs nothing in or out.
    property string lastSetKey: ""

    readonly property string script: Directories.script("hyprland/hyprmon.sh")
    readonly property string handlerScript: Directories.script("hyprland/display-handler.sh")
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/sekaipop"

    function profile(name) {
        return root.profiles.find(p => p.name === name) || null
    }

    function summary(name) {
        return HM.summary(root.profile(name))
    }

    // ===== reading =====
    function refresh() {
        if (!root.available) {
            // The setting says hyprmon but it was not found: look again (the card asks
            // every few seconds), so installing it or fixing the PATH shows up.
            if (root.missing && !checker.running)
                checker.running = true
            return
        }
        if (!lister.running)
            lister.running = true
    }

    Process {
        id: checker
        command: ["sh", root.script, "which"]
        stdout: StdioCollector {
            onStreamFinished: {
                const was = root.available
                root.available = text.trim() !== ""
                root.checked = true
                if (root.available && !was)
                    root.refresh()
            }
        }
    }

    Process {
        id: lister
        command: ["sh", root.script, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const list = JSON.parse(text)
                    if (Array.isArray(list) && JSON.stringify(list) !== JSON.stringify(root.profiles))
                        root.profiles = list
                } catch (e) {
                    console.warn("HyprmonService: couldn't read the profiles (" + e + ")")
                }
                if (!activeReader.running)
                    activeReader.running = true
            }
        }
    }

    Process {
        id: activeReader
        command: ["sh", root.script, "active"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.active = text.trim()
                // A check waiting for the profiles to be read (see `settle`).
                if (root.wantCheck !== "") {
                    const what = root.wantCheck
                    root.wantCheck = ""
                    root.readScreens(what)
                }
            }
        }
    }

    // "choose" / "guard" once the profiles have been read again, or "".
    property string wantCheck: ""

    // ===== state =====
    FileView {
        id: state
        path: root.stateDir + "/hyprmon.json"
        onLoaded: {
            try {
                const s = JSON.parse(text())
                root.remembered = (s && typeof s.remembered === "object" && s.remembered) || {}
                root.lastApplied = (s && typeof s.lastApplied === "string") ? s.lastApplied : ""
            } catch (e) {
                root.remembered = {}
            }
        }
    }

    function saveState() {
        state.setText(JSON.stringify({ remembered: root.remembered, lastApplied: root.lastApplied }, null, 2) + "\n")
    }

    // ===== commands =====
    // One command at a time, in the order asked: a command asked for while another runs
    // waits its turn (it was dropped before, so a Keep or an automatic switch made during
    // a rename was lost). `then(ok, output)` runs after it.
    property var pending: null
    property var queue: []
    property var pendingJob: null

    // The queue as a JS array: a `var` property holding an array reads back as a QML list,
    // which lacks some array methods (flatMap: the queue stopped on it).
    function jobs() {
        return Array.from(root.queue)
    }
    // A finished command's `then` is running: what it asks for waits for the queue.
    property bool inCallback: false

    Process {
        id: runner
        stdout: StdioCollector { id: runOut }
        stderr: StdioCollector { id: runErr }
        onExited: code => root.finished(code === 0, (runOut.text + "\n" + runErr.text).trim())
    }

    // The running command ended: its `then`, then the next one waiting.
    function finished(ok, output) {
        const then = root.pending, job = root.pendingJob
        root.pending = null
        root.pendingJob = null
        root.inCallback = true
        try {
            if (then)
                then(ok, output, job)
        } catch (e) {
            console.warn("HyprmonService: " + e)
        }
        // Always, or every later command would wait for ever.
        root.inCallback = false
        if (!root.next())
            root.refresh()
    }

    // `hyprmonOnly`: the command is about hyprmon's profiles (apply, save, rename, delete,
    // order). If the handler is no longer hyprmon when its turn comes (switched to SekaiPop
    // while it waited), it is dropped: it would change the screens, or write hyprmon's
    // rules back after they were set aside.
    // `target` (apply and save): { name, at, existing }: the profile the command is for,
    // where its name is in `args`, and whether it was an existing profile when asked
    // for. A rename that succeeds meanwhile retargets it, a delete drops it
    // (retarget()); `then` gets the job, so it reports the name used.
    function run(args, then, hyprmonOnly, target) {
        root.queue = root.jobs().concat([{ args: args, then: then || null, hyprmonOnly: hyprmonOnly === true, target: target || null }])
        if (!runner.running && !root.inCallback)
            root.next()
        return true
    }

    // A profile was renamed (`newName`) or deleted (""): the waiting apply / save commands
    // for it follow the new name, or, for a deleted one, are dropped. A save that makes a
    // new profile of that name (asked for after the delete) is left alone.
    function retarget(oldName, newName) {
        let dropped = 0
        const kept = []
        const all = root.jobs()
        for (let i = 0; i < all.length; i++) {
            const j = all[i]
            if (!j.target || !j.target.existing || j.target.name !== oldName) {
                kept.push(j)
            } else if (newName === "") {
                dropped++
            } else {
                const args = Array.from(j.args)
                args[j.target.at] = newName
                kept.push(Object.assign({}, j, { args: args, target: Object.assign({}, j.target, { name: newName }) }))
            }
        }
        root.queue = kept
        if (dropped > 0)
            root.message = "Deleted " + oldName + ": its waiting change was dropped"
    }

    // Start the next waiting command; false when there is none.
    function next() {
        if (runner.running)
            return true
        const dropped = root.jobs().filter(j => j.hyprmonOnly && !root.on).length
        if (dropped > 0) {
            root.queue = root.jobs().filter(j => !(j.hyprmonOnly && !root.on))
            root.message = "SekaiPop keeps your screens now: " + dropped + " waiting hyprmon change" + (dropped > 1 ? "s" : "") + " dropped"
        }
        if (root.queue.length === 0) {
            root.busy = false
            return false
        }
        const job = root.jobs()[0]
        root.queue = root.jobs().slice(1)
        root.busy = true
        root.pending = job.then
        root.pendingJob = job
        runner.command = job.args
        runner.running = true
        return true
    }

    // A profile was renamed / deleted from here (DisplayService follows its Keep target, the
    // card its picked profile: only once the rename has worked).
    signal profileRenamed(string oldName, string newName)
    signal profileRemoved(string name)

    // After switching to SekaiPop: the screens on now that its saved layout (monitors.lua)
    // does not know. Empty: nothing to ask.
    property var layoutMissing: []

    // Save the screens as they are as SekaiPop's layout (`specs`: displays.sh's form).
    function saveSekaipopLayout(specs) {
        root.layoutMissing = []
        if (!specs || specs.length === 0)
            return
        root.run(["sh", Directories.script("hyprland/displays.sh"), "save"].concat(specs), (ok, out) => {
            root.message = ok ? "Saved these screens as SekaiPop's layout" : "Couldn't save the layout" + (out ? ": " + out.split("\n").slice(-1)[0] : "")
        })
    }

    // Change the display handler ("sekaipop" / "hyprmon"). The other one's monitor rules
    // are set aside so a reload loads only the chosen one's (scripts/hyprland/
    // display-handler.sh); `specs` (displays.sh's form, the screens now) become
    // monitors.lua when SekaiPop has none yet. With hyprmon, the profile for these screens
    // is then chosen as on a plug. The setting only changes once the files have.
    function useHandler(id, specs) {
        if (id !== "sekaipop" && id !== "hyprmon")
            return
        if (id === SettingsService.get("display.handler"))
            return
        if (id === "hyprmon" && !root.available) {
            root.message = "hyprmon isn't found: install it (or put it on the PATH) first"
            return
        }
        // The switch waits for a change already under way (a save, an apply): the choice
        // only moves once it is done, so say that it is coming.
        if (root.busy)
            root.message = "Switching to " + (id === "hyprmon" ? "hyprmon" : "SekaiPop") + " once the current change is done…"
        root.run(["sh", root.handlerScript, "use", id].concat(id === "sekaipop" ? (specs || []) : []), (ok, out) => {
            if (!ok) {
                root.message = "Couldn't switch the display handler" + (out ? ": " + out.split("\n").slice(-1)[0] : "")
                return
            }
            // the files are put for `id` first, so the setting's change below has nothing
            // left to reconcile
            root.filesHandler = id
            SettingsService.set("display.handler", id)
            root.switched(id, out)
        })
    }

    // The files were put for `id` (display-handler.sh's output `out`).
    function switched(id, out) {
        root.message = id === "hyprmon" ? "hyprmon keeps your screens now" : "SekaiPop keeps your screens now (hyprmon's rules are set aside)"
        // SekaiPop's saved layout is from another desk: the card asks (saveSekaipopLayout).
        const miss = (String(out || "").split("\n").find(l => l.startsWith("missing ")) || "").slice(8).trim()
        root.layoutMissing = id === "sekaipop" && miss !== "" ? miss.split(/\s+/) : []
        if (id === "hyprmon") {
            root.lastSetKey = ""
            root.checkSoon(root.autoSwitch ? "choose" : "guard")
        }
    }

    // ===== the files follow the setting =====
    // The handler the files were last put for ("" until the settings are read: the files
    // are then taken as they are, so a hyprmon.lua that hyprmon wrote by hand while
    // SekaiPop was the handler is not set aside at login).
    property string filesHandler: ""
    // A reconcile is under way (reading the screens, or display-handler.sh queued).
    property bool reconciling: false
    onWantedHandlerChanged: root.reconcile()

    Connections {
        target: SettingsService
        function onLoadedChanged() {
            root.settingsRead()
        }
    }

    function settingsRead() {
        if (SettingsService.loaded && root.filesHandler === "")
            root.filesHandler = root.wantedHandler
    }

    // The setting names another handler than the files were put for (a preset, a reset,
    // `options set`): put the files right. With SekaiPop the screens as they are now are
    // read first, for a monitors.lua when there is none (as from the card).
    function reconcile() {
        if (root.filesHandler === "" || root.reconciling || root.wantedHandler === root.filesHandler)
            return
        root.reconciling = true
        if (root.wantedHandler === "sekaipop") {
            if (!specReader.running)
                specReader.running = true
        } else {
            root.reconcileWith([])
        }
    }

    function reconcileWith(specs) {
        const id = root.wantedHandler
        root.run(["sh", root.handlerScript, "use", id].concat(id === "sekaipop" ? specs : []), (ok, out) => {
            root.reconciling = false
            if (!ok) {
                root.message = "Couldn't put the monitor files right for " + (id === "hyprmon" ? "hyprmon" : "SekaiPop")
                               + (out ? ": " + out.split("\n").slice(-1)[0] : "")
                return
            }
            root.filesHandler = id
            root.switched(id, out)
            // changed again while this ran: once more
            root.reconcile()
        })
    }

    // The screens now in displays.sh's form, monitors.lua's fields only (as the card's
    // DisplayService.plainLiveSpecs()), from `hyprctl -j monitors all`.
    function plainSpecs(list) {
        return list.filter(m => m.name !== "FALLBACK" && !String(m.name).startsWith("HEADLESS")).map(m => {
            const on = m.disabled !== true
            const modes = DM.parseModes(m.availableModes || [])
            return DM.spec(String(m.name), on, DM.matchMode(modes, m.width | 0, m.height | 0, Number(m.refreshRate) || 0),
                           on ? (m.x | 0) : undefined, on ? (m.y | 0) : undefined, Number(m.scale) || 1)
        })
    }

    Process {
        id: specReader
        command: ["hyprctl", "-j", "monitors", "all"]
        stdout: StdioCollector {
            onStreamFinished: {
                let specs = []
                try {
                    specs = root.plainSpecs(JSON.parse(text))
                } catch (e) {
                    // no screens read: an existing monitors.lua is still brought back
                }
                root.reconcileWith(specs)
            }
        }
    }

    // Put a profile on. `why` is "auto" for a switch made by itself (it says so).
    function apply(name, why) {
        if (!root.on)
            return
        if (!HM.validName(name)) {
            // Refused here, so hyprmon is not run: the screens stay as they are, which after
            // an unplug may be none lit (a profile with the laptop panel off). The no-screen
            // check runs as after a failed apply, and the card says why.
            root.message = "Couldn't apply " + name + ": " + HM.nameProblem(name)
            guardSoon.restart()
            return
        }
        root.quietUntil = Date.now() + root.quietMs
        root.run(["sh", root.script, "apply", name], (ok, out, job) => {
            name = job && job.target ? job.target.name : name
            if (!ok) {
                root.message = "Couldn't apply " + name + (out ? ": " + out.split("\n").slice(-1)[0] : "")
                // The screens may be left as they were (an undock with the panel off): the
                // no-screen check runs after a failed apply too.
                guardSoon.restart()
                return
            }
            root.lastApplied = name
            root.message = (why === "auto" ? "Switched to " : "Applied ") + name
            root.rememberNow(name)
            if (why === "auto")
                Quickshell.execDetached(["notify-send", "-a", "Shell", "-i", "material:monitor", "Displays", "Switched to the " + name + " profile"])
            // hyprmon reloads Hyprland: look again once it has, and make sure a screen is on.
            guardSoon.restart()
        }, true, { name: name, at: 3, existing: true })
    }

    // Save screens into a profile (a new one goes last), then put it on with hyprmon so
    // hyprmon.lua is written from it. `monitors` in hyprmon's shape (HM.toProfileMonitor).
    function saveProfile(name, monitors, then) {
        if (!root.on || !monitors || monitors.length === 0)
            return false
        if (!HM.validName(name)) {
            root.message = "Couldn't save " + name + ": " + HM.nameProblem(name)
            return false
        }
        const old = root.profile(name)
        const all = HM.mergeMonitors(old ? old.monitors : [], monitors)
        // The profile goes through a file made by mktemp (a new name, 0600, never an
        // existing path or a symlink), removed by the trap however the save ends.
        return root.run(["sh", "-c", "t=$(mktemp) || exit 1; trap 'rm -f \"$t\"' EXIT; printf '%s' \"$1\" > \"$t\" && sh \"$2\" save \"$3\" \"$t\"",
                         "sh", JSON.stringify({ monitors: all }), root.script, name], (ok, out, job) => {
            name = job && job.target ? job.target.name : name
            root.message = ok ? "Saved to " + name : "Couldn't save " + name + (out ? ": " + out.split("\n").slice(-1)[0] : "")
            if (ok)
                root.apply(name, "save")
            if (then)
                then(ok)
        }, true, { name: name, at: 6, existing: old !== null })
    }

    function rename(oldName, newName) {
        if (!root.on || oldName === newName)
            return
        if (!HM.validName(oldName) || !HM.validName(newName)) {
            root.message = "Couldn't rename: " + HM.nameProblem(HM.validName(newName) ? oldName : newName)
            return
        }
        if (root.profile(newName)) {
            root.message = "There is already a profile called " + newName
            return
        }
        root.run(["sh", root.script, "rename", oldName, newName], (ok, out) => {
            root.message = ok ? "Renamed to " + newName : "Couldn't rename: " + out
            if (!ok)
                return
            const next = {}
            Object.keys(root.remembered).forEach(k => { next[k] = root.remembered[k] === oldName ? newName : root.remembered[k] })
            root.remembered = next
            if (root.lastApplied === oldName)
                root.lastApplied = newName
            root.saveState()
            root.retarget(oldName, newName)
            root.profileRenamed(oldName, newName)
        }, true)
    }

    function remove(name) {
        if (!root.on || !HM.validName(name))
            return
        root.run(["sh", root.script, "delete", name], (ok, out) => {
            root.message = ok ? "Deleted " + name + " (a copy is in ~/.config/hyprmon/backups)" : "Couldn't delete: " + out
            if (!ok)
                return
            const next = {}
            Object.keys(root.remembered).forEach(k => { if (root.remembered[k] !== name) next[k] = root.remembered[k] })
            root.remembered = next
            root.saveState()
            root.retarget(name, "")
            root.profileRemoved(name)
        }, true)
    }

    // Move a profile one place earlier (-1) or later (+1) in the order.
    function move(name, step) {
        const names = root.profiles.map(p => p.name)
        const i = names.indexOf(name), j = i + step
        if (!root.on || i < 0 || j < 0 || j >= names.length)
            return
        names.splice(i, 1)
        names.splice(j, 0, name)
        root.run(["sh", root.script, "order"].concat(names), null, true)
    }

    // ===== the screens plugged in =====
    // What to do once the screens have been read: "choose" or "guard".
    property string afterRead: ""

    function readScreens(then) {
        root.afterRead = then
        if (!screens.running)
            screens.running = true
    }

    Process {
        id: screens
        command: ["hyprctl", "-j", "monitors", "all"]
        stdout: StdioCollector {
            onStreamFinished: {
                let list
                try {
                    list = JSON.parse(text)
                } catch (e) {
                    return
                }
                // Hyprland's stand-ins (no screen at all, a virtual one) are not screens.
                const real = list.filter(m => m.name !== "FALLBACK" && !String(m.name).startsWith("HEADLESS"))
                const ids = HM.hardwareIds(real.map(m => ({ name: m.name, make: m.make, model: m.model, serial: m.serial })))
                const connected = real.map(m => ({ name: m.name, hwid: ids[m.name] || "", on: m.disabled !== true }))
                const key = HM.setKey(connected)
                // Only a choice made marks these screens as handled: a guard-only read, or a
                // choice that has to wait (the Apply countdown), leaves the change pending.
                // When no choice is made now, "never no screen" still runs (held or not);
                // a choice does that itself when nothing fits.
                const step = HM.topologyStep({ lastSetKey: root.lastSetKey, pending: root.pendingPlug }, key, root.afterRead, root.held)
                root.lastSetKey = step.lastSetKey
                root.pendingPlug = step.pending
                if (step.action === "choose")
                    root.choose(connected)
                else
                    root.guard(connected)
            }
        }
    }

    function rememberNow(name) {
        root.rememberName = name
        if (!rememberReader.running)
            rememberReader.running = true
    }

    property string rememberName: ""

    Process {
        id: rememberReader
        command: ["hyprctl", "-j", "monitors", "all"]
        stdout: StdioCollector {
            onStreamFinished: {
                const name = root.rememberName
                if (name === "")
                    return
                try {
                    const real = JSON.parse(text).filter(m => m.name !== "FALLBACK" && !String(m.name).startsWith("HEADLESS"))
                    const ids = HM.hardwareIds(real.map(m => ({ name: m.name, make: m.make, model: m.model, serial: m.serial })))
                    const key = HM.setKey(real.map(m => ({ name: m.name, hwid: ids[m.name] || "" })))
                    const next = Object.assign({}, root.remembered)
                    next[key] = name
                    root.remembered = next
                } catch (e) {}
                root.saveState()
            }
        }
    }

    // Auto-switch: the best profile for these screens, unless it is on already.
    function choose(connected) {
        if (!root.autoSwitch || connected.length === 0)
            return
        const pick = HM.chooseProfile(root.profiles, connected, root.remembered)
        if (pick === "") {
            root.guard(connected)
            return
        }
        if (pick === root.active && connected.some(c => c.on))
            return
        root.apply(pick, "auto")
    }

    // Never no screen: if every plugged-in screen is off, turn one on (the laptop's own
    // first), at its preferred mode, and say so.
    function guard(connected) {
        if (!root.on || connected.length === 0 || connected.some(c => c.on))
            return
        const pickOne = connected.find(c => /^(eDP|LVDS|DSI)/.test(c.name)) || connected[0]
        Quickshell.execDetached(["hyprctl", "eval", "hl.monitor({ output = \"" + pickOne.name + "\", mode = \"preferred\", position = \"auto\", scale = 1, disabled = false })"])
        root.message = "No screen was on: turned " + pickOne.name + " on"
        Quickshell.execDetached(["notify-send", "-a", "Shell", "-u", "critical", "-i", "material:monitor", "Displays",
                                 "No screen was on, so " + pickOne.name + " was turned back on. Save a profile for these screens."])
    }

    // ===== plugging in and out =====
    // Hyprland sends several events for one plug (and our own apply reloads Hyprland,
    // which sends them again): wait for them to settle, and ignore the ones an apply
    // of ours causes.
    readonly property int quietMs: 5000
    property double quietUntil: 0

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (!root.on)
                return
            const n = event.name
            if (n !== "monitoradded" && n !== "monitoraddedv2" && n !== "monitorremoved" && n !== "monitorremovedv2")
                return
            if (String(event.data).indexOf("FALLBACK") >= 0 || String(event.data).indexOf("HEADLESS") >= 0)
                return
            // During the quiet time after one of our own applies, look once it is over
            // rather than dropping the event: a real unplug may be among them. Since only a
            // choice marks the screens as handled (topologyStep), our own reload's events
            // then find the same screens and do nothing.
            const left = root.quietUntil - Date.now()
            if (left > 0) {
                afterQuiet.interval = left + settle.interval
                afterQuiet.restart()
                return
            }
            settle.restart()
        }
    }

    Timer {
        id: afterQuiet
        onTriggered: root.checkSoon(root.autoSwitch ? "choose" : "guard")
    }

    Timer {
        id: settle
        interval: 1500
        onTriggered: root.checkSoon(root.autoSwitch ? "choose" : "guard")
    }

    // Read the profiles again, then the screens, then choose / guard.
    function checkSoon(what) {
        if (!root.available)
            return
        root.wantCheck = what
        if (lister.running || activeReader.running)
            return
        lister.running = true
    }

    Timer {
        id: guardSoon
        interval: 2500
        onTriggered: root.readScreens("guard")
    }

    // At start the session may not match the profile hyprmon.lua was written from
    // (started undocked after a docked day): choose once.
    Timer {
        id: startCheck
        interval: 4000
        onTriggered: if (root.on) root.checkSoon(root.autoSwitch ? "choose" : "guard")
    }

    Component.onCompleted: {
        checker.running = true
        startCheck.start()
        root.settingsRead()
    }
}
