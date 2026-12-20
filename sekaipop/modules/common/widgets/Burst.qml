import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.modules.common
import "../functions/LyricsQuality.js" as LQ

// A crisp, sparkling shower of rainbow crystal stardust diamonds flying out and scattering.
// Pure 2D solid isotropic gems: never flips, never flattens into paper, scales down gracefully as it fades.
Item {
    id: root

    // A caller may hand over a local theme (the lyrics' cover-colour theme); the other
    // Burst users keep the window's normal theme.
    property var theme: null
    readonly property var mt: theme || Theme.of(QsWindow.window)

    property int count: 7
    property real weight: 0.5
    // How many pieces this burst throws, as a share of the usual count. The lyrics puff wants a
    // handful of specks rather than a shower - it fires on every word of every line, so the full
    // count is a lot of shader quads on screen at once.
    property real density: 1.0
    readonly property int activeCount: root.weight > 0
        ? Math.max(2, Math.round(Math.max(4, Math.min(14, Math.round(4 + 8 * root.weight))) * root.density))
        : root.count
    property real radius: 42
    property real size: 8
    property real seed: Math.random()
    // 0 = not started, 1 = finished; particles only visible during flight.
    property real t: 0

    // What a particle IS. "crystal" is the faceted, hard-edged star of glitter this has always
    // drawn; "dot" is a gaussian bead with no edge at all. The lyrics marker wants the second - a
    // hard diamond beside that soft sticker shadow read as a different material entirely - while
    // the battery and weather bursts keep the crystal they were designed around.
    property string kind: "crystal"

    // Lyrics look for the "dot" kind (off for every other caller): glitter rather than a uniform
    // dust. Small sharp sparks, each with a
    // small bright core in each spark that twinkles once mid-flight, and a white flash at birth
    // that settles into the colour. tintA / tintB let the caller hand over the singer's accents.
    property bool sparkle: false
    property color tintA: root.mt.accentCyan
    property color tintB: root.mt.accentMint

    // The shards are glass out of the same paint the words wear, not confetti: the hue is taken off
    // the theme's two accents, and each shard gets its own point on that arc.
    readonly property real hueA: root.tintA.hsvHue
    readonly property real hueB: root.tintB.hsvHue
    readonly property real hueSpan: {
        let d = root.hueB - root.hueA
        if (d > 0.5) d -= 1
        else if (d < -0.5) d += 1
        return Math.abs(d) < 0.02 ? 0.08 : d
    }

    // The pieces are only built once the burst first fires: a row holds several bursts that may
    // never go off, and building their shaders up front made every new row slower to create.
    property bool armed: false
    function fire() {
        root.armed = true
        root.seed = Math.random()
        anim.restart()
    }

    NumberAnimation {
        id: anim
        target: root
        property: "t"
        from: 0
        to: 1
        duration: 420 + Math.round(140 * root.weight)
        easing.type: Easing.OutCubic
    }

    Repeater {
        model: root.armed ? root.activeCount : 0

        delegate: Item {
            id: shard
            required property int index

            // Kinetic scatter trajectory
            readonly property real jitter: Math.sin(shard.index * 9.17 + root.seed * 13.3) * 0.55
            readonly property real angle: shard.index * 2 * Math.PI / root.activeCount - Math.PI / 2 + shard.jitter
            readonly property real rJitter: 0.70 + 0.60 * Math.abs(Math.cos(shard.index * 5.3 + root.seed * 7.1))
            readonly property real reach: root.radius * (0.8 + 0.7 * root.weight) * shard.rJitter

            // Delicate solid gem size (compact, crisp, never oversized)
            readonly property real gemSize: Math.max(4.0, root.size * (0.55 + 0.55 * ((shard.index * 7 + 3) % 5) / 4))
            // A bead has to be drawn LARGER than the gem it replaces. A gaussian spends most of its
            // width on the falloff - the part at full value is a couple of pixels - so a bead of the
            // same box size reads as a much smaller, much fainter speck. The gem's crisp outline is
            // what carried its size; the bead has to carry it in diameter instead.
            // A gaussian needs room to be a gaussian. At the gem's own size (8-15 px) the whole
            // falloff is squeezed into a couple of pixels and it reads as a slightly fuzzy dot; the
            // blur only becomes visible as a soft gradient once the bead is wide enough to hold one.
            // every piece is the same small spark (an out-of-focus bead mixed in read as too big)
            readonly property bool bokeh: false
            readonly property real drawnSize: root.kind === "dot"
                ? shard.gemSize * 2.6 * (root.sparkle ? (shard.bokeh ? 1.3 : 0.9) : 1.0)
                : shard.gemSize
            // time in linear terms (t runs OutCubic), for the flash and the twinkle
            readonly property real tl: 1 - Math.cbrt(Math.max(0, 1 - root.t))
            readonly property real flash: root.sparkle ? 1 - Math.min(1, shard.tl / 0.15) : 0
            readonly property real twinkle: root.sparkle && !shard.bokeh
                ? Math.exp(-Math.pow((shard.tl - (0.38 + 0.22 * shard.phase)) / 0.07, 2)) : 0

            // A point on the theme's arc, scattered by the golden ratio so neighbours never match.
            readonly property real phase: (shard.index * 0.618033988749895 + root.seed) % 1.0
            readonly property real hue: {
                const h = root.hueA + root.hueSpan * (0.15 + 0.7 * shard.phase)
                return h - Math.floor(h)
            }
            readonly property color gemColor: Qt.hsva(shard.hue, 0.42, 1.0, 0.90)
            readonly property color edgeColor: Qt.hsva(shard.hue, 0.72, 0.72, 0.95)

            width: shard.drawnSize
            height: shard.drawnSize
            x: Math.cos(shard.angle) * shard.reach * root.t - width / 2
            y: Math.sin(shard.angle) * shard.reach * root.t - height / 2 + 18 * root.t * root.t

            // Graceful fade & isotropic scale shrink (scales uniformly, NEVER flattens into paper)
            opacity: ((root.t <= 0 || root.t >= 1) ? 0 : Math.max(0, 0.85 * (1.0 - Math.pow(root.t, 1.2))))
                * (shard.bokeh ? 0.5 : 1)
            scale: Math.max(0.15, 1.05 - 0.75 * root.t)
            // A bead is round, so it has nothing to spin. The gems do - their facets have to turn.
            rotation: root.kind === "crystal" ? 45 + 180 * root.t * (shard.index % 2 === 0 ? 1 : -1) : 0

            // Outer solid faceted crystal diamond
            Rectangle {
                visible: root.kind === "crystal" && !LQ.crystalFacets
                anchors.centerIn: parent
                width: parent.width
                height: parent.height
                radius: Math.max(1, parent.width * 0.2)
                color: shard.gemColor
                border.width: 1
                border.color: shard.edgeColor
                antialiasing: true
            }

            // Inner high-refraction sparkling white core
            Rectangle {
                visible: root.kind === "crystal" && !LQ.crystalFacets
                anchors.centerIn: parent
                width: Math.max(1.5, parent.width * 0.38)
                height: Math.max(1.5, parent.height * 0.38)
                radius: 1
                // A pale tint of the shard's own hue: pure white here was the brightest thing on the
                // desktop, right next to a shadow we spent an hour making soft.
                color: Qt.hsva(shard.hue, 0.16, 1.0, 1.0)
                opacity: 0.62
                antialiasing: true
            }

            // Flat cut crystal; only planar spin, never 3D flattening.
            Shape {
                visible: root.kind === "crystal" && LQ.crystalFacets
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeWidth: 0
                    fillColor: Qt.lighter(shard.gemColor, 1.22)
                    startX: 0; startY: 0
                    PathLine { x: shard.width; y: 0 }
                    PathLine { x: shard.width * 0.46; y: shard.height * 0.46 }
                    PathLine { x: 0; y: shard.height }
                    PathLine { x: 0; y: 0 }
                }
                ShapePath {
                    strokeWidth: 0
                    fillColor: Qt.darker(shard.gemColor, 1.32)
                    startX: shard.width; startY: 0
                    PathLine { x: shard.width; y: shard.height }
                    PathLine { x: 0; y: shard.height }
                    PathLine { x: shard.width * 0.46; y: shard.height * 0.46 }
                    PathLine { x: shard.width; y: 0 }
                }
                ShapePath {
                    strokeWidth: 0
                    fillColor: shard.gemColor
                    startX: shard.width * 0.18; startY: shard.height * 0.18
                    PathLine { x: shard.width * 0.78; y: shard.height * 0.18 }
                    PathLine { x: shard.width * 0.78; y: shard.height * 0.78 }
                    PathLine { x: shard.width * 0.18; y: shard.height * 0.78 }
                    PathLine { x: shard.width * 0.18; y: shard.height * 0.18 }
                }
                ShapePath {
                    strokeWidth: 0.65
                    strokeColor: "#aaffffff"
                    fillColor: "transparent"
                    startX: shard.width * 0.2; startY: shard.height * 0.74
                    PathLine { x: shard.width * 0.2; y: shard.height * 0.2 }
                    PathLine { x: shard.width * 0.74; y: shard.height * 0.2 }
                }
            }

            // ---- the soft bead ----
            // A point of light, not a hard disc with a blur on it.
            //
            // The lyrics marker's landing used to throw faceted crystals. Beside a sticker shadow
            // that is deliberately soft, a crisp diamond read as a different material entirely -
            // and blurring a five-pixel disc to soften it only averages its alpha away until it
            // looks like dust, at half the brightness of the crystal it replaced.
            //
            // A gaussian in screen space has neither fault: bright at the centre, zero at the rim,
            // no edge anywhere on the way, and a peak that does not depend on how small the bead is.
            ShaderEffect {
                visible: root.kind === "dot"
                anchors.fill: parent
                vertexShader: Directories.shader("lyrics/bead.vert.qsb")
                fragmentShader: Directories.shader("lyrics/bead.frag.qsb")
                // Brighter than the crystal it replaces, and a little wider. A gaussian has no
                // saturated core the way a filled shape does - its centre is the only place at full
                // value, and the rest is falloff - so at the gem's own colour the bead reads as a
                // faint smudge next to what it is meant to be a replacement for.
                // The bead is COLOURED, not white with a colour in it.
                //
                // A low saturation at full value is white: HSV(anything, 0.34, 1.0) is a pastel that
                // reads as a white glow on a dark wallpaper and vanishes on a light one - which is
                // why the beads looked like white haloes whatever the alpha was. The saturation has
                // to carry the hue and the value has to come down far enough to let it.
                property color baseColor: Qt.hsva(shard.hue, 0.72 * (1 - 0.85 * shard.flash) * (shard.bokeh ? 0.8 : 1),
                    Math.min(1, 0.95 + 0.05 * shard.flash), 1.0)
                // NO solid core. A core radius of even a third of the quad turns a bead this small
                // into a filled disc: the flat centre IS most of it, and a disc with a soft skirt is
                // still a disc. The whole bead is the falloff - that is what makes it read as a
                // blurred dot rather than a dot with a blur behind it.
                property real hardness: 0.0
            }
            // The spark's core: a small, nearly white point inside the coloured bead, brightest on
            // its one twinkle. Not on the out-of-focus bokeh beads.
            ShaderEffect {
                visible: root.kind === "dot" && root.sparkle && !shard.bokeh
                anchors.centerIn: parent
                width: parent.width * (0.42 + 0.14 * shard.twinkle)
                height: width
                vertexShader: Directories.shader("lyrics/bead.vert.qsb")
                fragmentShader: Directories.shader("lyrics/bead.frag.qsb")
                property color baseColor: Qt.hsva(shard.hue, 0.22 * (1 - shard.flash), 1.0, 1.0)
                property real hardness: 0.3
                opacity: 0.55 + 0.45 * Math.max(shard.twinkle, shard.flash)
            }
        }
    }
}
