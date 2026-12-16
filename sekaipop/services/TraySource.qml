import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import QtQuick
import qs.modules.common

// The system side of the tray (like MediaSource.qml for media): what
// apps have put in the system tray over StatusNotifierItem, plus which
// of them you've pinned to the bar.
//
// On macOS, native accessory and background applications are discovered
// and mapped into system tray items, with menu bar management capabilities.
//
//   items          every tray icon that's currently published
//   pinnedItems    the ones you've pinned, in tray order — only the ones
//                  that are running right now (shown in the bar)
//   unpinnedItems  the rest (shown in the dropdown)
//   isPinned(i) / togglePinned(i)
//
// Pins are remembered by the app's own tray id and saved to
// ~/.local/state/sekaipop/tray.json (or under $XDG_STATE_HOME), so they
// survive restarts. A pinned app that isn't running just doesn't show;
// it's still pinned and comes back when the app does.
Scope {
    id: root

    readonly property bool isMac: Qt.platform.os === "osx"
    readonly property string swiftRunner: Directories.script("macos/run-swift.sh")
    readonly property string menubarScript: Directories.script("macos/menubar.swift")

    property var macStatus: null
    property var macItems: []
    readonly property var items: isMac ? macItems : SystemTray.items.values

    onItemsChanged: console.log("[tray] " + items.length + " item(s) in the system tray: "
        + items.map(i => i.id).join(", "))

    property var pinnedIds: []
    readonly property var pinnedItems: items.filter(i => pinnedIds.indexOf(i.id) !== -1)
    // Everything else — what the dropdown shows. An app is in exactly
    // one of the two places, never both.
    readonly property var unpinnedItems: items.filter(i => pinnedIds.indexOf(i.id) === -1)

    readonly property string stateDir:
        (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/sekaipop"

    // Which apps are asking for attention (their tray status is "needs
    // attention": a new message, a failed backup...). The pinned ones show it on
    // their own icon in the bar; the tray button shows it for the dropdown's.
    readonly property bool unpinnedAttention: unpinnedItems.some(i => i.status === Status.NeedsAttention)

    signal menuBarPeekRequested()
    property bool menuBarAutohide: false

    function isPinned(item) {
        return item ? pinnedIds.indexOf(item.id) !== -1 : false
    }

    function togglePinned(item) {
        if (!item)
            return
        // Always assign a fresh array — mutating in place wouldn't
        // notify the bindings above.
        pinnedIds = isPinned(item)
            ? pinnedIds.filter(id => id !== item.id)
            : pinnedIds.concat([item.id])
        store.setText(JSON.stringify(pinnedIds))
        if (isMac) {
            if (root.macStatus)
                root.syncMacItemsNative()
            else if (!macScanner.running)
                macScanner.running = true
        }
    }

    function activateApp(id, pid) {
        if (!isMac) return
        if (root.macStatus) {
            root.macStatus.activateApp(id, pid)
            return
        }
        Quickshell.execDetached(["sh", root.swiftRunner, root.menubarScript, "activate", String(pid > 0 ? pid : id)])
    }

    function quitApp(id, pid) {
        if (!isMac) return
        if (root.macStatus) {
            root.macStatus.quitApp(id, pid)
            return
        }
        Quickshell.execDetached(["sh", root.swiftRunner, root.menubarScript, "quit", String(pid > 0 ? pid : id)])
        macPoll.restart()
    }

    function peekMenuBar() {
        root.menuBarPeekRequested()
    }

    function toggleAutohide() {
        if (!isMac) return
        root.menuBarAutohide = !root.menuBarAutohide
        Quickshell.execDetached(["sh", root.swiftRunner, root.menubarScript, "autohide", "toggle"])
    }

    function openSettings() {
        if (!isMac) return
        Quickshell.execDetached(["sh", root.swiftRunner, root.menubarScript, "settings"])
    }

    function openControlCenter() {
        if (!isMac) return
        activateApp("com.apple.controlcenter", 0)
    }

    function buildMacItem(raw) {
        const isPeek = raw.id === "com.apple.menubar.peek"
        const isCC = raw.id === "com.apple.controlcenter"
        return {
            id: raw.id,
            title: raw.title,
            icon: raw.icon,
            bundleId: raw.bundleId,
            path: raw.path,
            pid: raw.pid,
            policy: raw.policy,
            status: raw.status || 1,
            category: 1,
            hasMenu: true,
            onlyMenu: false,
            menu: null,
            entries: isPeek ? [
                {
                    text: "Peek Menu Bar (6s)",
                    isSeparator: false,
                    enabled: true,
                    hasChildren: false,
                    triggered: function() { root.peekMenuBar() }
                },
                {
                    text: root.menuBarAutohide ? "Disable Auto-Hide" : "Enable Auto-Hide",
                    isSeparator: false,
                    enabled: true,
                    hasChildren: false,
                    triggered: function() { root.toggleAutohide() }
                },
                {
                    text: "Menu Bar Settings…",
                    isSeparator: false,
                    enabled: true,
                    hasChildren: false,
                    triggered: function() { root.openSettings() }
                }
            ] : (isCC ? [
                {
                    text: "Control Center Settings…",
                    isSeparator: false,
                    enabled: true,
                    hasChildren: false,
                    triggered: function() { root.openControlCenter() }
                }
            ] : [
                {
                    text: "Open " + raw.title,
                    isSeparator: false,
                    enabled: true,
                    hasChildren: false,
                    triggered: function() { root.activateApp(raw.id, raw.pid) }
                },
                {
                    text: "Quit " + raw.title,
                    isSeparator: false,
                    enabled: raw.policy !== "system",
                    hasChildren: false,
                    triggered: function() { root.quitApp(raw.id, raw.pid) }
                }
            ]),
            activate: function() {
                if (isPeek) root.peekMenuBar()
                else if (isCC) root.openControlCenter()
                else root.activateApp(raw.id, raw.pid)
            },
            secondaryActivate: function() {
                if (isPeek) root.toggleAutohide()
                else root.activateApp(raw.id, raw.pid)
            },
            scroll: function(delta, horizontal) {}
        }
    }

    function syncMacItemsNative() {
        if (!root.macStatus)
            return
        const rawList = root.macStatus.listTrayApps(root.pinnedIds)
        const result = []
        for (let i = 0; i < rawList.length; i++)
            result.push(root.buildMacItem(rawList[i]))
        if (!itemsEqual(root.macItems, result))
            root.macItems = result
    }

    function parseMacItems(jsonText) {
        try {
            const rawList = JSON.parse(jsonText.trim())
            if (!Array.isArray(rawList))
                return
            const result = []
            for (let i = 0; i < rawList.length; i++)
                result.push(root.buildMacItem(rawList[i]))
            if (!itemsEqual(root.macItems, result))
                root.macItems = result
        } catch (e) {
            console.warn("TraySource: error parsing macOS items: " + e)
        }
    }

    function itemsEqual(a, b) {
        if (!a || !b || a.length !== b.length)
            return false
        for (let i = 0; i < a.length; i++) {
            if (a[i].id !== b[i].id || a[i].pid !== b[i].pid || a[i].status !== b[i].status)
                return false
        }
        return true
    }

    Process {
        id: macScanner
        running: false
        command: ["sh", root.swiftRunner, root.menubarScript, "list", root.pinnedIds.join(",")]
        stdout: StdioCollector {
            onStreamFinished: root.parseMacItems(text)
        }
    }

    Process {
        id: autohideCheck
        running: false
        command: ["sh", root.swiftRunner, root.menubarScript, "autohide", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.menuBarAutohide = text.indexOf("autohide=true") !== -1
            }
        }
    }

    Timer {
        id: macPoll
        interval: 3500
        repeat: true
        running: root.isMac && root.macStatus === null
        onTriggered: {
            if (!macScanner.running)
                macScanner.running = true
        }
    }

    Connections {
        target: root.isMac ? root.macStatus : null
        function onTrayAppsChanged() {
            root.syncMacItemsNative()
        }
    }

    Component.onCompleted: {
        Quickshell.execDetached(["mkdir", "-p", stateDir])
        if (root.isMac) {
            try {
                const box = Qt.createQmlObject('import QtQuick; import Quickshell.Cocoa as Cocoa; QtObject { readonly property var status: Cocoa.SystemStatus }', root, "TrayMacStatus")
                if (box && box.status)
                    root.macStatus = box.status
            } catch (e) {
            }
            if (root.macStatus)
                root.syncMacItemsNative()
            else
                macScanner.running = true
            autohideCheck.running = true
        }
    }

    FileView {
        id: store
        path: root.stateDir + "/tray.json"
        printErrors: false // no file yet on first run is normal

        onLoaded: {
            try {
                const saved = JSON.parse(text())
                if (Array.isArray(saved)) {
                    root.pinnedIds = saved
                    if (root.isMac) {
                        if (root.macStatus)
                            root.syncMacItemsNative()
                        else if (!macScanner.running)
                            macScanner.running = true
                    }
                }
            } catch (e) {
                console.warn("TraySource: couldn't read " + path + ": " + e)
            }
        }
    }
}
