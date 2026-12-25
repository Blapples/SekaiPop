import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.modules.common
import qs.services

// High-fidelity Astroid Diamond exactly matching native DiamondDot visual bounds (1.414x diagonal span).
// Perfectly restores full 100% original visual scale and mass (zero shrinkage!).
Item {
    id: root

    property var theme: null
    readonly property var mt: theme || Theme.of(QsWindow.window)

    property real size: 14
    property color fillColor: mt.accentMint
    property color strokeColor: mt.colBorder
    property real strokeWidth: 1.5

    // What the paint needs from outside: the same clock/seed/energy the words use.
    property real paintTime: 0
    property real paintSeed: 0
    property real paintEnergy: 0
    // How far the marker itself has turned this hop, in degrees. The paint subtracts it, so the
    // fluid inside stays where it is while the sticker rolls over it (the hop turns the marker a
    // quarter turn per word and drops back to nothing on the next one - without this the fill
    // snapped round with it).
    property real paintSpin: 0
    // The gloss stripe the words wear: 0..1 across the face, and how strongly it shows.
    property real paintSweep: 0
    property real paintSweepAmt: 0
    // 0..1: how far the beat has swollen the dot, for the paint's colour.
    property real paintPulse: 0
    // Rim light along the inside of the outline: light from up-left catching the near edges, shade on
    // the far ones. Off by default, and left off for the HALO behind the marker - a glow has no rim to
    // catch light, and giving one a rim made a second, brighter outline float behind the diamond.
    property bool rimLight: false
    readonly property real texel: (QsWindow.window && QsWindow.window.screen)
        ? QsWindow.window.screen.devicePixelRatio * ShellScale.forScreen(QsWindow.window.screen) : 1

    property real targetPinch: 0.0
    property real pinch: root.targetPinch

    // The flat shape that the paint is drawn over. Exposed so a shadow can capture EXACTLY the
    // outline in use (pinch, corner rounding and all). Capturing the whole MorphIndicator does not
    // work: it contains a ShaderEffect that reads a texture of this same shape, and a nested
    // ShaderEffectSource of that chain comes back empty.
    readonly property Item silhouette: shapeItem

    // The same film the words wear: the plain fill pulled towards the theme's two accents, with the
    // gradient sliding across so it reads as a moving surface. No rotation - spinning this read as
    // a plastic bead, not a sticker. slide runs 0..1.
    property real foil: 0
    property real slide: 0
    property color accentA: mt.accentCyan
    property color accentB: mt.accentMint

    function mixed(a, b) {
        return Qt.rgba(a.r + (b.r - a.r) * root.foil,
                       a.g + (b.g - a.g) * root.foil,
                       a.b + (b.b - a.b) * root.foil,
                       a.a)
    }
    // The words do not use the theme's accents as they come - they take their HUE and run it at
    // about half saturation and full value. A marker wearing the raw pastel accent next to them
    // looked like a pale bead beside vivid paint, so it gets the same treatment.
    function vivid(c, k) {
        return Qt.hsva(c.hsvHue, k, 1.0, 1.0)
    }
    // ...and it stays near the first accent, the way the words' sheen travels only a short way
    // along the arc (a whole accentA..accentB ramp read as a different palette).
    function hueBetween(k) {
        let ha = root.accentA.hsvHue
        let hb = root.accentB.hsvHue
        let d = hb - ha
        if (d > 0.5) d -= 1
        else if (d < -0.5) d += 1
        let h = ha + d * k
        h = h - Math.floor(h)
        return Qt.hsva(h, 0.55, 1.0, 1.0)
    }
    readonly property color foilA: root.mixed(root.fillColor, root.vivid(root.accentA, 0.55))
    readonly property color foilMid: root.mixed(root.fillColor, root.hueBetween(0.45))


    Behavior on pinch {
        NumberAnimation {
            duration: 220
            easing.type: Easing.OutBack
            easing.overshoot: 1.4
        }
    }

    width: Math.ceil(root.size * 1.48)
    height: Math.ceil(root.size * 1.48)

    readonly property real cx: root.width / 2
    readonly property real cy: root.height / 2
    readonly property real r: Math.max(1, (root.size - root.strokeWidth) * 0.7071)

    // Corner radius adapts dynamically: 2.4px at rest, sharpens to 0.4px during concave star
    readonly property real cr: Math.max(0.4, 2.4 * (1.0 - Math.min(1.0, root.pinch * 2.8)))
    readonly property real crOffset: root.cr * 0.7071

    readonly property real p: Math.max(0.0, Math.min(0.35, root.pinch))
    readonly property real k: (1.0 - root.p) * 0.5 * root.r

    // The diamond itself, drawn flat.
    Shape {
        id: shapeItem
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

    ShapePath {
        strokeColor: root.strokeColor
        strokeWidth: root.strokeWidth
        fillColor: root.fillColor
        fillGradient: LinearGradient {
            x1: root.width * (root.slide - 0.55)
            y1: -root.height * 0.15
            x2: root.width * (root.slide + 0.45)
            y2: root.height * 1.15
            GradientStop { position: 0.0; color: root.foilA }
            GradientStop { position: 0.5; color: root.foilMid }
            GradientStop { position: 1.0; color: root.foilA }
        }
        joinStyle: ShapePath.RoundJoin
        capStyle: ShapePath.RoundCap

        // Start Top (after top rounded corner arc)
        startX: root.cx + root.crOffset
        startY: root.cy - root.r + root.crOffset

        // North-East edge (Quad curve dynamically bending inward)
        PathQuad {
            controlX: root.cx + root.k
            controlY: root.cy - root.k
            x: root.cx + root.r - root.crOffset
            y: root.cy - root.crOffset
        }

        // Right corner smooth arc
        PathArc {
            radiusX: root.cr
            radiusY: root.cr
            useLargeArc: false
            direction: PathArc.Clockwise
            x: root.cx + root.r - root.crOffset
            y: root.cy + root.crOffset
        }

        // South-East edge
        PathQuad {
            controlX: root.cx + root.k
            controlY: root.cy + root.k
            x: root.cx + root.crOffset
            y: root.cy + root.r - root.crOffset
        }

        // Bottom corner smooth arc
        PathArc {
            radiusX: root.cr
            radiusY: root.cr
            useLargeArc: false
            direction: PathArc.Clockwise
            x: root.cx - root.crOffset
            y: root.cy + root.r - root.crOffset
        }

        // South-West edge
        PathQuad {
            controlX: root.cx - root.k
            controlY: root.cy + root.k
            x: root.cx - root.r + root.crOffset
            y: root.cy + root.crOffset
        }

        // Left corner smooth arc
        PathArc {
            radiusX: root.cr
            radiusY: root.cr
            useLargeArc: false
            direction: PathArc.Clockwise
            x: root.cx - root.r + root.crOffset
            y: root.cy - root.crOffset
        }

        // North-West edge
        PathQuad {
            controlX: root.cx - root.k
            controlY: root.cy - root.k
            x: root.cx - root.crOffset
            y: root.cy - root.r + root.crOffset
        }

        // Top corner smooth arc
        PathArc {
            radiusX: root.cr
            radiusY: root.cr
            useLargeArc: false
            direction: PathArc.Clockwise
            x: root.cx + root.crOffset
            y: root.cy - root.r + root.crOffset
        }
    }

    }

    // The paint: the same cloud field and weave the words wear (see diamond.frag). A QML gradient
    // cannot make noise, so the marker needs this to stop looking like a different material.
    ShaderEffectSource {
        id: shapeTex
        sourceItem: shapeItem
        // The shape is NOT hidden: the paint is an overlay, so if the shader ever fails to draw the
        // diamond is still there (it just loses its paint), instead of the marker vanishing.
        hideSource: false
        //
        // Live when ANYTHING reads it: the paint (foil), the drop shadow, or the coloured flash.
        // Previously this was tied to `foil` alone, and the two shadow widgets built their OWN
        // captures of the same Shape - three framebuffers re-rendering identical pixels every frame
        // for every marker and every interlude bead. One capture, shared, is the same picture for a
        // third of the cost.
        live: root.foil > 0.01 || root.silhouetteDemand > 0
        smooth: true
        visible: false
        width: root.width
        height: root.height
        textureSize: Qt.size(Math.ceil(width * root.texel), Math.ceil(height * root.texel))
    }

    // The shared capture, handed out to ContactShadow / FoilFlash. `silhouetteDemand` keeps it live
    // while they are drawing: a shadow must be current even on a marker whose foil is off (the whole
    // interlude row, and the first frames of any marker).
    readonly property alias silhouetteTexture: shapeTex
    property int silhouetteDemand: 0

    ShaderEffect {
        anchors.fill: parent
        visible: root.foil > 0.01
        vertexShader: Directories.shader("lyrics/diamond.vert.qsb")
        fragmentShader: Directories.shader("lyrics/diamond.frag.qsb")
        property variant source: shapeTex
        property vector2d canvasSize: Qt.vector2d(width, height)
        property real time: root.paintTime
        property real seed: root.paintSeed
        property real energy: root.paintEnergy
        property real tint: root.foil
        property real spin: root.paintSpin * Math.PI / 180
        property real sweep: root.paintSweep
        property real sweepAmt: root.paintSweepAmt
        property real pulse: root.paintPulse
        property real rimLight: root.rimLight ? 1.0 : 0.0
        property color accentA: root.accentA
        property color accentB: root.accentB
        property color baseColor: root.fillColor
    }
}
