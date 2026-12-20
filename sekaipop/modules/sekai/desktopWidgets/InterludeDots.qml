import QtQuick
import Quickshell
import qs.services
import qs.modules.common

// The three interlude diamonds. The real gap line and the lyric-search handoff both use this
// component, so the beads, their shadows, iridescent flash, pop and painted material are one
// implementation everywhere instead of a lookalike.
Row {
    id: root

    property var theme: null
    readonly property var mt: theme || Theme.of(QsWindow.window)
    property real px: 38
    property color outlineColor: mt.colBorder
    property color shapeA: mt.accentMint
    property color shapeB: mt.accentCyan
    property color flashA: mt.accentCyan
    property color flashB: mt.accentMint
    property real seed: 0
    property bool playing: true
    property real paintClock: 0
    // Three values each, one per bead: entrance scale/opacity, lit/coloured level.
    property var enterK: [0, 0, 0]
    property var fillK: [0, 0, 0]
    // Optional per-bead scale (an entrance can overshoot without doubling the opacity that
    // `enterK` carries) and an optional upward float for the search loop's dissolve.
    property var scaleK: null
    property var floatK: 0
    property var dropK: 0
    property real groupScale: 1
    property real exitPhase: 0
    // 0 .. 1: the side beads drawn into the middle one at the end of a gap (LM gather): the star
    // pinch and the sheen go with it, so the middle one ends as a plain diamond.
    property real gatherK: 0
    // 0 = normal spacing; 1 = all three beads gathered on the row's centre (search handoff).
    property real mergeK: 0
    // Per-bead offsets (px, the Row's own coordinates; a Translate is applied after the bead's own
    // scale, so they are not scaled by it), for beads that fly in from somewhere else
    // (the lyric search taking over the hopping diamond). Null: none.
    property var offX: null
    property var offY: null
    // Per-bead extra rotation (degrees) and size factor, for the same flights.
    property var rotK: null
    property var sizeK: null
    // Where bead `i` sits in `item`'s coordinates, without any offset, merge or drop.
    function beadCenterIn(item, i) {
        const b = beads.itemAt(i)
        if (!b)
            return Qt.point(0, 0)
        return root.mapToItem(item, b.x + b.width / 2, b.y + b.height / 2)
    }

    // Where bead i sits and how big and tilted it is drawn, in `item`'s coordinates, before any
    // of the hand-over offsets above: the spot a diamond flying in has to land on.
    function beadLook(item, i) {
        const b = beads.itemAt(i)
        if (!b)
            return { x: 0, y: 0, size: 0, rot: 0, lit: 0 }
        const cx = b.x + b.width / 2, cy = b.y + b.height / 2
        const p = root.mapToItem(item, cx, cy)
        const q = root.mapToItem(item, cx + 100, cy)
        const k = Math.hypot(q.x - p.x, q.y - p.y) / 100
        return { x: p.x, y: p.y, size: b.width * k * b.scaleValue * b.pop,
                 rot: Math.atan2(q.y - p.y, q.x - p.x) * 180 / Math.PI, lit: b.litK }
    }

    spacing: Math.round(px * 0.42)
    transformOrigin: Item.Center
    scale: groupScale

    function smooth(x) {
        const p = Math.max(0, Math.min(1, x))
        return p * p * (3 - 2 * p)
    }
    function valueAt(arr, i, fallback) {
        return (arr && arr[i] !== undefined) ? arr[i] : fallback
    }

    // Music follower for the paint texture: quick to swell, slow to settle.
    property real dotEnergy: 0
    FrameAnimation {
        running: root.visible && root.playing
        onTriggered: {
            const target = Math.max(0, Math.min(1,
                0.6 * PcCavaService.loudness + 0.4 * PcCavaService.energy))
            root.dotEnergy += (target - root.dotEnergy)
                * (1 - Math.exp(-Math.max(0.001, frameTime) / 0.16))
        }
    }

    Repeater {
        id: beads
        model: 3

        delegate: Item {
            id: bead
            required property int index

            readonly property real entering: root.valueAt(root.enterK, bead.index, 0)
            readonly property real fillK: root.valueAt(root.fillK, bead.index, 0)
            readonly property real litK: bead.fillK
            readonly property real scaleValue: root.scaleK
                ? root.valueAt(root.scaleK, bead.index, bead.entering) : bead.entering
            readonly property real floatValue: (root.floatK && root.floatK.length !== undefined)
                ? root.valueAt(root.floatK, bead.index, 0) : Number(root.floatK || 0)
            readonly property real dropValue: (root.dropK && root.dropK.length !== undefined)
                ? root.valueAt(root.dropK, bead.index, 0) : Number(root.dropK || 0)

            // The Q-bounce a bead gets as it lights: springs from 1.7x down to 1x with overshoot.
            property real pop: 1
            function bump() {
                popAnim.restart()
            }
            function bumpFor(ms) {
                popAnim.duration = ms
                popAnim.restart()
                // Same gloss run the interlude bead shows when it lights.
                sweepRun.restart()
                sweepShow.restart()
            }
            NumberAnimation {
                id: popAnim
                target: bead
                property: "pop"
                from: 1.7
                to: 1
                duration: 360
                easing.type: Easing.OutBack
                easing.overshoot: 2.2
            }
            property real sweep: 0
            property real sweepAmt: 0
            property bool hot: false
            onLitKChanged: {
                const on = bead.litK > 0.35
                if (on && !bead.hot) {
                    bead.hot = true
                    bead.bump()
                    sweepRun.restart()
                    sweepShow.restart()
                } else if (!on) {
                    bead.hot = false
                }
            }
            NumberAnimation {
                id: sweepRun
                target: bead
                property: "sweep"
                from: 0
                to: 1
                duration: 440
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                id: sweepShow
                target: bead
                property: "sweepAmt"
                from: 1.0
                to: 0
                duration: 560
                easing.type: Easing.InQuad
            }

            width: Math.round(root.px * 0.3)
            height: width
            opacity: (0.22 + 0.70 * bead.fillK) * bead.entering
            scale: bead.scaleValue * root.valueAt(root.sizeK, bead.index, 1)
            rotation: root.valueAt(root.rotK, bead.index, 0)
            property Translate shift: Translate {
                x: -root.mergeK * (bead.index - 1) * (bead.width + root.spacing)
                    + root.valueAt(root.offX, bead.index, 0)
                y: -bead.floatValue * root.px * 0.30 + bead.dropValue * root.px * 1.40
                    + root.valueAt(root.offY, bead.index, 0)
            }
            transform: [beadJelly.deform, bead.shift]
            // The count-in: as the exit starts to swell and the beads turn to stars, each one is
            // shaken like jelly in turn, left to right, 80 ms apart - one, two, three.
            MotionStretch {
                id: beadJelly
                active: bead.entering > 0.01 && root.visible
                px: root.px
                originX: bead.width / 2
                originY: bead.height / 2
            }
            Timer {
                id: jellyCue
                interval: 1 + bead.index * 80
                onTriggered: beadJelly.jiggle(0.8)
            }
            function countIn() { jellyCue.restart() }

            ContactShadow {
                sharedTexture: beadShape.silhouetteTexture
                Component.onCompleted: beadShape.silhouetteDemand += 1
                Component.onDestruction: beadShape.silhouetteDemand -= 1
                x: Math.round((bead.width - width) / 2)
                y: Math.round((bead.height - height) / 2)
                lift: Math.max(0, Math.min(1,
                    (bead.pop * root.groupScale - 1.0) / 0.30))
                sizeK: bead.pop
                opacity: Math.max(0, Math.min(1, 0.45 + 0.55 * bead.entering) * 2.2)
            }

            FoilFlash {
                sharedTexture: beadShape.silhouetteTexture
                Component.onCompleted: beadShape.silhouetteDemand += 1
                Component.onDestruction: beadShape.silhouetteDemand -= 1
                sizeK: bead.pop
                x: Math.round((bead.width - width) / 2)
                y: Math.round((bead.height - height) / 2)
                accentA: root.flashA
                accentB: root.flashB
                seed: root.seed + bead.index * 3.71
                time: root.paintClock
                lift: Math.max(0, Math.min(1,
                    (bead.pop * root.groupScale - 1.0) / 0.30))
                amount: root.smooth(Math.min(1, root.exitPhase / 0.55))
                    * (1 - root.smooth(Math.max(0, (root.exitPhase - 0.80) / 0.20)))
            }

            MorphIndicator {
                id: beadShape
                anchors.centerIn: parent
                theme: root.mt
                size: bead.width
                rimLight: true
                scale: bead.pop
                targetPinch: 0.28 * root.smooth(Math.min(1, root.exitPhase / 0.48)) * (1 - root.gatherK)
                fillColor: Qt.rgba(
                    root.mt.accentMint.r + (1.0 - root.mt.accentMint.r) * (1.0 - bead.litK) * 0.9,
                    root.mt.accentMint.g + (1.0 - root.mt.accentMint.g) * (1.0 - bead.litK) * 0.9,
                    root.mt.accentMint.b + (1.0 - root.mt.accentMint.b) * (1.0 - bead.litK) * 0.9,
                    1.0)
                strokeColor: root.outlineColor
                strokeWidth: 1.5
                foil: 0.55 + 0.45 * bead.litK
                accentA: root.shapeA
                accentB: root.shapeB
                paintSeed: root.seed + bead.index * 3.71
                paintTime: root.paintClock
                paintEnergy: root.dotEnergy
                paintSweep: bead.sweep
                paintSweepAmt: bead.sweepAmt
            }
        }
    }

    // Strike the count-in once per exit, as it leaves 0.
    property bool countArmed: true
    onExitPhaseChanged: {
        if (root.exitPhase < 0.005) {
            root.countArmed = true
        } else if (root.countArmed && root.exitPhase >= 0.02 && root.gatherK <= 0) {
            root.countArmed = false
            for (let i = 0; i < 3; i++) {
                const b = beads.itemAt(i)
                if (b)
                    b.countIn()
            }
        }
    }

    function bounceCenter(ms) {
        const b = beads.itemAt(1)
        if (b)
            b.bumpFor(ms > 0 ? ms : 360)
    }
}
