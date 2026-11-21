import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// The privacy pill: appears on the bar while the microphone is live, something
// records what is playing (desktop audio), or the screen is being shared. Pure
// UI: Bar.qml feeds it PrivacyService's state.
//
//   [ mic ] [ desktop audio ] [ screen ]
//
// Only the icons are on the bar, so nothing about what you are doing is
// readable at a glance by someone looking at your screen. The icons that apply
// light up in the warning pink; hover the pill to see the details (which app
// has the microphone, who is watching the screen) in a small tag.
// It grows in and shrinks away (`reveal`, 0 -> 1) rather than popping: the
// pill scales and fades while its slot in the bar opens or closes (Status_Bar
// reads `reveal` to do that), and the icons stay on it until it has gone.
// Nothing is drawn while nothing is in use: the module takes no room
// (`visible` is false once it has finished shrinking).
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property bool vertical: false
    // Which edge the bar is on, so the tag opens towards the screen.
    property string barPosition: "top"
    property bool micLive: false
    property bool cameraLive: false
    property bool audioLive: false
    property bool screenLive: false
    // What the hover tag says (one line per thing in use).
    property string detailText: ""

    readonly property bool live: micLive || audioLive || screenLive || cameraLive

    // 0 -> 1. Also what the bar's layout uses to open and close this module's
    // slot gradually (see Status_Bar.qml).
    property real reveal: live ? 1 : 0
    Behavior on reveal {
        NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
    }
    visible: reveal > 0.001
    opacity: Math.min(1, reveal * 1.5)
    scale: 0.55 + 0.45 * reveal

    property bool micShown: false
    property bool cameraShown: false
    property bool audioShown: false
    property bool screenShown: false
    function refreshShown() {
        if (micLive || audioLive || screenLive || cameraLive) {
            micShown = micLive
            cameraShown = cameraLive
            audioShown = audioLive
            screenShown = screenLive
        }
    }
    onMicLiveChanged: refreshShown()
    onCameraLiveChanged: refreshShown()
    onAudioLiveChanged: refreshShown()
    onScreenLiveChanged: refreshShown()
    Component.onCompleted: refreshShown()

    readonly property color warn: "#ff6f91"
    readonly property color camColor: "#30d158"

    implicitWidth: pill.implicitWidth
    implicitHeight: pill.implicitHeight
    width: implicitWidth
    height: implicitHeight

    Behavior on implicitWidth {
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
    }

    Pill {
        id: pill
        anchors.fill: parent
        cornerRadius: mt.radiusBadge
        ringWidth: vertical ? 6 : 8
        capKeepsFill: true   // Capsule bar: the warning colour is the point, keep it
        fillColor: (root.cameraShown && !root.micShown && !root.screenShown) ? root.camColor : root.warn
        pressed: area.pressed

        implicitWidth: root.vertical ? pill.barVWidth
                                     : row.implicitWidth + 2 * ringWidth + 14
        implicitHeight: root.vertical ? col.implicitHeight + (pill.capsule ? 4 : 2 * ringWidth) + 12 + mt.shadowOffset
                                      : mt.pillHeight + mt.shadowOffset

        // A slow pulse so it is hard to miss without being annoying.
        SequentialAnimation on opacity {
            running: root.live
            loops: Animation.Infinite
            NumberAnimation { to: 0.82; duration: 900; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1.0; duration: 900; easing.type: Easing.InOutSine }
        }

        Row {
            id: row
            visible: !root.vertical
            anchors.centerIn: parent
            spacing: 5

            MaterialIcon {
                visible: root.cameraShown
                anchors.verticalCenter: parent.verticalCenter
                name: "videocam"
                size: 16
                fill: 1
                color: mt.colBorder
            }
            MaterialIcon {
                visible: root.micShown
                anchors.verticalCenter: parent.verticalCenter
                name: "mic"
                size: 16
                fill: 1
                color: mt.colBorder
            }
            MaterialIcon {
                visible: root.audioShown
                anchors.verticalCenter: parent.verticalCenter
                name: "graphic_eq"
                size: 16
                fill: 1
                color: mt.colBorder
            }
            MaterialIcon {
                visible: root.screenShown
                anchors.verticalCenter: parent.verticalCenter
                name: "screen_record"
                size: 16
                fill: 1
                color: mt.colBorder
            }

            Text {
                id: appLabel
                visible: !root.vertical && area.containsMouse && text.length > 0
                text: root.appNameText
                color: mt.colBorder
                font.family: mt.fontFamily
                font.pixelSize: 11
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Column {
            id: col
            visible: root.vertical
            anchors.centerIn: parent
            spacing: 4

            MaterialIcon {
                visible: root.cameraShown
                anchors.horizontalCenter: parent.horizontalCenter
                name: "videocam"
                size: 16
                fill: 1
                color: mt.colBorder
            }
            MaterialIcon {
                visible: root.micShown
                anchors.horizontalCenter: parent.horizontalCenter
                name: "mic"
                size: 16
                fill: 1
                color: mt.colBorder
            }
            MaterialIcon {
                visible: root.audioShown
                anchors.horizontalCenter: parent.horizontalCenter
                name: "graphic_eq"
                size: 16
                fill: 1
                color: mt.colBorder
            }
            MaterialIcon {
                visible: root.screenShown
                anchors.horizontalCenter: parent.horizontalCenter
                name: "screen_record"
                size: 16
                fill: 1
                color: mt.colBorder
            }

            Text {
                visible: root.vertical && area.containsMouse && text.length > 0
                text: root.appNameText
                color: mt.colBorder
                font.family: mt.fontFamily
                font.pixelSize: 9
                font.weight: Font.DemiBold
                anchors.horizontalCenter: parent.horizontalCenter
                elide: Text.ElideRight
                width: pill.barVWidth - 8
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }

    readonly property string appNameText: {
        const apps = []
        if (cameraShown && PrivacyService.cameraApps && PrivacyService.cameraApps.length > 0)
            apps.push.apply(apps, PrivacyService.cameraApps)
        if (micShown && PrivacyService.micApps && PrivacyService.micApps.length > 0)
            apps.push.apply(apps, PrivacyService.micApps)
        if (screenShown && PrivacyService.screenApps && PrivacyService.screenApps.length > 0)
            apps.push.apply(apps, PrivacyService.screenApps)
        if (audioShown && PrivacyService.audioApps && PrivacyService.audioApps.length > 0)
            apps.push.apply(apps, PrivacyService.audioApps)
        const unique = []
        for (let i = 0; i < apps.length; i++) {
            if (apps[i] && unique.indexOf(apps[i]) < 0) unique.push(apps[i])
        }
        if (unique.length === 0) return ""
        return unique.length === 1 ? unique[0] : unique[0] + " +" + (unique.length - 1)
    }

    readonly property string summaryText: {
        const parts = []
        if (cameraLive) parts.push("Camera in use by: " + (cameraShown && PrivacyService.cameraApps.length > 0 ? PrivacyService.cameraApps.join(", ") : "an app"))
        if (micLive) parts.push("Microphone in use by: " + (micShown && PrivacyService.micApps.length > 0 ? PrivacyService.micApps.join(", ") : "an app"))
        if (screenLive) parts.push("Screen shared with: " + (screenShown && PrivacyService.screenApps.length > 0 ? PrivacyService.screenApps.join(", ") : "an app"))
        if (audioLive) parts.push("Desktop audio recorded by: " + (audioShown && PrivacyService.audioApps.length > 0 ? PrivacyService.audioApps.join(", ") : "an app"))
        return parts.join("\n")
    }

    // Hover: what is in use and by whom, as a small tag towards the inside of
    // the screen.
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: Qt.PointingHandCursor
    }
    BarTip {
        shown: area.containsMouse
        pressed: area.pressed
        text: root.detailText !== "" ? root.detailText : root.summaryText
        barPosition: root.barPosition
    }
}
