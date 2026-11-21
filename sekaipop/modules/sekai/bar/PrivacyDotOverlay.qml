import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Floating privacy dots overlay on top of the screen (notch / top center).
// Renders our glowing privacy indicators:
//   - Green dot for Camera
//   - Orange dot for Microphone
//   - Purple dot for Screen Sharing
//   - Pink dot for Desktop Audio Capture
// Hovering expands into a capsule displaying active applications.
PanelWindow {
    id: win

    required property var modelData
    screen: modelData

    readonly property var mt: Theme.of(screen)
    readonly property bool active: PrivacyService.active && (SettingsService.flag("privacy.dotsOverlay") ?? true) && (SettingsService.get("privacy.provider") !== "macos")

    anchors {
        top: true
    }

    implicitWidth: Math.max(48, bg.width + 16)
    implicitHeight: 28

    property real revealed: active ? 1 : 0
    Behavior on revealed {
        NumberAnimation { duration: 250; easing.type: Easing.OutCubic }
    }

    visible: revealed > 0.001
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "sekaipop-privacy-dots"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    Item {
        id: container
        anchors.fill: parent
        opacity: win.revealed

        Rectangle {
            id: bg
            anchors.centerIn: parent
            width: row.implicitWidth + (hoverArea.containsMouse ? 24 : 14)
            height: hoverArea.containsMouse ? 22 : 14
            radius: height / 2
            color: hoverArea.containsMouse ? (mt.colCard ?? "#1e1e2e") : (mt.isDark ? "#33000000" : "#33ffffff")
            border.width: hoverArea.containsMouse ? 1 : 0
            border.color: mt.colBorder ?? "#45475a"

            Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

            Row {
                id: row
                anchors.centerIn: parent
                spacing: 6

                // Camera Dot (Green)
                Rectangle {
                    visible: PrivacyService.cameraLive
                    width: 7
                    height: 7
                    radius: 3.5
                    color: "#30d158"
                    anchors.verticalCenter: parent.verticalCenter

                    SequentialAnimation on opacity {
                        running: PrivacyService.cameraLive
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.6; duration: 800; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 1.0; duration: 800; easing.type: Easing.InOutSine }
                    }
                }

                // Microphone Dot (Orange)
                Rectangle {
                    visible: PrivacyService.micLive
                    width: 7
                    height: 7
                    radius: 3.5
                    color: "#ff9f0a"
                    anchors.verticalCenter: parent.verticalCenter

                    SequentialAnimation on opacity {
                        running: PrivacyService.micLive
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.6; duration: 800; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 1.0; duration: 800; easing.type: Easing.InOutSine }
                    }
                }

                // Screen Share Dot (Purple)
                Rectangle {
                    visible: PrivacyService.screenLive
                    width: 7
                    height: 7
                    radius: 3.5
                    color: "#af52de"
                    anchors.verticalCenter: parent.verticalCenter

                    SequentialAnimation on opacity {
                        running: PrivacyService.screenLive
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.6; duration: 800; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 1.0; duration: 800; easing.type: Easing.InOutSine }
                    }
                }

                // Desktop Audio Dot (Pink)
                Rectangle {
                    visible: PrivacyService.audioLive
                    width: 7
                    height: 7
                    radius: 3.5
                    color: "#ff6f91"
                    anchors.verticalCenter: parent.verticalCenter

                    SequentialAnimation on opacity {
                        running: PrivacyService.audioLive
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.6; duration: 800; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 1.0; duration: 800; easing.type: Easing.InOutSine }
                    }
                }

                Text {
                    visible: hoverArea.containsMouse && text.length > 0
                    text: PrivacyService.summary
                    font.pixelSize: 11
                    font.family: mt.fontFamily ?? "sans-serif"
                    color: mt.colText ?? "#cdd6f4"
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }

        MouseArea {
            id: hoverArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
        }
    }
}
