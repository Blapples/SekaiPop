import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common

// A snapshot, not a filesystem watcher. All stat/readdir calls are in a killable
// worker so an offline SSHFS/rclone mount cannot hold the shell's file thread.
Scope {
    id: root

    property string path: ""
    property bool active: false
    property string state: "loading"
    property string livePath: ""
    property string note: ""
    property int revision: 0
    property bool pending: false
    readonly property alias model: entries

    ListModel { id: entries }

    function reload() {
        root.revision++
        root.livePath = ""
        entries.clear()
        root.note = ""
        root.state = "loading"
        root.pending = root.active && root.path !== ""
        if (reader.running)
            reader.signal(9)
        else
            Qt.callLater(root.start)
    }

    function start() {
        if (!root.pending || reader.running || !root.active)
            return
        root.pending = false
        reader.revision = root.revision
        reader.exec(["python3", Directories.script("system/files-stack.py"),
                     FilesStackService.readMode === "safe" ? "list" : "auto", root.path,
                     FilesStackService.showHidden ? "1" : "0", FilesStackService.sortBy,
                     FilesStackService.reverse ? "1" : "0", FilesStackService.foldersFirst ? "1" : "0",
                     String(FilesStackService.entryLimit)])
        deadline.restart()
    }

    onPathChanged: root.reload()
    onActiveChanged: root.reload()
    Component.onCompleted: root.reload()
    Component.onDestruction: {
        if (reader.running)
            reader.signal(9)
    }

    Connections {
        target: FilesStackService
        function onReadModeChanged() { root.reload() }
        function onShowHiddenChanged() { root.reload() }
        function onSortByChanged() { root.reload() }
        function onReverseChanged() { root.reload() }
        function onFoldersFirstChanged() { root.reload() }
        function onEntryLimitChanged() { root.reload() }
    }

    Timer {
        id: deadline
        interval: FilesStackService.readTimeout * 1000
        onTriggered: {
            if (reader.revision === root.revision && reader.running) {
                root.state = "timeout"
                root.note = "The folder did not respond within " + FilesStackService.readTimeout
                    + " seconds. Check the mount, then Retry."
                reader.signal(9)
            }
        }
    }

    Process {
        id: reader
        property int revision: -1
        stdout: StdioCollector {
            onStreamFinished: {
                if (reader.revision !== root.revision || !root.active || root.state !== "loading")
                    return
                try {
                    const result = JSON.parse(text)
                    for (const row of result.rows)
                        entries.append(row)
                    root.note = result.note || ""
                    root.livePath = result.state === "live" ? result.path : ""
                    root.state = result.state
                } catch (error) {
                    root.state = "unavailable"
                    root.note = "Could not read the folder. Check the mount and try again."
                }
            }
        }
        onExited: (code, status) => {
            deadline.stop()
            if (reader.revision === root.revision && root.state === "loading") {
                root.state = "unavailable"
                root.note = "The folder reader stopped. Check that python3 is installed, then Retry."
            }
            Qt.callLater(root.start)
        }
    }
}
