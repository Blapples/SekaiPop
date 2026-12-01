pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
// Adjust if your services/ folder is not next to modules/.
import "../modules/sekai/bar/CalendarMath.js" as CM

// Google Calendar through gcalcli, shared by every calendar widget (the desktop card,
// and the bar popup if you point it here too), so there is ONE fetch and ONE copy.
//
// One-time setup in a terminal: install gcalcli, make your own free Google Cloud OAuth client
// (Desktop app) and run `gcalcli --client-id=<id>.apps.googleusercontent.com init` once; it opens
// a browser to sign in and gcalcli remembers the login. Steps are in the README under "Calendar".
Singleton {
    id: root

    property string gcalcli: "gcalcli"
    // Extra global flags, e.g. ["--calendar", "Work"] to limit calendars.
    property var gcalcliArgs: []
    // Which of the five attribute colours Google entries wear (0..4).
    property int colorIndex: 0
    // Automatic refresh in minutes (0 = only at startup and on the refresh key).
    property int refreshMinutes: 30

    // { "2026-11-12": [ { title, time, end, allDay }, ... ] }
    // Stored by CalendarCardService in the shared calendarcard.json file.
    readonly property var agenda: CalendarCardService.googleAgenda
    // The same, flat and in the card's entry shape.
    readonly property var entries: CM.googleEntries(root.agenda, root.colorIndex)

    property bool syncing: false
    property string syncError: ""
    readonly property string syncedAt: CalendarCardService.googleSyncedAt
    readonly property string failMark: "__GCAL_FAILED__"

    // From last month to 14 months ahead.
    function refresh() {
        if (root.syncing)
            return
        const today = new Date()
        const a = CM.monthStart(today, -1)
        const b = CM.monthStart(today, 14)
        root.syncing = true
        root.syncError = ""
        fetchProc.command = ["sh", "-c", "\"$@\" 2>&1 || echo " + root.failMark, "sh", root.gcalcli]
            .concat(root.gcalcliArgs)
            .concat(["--nocolor", "agenda", "--tsv",
                     CM.dayKey(a.getFullYear(), a.getMonth(), a.getDate()),
                     CM.dayKey(b.getFullYear(), b.getMonth(), b.getDate())])
        fetchProc.running = true
    }

    Process {
        id: fetchProc

        stdout: StdioCollector {
            onStreamFinished: {
                root.syncing = false
                if (text.indexOf(root.failMark) >= 0) {
                    const lines = text.split("\n").map(s => s.trim())
                        .filter(s => s.length > 0 && s !== root.failMark)
                    root.syncError = lines.length > 0 ? lines[0] : "gcalcli failed"
                } else {
                    const parsed = CM.parseAgenda(text)
                    const n = new Date()
                    const stamp = CM.pad2(n.getHours()) + ":" + CM.pad2(n.getMinutes())
                    CalendarCardService.setGoogleAgenda(parsed, stamp)
                }
            }
        }
    }

    Timer {
        interval: Math.max(1, root.refreshMinutes) * 60000
        running: root.refreshMinutes > 0
        repeat: true
        onTriggered: root.refresh()
    }

    Component.onCompleted: root.refresh()
}
