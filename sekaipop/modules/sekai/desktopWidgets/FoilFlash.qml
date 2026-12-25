import QtQuick
import QtQuick.Effects
import Quickshell
import qs.services
import qs.modules.common

// The coloured light an object throws onto the paper around it - the iridescent counterpart of
// ContactShadow.
//
// Same two-step as the glyphs' foil (SmoothLyricsWord.foilCast): the silhouette is painted in the
// theme's film colour by a shader, then a REAL gaussian runs over it on its own layer. A blur summed
// by hand inside a shader reads as several offset stamps of the shape, which is exactly the bug
// that made the words' first attempt look like twelve copies - so this does not try.
//
// Used for the interlude's three beads while they charge and collapse: the group swells, so it reads
// as light spilling out from under them.
Item {
    id: root

    property Item silhouette: null
    // An already-captured texture to read instead of capturing the silhouette again - see the same
    // pair of properties (and the reasoning) in ContactShadow. The markers share their paint's capture
    // with this rather than rendering a third identical framebuffer per frame.
    property var sharedTexture: null
    readonly property bool useShared: root.sharedTexture !== null
    property real sizeK: 1
    // How strongly the flash shows, 0..1. Callers drive this off their own charge/collapse phase.
    property real amount: 0
    // How far off the paper the object is right now, 0..1 - the SAME number ContactShadow takes.
    // Light behaves the same way for both: the higher the thing, the further out its spill lands, the
    // wider it spreads and the fainter it gets. Driving those three off one input is what keeps the
    // coloured patch and the black shadow agreeing instead of each doing its own thing.
    property real lift: 0
    readonly property real liftK: Math.max(0, Math.min(1, root.lift))
    // Colour of the film. Two accents, the hue walks between them.
    property color accentA: "#6fd2ff"
    property color accentB: "#a8f0d0"
    property real seed: 0
    property real time: 0

    // NO offset: this glow sits dead centre on the bead.
    //
    // It is not a shadow and not light cast onto the paper beside the object - it is the bead's own
    // iridescence blooming, so it belongs under the bead, concentric with it. Both earlier takes put
    // it down-right (first 17 px out with a 6 px blur, which made three detached ghost diamonds; then
    // 2 px out with a 14 px blur, which made a wash that still sat low). Neither was what was asked
    // for: centred, no direction at all.
    // Heavy on purpose: at 0.42 of the object's width the gaussian radius matches the diamond's own
    // size, so no outline survives - only a soft coloured pool concentric with the bead. A tight
    // radius would keep the diamond silhouette legible, which reads as a second, glowing copy of the
    // bead sitting on top of the first.
    property real spreadK: 0.42

    // Lifting still does something, just not by travelling: the glow spreads wider and thins out, the
    // way a bright object held away from the eye blooms more without moving across the field.
    readonly property real spreadBrush: root.spreadK * (1 + 0.75 * root.liftK)

    readonly property real k: Math.max(0, Math.min(1, root.amount))
    readonly property real baseW: root.useShared
        ? (root.sharedTexture.width || 0)
        : (root.silhouette ? root.silhouette.width : 0)
    readonly property real baseH: root.useShared
        ? (root.sharedTexture.height || 0)
        : (root.silhouette ? root.silhouette.height : 0)
    readonly property real srcW: root.baseW * root.sizeK
    readonly property real srcH: root.baseH * root.sizeK
    readonly property real texel: (QsWindow.window && QsWindow.window.screen)
        ? QsWindow.window.screen.devicePixelRatio * ShellScale.forScreen(QsWindow.window.screen) : 1

    readonly property real radius: Math.max(1.0, root.srcW * root.spreadBrush)
    // Only the gaussian's skirt needs room; with no offset the glow is concentric with the item.
    readonly property real room: Math.ceil(root.radius * 2.5 + 4)

    implicitWidth: root.srcW
    implicitHeight: root.srcH

    ShaderEffectSource {
        id: ownGrab
        sourceItem: root.useShared ? null : root.silhouette
        hideSource: false
        visible: false
        live: !root.useShared && root.visible && root.k > 0.01
        smooth: true
        recursive: false
        width: root.srcW
        height: root.srcH
    }
    readonly property var grab: root.useShared ? root.sharedTexture : ownGrab

    Item {
        width: root.srcW + 2 * root.room
        height: root.srcH + 2 * root.room
        // Centred on the silhouette: the padded box is symmetric, so half of it minus half the
        // silhouette puts the glow's centre exactly on the bead's.
        x: -root.room
        y: -root.room
        // Lifted light does not get brighter, it gets thinner: the same light spread over more paper.
        opacity: root.k * (1 - 0.45 * root.liftK)
        visible: root.k > 0.01
        layer.enabled: (root.useShared || root.silhouette !== null) && root.visible && root.k > 0.01
        layer.smooth: true
        layer.effect: MultiEffect {
            autoPaddingEnabled: true
            blurEnabled: true
            // `blur` is the strength (0..1 of blurMax); leaving it at 0 applies no gaussian at all.
            blur: 1.0
            blurMax: Math.max(4, Math.round(root.radius * root.texel * 2.0))
        }

        ShaderEffect {
            x: root.room
            y: root.room
            width: root.srcW
            height: root.srcH
            vertexShader: Directories.shader("lyrics/foil_flash.vert.qsb")
            fragmentShader: Directories.shader("lyrics/foil_flash.frag.qsb")
            property variant source: grab
            property real time: root.time
            property real seed: root.seed
            property color accentA: root.accentA
            property color accentB: root.accentB
        }
    }
}
