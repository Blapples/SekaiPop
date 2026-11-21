import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// The popup that drops down from PrivacyIndicator.qml on click.
// Lists every active sensor and the exact applications using them:
//   - Microphone
//   - Camera
//   - Screen Recording / Sharing
//   - Desktop Audio Capture
SekaiPopup {
    id: root

    readonly property int pad: 16
    readonly property int innerW: 300

    readonly property color warn: "#ff6f91"
    readonly property color camColor: "#30d158"
    readonly property color screenColor: "#af52de"

    contentWidth: root.innerW + 2 * root.pad
    contentHeight: stack.implicitHeight + 2 * root.pad - 2

    Column {
        id: stack
        x: root.pad
        y: root.pad - 2
        width: root.innerW
        spacing: 12

        // Header Tab
        Row {
            spacing: 8
            width: parent.width

            SectionTab {
                id: tab
                text: "privacy & sensors"
                tabColor: PrivacyService.active ? root.warn : mt.chipFill
                inkColor: PrivacyService.active ? "#ffffff" : mt.chipInk
                gemColor: PrivacyService.cameraLive ? root.camColor : (PrivacyService.active ? "#ffffff" : mt.accentMint)
            }
        }

        // Idle state: no sensors in use
        Rectangle {
            visible: !PrivacyService.active
            width: parent.width
            height: 48
            radius: 10
            color: mt.chipFill
            border.width: 1
            border.color: mt.line

            Row {
                anchors.centerIn: parent
                spacing: 8

                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "shield"
                    size: 18
                    color: mt.accentMint
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "No sensors currently in use"
                    color: mt.ink
                    font.family: mt.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
            }
        }

        // Active Cameras Section
        Column {
            visible: PrivacyService.cameraLive
            width: parent.width
            spacing: 6

            Row {
                spacing: 6
                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "videocam"
                    size: 16
                    color: root.camColor
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "CAMERA"
                    color: root.camColor
                    font.family: mt.fontFamily
                    font.pixelSize: 10
                    font.weight: Font.ExtraBold
                    font.letterSpacing: 1.0
                }
            }

            Repeater {
                model: PrivacyService.cameraApps.length > 0 ? PrivacyService.cameraApps : ["Active camera"]
                Rectangle {
                    width: stack.width
                    height: 38
                    radius: 8
                    color: mt.chipFill
                    border.width: 1
                    border.color: mt.line

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        Rectangle {
                            width: 8
                            height: 8
                            radius: 4
                            color: root.camColor
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData
                            color: mt.ink
                            font.family: mt.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        // Active Microphones Section
        Column {
            visible: PrivacyService.micLive
            width: parent.width
            spacing: 6

            Row {
                spacing: 6
                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "mic"
                    size: 16
                    color: root.warn
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "MICROPHONE"
                    color: root.warn
                    font.family: mt.fontFamily
                    font.pixelSize: 10
                    font.weight: Font.ExtraBold
                    font.letterSpacing: 1.0
                }
            }

            Repeater {
                model: PrivacyService.micApps.length > 0 ? PrivacyService.micApps : ["Microphone in use"]
                Rectangle {
                    width: stack.width
                    height: 38
                    radius: 8
                    color: mt.chipFill
                    border.width: 1
                    border.color: mt.line

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        Rectangle {
                            width: 8
                            height: 8
                            radius: 4
                            color: root.warn
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData
                            color: mt.ink
                            font.family: mt.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        // Active Screen Share Section
        Column {
            visible: PrivacyService.screenLive
            width: parent.width
            spacing: 6

            Row {
                spacing: 6
                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "screen_record"
                    size: 16
                    color: root.screenColor
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "SCREEN SHARING"
                    color: root.screenColor
                    font.family: mt.fontFamily
                    font.pixelSize: 10
                    font.weight: Font.ExtraBold
                    font.letterSpacing: 1.0
                }
            }

            Repeater {
                model: PrivacyService.screenApps.length > 0 ? PrivacyService.screenApps : ["Screen Recording"]
                Rectangle {
                    width: stack.width
                    height: 38
                    radius: 8
                    color: mt.chipFill
                    border.width: 1
                    border.color: mt.line

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        Rectangle {
                            width: 8
                            height: 8
                            radius: 4
                            color: root.screenColor
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData
                            color: mt.ink
                            font.family: mt.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        // Active Desktop Audio Section
        Column {
            visible: PrivacyService.audioLive
            width: parent.width
            spacing: 6

            Row {
                spacing: 6
                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "graphic_eq"
                    size: 16
                    color: root.warn
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "DESKTOP AUDIO CAPTURE"
                    color: root.warn
                    font.family: mt.fontFamily
                    font.pixelSize: 10
                    font.weight: Font.ExtraBold
                    font.letterSpacing: 1.0
                }
            }

            Repeater {
                model: PrivacyService.audioApps.length > 0 ? PrivacyService.audioApps : ["Desktop Audio"]
                Rectangle {
                    width: stack.width
                    height: 38
                    radius: 8
                    color: mt.chipFill
                    border.width: 1
                    border.color: mt.line

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        Rectangle {
                            width: 8
                            height: 8
                            radius: 4
                            color: root.warn
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData
                            color: mt.ink
                            font.family: mt.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}
