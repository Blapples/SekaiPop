import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Cocoa as Cocoa
import qs.services

Item {
    id: root

    property var context: null

    Component.onCompleted: {
        console.log("MacLockController READY")
    }

    GlobalShortcut {
        appid: "quickshell"
        name: "lock"
        description: "Session: Lock"
        onPressed: LockState.lock()
    }

    Connections {
        target: Cocoa.SessionLock

        function onScreenLocked() {
            LockState.onMacScreenLocked()
        }

        function onScreenUnlocked() {
            LockState.onMacScreenUnlocked()
        }

        function onDisplayWoke() {
            if (root.context)
                root.context.resumeFromSleep()
        }
    }

    Connections {
        target: LockState

        function onRequestNativeLock() {
            Cocoa.SessionLock.lock()
        }
    }
}
