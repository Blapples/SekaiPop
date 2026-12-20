import QtQuick
import Quickshell
import qs.modules.common
import "../../common/functions/LyricsQuality.js" as LQ

Loader {
    id: root
    // Layout at the WORD's size, not at the paint canvas's. A Loader takes its width - and its
    // implicit width - from the loaded item's WIDTH, and that item is deliberately wider than the
    // glyph so its shadow has room to spill. Leaving this unset leaked the shadow padding into the
    // row: every cell came out wider, all the gaps grew, and the line was scaled down by LM.fit.
    // The paint still spills; nothing in this chain sets clip.
    width: item && item.wordWidth !== undefined ? item.wordWidth : 0
    height: item && item.wordHeight !== undefined ? item.wordHeight : 0
    property var theme: null
    readonly property var mt: theme || Theme.of(QsWindow.window)
    property string text: ""
    property int pixelSize: 38
    property color fillColor: "#FFFFFF"
    property color litColor: mt.accentCyan
    property color outlineColor: mt.colBorder
    property real sung: 0
    property bool withFill: false
    // Holographic foil, passed straight through (only the smooth sticker shader has it).
    property real holo: 0
    property real holoTime: 0
    property real holoOffset: 0
    property real holoWidth: 1
    property real holoProgress: 0
    property real reveal: 1
    property int revealCount: 1
    property color holoA: mt.accentCyan
    property color holoB: mt.accentMint
    property real holoSeed: 0
    property real holoEnergy: 0
    // A held word (LyricsMath.emphasis): how much of its lift is in force.
    property real emphK: 0
    property real emphBase: 0
    property real emphProg: 0
    property vector4d riseA: Qt.vector4d(0, 0, 0, 0)
    property vector4d riseB: Qt.vector4d(0, 0, 0, 0)
    property real riseN: 0
    property real risePx: 0
    property real riseProg: 0
    property real riseDown: 0
    // The lifted shadow's own amount (see SmoothLyricsWord); defaults to the foil's.
    property real shadowLift: root.holo
    sourceComponent: LQ.smoothOutline ? smoothWord : legacyWord
    Component {
        id: smoothWord
        SmoothLyricsWord {
            theme: root.theme
            text: root.text; pixelSize: root.pixelSize
            fillColor: root.fillColor; litColor: root.litColor; outlineColor: root.outlineColor
            sung: root.sung; withFill: root.withFill
            holo: root.holo; holoTime: root.holoTime
            holoOffset: root.holoOffset; holoWidth: root.holoWidth
            holoProgress: root.holoProgress
            reveal: root.reveal
            revealCount: root.revealCount
            holoA: root.holoA; holoB: root.holoB
            holoSeed: root.holoSeed
            holoEnergy: root.holoEnergy
            shadowLift: root.shadowLift
            emphK: root.emphK
            emphBase: root.emphBase
            emphProg: root.emphProg
            riseA: root.riseA
            riseB: root.riseB
            riseN: root.riseN
            risePx: root.risePx
            riseProg: root.riseProg
            riseDown: root.riseDown
        }
    }
    Component {
        id: legacyWord
        LegacyLyricsWord {
            theme: root.theme
            text: root.text; pixelSize: root.pixelSize
            fillColor: root.fillColor; litColor: root.litColor; outlineColor: root.outlineColor
            sung: root.sung; withFill: root.withFill
        }
    }
}
