pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import "../modules/sekai/bar/CalendarMath.js" as CM

// Google Calendar through gcalcli, shared by every calendar widget (the bar popup and the
// desktop card), so there is ONE fetch and ONE copy. It does nothing until it is switched on:
// Settings -> General -> Google Calendar (see docs/GOOGLE-CALENDAR.md for the one-time
// gcalcli sign-in).
//
//   google.enabled      off by default; while off nothing runs, no Google entry is shown,
//                       and the kept copy is deleted
//   google.calendars    optional calendar names, separated by commas (empty = all of them)
//   google.gcalcliPath  optional path to gcalcli (empty = `gcalcli` from the PATH)
//
// Asks Google from last month to 14 months ahead when it is switched on, then every 30
// minutes, and on the refresh keys. The last answer is kept in its own file
// (scripts/state/google-agenda-state.sh) and loaded first, so the entries are there at once and
// offline. The plain logic (the command, reading the answer) is CalendarMath.js, with tests.
Singleton {
    id: root

    readonly property bool enabled: SettingsService.flag("google.enabled")
    // The raw text, watched as a string: SettingsService.change() replaces its whole `values`
    // object on every save, so a binding that builds a new list from it re-ran (and refetched,
    // a Python process and a Google call) on ANY setting changed anywhere. A string that comes
    // out the same doesn't signal a change; the list is derived from it only when asked.
    readonly property string calendarsText: String(SettingsService.get("google.calendars") || "")
    readonly property var calendars: CM.splitCalendars(root.calendarsText)
    readonly property string gcalcli: {
        const p = String(SettingsService.get("google.gcalcliPath")).trim()
        return p !== "" ? p : "gcalcli"
    }

    // Which of the five attribute colours Google entries wear (0..4).
    property int colorIndex: 0
    // Automatic refresh in minutes (0 = only when switched on and on the refresh keys).
    property int refreshMinutes: 30

    // The answer we hold, whether or not it is switched on (so switching on shows it at once).
    property var held: ({})
    property string heldStamp: ""

    // { "2026-11-12": [ { title, time, end, allDay }, ... ] }, empty while it is off.
    readonly property var agenda: root.enabled ? root.held : ({})
    // The same, flat and in the card's entry shape.
    readonly property var entries: CM.googleEntries(root.agenda, root.colorIndex)

    property bool syncing: false
    property string syncError: ""
    readonly property string syncedAt: root.enabled ? root.heldStamp : ""

    readonly property string script: Directories.script("state/google-agenda-state.sh")

    // Another fetch is wanted after the running one (the settings changed meanwhile).
    property bool again: false
    property bool cacheLoaded: false

    function refresh() {
        if (!root.enabled || !root.cacheLoaded)
            return
        if (root.syncing) {
            root.again = true
            return
        }
        const range = CM.googleRange(new Date())
        root.syncing = true
        root.syncError = ""
        fetchProc.command = CM.gcalcliCommand(root.script, root.gcalcli, root.calendars, range.from, range.to)
        fetchProc.running = true
    }

    function apply(r) {
        if (r.ok) {
            root.held = r.agenda
            root.heldStamp = r.syncedAt
            root.syncError = ""
        } else {
            root.syncError = r.error      // the last good copy stays
        }
    }

    // The kept copy, read once when it is first switched on (or at startup, if it is on).
    function start() {
        if (!root.enabled || root.cacheLoaded || loadProc.running)
            return
        loadProc.running = true
    }

    Process {
        id: loadProc
        command: ["sh", root.script, "load"]
        stdout: StdioCollector {
            onStreamFinished: {
                const stamp = CM.syncStamp(text)
                if (stamp !== "") {
                    root.held = CM.parseAgenda(text)
                    root.heldStamp = stamp
                }
                root.cacheLoaded = true
                root.refresh()
            }
        }
    }

    Process {
        id: fetchProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.syncing = false
                if (root.enabled)
                    root.apply(CM.agendaResult(text))
                else
                    clearProc.running = true   // switched off mid-fetch: the script just kept a copy
                if (root.again) {
                    root.again = false
                    root.refresh()
                }
            }
        }
    }

    onEnabledChanged: {
        root.syncError = ""
        if (root.enabled) {
            root.start()
        } else {
            // Switched off: the kept copy holds private event titles, so it goes too (the
            // next switch-on asks Google again).
            root.held = ({})
            root.heldStamp = ""
            root.cacheLoaded = false
            clearProc.running = true
        }
    }

    Process {
        id: clearProc
        command: ["sh", root.script, "clear"]
    }

    // Other calendars, or another gcalcli: ask again, once, a moment after the last keystroke.
    onCalendarsTextChanged: root.settingsChanged()
    onGcalcliChanged: root.settingsChanged()

    function settingsChanged() {
        if (root.enabled && root.cacheLoaded)
            changeDebounce.restart()
    }

    Timer {
        id: changeDebounce
        interval: 600
        onTriggered: root.refresh()
    }

    Timer {
        interval: Math.max(1, root.refreshMinutes) * 60000
        running: root.enabled && root.refreshMinutes > 0
        repeat: true
        onTriggered: root.refresh()
    }

    Component.onCompleted: root.start()
}
