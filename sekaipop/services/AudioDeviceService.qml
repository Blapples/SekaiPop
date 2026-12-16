import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import QtQuick
import qs.services

// Announces changes to the default audio output (e.g. connecting a Bluetooth
// headset/speaker, plugging in headphones, or switching back to built-in speakers).
//
// Matches BatteryAlertService.qml:
//   - Warmup timer ignores the initial state at shell start so restarting the shell
//     never spams an announcement.
//   - Debounced so Bluetooth connection handshakes don't produce duplicate alerts.
//   - Respects "audio.outputNotify" in settings.json.
//   - ipc call audiodevice current | notify <name> <bus> for testing.
Scope {
    id: root

    readonly property bool enabled: SettingsService.flag("audio.outputNotify")

    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink].filter(n => n)
    }

    readonly property var currentSink: Pipewire.defaultAudioSink
    readonly property string currentName: currentSink?.description ?? currentSink?.nickname ?? currentSink?.name ?? ""
    readonly property string currentBus: currentSink?.properties ? (currentSink.properties["device.bus"] ?? "") : ""
    readonly property string currentId: currentSink ? (currentSink.name || currentName) : ""

    property bool warm: false
    property string lastSinkId: ""
    property string lastSinkName: ""

    Timer {
        interval: 3000
        running: true
        onTriggered: {
            root.warm = true
            root.lastSinkId = root.currentId
            root.lastSinkName = root.currentName
        }
    }

    onCurrentIdChanged: {
        if (!root.warm || !root.enabled) {
            root.lastSinkId = root.currentId
            root.lastSinkName = root.currentName
            return
        }
        debounceTimer.restart()
    }

    Timer {
        id: debounceTimer
        interval: 250
        onTriggered: root.checkAndNotify()
    }

    function checkAndNotify() {
        if (!root.currentSink || !root.currentId || root.currentId === root.lastSinkId)
            return

        const name = root.currentName
        const bus = root.currentBus
        root.lastSinkId = root.currentId
        root.lastSinkName = name

        root.sendNotification(name, bus)
    }

    function sendNotification(name, bus) {
        if (!name) return
        const isBt = (bus || "").toLowerCase() === "bluetooth" || /bluetooth|airpod|wh-|wf-|buds|headphone|headset/i.test(name)
        const body = isBt ? (name + " (Bluetooth)") : name

        Quickshell.execDetached(["notify-send", "-a", "Audio", "-u", "low", "-i", isBt ? "material:headset" : "material:speaker", "Audio Output", body])

        // Briefly show OSD so user sees current volume on the new device
        OSDSource.show("volume")
    }

    IpcHandler {
        target: "audiodevice"

        function current(): string {
            return root.currentName + (root.currentBus ? " [" + root.currentBus + "]" : "")
        }

        function notify(name: string, bus: string): string {
            root.sendNotification(name, bus)
            return "ok"
        }
    }
}
