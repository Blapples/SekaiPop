import QtQuick
import "../../common/functions/LyricsMath.js" as LM

// A settings row's title that performs the setting it names, in place of a line of explanation.
// Still at rest; it plays while the row is hovered (looping) and once right after the switch is
// flipped, so the two states can be compared by flicking it. Each kind uses the lyrics' own curves
// (LyricsMath), so what the title does is what the lyrics will do.
//
//   rise   逐字上浮    on: each character floats up by how long it is "sung", the word drops whole
//                     on the last beat; off: the colour sweep alone
//   jump   菱形跨行跳跃 a diamond crosses the title, then on: arcs back onto the first character as
//                     onto a new line; off: fades out on the last and grows in on the first
//   stand  菱形踩字    on: the diamond stands on each character and hops late; off: it bounces the
//                     whole way, touching down only on each beat
//   climb  换行运动    the title climbs in from below with the stack's curve: the damped spring, or
//                     the cubic ease (`style`)
Item {
    id: root

    property string text: ""
    property string kind: "rise"
    property bool on: true
    property string style: "spring"
    property bool hovered: false
    property color ink: "white"
    property color accent: "#5ef0c8"
    property string fontFamily: ""
    property int pixelSize: 15
    // A preview stage drives `t` itself (frame by frame) instead of the title's own clock.
    property bool manual: false

    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight + 10

    // ---- the clock ----
    // one pass: the beats, then the hand-over (jump) or a short rest; the climb, then a hold
    readonly property real cycle: kind === "climb" ? 1.6 : root.endT + (kind === "jump" ? 0.55 : 0.40)
    property real t: 0
    property bool once: false
    readonly property bool running: hovered || once
    onOnChanged: if (!root.manual && root.ready) { root.t = 0; root.once = true }
    onStyleChanged: if (!root.manual && root.ready) { root.t = 0; root.once = true }
    onHoveredChanged: if (!root.manual && hovered && !once) root.t = 0
    // not on the values it is created with: only a real flip of the switch plays it
    property bool ready: false
    Component.onCompleted: root.ready = true
    FrameAnimation {
        running: root.running && root.visible && !root.manual
        onTriggered: {
            root.t += Math.max(0, Math.min(0.05, frameTime))
            if (root.t >= root.cycle) {
                if (root.once && !root.hovered) { root.once = false; root.t = 0 }
                else { root.once = false; root.t -= root.cycle }
            }
        }
    }
    readonly property bool live: (running || manual) && t > 0

    // ---- the beats: one word each (same tokeniser as the lyrics), the last one held ----
    readonly property var parts: {
        const toks = LM.tokens(root.text)
        return toks.length > 0 ? toks : [{ s: root.text, gap: false }]
    }
    readonly property int n: Math.max(1, root.parts.length)
    readonly property real gapWidth: Math.max(3, Math.round(root.pixelSize * 0.30))
    readonly property real beat0: 0.12
    readonly property var lens: {
        const out = []
        // 菱形踩字 needs beats long enough for standing to show: on a 0.22 s beat a 0.14 s hop is
        // nearly the whole beat, and the two states looked the same.
        const b = root.kind === "stand" ? 0.40 : (root.n > 4 ? 0.17 : 0.22)
        for (let i = 0; i < root.n; i++) out.push(i === root.n - 1 ? 0.36 : b)
        return out
    }
    function startOf(i) {
        let s = root.beat0
        for (let k = 0; k < i; k++) s += root.lens[k]
        return s
    }
    readonly property real endT: root.startOf(root.n)
    // which character is being sung now (-1 before the first)
    readonly property int cur: {
        if (!root.live) return -1
        for (let i = root.n - 1; i >= 0; i--) if (root.t >= root.startOf(i)) return i
        return -1
    }

    // ---- the diamond's hop between characters (jump / stand) ----
    function centre(i) {
        const it = rep.itemAt(Math.max(0, Math.min(root.n - 1, i)))
        return it ? it.x + it.glyphCenter : 0
    }
    readonly property bool hasDiamond: kind === "jump" || kind === "stand"
    // x, lift (0..1) and opacity of the diamond at time t
    readonly property var dia: {
        if (!root.hasDiamond || !root.live) return { x: 0, lift: 0, op: 0, sc: 1 }
        const tt = root.t
        if (tt < root.beat0) return { x: root.centre(0), lift: 0, op: tt / root.beat0, sc: 1 }
        if (tt >= root.endT) {
            // after the last character: the hand-over onto a "new line" (jump), or rest (stand)
            const u = (tt - root.endT) / Math.max(0.01, root.cycle - root.endT)
            if (root.kind !== "jump")
                return { x: root.centre(root.n - 1), lift: 0, op: 1 - LM.smooth(u), sc: 1 }
            if (root.on) {
                const e = 1 - Math.pow(2, -10 * Math.min(1, u * 1.15))
                const x = root.centre(root.n - 1) + (root.centre(0) - root.centre(root.n - 1)) * e
                return { x: x, lift: LM.arch(Math.min(1, u * 1.15)) * 1.6, op: 1, sc: 1 }
            }
            if (u < 0.45) return { x: root.centre(root.n - 1), lift: 0, op: 1 - u / 0.45, sc: 1 - 0.4 * u / 0.45 }
            const g = (u - 0.45) / 0.55
            return { x: root.centre(0), lift: 0, op: LM.smooth(g * 1.6), sc: 0.6 + 0.4 * LM.smooth(g * 1.6) }
        }
        const k = root.cur
        if (k >= root.n - 1) return { x: root.centre(root.n - 1), lift: 0, op: 1, sc: 1 }
        const a = root.startOf(k), b = root.startOf(k + 1)
        // in the air: the whole beat (bounce), or only its last part (stand on the word)
        const standOn = root.kind === "stand" ? root.on : true
        const air = standOn ? Math.min(b - a, 0.14) : (b - a)
        const p = Math.max(0, Math.min(1, (tt - (b - air)) / air))
        const ease = p * p * (3 - 2 * p)
        return { x: root.centre(k) + (root.centre(k + 1) - root.centre(k)) * ease,
                 lift: LM.hopArch(p), op: 1, sc: 1 }
    }

    // ---- the climb (换行运动) ----
    readonly property real climbY: {
        if (root.kind !== "climb" || !root.live) return 0
        const p = Math.min(1, root.t / 0.85)
        const k = root.style === "smooth" ? LM.smooth(p) : LM.climbAdvance(p)
        return (1 - k) * root.pixelSize * 0.9
    }
    readonly property real climbOp: root.kind === "climb" && root.live
        ? Math.min(1, root.t / 0.25) : 1

    Row {
        id: row
        y: 5 + root.climbY
        opacity: root.climbOp
        Repeater {
            id: rep
            model: root.parts
            delegate: Item {
                id: ch
                required property var modelData
                required property int index
                readonly property real glyphCenter: txt.x + txt.implicitWidth / 2
                width: txt.implicitWidth + (modelData.gap ? root.gapWidth : 0)
                height: txt.implicitHeight
                Text {
                    id: txt
                    x: ch.modelData.gap ? root.gapWidth : 0
                    text: ch.modelData.s
                    font.family: root.fontFamily
                    font.pixelSize: root.pixelSize
                    font.weight: Font.DemiBold
                    color: ch.sung ? root.accent : root.ink
                    Behavior on color { ColorAnimation { duration: 90 } }
                }
                // the sweep: a character turns to the accent as it is sung (rise / stand)
                readonly property bool sung: root.live && (root.kind === "rise" || root.kind === "stand")
                    && root.t >= root.startOf(index) && root.t < root.cycle - 0.05
                // rise: up by how long it has been sung, all down together on the last beat
                readonly property real riseY: {
                    if (root.kind !== "rise" || !root.on || !root.live) return 0
                    const s = root.startOf(index)
                    if (root.t < s) return 0
                    const drop = root.endT
                    const held = Math.min(root.t, drop) - s
                    const up = Math.min(1, held / 0.36) * root.pixelSize * 0.30
                    if (root.t < drop) return up
                    const u = Math.min(1, (root.t - drop) / 0.16)
                    return up * (1 - u * u)
                }
                // the squash where the diamond lands (stand / jump) or the word drops (rise)
                readonly property real hit: {
                    if (!root.live) return 0
                    let at = -1
                    if (root.kind === "rise") at = root.endT
                    else if (root.kind === "stand" || root.kind === "jump") at = root.startOf(index)
                    if (root.kind === "jump" && root.on && index === 0 && root.t >= root.endT)
                        at = root.endT + (root.cycle - root.endT) / 1.15
                    if (at < 0 || root.t < at) return 0
                    const u = (root.t - at) / 0.28
                    return u >= 1 ? 0 : Math.cos(u * Math.PI * 1.5) * (1 - u)
                }
                transform: [
                    Translate { y: -ch.riseY },
                    Scale {
                        origin.x: ch.glyphCenter
                        origin.y: ch.height
                        yScale: 1 - 0.10 * ch.hit
                        xScale: 1 + 0.05 * ch.hit
                    }
                ]
            }
        }
    }

    // the diamond
    Rectangle {
        visible: root.hasDiamond && root.dia.op > 0.01
        width: 6
        height: 6
        radius: 1.2
        rotation: 45
        color: root.accent
        opacity: root.dia.op
        scale: root.dia.sc
        x: row.x + root.dia.x - width / 2
        y: row.y - 5 - root.dia.lift * root.pixelSize * 0.45
    }
}
