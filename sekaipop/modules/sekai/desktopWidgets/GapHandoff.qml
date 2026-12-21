import QtQuick
import QtQuick.Effects
import Quickshell
import qs.modules.common

// ===== the diamond becomes the interlude's first bead =====
// When a sung line hands over to a gap (an interlude), its hopping diamond does not fade out
// over the words any more: it lifts off its last word and flies down into the gap's first bead,
// changing on the way from the lit diamond (its size, tilt and colour) into that bead as the
// interlude draws it at that moment. The bead itself is held back (LyricsLine.gapLeadShow)
// while this stand-in flies, and the old line's diamond is gone at once (LyricsLine.handoffOut).
// Drawn on the card, outside every line's own blur layer, so nothing clips it on the way.
Item {
    id: root

    // The card everything is measured in, and how to reach a line item by its index.
    property Item stage: null
    property var lineAt: null
    property int curIndex: -1
    property var lines: []
    // Off while something else owns the lyrics (search, seek roll, a track swap) or no diamond
    // is drawn at all (line-only mode).
    property bool allowed: true
    property var theme: null
    property real px: 38
    property real flightDur: 0.45

    // Which line's diamond left (handoffOut) and which gap's first bead is held back.
    property int outIndex: -1
    property int leadIndex: -1
    readonly property bool flying: root.t >= 0

    property real t: -1
    property real srcX: 0
    property real srcY: 0
    property real srcSize: 0
    property real srcRot: 0
    property int lastIndex: -1

    // Drawn state of the stand-in.
    property real hx: 0
    property real hy: 0
    property real hSize: 0
    property real hRot: 0
    property real hLit: 1
    property real hAlpha: 1
    property real hEdge: 0
    // The diamond as it was drawn: its line's fade and its foil sheen; the bead has its own.
    property real srcAlpha: 1
    property real srcFoil: 0
    property real hFoil: 0
    // ...and its line's blur (the line layer's velocity / depth blur); the bead is drawn sharp.
    property real srcBlur: 0
    property real hBlur: 0
    property color outline: "transparent"

    anchors.fill: parent

    // Exponential brake (ease-out expo): leaves at full speed and halves it every tenth of the
    // way, so a throw reads as flung and caught rather than eased in; exact 0 and 1 at the ends.
    function outExpo(x) {
        const u = Math.max(0, Math.min(1, x))
        if (u >= 1)
            return 1
        // ...with a damped start: over the first quarter the speed builds from 0 (smoothstep
        // ramp), so it does not leave with a jolt; the brake after it is unchanged.
        const r = Math.min(1, u / 0.25)
        return (1 - Math.pow(2, -10 * u)) / (1 - Math.pow(2, -10)) * r * r * (3 - 2 * r)
    }
    function smooth(x) {
        const p = Math.max(0, Math.min(1, x))
        return p * p * (3 - 2 * p)
    }
    // A diamond repeats every 90 degrees: the turn between two tilts is the short one.
    function fold(a) {
        const r = ((a % 90) + 90) % 90
        return r > 45 ? r - 90 : r
    }
    function look(item) {
        const p = item.mapToItem(root.stage, 0, 0)
        const q = item.mapToItem(root.stage, 100, 0)
        return { x: p.x, y: p.y, k: Math.hypot(q.x - p.x, q.y - p.y) / 100,
                 rot: Math.atan2(q.y - p.y, q.x - p.x) * 180 / Math.PI }
    }
    function stop() {
        root.t = -1
        root.leadIndex = -1
    }
    function blankAt(i) {
        const l = root.lines[i]
        return !!l && String(l.text || "").trim() === ""
    }

    // Called by the sung line on the frame its diamond takes off (LyricsLine.handToGap).
    function begin(fromIndex) {
        root.stop()
        if (!root.allowed || !root.lineAt || !root.stage)
            return
        const from = root.lineAt(fromIndex)
        const gap = root.lineAt(fromIndex + 1)
        if (!from || !gap || !from.markerItem || !gap.gapDotsItem || !root.blankAt(fromIndex + 1))
            return
        const L = root.look(from.markerItem)
        // Where it STANDS: on this very frame its presence drops to 0, and the marker's position
        // then carries the fade-out slide (45 px right, 22 px down) - taking that would start the
        // flight off to the side of where the diamond was just drawn.
        const P = from.holderItem.mapToItem(root.stage, from.markerStandX, from.markerStandY)
        root.srcX = P.x
        root.srcY = P.y
        // On screen the diamond is its dot (px * 0.32) at the marker's mapped scale.
        // ...and at its standing size: with its presence just dropped to 0 the marker's own scale
        // has its fade factor (0.65 + 0.35 * presence) in it, a third smaller than it was drawn.
        root.srcSize = Math.round(from.px * 0.32) * L.k / (0.65 + 0.35 * from.markerScreenOpacity)
        root.srcRot = root.fold(L.rot)
        root.outIndex = fromIndex
        root.leadIndex = fromIndex + 1
        root.heldIndex = fromIndex + 1
        root.hx = root.srcX
        root.hy = root.srcY
        root.hSize = root.srcSize
        root.hRot = root.srcRot
        root.hLit = 1
        root.srcAlpha = Math.max(0, Math.min(1, from.holderOpacity))
        root.srcFoil = from.foilK !== undefined ? from.foilK : 0
        root.hAlpha = root.srcAlpha
        root.hFoil = root.srcFoil
        root.srcBlur = from.holderBlur !== undefined ? from.holderBlur : 0
        root.hBlur = root.srcBlur
        root.hEdge = 0
        root.outline = gap.gapDotsItem.outlineColor
        root.t = 0
    }
    // The first bead is held at full entry from take-off until its own entrance has caught up,
    // so the diamond lands on a bead that is already there.
    property int heldIndex: -1

    onCurIndexChanged: {
        // Moving on normally (the sung line, then its gap) keeps the flight; anything else - a
        // seek, a skip, a new track - ends it where it is.
        if (root.leadIndex >= 0 && root.curIndex !== root.leadIndex && root.curIndex !== root.leadIndex - 1) {
            root.stop()
            root.outIndex = -1
            root.heldIndex = -1
        }
        if (root.heldIndex >= 0 && root.curIndex !== root.heldIndex && root.curIndex !== root.heldIndex - 1)
            root.heldIndex = -1
        if (root.outIndex >= 0 && root.curIndex !== root.outIndex && root.curIndex !== root.outIndex + 1)
            root.outIndex = -1
    }
    onAllowedChanged: {
        if (!root.allowed) {
            root.stop()
            root.outIndex = -1
            root.heldIndex = -1
        }
    }
    // Release the held bead once the interlude's own entrance has it full.
    FrameAnimation {
        running: root.heldIndex >= 0 && !root.flying
        onTriggered: {
            const gap = root.lineAt ? root.lineAt(root.heldIndex) : null
            const f = gap ? gap.gapFrame : null
            if (!f || !f.enter || f.enter[0] >= 0.995 || !gap.isCur)
                root.heldIndex = -1
        }
    }

    FrameAnimation {
        running: root.flying
        onTriggered: {
            const dt = Math.max(0.001, Math.min(0.05, frameTime))
            const gap = root.lineAt ? root.lineAt(root.leadIndex) : null
            if (!gap || !gap.gapDotsItem) {
                root.stop()
                return
            }
            root.t += dt
            const u = Math.min(1, root.t / root.flightDur)
            const e = root.outExpo(u)
            // The bead as the interlude draws it right now: its slot, size, tilt and fill.
            const b = gap.gapDotsItem.beadLook(root.stage, 0)
            const arc = Math.sin(Math.PI * e) * root.px * 0.35
            root.hx = root.srcX + (b.x - root.srcX) * e
            root.hy = root.srcY + (b.y - root.srcY) * e - arc
            root.hSize = root.srcSize + (b.size - root.srcSize) * e
            root.hRot = root.srcRot + (root.fold(b.rot) - root.srcRot) * e
            // It stays the lit diamond most of the way and takes on the bead's own fill and
            // strength (its film 0.22 plus its fill, times the line's fade) only as it lands -
            // before the gap is on, the bead reads unlit, which would grey the flight midway.
            const land = root.smooth((u - 0.6) / 0.4)
            const lit = gap.isCur ? b.lit : 1
            root.hLit = 1 + (lit - 1) * land
            root.hEdge = land
            const beadAlpha = gap.isCur ? (0.22 + 0.70 * b.lit) * gap.holderOpacity : root.srcAlpha
            root.hAlpha = root.srcAlpha + (beadAlpha - root.srcAlpha) * land
            root.hFoil = root.srcFoil + ((0.55 + 0.45 * lit) - root.srcFoil) * land
            root.hBlur = root.srcBlur * (1 - e)
            if (u >= 1)
                root.stop()
        }
    }

    MotionStretch {
        id: standInStretch
        active: root.flying
        px: root.px
        posX: root.hx
        posY: root.hy
        originX: standIn.width / 2
        originY: standIn.height / 2
    }

    MorphIndicator {
        id: standIn
        transform: standInStretch.deform
        visible: root.flying
        theme: root.theme
        size: Math.max(2, Math.round(root.px * 0.3))
        rimLight: true
        foil: root.hFoil
        layer.enabled: root.hBlur > 0.002
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: root.hBlur
            blurMax: 28
        }
        x: Math.round(root.hx - width / 2)
        y: Math.round(root.hy - height / 2)
        scale: root.hSize / Math.max(1, standIn.size)
        rotation: root.hRot
        opacity: root.hAlpha
        // The diamond and the bead both carry the outline; keep it through the flight so the
        // take-off does not expose the white rim light for a frame.
        strokeColor: root.outline
        strokeWidth: 1.5
        fillColor: Qt.rgba(
            standIn.mt.accentMint.r + (1.0 - standIn.mt.accentMint.r) * (1.0 - root.hLit) * 0.9,
            standIn.mt.accentMint.g + (1.0 - standIn.mt.accentMint.g) * (1.0 - root.hLit) * 0.9,
            standIn.mt.accentMint.b + (1.0 - standIn.mt.accentMint.b) * (1.0 - root.hLit) * 0.9,
            1.0)
    }
}
