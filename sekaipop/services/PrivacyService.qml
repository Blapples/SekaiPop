pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// Who is listening to the microphone and who is looking at the screen.
// Read straight from PipeWire (no polling, no subprocess): every node that is
// an application's *stream* is looked at, and
//
//   mic      a stream whose media.class is Stream/Input/Audio, i.e. an app
//            that records. It only counts while the default microphone is not
//            muted (a muted mic can't hear anyone), and level meters such as
//            pavucontrol's (stream.monitor / node.passive) are left out.
//   audio    the same kind of stream recording what is PLAYING (an output's
//            monitor) instead of a microphone: screen recorders with sound, a
//            VNC / streaming audio feed... PipeWire marks them
//            stream.capture.sink, and their target is an Audio/Sink. They are
//            not "the microphone in use", so they are told apart, and a muted
//            mic doesn't hide them (muting it doesn't stop them).
//   screen   screen sharing goes through the desktop portal: the portal
//            publishes a video source (its name has xdph / xdpw / portal /
//            screencast in it) and the app that watches it holds a
//            Stream/Input/Video. The app's name is read from that stream.
//
// What it exposes:
//   micApps / audioApps / screenApps    ["Firefox", "OBS Studio"] (names, no repeats)
//   micLive / audioLive / screenLive    booleans
//   active                  any of them
//   summary                 "Firefox", "Firefox +1", "" ...
//
// This reads PipeWire's property names, which differ a little between apps and
// portals, so if an indicator never lights (or lights for the wrong thing) run
//     qs -c sekaipop ipc call privacy dump
// and look at the lines it prints in the shell's log: media.class, node.name,
// media.name and the application name of every stream. The matching is in
// `isScreenProducer` / `isMicStream` below.
Singleton {
    id: root

    // Every node, bound so that its properties can be read.
    PwObjectTracker {
        objects: Pipewire.nodes.values
    }
    PwObjectTracker {
        objects: [Pipewire.defaultAudioSource].filter(n => n)
    }

    // Bumped whenever PipeWire adds or removes a node, so the bindings below
    // look again (the node list itself is the dependency, this is for safety
    // with properties that arrive a moment after the node).
    readonly property var nodes: Pipewire.nodes.values

    function prop(node, key) {
        try {
            const p = node.properties
            if (p && p[key] !== undefined && p[key] !== null)
                return String(p[key])
        } catch (e) {}
        return ""
    }

    function mediaClass(node) {
        return root.prop(node, "media.class")
    }

    function appName(node) {
        const n = root.prop(node, "application.name")
            || root.prop(node, "application.process.binary")
            || root.prop(node, "node.description")
            || root.prop(node, "node.nick")
            || ""
        // "chromium" -> "Chromium"; keep names that already have capitals.
        return n.length > 0 && n === n.toLowerCase() ? n.charAt(0).toUpperCase() + n.slice(1) : n
    }

    // Level meters and the like (pavucontrol, helvum...) listen to the mic
    // without being "an app using the microphone".
    function isMeter(node) {
        return root.prop(node, "stream.monitor") === "true"
            || root.prop(node, "node.passive") === "true"
            || /pavucontrol|peak detect|level|volume control|wireplumber|plasma-pa/i.test(
                root.appName(node) + " " + root.prop(node, "media.name"))
    }

    // Recording what is playing (an output's monitor), not a microphone: PipeWire's own
    // mark, or a target that is an output.
    function isDesktopCapture(node) {
        if (root.prop(node, "stream.capture.sink").toLowerCase() === "true")
            return true
        const target = root.prop(node, "target.object") || root.prop(node, "node.target")
        if (target === "")
            return false
        for (const n of root.nodes) {
            if (root.prop(n, "node.name") === target || String(n.id) === target)
                return root.mediaClass(n) === "Audio/Sink"
        }
        return false
    }

    function isMicStream(node) {
        return root.mediaClass(node) === "Stream/Input/Audio" && !root.isMeter(node) && !root.isDesktopCapture(node)
    }

    function isAudioCapture(node) {
        return root.mediaClass(node) === "Stream/Input/Audio" && !root.isMeter(node) && root.isDesktopCapture(node)
    }

    function isScreenProducer(node) {
        const mc = root.mediaClass(node)
        if (mc.indexOf("Video") < 0)
            return false
        const text = root.prop(node, "node.name") + " " + root.prop(node, "media.name") + " "
            + root.appName(node)
        return /xdph|xdpw|xdg-desktop-portal|screencast|screen-cast|screen cast|wlroots|monitor/i.test(text)
    }

    function isVideoConsumer(node) {
        return root.mediaClass(node) === "Stream/Input/Video"
    }

    function unique(list) {
        const out = []
        for (const x of list)
            if (x && out.indexOf(x) < 0)
                out.push(x)
        return out
    }

    readonly property bool micMuted: Pipewire.defaultAudioSource?.audio?.muted ?? false

    readonly property var micApps: {
        if (Pipewire.micApps !== undefined && Pipewire.micApps !== null && Pipewire.micApps.length > 0)
            return root.micMuted ? [] : Pipewire.micApps
        void root.nodes
        const names = []
        for (const n of root.nodes)
            if (root.isMicStream(n))
                names.push(root.appName(n) || "An app")
        return root.micMuted ? [] : root.unique(names)
    }

    // Recording what is playing (not affected by the mic's mute).
    readonly property var audioApps: {
        if (Pipewire.audioApps !== undefined && Pipewire.audioApps !== null && Pipewire.audioApps.length > 0)
            return Pipewire.audioApps
        void root.nodes
        const names = []
        for (const n of root.nodes)
            if (root.isAudioCapture(n))
                names.push(root.appName(n) || "An app")
        return root.unique(names)
    }

    // Screen sharing is "on" while the portal's source exists and something
    // watches a video stream. The watcher is the one named; with no readable
    // name it is just "An app".
    readonly property var screenApps: {
        if (Pipewire.screenApps !== undefined && Pipewire.screenApps !== null && Pipewire.screenApps.length > 0)
            return Pipewire.screenApps
        void root.nodes
        let portal = false
        const names = []
        for (const n of root.nodes) {
            if (root.isScreenProducer(n))
                portal = true
            else if (root.isVideoConsumer(n))
                names.push(root.appName(n) || "An app")
        }
        return portal ? (names.length > 0 ? root.unique(names) : [ "An app" ]) : []
    }

    readonly property var cameraApps: (Pipewire.cameraApps !== undefined && Pipewire.cameraApps !== null) ? Pipewire.cameraApps : []
    readonly property bool cameraLive: (cameraApps.length > 0) || (Pipewire.cameraLive ?? false)

    readonly property bool micLive: (Pipewire.micLive ?? false) || (micApps.length > 0)
    readonly property bool audioLive: (Pipewire.audioLive ?? false) || (audioApps.length > 0)
    readonly property bool screenLive: (Pipewire.screenLive ?? false) || (screenApps.length > 0)

    readonly property string provider: {
        void SettingsService.values
        return SettingsService.get("privacy.provider") ?? "sekaipop"
    }
    readonly property bool isSekaiPop: provider !== "macos"

    function syncNativeSuppression() {
        const sekai = root.provider !== "macos"
        if (typeof Pipewire.setNativeSuppressed === "function") {
            Pipewire.setNativeSuppressed(sekai)
        }
    }

    onProviderChanged: syncNativeSuppression()
    Component.onCompleted: syncNativeSuppression()

    readonly property bool active: micLive || audioLive || screenLive || cameraLive

    function nameOf(list) {
        if (list.length === 0)
            return ""
        return list.length === 1 ? list[0] : list[0] + " +" + (list.length - 1)
    }

    readonly property string screenName: root.nameOf(screenApps)
    // One line for the pill: the screen first (it is the rarer one).
    readonly property string summary: {
        const all = root.unique(screenApps.concat(micApps).concat(audioApps).concat(cameraApps))
        return root.nameOf(all)
    }

    IpcHandler {
        target: "privacy"

        function dump(): string {
            const lines = []
            for (const n of Pipewire.nodes.values) {
                const mc = root.mediaClass(n)
                if (mc.indexOf("Stream/") !== 0 && mc.indexOf("Video") < 0)
                    continue
                const l = "[privacy] " + mc + " | node.name=" + root.prop(n, "node.name")
                    + " | media.name=" + root.prop(n, "media.name")
                    + " | app=" + root.appName(n)
                    + (root.isMicStream(n) ? " | MIC" : "")
                    + (root.isAudioCapture(n) ? " | DESKTOP-AUDIO" : "")
                    + (root.isScreenProducer(n) ? " | SCREEN-SOURCE" : "")
                    + (root.isVideoConsumer(n) ? " | VIDEO-CONSUMER" : "")
                lines.push(l)
                console.log(l)
            }
            lines.push("mic: " + JSON.stringify(root.micApps) + "  audio: " + JSON.stringify(root.audioApps)
                + "  screen: " + JSON.stringify(root.screenApps) + "  camera: " + JSON.stringify(root.cameraApps))
            return lines.join("\n")
        }

        function get(): string {
            return "mic=" + JSON.stringify(root.micApps) + " audio=" + JSON.stringify(root.audioApps)
                + " screen=" + JSON.stringify(root.screenApps) + " camera=" + JSON.stringify(root.cameraApps)
        }
    }
}
