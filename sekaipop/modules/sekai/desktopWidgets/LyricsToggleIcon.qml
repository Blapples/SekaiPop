import QtQuick
import Qt5Compat.GraphicalEffects
import qs.modules.common

// A small on/off key beside the track title under the lyrics (pin = always on top,
// earth = translation). The state is told by the SHAPE, not only by how faint it is:
// off is the outline icon in the ink colour, on is the solid icon in the accent. Switching
// presses the icon in - a short squash toward its foot and back, the same landing the
// diamond makes - and switching off pulls it out (a stretch). With `tilt` (the pin) the
// icon leans while out and stands straight up as it is pushed in, and a small contact
// shadow appears at its tip while it is in.
Item {
    id: key
    width: 22
    height: 22

    property var theme
    property string icon: ""            // file name under icons/outline and icons/bold
    property bool on: false
    property bool usable: true
    property bool tilt: false
    property color onColor: theme ? theme.accentCyan : "cyan"
    property color hoverColor: theme ? theme.accentMint : "white"
    property color offColor: theme ? theme.ink : "white"
    signal clicked

    readonly property bool hot: mouse.containsMouse && key.usable

    // 0 = out, 1 = in; drives the cross-fade, the tilt and the shadow.
    property real inK: key.on ? 1 : 0
    Behavior on inK { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

    // + squashes toward the foot (pressed in), - stretches (pulled out).
    property real squash: 0
    onOnChanged: key.on ? pressIn.restart() : pullOut.restart()
    SequentialAnimation {
        id: pressIn
        NumberAnimation { target: key; property: "squash"; to: 1; duration: 70; easing.type: Easing.OutQuad }
        NumberAnimation { target: key; property: "squash"; to: -0.22; duration: 130; easing.type: Easing.InOutSine }
        NumberAnimation { target: key; property: "squash"; to: 0; duration: 170; easing.type: Easing.OutSine }
    }
    SequentialAnimation {
        id: pullOut
        NumberAnimation { target: key; property: "squash"; to: -0.6; duration: 90; easing.type: Easing.OutQuad }
        NumberAnimation { target: key; property: "squash"; to: 0.12; duration: 140; easing.type: Easing.InOutSine }
        NumberAnimation { target: key; property: "squash"; to: 0; duration: 150; easing.type: Easing.OutSine }
    }

    property real lift: (mouse.pressed && key.usable) ? 0.8 : (key.hot ? -1.5 : 0)
    Behavior on lift { NumberAnimation { duration: mouse.pressed ? 80 : 180; easing.type: Easing.OutCubic } }
    property real hoverScale: (mouse.pressed && key.usable) ? 0.88 : (key.hot ? 1.12 : 1.0)
    Behavior on hoverScale { NumberAnimation { duration: mouse.pressed ? 90 : 200; easing.type: Easing.OutCubic } }

    opacity: !key.usable ? 0.22 : (key.on ? 1.0 : (key.hot ? 0.95 : 0.5))
    Behavior on opacity { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

    // contact shadow at the pin's foot, only while it is in
    Rectangle {
        visible: key.tilt
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - 3
        width: 9 * (1 + 0.25 * Math.max(0, key.squash))
        height: 3
        radius: 1.5
        color: "black"
        opacity: 0.35 * key.inK
    }

    Item {
        id: glyph
        anchors.fill: parent
        transform: [
            Scale {
                origin.x: glyph.width / 2
                origin.y: glyph.height - 3
                xScale: key.hoverScale * (1 + 0.16 * key.squash)
                yScale: key.hoverScale * (1 - 0.26 * key.squash)
            },
            // The pin icon is drawn leaning (tip at the lower left). Out, it rests that way;
            // pushed in it stands straight up, tip down into the screen.
            Rotation {
                origin.x: glyph.width / 2
                origin.y: glyph.height / 2
                angle: key.tilt ? -45 * key.inK : 0
            },
            Translate { y: key.lift }
        ]

        Image {
            id: outlineSvg
            anchors.centerIn: parent
            width: 16; height: 16
            source: key.icon !== "" ? "file://" + Directories.asset("icons/outline/" + key.icon) : ""
            sourceSize: Qt.size(48, 48)
            visible: false
            smooth: true
        }
        Image {
            id: boldSvg
            anchors.centerIn: parent
            width: 16; height: 16
            source: key.icon !== "" ? "file://" + Directories.asset("icons/bold/" + key.icon) : ""
            sourceSize: Qt.size(48, 48)
            visible: false
            smooth: true
        }
        ColorOverlay {
            anchors.fill: outlineSvg
            source: outlineSvg
            opacity: 1 - key.inK
            color: key.hot ? key.hoverColor : key.offColor
            antialiasing: true
            Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
        }
        ColorOverlay {
            anchors.fill: boldSvg
            source: boldSvg
            opacity: key.inK
            color: key.onColor
            antialiasing: true
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        anchors.margins: -4
        enabled: key.usable
        hoverEnabled: true
        cursorShape: key.usable ? Qt.PointingHandCursor : Qt.ArrowCursor
        acceptedButtons: Qt.LeftButton
        onClicked: key.clicked()
    }
}
