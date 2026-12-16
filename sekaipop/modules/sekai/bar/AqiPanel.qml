import QtQuick
import Quickshell
import "../../common/functions/WeatherMath.js" as WM
import qs.modules.common
import qs.modules.common.widgets

// The air-quality view inside WeatherPopup.qml (the "Air quality" tab). It is
// just the content: WeatherPopup supplies the frame, the focus grab and the
// pop-in, and tells this panel when it is on screen (`active`) and how far the
// card has opened (`reveal`).
//
//   The plate      the AQI as a sticker numeral, the status above it, a tilted
//                  disc tinted with the level's colour (poke it). The place
//                  hangs off the lower edge, the refresh key beside it.
//   The scale      six segments (Good .. Hazardous) with a marker at the value.
//   The advice     a status chip and what to do at this level.
//   The pollutant  the main pollutant and a severity tile of five diamonds.
//   The breakdown  one row per pollutant; point at one for the details.
Column {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    property var source: null          // WeatherSource.air (the air fetched with the weather)
    property string placeText: ""
    property bool active: true         // on screen: the card is open and this tab is picked
    property real reveal: 1            // the card's own open amount (0..1)

    readonly property int innerW: 304
    readonly property bool hasData: root.source !== null && root.source.ready
    readonly property color accent: root.hasData ? root.source.level.color : mt.accentMint
    readonly property color accentInk: mt.dark ? root.accent : Qt.darker(root.accent, 1.6)

    width: root.innerW
    spacing: 12

    onActiveChanged: {
        if (root.active) {
            root.hoverRow = -1
            waveAnim.restart()
        }
    }

    // ===== the pop-ins =====
    property real wave: 1
    readonly property real waveMs: 760
    NumberAnimation { id: waveAnim; target: root; property: "wave"; from: 0; to: 1; duration: root.waveMs }
    onHasDataChanged: waveAnim.restart()

    property int hoverRow: -1

    readonly property string statusText: root.hasData ? root.source.level.status
        : (root.source && root.source.loading ? "Loading…"
           : (root.source && root.source.failed ? root.source.problemText
              : (root.source && root.source.noPlace ? "Finding your place…" : "No air data")))

    readonly property bool showingError: root.source !== null && root.source.failed
    readonly property string readoutText: {
        if (!root.hasData)
            return ""
        if (root.hoverRow >= 0 && root.hoverRow < root.source.pollutants.length) {
            const p = root.source.pollutants[root.hoverRow]
            return p.name + "  ·  " + p.valueText + "  ·  AQI " + p.subText
        }
        if (root.showingError)
            return "Couldn't refresh  ·  " + root.source.updatedText
        return root.source.updatedText
    }

    // The small caps label every tile carries.
    component TileLabel: Text {
        // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
        readonly property var mt: Theme.of(QsWindow.window)
        color: Qt.rgba(mt.ink.r, mt.ink.g, mt.ink.b, 0.78)
        font.family: mt.fontFamily
        font.pixelSize: 9
        font.weight: Font.ExtraBold
        font.styleName: mt.fontStyleBold
        font.letterSpacing: 0.8
        elide: Text.ElideRight
    }

    // ===== the plate =====
    Item {
        id: head
        width: root.innerW
        height: 134

        SekaiPlate {
            id: plate
            width: head.width
            height: 118

            TileLabel {
                x: 16
                y: 11
                width: 170
                text: root.statusText.toUpperCase()
                color: Qt.rgba(mt.colBorder.r, mt.colBorder.g, mt.colBorder.b, 0.82)
                font.pixelSize: 11
                font.letterSpacing: 1.4
            }

            StickerText {
                id: aqiNum
                x: 6
                y: 24
                text: root.hasData ? root.source.aqiText : "--"
                pixelSize: 56
                fillColor: plate.numberFill
                ringColor: plate.numberRing
            }

            StickerText {
                x: aqiNum.x + aqiNum.width - 4
                y: 52
                text: "AQI"
                pixelSize: 20
                fillColor: plate.numberFill
                ringColor: plate.numberRing
            }

            // The air as a tilted disc, tinted with the level: poke it.
            Pill {
                id: disc
                x: plate.width - width - 14
                y: 14
                width: 82
                height: 84
                cornerRadius: 41
                ringWidth: 4
                shadowDy: 4
                rotation: 6
                transformOrigin: Item.Center
                pressed: discArea.pressed
                fillColor: mt.chipFill

                property real sx: 1
                property real sy: 1
                transform: Scale {
                    origin.x: disc.width / 2
                    origin.y: disc.height / 2
                    xScale: disc.sx
                    yScale: disc.sy
                }

                // "air" is not one of the outline glyphs, so WeatherGlyph hands it to the icon font.
                WeatherGlyph {
                    anchors.centerIn: parent
                    name: "air"
                    size: 46
                    color: root.accentInk
                    scale: 0.5 + 0.5 * Math.min(root.reveal, 1.15)
                }
            }

            SequentialAnimation {
                id: squish
                ParallelAnimation {
                    NumberAnimation { target: disc; property: "sx"; to: 1.18; duration: 80; easing.type: Easing.OutQuad }
                    NumberAnimation { target: disc; property: "sy"; to: 0.82; duration: 80; easing.type: Easing.OutQuad }
                }
                ParallelAnimation {
                    NumberAnimation { target: disc; property: "sx"; to: 1; duration: 420; easing.type: Easing.OutBack; easing.overshoot: 3 }
                    NumberAnimation { target: disc; property: "sy"; to: 1; duration: 420; easing.type: Easing.OutBack; easing.overshoot: 3 }
                }
            }

            MouseArea {
                id: discArea
                x: disc.x
                y: disc.y
                width: disc.width
                height: disc.height
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    squish.restart()
                    puff.fire()
                }
            }

            Burst {
                id: puff
                x: disc.x + disc.width / 2
                y: disc.y + disc.height / 2
                radius: 66
                count: 8
            }
        }

        // The place, hanging off the plate's lower edge.
        Text {
            id: placeProbe
            visible: false
            text: placeTab.label
            font.family: mt.fontFamily
            font.pixelSize: 12
            font.weight: Font.ExtraBold
            font.styleName: mt.fontStyleBold
        }

        Slant {
            id: placeTab
            readonly property string label: root.placeText !== "" ? root.placeText : "Air quality"
            x: 2
            y: 102
            width: Math.min(placeProbe.implicitWidth + 50 + height * skew, root.innerW - 52)
            height: 30
            skew: 0.2
            radius: 10
            color: mt.chipFill
            borderColor: mt.line
            borderWidth: 3
        }

        Row {
            x: placeTab.x + placeTab.lean / 2 + 12
            y: placeTab.y
            height: placeTab.height
            spacing: 4

            MaterialIcon {
                anchors.verticalCenter: parent.verticalCenter
                name: "location_on"
                fill: 0
                size: 16
                weight: 700
                color: mt.dark ? mt.accentMint : mt.colBorder
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, placeTab.width - placeTab.lean - 40)
                elide: Text.ElideRight
                text: placeTab.label
                color: mt.chipInk
                font.family: mt.fontFamily
                font.pixelSize: 12
                font.weight: Font.ExtraBold
                font.styleName: mt.fontStyleBold
            }
        }

        // The refresh key.
        Item {
            x: root.innerW - 38
            y: 102
            width: 38
            height: 32

            Pill {
                anchors.fill: parent
                shadowDy: 3
                cornerRadius: 12
                ringWidth: 4
                fillColor: mt.chipFill
                pressed: refreshArea.pressed

                MaterialIcon {
                    id: refreshIcon
                    anchors.centerIn: parent
                    name: "refresh"
                    fill: 0
                    size: 20
                    weight: 600
                    color: mt.chipInk

                    RotationAnimator on rotation {
                        from: 0
                        to: 360
                        duration: 900
                        loops: Animation.Infinite
                        running: root.active && root.source !== null && root.source.loading
                        onRunningChanged: {
                            if (!running)
                                refreshIcon.rotation = 0
                        }
                    }
                }
            }

            MouseArea {
                id: refreshArea
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (root.source)
                        root.source.refresh()
                }
            }
        }
    }

    // ===== the scale =====
    Rectangle {
        id: scaleCard
        visible: root.hasData
        width: root.innerW
        height: 54
        radius: 14
        color: mt.surfaceHover
        border.width: 2
        border.color: mt.line
        antialiasing: true
        opacity: Math.min(1, WM.clamp01((root.wave * root.waveMs - 0) / 250) * 2)

        TileLabel { x: 12; y: 9; width: parent.width - 24; text: "US AQI SCALE" }

        Item {
            id: bar
            x: 12
            y: 28
            width: scaleCard.width - 24
            height: 12

            // Segments sized by their share of 0..500; the current one is lit.
            Repeater {
                model: root.hasData ? root.source.levels : []
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    readonly property real from: index === 0 ? 0 : root.source.levels[index - 1].max
                    readonly property real to: Math.min(500, modelData.max)
                    x: from / 500 * bar.width + (index === 0 ? 0 : 1)
                    width: Math.max(0, (to - from) / 500 * bar.width - (index === 0 ? 1 : 2))
                    height: bar.height
                    radius: 4
                    color: modelData.color
                    opacity: index === root.source.levelIndex ? 1 : 0.35
                }
            }

            // The marker.
            Rectangle {
                width: 6
                height: 20
                y: -4
                radius: 3
                color: mt.ink
                border.width: 2
                border.color: mt.line
                antialiasing: true
                visible: root.hasData && root.source.aqi !== null   // no index: no place on the scale, not 0
                x: Math.min(1, root.source.aqi / 500 * WM.outBack(WM.clamp01(root.wave * root.waveMs / 500), 1.4))
                   * (bar.width - width)
            }
        }
    }

    // ===== the advice =====
    Rectangle {
        id: adviceCard
        visible: root.hasData
        width: root.innerW
        height: 44 + adviceText.height + 4
        radius: 14
        color: mt.surfaceHover
        border.width: 2
        border.color: mt.line
        antialiasing: true
        opacity: Math.min(1, WM.clamp01((root.wave * root.waveMs - 60) / 250) * 2)

        // Tint of the level, behind the text.
        Rectangle {
            x: 2
            y: 2
            width: parent.width - 4
            height: parent.height - 4
            radius: 12
            color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.12)
        }

        Text {
            id: chipProbe
            visible: false
            text: root.hasData ? root.source.level.status : ""
            font.family: mt.fontFamily
            font.pixelSize: 11
            font.weight: Font.ExtraBold
            font.styleName: mt.fontStyleBold
        }

        Slant {
            id: chip
            x: 8
            y: 9
            width: chipProbe.implicitWidth + 24 + height * skew
            height: 24
            skew: 0.2
            radius: 8
            color: root.accent
            borderColor: mt.line
            borderWidth: 2
        }
        // Text goes NEXT to the Slant (a child would lean with it).
        Text {
            x: chip.x + chip.lean / 2 + 12
            y: chip.y
            height: chip.height
            verticalAlignment: Text.AlignVCenter
            text: chipProbe.text
            color: mt.colBorder
            font: chipProbe.font
        }

        TileLabel {
            anchors.right: parent.right
            anchors.rightMargin: 14
            y: 15
            width: 90
            horizontalAlignment: Text.AlignRight
            text: "ADVICE"
        }

        Text {
            id: adviceText
            x: 14
            y: 40
            width: parent.width - 28
            wrapMode: Text.WordWrap
            text: root.hasData ? root.source.level.advice : ""
            color: mt.ink
            font.family: mt.fontFamily
            font.pixelSize: 12
            font.weight: Font.DemiBold
            lineHeight: 1.1
        }
    }

    // ===== the main pollutant =====
    Row {
        visible: root.hasData
        spacing: 8

        Item {
            id: mainTile
            width: 190
            height: 68
            readonly property real t: WM.clamp01((root.wave * root.waveMs - 110) / 300)

            Item {
                anchors.fill: parent
                scale: (0.55 + 0.45 * WM.outBack(mainTile.t, 2.2)) * (mainArea.containsMouse ? 1.04 : 1)
                opacity: Math.min(1, mainTile.t * 2.5)
                rotation: mainArea.containsMouse ? 0 : -1.2
                transformOrigin: Item.Center
                Behavior on rotation { NumberAnimation { duration: 200; easing.type: Easing.OutBack; easing.overshoot: 2 } }

                Pill {
                    anchors.fill: parent
                    shadowDy: 4
                    cornerRadius: 14
                    ringWidth: 3
                    fillColor: mt.surfaceHover
                    pressed: mainArea.pressed

                    TileLabel { x: 9; y: 10; width: parent.width - 16; text: "MAIN POLLUTANT" }
                    Row {
                        x: 9
                        y: 26
                        spacing: 6
                        Text {
                            id: mainBig
                            text: root.hasData && root.source.dominantInfo ? root.source.dominantInfo.label : ""
                            color: mt.ink
                            font.family: mt.fontFamily
                            font.pixelSize: 22
                            font.weight: Font.ExtraBold
                            font.styleName: mt.fontStyleBold
                        }
                        Text {
                            anchors.baseline: mainBig.baseline
                            text: root.hasData && root.source.dominantInfo
                                ? root.source.dominantInfo.valueText : ""
                            color: mt.inkSub
                            font.family: mt.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                        }
                    }
                }
            }
            MouseArea { id: mainArea; anchors.fill: parent; hoverEnabled: true }
        }

        Item {
            id: severityTile
            width: 106
            height: 68
            readonly property real t: WM.clamp01((root.wave * root.waveMs - 165) / 300)

            Item {
                anchors.fill: parent
                scale: (0.55 + 0.45 * WM.outBack(severityTile.t, 2.2)) * (sevArea.containsMouse ? 1.05 : 1)
                opacity: Math.min(1, severityTile.t * 2.5)
                rotation: sevArea.containsMouse ? 0 : 1.2
                transformOrigin: Item.Center
                Behavior on rotation { NumberAnimation { duration: 200; easing.type: Easing.OutBack; easing.overshoot: 2 } }

                Pill {
                    anchors.fill: parent
                    shadowDy: 4
                    cornerRadius: 14
                    ringWidth: 3
                    fillColor: mt.surfaceHover
                    pressed: sevArea.pressed

                    TileLabel { x: 9; y: 10; width: parent.width - 14; text: "SEVERITY" }
                    Text {
                        x: 9
                        y: 24
                        text: root.hasData ? (root.source.levelIndex < 0 ? "\u2014" : root.source.levelIndex + 1) + " / 6" : ""
                        color: mt.ink
                        font.family: mt.fontFamily
                        font.pixelSize: 22
                        font.weight: Font.ExtraBold
                        font.styleName: mt.fontStyleBold
                    }
                    Row {
                        x: 10
                        y: 49
                        spacing: 5
                        Repeater {
                            model: 5
                            delegate: DiamondDot {
                                required property int index
                                size: 7
                                offColor: Qt.rgba(mt.ink.r, mt.ink.g, mt.ink.b, 0.2)
                                lit: root.hasData && index <= root.source.levelIndex
                                litColor: root.accent
                            }
                        }
                    }
                }
            }
            MouseArea { id: sevArea; anchors.fill: parent; hoverEnabled: true }
        }
    }

    // ===== the breakdown =====
    Item {
        id: breakdownHead
        visible: root.hasData
        width: root.innerW
        height: 28

        SectionTab {
            y: 2
            text: "Pollutants"
        }
    }

    Rectangle {
        id: breakdown
        visible: root.hasData
        width: root.innerW
        height: 6 * 26 + 14
        radius: 14
        color: mt.surfaceHover
        border.width: 2
        border.color: mt.line
        antialiasing: true

        Repeater {
            model: root.hasData ? root.source.pollutants : []

            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool isMain: row.modelData.key === root.source.dominant
                readonly property real t: WM.clamp01((root.wave * root.waveMs - 200 - row.index * 60) / 300)

                x: 2
                y: 7 + row.index * 26
                width: breakdown.width - 4
                height: 26
                opacity: Math.min(1, row.t * 2.5)

                Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: 4
                    anchors.rightMargin: 4
                    radius: 9
                    color: rowArea.containsMouse || row.isMain
                        ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.14) : "transparent"
                }

                Text {
                    x: 12
                    width: 64
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    text: row.modelData.label
                    color: mt.ink
                    font.family: mt.fontFamily
                    font.pixelSize: 12
                    font.weight: row.isMain ? Font.Black : Font.DemiBold
                    font.styleName: row.isMain ? mt.fontStyleBold : ""
                }

                Rectangle {
                    id: track
                    x: 78
                    anchors.verticalCenter: parent.verticalCenter
                    width: 124
                    height: 6
                    radius: 3
                    color: Qt.rgba(mt.ink.r, mt.ink.g, mt.ink.b, 0.16)

                    Rectangle {
                        height: parent.height
                        width: Math.max(row.modelData.sub !== null && row.modelData.sub > 0 ? 6 : 0,
                                        parent.width * Math.min(1, row.modelData.sub / 200) * WM.outBack(row.t, 1.4))
                        radius: 3
                        color: root.source.levelFor(row.modelData.sub).color
                    }
                }

                Text {
                    x: 208
                    width: parent.width - 208 - 12
                    height: parent.height
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    text: row.modelData.valueText
                    color: mt.inkSub
                    font.family: mt.fontFamily
                    font.pixelSize: 10
                    font.weight: Font.Bold
                }

                MouseArea {
                    id: rowArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onEntered: root.hoverRow = row.index
                    onExited: {
                        if (root.hoverRow === row.index)
                            root.hoverRow = -1
                    }
                }
            }
        }
    }

    // ===== the line at the foot =====
    Text {
        visible: root.hasData
        width: root.innerW
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: root.readoutText
        color: root.showingError && root.hoverRow < 0 ? "#ff6f78" : mt.inkSub
        font.family: mt.fontFamily
        font.pixelSize: 11
        font.weight: Font.DemiBold
    }
}
