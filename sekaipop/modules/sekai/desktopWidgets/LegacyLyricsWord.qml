import QtQuick
import Quickshell
import qs.services
import qs.modules.common

// One word of a lyric, drawn as a sticker with no card behind it, so it sits straight
// on the wallpaper: a navy outline all round (the string drawn eight times on a small
// circle), a hard shadow down-right of it (four copies), the colour on top, and, while the
// word is being sung, the "sung" colour sweeping across it from the left.
//
//   LyricsWord { text: "hello"; pixelSize: 38; sung: 0.4; withFill: true }
//
// It is a lighter cousin of StickerText.qml (that one draws a pale ring and a thicker
// shadow as well, 25 strings a word; this is 13, and there are a few dozen words on the
// screen at once). The item's size is the string plus the outline and the shadow, so words
// lay out in a Row like any other Item.
Item {
    id: root

    // This monitor's theme; a parent may hand over a local cover-colour theme.
    property var theme: null
    readonly property var mt: theme || Theme.of(QsWindow.window)

    property string text: ""
    property int pixelSize: 38
    property color fillColor: "#FFFFFF"
    property color litColor: mt.accentCyan
    property color outlineColor: mt.colBorder
    // 0 .. 1: how much of the word the sung colour has covered. Only drawn when `withFill`.
    property real sung: 0
    // Build the layer that holds the sung colour. Left off for words that are not being
    // sung, which saves a string each.
    property bool withFill: false

    readonly property real outline: Math.max(1.5, root.pixelSize * 0.040)
    readonly property real shadowDx: Math.max(2, root.pixelSize * 0.040)
    readonly property real shadowDy: Math.max(2.5, root.pixelSize * 0.055)
    readonly property real edge: Math.ceil(root.outline) + 1

    // The string is measured by the colour layer below (`ink`): it is the same string in the
    // same font, so it is the same size, and no extra text item is kept just to measure it.
    implicitWidth: Math.ceil(ink.implicitWidth + 2 * root.edge + root.shadowDx)
    implicitHeight: Math.ceil(ink.implicitHeight + 2 * root.edge + root.shadowDy)

    component Glyphs: Text {

        readonly property var mt: root.mt
        text: root.text
        font.family: (LyricsService.lyricFont !== "" ? LyricsService.lyricFont + ", " : "Maple Mono NF CN, ") + mt.fontFamily
        font.pixelSize: root.pixelSize
        font.weight: Font.DemiBold
        font.styleName: mt.fontStyleBold
    }

    Item {
        id: box
        x: root.edge
        y: root.edge
        width: ink.implicitWidth
        height: ink.implicitHeight

        // the hard shadow
        Repeater {
            model: 4

            Glyphs {
                required property int index
                x: root.shadowDx + (index % 2 === 0 ? -1 : 1) * root.outline * 0.7
                y: root.shadowDy + (index < 2 ? -1 : 1) * root.outline * 0.7
                color: root.outlineColor
            }
        }

        // the outline
        Repeater {
            model: 8

            Glyphs {
                required property int index
                x: Math.cos(index * Math.PI / 4) * root.outline
                y: Math.sin(index * Math.PI / 4) * root.outline
                color: root.outlineColor
            }
        }

        // the colour
        Glyphs {
            id: ink
            color: root.fillColor
        }

        // the sung colour, swept in from the left
        ShaderEffect {
            visible: root.withFill && root.sung > 0.001
            width: box.width
            height: box.height
            vertexShader: Directories.shader("lyrics/feather_sweep.vert.qsb")
            fragmentShader: Directories.shader("lyrics/feather_sweep.frag.qsb")

            property variant source: ShaderEffectSource {
                id: glyphsSource
                sourceItem: Glyphs {
                    color: root.litColor
                }
                hideSource: true
                live: false
                Component.onCompleted: glyphsSource.scheduleUpdate()
                Connections {
                    target: root
                    function onTextChanged() { glyphsSource.scheduleUpdate() }
                    function onLitColorChanged() { glyphsSource.scheduleUpdate() }
                }
                // Same as SmoothLyricsWord: a `live: false` texture comes back empty after the
                // window's graphics are rebuilt (unpin moves the surface between layers).
                Connections {
                    target: root.Window.window
                    ignoreUnknownSignals: true
                    function onSceneGraphInitialized() { glyphsSource.scheduleUpdate() }
                    function onVisibleChanged() { glyphsSource.scheduleUpdate() }
                }
            }
            property real progress: Math.max(0, Math.min(1, root.sung))
            property real feather: Math.max(0.01, 14.0 / Math.max(1, box.width))
        }
    }
}
