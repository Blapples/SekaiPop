import QtQuick

// ===== squash and stretch for something that flies =====
// Watches a position frame by frame and gives back a transform that stretches the item along the
// way it is moving (up to 1.28x long, narrower across so the area stays the same) and, because the
// stretch rides on an under-damped spring, squashes it for a moment when it stops short - a
// landing presses it flat and it springs back. Slow motion (a hop between two close words) gets
// next to nothing, so only real throws deform.
//
// Use: put `deform` in the item's `transform` list. It is applied in the parent's frame, outside
// the item's own rotation, so a diamond keeps its tilt and is stretched along the screen path.
Item {
    id: root
    visible: false

    property bool active: true
    // The type size the speeds are measured against (px per second scale with it).
    property real px: 38
    // Where the thing is, in a frame that does not move with it (its parent), and how many screen
    // pixels one unit of that frame is (the parent's scale), so speeds are on-screen speeds.
    property real posX: 0
    property real posY: 0
    property real unit: 1
    // The centre of the item being deformed, in its own coordinates.
    property real originX: 0
    property real originY: 0

    // Below `slow` (px a second, in type sizes) nothing stretches; at `fast` it is fully stretched.
    property real slow: 9
    property real fast: 30
    property real maxStretch: 0.28
    property real maxSquash: 0.22

    // The spring: ~5.5 Hz, half damped - one visible squash on a stop and a small rebound.
    property real freq: 5.5
    property real damping: 0.5

    property real s: 0
    property real sv: 0
    property real ang: 0
    property real lastX: 0
    property real lastY: 0
    property bool primed: false
    // How fast it has been going lately (0 .. 1 of `fast`). A throw that brakes smoothly into its
    // spot has no deceleration spike for the spring to answer, and the braked one is all but still
    // well before it is due, so the squash is struck by the owner on the frame it lands (land()),
    // as hard as the throw was.
    property real peak: 0
    function land(k) {
        const w0 = 2 * Math.PI * root.freq
        const amt = Math.max(0, Math.min(1, k === undefined ? Math.max(root.peak, 0.6) : k))
        root.sv -= w0 * root.maxSquash * 2.6 * amt
        root.peak = 0
    }

    // The jelly a beat gives it (jiggle()): a uniform pop `p` and an up-down squash `j` on a
    // livelier spring of their own (7 Hz, a third damped - a squash, a stretch, a little wobble).
    property real p: 0
    property real pv: 0
    property real j: 0
    property real jv: 0
    property real jellyFreq: 7
    property real jellyDamping: 0.32
    // Each hit starts the jelly afresh rather than adding to the wobble still running: on dense
    // drums (sixteenths, a syncopated fill) an added kick lands at whatever phase the last one
    // left, and a kick arriving on the rebound cancelled itself - the beat was swallowed. The new
    // hit also takes most of the old motion out, and is scaled down when it follows the last one
    // closely (full at 0.22 s apart, 45 % at the closest), so a fill reads as a fast pulse
    // instead of a shape that never settles.
    property real clock: 0
    property real lastJiggle: -10
    function jiggle(k) {
        const gap = root.clock - root.lastJiggle
        root.lastJiggle = root.clock
        const amt = Math.max(0, Math.min(1, k)) * Math.max(0.45, Math.min(1, gap / 0.22))
        const w = 2 * Math.PI * root.jellyFreq
        // Out on the hit, and squashed flat at the same instant: it spreads, then springs up tall.
        root.pv = w * 0.34 * amt - root.p * w * 0.5
        root.jv = -w * 0.30 * amt - root.j * w * 0.5
    }

    // Along the motion `1 + s`, across `1 / (1 + s)`.
    readonly property real along: 1 + root.s
    readonly property real across: 1 / Math.max(0.5, 1 + root.s)
    readonly property matrix4x4 matrix: {
        const c = Math.cos(root.ang), n = Math.sin(root.ang)
        const a0 = root.along * c * c + root.across * n * n
        const d0 = root.along * n * n + root.across * c * c
        const b0 = (root.along - root.across) * c * n
        // ...times the jelly: wide/short by j (screen axes), all of it by the pop.
        const jy = 1 + root.j, jx = 1 / Math.max(0.5, jy), pk = 1 + root.p
        const a = a0 * jx * pk, b = b0 * jy * pk
        const d = d0 * jy * pk
        const b2 = b0 * jx * pk
        // (A * J is not symmetric when the axes differ: row 1 is [a0*jx, b0*jy], row 2 [b0*jx, d0*jy].)
        const tx = root.originX - (a * root.originX + b * root.originY)
        const ty = root.originY - (b2 * root.originX + d * root.originY)
        return Qt.matrix4x4(a, b, 0, tx,
                            b2, d, 0, ty,
                            0, 0, 1, 0,
                            0, 0, 0, 1)
    }
    property Matrix4x4 deform: Matrix4x4 { matrix: root.matrix }

    function reset() {
        root.s = 0
        root.sv = 0
        root.primed = false
        root.peak = 0
        root.p = 0
        root.pv = 0
        root.j = 0
        root.jv = 0
    }
    onActiveChanged: if (!root.active) root.reset()

    FrameAnimation {
        running: root.active
        onTriggered: {
            const dt = Math.max(0.001, Math.min(0.05, frameTime))
            root.clock += dt
            const x = root.posX * root.unit, y = root.posY * root.unit
            let target = 0
            if (root.primed) {
                const dx = x - root.lastX, dy = y - root.lastY
                const v = Math.hypot(dx, dy) / dt
                // A teleport (a seek, a layout jump) is not motion.
                if (v > root.px * 160) {
                    root.lastX = x
                    root.lastY = y
                    return
                }
                const lo = root.px * root.slow, hi = root.px * root.fast
                const k = Math.max(0, Math.min(1, (v - lo) / Math.max(1, hi - lo)))
                target = root.maxStretch * k * k * (3 - 2 * k)
                // The direction follows the motion while there is any; at rest it keeps the last
                // one, so the landing squash is across the way it came in.
                // ...and not while it is squashed: the squash is across the way it came in, even if
                // it is already moving off (a hop to the next word).
                if (v > root.px * 2 && root.s >= 0)
                    root.ang = Math.atan2(dy, dx)
                root.peak = Math.max(root.peak * Math.exp(-dt / 0.6), k)
            }
            root.lastX = x
            root.lastY = y
            root.primed = true
            const w = 2 * Math.PI * root.freq
            root.sv += (w * w * (target - root.s) - 2 * root.damping * w * root.sv) * dt
            root.s = Math.max(-root.maxSquash, Math.min(root.maxStretch, root.s + root.sv * dt))
            const wj = 2 * Math.PI * root.jellyFreq
            root.pv += (-wj * wj * root.p - 2 * root.jellyDamping * wj * root.pv) * dt
            root.p = Math.max(-0.2, Math.min(0.4, root.p + root.pv * dt))
            root.jv += (-wj * wj * root.j - 2 * root.jellyDamping * wj * root.jv) * dt
            root.j = Math.max(-0.3, Math.min(0.3, root.j + root.jv * dt))
        }
    }
}
