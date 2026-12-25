import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../common/functions/LyricsMath.js" as LM
import "../../common/functions/LyricsQuality.js" as LQ

// One line of the lyrics, as the lyrics widget draws it. Everything it does is worked out
// from the lyrics clock `t` and how far the line is from the middle of the stack (`d`),
// so it is right wherever the song is: playing, paused, or jumped to somewhere else.
//
//   d       -1 a line ago, 0 the line that is on, +1 the line to come. The line's place,
//           size, tilt and strength all follow from it (LyricsMath.pose), so lines
//           glide into place instead of jumping.
//   words   a line is cut into words (LyricsMath.tokens), each a sticker (LyricsWord.qml).
//           In the last moments before its line starts the words hop up one after another,
//           a little wave running along the line.
//   sung    while it is on, each word is filled with colour as it is sung: the line's time
//           is shared out over the words by their length (a lyrics file only says when a
//           LINE starts, not each word).
//   marker  a small diamond that bounces from word to word, landing on each exactly as it
//           starts; the word it lands on squashes down and a few diamonds fly off. It hops
//           over the words of the tune only: ad libs are skipped.
//   ad libs words in brackets, "(oh oh)", are drawn smaller, raised a little, tilted and in the
//           second accent colour, and they fill when they are sung like any other word.
//   along   a second line at the same moment ("(ooh)" under "hold me") is a small row above
//           the line, filling over the same time, there while the line is on.
//   gap     a line with no words (an intro, an instrumental part) is three diamonds that
//           light up one by one and then shrink away as the singing comes back.
//   takeover  a line can still be being sung when the next one begins (voices that overlap, a
//           quick answer, a line stamped close behind a long one). It is not dropped into the
//           faded "already sung" slot with its words half filled: it is HELD, just above the
//           new line, a little smaller but still strong, and goes on singing there (its
//           colour keeps filling, a small marker keeps hopping). When its last word is done
//           a few diamonds fly off it, and after a moment it lets go and settles into the
//           faded slot. The new line lands with a soft swell, and its own marker hops lower
//           while a line is held above it, so the two do not touch. How much of this a line
//           gets follows from how long it runs on past the next one (LyricsMath.rushOf), so
//           a small overlap is a small change. Like all the rest it is worked out from the
//           lyrics clock, so a pause or a seek leaves it in the right place.
//
// The line is centred on (cx, cy + pose.y).
Item {
    id: line

    // This monitor's theme; LyricsWidget may hand over a local cover-colour theme.
    property var theme: null
    readonly property var mt: theme || Theme.of(QsWindow.window)
    property bool darkMode: false
    // The hard outline around the glyph. It is separate from the shader's white inner lip:
    // dark mode needs this ring darker even when the cover supplied a pale border colour.
    readonly property color outlineColor: darkMode ? Qt.darker(mt.colBorder, 1.35) : mt.colBorder

    property string text: ""
    property real lineStart: 0
    property real lineEnd: 0
    // When the line after this one starts: this one stops being the one on then (a line can finish
    // being sung well before that, and sit there until the next comes).
    property real nextStart: 0
    property real t: 0
    property int index: 0
    property int curIndex: -1
    property bool playing: false
    property real d: 0
    // A line that is only there (a message, not a lyric): no singing, no marker.
    property bool still: false
    // Whole line at once: the line lights up when it starts, and there is no word hop, no
    // squash and no bouncing marker (LyricsService.lineOnly, which is Word by word off).
    property bool lineOnly: false
    // The lyric-search overlay owns this gap's diamonds while it hands off into the song.
    property bool hideGapDots: false
    // No-intro search handoff: the hopping marker starts at the card centre (where the three
    // search diamonds merged) and flies onto its word instead of simply fading in.
    property bool handoffActive: false
    property real handoffP: 0
    // Widget-driven handoff pose in the line's own coordinate space (card/lyricsStack).
    property real handoffCardX: 0
    property real handoffCardY: 0
    property real handoffCardScale: 1
    property real handoffCardRotation: 0
    // The overlay handoff diamond is currently the only marker on screen.
    property bool hideMarker: false
    // The diamond has been handed over (it became an interlude bead or a search bead, drawn
    // elsewhere): it leaves at once instead of fading out over the words.
    property bool handoffOut: false
    // The first interlude bead is held back while the diamond flying into it stands in for it,
    // and held at full entry from then until its own entrance catches up (GapHandoff).
    property real gapLeadShow: 1
    property bool gapLeadHeld: false
    // GapReturn: the gap's gathered bead has left (the stand-in flies it), and on the next line the
    // diamond is not drawn until it lands (returnHide), then stands at full presence at once
    // (returnHeld) instead of growing in.
    property bool returnOut: false
    property bool returnHide: false
    property bool returnHeld: false
    // The diamond takes off for the interlude's first bead (GapHandoff draws the flight).
    signal handToGap()
    readonly property bool gapTaken: marker.handsToGap && line.motT >= marker.exitStart
        && line.motT < marker.leaveT + 0.3
    onGapTakenChanged: if (line.gapTaken) line.handToGap()
    // New lyrics reveal: the rows rise/fade in under the flying handoff diamond. The marker is
    // deliberately not multiplied by this - it is the same physical bead that merged in search.
    property real revealAlpha: 1
    // Word timing from an enhanced lyrics file (LyricsMath.spansFor); empty for most.
    property var marks: []
    property var preparedTokens: null
    property var preparedBgTokens: null
    // A voice that sings along with the line: its words and when it starts.
    property string bgText: ""
    property real bgStart: 0
    property real bgEnd: 0
    // ...and when each of its words is sung, where the source knows (Apple's x-bg, KRC's bg rows).
    property var bgMarks: []
    // The other side of a duet (Apple's ttm:agent): the line is sung by the second voice, so it is
    // tinted with the second accent and so is the marker. No left/right split: the card is centred.
    property bool opposite: false
    readonly property color singerColor: line.opposite ? mt.accentMint : mt.accentCyan
    // The second voice keeps the paint - a flat colour would drop the sticker's whole texture - but
    // its hue window is squashed towards mint: mint -> a mint leaning a little cyan, where the main
    // voice runs the whole cyan -> mint span. Two accents that are merely swapped look identical, so
    // the difference has to be the WIDTH of the window, not the order of the endpoints.
    readonly property color duetTint: Qt.rgba(
        mt.accentMint.r * 0.7 + mt.accentCyan.r * 0.3,
        mt.accentMint.g * 0.7 + mt.accentCyan.g * 0.3,
        mt.accentMint.b * 0.7 + mt.accentCyan.b * 0.3,
        1.0)
    property string transText: ""
    // When the translation line itself starts and ends (LyricsMath.attachTranslation keeps it), so
    // the subtitle fades in and fills on its own clock instead of borrowing the sung line's.
    property real transStart: 0
    property real transEnd: 0
    readonly property bool hasTransText: line.transText !== "" && !line.still && !line.blank
    readonly property bool hasTrans: line.hasTransText && LyricsService.showTranslation
    // The same subtitle entrance the timed playback uses, anchored so a translation that arrives
    // late (provider/machine) still performs that entrance from its first frame instead of using
    // a second, different fade. `transExit` is the reverse when translation is switched off.
    property real transStartT: line.transT0 - 0.1
    property real transExit: 0
    // Paused playback freezes `line.t`; this lets the same timed entrance keep advancing on the
    // wall clock while the song is paused.
    property real transExtra: 0
    property bool transEverShown: false
    property string lastTransText: ""
    // Switching translation off makes the service hand the lines over WITHOUT their translations,
    // so `transText` goes empty in the same frame - and the subtitle and the room it held under
    // the line vanished at once, snapping the lines around it. While it plays its exit, the line
    // keeps drawing the text it had.
    property string exitTransText: ""
    readonly property string shownTransText: line.transText !== "" ? line.transText : line.exitTransText
    readonly property bool shownHasText: line.shownTransText !== "" && !line.still && !line.blank
    // How much the next line takes over this one (0 .. 1, LyricsMath.rushOf: this line is still
    // being sung when the stack climbs away from it), the same for the line before this one,
    // and when that line has been sung by. The defaults mean "no neighbour".
    property real rush: 0
    // ===== the diamond crossing from the line before =====
    // The line before's own item (LyricsWidget hands it over) and when it started: the diamond of
    // this line does not grow in on its first word, it JUMPS there from wherever the line before's
    // diamond is standing, on an arc, and lands exactly as this line starts. `nextSung`: the line
    // after this one has words (it will take this line's diamond the same way).
    property var prevLine: null
    // LyricsWidget.pauseGlide: how far ahead of the clock the MOTION is while a pause coasts to a
    // stop (or a resume picks up). The diamond's hop, jump and fades run on `motT`; the sung colour
    // stays on the clock `t`, so it never runs ahead of the sound.
    property real glide: 0
    readonly property real motT: line.t + line.glide
    property real prevStart: -1
    property bool nextSung: false
    // LyricsService.markerJump: off, the old handover (fade out, grow in on the first word).
    property bool markerJump: true
    // LyricsService.markerStand: off, the old bouncing ball (in the air the whole word; see hopTime).
    property bool markerStand: false
    // How long the crossing takes: 300 ms, or half the time between the two lines when they come
    // quicker than that.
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
    // The jump's length follows the song (LyricsMath.crossDur): its pace, the breath before the
    // next line, the time between the two starts. Both ends compute it from the same numbers - the
    // line before from its own pace and end, this one from the line before's - so the old diamond
    // leaves on exactly the frame the jump starts.
    readonly property real linePace: LM.linePace(line.sp)
    // when its last word is sung: the jump to the next line never leaves before it lands there
    readonly property real lastFrom: {
        for (let i = line.sp.length - 1; i >= 0; i--)
            if (line.sp[i] !== undefined) return line.sp[i].from
        return line.lineStart
    }
    function crossDurFor(fromStart, fromEnd, to, pace, lastFrom) { return LM.crossDur(fromStart, fromEnd, to, pace, lastFrom) }
    readonly property real crossDur: (line.prevStart >= 0 && line.prevLine)
        ? line.crossDurFor(line.prevStart, line.prevEnd, line.lineStart, line.prevLine.linePace, line.prevLine.lastFrom) : 0
    // The line before is still being sung past this one's start (a takeover): it keeps its own
    // diamond, two voices, and this one grows in as it always did.
    readonly property bool prevCarries: LQ.carryMarker && line.prevEnd > line.lineStart + 0.04
    readonly property bool crossOn: line.markerJump && !line.still && !line.blank && !line.lineOnly && !line.handoffActive
        && line.prevLine !== null && line.prevLine !== undefined && !line.prevLine.blank
        && !line.prevCarries && line.crossDur > 0.05
    // 0 .. 1 over the crossing (below 0 before it, above 1 after it).
    readonly property real crossC: line.crossDur > 0 ? (line.motT - (line.lineStart - line.crossDur)) / line.crossDur : 2
    readonly property bool crossing: line.crossOn && line.crossC >= 0 && line.crossC < 1
    // Where this line's diamond stands, for the line after it to jump from (its holder's own
    // coordinates; the next line maps it across, rotation and size included).
    readonly property Item holderItem: holder
    readonly property real markerPosX: marker.posX
    readonly property real markerPosY: marker.posY
    // ...where it STANDS: without the slide it takes while fading out (fadeShift). The line before
    // hands its diamond over by vanishing on the frame the jump starts, and that frame its fade
    // slide jumps to the full 45 px - reading markerPosX there threw the jump's start off by it.
    readonly property real markerStandX: marker.posX - (line.handoffActive || line.crossing ? 0 : marker.fadeShiftX)
    readonly property real markerStandY: marker.posY - (line.handoffActive || line.crossing ? 0 : marker.fadeShiftY)
    // The holder's own look, so the line after can start its jump looking exactly like this
    // line's diamond (size, tilt, fade) and change into its own over the jump.
    readonly property real holderScale: holder.scale
    // The diamond item itself (its origin is the diamond's centre), for mapping it exactly.
    readonly property Item markerItem: marker
    readonly property Item gapDotsItem: gapDots
    readonly property real holderRotation: holder.rotation
    readonly property real holderOpacity: holder.opacity
    property real prevRush: 0
    property real prevEnd: 0
    property real maxW: 680
    property int px: 38
    // Song pace in syllables/second (LyricsMath.songRate). The entrance wave uses it so a fast
    // long line does not get squeezed into the same small phase step as a ballad.
    property real rate: 4.2
    property real cx: 0
    property real cy: 0
    // Bumped when the word row or its cells change size, so the marker re-reads its targets
    // (see `ax`/`bx` in the marker).
    property int layoutTick: 0
    onToksChanged: layoutTick++

    // ===== being taken over / taking over =====
    // `held`: how much of `rush` is in force at this moment: full while this line is sung and
    // a moment after, easing off to 0 as it lets go.
    readonly property real held: (line.rush > 0 && !line.still && !line.blank) ? LM.hold(line.t, line.lineEnd, line.rush) : 0
    // How much the line before still holds above this one (it is what the marker hops lower for).
    readonly property real heldAbove: (line.prevRush > 0 && !line.still) ? LM.hold(line.t, line.prevEnd, line.prevRush) : 0
    // The line before it was still being sung as this one started: how much of a takeover
    // that entry was, for the swell as it lands.
    readonly property real entryRush: (line.still || line.index <= 0) ? 0 : LM.rushOf(LM.overrun(line.prevEnd, line.lineStart))
    // The soft swell as a line that took over lands.
    readonly property real land: (line.isCur && line.entryRush > 0) ? LM.landing(line.t - line.lineStart, line.entryRush) : 0
    readonly property var pose: LM.takeover(line.d, line.held)
    readonly property var toks: line.preparedTokens || LM.tokens(line.text)
    readonly property bool blank: line.toks.length === 0 && !line.still
    readonly property var sp: LM.spansFor(line.toks, line.lineStart, Math.max(0.1, line.lineEnd - line.lineStart), line.marks)
    // Absolute held-note emphasis is valid for every source that supplies real word/syllable ends
    // (Apple/Spicy, KRC, yrc, LyricsPlus, rich-sync), not just Apple. A line-only LRC has no `e`
    // here and keeps the original relative rule.
    readonly property bool exactEnds: !!line.marks && line.marks.some(m => m.e !== undefined)
    // Which words of this line are held (LyricsMath.emphasis). No source marks them, so it is
    // worked out from the timing - and worked out once per line, not per frame: the spans do not
    // rely on the clock, only on where the line starts and ends.
    readonly property var emph: (!LQ.emphasis || line.still || line.blank) ? []
        : LM.emphasis(line.toks, line.sp, line.marks, line.exactEnds)
    // How hard each selected word should lift: Joker (2.04 s) is stronger than and (1.37 s),
    // while a short held word still gets a visible floor. Selection stays in emphasis().
    readonly property var emphStrength: (!LQ.emphasis || line.still || line.blank) ? [] : LM.emphasisStrength(line.toks, line.sp, line.marks)
    // The words the marker hops over (not the ad libs), and their times.
    readonly property var mainIdx: LM.mainIndexes(line.toks)
    readonly property var mainSp: {
        const out = []
        for (let i = 0; i < line.mainIdx.length; i++)
            out.push(line.sp[line.mainIdx[i]])
        return out
    }
    // The voice that sings along.
    readonly property var bgToks: line.bgText !== "" ? (line.preparedBgTokens || LM.tokens(line.bgText)) : []
    // A gap can carry the backing voice that was written on the previous line but sung during the
    // interlude. It belongs on the three diamonds, not above the lyric that has already finished.
    readonly property bool hasBg: line.bgToks.length > 0 && !line.still
    readonly property int bgPx: Math.max(14, Math.round(line.px * 0.5))
    readonly property var bgSp: LM.spansFor(line.bgToks, line.bgStart, Math.max(0.2, Math.max(line.bgEnd, line.lineEnd) - line.bgStart), line.bgMarks)
    readonly property real transT0: (line.transStart > 0 && (!line.transEnd || line.transStart < line.transEnd)) ? line.transStart : line.lineStart
    readonly property real transT1: Math.max(line.transT0 + 0.2, line.transEnd > line.transStart ? line.transEnd : line.lineEnd)
    // A subtitle is not sung: keep the provider's spacing and do not run the sung-line CJK
    // cadence cutter over a Chinese translation.
    readonly property var transToks: line.shownHasText ? LM.subtitleTokens(line.shownTransText) : []
    readonly property var transSp: line.shownHasText
        ? LM.spans(line.transToks, line.transT0, Math.max(0.2, line.transT1 - line.transT0)) : []
    readonly property int transPx: Math.max(14, Math.round(line.px * 0.46))
    readonly property real transAge: Math.max(0, line.t - line.transStartT + line.transExtra)
    // How far the subtitle has come in: a function of the clock alone (no branch on which line is
    // "on"), so it does not jump in the frame the stack rolls over - the old one had it snap to
    // 40% the moment the line became current. Eased, and it starts a shade before its line does.
    readonly property real transIn: !line.shownHasText ? 0
        : line.smooth(line.transAge / 0.42)
    // Whole line at once (Word by word off): how lit the translation is.
    readonly property real transWholeLit: Math.max(0, Math.min(1, line.transAge / 0.18))

    function resetTransStart() {
        if (!line.hasTransText)
            return
        line.transStartT = (line.t > line.transT0 + 0.05)
            ? line.t : line.transT0 - 0.1
        line.transExtra = 0
    }

    Component.onCompleted: {
        line.lastTransText = line.transText
        line.transEverShown = line.hasTrans
        if (line.hasTrans)
            line.resetTransStart()
    }

    onHasTransTextChanged: {
        const was = line.lastTransText !== ""
        const prevText = line.lastTransText
        line.lastTransText = line.transText
        if (!line.hasTransText && was && line.transEverShown && !LyricsService.showTranslation
                && !line.still && !line.blank) {
            line.exitTransText = prevText
            transExitAnim.restart()
            return
        }
        line.exitTransText = ""
        if (!line.hasTransText) {
            line.transExit = 0
            transExitAnim.stop()
            line.transEverShown = false
            return
        }
        // A partial machine-translation batch updates the text while it is already on screen:
        // that is not a new entrance and must not replay the drop/word wave.
        if (was)
            return
        line.transExit = 0
        transExitAnim.stop()
        line.transEverShown = line.hasTrans
        if (line.hasTrans)
            line.resetTransStart()
    }

    onHasTransChanged: {
        if (line.hasTrans) {
            transExitAnim.stop()
            line.exitTransText = ""
            line.transExit = 0
            line.transEverShown = true
            line.resetTransStart()
        } else if (line.transEverShown) {
            transExitAnim.restart()
        }
    }

    NumberAnimation {
        id: transExitAnim
        target: line
        property: "transExit"
        to: 1
        duration: 260
        easing.type: Easing.InCubic
        onFinished: { line.transEverShown = false; line.exitTransText = "" }
    }

    FrameAnimation {
        running: !line.playing && line.hasTrans && line.transAge < 0.9
            && line.t >= line.transT0 - 0.1
        onTriggered: {
            const dt = Math.max(0.001, Math.min(0.05, frameTime))
            line.transExtra += dt
        }
    }
    // Holographic foil: on the line being sung only, riding the beat. The clock drives it, so it
    // stops when the music is paused and stays put on a seek, like everything else here.
    // Foil on the line being sung, faded in as it comes and out again once it is sung: switching
    // it off the moment the stack climbs away (what it did) read as a glitch. A function of the
    // clock alone, like the rest of this file, so a pause or a seek leaves it in the right place.
    // (A steady amount: riding the beat made the ribbon's brightness step with cava instead.)
    // It goes when the line goes: not when the singing of it stops (a line can be sung and then
    // sit there for a while), but when the next one starts and the stack climbs away, or when a
    // line that runs on past the next one has finally been sung.
    // A shade before the next line starts, because the stack is already climbing then (0.65 s of
    // lead): the sheen is gone by the time the line settles into the old slot, not cut off there.
    readonly property real holoOff: Math.max(line.lineEnd, line.nextStart > 0 ? line.nextStart - 0.45 : 0)
    readonly property real holoAmount: (line.still || line.blank) ? 0
        : 0.9 * line.smooth((line.t - (line.lineStart - 0.35)) / 0.35)
          * line.smooth(1 - (line.t - line.holoOff) / 0.8)
    // The marker wears the same film as its line (0..1).
    readonly property real foilK: Math.max(0, Math.min(1, line.holoAmount / 0.9))
    // The lifted shadow keeps a clock of its own, and it starts BEFORE the line does (0.45 s of lead,
    // the same way the foil comes in early) so the sticker has already stopped being a sticker by the
    // time it lands on the stage - it lifts as it climbs in, rather than switching once it is there.
    readonly property real shadowAmount: (line.still || line.blank) ? 0
        : line.smooth((line.t - (line.lineStart - 0.45)) / 0.60)
          * line.smooth(1 - (line.t - line.holoOff) / 1.0)
    // The ribbon's drift, added up from the frames themselves instead of read off the player's
    // clock: a player reports its position a few times a second and stalls and catches up between,
    // so anything that follows it directly jerks. This one cannot.
    property real holoPhase: 0
    // How fast this line is sung, as a multiplier on that drift: a rap line whips the light
    // across, a held ballad line lets it crawl. Tokens a second, with the extremes clamped so it
    // never blurs away or stalls.
    readonly property real flowSpeed: {
        const span = Math.max(0.4, line.lineEnd - line.lineStart)
        const perSec = Math.max(1, line.toks.length) / span
        return Math.max(0.45, Math.min(2.4, perSec / 3.0))
    }
    // A stable but scrambled number per line: the old seed stepped by a constant, so neighbouring
    // lines were a fixed walk apart and the weather still looked related. This mixes the line's
    // place, its first stamp and its text, so no two lines land in the same place at the same
    // point in the cycle.
    readonly property real holoSeed: {
        let h = Math.imul(line.index + 1, 0x9e3779b1) >>> 0
        h = (h ^ Math.imul(Math.round(line.lineStart * 100) + 7, 0x85ebca6b)) >>> 0
        const s = String(line.text)
        for (let i = 0; i < s.length; i++)
            h = Math.imul(h ^ s.charCodeAt(i), 0xc2b2ae35) >>> 0
        h = (h ^ (h >>> 15)) >>> 0
        return (h % 100000) / 1000.0
    }
    // What the music is doing, for the paint: a slow follower of the energy, so a beat kicks the
    // churn and it settles again instead of flickering (cava updates 60 times a second).
    property real holoEnergy: 0

    function followEnergy() {
        // Full-spectrum loudness, not the bass-weighted energy: energy follows the kick drum, and a
        // kick drum makes paint thump. This follows the music, so it breathes.
        const target = Math.max(0, Math.min(1, 0.6 * PcCavaService.loudness + 0.4 * PcCavaService.energy))
        const k = target > line.holoEnergy ? 0.105 : 0.045     // quick enough to see, never a twitch
        return line.holoEnergy + (target - line.holoEnergy) * k
    }

    FrameAnimation {
        running: line.holoAmount > 0 && line.playing
        onTriggered: {
            line.holoEnergy = line.followEnergy()
            // The paint runs faster when the song is loud, and settles back when it is quiet.
            line.holoPhase += frameTime * line.flowSpeed * (0.72 + 0.55 * line.holoEnergy)
        }
    }
    // How much of this line is already sung, 0..1: the ribbon rides it, so the sheen slides
    // along exactly as fast as the singer does.
    //
    // It used to be the plain fraction of the line's TIME, and on a line with a long breath in it
    // that slid the iridescent band over words the singer had not reached yet - on "For the load
    // don't get any lighter" the singer holds after "load" for two seconds and the band was already
    // crossing "don't" by then, which reads as the colour running ahead of the dot. It is measured
    // off the paint front now, which is where the voice actually is.
    readonly property real singProgress: {
        if (line.t <= line.lineStart)
            return 0
        const timeFrac = Math.max(0, Math.min(1,
            (line.t - line.lineStart) / Math.max(0.25, line.lineEnd - line.lineStart)))
        const first = reps.count > 0 ? reps.itemAt(0) : null
        const right = line.textRight()
        if (!first || !(row.implicitWidth > 0) || !(right > first.x + first.gapW + 1))
            return timeFrac
        return Math.max(0, Math.min(1,
            (line.paintFront() - (first.x + first.gapW)) / (right - (first.x + first.gapW))))
    }
    // It comes in as it starts, and stays while the line is on and the one after it. The same
    // clock-only curve as the subtitle (transIn): no branch on which line is "on", so it never
    // jumps in the frame the stack rolls over, and eased at both ends.
    readonly property real bgIn: !line.hasBg ? 0
        : line.smooth((line.t - (line.bgStart - 0.1)) / 0.42)
    readonly property bool isCur: !line.still && line.index === line.curIndex
    // Real interlude timing (entrance, per-bead fill, breath, exit). The search overlay calls
    // the same LM.interludeState for its handoff, so the beads are driven by one set of maths.
    readonly property var gapFrame: line.blank
        ? LM.interludeState(line.t, line.lineStart, line.lineEnd, line.nextStart,
            line.rush, line.rate, line.playing, line.isCur, -1, line.returnsDiamond) : null
    // After this gap the next line is sung and the diamond jump is on: the beads gather into the
    // middle one, which GapReturn flies to the next line's first word.
    readonly property bool returnsDiamond: line.blank && line.markerJump && line.nextSung && !line.lineOnly
    readonly property real gapExitScale: line.gapFrame ? line.gapFrame.exitScale : 1
    // The current word marker's public state for the widget-level handoff diamond. Everything
    // is in card coordinates; the widget spring-chases these values and lands on them.
    readonly property real markerScreenX: line.x
        + (marker.glideX - holder.width / 2) * holder.scale
    readonly property real markerScreenY: line.y
        + (marker.glideY - holder.height / 2) * holder.scale
    // How far the diamond is up in the air right now (holder px, 0 on the ground): the hop's arch,
    // the beat swell and the anticipation. The search's bead flying back in reads it so its own
    // arc gives way while the diamond is mid-hop, instead of stacking a second hump on that one.
    readonly property real markerLiftNow: Math.max(0, (marker.restY + marker.fadeShiftY) - marker.glideY)
    readonly property real markerScreenScale: marker.baseScale * holder.scale
    readonly property real markerScreenRotation: marker.normalRotation
    readonly property real markerScreenBeat: marker.beatPulse
    readonly property real markerScreenPinch: marker.targetPinch
    readonly property real markerScreenOpacity: Math.max(0, Math.min(1, marker.presence))
    readonly property color markerScreenFill: marker.normalFill
    readonly property color markerScreenAccentA: line.opposite ? mt.accentMint : mt.accentCyan
    readonly property color markerScreenAccentB: line.opposite ? line.duetTint : mt.accentMint
    readonly property real markerScreenFoil: line.foilK
    readonly property real markerScreenPaintTime: line.holoPhase
    readonly property real markerScreenPaintSeed: line.holoSeed
    readonly property real markerScreenPaintEnergy: line.holoEnergy
    readonly property real markerScreenSweep: marker.paintSweep
    readonly property real markerScreenSweepAmt: marker.paintSweepAmt
    readonly property real markerScreenPulse: marker.pulseSmooth
    // A line that was taken over: the next one has begun and this one is still being sung.
    readonly property bool carried: !line.still && line.index < line.curIndex && line.t >= line.lineStart && line.t < line.lineEnd
    // Being sung now, on the stage or under the line that took it.
    readonly property bool singing: line.isCur || line.carried
    // The line that is on, the one just before it, and one that is still being sung keep
    // the layer that holds the sung colour.
    readonly property bool litOn: !line.still && (line.index === line.curIndex || line.index === line.curIndex - 1 || line.carried)
    // `kmAny`: the word of the tune the marker is on by the clock alone (the last word once
    // the line has been sung, so the marker that is shrinking away stays where it was).
    // `km`: the same, only while the line is being sung (the fill and the squash of each word
    // come from its own times, ad libs included).
    readonly property int kmAny: LM.wordAt(line.mainSp, line.t)
    readonly property int km: line.singing ? line.kmAny : -1
    readonly property real pad: Math.round(line.px * 0.95)
    readonly property real sidePad: Math.round(line.px * 0.5)
    readonly property real motionPad: Math.round(line.px * 0.4)
    // Line only: how lit the whole line is, a quick fade-in from the moment it starts.
    readonly property real wholeLit: Math.max(0, Math.min(1, (line.t - line.lineStart) / 0.18))
    readonly property real bgWholeLit: Math.max(0, Math.min(1, (line.t - line.bgStart) / 0.18))

    // Dimmed while the music is paused. Eased with the stack settle; 0.70 keeps the paused line
    // readable instead of dropping it into a faint ghost.
    property real dim: line.playing ? 1 : 0.70
    Behavior on dim {
        NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
    }

    x: line.cx
    // A gap is only three dots. Keep that row on the playing line while it finishes its pop;
    // otherwise the stack carries it upward into the old-line slot before the exit is seen.
    //
    // The slot spacing comes from LyricsMath's pose table, which is written for the design size of
    // 38 px. A bigger card scales the type (see LyricsWidget's zoom), so the slots have to scale with
    // it - otherwise a 70 px line is 70 px tall and the 68 px gap that separates it from the one
    // above puts the two on top of each other.
    readonly property real slotK: line.px / 38
    // Room for translations. A line's translation hangs under its words, and the slots were
    // spaced for the words alone, so the current line's translation sat right on top of the next
    // line. `transRoom` is how much of this line's translation is out (0 .. 1: it drops in on its
    // own clock, and goes with the translation toggle). The lines below are pushed down by the
    // translations of the lines above them, as those come out; a line above the current one moves
    // up by its own (drawn smaller there, so 60% of it).
    // Switched off, the room closes WITH the subtitle's exit rather than in the frame the switch
    // flips (it used to read hasTrans alone, so the lines around jumped back with no move), and on
    // an ease that comes to rest, so they settle instead of stopping at full speed.
    readonly property real transRoom: ((line.hasTrans || line.transEverShown) ? line.transIn : 0)
        * (1 - line.smooth(line.transExit))
    readonly property real transGapPx: line.px * 0.38
    readonly property real transShift: {
        const d = line.d
        if (d > 0) {
            const p1 = line.prevLine ? line.prevLine.transRoom : 0
            const p2 = (line.prevLine && line.prevLine.prevLine) ? line.prevLine.prevLine.transRoom : 0
            return line.transGapPx * ((p1 || 0) * Math.min(1, d) + (p2 || 0) * Math.max(0, Math.min(1, d - 1)))
        }
        return line.transGapPx * 0.6 * line.transRoom * Math.max(-2, d)
    }
    y: line.cy + (line.blank && line.isCur ? 0 : line.pose.y * line.slotK + line.transShift)
    width: 0
    height: 0

    // The middle of word `i`, in the line's own coordinates.
    function center(i) {
        const it = reps.itemAt(i)
        // In the HOLDER's coordinates. A cell's x is measured from the lyric row, and the row is
        // centred in the holder rather than sitting at x = 0, so the row's own offset belongs in the
        // answer: the marker, the landing puffs and the sign-off are all children of the holder and
        // would otherwise be drawn at the row's left edge instead of over its words.
        // While the Repeater is still building (a row rebuilt by a far seek or a new track), itemAt
        // is null: fall back to the middle of the row, never to 0 - 0 is the holder's LEFT EDGE,
        // which put the diamond in the air left of the first word until something else forced a
        // re-read of this binding.
        return it ? row.x + it.x + it.gapW + it.fullW / 2 : row.x + row.implicitWidth / 2
    }

    // Where a word ends on screen: the paint stops there.
    function rightEdge(i) {
        const it = reps.itemAt(i)
        return it ? it.x + it.gapW + it.fullW : 0
    }

    // Where the paint front is right now, in the same pixels as the marker: inside the word being
    // sung, or at the right edge of the last word that finished (a breath, or the end of the line).
    function paintFront() {
        let done = -1
        for (let i = 0; i < line.toks.length; i++) {
            const it = reps.itemAt(i)
            const s = line.sp[i]
            if (!it || !s)
                continue
            const left = it.x + it.gapW
            if (line.t >= s.to) {
                done = left + it.fullW
            } else if (line.t > s.from) {
                return left + it.fullW * (line.t - s.from) / Math.max(1e-4, s.to - s.from)
            } else {
                break                       // this word has not started yet: the front is behind it
            }
        }
        if (done >= 0)
            return done
        const first = reps.itemAt(0)
        return first ? first.x + first.gapW : 0
    }

    // The right end of the last word on screen.
    function textRight() {
        return line.toks.length > 0 ? line.rightEdge(line.toks.length - 1) : 0
    }

    // The marker stands on the word being sung and hops to the next one. The hop is SHORT and always
    // ends on the moment that next word starts: standing there the whole word and then crossing the
    // gap is what makes it look attached to the word; stretching the whole crossing over the word
    // and the breath after it is what made it crawl through the air in slow motion.
    readonly property real hopTime: {
        const k = line.kmAny
        if (k < 0 || k >= line.mainSp.length - 1)
            return 0.2
        const a = line.mainSp[k]
        const b = line.mainSp[k + 1]
        if (!a || !b)
            return 0.2
        // The crossing takes exactly as long as THIS word was sung - the old rhythm, unchanged for
        // any word that is followed straight away (there the sung time IS the whole interval). The
        // only thing that changes is a word followed by a breath: instead of dragging the crossing
        // across the silence (the slow-motion crawl), it waits on the word it is on and then crosses
        // at the speed that word was sung, landing on the next one exactly as that one is sung.
        //
        // 2026-12-20: and it is capped. A legato line (every word straight into the next) used to
        // keep the diamond in the air for the whole word, touching the ground only on the stamp
        // frame, so a word was squashed with nothing standing on it. Now it stands on the word and
        // leaves late: at most 0.32 s in the air, about half the interval on quick words, never
        // under 0.14 s (and never longer than the interval itself). It still lands on the stamp.
        const iv = Math.max(0.02, b.from - a.from)
        const sung = (a.to !== undefined && a.to > a.from) ? (a.to - a.from) : Math.max(0.05, iv)
        // 2026-12-20 (later): the range was 0.14-0.32 s, so every interval past 0.7 s hopped the
        // same and the song's pace no longer showed. Now 0.1-0.6 s, 55 % of the interval: quick
        // words snap across, slow ones take their time (and go higher, see hopAirK).
        // 2026-12-20 (root fix): a fixed share of the interval flattened the pace, because the eye
        // reads the rhythm from the flight and every flight was the same share. Now the flight eats
        // the interval and leaves only a short touchdown (20 % of it, 0.05-0.12 s), capped at 0.5 s:
        // quick and medium words bounce almost back to back like the old ball but land on each word,
        // and only long words visibly stand and wait.
        const touch = Math.max(0.05, Math.min(0.12, iv * 0.2))
        const air = Math.max(0.06, Math.min(0.5, iv - touch))
        // markerStand off keeps the old bouncing ball: no cap.
        return Math.max(0.05, line.markerStand ? Math.min(sung, iv, air) : Math.min(sung, iv))
    }
    // How high a hop goes for its time in the air, as a thrown thing does: a quick hop stays low
    // and tight, a long word lifts higher. Kept in a modest 0.58..1.15 range so it never leaves
    // the line's layer. This used to apply only to markerStand; the bouncing ball skipped it and
    // gave every word the same height.
    readonly property real hopAirK: {
        const t = Math.max(0, Math.min(0.65, line.hopTime))
        return 0.58 + 0.57 * Math.sqrt(t / 0.65)
    }
    // The gather before a hop: 0 -> 1 -> 0 over the ANTICIPATION_LEAD before the crossing starts,
    // so the dot sinks a little and springs out of it instead of leaving dead.
    readonly property real anticip: {
        const k = line.kmAny
        if (k < 0 || k >= line.mainSp.length - 1)
            return 0
        const b = line.mainSp[k + 1]
        const h = line.hopTime
        if (!b || !(h > 0))
            return 0
        // As long as it can stand still first: on a quick word the gather shrinks to half the time
        // it stands there, instead of starting under the previous landing's squash.
        const a = line.mainSp[k]
        const stand = a ? (b.from - a.from) - h : 0.12
        const lead = Math.min(0.12, stand * 0.5)
        if (!(lead > 0.03))
            return 0
        const x = (line.motT - (b.from - h - lead)) / lead
        if (!(x > 0) || x >= 1)
            return 0
        return Math.sin(Math.PI * x)
    }
    // 0 while it stands on this word, 1 the moment the next one is sung.
    readonly property real hopP: {
        const k = line.kmAny
        if (k < 0 || k >= line.mainSp.length - 1)
            return 0
        const b = line.mainSp[k + 1]
        if (!b)
            return 0
        const h = line.hopTime
        if (!(h > 0))
            return 1
        return Math.max(0, Math.min(1, (line.motT - (b.from - h)) / h))
    }

    // 0..1 with both ends eased: nothing starts or stops dead on the frame.
    function smooth(x) {
        const p = Math.max(0, Math.min(1, x))
        return p * p * (3 - 2 * p)
    }

    // The diamonds fly off the words of the tune, not the ad libs. A line that is still being
    // sung under the one that took the stage keeps flying them.
    property int puffNext: 0
    onKmChanged: {
        if (!line.lineOnly && line.singing && line.playing && line.km >= 0) {
            // Round-robin over a small pool: with one burst, the next word's fire() restarted it
            // and moved it, so the previous word's specks were cut off mid-flight.
            const p = puffs.count > 0 ? puffs.itemAt(line.puffNext % puffs.count) : null
            line.puffNext = (line.puffNext + 1) % Math.max(1, puffs.count)
            if (p) {
                // taken once per landing, not bound: a live binding to the audio level re-sized every
                // burst's Repeater (and rebuilt its shards) whenever the level stepped, on every line
                p.weight = Math.max(0.15, Math.min(1.0, 0.35 + 0.65 * PcCavaService.energy))
                p.x = line.center(line.mainIdx[line.km])
                p.y = line.pad + line.motionPad + line.px * 0.2
                p.fire()
            }
        }
    }

    // The singing of a line that was taken over has just ended: a few diamonds off its last
    // word, the sign-off, and then it lets go (LyricsMath.hold). Only when it really ends
    // while playing, not when a seek jumps past it.
    readonly property bool done: !line.still && line.t >= line.lineEnd
    onDoneChanged: {
        if (!line.lineOnly && line.done && line.playing && line.rush > 0.25 && line.index < line.curIndex
                && line.t - line.lineEnd < 0.35 && line.mainIdx.length > 0) {
            signoff.x = line.center(line.mainIdx[line.mainIdx.length - 1])
            signoff.y = line.pad + line.motionPad + line.px * 0.2
            signoff.fire()
        }
    }

    Item {
        id: holder

        width: line.blank
            ? Math.max(line.px * 3.4, line.hasBg ? bgRow.width + 2 * line.sidePad : 0)
            // The backing voice can be wider than the lyric it sits over - a long "(oh oh oh)" over
            // a two-word line - and it is centred on the lyric row, so it hangs out both sides. The
            // holder is what the moving stack measures, and what the velocity-blur layer draws into,
            // so it has to hold whichever of the two rows is wider or the ends get cut away.
            : Math.max(1, Math.max(row.implicitWidth,
                                   line.hasBg ? bgRow.width : 0,
                                   line.shownHasText ? transRow.implicitWidth : 0) + 2 * line.sidePad)
        height: line.blank
            ? Math.max(line.px * 1.4, line.hasBg ? bgRow.height + line.px * 0.8 : 0)
            : row.implicitHeight + 2 * (line.pad + line.motionPad)
        x: -width / 2
        y: -height / 2
        transformOrigin: Item.Center
        scale: line.blank && line.isCur ? 1
            : line.pose.scale * (1 + 0.06 * line.land) * LM.fit(row.implicitWidth, line.maxW)
        readonly property real textSeed: {
            var h = 0
            for (var i = 0; i < line.text.length; i++)
                h = (h * 31 + line.text.charCodeAt(i)) & 0xffffff
            return (h % 1000) / 1000
        }
        // Alternate tilt direction by line index parity so consecutive lines tilt in opposite directions
        // line.index % 2 == 0 tilts left (-), odd tilts right (+), with d deciding upper vs lower
        readonly property real paritySign: (line.index % 2 === 0) ? -1 : 1
        readonly property real tiltMag: 2.2 + 1.6 * holder.textSeed
        // Music rhythm sway for upper & lower lines. The old form cut to zero at |d| = 0.1, which
        // made the last approaching frames lose their rotation in one step. The window and the
        // energy both ease now; the current line (d = 0) stays still without a snap.
        property real swayEnergy: 0
        readonly property real swayFade: line.smooth(Math.abs(line.d) / 0.42)
        readonly property real swayAngle: (line.playing && !line.still)
            ? (line.d < 0 ? -1 : 1) * holder.swayEnergy * 0.85 * holder.swayFade : 0
        // The base tilt used to disappear below |d| = 0.05. Smooth it into the centre instead of
        // dropping the last few tenths of a degree on one frame.
        readonly property real tiltAngle: (line.d < 0 ? paritySign : -paritySign)
            * holder.tiltMag * line.smooth(Math.abs(line.d))
        rotation: line.blank && line.isCur ? 0 : holder.tiltAngle + holder.swayAngle
        opacity: line.blank && line.isCur ? 1 : line.pose.opacity * line.dim
        visible: opacity > 0.01

        // Blur tracks measured line velocity and clears when the line settles.
        property real previousD: line.d
        property real dynamicBlur: 0

        FrameAnimation {
            // Same floor as `layer.enabled` below, and for the same reason: if this one stops
            // iterating while the layer is still up, the blur freezes at that value and the layer
            // never comes down - a full-frame FBO left standing on a settled line.
            running: LQ.velocityBlur && line.playing
                && (Math.abs(line.d - Math.round(line.d)) > 0.001 || holder.dynamicBlur > 0.002)
            onTriggered: {
                const dt = Math.max(0.001, frameTime)
                const moving = Math.abs(line.d - holder.previousD) > 0.00001
                const target = moving ? LM.blurTarget(line.d - holder.previousD, dt) : 0
                // Below this the blur is a hundredth of a pixel: MultiEffect still RESAMPLES at
                // that value, and resampling moves each edge a fraction of a pixel - which showed
                // up as a red/green fringe stepping along the glyph for one frame as the blur
                // trailed off (measured: the last two frames of the settle, 14232 px changed and
                // the ink's mean brightness stepped 16/765). A deadband snaps it to a true zero, so
                // the tail is a pass-through instead of an ever-finer resample.
                const next = LM.smoothToward(holder.dynamicBlur, target, dt)
                holder.dynamicBlur = (target <= 0 && next < 0.004) ? 0 : next
                holder.previousD = line.d
            }
        }

        FrameAnimation {
            running: line.playing && !line.still && Math.abs(line.d) > 0.01
            onTriggered: holder.swayEnergy = LM.smoothToward(holder.swayEnergy, PcCavaService.energy,
                                                             Math.max(0.001, frameTime))
        }

        Connections {
            target: line
            function onDChanged() {
                if (!line.playing || !LQ.velocityBlur) {
                    holder.previousD = line.d
                    holder.dynamicBlur = 0
                }
            }
            function onPlayingChanged() {
                holder.previousD = line.d
                if (!line.playing) holder.dynamicBlur = 0
                if (!line.playing) holder.swayEnergy = 0
            }
        }

        // The layer is only dropped once the blur is genuinely nothing (0.002 of a 28 px kernel is
        // a fifth of a pixel). Switching it off while it still carried a visible blur - which is
        // what 0.025 did - made the hand-over frame draw the LAST BLURRED texture and then swap to
        // the crisp one: the whole line went a shade darker for a single frame as it settled into
        // the old slot, which is the "black flick" over the shadow hand-over. Held at zero it is a
        // pass-through, so the swap is invisible.
        // ===== NO sourceRect HERE, EVER =====
        //
        // Two independent reasons, both measured offscreen:
        //
        // 1. It brightens the line. `layer.sourceRect` does not crop the texture - Qt RESAMPLES the
        //    item's geometry onto the rectangle you name. On a plain holder, a rect of the bounds
        //    plus 40 px turned the same 17 588 glyph pixels from 443.75 to 627.24 (+41 %); on the
        //    real lyric row +14 % (ink mean 540 -> 617, glyph alpha 83.6 -> 54.7 while its RGB rose
        //    95 -> 147 - the round trip stops being premultiplied). It only happens when the value
        //    differs from the item's own bounds: rect == bounds is exactly neutral (1.000), any
        //    other rect is not. And it lands on the one frame the layer comes up, which is the
        //    flash that got reported twice as a settle flick.
        //
        // 2. It is not needed any more. The holder's width already covers whichever row is wider
        //    (`bgRow.width + 2*sidePad`), so the backing voice's ends are inside the item bounds to
        //    begin with. The rect was added back when the holder was narrower than the backing row -
        //    it patched the measurement instead of fixing it, and the measurement is fixed now.
        // Depth of field: a line away from the centre is out of focus (Apple's scroll does this
        // too - the next line there has about a tenth of the current line's sharpness). 0 on the
        // line being sung, 0.28 a line away (0.28 * 28 px is ~8 px of blur - at this type size a
        // 2-3 px blur still read as "lowered opacity", not as being out of focus); it sharpens as
        // the row climbs in, so the running velocity blur and it share the one layer (`totalBlur`).
        readonly property real depthBlur: (LQ.depthBlur && !line.blank && !line.still)
            ? 0.28 * Math.min(1, Math.abs(line.d)) : 0
        readonly property real totalBlur: Math.max(holder.dynamicBlur, holder.depthBlur)
        layer.enabled: LQ.velocityBlur && holder.totalBlur > 0.002
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: holder.totalBlur
            blurMax: 28
        }

        Row {
            id: row
            onImplicitWidthChanged: line.layoutTick++
            // The holder may be wider than this row, because a backing voice can hang out past it on
            // both sides. The row is what the line actually is, so it stays centred: the extra width
            // is split evenly. Written as a difference rather than by reading holder.width back into
            // the row's own layout - the row's implicit width is one of the terms the holder is
            // measured from, and a binding that ran both ways between them is what froze the shell.
            x: Math.round((holder.width - row.implicitWidth) / 2)
            y: line.pad + line.motionPad + (1 - line.revealAlpha) * line.px * 0.18
            opacity: line.revealAlpha
            visible: !line.blank
            // New words condense out of a blur rather than fading in: soft and a touch small
            // first, settling into focus (the stack's dissolve is the other half).
            readonly property real condense: 1 - line.revealAlpha
            scale: 1 - 0.035 * row.condense
            layer.enabled: row.condense > 0.004
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: row.condense * row.condense
                blurMax: 40
            }

            Repeater {
                id: reps
                model: line.toks
                onCountChanged: line.layoutTick++

                delegate: Item {
                    id: cell

                    required property var modelData
                    required property int index

                    property alias word: wordItem
                    // An ad lib: smaller, raised, tilted and in the other colour.
                    readonly property bool ad: modelData.adlib === true
                    readonly property real sizeK: cell.ad ? 0.68 : 1
                    readonly property real fullW: Math.round(wordItem.implicitWidth * cell.sizeK)
                    readonly property real gapW: modelData.gap ? Math.round(line.px * 0.3) : 0
                    readonly property var span: line.sp[index]
                    readonly property int charStart: {
                        var n = 0
                        for (var i = 0; i < index; i++) n += line.toks[i].s.length
                        return n
                    }
                    readonly property real sungV: (line.litOn && span !== undefined) ? (line.lineOnly ? line.wholeLit : LM.sungTimed(span, line.t, line.marks, cell.charStart, modelData.s.length)) : 0
                    // The wave before the line starts: adaptive stagger so all words finish the sequence
                    // evenly. Fast songs need a wider phase: the same line-stack climb takes less real
                    // time at a high rate, and without this a fast long line is the stiffest case.
                    readonly property real stagger: LM.entryStagger(line.toks.length, line.rate)
                    readonly property real wave: Math.max(0, Math.min(1,
                        (1 - line.d) * (1 + stagger * (line.toks.length - 1)) - index * stagger))
                    readonly property real lift: (!line.lineOnly && line.d > -0.01 && line.d < 1) ? Math.sin(Math.PI * wave) : 0
                    // The squash of the word the marker has just landed on, scaled to what is being
                    // sung: an ordinary syllable barely moves, a long note gets a real impact, and
                    // the last word of the line the most. Not applied to ad libs - they are not part
                    // of the tune and the marker hops over them.
                    readonly property real hitRaw: (!line.lineOnly && !cell.ad && line.singing && line.playing)
                        ? LM.hit(line.sp, index, line.t, {
                            dur: cell.span ? (cell.span.to - cell.span.from) : 0,
                            held: cell.held,
                            last: line.mainIdx.length > 0 && line.mainIdx[line.mainIdx.length - 1] === index
                        }) : 0
                    // A held note is already being deformed all the way along: the crest lifts each
                    // column of it as it travels. The landing squash answers to the same instant the
                    // wave starts moving, so the two ran on top of each other and the word visibly
                    // twitched. The crest is the more interesting motion of the two and the one that
                    // says something about the music, so it keeps the word: the squash gives way.
                    //
                    // BUT NOT AT THE CREST'S OWN SPEED. emphK climbs over EMPH_RISE = 90 ms, and
                    // gating the squash on it - which is what this did - deleted a full-strength
                    // squash inside two frames: measured on a 1.6 s held word, hitV fell 1.100 ->
                    // 0.073 between t=0 and t=0.08, so the letters were pressed 16 % flat and then
                    // snapped level. That is not a rebound, it is a cancel, and on a word like
                    // "memorize" it is exactly what reads as the deform being wrong.
                    //
                    // The hand-over runs on the SQUASH's own clock instead, over the stretch where
                    // its damped cosine is coming back through level. The press, the spring and the
                    // return all stay visible, and the wave takes the word as it arrives at neutral -
                    // the one moment the two motions agree instead of arguing.
                    readonly property real squashYield: {
                        if (!cell.held || cell.span === undefined)
                            return 0
                        const dur = Math.max(0.22, Math.min(0.42,
                            (cell.span.to - cell.span.from) * 0.30))
                        const y = Math.min(1, Math.max(0, line.t - cell.span.from) / dur)
                        const k = typeof line.emphStrength[index] === "number"
                            ? line.emphStrength[index] : 1
                        // Capped so even a full-strength hold keeps a trace of the press: the wave
                        // is a travelling crest, and a word that lost every trace of the impact
                        // reads as though the marker never landed on it.
                        return Math.min(0.88, y * y * (3 - 2 * y) * k)
                    }
                    readonly property real hitV: hitRaw * (1 - cell.squashYield)
                    readonly property bool isCurrentWord: line.singing && line.km >= 0 && line.mainIdx[line.km] === index
                    readonly property color baseLit: cell.ad ? mt.accentMint : line.singerColor
                    // A held word: it comes up off the wallpaper as it starts, a crest rides the
                    // paint front across it, and it settles back once it is done.
                    readonly property bool held: !cell.ad && line.emph[index] === 1
                    // NOT gated on `line.singing`: that flips false the moment the line stops being the
                    // one on stage, which cut the lift and its crest off mid-way as the row climbed -
                    // a held note rang on, but its sticker snapped flat. emphLift carries its own
                    // envelope (0 before the word, 1 while it is sung, a release after), so a line
                    // that is over, or one that has not been reached, already reads 0 here.
                    readonly property real emphK: (cell.held && !line.lineOnly)
                        ? LM.emphLift(cell.span, line.t)
                          * (typeof line.emphStrength[index] === "number" ? line.emphStrength[index] : 1) : 0
                    // The crest's phase. Inside the word it follows the source's syllable marks, so
                    // one syllable is raised at a time at the speed it is sung; past the end it keeps
                    // going so the wave can leave rather than parking on the last letter.
                    readonly property real emphProg: {
                        if (!cell.held || cell.span === undefined)
                            return 0
                        return LM.emphWave(cell.span, line.t, line.marks,
                                           cell.charStart, cell.modelData.s.length)
                    }

                    // Every sung word that is not held: each character floats up by how long it is
                    // sung, and the word comes down whole on the instant the marker strikes the next
                    // word - its drop and that word's squash are the same beat (LyricsMath.charRise).
                    // Held words keep their own lift and crest.
                    readonly property var riseNext: {
                        if (cell.span === undefined)
                            return null
                        const k = line.mainIdx.indexOf(index)
                        if (k >= 0 && k + 1 < line.mainIdx.length) {
                            const nx = line.sp[line.mainIdx[k + 1]]
                            if (nx !== undefined)
                                return nx
                        }
                        return null
                    }
                    // How long this word takes to come down (quick words fall in proportion), and
                    // whether it hands its height on to the next quick word instead of landing.
                    readonly property real riseDropDur: LM.riseDropDur(cell.span)
                    readonly property bool riseLinked: LM.riseLinked(cell.span, cell.riseNext)
                    readonly property real riseDropT: {
                        if (cell.span === undefined)
                            return 0
                        const nx = cell.riseNext
                        if (nx !== null) {
                            // linked: still settling as the next one lifts, so the run ripples
                            // the settle starts as the next word starts (linked runs overlap by
                            // themselves now that the settle outlasts a quick word)
                            return Math.max(cell.span.to, nx.from)
                        }
                        // the last word: down as the line lets go, but never left floating long
                        return Math.min(Math.max(cell.span.to, line.lineEnd), cell.span.to + 0.45)
                    }
                    readonly property bool riseOn: !line.lineOnly && !cell.ad && !cell.held && line.litOn
                        && cell.span !== undefined && LyricsService.charRise
                    // per character, by sung length; does not depend on the clock
                    readonly property var riseW: cell.span !== undefined
                        ? LM.riseWeights(cell.span, line.marks, cell.charStart, cell.modelData.s.length,
                                         !/[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]/.test(cell.modelData.s))
                        : ({ n: 0, w: [0, 0, 0, 0, 0, 0, 0, 0] })
                    readonly property real risePeak: {
                        let sum = 0
                        for (let i = 0; i < cell.riseW.n; i++) sum += cell.riseW.w[i]
                        return cell.riseW.n > 0 ? sum / cell.riseW.n : 0
                    }
                    readonly property real riseDown: cell.riseOn && line.t > cell.span.from ? LM.riseSettle(line.t, cell.riseDropT) : 0
                    readonly property real riseProg: cell.riseDown > 0
                        ? LM.emphWave(cell.span, line.t, line.marks, cell.charStart, cell.modelData.s.length) : 0
                    readonly property real risePx: line.px * 0.075
                    // the word's own small squash as it lands from the float, on the next word's strike
                    // A held word stands on a base as tall as an ordinary word's float at its highest
                    // (a little taller), comes up with the word's start and goes down WHOLE on the
                    // marker's next strike like every other word; its crest rides on top and keeps its
                    // own exit. The old fixed 1.6 px left a long note lower than its neighbours.
                    readonly property bool heldBaseOn: !line.lineOnly && cell.held && line.litOn
                        && cell.span !== undefined && LyricsService.charRise
                    readonly property real emphBase: {
                        // the float switched off: the held word keeps its old fixed lift on its envelope
                        if (!LyricsService.charRise)
                            return cell.held ? 1.6 * cell.emphK : 0
                        if (!cell.heldBaseOn || line.t <= cell.span.from)
                            return 0
                        const x = Math.min(1, (line.t - cell.span.from) / 0.09)
                        const k = typeof line.emphStrength[index] === "number" ? line.emphStrength[index] : 1
                        return cell.risePx * (1.05 + 0.15 * k) * x * x * (3 - 2 * x)
                            * LM.riseDown(line.t, cell.riseDropT)
                    }
                    // no landing squash for an ordinary word's settle (it read as a stomp); held words keep theirs
                    readonly property real riseLand: cell.riseOn ? 0
                        : (cell.heldBaseOn ? LM.riseLand(line.t, cell.riseDropT, 1.1) : 0)

                    width: gapW + fullW
                    height: wordItem.implicitHeight

                    LyricsWord {
                        id: wordItem
                        theme: line.mt
                        outlineColor: line.outlineColor
                        // (scaled about its bottom middle, so it is moved to sit in its cell)
                        x: cell.gapW - (wordItem.implicitWidth - cell.fullW) / 2
                        y: -line.px * 0.24 * cell.lift + 2 * cell.hitV - (cell.ad ? line.px * 0.1 : 0)
                        text: cell.modelData.s
                        pixelSize: line.px
                        withFill: line.litOn
                        sung: cell.sungV
                        litColor: cell.baseLit
                        // Foil, on the line being sung: this word's slice of the line, so the
                        // ribbon runs across the words as one band.
                        holo: cell.ad ? 0 : line.holoAmount
                        shadowLift: line.shadowAmount
                        holoTime: line.holoPhase
                        holoOffset: (cell.x + cell.gapW) / Math.max(1, row.implicitWidth)
                        holoWidth: cell.fullW / Math.max(1, row.implicitWidth)
                        holoProgress: line.singProgress
                        // the second voice wears the second accent, foil included - over its own
                        // narrow window, so the paint still moves but stays mint
                        holoA: line.opposite ? mt.accentMint : mt.accentCyan
                        holoB: line.opposite ? line.duetTint : mt.accentMint
                        holoSeed: line.holoSeed
                        holoEnergy: line.holoEnergy
                        emphK: cell.emphK
                        emphBase: cell.emphBase
                        emphProg: cell.emphProg
                        riseN: cell.riseDown > 0 ? cell.riseW.n : 0
                        riseA: Qt.vector4d(cell.riseW.w[0], cell.riseW.w[1], cell.riseW.w[2], cell.riseW.w[3])
                        riseB: Qt.vector4d(cell.riseW.w[4], cell.riseW.w[5], cell.riseW.w[6], cell.riseW.w[7])
                        risePx: cell.risePx
                        riseProg: cell.riseProg
                        riseDown: cell.riseDown
                        scale: cell.sizeK * (1 + 0.11 * cell.lift)
                        rotation: cell.ad ? -3 : 0
                        transformOrigin: Item.Bottom

                        transform: Scale {
                            origin.x: wordItem.width / 2
                            origin.y: wordItem.height
                            xScale: 1 + 0.047 * cell.hitV + 0.035 * cell.riseLand
                            yScale: 1 - 0.1 * cell.hitV - 0.075 * cell.riseLand
                        }
                    }
                }
            }
        }

        // ===== the marker's shadow =====
        // The same rig as the letters' shadow: the diamond's own silhouette, blackened, gaussianed,
        // nudged down-right. It sits UNDER the marker the way a glyph's shadow sits under the glyph -
        // same centre, a couple of pixels off - and it is always the marker's own size.
        ContactShadow {
            id: markerShade
            // Out of the blur layer while it jumps in from the line above (see markerTwin).
            parent: line.crossing ? markerTwin : holder
            // Sibling of the marker, not its child: as a child it would inherit the hop's scale and
            // rotation, and a shadow that swells and turns with the object is not a shadow.
            z: -1
            // Shared: MorphIndicator already captures its own Shape for the paint. Reading that one
            // capture instead of building another is the same picture for less work.
            sharedTexture: dot.silhouetteTexture
            Component.onCompleted: dot.silhouetteDemand += 1
            Component.onDestruction: dot.silhouetteDemand -= 1
            // Centre-on-centre with the marker, exactly like the glyph shadow is centre-on-centre with
            // its glyph. The only gap is ContactShadow's own 1.5/2.5 px offset.
            x: Math.round(marker.posX - width / 2)
            y: Math.round(marker.posY - height / 2)
            // HEIGHT is read straight off the diamond's own SIZE, above its resting scale.
            //
            // Driving this from `airK` (hop arch + cava beat swell) looked right but barely ever
            // moved: the arch only has a value for the fraction of a second between two words, and
            // `PcCavaService.energy` is ZERO whenever cava is not running - which is always, unless
            // the bar's visualizer or this widget has asked for the audio tap. Measured here while
            // paused: pulseSmooth = 0.000 for minutes. So the shade was pinned and the diamond could
            // visibly grow with nothing happening underneath it.
            //
            // The scale that IS always right is the one the eye is already following: `baseScale`.
            // Whatever makes the diamond bigger - a hop, a beat, the entrance swell - makes the shade
            // paler, wider and softer, because both are the same number.
            //
            // Mapped across the WHOLE range, not from 1.0. The diamond's smallest is 0.65 (fading in)
            // and its largest is 1.7 (hop on a loud beat); those are the two ends of "lying flat"
            // and "as high as it goes". Starting the ramp at 1.0 left the entire entrance - a diamond
            // growing from 0.65 to 1.0, the most visible growth it ever does - with a pinned shade,
            // which is the reported "放大时投影不变淡不变虚".
            lift: Math.max(0, Math.min(1, (marker.drawScale - 0.65) / 1.05))
            // The shade is the marker's own SIZE at all times - a shrunken diamond must not leave a
            // full-size patch behind it. A sibling inherits none of the marker's scale, so the whole
            // of it is carried here.
            sizeK: marker.drawScale
            // NOT linear in `presence`.
            //
            // presence runs 0 -> 1 as the diamond fades in, and the diamond ALSO grows from 0.65 to
            // 1.0 over that same stretch. Fading the shade in linearly meant that during the growth -
            // when the object is lowest and the shade should be at its darkest - the shade was still
            // mostly transparent, so the small diamond looked like it had no shadow at all. The shade
            // has to reach its full darkness EARLY and leave late: this curve is at ~0.7 by the time
            // presence is half way, and lingers while the diamond is shrinking away.
            opacity: {
                const p = Math.max(0, Math.min(1, marker.presence))
                const ease = 1 - Math.pow(1 - p, 3)
                return Math.max(0, Math.min(1, 0.35 + 0.65 * ease)) * Math.min(1, p * 4)
            }
            // Strength stays at ContactShadow's own default (1.0): the two layers inside already
            // carry the glyph shadow's alphas (1.25 / 0.62), and scaling the whole rig down again at
            // the call site is what kept it a grey haze instead of a shadow.
            visible: marker.visible && (marker.presence > 0.02 || line.handoffActive)
        }

        // ===== the bouncing marker =====
        Item {
            id: marker
            // Out of the blur layer while it jumps in from the line above (see markerTwin).
            parent: line.crossing ? markerTwin : holder
            // An explicit stacking order. Reparenting puts an item at the END of its new parent's
            // children, so after its first jump the diamond came back drawn on top of everything
            // in the line - over the backing voice and the subtitle - while a line that never
            // jumped kept it under them. Above the words, under those two rows, always.
            z: 1

            // (the words' places are only known once the row has been laid out, hence the
            // look at its width)
            readonly property bool laidOut: row.implicitWidth > 0 && reps.count > 0
            // Re-read `ax`/`bx` when the Repeater builds or the row re-lays out. Reading only
            // `itemAt(i)`'s properties gives QML no dependency while that item is still null, so
            // the old 0 (holder's left edge) stuck after a far-seek rebuild.
            readonly property int layoutTick: line.layoutTick
            // ===== it stands on the words =====
            // The dot belongs to the word being sung: it sits on that word's CENTRE for as long as
            // the word lasts and is only briefly in the air between two of them (LyricsLine.hopP,
            // a short crossing that ends exactly as the next word is sung out). Riding the paint
            // instead would keep it in front of the colour all the way, but then it never stands on
            // a word at all - it sits on the seam between them, which reads as crooked.
            readonly property int hereM: Math.max(0, line.kmAny)
            readonly property int thereM: Math.min(marker.hereM + 1, Math.max(0, line.mainIdx.length - 1))
            readonly property int here: line.mainIdx.length > 0 ? line.mainIdx[marker.hereM] : 0
            readonly property int there: line.mainIdx.length > 0 ? line.mainIdx[marker.thereM] : 0
            readonly property real ax: { layoutTick; return laidOut ? line.center(here) : holder.width / 2 }
            readonly property real bx: { layoutTick; return laidOut ? line.center(there) : holder.width / 2 }
            readonly property real arch: line.crossing ? LM.arch(line.crossC) : LM.hopArch(marker.hopP)
            readonly property real hopDistance: Math.abs(marker.bx - marker.ax)
            readonly property real distanceK: LQ.distanceHop ? LM.hopHeight(marker.hopDistance, line.px) : 1
            // How high it bounces: lower under a row that sings along, so it does not cross it,
            // and lower while a line that was taken over is held above this one. Height follows
            // both the time in the air and the gap in both marker modes, so short words do not
            // all hop to the same ceiling.
            readonly property real archK: (line.hasBg ? 0.5 : 0.85) * (1 - 0.5 * line.heldAbove)
                * marker.distanceK * line.hopAirK
            // It grows in when its line starts and shrinks away before the next one does. No state
            // at all (a `Behavior` on it once wrote the property, dropped the binding and left a
            // finished line's diamond standing on its last word): a function of clock values only.
            // One diamond at a time: the line's diamond leaves over the 200 ms BEFORE the next line
            // starts, and the next one grows in from that start, so the old one is gone as the new
            // one appears (they used to cross-fade over the same 300 ms and both stood there).
            // A line still being sung past the next one's start (a takeover, carryMarker) keeps its
            // diamond while it sings and lets it go over 300 ms after its own end: two voices.
            readonly property real leaveT: line.nextStart > 0 ? line.nextStart : line.lineEnd
            readonly property bool carriesOn: LQ.carryMarker && line.lineEnd > marker.leaveT + 0.04
            // The next line takes this diamond over by jumping from it: it is handed over whole, on
            // the frame that jump starts (the next line's diamond is drawn at this one's place then).
            readonly property bool handsOver: line.markerJump && line.nextSung && !marker.carriesOn && line.nextStart > 0
                && line.crossDurFor(line.lineStart, line.lineEnd, line.nextStart, line.linePace, line.lastFrom) > 0.05
            // Before an interlude (the diamond jump on): it becomes the interlude's first bead,
            // lifting off 0.15 s before the gap and flying into it (GapHandoff), no fade.
            readonly property bool handsToGap: line.markerJump && !line.nextSung && line.nextStart > 0
                && !marker.carriesOn && !line.lineOnly && !line.blank && !line.still
            readonly property real exitStart: marker.carriesOn ? line.lineEnd
                : marker.handsOver ? marker.leaveT - line.crossDurFor(line.lineStart, line.lineEnd, line.nextStart, line.linePace, line.lastFrom)
                : marker.handsToGap ? marker.leaveT - 0.15
                : marker.leaveT - 0.2
            readonly property real presence: line.still
                ? 0
                : ((marker.handsOver || marker.handsToGap) && line.motT >= marker.exitStart)
                ? 0
                : (line.returnHeld && line.motT < marker.exitStart)
                ? 1
                : line.crossOn
                ? (line.crossC >= 0 ? 1 : 0)
                : (line.motT < line.lineStart ? 0
                    : line.smooth((line.motT - line.lineStart) / 0.3)
                        * (1 - line.smooth((line.motT - marker.exitStart) / (marker.carriesOn ? 0.3 : 0.2))))

            visible: !line.blank && !line.still && !line.lineOnly && !line.hideMarker
                && !line.handoffOut && !line.returnHide
                && (marker.presence > 0.01 || line.handoffActive)
            // Mostly linear travel with a soft shoulder. A full smoothstep made the bead climb
            // almost straight up, slide sideways in the middle and drop straight down; blending in
            // only a quarter of the smoothstep keeps the ends soft without flattening the arc.
            readonly property real easeHop: {
                const p = marker.hopP
                return 0.75 * p + 0.25 * p * p * (3 - 2 * p)
            }
            // Beat pulse (0 .. 1) from the adaptive low-end transient instead of raw loudness:
            // a loud master no longer pins the halo and the marker's beat scale open for the
            // whole song; only a kick rising above the local bass bed swells it.
            readonly property real beatPulse: (line.playing && (line.singing || marker.presence > 0.01)) ? PcCavaService.beat : 0
            // Smooth kinematic displacement during fade in/out handover:
            // When leaving (presence -> 0), slides gracefully down-right (+45px X, +24px Y);
            // When entering (presence -> 1), glides up-right from the bottom-left (-35px X, +20px Y) into the first word
            readonly property real fadeShiftX: (1 - marker.presence) * (line.motT >= marker.exitStart ? 45 : -35)
            readonly property real fadeShiftY: (1 - marker.presence) * 22
            // Flight from the centre of the card to wherever the hopping marker currently is.
            // The target is read live (the word can change mid-flight); at p=1 every overridden
            // value is exactly the normal marker value, so releasing the handoff has no jump.
            readonly property real handoffX: (line.handoffCardX - line.x)
                / Math.max(0.01, holder.scale) + holder.width / 2
            readonly property real handoffY: (line.handoffCardY - line.y)
                / Math.max(0.01, holder.scale) + holder.height / 2
            // The crossing: from the line before's diamond (mapped into this row live every frame, so
            // the jump leaves from the row as it scrolls) to this line's first word, eased along and
            // lifted on an arch, landing as the line starts. Plain position, no lag: it has to start
            // exactly where the other diamond stood.
            function crossFrom() {
                const pl = line.prevLine
                if (!pl || !pl.holderItem)
                    return Qt.point(marker.targetX, marker.restY)
                return holder.mapFromItem(pl.holderItem, pl.markerStandX, pl.markerStandY)
            }
            // The jump brakes exponentially into its landing; the arc follows the same progress, so
            // the path keeps its shape and only the timing along it changes.
            readonly property real crossU: line.outExpo(line.crossC)
            // A longer throw goes a little higher (as a word hop does), and so does a slower one
            // (0.22 s: 0.9, 0.45 s: 1.1), so the arc keeps its shape against its own speed.
            readonly property real crossLift: !line.crossing ? 1 : LM.hopHeight(marker.ax - marker.crossFrom().x, line.px)
                * (0.9 + 0.2 * Math.max(0, Math.min(1, (line.crossDur - 0.22) / 0.23)))
            readonly property point crossP: {
                if (!line.crossing)
                    return Qt.point(0, 0)
                const f = marker.crossFrom()
                const toX = marker.ax
                const toY = marker.restY
                // The ride brakes; the lift is an arch on the clock (crossC), so it comes DOWN onto
                // the first word with speed on the line's stamp, together with that word's squash.
                return Qt.point(f.x + (toX - f.x) * marker.crossU,
                    f.y + (toY - f.y) * marker.crossU - LM.arch(Math.max(0, Math.min(1, line.crossC))) * line.px * 0.75 * marker.crossLift)
            }
            readonly property real posX: line.handoffActive ? marker.handoffX : (line.crossing ? marker.crossP.x : marker.glideX)
            readonly property real posY: line.handoffActive ? marker.handoffY : (line.crossing ? marker.crossP.y : marker.glideY)
            // While it jumps it starts at the size the line before drew it (rows are at different
            // sizes mid-climb) and grows or shrinks into this row's over the jump; same for the tilt.
            readonly property real crossLook: line.crossing ? 1 - marker.crossU : 0
            readonly property real crossScaleK: (line.crossing && line.prevLine)
                ? 1 + (line.prevLine.holderScale / Math.max(0.01, holder.scale) - 1) * marker.crossLook : 1
            readonly property real drawScale: line.handoffActive
                ? line.handoffCardScale / Math.max(0.01, holder.scale)
                : marker.baseScale * marker.crossScaleK
            readonly property real normalRotation: 90 * (line.crossing ? marker.crossU : marker.easeHop)
            readonly property real drawRotation: line.handoffActive
                ? line.handoffCardRotation
                : marker.normalRotation + ((line.crossing && line.prevLine)
                    ? (line.prevLine.holderRotation - holder.rotation) * marker.crossLook : 0)
            x: marker.posX
            y: marker.posY
            // Squash and stretch: long along a throw (the jump across lines, the flight back from
            // the search), pressed flat for a moment where it stops; hops between close words are
            // too slow to show it (original MotionStretch thresholds).
            transform: markerStretch.deform
            // The jump across lines ends on the line's first word as the line starts, and so does the
            // diamond coming back out of an interlude (GapReturn): that frame is the landing.
            Connections {
                target: line
                function onCrossingChanged() { if (!line.crossing && line.isCur) markerStretch.land(1) }
                function onReturnHideChanged() { if (!line.returnHide) markerStretch.land(0.8) }
            }
            MotionStretch {
                id: markerStretch
                active: marker.visible && !line.still && !line.blank
                px: line.px
                posX: marker.posX
                posY: marker.posY
                unit: holder.scale
                originX: marker.width / 2
                originY: marker.height / 2
            }
            // The diamond is where the hop curve says, on the frame: it used to chase that point
            // with a 75 ms lag, which on quick words left it 40-60% of the way short when the next
            // word started and landed it 160-190 ms late (it floated). The curve is already smooth
            // (eased hop, arch, anticipation), so nothing is lost by drawing it directly. The only
            // things still smoothed are the jumps the curve itself makes - the words moving under
            // it (layout) or the clock jumping to another word (a seek) - which go into `offX/offY`
            // and fade out over the same 75 ms, so the diamond never teleports.
            readonly property real hopP: line.hopP
            readonly property real targetX: marker.ax + (marker.bx - marker.ax) * marker.easeHop + marker.fadeShiftX
            // Everything that lifts it (arch and beat swell), eased under the room above the line
            // (its rest point less a stretched half-diamond) so it never leaves the line's layer.
            readonly property real hopRoom: Math.max(4, line.pad + line.motionPad - line.px * 0.16 - line.px * 0.2 - 2)
            readonly property real hopLift: LM.softCap(LM.hopArch(marker.hopP) * line.px * marker.archK
                + marker.pulseSmooth * line.px * 0.28, marker.hopRoom)
            readonly property real targetY: line.pad + line.motionPad - line.px * 0.16 - marker.hopLift + line.anticip * line.px * 0.095 + marker.fadeShiftY
            // The line the shade sits on: `targetY` with every term that lifts the bead taken out
            // (arch, beat swell, anticipation, and the fade's own slide - a ghost diamond has no
            // ground). The marker item's own origin is its top-left, and these are the CENTRE
            // coordinates, so half a height comes back off before it is used.
            readonly property real restY: line.pad + line.motionPad - line.px * 0.16
            property real offX: 0
            property real offY: 0
            readonly property real glideX: marker.targetX + marker.offX
            readonly property real glideY: marker.targetY + marker.offY
            // What the curve was on the last frame, to tell its own motion from a jump.
            property int lastK: -1
            property real lastAx: 0
            property real lastBx: 0
            property real lastX: 0
            property real lastY: 0
            property bool tracking: false
            // The size follows cava's pulse, and cava is noisy at 60 a second. Run it through a
            // short low pass: the dot and its glow should swell, not twitch.
            property real pulseSmooth: marker.beatPulse
            // The star is struck on the kick and held just long enough for the 220 ms shape morph
            // to finish, then released back to the diamond. Do not feed a continuously decaying
            // target into MorphIndicator: its Behavior on `pinch` restarts on every frame of that
            // decay and never gets a chance to move.
            property bool shapeOn: false
            property real lastBeat: 0
            property real beatClock: 0
            property real lastKickAt: -10
            // The glow's own envelope: light snaps on with the hit (35 ms) and dies away slowly
            // (280 ms), size and brightness on the same curve, so it reads as a flash of light
            // instead of a shape that blinks on at a threshold.
            property real glowEnv: 0
            Timer {
                id: shapeHold
                interval: 250
                onTriggered: marker.shapeOn = false
            }
            FrameAnimation {
                // The marker keeps gliding even while hidden for the handoff, so the flying
                // overlay has a live target and the landing has an exact pose to match.
                running: (marker.presence > 0.01 || line.hideMarker || line.handoffActive)
                    && !line.blank && !line.still
                onRunningChanged: if (!running) { marker.tracking = false; marker.offX = 0; marker.offY = 0 }
                onTriggered: {
                    const tx = marker.targetX
                    const ty = marker.targetY
                    let tau = 0.04
                    if (marker.tracking) {
                        const sameWord = marker.hereM === marker.lastK
                        const jumped = sameWord
                            ? (Math.abs(marker.ax - marker.lastAx) > 0.5 || Math.abs(marker.bx - marker.lastBx) > 0.5)
                            : marker.hereM !== marker.lastK + 1
                        if (jumped)
                            tau = 0.075
                        else if (!LyricsService.hopLowPass)
                            tau = 0.0001
                        else if (marker.hopP > 0.82)
                            tau = 0.015
                        // Smooth the whole local motion against the curve, not only a jump:
                        // a first-order low pass over the error from the last drawn position.
                        marker.offX = marker.lastX - tx
                        marker.offY = marker.lastY - ty
                    } else {
                        marker.offX = 0
                        marker.offY = 0
                    }
                    const k = tau <= 0.0002 ? 1 : 1 - Math.exp(-frameTime / tau)
                    marker.offX *= 1 - k
                    marker.offY *= 1 - k
                    if (Math.abs(marker.offX) < 0.05) marker.offX = 0
                    if (Math.abs(marker.offY) < 0.05) marker.offY = 0
                    marker.lastK = marker.hereM
                    marker.lastAx = marker.ax
                    marker.lastBx = marker.bx
                    marker.lastX = tx + marker.offX
                    marker.lastY = ty + marker.offY
                    marker.tracking = true
                    marker.pulseSmooth += (marker.beatPulse - marker.pulseSmooth) * (1 - Math.exp(-frameTime / 0.10))
                    {
                        const g = marker.beatPulse
                        const tau = g > marker.glowEnv ? 0.035 : 0.28
                        marker.glowEnv += (g - marker.glowEnv) * (1 - Math.exp(-frameTime / tau))
                        if (marker.glowEnv < 0.002) marker.glowEnv = 0
                    }

                    const dt = Math.max(0.0005, Math.min(0.05, frameTime))
                    marker.beatClock += dt
                    const bp = marker.beatPulse
                    if (marker.starOn && bp >= 0.25 && bp - marker.lastBeat >= 0.06
                            && marker.beatClock - marker.lastKickAt >= 0.07) {
                        marker.lastKickAt = marker.beatClock
                        marker.shapeOn = true
                        shapeHold.restart()
                        // ...and the kick shakes it like jelly: it pops out flat, springs up tall,
                        // wobbles back (MotionStretch.jiggle), as hard as the kick.
                        markerStretch.jiggle(0.55 + 0.45 * Math.min(1, bp))
                    }
                    marker.lastBeat = bp
                }
            }
            opacity: line.handoffActive ? 1.0 : Math.max(0, Math.min(1, marker.presence))
            // Base uniform scale
            // The dot's own swell is the smaller half of the beat now: it was reading as a fat bead.
            readonly property real baseScale: (1 + 0.28 * arch + 0.45 * marker.pulseSmooth) * (0.65 + 0.35 * marker.presence)
            scale: marker.drawScale
            // The two parts of `baseScale`, kept apart because they mean different things.
            //
            //   airK  - how far the bead is OFF THE PAPER: the hop's arch and the beat's swell. This
            //           is real height, and the only thing that may drive the shade.
            //   popK  - how far the bead has GROWN IN with its line, 0.65 -> 1.0 over its presence
            //           fade. That is not height, it is the diamond arriving; the shade must follow it
            //           in SIZE (or the two disagree) but must not read it as lift.
            //
            // Feeding `baseScale` straight into `lift` was the bug: while popK is below 1, baseScale
            // is below 1, `(baseScale - 1)` is negative and `clamp(..., 0, 1)` pinned the shade to
            // "flat on the paper" - so the diamond visibly grew and the shade did not change at all.
            readonly property real airK: 0.28 * arch + 0.45 * marker.pulseSmooth
            readonly property real popK: 0.65 + 0.35 * marker.presence
            // The gloss stripe the words wear: one run across the face each time the dot swells on
            // a beat, so the swell has something to show on it. Triggered on the way up only, so a
            // long loud note does not turn into a strobe.
            property real paintSweep: 1
            property real paintSweepAmt: 0
            property bool hot: false
            NumberAnimation {
                id: sweepRun
                target: marker
                property: "paintSweep"
                from: 0
                to: 1
                duration: 420
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                id: sweepShow
                target: marker
                property: "paintSweepAmt"
                from: 1.0
                to: 0
                duration: 520
                easing.type: Easing.InQuad
            }
            onBeatPulseChanged: {
                const hot = marker.beatPulse > 0.15
                if (hot && !marker.hot) {
                    sweepRun.restart()
                    sweepShow.restart()
                }
                marker.hot = hot
            }

            // A full half-turn per hop, at a fast line's pace, was half the dizziness: 90 deg and
            // the glide below are enough to read as a hop.
            rotation: marker.drawRotation

            // Dynamic Acoustic Climax Tracker (Fast attack 120ms, smooth decay 320ms, ZERO latch deadlock!):
            property real climaxLevel: (line.playing && line.singing) ? PcCavaService.loudness : 0
            Behavior on climaxLevel {
                NumberAnimation {
                    duration: PcCavaService.loudness > marker.climaxLevel ? 120 : 320
                    easing.type: Easing.OutCubic
                }
            }

            // The star is a latch with hysteresis, not a line the level can sit on. It used to be
            // "loudness >= 0.60 ? star : diamond", so a voice riding right on 0.60 while the marker
            // was in the air flickered between the two shapes - quick and ugly. Now it goes in at
            // 0.60, stays in for at least half a second, and comes back out once the level has sat
            // under 0.55 for a moment (still loud does not count as "the climax is over").
            property bool starOn: false
            property bool starHeld: false
            Timer {
                id: starHold
                interval: 520
                onTriggered: {
                    marker.starHeld = false
                    if (marker.starOn && marker.climaxLevel < 0.55 && !starRelease.running)
                        starRelease.start()
                }
            }
            Timer {
                id: starRelease
                interval: 260
                onTriggered: if (!marker.starHeld) marker.starOn = false
            }
            onClimaxLevelChanged: {
                if (marker.climaxLevel >= 0.60) {
                    if (!marker.starOn) {
                        marker.starOn = true
                        marker.starHeld = true
                        starHold.restart()
                    }
                    starRelease.stop()
                } else if (marker.climaxLevel >= 0.55) {
                    // Still a climax, just under the entry line: cancel the countdown.
                    starRelease.stop()
                } else if (marker.starOn && !starRelease.running) {
                    // Start the countdown ONCE. This used to call restart() on every frame, and a
                    // countdown that is reset on every update never runs out - which is why a line
                    // that had been a star stayed one for the rest of the song.
                    starRelease.start()
                }
            }
            // The shape morph is locked to the beat: `starOn` only says the song is in a climax;
            // the concave star itself is struck by a kick and settles back to the diamond.
            readonly property real targetPinch: (line.playing && marker.starOn && marker.shapeOn)
                ? 0.28 : 0.00

            readonly property color normalFill: Qt.rgba(
                mt.accentMint.r + (mt.accentCyan.r - mt.accentMint.r) * Math.max(0, Math.min(1, marker.beatPulse * 1.35)),
                mt.accentMint.g + (mt.accentCyan.g - mt.accentMint.g) * Math.max(0, Math.min(1, marker.beatPulse * 1.35)),
                mt.accentMint.b + (mt.accentCyan.b - mt.accentMint.b) * Math.max(0, Math.min(1, marker.beatPulse * 1.35)),
                1.0
            )
            readonly property color handoffFill: Qt.rgba(
                marker.normalFill.r + (mt.accentMint.r - marker.normalFill.r) * (1 - marker.handoffEase),
                marker.normalFill.g + (mt.accentMint.g - marker.normalFill.g) * (1 - marker.handoffEase),
                marker.normalFill.b + (mt.accentMint.b - marker.normalFill.b) * (1 - marker.handoffEase),
                1.0
            )

            // 2026-12-20: the beat lives on the sticker itself now (its rim catches light and the
            // paint brightens, see dot.paintPulse). Around it only the light's counterpart of the
            // shadow: the same flat sticker world, no floor - the diamond's own silhouette, blurred,
            // centre on centre, softer as it rises (as markerShade is). A floor-perspective pool of
            // light under it did not match the shadows and was removed.
            Item {
                id: halo
                readonly property color ca: line.opposite ? mt.accentMint : mt.accentCyan
                readonly property color core: Qt.rgba(ca.r + (1 - ca.r) * 0.1, ca.g + (1 - ca.g) * 0.1, ca.b + (1 - ca.b) * 0.1, 1)
                readonly property real peak: Math.max(0, Math.min(1, (marker.glowEnv - 0.08) / 0.5))
                anchors.centerIn: parent
                // Sized off dot's own box (not dot.size) and grown by scale, so both shapes share one
                // centre exactly: MorphIndicator rounds its box up, and a second, larger size rounded
                // differently left the glow half a pixel down-right of the diamond.
                width: dot.width * 3
                height: dot.height * 3
                opacity: halo.peak * 0.5 * marker.presence
                visible: opacity > 0.004
                layer.enabled: visible
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 0.5 + 0.35 * Math.max(0, Math.min(1, (marker.drawScale - 0.65) / 1.05))
                    blurMax: Math.max(8, Math.round(dot.size * 0.8))
                    autoPaddingEnabled: true
                }
                MorphIndicator {
                    theme: line.mt
                    anchors.centerIn: parent
                    targetPinch: marker.targetPinch
                    size: dot.size
                    scale: 1.15 + 0.2 * halo.peak
                    fillColor: halo.core
                    strokeColor: "transparent"
                    strokeWidth: 0
                }
            }

            MorphIndicator {
                id: dot
                theme: line.mt
                anchors.centerIn: parent
                targetPinch: marker.targetPinch
                // The rim light belongs to the solid diamond only (see MorphIndicator.rimLight).
                rimLight: true
                foil: line.foilK
                slide: (line.holoPhase * 0.16) % 1.0
                // The marker wears the singer's accent: a duet line sits on mint, over the same
                // narrow window the words use, so the change of voice is visible where the eye
                // already is (the hopping diamond) without going flat.
                accentA: line.opposite ? mt.accentMint : mt.accentCyan
                accentB: line.opposite ? line.duetTint : mt.accentMint
                paintTime: line.holoPhase
                paintSeed: line.holoSeed
                paintEnergy: line.holoEnergy
                paintSpin: marker.rotation
                paintSweep: marker.paintSweep
                paintSweepAmt: marker.paintSweepAmt
                // fast on, slow off: the beat flashes on the sticker like light, then fades
                paintPulse: Math.max(marker.pulseSmooth, marker.glowEnv)
                size: Math.round(line.px * 0.32)
                fillColor: marker.normalFill
                strokeColor: line.outlineColor
                strokeWidth: 1.5
            }
        }

        Repeater {
            id: puffs
            // Only lines near the stage hold a pool (the one before keeps its specks in flight);
            // every line of the song carrying three bursts of shaders was dead weight.
            model: (line.index >= line.curIndex - 1 && line.index <= line.curIndex + 1) ? 3 : 0
            Burst {
                theme: line.mt
                // Soft beads, not crystals: they land under the sticker and sit in that soft shadow, and
                // a hard faceted diamond there read as a piece of a different material.
                kind: "dot"
                sparkle: true
                tintA: line.opposite ? line.mt.accentMint : line.mt.accentCyan
                tintB: line.opposite ? line.duetTint : line.mt.accentMint
                radius: line.px * 1.15
                // A few small specks, not a shower. This fires on every word of every line, so a full
                // count of wide beads was a lot of blurred quads on screen at once - and at the old size
                // each one read as a bubble rather than as dust.
                density: 0.45
                size: Math.max(4, Math.round(line.px * 0.13))
                // Landing weight: set at each landing from the audio level (see onKmChanged)
                weight: 0.5
            }
        }

        // The sign-off of a line that was taken over (see `done` above).
        Burst {
            id: signoff
            theme: line.mt
            kind: "dot"
            sparkle: true
            tintA: line.opposite ? line.mt.accentMint : line.mt.accentCyan
            tintB: line.opposite ? line.duetTint : line.mt.accentMint
            radius: line.px * 1.15
            density: 0.45
            size: Math.max(4, Math.round(line.px * 0.14))
            weight: 0.8
        }

        // ===== a voice that sings along =====
        // A small row just above the words, filling over the same time. Ad libs are drawn the
        // same way inside the line; this is for a whole second line at the same moment.
        Row {
            id: bgRow
            z: 2   // over the diamond, whatever it has been parented to (see marker.z)
            // A backing vocal written on the interlude belongs to the three-diamond exit too.
            // Keep it out of the faded slot once the gap leaves, and borrow the dots' exit clock
            // while it is still on stage. A small share of the swell and the same collapse makes
            // the words leave with the beads instead of hanging there after them.
            readonly property bool gapExiting: line.blank && line.isCur
            readonly property real gapExitScale: gapExiting ? 0.65 + 0.35 * line.gapExitScale : 1
            // The translation drops out of the sung row; the backing voice comes up from behind
            // it. Overshoot on the way in keeps the two from reading as the same slide mirrored.
            readonly property real riseIn: {
                const u = Math.max(0, Math.min(1, (line.t - (line.bgStart - 0.1)) / 0.58))
                const c1 = 1.70158
                const c3 = c1 + 1
                const eased = 1 + c3 * Math.pow(u - 1, 3) + c1 * Math.pow(u - 1, 2)
                return 1 - eased
            }
            readonly property real risePx: Math.max(14, Math.round(line.px * 0.36))
            visible: line.hasBg && line.bgIn > 0.002 && (!line.blank || line.isCur)
            opacity: (gapExiting ? Math.max(0, Math.min(1, line.gapExitScale)) : 1) * line.revealAlpha
            readonly property real condense: 1 - line.revealAlpha
            layer.enabled: bgRow.condense > 0.004
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: bgRow.condense * bgRow.condense
                blurMax: 32
            }
            spacing: Math.round(line.bgPx * 0.3)
            x: line.blank
                ? Math.round((holder.width - bgRow.width) / 2)
                // Centred on the SUNG ROW's centre, not on a box that happens to start at the same
                // place: when the backing voice is the wider of the two, centring it on the lyric
                // row's width put its left end outside the card.
                // + row.x: this row is a sibling of the lyric row inside the holder, and the lyric
                // row is centred rather than at x = 0, so its own offset has to be added or the
                // backing voice sits half a holder to the left of the line it belongs to.
                : Math.round(row.x + (row.implicitWidth - bgRow.width) / 2)
            // Rounded only where it settles; the slide itself stays sub-pixel so it does not step.
            // Its bottom edge sits a third of a line-height below the top of the sung row's own box,
            // so the small row's INK lands just above the big letters. The old form measured from
            // `pad` instead - a number tuned before there was any bg row to look at - and left the
            // row floating in the air above the line, where it read as part of the line above.
            // Over a gap it sits above the three diamonds; on a sung line it stays tucked above the
            // lyric. The interlude row appears at its own measured start, not when the old line did.
            y: (line.blank
                ? Math.round((holder.height - bgRow.height) / 2 - line.px * 0.45)
                : Math.round(row.y + line.px * 0.30 - bgRow.height))
                + bgRow.riseIn * bgRow.risePx
            transform: Scale {
                origin.x: bgRow.width / 2
                origin.y: bgRow.height
                xScale: (0.965 + 0.035 * line.bgIn) * bgRow.gapExitScale
                yScale: (0.965 + 0.035 * line.bgIn) * bgRow.gapExitScale
            }

            Repeater {
                model: line.bgToks

                delegate: LyricsWord {
                    id: bgWord
                    theme: line.mt
                    outlineColor: line.outlineColor

                    required property var modelData
                    required property int index

                    text: bgWord.modelData.s
                    pixelSize: line.bgPx
                    withFill: true
                    litColor: mt.accentMint
                    // One word a moment after the one before it, rising up from behind the row.
                    readonly property real appear: line.smooth((line.t - (line.bgStart - 0.1) - Math.min(index * 0.045, 0.30)) / 0.48)
                    opacity: appear
                    transform: Translate { y: (1 - appear) * 10 }
                    sung: line.lineOnly ? line.bgWholeLit : (line.bgSp[bgWord.index] ? LM.sung(line.bgSp[bgWord.index], line.t) : 0)
                }
            }
        }

        // ===== bilingual translated subtitle =====
        // The same shape as the voice that sings along (bgRow), under the line instead of over
        // it: a plain Row of words, faded in by its own clock and filled as it is sung.
        Row {
            id: transRow
            z: 2   // over the diamond, whatever it has been parented to (see marker.z)
            visible: line.shownHasText && ((line.hasTrans && line.transIn > 0.002)
                || (!line.hasTrans && line.transEverShown && line.transExit < 0.999))
            // The fade-in itself is per word (below); this is only how much a line that is no
            // longer the one on is dimmed. It follows the line's position (`d`) rather than
            // snapping when the current line flips: beside the centre it is full, a line away it
            // is 0.62, in between it follows the climb - so the incoming row brightens as it
            // rises and the outgoing one dims as it leaves, like the rest of the pose.
            readonly property real nearness: Math.max(0, Math.min(1, 1 - Math.abs(line.d)))
            // A quiet second layer under the sung line: dimmer than the lyric (0.64 at the centre,
            // 0.44 off it) and softly out of focus - Apple's subtitle measures ~64 % brightness
            // and ~60 % of the lyric's sharpness. No karaoke sweep here: the subtitle's timing is
            // the line's, not the singer's, so a sweep would only draw attention to the drift.
            opacity: (0.52 + 0.12 * nearness) * line.revealAlpha * (1 - line.transExit)
            layer.enabled: true
            // Its resting softness, plus a heavy blur while it condenses in (transIn, revealAlpha)
            // or dissolves away (transExit) - no plain fades.
            readonly property real veil: Math.max((1 - line.transIn) * (1 - line.transIn),
                (1 - line.revealAlpha) * (1 - line.revealAlpha),
                1 - (1 - line.transExit) * (1 - line.transExit))
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: Math.min(1, (0.12 + 0.13 * (1 - transRow.nearness)) * 10 / 32 + transRow.veil)
                blurMax: 32
            }
            spacing: Math.round(line.transPx * 0.3)
            x: Math.round(row.x + (row.implicitWidth - transRow.width) / 2)
            // A long subtitle must not run past the card (or past the holder's blur layer):
            // shrink it as a whole rather than letting the two ends get cut away.
            readonly property real fitK: LM.fit(transRow.width, line.maxW - 16)
            // Tucked close under the sung line, and it comes in from ABOVE (the voice above
            // comes in from below), so the two never move the same way.
            // Rounded only where it settles: rounding every frame of the slide makes it step.
            readonly property real transDropIn: {
                const u = Math.max(0, Math.min(1, line.transAge / 0.58))
                const c1 = 1.70158
                const c3 = c1 + 1
                const eased = 1 + c3 * Math.pow(u - 1, 3) + c1 * Math.pow(u - 1, 2)
                return 1 - eased
            }
            // A real drop, not a five-pixel nudge: the subtitle starts behind the sung row and
            // falls into its slot with a small overshoot at the end.
            readonly property real transDropPx: Math.max(16, Math.round(line.px * 0.46))
            y: Math.round(row.y + row.height - line.px * 0.22) - transDropIn * transDropPx
                - line.transExit * Math.min(14, transDropPx * 0.45)
            transform: Scale {
                origin.x: transRow.width / 2
                origin.y: 0
                xScale: (0.965 + 0.035 * line.transIn) * (1 - 0.025 * line.transExit) * transRow.fitK
                yScale: (0.965 + 0.035 * line.transIn) * (1 - 0.025 * line.transExit) * transRow.fitK
            }

            Repeater {
                model: line.transToks

                delegate: LyricsWord {
                    id: transWord
                    theme: line.mt
                    outlineColor: line.outlineColor
                    required property var modelData
                    required property int index
                    text: transWord.modelData.s
                    pixelSize: line.transPx
                    fillColor: "#FFFFFF"
                    // No karaoke fill on the subtitle (see the row above): plain white, dimmed by
                    // the row's opacity.
                    withFill: false
                    // A word a moment after the one before it, rising a little as it comes: the
                    // whole line does not blink in as one slab.
                    readonly property real appear: line.smooth((line.transAge - Math.min(index * 0.045, 0.30)) / 0.48)
                    opacity: appear
                    transform: Translate { y: (1 - appear) * -12 }
                    sung: line.lineOnly ? line.transWholeLit
                        : (line.transSp[transWord.index] ? LM.sung(line.transSp[transWord.index], line.t) : 0)
                }
            }
        }

        // ===== a gap in the singing =====
        // The same InterludeDots the search overlay uses: one component, one look, one timing.
        InterludeDots {
            id: gapDots
            // Once the next line takes over, the interlude is finished: its beads have already
            // shrunk over the last half second, so keep the whole row out of the faded slot.
            visible: line.blank && line.isCur && !line.hideGapDots
            anchors.centerIn: parent
            theme: line.mt
            px: line.px
            outlineColor: line.outlineColor
            shapeA: mt.accentMint
            shapeB: line.opposite ? line.duetTint : mt.accentCyan
            flashA: line.opposite ? mt.accentMint : mt.accentCyan
            flashB: line.opposite ? line.duetTint : mt.accentMint
            seed: line.holoSeed
            playing: line.playing
            paintClock: line.t
            enterK: !line.gapFrame ? [0, 0, 0]
                : line.gapLeadHeld ? [1, line.gapFrame.enter[1], line.gapFrame.enter[2]]
                : line.gapFrame.enter
            fillK: line.gapFrame ? line.gapFrame.fill : [0, 0, 0]
            groupScale: line.gapFrame ? line.gapFrame.groupScale : 1
            exitPhase: line.gapFrame ? line.gapFrame.exitPhase : 0
            gatherK: line.gapFrame ? line.gapFrame.gather : 0
            mergeK: line.gapFrame ? line.gapFrame.gather : 0
            sizeK: line.returnOut ? [0, 0, 0]
                : [line.gapLeadShow * (1 - gatherK), 1, 1 - gatherK]
        }
    }

    // The holder's twin for the diamond's jump. The holder's blur layer only draws what is inside
    // the line's own box, and a diamond jumping in from the line above spends most of the jump
    // above (and often beside) that box: inside the layer it was cut off at the box's top edge. For
    // the jump the marker and its shade sit in here instead (their `parent`): a box as big as the
    // whole jump, with its own blur that runs from the line above's blur at take-off to this line's
    // at landing, so the diamond neither gets cut nor goes sharp all at once. `markerTwin` is placed
    // exactly over the holder (same coordinates, scale, tilt and fade), so nothing moves when the
    // marker switches over.
    function crossRect() {
        if (!line.crossing)
            return Qt.rect(0, 0, holder.width, holder.height)
        const f = marker.crossFrom()
        const m = line.px * 1.6 + line.crossC * 0      // (crossC: look again every frame)
        const x0 = Math.floor((Math.min(0, f.x, marker.ax) - m) / 32) * 32
        const y0 = Math.floor((Math.min(0, f.y, marker.restY) - line.px * 0.75 - m) / 32) * 32
        const x1 = Math.ceil((Math.max(holder.width, f.x, marker.ax) + m) / 32) * 32
        const y1 = Math.ceil((Math.max(holder.height, f.y, marker.restY) + m) / 32) * 32
        return Qt.rect(x0, y0, x1 - x0, y1 - y0)
    }
    readonly property real holderBlur: holder.totalBlur
    Item {
        id: twinBox
        readonly property rect r: line.crossRect()
        x: holder.x + twinBox.r.x
        y: holder.y + twinBox.r.y
        width: twinBox.r.width
        height: twinBox.r.height
        // From the line before's fade to this one's over the jump (rows differ mid-climb).
        opacity: (line.crossing && line.prevLine)
            ? line.prevLine.holderOpacity + (holder.opacity - line.prevLine.holderOpacity) * marker.crossU
            : holder.opacity
        visible: holder.visible || line.crossing
        transform: [
            Scale {
                origin.x: holder.width / 2 - twinBox.r.x
                origin.y: holder.height / 2 - twinBox.r.y
                xScale: holder.scale
                yScale: holder.scale
            },
            Rotation {
                origin.x: holder.width / 2 - twinBox.r.x
                origin.y: holder.height / 2 - twinBox.r.y
                angle: holder.rotation
            }
        ]
        readonly property real blur: {
            if (!line.crossing)
                return 0
            const pl = line.prevLine
            const from = (pl && pl.holderBlur !== undefined) ? pl.holderBlur : holder.totalBlur
            return from + (holder.totalBlur - from) * marker.crossU
        }
        layer.enabled: LQ.velocityBlur && line.crossing && twinBox.blur > 0.002
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: twinBox.blur
            blurMax: 28
        }
        Item {
            id: markerTwin
            x: -twinBox.r.x
            y: -twinBox.r.y
            width: holder.width
            height: holder.height
        }
    }
}
