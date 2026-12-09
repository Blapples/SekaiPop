import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// One of your named custom palettes (issue #164; docs/CUSTOM-PALETTES.md), in the Palette
// tool's YOUR PALETTES row: its five colours and its name.
//
//   click            puts its colours on the big strip (nothing about the theme changes;
//                    wear it from a theme picker, or press Apply)
//   pencil (hover)   the name becomes a field: Enter keeps it, Esc leaves it. A name
//                    another palette has, or an empty one, turns red and is not kept
//   bin (hover)      asks first: the chip turns red and says DELETE?, and only a second
//                    press on it deletes. It lapses by itself, or when the mouse leaves
//
// A tick marks the one the shell wears. Like the rest of the tool, this file never names
// ThemeService: renaming and deleting go through PaletteService.
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property string paletteId: ""
    property string name: ""
    property var colors: []
    // its colours are on the big strip
    property bool current: false
    // the shell wears it
    property bool worn: false

    signal picked()
    // the name field gave the keyboard back
    signal finished()

    property bool armed: false
    property bool renaming: false
    property bool nameBad: false

    implicitWidth: 132
    implicitHeight: 56

    function arm() {
        root.armed = true
        armTimer.restart()
    }

    function disarm() {
        root.armed = false
        armTimer.stop()
    }

    function beginRename() {
        root.disarm()
        root.nameBad = false
        root.renaming = true
        nameInput.text = root.name
        Qt.callLater(() => {
            nameInput.forceActiveFocus()
            nameInput.selectAll()
        })
    }

    function endRename() {
        root.renaming = false
        root.nameBad = false
        nameInput.focus = false
        root.finished()
    }

    function commitRename() {
        if (nameInput.text.trim() === root.name) {
            root.endRename()
            return
        }
        if (!PaletteService.renameSaved(root.paletteId, nameInput.text)) {
            root.nameBad = true
            return
        }
        root.endRename()
    }

    Timer {
        id: armTimer
        interval: 2800
        onTriggered: root.armed = false
    }

    // A fixed area (not the strip, which moves up on hover). Declared first, so the
    // pencil and the bin above it win their own clicks.
    MouseArea {
        id: mouse
        width: root.width
        height: 34
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onExited: {
            if (!binMouse.containsMouse && !penMouse.containsMouse)
                root.disarm()
        }
        onClicked: {
            if (root.renaming)
                return
            if (root.armed) {
                root.disarm()
                PaletteService.deleteSaved(root.paletteId)
                return
            }
            root.picked()
        }
    }

    readonly property bool hovered: mouse.containsMouse || binMouse.containsMouse || penMouse.containsMouse

    Rectangle {
        y: 3
        width: root.width
        height: 32
        radius: 11
        color: mt.lineShadow
        antialiasing: true
    }

    Item {
        id: strip
        y: root.hovered ? -1 : 0
        width: root.width
        height: 32

        Behavior on y { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

        // the colours, shaped to the rounded outline (same trick as PaletteFavorite.qml)
        Item {
            id: clipBox
            anchors.fill: parent

            readonly property real cell: clipBox.width / 5
            readonly property real r: 11

            Repeater {
                model: 5
                delegate: Rectangle {
                    required property int index

                    readonly property bool isEnd: index === 0 || index === 4

                    x: index === 4 ? clipBox.cell * 4 - clipBox.r : clipBox.cell * index
                    width: isEnd ? clipBox.cell + clipBox.r : clipBox.cell + 0.5
                    height: clipBox.height
                    radius: isEnd ? clipBox.r : 0
                    z: isEnd ? 0 : 1
                    color: root.colors[index] ?? "#000000"
                    antialiasing: true
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: 11
            color: "transparent"
            border.width: root.current ? 3 : 2
            border.color: root.current ? mt.accentCyan : mt.line
            antialiasing: true
            Behavior on border.color { ColorAnimation { duration: 140 } }
        }

        // Asking: the second press deletes.
        Rectangle {
            anchors.fill: parent
            visible: root.armed
            radius: 11
            color: "#d83a5c"
            opacity: 0.94
            antialiasing: true

            Row {
                anchors.centerIn: parent
                spacing: 4

                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "delete"
                    size: 16
                    weight: 700
                    color: "#ffffff"
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "DELETE?"
                    color: "#ffffff"
                    font.family: mt.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.ExtraBold
                    font.styleName: mt.fontStyleBold
                    font.letterSpacing: 0.6
                }
            }
        }

        // the one the shell wears
        Rectangle {
            visible: root.worn && !root.armed
            x: 4
            y: 4
            width: 18
            height: 18
            radius: 9
            color: mt.accentMint
            border.width: 2
            border.color: mt.line
            antialiasing: true

            MaterialIcon { anchors.centerIn: parent; name: "check"; size: 12; weight: 700; color: mt.colBorder }
        }

        // rename
        Rectangle {
            x: parent.width - 2 * 21 - 3
            y: 3
            width: 18
            height: 18
            radius: 9
            color: penMouse.containsMouse ? mt.accentMint : mt.surface
            border.width: 2
            border.color: mt.line
            opacity: root.hovered && !root.armed && !root.renaming ? 1 : 0
            visible: opacity > 0
            antialiasing: true
            Behavior on opacity { NumberAnimation { duration: 120 } }

            MaterialIcon { anchors.centerIn: parent; name: "edit"; size: 11; color: mt.ink }

            MouseArea {
                id: penMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.beginRename()
            }
        }

        // delete (asks first)
        Rectangle {
            x: parent.width - 21
            y: 3
            width: 18
            height: 18
            radius: 9
            color: binMouse.containsMouse ? "#ffd6df" : mt.surface
            border.width: 2
            border.color: mt.line
            opacity: root.hovered && !root.armed && !root.renaming ? 1 : 0
            visible: opacity > 0
            antialiasing: true
            Behavior on opacity { NumberAnimation { duration: 120 } }

            MaterialIcon { anchors.centerIn: parent; name: "delete"; size: 11; color: mt.ink }

            MouseArea {
                id: binMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.arm()
            }
        }
    }

    // the name, or the field it turns into
    Text {
        visible: !root.renaming
        y: 38
        width: root.width
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: root.name
        color: root.worn ? mt.ink : mt.inkSub
        font.family: mt.fontFamily
        font.pixelSize: 11
        font.weight: Font.ExtraBold
        font.styleName: mt.fontStyleBold
    }

    Rectangle {
        visible: root.renaming
        y: 36
        width: root.width
        height: 20
        radius: 7
        color: mt.chipFill
        border.width: 2
        border.color: root.nameBad ? "#d83a5c" : mt.line
        antialiasing: true

        MouseArea {
            anchors.fill: parent
            onPressed: nameInput.forceActiveFocus()
        }

        TextInput {
            id: nameInput
            anchors.left: parent.left
            anchors.leftMargin: 6
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            clip: true
            maximumLength: 40
            selectByMouse: true
            color: root.nameBad ? "#d83a5c" : mt.chipInk
            selectionColor: mt.accentCyan
            selectedTextColor: mt.colBorder
            font.family: mt.fontFamily
            font.pixelSize: 11
            font.weight: Font.ExtraBold
            font.styleName: mt.fontStyleBold

            onTextChanged: root.nameBad = false

            Keys.onReturnPressed: root.commitRename()
            Keys.onEnterPressed: root.commitRename()
            Keys.onEscapePressed: event => {
                event.accepted = true
                root.endRename()
            }
        }
    }
}
