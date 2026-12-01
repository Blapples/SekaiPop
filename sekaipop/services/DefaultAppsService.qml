pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

// On-demand only: reading Settings never writes or restores an association.
Singleton {
    id: root

    property var rows: []
    property string note: ""
    readonly property bool busy: runner.running
    readonly property string script: Directories.script("system/default-apps.py")

    function refresh() {
        if (!root.busy) {
            root.note = ""
            runner.exec(["python3", root.script, "list"])
        }
    }

    function choose(kind, desktopId) {
        if (!root.busy) {
            root.note = ""
            runner.exec(["python3", root.script, "set", kind, desktopId])
        }
    }

    Process {
        id: runner
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim() === "")
                    return
                try {
                    root.rows = JSON.parse(text).rows
                } catch (error) {
                    root.note = "Could not read default apps. Try refreshing."
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim() !== "")
                    root.note = text.trim()
            }
        }
        onExited: (code, status) => {
            if (code !== 0 && root.note === "")
                root.note = "Could not update default apps. Check that python3 and xdg-utils are installed."
        }
    }
}
