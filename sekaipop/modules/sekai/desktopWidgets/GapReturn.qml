import QtQuick
import Quickshell
import qs.modules.common

// ===== the interlude's beads become the diamond again =====
// The mirror of GapHandoff. At the end of a gap before a sung line (the diamond jump on), the
// beads still swell and turn to stars - the count-in - but instead of shrinking away the two
// side beads are drawn into the middle one, which settles back to a plain diamond
// (LM.interludeState `gather`). At the end of the exit it leaves the gap line: a stand-in stays
// where it stood while the next line climbs in under it ("ready"), crouches for a moment, and
// 0.45 s before the line starts it jumps onto the line's first word on an arc, braking
// exponentially, landing exactly as the line starts ("go"). That line's diamond is hidden until
// then and stands at full presence from the landing (LyricsLine.returnHide / returnHeld).
// Timed on the song clock, so it lands on the stamp whatever the frame rate does.
Item {
    id: root

    property Item stage: null
    property var lineAt: null
    property int curIndex: -1
    property var lines: []
    property bool allowed: true
    property var theme: null
    property real px: 38
    // The song time the lines are drawn at.
    property real t: 0
    property real flightDur: 0.45
    // The card's centre line, where the next line will stand.
    property real midY: 0
    property real crouchDur: 0.14

    // The gap whose bead left (returnOut) and the line it flies to (returnHide, then returnHeld).
    property int gapIndex: -1
    property int nextIndex: -1
    property int heldIndex: -1
    readonly property bool flying: root.gapIndex >= 0

    property real launchT: 0
    property real landT: 0
    property real srcX: 0
    property real srcY: 0
    property real srcSize: 0
    // Where it waits: over the centre, at the height the diamond rides above a standing line, so
    // the line climbs in under it rather than through it.
    property real readyY: 0
    property real readyX: 0
    // The card's centre column, where a standing line is centred.
    property real midX: 0
    property real beginT: 0
    property color outline: "transparent"

    // Drawn state of the stand-in.
    property real hx: 0
    property real hy: 0
    property real hSize: 0
    property real hRot: 0
    property real hEdge: 1

    anchors.fill: parent

    function outExpo(x) {
        const u = Math.max(0, Math.min(1, x))
        if (u >= 1)
            return 1
        const r = Math.min(1, u / 0.25)
        return (1 - Math.pow(2, -10 * u)) / (1 - Math.pow(2, -10)) * r * r * (3 - 2 * r)
    }
    function smooth(x) {
        const p = Math.max(0, Math.min(1, x))
        return p * p * (3 - 2 * p)
    }
    function fold(a) {
        const r = ((a % 90) + 90) % 90
        return r > 45 ? r - 90 : r
    }
    function look(item) {
        const p = item.mapToItem(root.stage, 0, 0)
        const q = item.mapToItem(root.stage, 100, 0)
        return { k: Math.hypot(q.x - p.x, q.y - p.y) / 100,
                 rot: Math.atan2(q.y - p.y, q.x - p.x) * 180 / Math.PI }
    }
    function blankAt(i) {
        const l = root.lines[i]
        return !!l && String(l.text || "").trim() === ""
    }
    function stop() {
        root.gapIndex = -1
        root.nextIndex = -1
    }
    function release() {
        root.stop()
        root.heldIndex = -1
    }

    // Take the gathered bead off the gap line the frame its exit ends.
    function begin(gi) {
        const gap = root.lineAt ? root.lineAt(gi) : null
        const next = root.lineAt ? root.lineAt(gi + 1) : null
        if (!gap || !next || !gap.gapDotsItem || !gap.gapFrame || !root.stage)
            return
        const b = gap.gapDotsItem.beadLook(root.stage, 1)
        root.srcX = b.x
        root.srcY = b.y
        root.srcSize = b.size
        root.outline = gap.gapDotsItem.outlineColor
        const nextT = root.lines[gi + 1].t
        root.landT = nextT
        // No waiting: it leaves the moment the beads have gathered (the stack starts to climb
        // then) and flies for the whole climb, landing on the stamp.
        root.launchT = root.t
        // Where the first word's diamond will stand once the line is in place (the line is
        // centred on the card and drawn at full size there).
        root.readyX = root.midX + (next.markerStandX - next.holderItem.width / 2)
        root.readyY = root.midY + (next.markerStandY - next.holderItem.height / 2)
        root.beginT = root.t
        root.hx = b.x
        root.hy = b.y
        root.hSize = b.size
        root.hRot = 0
        root.hEdge = 1
        root.gapIndex = gi
        root.nextIndex = gi + 1
        root.heldIndex = gi + 1
    }

    onAllowedChanged: if (!root.allowed) root.release()
    onCurIndexChanged: {
        // The gap, then its line: keep going. Anything else (a seek, a skip, a new track) ends it.
        if (root.gapIndex >= 0 && root.curIndex !== root.gapIndex && root.curIndex !== root.nextIndex)
            root.stop()
        if (root.heldIndex >= 0 && root.curIndex !== root.heldIndex && root.curIndex !== root.heldIndex - 1)
            root.heldIndex = -1
    }

    // Watch the current gap for the end of its exit.
    FrameAnimation {
        running: root.allowed && !root.flying && root.curIndex >= 0
        onTriggered: {
            const i = root.curIndex
            if (!root.blankAt(i) || i + 1 >= root.lines.length || root.blankAt(i + 1))
                return
            const gap = root.lineAt ? root.lineAt(i) : null
            if (!gap || !gap.returnsDiamond || !gap.gapFrame)
                return
            const f = gap.gapFrame
            if (f.exitPhase >= 1 && root.t < root.lines[i + 1].t - 0.2)
                root.begin(i)
        }
    }

    FrameAnimation {
        running: root.flying
        onTriggered: {
            const next = root.lineAt ? root.lineAt(root.nextIndex) : null
            if (!next || !next.markerItem || !next.holderItem) {
                root.release()
                return
            }
            // Where the next line's diamond stands right now (it is held at full presence, so its
            // marker carries no entrance slide or fade scale) and how big and tilted it is drawn.
            const P = next.holderItem.mapToItem(root.stage, next.markerStandX, next.markerStandY)
            const L = root.look(next.markerItem)
            const size = Math.round(next.px * 0.32) * L.k
            const rot = root.fold(L.rot)
            if (root.t < root.launchT) {
                // Ready: it stands where it left the gap; over the last moment it crouches.
                const c = root.smooth((root.t - (root.launchT - root.crouchDur)) / root.crouchDur)
                // It goes straight to the spot over the first word and waits there.
                const rise = root.outExpo((root.t - root.beginT) / Math.max(0.15, Math.min(0.40, root.launchT - root.beginT - 0.02)))
                root.hx = root.srcX + (root.readyX - root.srcX) * rise
                root.hy = root.srcY + (root.readyY - root.srcY) * rise + c * root.px * 0.05
                root.hSize = root.srcSize * (1 - 0.18 * c)
                root.hRot = 0
                root.hEdge = 1
                return
            }
            // Go: onto the first word, braking, landing on the line's stamp.
            const u = Math.min(1, (root.t - root.launchT) / Math.max(0.05, root.landT - root.launchT))
            const e = root.outExpo(u)
            // It rides in with the line, then hops onto the first word: the last 0.30 s are an arch
            // on the clock itself (not the braked progress), so it comes DOWN onto the word with
            // speed exactly on the stamp - the moment the word's landing squash fires (LM.hit).
            const hopDur = Math.min(0.30, (root.landT - root.launchT) * 0.6)
            const hp = Math.max(0, Math.min(1, (root.t - (root.landT - hopDur)) / hopDur))
            const arc = Math.sin(Math.PI * hp) * root.px * 0.42
            root.hx = root.srcX + (P.x - root.srcX) * e
            root.hy = root.srcY + (P.y - root.srcY) * e - arc
            const s0 = root.srcSize
            const spring = Math.sin(Math.PI * Math.min(1, u / 0.45)) * 0.16
            root.hSize = (s0 + (size - s0) * e) * (1 + spring)
            root.hRot = rot * e
            root.hEdge = 1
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
        foil: 1
        x: Math.round(root.hx - width / 2)
        y: Math.round(root.hy - height / 2)
        scale: root.hSize / Math.max(1, standIn.size)
        rotation: root.hRot
        // Both the bead and the line's diamond carry the same outline; keep it for the whole
        // flight instead of fading it out and exposing the white rim light underneath.
        strokeColor: root.outline
        strokeWidth: 1.5
        fillColor: standIn.mt.accentMint
    }
}
