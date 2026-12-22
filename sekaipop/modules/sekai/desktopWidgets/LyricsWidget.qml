import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.sekai.editMode
import qs.modules.sekai.palette
import Qt5Compat.GraphicalEffects
import "../../common/functions/LyricsMath.js" as LM
import "../../common/functions/PaletteMath.js" as PM

// The desktop lyrics widget: the words of the song that is playing, sung along on the
// desktop. There is no card: the lyrics are stickers (a navy outline and a hard shadow, see
// LyricsWord.qml) lying straight on the wallpaper, so it is transparent everywhere except
// the letters, and it sits under your windows.
//
//   The stack    the line being sung is big in the middle; the one before it has slid up and
//                faded, the one to come waits below, small and tilted. A few moments before
//                a line starts it climbs into the middle and its words hop up one after
//                another.
//   The singing  the words of the line fill with colour as they are sung, and a diamond
//                bounces from word to word, landing on each exactly as it starts; the
//                word it lands on squashes and a few diamonds fly off (LyricsLine.qml).
//   Taken over   when the next line begins while this one is still being sung (voices that
//                overlap, a quick answer), the line is not faded out in mid-word: it is held
//                just above the new line, still strong, and goes on singing; when its last
//                word is done a few diamonds fly off and it settles back into the faded slot,
//                while the new line lands with a soft swell (LyricsLine.qml, LyricsMath.js).
//   The gaps     an intro or an instrumental part is three diamonds that light one by one.
//   Pausing      the lyrics stay where they were and dim, and the marker stops mid-hop.
//
// Where the words come from: services/LyricsService.qml (the cache, a .lrc beside the music
// file, then LRCLIB, fetched with curl; only the track's artist, title, album and length are
// ever sent). The
// time comes from the player (MPRIS): its position is read four times a second and a clock
// runs smoothly in between (LyricsMath.observe). A reading can only ever be older than the
// truth, never newer, so the clock follows the best of the last ten readings instead of
// their average: that is what keeps the words from being early, then late, then early again
// with a player that is slow to answer or moves its position once a second. A seek is
// followed at once.
//
// When a word is sung: a plain lyrics file only says when a LINE starts (and sometimes, by an
// empty stamp after it, when it ends), so the line's time is shared out over its words by
// syllable, and how long the line lasts comes from how fast THIS song is sung (learned from
// its lines). A file with word timing (enhanced LRC, "<00:12.40>want") is used as it is.
// (With Word by word off, `ipc lyrics words off`, all of that is ignored and the whole line lights when it starts.)
// Words in brackets, "(oh oh)", are ad libs: sung over the line, smaller and raised, and the
// bouncing marker skips them; a second line at the same moment sings along as a small row.
//
// Keeping in sync: the lines themselves are exactly as timed in the lyrics file. If a song
// is still early or late (the file was made for another cut of it, or your speakers lag),
// point at the lyrics: "earlier" and "later" keys appear, a tenth of a second a click, and
// the number between them is this song's nudge (click it to clear it). It is remembered for
// that song. `ipc lyrics nudge 250` does the same from a key bind, and `nudgeAll` shifts every
// song (a speaker that is always behind). When the lyrics were made for a cut of a different
// length than the song, the tag under them says so.
//
// The widget shows while something is playing (or paused) and goes away when nothing is.
// It is OFF until you add it (Edit Desktop's shelf, Settings -> Desktop, or the ipc). In
// Edit Desktop, with nothing playing, it shows a made-up verse so you can place it.
//
// How the moving works: exactly like PaletteWidget.qml. ONE transparent window with the
// card as an Item inside it. Dragging just moves that Item, so it stays smooth, and the
// window's input `mask` is only the card, even while Lock all is on, so its
// timing controls remain usable. Clicks outside the card pass through.
//
// Bind a key / call it from a script:
//   qs -c sekaipop ipc call lyrics toggle          (show / hide)
//   qs -c sekaipop ipc call lyrics nudge 250       (lyrics 250 ms earlier; -250 for later)
//   qs -c sekaipop ipc call lyrics words off       (light the whole line at once, no word hops; on = word by word)
//   qs -c sekaipop ipc call lyrics refresh         (look for this track's lyrics again)
//   qs -c sekaipop ipc call lyrics picker          (the source picker: where the words come from)
//   qs -c sekaipop ipc call lyrics debug           (show the clock's numbers under the lyrics)
//   qs -c sekaipop ipc call lyrics resetPosition   (if it ever ends up off-screen)

PanelWindow {
    id: win

    // A local copy of this monitor's theme, so the lyrics appearance
    // choice (light / dark / auto) only repaints the lyrics surfaces.
    readonly property var baseTheme: ThemeSet {
        pal: Theme.of(win.screen).pal
        darkOverride: LyricsService.lyricsDark
    }
    // A local copy of the theme on the playing track's cover colours. Nothing outside this
    // widget reads it, so turning cover colour on never repaints the bar, the dock or apps.
    readonly property var coverTheme: ThemeSet {
        pal: win.coverPal || ThemeService.palette
        darkOverride: LyricsService.lyricsDark
    }
    readonly property var mt: (LyricsService.coverColor && win.coverPal) ? win.coverTheme : win.baseTheme
    readonly property bool darkMode: LyricsService.lyricsDark

    property var coverColors: []
    // Worked out whenever the cover is being read - with cover colour on, and also while the source
    // picker is open, whose 封面取色 title shows this cover's colours before the switch is turned
    // on. The lyrics only wear it with the switch on (`mt` above).
    readonly property var coverPal: {
        if (!win.coverColors || win.coverColors.length === 0)
            return null
        // Pass the mode explicitly so this binding depends on it; reading it only inside the
        // helper made the palette miss light/dark changes and kept the same cover outline.
        return win.coverPalForMode(PM.toShell(PM.pick(win.coverColors, PM.SLOTS)), win.darkMode)
    }

    // The cover quantizer only knows the image, not the shell's mode. In dark mode a pale
    // cover border reads like a light-theme outline, while a light scheme wants the outline
    // lighter. Keep the cover's hue; move only the outline's lightness to the mode's side so
    // switching light/dark is visibly different with cover colours on.
    function coverPalForMode(p, dark) {
        if (!p)
            return p
        const b = Qt.color(p.border)
        const target = dark ? Math.min(b.hslLightness, 0.19) : Math.max(b.hslLightness, 0.30)
        if (Math.abs(target - b.hslLightness) < 0.001)
            return p
        const out = Object.assign({}, p)
        out.border = Qt.hsla(b.hslHue, p.mono === true ? 0 : Math.max(0.18, b.hslSaturation),
                             Math.min(0.36, target), 1)
        return out
    }

    // The picker (another window) reads the same palette: its colours follow the lyrics' when
    // cover colour is on, and its 封面取色 title shows them either way.
    Binding {
        target: LyricsService
        property: "coverPal"
        value: win.coverPal
    }

    Loader {
        active: (LyricsService.coverColor || LyricsService.pickerOpen) && win.working
        sourceComponent: PaletteExtractor {
            kind: "music"
            active: true
            storeInService: false
            media: win.media
            onResultChanged: win.coverColors = result
        }
    }

    function resetPosition(): void {
        win.clearSpot();
        win.place(true);
        win.saveSpot(card.x, card.y);
    }

    // Which monitor it lives on, by name (`hyprctl monitors`), e.g. "DP-1".
    // Empty = the monitor the card was last dropped on (remembered in LyricsService),
    // or the first screen if it has never been moved.
    property string monitor: ""

    // A copy on another monitor (WidgetClones.qml): the same widget, with a spot of its own. The main
    // copy keeps its spot in the service as before.
    property bool clone: false

    readonly property var cloneSpot: win.clone ? WidgetClones.spot("lyrics", win.wantedScreen) : null
    readonly property bool spotReady: win.clone ? (WidgetClones.loaded && win.cloneSpot !== null) : LyricsService.loaded
    readonly property real spotX: win.clone ? (win.cloneSpot ? win.cloneSpot.x : -1) : LyricsService.posX
    readonly property real spotY: win.clone ? (win.cloneSpot ? win.cloneSpot.y : -1) : LyricsService.posY
    readonly property real spotScale: win.clone ? (win.cloneSpot ? win.cloneSpot.scale : 0) : LyricsService.posScale

    function saveSpot(x, y): void {
        if (win.clone)
            WidgetClones.setSpot("lyrics", win.wantedScreen, x, y, win.uiScale)
        else
            LyricsService.setPosition(x, y, win.screen ? win.screen.name : "", win.uiScale)
    }

    function clearSpot(): void {
        if (win.clone) {
            WidgetClones.clearSpot("lyrics", win.wantedScreen)
        } else {
            LyricsService.posX = -1
            LyricsService.posY = -1
        }
    }

    function fixSpotScale(): void {
        if (win.clone) {
            WidgetClones.setSpot("lyrics", win.wantedScreen, win.spotX, win.spotY, win.uiScale)
        } else {
            LyricsService.posScale = win.uiScale
            LyricsService.persist()
        }
    }

    readonly property string wantedScreen: win.monitor !== "" ? win.monitor : LyricsService.screenName
    screen: Quickshell.screens.find(s => s.name === win.wantedScreen) ?? DesktopMonitors.fallbackScreen

    // This monitor's scale (scale.json / services/ShellScale.qml). The card is drawn in
    // design pixels inside a ScaleHost, so `roomW` x `roomH` is the screen as the card sees
    // it (real size / scale); positions are kept in that same design space.
    readonly property real uiScale: ShellScale.forScreen(win.screen)
    readonly property real fullW: win.screen ? win.screen.width : 0
    readonly property real fullH: win.screen ? win.screen.height : 0
    readonly property real roomW: win.fullW / win.uiScale
    readonly property real roomH: win.fullH / win.uiScale

    // ===== a small window while nothing needs the whole screen =====
    // See PaletteWidget.qml: at rest the window is just the card plus some room around it.
    // On for the lyrics whatever `EditMode.compactWindows` says (that switch is still the
    // others' and stays off by default): this is the widget that redraws every frame, so a
    // full-screen layer costs the most here.
    readonly property bool compact: !EditMode.active && !win.gliding && EditMode.screenName === ""
        && !EditMode.desktopDragAllowed && win.fullW > 0 && win.placed
    readonly property real boxPad: Math.ceil((0.16 * Math.max(card.width, card.height) + 24) * win.uiScale)
    readonly property real boxX: win.compact ? Math.max(0, Math.floor(card.x * win.uiScale - win.boxPad)) : 0
    readonly property real boxY: win.compact ? Math.max(0, Math.floor(card.y * win.uiScale - win.boxPad)) : 0
    readonly property real boxW: Math.max(1, Math.min(win.fullW,
        Math.ceil((card.x + card.width) * win.uiScale + win.boxPad)) - win.boxX)
    readonly property real boxH: Math.max(1, Math.min(win.fullH,
        Math.ceil((card.y + card.height) * win.uiScale + win.boxPad)) - win.boxY)

    // Desktop Focus Mode (FocusGate.qml): `gate.show` is false while an application is on
    // this monitor's workspace, so `want` goes false and the fade + unmap hide it.
    FocusGate {
        id: gate
        widgetId: "lyrics"
        screenName: win.screen ? win.screen.name : ""
    }

    readonly property bool switchedOn: LyricsService.shown && LyricsService.loaded
    // Nothing to show while no player is around, except the made-up verse in Edit Desktop.
    readonly property bool want: win.switchedOn && (gate.show || LyricsService.alwaysOnTop) && (win.present || win.demo)
    property real reveal: 0
    // The card comes in and goes the way the lyrics inside it change: it condenses out of a soft
    // blur (blurred, a touch large and see-through, drawing in to sharp and full size) and
    // dissolves back into one - no more pop from 72 % with an overshoot. One set of curves both
    // ways, so going is the coming played backwards.
    readonly property real revealK: Math.max(0, Math.min(1, win.reveal))
    readonly property real cardScale: (1 + 0.07 * (1 - win.revealK) * (1 - win.revealK)) * (win.placed ? 1 : 0)
    readonly property real cardBlur: Math.pow(1 - win.revealK, 1.4)
    readonly property real cardAlpha: {
        const a = Math.min(1, win.revealK * 1.35)
        return a * a * (3 - 2 * a)
    }
    // Once the widget has been on screen, coming back from Focus Mode gets the shorter pop so
    // returning to an empty workspace does not replay the full first-launch entrance.
    property bool shownOnce: false

    // Off while the saved state is read back, so a reload doesn't replay the pop.
    property bool armed: false

    // Stays false until the card has been put on its saved spot, and keeps it drawn at
    // size 0 until then (after a reload the window maps before the compositor has told it
    // its real size).
    property bool placed: false

    onWantChanged: {
        if (!win.armed) {
            popIn.stop()
            fadeOut.stop()
            win.reveal = win.want ? 1 : 0
            if (win.want)
                win.shownOnce = true
        } else if (win.want) {
            fadeOut.stop()
            // Start from fully dissolved and give the layer a beat to map:
            // starting the clock in the same frame as the remap lets the
            // map + first frame eat the whole entrance.
            win.reveal = 0
            popIn.duration = win.shownOnce ? 420 : 560
            win.shownOnce = true
            popDelay.restart()
        } else {
            popIn.stop()
            popDelay.stop()
            fadeOut.restart()
        }
    }

    NumberAnimation {
        id: popIn
        target: win
        property: "reveal"
        to: 1
        duration: 560
        easing.type: Easing.OutCubic
    }

    Timer {
        id: popDelay
        interval: 80
        onTriggered: if (win.want) popIn.restart()
    }

    NumberAnimation {
        id: fadeOut
        target: win
        property: "reveal"
        to: 0
        duration: 420
        easing.type: Easing.Linear
    }

    Timer {
        interval: 800
        running: LyricsService.loaded
        onTriggered: win.armed = true
    }

    // `live`: the widget is on, or still fading out.
    readonly property bool live: win.want || win.reveal > 0.001

    // The player is read while the widget is switched on and not suspended by Focus Mode.
    readonly property bool working: win.switchedOn && (!gate.suspended || LyricsService.alwaysOnTop)

    // Not mapped while the widget is off: a transparent layer that is only sitting there
    // still costs the compositor a blend on every frame.
    visible: LyricsService.loaded && (win.live || EditMode.active)

    // Keep lyrics below applications while a workspace is busy. On an empty workspace,
    // raise this small interactive surface above transparent desktop layers so the title
    // hit area remains clickable even when no floating window happens to be present.
    readonly property bool workspaceBusy: FocusService.busyOn(win.screen ? win.screen.name : "")
    WlrLayershell.layer: (chrome.raised || WallpaperService.restacking) ? WlrLayer.Bottom
        : ((LyricsService.alwaysOnTop || win.unpinHold) ? WlrLayer.Overlay
            : (win.workspaceBusy ? WlrLayer.Bottom : WlrLayer.Overlay))

    // Unpinning over an application: the card dissolves where it is, on top, instead of
    // dropping under the windows at once (which read as it simply vanishing). It stays on the
    // overlay until the dissolve is done, or until it is wanted again.
    property bool unpinHold: false
    Connections {
        target: LyricsService
        function onAlwaysOnTopChanged() {
            win.unpinHold = !LyricsService.alwaysOnTop && win.workspaceBusy && win.reveal > 0.001
        }
    }
    onRevealChanged: if (win.unpinHold && win.reveal <= 0.001) win.unpinHold = false

    // Pinned over an application, the card gets out of the pointer's way: while the pointer is
    // over it, it fades to 30 % so what is under it can be read (clicks already go through).
    // Over the title, pin or translation key it stays solid - those are there to be clicked.
    // The pointer is read from the compositor (the card takes no hover outside those keys).
    readonly property bool peekOn: LyricsService.alwaysOnTop && win.workspaceBusy && win.want
        && !EditMode.active && !chrome.dragging
    property bool pointerOver: false
    onPeekOnChanged: if (!win.peekOn) win.pointerOver = false
    Timer {
        interval: 80
        repeat: true
        running: win.peekOn
        onTriggered: if (!cursorProbe.running) cursorProbe.running = true
    }
    Process {
        id: cursorProbe
        command: ["hyprctl", "-j", "cursorpos"]
        stdout: StdioCollector {
            onStreamFinished: win.checkPointer(text)
        }
    }
    function inside(it, x, y) {
        return x >= it.x && y >= it.y && x < it.x + it.width && y < it.y + it.height
    }
    function checkPointer(raw) {
        if (!win.peekOn || !win.screen)
            return
        let p
        try { p = JSON.parse(raw) } catch (e) { return }
        if (p.x === undefined || p.y === undefined)
            return
        // window-local: the layer surface starts at the screen corner + its margins
        const lx = p.x - win.screen.x - win.boxX
        const ly = p.y - win.screen.y - win.boxY
        const k = win.uiScale * stage.scale
        const cx = shifter.x + stage.x + card.x * k
        const cy = shifter.y + stage.y + card.y * k
        const over = lx >= cx && ly >= cy && lx < cx + card.width * k && ly < cy + card.height * k
        const onKey = win.inside(tagMask, lx, ly) || win.inside(pinMask, lx, ly) || win.inside(transMask, lx, ly)
        win.pointerOver = over && !onKey
    }
    property real peek: win.pointerOver ? 1 : 0
    Behavior on peek {
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }
    WlrLayershell.namespace: "sekaipop-lyrics"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    anchors {
        top: true
        left: true
        right: !win.compact
        bottom: !win.compact
    }

    margins {
        left: win.boxX
        top: win.boxY
    }

    implicitWidth: win.boxW
    implicitHeight: win.boxH

    // Keep the card interactive for its timing controls, even while locked.
    // Dragging is gated separately; the rest of the screen stays click-through.
    mask: Region {
        item: cardMask
        Region { item: tagMask }
        Region { item: pinMask }
        Region { item: transMask }
    }

    Item {
        id: cardMask
        readonly property real m: stage.editing ? 38 : 0
        readonly property real k: win.uiScale * stage.scale
        readonly property real x1: shifter.x + stage.x + (card.x + card.width + m) * k
        readonly property real y1: shifter.y + stage.y + (card.y + card.height + m) * k
        x: (!win.live) ? 0 : Math.max(0, Math.round(shifter.x + stage.x + (card.x - m) * k))
        y: (!win.live) ? 0 : Math.max(0, Math.round(shifter.y + stage.y + (card.y - m) * k))
        width: (!win.live) ? 1 : Math.max(0, Math.ceil(x1) - x)
        height: (!win.live) ? 1 : Math.max(0, Math.ceil(y1) - y)
    }

    Item {
        id: tagMask
        readonly property real k: win.uiScale * stage.scale
        readonly property real m: 8
        readonly property real cardScale: win.cardScale
        readonly property real ox: card.x + card.width / 2
        readonly property real oy: card.y + card.height / 2
        readonly property real tx: ox + (trackTag.x - card.width / 2) * cardScale
        readonly property real ty: oy + (trackTag.y - card.height / 2) * cardScale
        readonly property real tw: trackTag.width * cardScale
        readonly property real th: trackTag.height * cardScale
        x: !win.live ? 0 : Math.max(0, Math.round(shifter.x + stage.x + (tx - m) * k))
        y: !win.live ? 0 : Math.max(0, Math.round(shifter.y + stage.y + (ty - m) * k))
        width: !win.live ? 0 : Math.ceil((tw + 2 * m) * k)
        height: !win.live ? 0 : Math.ceil((th + 2 * m) * k)
    }

    Item {
        id: pinMask
        readonly property real k: win.uiScale * stage.scale
        readonly property real m: 4
        readonly property real cardScale: win.cardScale
        readonly property real ox: card.x + card.width / 2
        readonly property real oy: card.y + card.height / 2
        readonly property real px: ox + (pinBtn.x - card.width / 2) * cardScale
        readonly property real py: oy + (pinBtn.y - card.height / 2) * cardScale
        readonly property real pw: pinBtn.width * cardScale
        readonly property real ph: pinBtn.height * cardScale
        x: !win.live ? 0 : Math.max(0, Math.round(shifter.x + stage.x + (px - m) * k))
        y: !win.live ? 0 : Math.max(0, Math.round(shifter.y + stage.y + (py - m) * k))
        width: !win.live ? 0 : Math.ceil((pw + 2 * m) * k)
        height: !win.live ? 0 : Math.ceil((ph + 2 * m) * k)
    }

    Item {
        id: transMask
        readonly property real k: win.uiScale * stage.scale
        readonly property real m: 4
        readonly property real cardScale: win.cardScale
        readonly property real ox: card.x + card.width / 2
        readonly property real oy: card.y + card.height / 2
        readonly property real rx: ox + (transBtn.x - card.width / 2) * cardScale
        readonly property real ry: oy + (transBtn.y - card.height / 2) * cardScale
        readonly property real rw: transBtn.width * cardScale
        readonly property real rh: transBtn.height * cardScale
        x: !win.live ? 0 : Math.max(0, Math.round(shifter.x + stage.x + (rx - m) * k))
        y: !win.live ? 0 : Math.max(0, Math.round(shifter.y + stage.y + (ry - m) * k))
        width: !win.live ? 0 : Math.ceil((rw + 2 * m) * k)
        height: !win.live ? 0 : Math.ceil((rh + 2 * m) * k)
    }

    // ===== the player =====
    // Where the track and the time come from (the bar, the dock and the lockscreen each
    // have their own MediaSource too). Only built while the widget is switched on.
    Loader {
        active: win.working

        sourceComponent: Item {
            visible: false

            MediaSource {
                id: source
                // The lyrics belong to whatever is playing now, not to the last thing that was
                // played: a paused browser tab would otherwise keep them and every provider would
                // look broken.
                followPlayingFirst: true

                Component.onCompleted: win.media = source
                Component.onDestruction: if (win.media === source) win.media = null
            }
        }
    }

    property var media: null
    readonly property var player: win.media ? win.media.player : null
    readonly property bool present: win.player !== null && win.player !== undefined
    readonly property bool playing: win.media ? win.media.playing : false

    // Edit Desktop with nothing playing: a made-up verse, so there is something to place.
    readonly property bool demo: EditMode.active && !win.present
    readonly property var demoLines: [
        { t: 0, text: "" },
        { t: 3, text: "this is where the words go" },
        { t: 7, text: "one by one, as they are sung" },
        { t: 11.5, text: "drop me anywhere you like" },
        { t: 15, text: "" }
    ]
    readonly property real demoTotal: 18

    readonly property string trackTitle: win.player ? String(win.player.trackTitle ?? "") : ""
    readonly property string trackArtist: win.player ? String(win.player.trackArtist ?? "") : ""
    readonly property string trackAlbum: win.player ? String(win.player.trackAlbum ?? "") : ""
    readonly property real trackLength: (win.player && win.player.lengthSupported) ? Number(win.player.length) : 0
    readonly property string trackUrl: {
        const md = win.player ? win.player.metadata : null
        const u = md ? md["xesam:url"] : undefined
        return typeof u === "string" ? u : ""
    }
    readonly property string trackSig: [win.trackTitle, win.trackArtist, win.trackAlbum, Math.round(win.trackLength), win.trackUrl].join("\u241f")

    // A new song restarts the clock; the length arriving a moment after the title (a browser)
    // must not, so the two are told apart.
    readonly property string identSig: [win.trackTitle, win.trackArtist, win.trackUrl].join("\u241f")
    // Last real (non-empty) track identity. Focus Mode tears the MediaSource down when the
    // widget is hidden and builds it again on return; that ugly empty -> same-track transition
    // must not masquerade as a song change and blank the lyrics for the 1.2 s fallback.
    property string lastNonEmptyIdent: ""

    function serviceTrackMatches() {
        return LyricsService.trackMatches(win.trackArtist, win.trackTitle, win.trackLength)
    }

    onIdentSigChanged: {
        const ident = win.identSig
        // When the MediaSource is suspended its player disappears: title/artist/url all become
        // empty, which still joins to "\u241f\u241f" - not an empty string. Test the title, not
        // the joined signature, or hiding itself starts a fake track swap.
        if (win.trackTitle === "")
            return
        const same = ident === win.lastNonEmptyIdent
            || (LyricsService.status === "ready" && win.lines.length > 0 && win.serviceTrackMatches())
        win.lastNonEmptyIdent = ident
        if (same) {
            // Same song after Focus Mode suspended the player: leave the lyrics on screen,
            // keep their timing, and just resync the clock from the recreated player.
            win.ignorePollUntil = 0
            win.suppressSeekUntil = Date.now() + 1200
            win.lastPolled = -1
            win.stalePolls = 0
            win.poll()
            return
        }
        // Hold whatever the old track was showing until the new words have actually arrived;
        // otherwise resetting the clock would snap the outgoing lines back to the top of the
        // old song while they fade out.
        win.beginTrackHold()
        win.suppressSeekUntil = Date.now() + 1200
        win.clk = LM.clockReset(0, Date.now())
        win.slew = 0
        win.now = Date.now()
        // A new track's first MPRIS readings can still be the previous track's position for a
        // few hundred ms (metas change before the position resets). Reading it would drive the
        // clock forward and then snap it back - the diamond hopping ahead and retreating. Let
        // the player settle first; the clock runs from zero meanwhile.
        win.ignorePollUntil = Date.now() + 650
        win.lastPolled = -1
        win.stalePolls = 0
        lyricsStack.beginTrackSwap()
        // A new song is also the moment to notice a different output: nobody swaps headphones
        // mid-line, so this is where the sink's latency is read again.
        latencyProc.running = true
    }

    onTrackSigChanged: reqTimer.restart()

    onWorkingChanged: reqTimer.restart()

    // Players change the title first and the length a moment later, so wait a beat.
    Timer {
        id: reqTimer
            interval: 200
        onTriggered: {
            if (!win.working)
                return
            if (win.trackTitle === "") {
                // No player yet (the MediaSource is still being rebuilt after Focus Mode):
                // keep the current lyrics, rather than clearing the service during the gap.
                if (win.present)
                    LyricsService.clear()
            }
            else
                LyricsService.request(win.trackArtist, win.trackTitle, win.trackAlbum, win.trackLength, win.trackUrl)
        }
    }

    // ===== the clock =====
    // The player's position is read four times a second; between the readings a clock runs
    // on its own, set by the best of the last ten readings (LyricsMath.observe).
    property var clk: LM.clockReset(0, 0)
    property real now: Date.now()
    // The last reading, and how many in a row said the same while playing (LyricsMath.pollTrust:
    // a position that does not move is not trusted, the clock runs on its own instead).
    property real lastPolled: -1
    property int stalePolls: 0
    // Separate from `win.playing` so the lyric clock keeps running through the instant the
    // player's playing flag flips; onPlayingChanged anchors it before changing this flag. This
    // is what keeps a pause from stepping the sweep back to the last polled position first.
    property bool clockPlaying: false

    function poll() {
        if (Date.now() < win.ignorePollUntil)
            return
        const p = win.player
        if (!p || !p.positionSupported)
            return
        p.positionChanged()
        const polled = Number(p.position)
        if (!isFinite(polled))
            return
        const trust = LM.pollTrust(win.lastPolled, polled, win.stalePolls, win.playing)
        win.lastPolled = polled
        win.stalePolls = trust.stale
        if (trust.use) {
            const stamp = Date.now()
            // Paused: the player position is a still frame. Ignore small late readings so a
            // stale position cannot drag the coloured sweep backwards; only a real seek moves it.
            if (!win.clockPlaying) {
                const drift = polled - win.clk.pos
                if (Math.abs(drift) <= 0.55) {
                    win.now = stamp
                    return
                }
            }
            const beforeDisplay = win.displayT
            const before = LM.estimate(win.clk, stamp, win.clockPlaying)
            win.clk = LM.observe(win.clk, polled, stamp, win.clockPlaying)
            const after = LM.estimate(win.clk, stamp, win.clockPlaying)
            const jump = after - before
            if (Math.abs(jump) > 0.55 || win.trackHold)
                win.slew = 0
            else if (win.clockPlaying)
                win.slew = Math.max(-0.55, Math.min(0.55, win.slew - jump))
            // More than half a second at once is a seek (or a player that stalled). The log
            // says so, for working out why the words were off at some moment.
            if (Math.abs(jump) > 0.55) {
                if (win.playing)
                    console.log("[lyrics] clock moved " + (jump > 0 ? "+" : "") + jump.toFixed(2) + " s (a seek, or the player stalled)")
                if (!win.trackHold && stamp >= win.suppressSeekUntil) {
                    const targetT = after + win.playerLead + LyricsService.syncTotal / 1000
                    const lineBefore = LM.lineIndexAt(win.lines, beforeDisplay)
                    const lineTarget = LM.lineIndexAt(win.lines, targetT)
                    if (lineBefore === lineTarget)
                        win.startSeekInline(beforeDisplay, targetT)
                    else
                        win.startSeekSwitch(beforeDisplay, targetT)
                }
            }
        }
        win.now = Date.now()
    }

    // ===== a pause that slows to a stop =====
    // The clock stops dead on pause (it must: it is the song's position), and so did everything it
    // drives - a diamond in mid-hop and a stack in mid-climb froze on the spot. The motion (the
    // stack's climb, the diamond's hop and jump) now runs on the clock plus `pauseGlide`: on pause
    // that eases from 0 up to pauseGlideMax seconds on an exponential (ease-out expo: it starts at
    // exactly the speed the song was going and loses half of it every ~0.1 s), so the motion brakes
    // the instant pause is pressed and settles with a short tail - inertia, not a slow coast (a
    // 0.9 s ease-out cubic was tried: it held its speed too long and felt late to the press). On
    // resume it eases back down to 0 the same way while the clock runs, so the motion is up to
    // speed within a few frames instead of jumping into it. The sung colour stays on the clock,
    // so it never runs ahead of the sound, and a seek or a new track drops the glide.
    readonly property real pauseGlideMax: 0.15
    property real pauseGlide: 0
    NumberAnimation {
        id: pauseGlideAnim
        target: win
        property: "pauseGlide"
        easing.type: Easing.OutExpo
    }
    function glideTo(v) {
        pauseGlideAnim.stop()
        // Duration for a start at exactly 1 s/s (the slope of ease-out expo at its start is
        // 10 ln 2 = 6.93x the distance over the duration).
        const dist = Math.abs(v - win.pauseGlide)
        if (dist < 0.002 || win.demo || win.trackHold) {
            win.pauseGlide = (win.demo || win.trackHold) ? 0 : v
            return
        }
        pauseGlideAnim.from = win.pauseGlide
        pauseGlideAnim.to = v
        pauseGlideAnim.duration = Math.round(6.931 * dist * 1000)
        pauseGlideAnim.start()
    }
    function dropGlide() {
        pauseGlideAnim.stop()
        win.pauseGlide = 0
    }

    onPlayingChanged: {
        const now = Date.now()
        if (!win.playing) {
            // Pause freezes on the live clock as it stood this instant. Do NOT poll here: the
            // player's last coarse reading can be a fraction of a second behind, and pulling the
            // clock to it made the colour sweep jump backwards for a frame.
            // (the slew still in flight is folded into the frozen spot, so nothing moves)
            const base = LM.estimate(win.clk, now, true) + win.slew
            win.slew = 0
            win.clk = LM.clockReset(base, now)
            win.lastPolled = -1
            win.stalePolls = 0
            win.now = now
            win.clockPlaying = false
            win.glideTo(win.pauseGlideMax)
        } else {
            // Resume from the frozen spot, then sync once with the player.
            const base = LM.estimate(win.clk, now, false)
            win.clk = LM.clockReset(base, now)
            win.lastPolled = -1
            win.stalePolls = 0
            win.now = now
            win.clockPlaying = true
            win.glideTo(0)
            win.poll()
        }
    }

    Timer {
        interval: 250
        repeat: true
        running: win.working && win.present
        onTriggered: win.poll()
    }

    // How far the sound trails the player's clock is not something the player can tell us: it only
    // knows its own position. The sink knows, and PipeWire publishes it per node (see
    // scripts/lyrics/output-latency.sh). Read now and then rather than once, because the output can
    // change under us - headphones connected mid-album, a DAC that went to sleep and woke up.
    Process {
        id: latencyProc
        command: ["sh", Directories.script("lyrics/output-latency.sh")]
        stdout: StdioCollector {
            onStreamFinished: {
                const ms = LM.sinkLatencyMs(text)
                // 15 ms floor: the graph itself adds a buffer even when the sink claims none, and
                // 400 ms ceiling: past that the reading is more likely a stuck node than a headset.
                win.outputLatency = ms > 0 ? Math.max(0.015, Math.min(0.40, ms / 1000)) : 0.05
            }
        }
    }

    Timer {
        interval: 10000
        repeat: true
        running: win.present
        onTriggered: latencyProc.running = true
    }

    // Redraw every frame only while something on screen can still move. With no lyrics (a
    // video, a track nobody has words for, "looking for the words...") or once the last line
    // has been sung and has settled, nothing depends on the clock any more, so the window is
    // left alone instead of being redrawn at the screen's refresh rate for the rest of the
    // track. The 250 ms poll above still keeps `now` right, so a seek back, or the words
    // arriving, starts the frames again at once.
    readonly property real songEnd: {
        const n = win.lines.length
        if (n === 0)
            return 0
        // (an earlier line can be sung past a short last one, and the voice that sings along
        // can outlast its line)
        let e = Math.max(win.endOf(n - 1), win.bgEndOf(n - 1))
        if (n > 1)
            e = Math.max(e, win.endOf(n - 2))
        return e
    }
    // 3 s covers what settles after the last word: a held line lets go over 0.7 s, the
    // marker shrinks away in 0.26 s, the diamonds fly for 0.6 s.
    readonly property bool animating: win.demo || (win.lines.length > 0 && win.clockT < win.songEnd + 3)

    FrameAnimation {
        running: win.live && win.animating && (win.demo || win.playing)
        onTriggered: {
            // the slew bleeds away on the same frame tick as the clock, so clockT (and every
            // binding on it) changes once per frame instead of twice
            if (win.slew !== 0) {
                const dt = Math.max(0.001, Math.min(0.05, frameTime))
                let step = win.slew * (1 - Math.exp(-dt / 0.18))
                const cap = 0.6 * dt
                if (Math.abs(step) > cap) step = step > 0 ? cap : -cap
                win.slew = Math.abs(win.slew - step) < 0.0005 ? 0 : win.slew - step
            }
            win.now = Date.now()
        }
    }

    // The player's position is never newer than the sound and the sound takes a moment to leave
    // the speakers, so the words are shown this many seconds early on top of the nudge (the
    // nudge keys and `ipc lyrics nudgeAll` still move them from here).
    //
    // How much, is not a guess any more: PipeWire publishes how long each sink takes to let the sound
    // out, and that is precisely the delay this lead exists to cancel - an A2DP headset says ~200 ms,
    // a USB DAC a few tens. A fixed number is wrong for whichever one was not in mind.
    // 50 ms until the first reading lands, and for a sink that reports nothing at all (a suspended
    // USB DAC says nothing rather than zero, and a zero would be a dangerous thing to believe).
    property real outputLatency: 0.05
    readonly property real playerLead: win.outputLatency
    readonly property real clockT: win.demo
        ? (win.now / 1000) % win.demoTotal
        : LM.estimate(win.clk, win.now, win.clockPlaying) + win.playerLead + LyricsService.syncTotal / 1000
            + win.slew

    // ===== small corrections are slewed, not stepped =====
    // The clock takes a better reading at once (LyricsMath.observe), and the first reading after a
    // resume outright - it is the player's real position, which can be a few hundred ms off the
    // spot the clock froze on. Taken as a step, that made the diamond jump forward, or back, the
    // moment play came back. Now a correction under the seek threshold goes into `slew`, which
    // cancels it on the frame it lands and then bleeds away at no more than 0.6 s per second: the
    // words run a little fast or a little slow for a moment, and never backwards.
    property real slew: 0

    // What the lyrics are drawn at. A seek is a short direction-aware roll, not a sweep through
    // every intermediate line (the virtual stack rebuilds rows, so that flashed line by line).
    // The outgoing words hold their spot for the first half and leave the stage; at the midpoint
    // the display commits to the new clockT while fully faded, and the target words roll in from
    // the opposite side. Duration is fixed, independent of seek distance.
    property bool trackHold: false
    property real heldT: 0
    property real suppressSeekUntil: 0
    // New-track settle: ignore player position readings until this instant (see onIdentSigChanged).
    property real ignorePollUntil: 0
    property bool seekSwitching: false
    property real seekPhase: 0
    property real seekFromT: 0
    property int seekDir: 0
    // A seek to another line scrolls the stack there (LM.seekPlan): the stack is drawn this many
    // lines away from where the clock puts it, running down to 0 on LM.seekEase(seekPhase). The
    // words already show the target time; only the scroll position catches up.
    property var seekPlanV: ({ start: 0, dur: 0.5, far: false, pre: 0 })
    property real seekFull: 0
    readonly property real seekTotal: win.seekPlanV.pre + win.seekPlanV.dur
    readonly property var seekNow: win.seekSwitching
        ? LM.seekState(win.seekPlanV, win.seekFull, win.seekPhase * win.seekTotal)
        : ({ scroll: 0, veil: 0, done: true })
    // While it holds on the old spot the clock (and so the cursor) is held there too: no offset.
    readonly property real seekScroll: win.seekHolding ? 0 : win.seekNow.scroll
    readonly property bool seekHolding: win.seekSwitching && win.seekPhase * win.seekTotal < win.seekPlanV.pre
    // Within one lyric line the row itself does not change: chase the sweep / marker across it
    // instead of rolling an identical line out and back in.
    property bool seekInline: false
    property real seekOffset: 0
    readonly property real displayT: win.trackHold ? win.heldT
        : win.seekInline ? win.clockT + win.seekOffset
        // A far seek first goes soft on the old spot: the words stay as they were under it.
        : win.seekHolding ? win.seekFromT
        : win.clockT

    function startSeekInline(fromT, toT) {
        if (win.demo || win.trackHold)
            return
        win.dropGlide()
        seekSwitchAnim.stop()
        win.seekSwitching = false
        win.seekPhase = 0
        seekInlineAnim.stop()
        win.seekInline = true
        win.seekOffset = fromT - toT
        seekInlineAnim.restart()
    }

    function startSeekSwitch(fromT, toT) {
        win.dropGlide()
        if (win.demo || win.trackHold)
            return
        const dir = toT >= fromT ? 1 : -1
        // From wherever the stack is drawn now (a seek during a seek scroll starts from the
        // scroll's current spot, so nothing snaps) to where the target time puts it.
        const style = LyricsService.motionStyle
        const from = LM.cursor(win.lines, fromT, win.lead, win.nextRush, win.rate, style) + win.seekScroll
        const to = LM.cursor(win.lines, toT, win.lead, win.nextRush, win.rate, style)
        const plan = LM.seekPlan(from - to)
        win.seekFull = from - to
        seekInlineAnim.stop()
        win.seekInline = false
        win.seekOffset = 0
        win.seekFromT = fromT
        win.seekDir = dir
        seekSwitchAnim.stop()
        win.seekPlanV = plan
        seekSwitchAnim.duration = Math.round((plan.pre + plan.dur) * 1000)
        win.seekPhase = 0
        win.seekSwitching = true
        seekSwitchAnim.restart()
    }

    function beginTrackHold() {
        win.heldT = win.displayT
        win.dropGlide()
        win.trackHold = true
        seekSwitchAnim.stop()
        seekInlineAnim.stop()
        win.seekSwitching = false
        win.seekPhase = 0
        win.seekInline = false
        win.seekOffset = 0
        trackHoldTimer.restart()
    }

    function endTrackHold() {
        win.trackHold = false
        trackHoldTimer.stop()
    }

    Timer {
        id: trackHoldTimer
        interval: 4000
        onTriggered: win.trackHold = false
    }

    NumberAnimation {
        id: seekSwitchAnim
        target: win
        property: "seekPhase"
        from: 0
        to: 1
        duration: 280
        easing.type: Easing.Linear
        onFinished: {
            win.seekSwitching = false
            win.seekPhase = 0
        }
    }

    NumberAnimation {
        id: seekInlineAnim
        target: win
        property: "seekOffset"
        to: 0
        duration: 200
        easing.type: Easing.OutCubic
        onFinished: {
            win.seekInline = false
            win.seekOffset = 0
        }
    }

    // ===== what is on =====
    readonly property var lines: win.demo ? win.demoLines : LyricsService.lines
    // How long before a line starts the stack begins to climb to it, quoted for an average-rate
    // song: LyricsMath.climbLead scales it by this song's own rate (a rap line's climb is short, a
    // ballad's is long). The number is the lead the climb effectively used while the parameter was
    // being ignored (3.8 / 4.2), so bringing it back changed nothing about the timing - and now
    // the same value also decides when a line counts as still being sung as it has to go.
    readonly property real lead: 0.9
    // The motion's clock: the lyrics clock plus the pause glide (see pauseGlide). The stack's climb
    // and the diamond run on it; the sung colour and everything else stay on displayT.
    readonly property real motionT: win.displayT + win.pauseGlide
    readonly property real cursorV: LM.cursor(win.lines, win.motionT, win.lead, win.nextRush, win.rate, LyricsService.motionStyle)
    readonly property int curIndex: LM.lineIndexAt(win.lines, win.displayT)
    readonly property int base: Math.round(win.cursorV + win.seekScroll)
    // The stack still climbs as one piece - so the row spacing never changes and the rows cannot
    // run into each other - but each row runs the same advance curve on a slightly stretched or
    // squeezed clock: the rows above the arriving line lead, the arriving one is exact, the rows
    // below trail. The curve is 0 at the start and 1 at the end for any factor, so a row that is
    // ahead parks on its place (no snap) and one behind gets there a few dozen ms later - the
    // overshoot lands row by row instead of all three at once.
    readonly property bool rowStagger: true
    function lineCursor(slotIndex) {
        return win.lineCursorAt(slotIndex) + win.seekScroll
    }
    function lineCursorAt(slotIndex) {
        // "smooth" is the original: the whole stack on one cursor, no stagger, no overshoot
        if (LyricsService.motionStyle === "smooth" || !win.rowStagger || win.lines.length === 0)
            return win.cursorV
        const i = LM.lineIndexAt(win.lines, win.displayT)
        if (i < 0 || i + 1 >= win.lines.length)
            return win.cursorV
        const nextT = win.lines[i + 1].t
        const ld = LM.climbLead(nextT - win.lines[i].t, win.nextRush, win.rate, win.lead)
        if (!(ld > 0))
            return win.cursorV
        const p = (win.motionT - (nextT - ld)) / ld
        if (!(p > 0) || p >= 1)
            return win.cursorV
        const rows = Math.max(-2, Math.min(2, (i + 1) - slotIndex))
        // Each row runs the same spring on a warped clock: p^(1/f) fixes p = 1, so every row meets
        // the shared settling tail exactly at the line's start (no step) and only the rise shifts -
        // rows above earlier, rows below later. 0.17 per row is ~50 ms per row at the default lead:
        // the stagger measured in Apple's scroll (2.40 / 2.45 / 2.50 s for the three rows).
        return i + LM.climbAdvance(Math.pow(p, 1 / (1 + 0.17 * rows)))
    }

    // How fast this song is sung, in syllables a second, learned from its own lines.
    readonly property real rate: LM.songRate(win.lines)

    // How much line i is held (0 .. 1): it is still being sung when the stack starts to climb
    // away from it (LyricsMath.leaveAt, rushOf). Such a line is held, not faded (see
    // LyricsLine.qml). A gap in the singing and the last line are never held.
    function rushAfter(i) {
        if (i < 0 || i + 1 >= win.lines.length)
            return 0
        const l = win.lines[i]
        if (l.text === "")
            return 0
        return LM.rushOf(LM.overrun(win.endOf(i), LM.leaveAt(l.t, win.lines[i + 1].t, win.lead, win.rate)))
    }

    // How much the line after line i TAKES IT OVER (0 .. 1): it is still being sung when the
    // next one has begun. The stack then takes a little longer to climb and the new line lands
    // with a swell. Only changes when the line on changes, not every frame.
    function takeAfter(i) {
        if (i < 0 || i + 1 >= win.lines.length || win.lines[i].text === "")
            return 0
        return LM.rushOf(LM.overrun(win.endOf(i), win.lines[i + 1].t))
    }

    readonly property real nextRush: win.takeAfter(win.curIndex)

    // When line i has been sung by: its start plus the time its words take, never past the
    // start of the next. A line that says when it ends (an empty stamp after it) is taken at
    // its word; otherwise it is the amount of singing at the song's rate. A gap in the
    // singing lasts until the next line.
    function endOf(i) {
        const l = win.lines[i]
        if (!l)
            return 0
        const next = i + 1 < win.lines.length ? win.lines[i + 1].t : Infinity
        const room = next - l.t
        if (l.text === "")
            return l.t + (isFinite(room) ? room : 4)
        const known = (l.end !== undefined && l.end > l.t) ? l.end - l.t : undefined
        return l.t + LM.sungSpan(l.text, room, win.rate, known)
    }

    // When the voice that sings along with line i has been sung by (it can outlast the line).
    function bgEndOf(i) {
        const l = win.lines[i]
        if (!l || !l.bg)
            return 0
        // With its own word times the last one says when it ends; without them it is spread over the
        // line, as it always was.
        const marks = l.bg.marks
        const last = marks && marks.length > 0 ? marks[marks.length - 1].t : 0
        const known = last > l.bg.t ? last + 1.2 : 0
        return Math.max(win.endOf(i), known || (l.bg.t + LM.sungSpan(l.bg.text, Infinity, win.rate)))
    }

    // Searching for lyrics is drawn as the three sticker diamonds below rather than as text;
    // only a real failure (offline) still needs a sentence.
    // a diamond being carried across a quiet same-song replacement (see carryDiamond)
    property var carryFrom: null
    readonly property bool lyricsLoading: !win.demo && win.lines.length === 0
        && LyricsService.status === "loading"

    // What the middle says when there are no lines to sing.
    readonly property string message: {
        if (win.demo || win.lines.length > 0)
            return ""
        switch (LyricsService.status) {
        case "loading": return "";
        // "none" (no synced lyrics) and "instrumental" say nothing on purpose: a song without
        // words just shows its title under the card, no placeholder text in the middle.
        case "offline": return "";
        default: return "";
        }
    }

    // The small tag under the lyrics: what is playing.
    readonly property string tag: {
        if (win.demo)
            return "lyrics";
        // ipc lyrics debug: the numbers the timing is made of, instead of the title. `spread`
        // is how far apart the player's last ten readings were (a steady player: a few ms;
        // one that is slow to answer or moves once a second: hundreds), `line` is the one
        // that is on, `rate` is how fast the song is sung.
        if (LyricsService.debug)
            return "clock spread " + LM.clockSpread(win.clk) + " ms   line " + (win.curIndex + 1) + "/" + win.lines.length
                + "   " + win.rate.toFixed(1) + " syl/s   nudge " + (LyricsService.syncTotal / 1000).toFixed(1) + " s"
                + "   lead " + Math.round(win.playerLead * 1000) + " ms";
        const t = win.trackTitle
        const a = win.trackArtist
        let s = a !== "" ? (t + " - " + a) : t
        if (s.length > 56)
            s = s.slice(0, 55) + "..."
        // The lyrics were made for a cut of a different length: they may need a nudge.
        if (Math.abs(LyricsService.versionDiff) >= 1.5 && win.lines.length > 0)
            s += "  (lyrics for a " + Math.abs(LyricsService.versionDiff).toFixed(1) + " s " + (LyricsService.versionDiff > 0 ? "longer" : "shorter") + " cut)"
        return s
    }

    // ===== placement =====
    function place(force) {
        if (win.roomW <= 0 || win.roomH <= 0)
            return
        // Not before the saved spot has been read, and not while the window is still
        // smaller than the card (the clamp below would put it at 0, 0).
        if (!force && (!LyricsService.loaded || win.roomW < card.width || win.roomH < card.height))
            return
        let x = win.spotX
        let y = win.spotY
        if (x < 0 || y < 0) {
            // The first spot: the middle, low on the screen, above the dock.
            x = (win.roomW - card.width) / 2
            y = win.roomH - card.height - 150
        } else if (win.spotScale > 0 && win.uiScale > 0) {
            // Saved at another shell scale: same spot on the screen, not the same design
            // pixels (the card keeps its top-left corner).
            const k = win.spotScale / win.uiScale
            x *= k
            y *= k
        }
        card.x = Math.max(0, Math.min(x, win.roomW - card.width))
        card.y = Math.max(0, Math.min(y, win.roomH - card.height))
        win.placed = true
    }

    // After a reload the window, the monitor list and scale.json all settle over a few
    // frames; place again once they have, so the card always ends on its saved spot (never
    // while it is being dragged).
    Timer {
        id: settle
        interval: 300
        onTriggered: {
            if (win.spotReady && win.spotX >= 0 && win.spotScale <= 0 && !dragArea.drag.active)
                win.fixSpotScale()
            if (!chrome.dragging && !dragArea.drag.active)
                win.place(!win.placed && LyricsService.loaded)
        }
    }

    // place() runs one turn of the event loop later (Qt.callLater), not inside the window's own
    // size change: the size is boxW / boxH, which read card.x / card.y, which place() sets
    // (Qt logged "Binding loop detected for property implicitWidth"). Same as ClockWidget.qml.
    // To undo: `onWidthChanged: { win.place(); settle.restart() }` (same for the height).
    onWidthChanged: { Qt.callLater(win.place); settle.restart() }
    onHeightChanged: { Qt.callLater(win.place); settle.restart() }
    onUiScaleChanged: { win.place(); settle.restart() }
    onScreenChanged: { win.place(); settle.restart() }
    onVisibleChanged: settle.restart()
    Component.onCompleted: {
        PcCavaService.demand(1)
        win.clockPlaying = win.playing
        // Rebuilt after an unload (state already loaded): play the entrance
        // instead of snapping in. First launch loads state after this, and
        // the unarmed want change snaps as before.
        if (win.want && LyricsService.loaded) {
            win.reveal = 0
            win.shownOnce = true
            popIn.duration = 420
            popDelay.restart()
        } else {
            win.reveal = win.want ? 1 : 0
            win.shownOnce = win.want
        }
        win.place()
        latencyProc.running = true
    }
    Component.onDestruction: PcCavaService.demand(-1)

    // The spot of a copy changed (a drag, a reset): put the card there.
    Connections {
        target: WidgetClones
        enabled: win.clone
        function onSpotsChanged() { follow.restart() }
    }

    Connections {
        target: LyricsService
        function onLoadedChanged() {
            win.place()
            settle.restart()
        }
        // Something else (Edit Desktop moving the card to this monitor) hands the service
        // another spot while the card is on screen. The spot arrives as several properties
        // one after the other, so wait a beat and place once.
        function onPosXChanged() { follow.restart() }
        function onPosYChanged() { follow.restart() }
        function onPosScaleChanged() { follow.restart() }
    }

    // The card glides to its new spot instead of jumping (not while it is being dragged, and
    // not when it is already where it should be). `gliding` first, so a small window grows to
    // the whole screen (see `compact`), then `glideOn` switches the Behaviors on.
    property bool gliding: false
    property bool glideOn: false

    Timer {
        id: follow
        interval: 16
        onTriggered: {
            if (chrome.dragging || dragArea.drag.active)
                return
            const ox = card.x
            const oy = card.y
            win.place()
            if (Math.abs(card.x - ox) + Math.abs(card.y - oy) < 2)
                return
            card.x = ox
            card.y = oy
            win.gliding = true
            glideStart.restart()
        }
    }

    Timer {
        id: glideStart
        interval: 80
        onTriggered: {
            win.glideOn = true
            win.place()
            glideEnd.restart()
        }
    }

    Timer {
        id: glideEnd
        interval: 640
        onTriggered: {
            win.glideOn = false
            win.gliding = false
        }
    }

    // Edit Desktop's shelf shows the card as it really looks (EditPreview.qml).
    EditPreview {
        widgetId: win.clone ? "" : "lyrics"
        target: card
        pixelRatio: win.uiScale
    }

    // ===== Edit Desktop =====
    Item {
        id: shifter
        x: -win.boxX
        y: -win.boxY
        width: win.fullW
        height: win.fullH

    // Edit Desktop shrinks every desktop window into the same card with the same transform
    // (see EditStage.qml / services/EditMode.qml). Out of edit mode this is a no-op.
    EditStage {
        id: stage
        screenObj: win.screen
        uiScale: win.uiScale

        ScaleHost {
            anchors.fill: parent
            factor: win.uiScale

            Item {
                id: card

                Behavior on x {
                    enabled: win.glideOn
                    NumberAnimation { duration: 520; easing.type: Easing.OutBack; easing.overshoot: 0.9 }
                }
                Behavior on y {
                    enabled: win.glideOn
                    NumberAnimation { duration: 520; easing.type: Easing.OutBack; easing.overshoot: 0.9 }
                }

                // The room the lyrics have: the stack of lines is centred in it, the tag is
                // under it. Nothing is drawn behind it.
                // Where the stack of lines sits, in the card's own units. Scaled by `zoom` below so
                // a bigger card keeps its proportions instead of drifting to the top.
                readonly property real midY: 112 * zoom
                // The card's size. The TYPE is sized from it too (see `px` below): growing only the
                // box, as an earlier attempt did, left the letters exactly where they were and the
                // card just had more empty room in it - which is not what a resize is for.
                width: LyricsService.cardW > 0 ? LyricsService.cardW : 960
                // Proportional: one grip, one number. A card that could be dragged wide and squat
                // would have to stretch its type or leave a band of empty paper, and neither is
                // what resizing a lyric line is for.
                height: 244 * (width / 960)
                // One number for the whole card: 1 is the design size it has always been. Every
                // size inside the lyric line follows from `px`, so scaling that scales the type, the
                // leading, the gaps and the shadow together.
                readonly property real zoom: Math.max(0.45, Math.min(2.2, width / 960))
                readonly property int px: Math.max(16, Math.round(38 * zoom))
                readonly property real outW: width
                readonly property real outH: height

                scale: win.cardScale
                opacity: win.cardAlpha * (1 - 0.7 * win.peek)
                transformOrigin: Item.Center
                // The blur for coming and going; only while it is in between.
                layer.enabled: win.placed && win.cardBlur > 0.002
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: win.cardBlur
                    blurMax: 64
                }

                onWidthChanged: {
                    if (!chrome.dragging && !dragArea.drag.active)
                        win.place()
                }

                onHeightChanged: {
                    if (!chrome.dragging && !dragArea.drag.active)
                        win.place()
                }

                // Edit Desktop: outline, corner diamonds, a tag and a drag shield
                // (EditChrome.qml). Draws nothing outside the mode.
                EditChrome {
                    id: chrome
                    widgetId: "lyrics"
                    target: card
                    roomW: win.roomW
                    roomH: win.roomH
                    screenName: win.screen ? win.screen.name : ""
                    // The card takes a resize grip: the lyric line needs more room on a wide
                    // monitor, or less on a small one, and there was no way to say so.
                    resizable: true
                    minW: 420
                    minH: 180
                    maxW: 1800
                    maxH: 520
                    onResized: (w, h) => {
                        // Only the width is kept: the height and every size inside the card follow
                        // from it (see `zoom` / `px` above).
                        LyricsService.setCardSize(w, 0)
                        win.place()
                    }
                    onMoved: win.saveSpot(card.x, card.y)
                    onRemoveRequested: EditMode.removeFrom("lyrics", win.screen ? win.screen.name : "")
                }

                // Left button: drag the card on the normal desktop, unless Lock all is on
                // (EditMode.desktopDragAllowed; while editing, the shield in EditChrome.qml
                // does the moving instead, until the card is selected for editing: then
                // this does).
                MouseArea {
                    id: dragArea
                    enabled: EditMode.desktopDragAllowed || chrome.selected
                    z: 1
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    cursorShape: EditMode.desktopDragAllowed || chrome.selected
                        ? (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : Qt.ArrowCursor

                    drag.target: EditMode.desktopDragAllowed || chrome.selected ? card : null
                    drag.axis: Drag.XAndYAxis
                    drag.minimumX: 0
                    drag.maximumX: Math.max(0, win.roomW - card.width)
                    drag.minimumY: 0
                    drag.maximumY: Math.max(0, win.roomH - card.height)

                    // Remember the new spot when a drag ends (also when it is cut short). A
                    // plain click doesn't save anything.
                    drag.onActiveChanged: {
                        chrome.ownDrag = drag.active
                        if (!drag.active)
                            win.saveSpot(card.x, card.y)
                    }
                }

                // ===== the lyrics stack container =====
                // Encapsulates fluid playback state dynamics (pause freeze & play wake)
                // and cinematic seek cross-fade glide transitions without jarring cuts.
                Item {
                    id: lyricsStack
                    width: parent.width
                    height: parent.height
                    // Phase 1 (search) and phase 3 (the three beads gathering into one) own the
                    // centre alone; the lyric lines appear at phase 4 with the single handoff
                    // diamond already flying towards its word. This also hides the one-frame
                    // window where lines exist but resolve() has not run yet.
                    visible: (lyricsSearch.phase !== 1 && lyricsSearch.phase !== 3
                        && lyricsSearch.phase !== 6)
                        || (lyricsSearch.phase === 1 && lyricsStack.staleActive
                            && lyricsStack.staleFade > 0.005)
                        // A track change that started the search at once (from the diamond or the
                        // gap's beads): the old words are still dissolving under the beads.
                        || (lyricsSearch.phase === 1 && lyricsStack.trackSwapping
                            && lyricsStack.trackDir < 0 && lyricsStack.trackFade > 0.005)

                    // 1. Play / Pause: a damped settle, no overshoot on resume. The per-line dim
                    // is eased in LyricsLine.qml so pausing never jumps from full to dim in one frame.
                    readonly property real playState: (win.demo || win.playing) ? 1.0 : 0.0
                    property real animPlayState: lyricsStack.playState
                    Behavior on animPlayState {
                        NumberAnimation {
                            duration: (win.demo || win.playing) ? 360 : 240
                            easing.type: Easing.OutCubic
                        }
                    }

                    // 2. Seek: the stack scrolls to the new spot (win.seekScroll); the lines' own
                    // motion blur smears the run. A seek further than three lines is a cut to three
                    // short of the target, made under a veil: the stack goes soft and down to 40 %
                    // where it is (0.12 s), is put there, and clears as it scrolls in (LM.seekState).
                    readonly property real seekVeil: win.seekNow.veil
                    function seekY() { return 0 }
                    function seekAlpha() { return 1 - 0.6 * lyricsStack.seekVeil }
                    function seekScale() { return 1 }
                    readonly property real seekBlurK: 0.6 * lyricsStack.seekVeil

                    // 3. Track change: old words dissolve first; the new track condenses in once its
                    // lines (or a loading / offline message) are actually ready. Neither is a plain
                    // fade: going, the words go very soft fast, swell a touch and drift up as they
                    // thin out; coming, they settle out of a heavy blur from a touch small, rising
                    // into place (veil* below).
                    property real trackFade: 1.0
                    property bool trackSwapping: false
                    // -1 while trackFade runs down (dissolve), +1 while it runs up (condense).
                    property int trackDir: 0
                    function ss(x) { const p = Math.max(0, Math.min(1, x)); return p * p * (3 - 2 * p) }
                    readonly property real veilOut: Math.max(
                        lyricsStack.trackDir < 0 ? 1 - lyricsStack.trackFade : 0,
                        lyricsStack.staleActive ? 1 - lyricsStack.staleFade : 0)
                    readonly property real veilIn: lyricsStack.trackDir > 0 ? lyricsStack.trackFade : 1
                    readonly property real veilBlur: Math.max(
                        1 - (1 - lyricsStack.veilOut) * (1 - lyricsStack.veilOut),
                        (1 - lyricsStack.veilIn) * (1 - lyricsStack.veilIn))
                    readonly property real veilAlpha: (1 - lyricsStack.ss(lyricsStack.veilOut * 1.1))
                        * lyricsStack.ss(lyricsStack.veilIn)
                    readonly property real veilScale: (1 + 0.045 * lyricsStack.veilOut)
                        * (0.965 + 0.035 * lyricsStack.ss(lyricsStack.veilIn))
                    readonly property real veilY: -10 * lyricsStack.veilOut
                        + 8 * (1 - lyricsStack.ss(lyricsStack.veilIn))
                    // Lyrics that arrive as a new set (new song / changed source) rise and fade in
                    // their rows. The hopping marker is not part of this: during the no-intro
                    // handoff it is the physical merged diamond still flying to its word.
                    property real lineReveal: 1.0
                    // Old lines fade out before a source switch / replacement swaps them.
                    property real staleFade: 1.0
                    property bool staleActive: false

                    NumberAnimation {
                        id: trackOut
                        target: lyricsStack
                        property: "trackFade"
                        to: 0.0
                        duration: 420
                    }
                    NumberAnimation {
                        id: trackIn
                        target: lyricsStack
                        property: "trackFade"
                        to: 1.0
                        duration: 520
                    }
                    NumberAnimation {
                        id: lineRevealIn
                        target: lyricsStack
                        property: "lineReveal"
                        to: 1.0
                        duration: 520
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        id: staleOut
                        target: lyricsStack
                        property: "staleFade"
                        to: 0.0
                        duration: 380
                    }
                    Timer {
                        id: trackLoadTimer
                        interval: 260
                        onTriggered: {
                            if (lyricsStack.trackSwapping && LyricsService.status === "loading"
                                    && (win.lyricsLoading || win.message !== "")) {
                                lyricsStack.trackDir = 1
                                trackIn.restart()
                            }
                        }
                    }
                    Timer {
                        id: trackFallback
                        interval: 1200
                        onTriggered: {
                            if (lyricsStack.trackSwapping && LyricsService.status !== "loading")
                                lyricsStack.finishTrackSwap()
                        }
                    }

                    function beginTrackSwap() {
                        lyricsStack.trackSwapping = true
                        trackIn.stop()
                        lineRevealIn.stop()
                        lyricsStack.lineReveal = 1.0
                        staleOut.stop()
                        lyricsStack.staleActive = false
                        lyricsStack.staleFade = 1.0
                        // The diamond (or the gap's beads) become the search beads now, while the
                        // words dissolve - not after them.
                        lyricsSearch.beginFromSwap()
                        lyricsStack.trackDir = -1
                        trackOut.restart()
                        trackLoadTimer.restart()
                        trackFallback.restart()
                    }

                    function revealContent() {
                        lineRevealIn.stop()
                        lyricsStack.lineReveal = 0.0
                        lineRevealIn.restart()
                    }
                    function hideContent() {
                        lineRevealIn.stop()
                        lyricsStack.lineReveal = 0.0
                    }

                    function fadeStale() {
                        staleOut.stop()
                        if (!lyricsStack.staleActive) {
                            lyricsStack.staleActive = true
                            lyricsStack.staleFade = 1.0
                        }
                        staleOut.restart()
                    }
                    function resetStale() {
                        staleOut.stop()
                        lyricsStack.staleActive = false
                        lyricsStack.staleFade = 1.0
                    }

                    // After a quiet replacement: the new current line's own diamond flies in from
                    // where the old one stood (the no-intro handoff, started from that point); if
                    // the new lines put us in a gap, the old diamond becomes the search beads and
                    // they settle into it.
                    function carryDiamond() {
                        const d = win.carryFrom
                        win.carryFrom = null
                        if (!d || lyricsSearch.phase !== 0 || lyricsStack.trackSwapping)
                            return
                        const slot = win.curIndex >= 0 ? lineRepeater.itemAt(win.curIndex) : null
                        const line = slot ? slot.item : null
                        if (line && !line.blank && !LyricsService.lineOnly) {
                            lyricsSearch.phase = 4
                            lyricsHandoff.beginFrom(d.screenX, d.screenY, d.screenScale, d.screenRot)
                            lyricsStack.hideContent()
                        } else if (line && line.blank && line.isCur) {
                            lyricsSearch.beginFromPoint(d)
                            lyricsSearch.scheduleResolve()
                        }
                    }

                    function finishTrackSwap() {
                        if (!lyricsStack.trackSwapping)
                            return
                        if (LyricsService.status === "loading")
                            return
                        if (LyricsService.status === "ready" && win.lines.length === 0)
                            return
                        lyricsStack.trackSwapping = false
                        trackLoadTimer.stop()
                        trackFallback.stop()
                        trackOut.stop()
                        trackIn.stop()
                        win.endTrackHold()
                        if (lyricsSearch.phase !== 0) {
                            // The search diamonds are carrying the handoff; the lines must already
                            // be at full strength under them, not fading in on their own.
                            lyricsStack.trackFade = 1.0
                            lyricsStack.trackDir = 0
                        } else {
                            lyricsStack.trackFade = 0
                            lyricsStack.trackDir = 1
                            trackIn.restart()
                        }
                    }

                    Connections {
                        target: LyricsService
                        function onLinesChanged() {
                            const wasSwapping = lyricsStack.trackSwapping
                            const transOnly = LyricsService.linesTranslationOnly
                            lyricsStack.finishTrackSwap()
                            lyricsStack.resetStale()
                            // Same-track source switch / direct replacement: give the new lines
                            // their own reveal instead of snapping them in.
                            if (!wasSwapping && lyricsSearch.phase === 0) {
                                if (transOnly) {
                                    // Subtitle rows have their own presence animation; the already
                                    // visible lyric rows stay put.
                                } else {
                                    lyricsStack.revealContent()
                                }
                            }
                        }
                        function onLinesFadingOut() {
                            if (lyricsSearch.phase === 0 && !lyricsStack.trackSwapping) {
                                lyricsStack.fadeStale()
                                // Another source for the same song is being fetched: the diamond
                                // turns into the search beads while the old words dissolve, and
                                // gathers back onto the new words (or into the gap) when they come
                                // - the same move as a song change, with no cut.
                                lyricsSearch.beginFromSwap()
                            }
                        }
                        // A quiet upgrade swaps the words in at once: carry the diamond over from
                        // where it stands to the new current word.
                        function onLinesReplacing() {
                            if (lyricsSearch.phase !== 0 || lyricsStack.trackSwapping
                                    || LyricsService.linesTranslationOnly)
                                return
                            const slot = win.curIndex >= 0 ? lineRepeater.itemAt(win.curIndex) : null
                            const d = lyricsSearch.diamondOf(slot ? slot.item : null)
                            if (!d)
                                return
                            d.screenX = slot.item.markerScreenX
                            d.screenY = slot.item.markerScreenY
                            d.screenScale = slot.item.markerScreenScale
                            d.screenRot = slot.item.markerScreenRotation
                            win.carryFrom = d
                            Qt.callLater(lyricsStack.carryDiamond)
                        }
                        function onStatusChanged() {
                            if (lyricsStack.trackSwapping && LyricsService.status === "loading")
                                trackLoadTimer.restart()
                            else
                                lyricsStack.finishTrackSwap()
                        }
                    }

                    scale: (0.988 + 0.012 * lyricsStack.animPlayState) * lyricsStack.seekScale()
                        * lyricsStack.veilScale
                    opacity: (0.82 + 0.18 * lyricsStack.animPlayState)
                        * lyricsStack.seekAlpha() * lyricsStack.veilAlpha

                    // Speed smear for the rewind / fast-forward roll. The outgoing and incoming
                    // halves peak together at the midpoint and settle to a crisp zero, matching
                    // the line's own velocity blur without leaving a layer standing afterwards.
                    readonly property bool veiled: lyricsStack.veilBlur > 0.004
                    layer.enabled: lyricsStack.seekBlurK > 0.002 || lyricsStack.veiled
                    layer.effect: MultiEffect {
                        blurEnabled: true
                        // The dissolve / condense needs a far heavier blur than the seek smear.
                        blur: lyricsStack.veiled
                            ? Math.max(lyricsStack.veilBlur, lyricsStack.seekBlurK * 0.3)
                            : lyricsStack.seekBlurK
                        blurMax: lyricsStack.veiled ? 64 : 20
                    }

                    transform: Translate {
                        y: (1.0 - lyricsStack.animPlayState) * 3.0 + lyricsStack.seekY() + lyricsStack.veilY
                    }

                    Repeater {
                        id: lineRepeater
                        model: win.lines.length

                        delegate: Loader {
                            id: slot

                            required property int index

                            active: Math.abs(slot.index - win.base) <= 2
                            // A far seek swaps every row of the window at once; built in one frame
                            // that was a visible hitch. Under the seek's veil the rows are built
                            // across a few frames instead (nothing is readable there anyway).
                            asynchronous: win.seekSwitching && win.seekPlanV.far

                            // The line that is on, and the ones above it, draw over the one coming
                            // up: its translated line hangs below it and the next line's words
                            // would otherwise bite into it while the stack is moving. A line whose
                            // diamond is jumping down onto it draws on top for the jump, so the
                            // diamond passes over the line above, not behind its words.
                            z: (slot.index <= win.curIndex || (slot.item && slot.item.crossing)) ? 2 : 1

                            sourceComponent: LyricsLine {
                                theme: win.mt
                                darkMode: win.darkMode
                                text: win.lines[slot.index] ? win.lines[slot.index].text : ""
                                index: slot.index
                                curIndex: win.curIndex
                                lineStart: win.lines[slot.index] ? win.lines[slot.index].t : 0
                                lineEnd: win.endOf(slot.index)
                                nextStart: (slot.index + 1 < win.lines.length) ? win.lines[slot.index + 1].t : 0
                                rush: win.rushAfter(slot.index)
                                prevRush: win.rushAfter(slot.index - 1)
                                prevEnd: slot.index > 0 ? win.endOf(slot.index - 1) : 0
                                prevStart: slot.index > 0 ? win.lines[slot.index - 1].t : -1
                                // The row above's own line item, for the diamond's jump from it
                                // (win.base: look again as the window of loaded rows moves).
                                prevLine: (win.base >= 0 && slot.index > 0 && lineRepeater.itemAt(slot.index - 1))
                                    ? lineRepeater.itemAt(slot.index - 1).item : null
                                nextSung: slot.index + 1 < win.lines.length && win.lines[slot.index + 1].text !== ""
                                markerJump: LyricsService.markerJump
                                markerStand: LyricsService.markerStand
                                marks: (win.lines[slot.index] && win.lines[slot.index].marks) ? win.lines[slot.index].marks : []
                                transText: (win.lines[slot.index] && win.lines[slot.index].trans) ? win.lines[slot.index].trans : ""
                                transStart: (win.lines[slot.index] && win.lines[slot.index].transT) ? win.lines[slot.index].transT : 0
                                transEnd: (win.lines[slot.index] && win.lines[slot.index].transEnd) ? win.lines[slot.index].transEnd : 0
                                preparedTokens: win.lines[slot.index] ? (win.lines[slot.index].tokens || null) : null
                                preparedBgTokens: (win.lines[slot.index] && win.lines[slot.index].bg) ? (win.lines[slot.index].bg.tokens || null) : null
                                bgText: (win.lines[slot.index] && win.lines[slot.index].bg) ? win.lines[slot.index].bg.text : ""
                                bgStart: (win.lines[slot.index] && win.lines[slot.index].bg) ? win.lines[slot.index].bg.t : 0
                                bgMarks: (win.lines[slot.index] && win.lines[slot.index].bg && win.lines[slot.index].bg.marks) ? win.lines[slot.index].bg.marks : []
                                bgEnd: win.bgEndOf(slot.index)
                                opposite: !!(win.lines[slot.index] && win.lines[slot.index].opposite)
                                t: win.displayT
                                glide: win.pauseGlide
                                d: slot.index - win.lineCursor(slot.index)
                                rate: win.rate
                                // Still "playing" while a pause coasts to a stop (pauseGlide), so the
                                // motion blur, sway and hop run down with the motion, not before it.
                                playing: win.demo || win.playing || pauseGlideAnim.running
                                // The search overlay drives the gap's diamonds while it hands off.
                                hideGapDots: lyricsSearch.phase === 1
                                    || (lyricsSearch.phase === 2 && lyricsSearch.gapIndex === slot.index)
                                // No-intro handoff drives this line's own marker; other lines keep
                                // their markers out of the way for the short flight.
                                handoffActive: lyricsSearch.phase === 4 && slot.index === win.curIndex
                                handoffCardX: lyricsHandoff.hx
                                handoffCardY: lyricsHandoff.hy
                                handoffCardScale: lyricsHandoff.drawScale
                                handoffCardRotation: lyricsHandoff.drawRot
                                hideMarker: lyricsSearch.phase === 4 && slot.index !== win.curIndex
                                // The diamond became a search bead (track change) or an interlude
                                // bead (GapHandoff): gone at once, drawn there instead.
                                handoffOut: lyricsSearch.swapOut || gapHandoff.outIndex === slot.index
                                gapLeadShow: (gapHandoff.flying && gapHandoff.leadIndex === slot.index) ? 0 : 1
                                gapLeadHeld: gapHandoff.heldIndex === slot.index
                                onHandToGap: gapHandoff.begin(slot.index)
                                // ...and back out of it at the gap's end (GapReturn).
                                returnOut: gapReturn.gapIndex === slot.index
                                returnHide: gapReturn.flying && gapReturn.nextIndex === slot.index
                                returnHeld: gapReturn.heldIndex === slot.index
                                revealAlpha: lyricsStack.lineReveal
                                lineOnly: LyricsService.lineOnly
                                // The whole line is sized from this (see card.px): type, leading,
                                // gaps and shadow all follow the card.
                                px: card.px
                                maxW: card.width - 40
                                cx: card.width / 2
                                cy: card.midY
                            }
                        }
                    }

                    // A message in the middle when there is nothing to sing.
                    LyricsLine {
                        theme: win.mt
                        darkMode: win.darkMode
                        visible: win.message !== ""
                        still: true
                        z: 3
                        text: win.message
                        px: 30
                        d: 0
                        playing: true
                        maxW: card.width - 40
                        cx: card.width / 2
                        cy: card.midY
                    }

                }

                // ===== searching for the lyrics =====
                // The interlude's own three sticker diamonds (the same InterludeDots component
                // the real gap lines use). While the words are on their way, their one-by-one
                // entrance plays forward then reverses in a loop, with no fill phase.
                // When the words arrive, look at where the player actually is:
                //   - still inside a blank/gap line (an intro) -> the same beads blend into the
                //     real gap's coloured progress, continuing at the current playback position;
                //   - already in a sung line (no intro, or the search took a while) -> the three
                //     beads gather into one, and that diamond flies onto the line's hopping
                //     marker (LyricsLine.handoffActive) instead of disappearing over the text.
                InterludeDots {
                    id: lyricsSearch
                    visible: (phase >= 1 && phase <= 3) || phase === 5 || phase === 6
                    z: 3
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Math.round(card.midY - height / 2)
                    theme: win.mt
                    px: card.px
                    outlineColor: win.darkMode ? Qt.darker(win.mt.colBorder, 1.35) : win.mt.colBorder
                    shapeA: win.mt.accentMint
                    shapeB: win.mt.accentCyan
                    flashA: win.mt.accentCyan
                    flashB: win.mt.accentMint
                    seed: 0
                    playing: lyricsSearch.phase === 1 || lyricsSearch.phase === 3
                        || lyricsSearch.phase === 5 || lyricsSearch.phase === 6
                        || win.playing || win.demo
                    paintClock: lyricsSearch.phase === 2 ? win.displayT : win.clockT
                    mergeK: lyricsSearch.phase === 3 ? lyricsSearch.mergeEase : 0

                    // 0 hidden | 1 searching loop | 2 following the real gap | 3 merging
                    // 4 flight | 5 not found (dim and fall away) | 6 centre Q-bounce
                    property int phase: 0
                    property real loopT: 0
                    property int gapIndex: -1
                    property int targetIndex: -1
                    property real blend: 0
                    property real mergeT: 0
                    property real popT: 0
                    property real flyT: 0
                    property real failT: 0
                    property real searchT: 0
                    property bool failPending: false
                    property bool mergePending: false
                    property int flightHold: 0
                    property var fromEnter: [0, 0, 0]
                    property var fromScale: [0, 0, 0]
                    property real fromFloat: 0
                    property var fromFill: [1, 1, 1]
                    property real fromGroup: 1
                    property real fromExit: 0

                    function outExpo(x) {
                        const u = Math.max(0, Math.min(1, x))
                        if (u >= 1)
                            return 1
                        // ...with a damped start: over the first quarter the speed builds from 0 (smoothstep
                        // ramp), so it does not leave with a jolt; the brake after it is unchanged.
                        const r = Math.min(1, u / 0.25)
                        return (1 - Math.pow(2, -10 * u)) / (1 - Math.pow(2, -10)) * r * r * (3 - 2 * r)
                    }
                    function smoothBlend(u) {
                        const x = Math.max(0, Math.min(1, u))
                        return x * x * (3 - 2 * x)
                    }
                    function outBack(u, s) {
                        const x = Math.max(0, Math.min(1, u))
                        const c1 = s === undefined ? 1.70158 : s
                        const c3 = c1 + 1
                        return 1 + c3 * Math.pow(x - 1, 3) + c1 * Math.pow(x - 1, 2)
                    }
                    function mixArr(a, b, k) {
                        return [a[0] + (b[0] - a[0]) * k,
                                a[1] + (b[1] - a[1]) * k,
                                a[2] + (b[2] - a[2]) * k]
                    }
                    readonly property real mergeDur: 0.24
                    readonly property real flyDur: 0.44
                    readonly property real failDur: 0.78
                    readonly property real mergeP: Math.max(0, Math.min(1, mergeT / mergeDur))
                    // Exponential brake: the side beads are thrown into the middle one.
                    readonly property real mergeEase: outExpo(mergeP)
                    readonly property real flyP: Math.max(0, Math.min(1, flyT / flyDur))
                    // Search loop: the original one-by-one entrance / one-by-one shrink,
                    // but both passes run left to right instead of playing the entrance backwards.
                    readonly property real loopCycle: 1.74
                    readonly property real loopEntryStagger: 0.14
                    readonly property real loopEntryDur: 0.45
                    readonly property real loopExitStart: 1.12
                    readonly property real loopExitStagger: 0.12
                    readonly property real loopExitDur: 0.38
                    readonly property real loopFullAt: 2 * loopEntryStagger + loopEntryDur
                    // Search gets dimmer the longer it takes, ending at the same unfilled pale film
                    // the real interlude starts with (fillK = 0) instead of a washed-out colour.
                    readonly property real searchDim: smoothBlend(Math.max(0, Math.min(1,
                        (searchT - 0.60) / 4.20)))
                    readonly property var searchState: {
                        const enter = [0, 0, 0]
                        const scale = [0, 0, 0]
                        const fk = 1 - searchDim
                        for (let i = 0; i < 3; i++) {
                            const ep = Math.max(0, Math.min(1,
                                (loopT - i * loopEntryStagger) / loopEntryDur))
                            const xp = Math.max(0, Math.min(1,
                                (loopT - loopExitStart - i * loopExitStagger) / loopExitDur))
                            const v = smoothBlend(ep) * (1 - smoothBlend(xp))
                            enter[i] = v
                            scale[i] = v
                        }
                        // Started from the diamond: the middle bead IS the diamond, there from the
                        // first frame; it keeps the loop's own timing from its exit on.
                        if (fromDiamond && searchT < loopEntryStagger + loopEntryDur) {
                            enter[1] = 1
                            scale[1] = 1
                        }
                        return { enter: enter, scale: scale, fill: [fk, fk, fk],
                                 groupScale: 1, exitPhase: 0, floatK: 0 }
                    }
                    readonly property var realGapState: {
                        if (gapIndex < 0 || !win.lines[gapIndex])
                            return null
                        const cur = win.lines[gapIndex]
                        const next = win.lines[gapIndex + 1]
                        return LM.interludeState(win.displayT, cur.t, win.endOf(gapIndex),
                            next ? next.t : 0, win.rushAfter(gapIndex), win.rate,
                            win.playing || win.demo, win.curIndex === gapIndex, -1)
                    }
                    readonly property var gapBlendState: {
                        const st = realGapState
                        if (!st)
                            return null
                        const k = smoothBlend(blend)
                        return {
                            enter: mixArr(fromEnter, st.enter, k),
                            scale: mixArr(fromScale, st.enter, k),
                            fill: mixArr(fromFill, st.fill, k),
                            groupScale: fromGroup + (st.groupScale - fromGroup) * k,
                            exitPhase: fromExit + (st.exitPhase - fromExit) * k,
                            floatK: fromFloat * (1 - k)
                        }
                    }
                    readonly property var mergeView: {
                        const enter = [0, 0, 0]
                        const scale = [0, 0, 0]
                        const fill = [0, 0, 0]
                        for (let i = 0; i < 3; i++) {
                            const center = i === 1
                            enter[i] = fromEnter[i] + (1 - fromEnter[i]) * mergeEase
                            // Continue from the loop's current sizes (no snap): the sides shrink
                            // to nothing while moving in; the centre settles to full size.
                            const target = center ? 1 : 0
                            scale[i] = fromScale[i] + (target - fromScale[i]) * mergeEase
                            fill[i] = fromFill[i] + (1 - fromFill[i]) * mergeEase
                        }
                        return { enter: enter, scale: scale, fill: fill,
                                 groupScale: 1, exitPhase: 0, floatK: 0, dropK: 0 }
                    }
                    readonly property real popDur: 0.36
                    readonly property var popView: ({
                        enter: [0, 1, 0], scale: [0, 1, 0], fill: [1, 1, 1],
                        groupScale: 1, exitPhase: 0, floatK: 0, dropK: 0
                    })
                    // Not found: settle the three beads back to full, dim them, then let them fall
                    // away left to right under gravity and fade out.
                    readonly property var failState: {
                        const enter = [0, 0, 0]
                        const scale = [0, 0, 0]
                        const drop = [0, 0, 0]
                        const fromF = fromFill && fromFill[0] !== undefined ? fromFill[0] : 1
                        const fk = fromF * (1 - smoothBlend(Math.min(1, failT / 0.14)))
                        for (let i = 0; i < 3; i++) {
                            const fe = fromEnter && fromEnter[i] !== undefined ? fromEnter[i] : 0
                            const fs = fromScale && fromScale[i] !== undefined ? fromScale[i] : fe
                            const kd = Math.max(0, Math.min(1,
                                (failT - (0.03 + i * 0.13)) / 0.42))
                            const fade = 1 - smoothBlend(Math.max(0, Math.min(1,
                                (kd - 0.25) / 0.75)))
                            enter[i] = fe * fade
                            scale[i] = fs
                            drop[i] = kd * kd
                        }
                        return { enter: enter, scale: scale, fill: [fk, fk, fk],
                                 groupScale: 1, exitPhase: 0, floatK: 0, dropK: drop }
                    }
                    readonly property var viewState: phase === 1 ? searchState
                        : phase === 2 ? (gapBlendState || searchState)
                        : phase === 3 ? mergeView
                        : phase === 5 ? failState
                        : phase === 6 ? popView : null
                    enterK: viewState ? viewState.enter : [0, 0, 0]
                    scaleK: viewState && viewState.scale ? viewState.scale : null
                    floatK: viewState && viewState.floatK !== undefined ? viewState.floatK : 0
                    dropK: viewState && viewState.dropK ? viewState.dropK : 0
                    fillK: viewState ? viewState.fill : [1, 1, 1]
                    groupScale: viewState ? viewState.groupScale : 1
                    exitPhase: viewState ? viewState.exitPhase : 0

                    // One-way entrance loop: appear one by one, hold, lift/dissolve, repeat.
                    FrameAnimation {
                        running: lyricsSearch.phase === 1
                        onTriggered: {
                            const dt = Math.max(0.001, Math.min(0.05, frameTime))
                            lyricsSearch.searchT += dt
                            // When lyrics have landed, run the remaining search cycle a bit faster
                            // to reach the full three-bead frame; merge starts from that equal state.
                            lyricsSearch.loopT += dt * (lyricsSearch.mergePending ? 2.4 : 1.0)
                            if (lyricsSearch.loopT >= lyricsSearch.loopCycle)
                                lyricsSearch.loopT -= lyricsSearch.loopCycle
                            if (lyricsSearch.failPending
                                    && lyricsSearch.loopT >= lyricsSearch.loopFullAt
                                    && lyricsSearch.loopT < lyricsSearch.loopExitStart) {
                                lyricsSearch.failPending = false
                                lyricsSearch.snapshot()
                                lyricsSearch.failT = 0
                                lyricsSearch.phase = 5
                            }
                            if (lyricsSearch.mergePending
                                    && lyricsSearch.loopT >= lyricsSearch.loopFullAt
                                    && lyricsSearch.loopT < lyricsSearch.loopExitStart) {
                                lyricsSearch.mergePending = false
                                lyricsSearch.snapshot()
                                lyricsSearch.mergeT = 0
                                lyricsSearch.popT = 0
                                lyricsSearch.phase = 3
                            }
                        }
                    }
                    FrameAnimation {
                        running: lyricsSearch.phase === 2
                        onTriggered: {
                            const dt = Math.max(0.001, Math.min(0.05, frameTime))
                            if (lyricsSearch.blend < 1)
                                lyricsSearch.blend = Math.min(1, lyricsSearch.blend + dt / 0.22)
                            const cur = lyricsSearch.gapIndex >= 0 ? win.lines[lyricsSearch.gapIndex] : null
                            if (!cur || win.curIndex !== lyricsSearch.gapIndex
                                    || String(cur.text || "").trim() !== "")
                                lyricsSearch.stopTakeover()
                        }
                    }
                    FrameAnimation {
                        running: lyricsSearch.phase === 3
                        onTriggered: {
                            const dt = Math.max(0.001, Math.min(0.05, frameTime))
                            lyricsSearch.mergeT += dt
                            if (lyricsSearch.mergeT >= lyricsSearch.mergeDur) {
                                lyricsSearch.mergeT = lyricsSearch.mergeDur
                                lyricsSearch.popT = 0
                                lyricsSearch.phase = 6
                                lyricsSearch.bounceCenter(360)
                            }
                        }
                    }
                    FrameAnimation {
                        running: lyricsSearch.phase === 6
                        onTriggered: {
                            const dt = Math.max(0.001, Math.min(0.05, frameTime))
                            lyricsSearch.popT += dt
                            if (lyricsSearch.popT >= lyricsSearch.popDur) {
                                lyricsSearch.popT = lyricsSearch.popDur
                                lyricsSearch.flyT = 0
                                lyricsSearch.flightHold = 0
                                lyricsSearch.phase = 4
                                lyricsHandoff.begin()
                                lyricsStack.hideContent()
                            }
                        }
                    }
                    FrameAnimation {
                        running: lyricsSearch.phase === 5
                        onTriggered: {
                            const dt = Math.max(0.001, Math.min(0.05, frameTime))
                            lyricsSearch.failT += dt
                            if (lyricsSearch.failT >= lyricsSearch.failDur) {
                                lyricsSearch.failT = 0
                                lyricsSearch.phase = 0
                            }
                        }
                    }
                    function snapshot() {
                        const st = lyricsSearch.searchState
                        lyricsSearch.fromEnter = st.enter.slice()
                        lyricsSearch.fromScale = st.scale.slice()
                        lyricsSearch.fromFloat = (st.floatK && st.floatK[0] !== undefined)
                            ? Math.max(st.floatK[0], st.floatK[1], st.floatK[2]) : 0
                        lyricsSearch.fromFill = st.fill.slice()
                        lyricsSearch.fromGroup = st.groupScale
                        lyricsSearch.fromExit = st.exitPhase
                    }
                    // ----- a track change starting the search from what was on screen -----
                    // The diamond on its word becomes the middle bead (flying there, its size and
                    // tilt changing to the bead's on the way) and the side beads grow out of it; a
                    // gap's three beads simply carry on as the search beads.
                    property bool fromDiamond: false
                    property bool swapOut: false
                    property real srcX: 0
                    property real srcY: 0
                    property real srcK: 1
                    property real srcRot: 0
                    property var slots: []
                    readonly property real swapFlyDur: 0.45
                    readonly property real fly: (fromDiamond && phase === 1)
                        ? outExpo(searchT / swapFlyDur) : 1
                    readonly property bool sprouting: fromDiamond && phase === 1 && searchT < 0.9
                    function foldTilt(a) {
                        const r = ((a % 90) + 90) % 90
                        return r > 45 ? r - 90 : r
                    }
                    function beginFromSwap() {
                        if (win.demo || lyricsSearch.phase !== 0)
                            return
                        const slot = win.curIndex >= 0 ? lineRepeater.itemAt(win.curIndex) : null
                        const line = slot ? slot.item : null
                        if (!line)
                            return
                        if (line.blank) {
                            if (!line.isCur)
                                return
                            lyricsSearch.startSearch()
                            // The gap's beads are all in: the loop goes on from its full frame.
                            lyricsSearch.loopT = lyricsSearch.loopFullAt
                            return
                        }
                        const d = lyricsSearch.diamondOf(line)
                        if (d)
                            lyricsSearch.beginFromPoint(d)
                    }
                    // Where a line's diamond stands on the card right now, its size against a
                    // search bead's and its tilt - or null when it has none worth carrying.
                    function diamondOf(line) {
                        if (!line || line.blank || LyricsService.lineOnly || !line.markerItem
                                || line.markerScreenOpacity < 0.3)
                            return null
                        const m = line.markerItem
                        // Its standing point, without any fade-out slide.
                        const p = line.holderItem.mapToItem(card, line.markerStandX, line.markerStandY)
                        const p0 = m.mapToItem(card, 0, 0)
                        const q0 = m.mapToItem(card, 100, 0)
                        const q = Qt.point(p.x + q0.x - p0.x, p.y + q0.y - p0.y)
                        const k = Math.hypot(q.x - p.x, q.y - p.y) / 100
                        return {
                            x: p.x, y: p.y,
                            k: Math.round(line.px * 0.32) * k / Math.max(1, Math.round(card.px * 0.3)),
                            rot: Math.atan2(q.y - p.y, q.x - p.x) * 180 / Math.PI
                        }
                    }
                    // The search starts out of that diamond: it becomes the middle bead.
                    function beginFromPoint(d) {
                        lyricsSearch.startSearch()
                        lyricsSearch.srcX = d.x
                        lyricsSearch.srcY = d.y
                        lyricsSearch.srcK = d.k
                        lyricsSearch.srcRot = lyricsSearch.foldTilt(d.rot)
                        lyricsSearch.slots = [lyricsSearch.beadCenterIn(card, 0),
                            lyricsSearch.beadCenterIn(card, 1), lyricsSearch.beadCenterIn(card, 2)]
                        lyricsSearch.fromDiamond = true
                        lyricsSearch.swapOut = true
                    }
                    onPhaseChanged: {
                        if (lyricsSearch.phase !== 1) {
                            lyricsSearch.fromDiamond = false
                            lyricsSearch.swapOut = false
                        }
                    }
                    readonly property real midOffX: (fromDiamond && slots.length === 3 && phase === 1)
                        ? (srcX - slots[1].x) * (1 - fly) : 0
                    readonly property real midOffY: (fromDiamond && slots.length === 3 && phase === 1)
                        ? (srcY - slots[1].y) * (1 - fly) - Math.sin(Math.PI * fly) * card.px * 0.55 : 0
                    offX: {
                        if (!lyricsSearch.fromDiamond || lyricsSearch.phase !== 1 || lyricsSearch.slots.length !== 3)
                            return null
                        const e = lyricsSearch.searchState.enter
                        const o = [0, lyricsSearch.midOffX, 0]
                        if (lyricsSearch.sprouting) {
                            const mx = lyricsSearch.slots[1].x + lyricsSearch.midOffX
                            o[0] = (mx - lyricsSearch.slots[0].x) * (1 - e[0])
                            o[2] = (mx - lyricsSearch.slots[2].x) * (1 - e[2])
                        }
                        return o
                    }
                    offY: {
                        if (!lyricsSearch.fromDiamond || lyricsSearch.phase !== 1 || lyricsSearch.slots.length !== 3)
                            return null
                        const e = lyricsSearch.searchState.enter
                        const o = [0, lyricsSearch.midOffY, 0]
                        if (lyricsSearch.sprouting) {
                            o[0] = lyricsSearch.midOffY * (1 - e[0])
                            o[2] = lyricsSearch.midOffY * (1 - e[2])
                        }
                        return o
                    }
                    sizeK: ((fromDiamond && phase === 1 && fly < 1) ? [1, srcK + (1 - srcK) * fly, 1] : null)
                    rotK: ((fromDiamond && phase === 1 && fly < 1) ? [0, srcRot * (1 - fly), 0] : null)

                    function startSearch() {
                        lyricsSearch.fromDiamond = false
                        lyricsSearch.phase = 1
                        lyricsSearch.loopT = 0
                        lyricsSearch.gapIndex = -1
                        lyricsSearch.targetIndex = -1
                        lyricsSearch.blend = 0
                        lyricsSearch.mergeT = 0
                        lyricsSearch.popT = 0
                        lyricsSearch.flyT = 0
                        lyricsSearch.failT = 0
                        lyricsSearch.searchT = 0
                        lyricsSearch.failPending = false
                        lyricsSearch.mergePending = false
                        lyricsSearch.flightHold = 0
                        lyricsSearch.fromFloat = 0
                    }
                    function stopTakeover() {
                        lyricsSearch.fromDiamond = false
                        lyricsSearch.swapOut = false
                        lyricsSearch.phase = 0
                        lyricsSearch.gapIndex = -1
                        lyricsSearch.blend = 0
                    }
                    function scheduleResolve() {
                        if (lyricsSearch.phase === 1)
                            Qt.callLater(lyricsSearch.resolve)
                    }
                    function resolve() {
                        // Not while the old song is still being let go: a search started at the swap
                        // would otherwise "resolve" onto the outgoing lines.
                        if (lyricsSearch.phase !== 1 || win.lyricsLoading || lyricsStack.trackSwapping)
                            return
                        const lines = win.lines
                        if (lines.length === 0) {
                            // LyricsService flips status to "ready" BEFORE the segmented
                            // lines are published. Do not tear the diamonds down in that gap:
                            // dropping phase here makes finishTrackSwap fall back to its 300 ms
                            // trackIn fade, which is the "fade out" handover that was reported.
                            // Wait for onLinesChanged unless this is a real empty result.
                            const st = LyricsService.status
                            if (st === "none" || st === "offline"
                                    || st === "instrumental" || st === "idle") {
                                // Let the loop reach a frame with all three beads on
                                // stage first; then dim and drop all three together.
                                lyricsSearch.failPending = true
                            }
                            return
                        }
                        const idx = win.curIndex >= 0 ? win.curIndex : LM.lineIndexAt(lines, win.clockT)
                        const cur = idx >= 0 ? lines[idx] : null
                        const inGap = !!cur && String(cur.text || "").trim() === ""
                        if (inGap) {
                            lyricsSearch.snapshot()
                            lyricsSearch.gapIndex = idx
                            lyricsSearch.blend = 0
                            lyricsSearch.phase = 2
                            lyricsStack.revealContent()
                        } else {
                            lyricsSearch.targetIndex = idx
                            lyricsSearch.mergeT = 0
                            lyricsSearch.popT = 0
                            lyricsSearch.flyT = 0
                            lyricsSearch.flightHold = 0
                            // Wait for the search loop's all-three-equal frame, then merge.
                            lyricsSearch.mergePending = true
                        }
                    }

                    Connections {
                        target: win
                        function onLyricsLoadingChanged() {
                            // Already searching (started at the swap, from the diamond): keep going.
                            if (win.lyricsLoading && lyricsSearch.phase !== 1)
                                lyricsSearch.startSearch()
                            else if (win.lyricsLoading)
                                return
                            else
                                lyricsSearch.scheduleResolve()
                        }
                    }
                    Connections {
                        target: LyricsService
                        function onLinesChanged() {
                            lyricsSearch.scheduleResolve()
                        }
                        function onStatusChanged() {
                            lyricsSearch.scheduleResolve()
                        }
                    }
                    Component.onCompleted: {
                        if (win.lyricsLoading)
                            lyricsSearch.startSearch()
                    }
                }

                // ===== the diamond flying into an interlude's first bead =====
                GapHandoff {
                    id: gapHandoff
                    z: 3
                    stage: card
                    lineAt: function (i) {
                        const s = lineRepeater.itemAt(i)
                        return s ? s.item : null
                    }
                    curIndex: win.curIndex
                    lines: win.lines
                    allowed: lyricsSearch.phase === 0 && !win.seekSwitching && !lyricsStack.trackSwapping
                        && !LyricsService.lineOnly && LyricsService.markerJump
                    theme: win.mt
                    px: card.px
                }

                GapReturn {
                    id: gapReturn
                    z: 3
                    stage: card
                    lineAt: function (i) {
                        const s = lineRepeater.itemAt(i)
                        return s ? s.item : null
                    }
                    curIndex: win.curIndex
                    lines: win.lines
                    t: win.displayT
                    midX: card.width / 2
                    midY: card.midY
                    allowed: gapHandoff.allowed
                    theme: win.mt
                    px: card.px
                }

                // ===== no-intro handoff controller =====
                // Non-visual. It spring-drives the CURRENT line's real marker (LyricsLine.handoffActive)
                // toward that marker's own normal position. No second diamond object or layer exists;
                // if the line changes mid-flight the same card-space point is handed to the new line's
                // marker, so the physical bead continues without switching artwork.
                Item {
                    id: lyricsHandoff
                    visible: false

                    property Item targetLine: null
                    property real hx: card.width / 2
                    property real hy: card.midY
                    property real elapsed: 0
                    property real drawScale: startScale
                    property real drawRot: 0
                    property real targetX: card.width / 2
                    property real targetY: card.midY
                    property real targetScale: startScale
                    property real targetRot: 0
                    property real markerOpacity: 1
                    property bool revealStarted: false
                    // where the flight starts: the card's middle after the search beads merge, or a
                    // diamond's own place when it is carried across a same-song replacement
                    property real fromX: card.width / 2
                    property real fromY: card.midY
                    property real fromScale: startScale
                    property real fromRot: 0

                    readonly property real startScale: Math.round(card.px * 0.3)
                        / Math.max(1, Math.round(card.px * 0.32))
                    readonly property real flightDur: 0.28
                    readonly property real popDur: 0.26

                    function easeOutBack(u, overshoot) {
                        const x = Math.max(0, Math.min(1, u))
                        const c1 = overshoot === undefined ? 1.70158 : overshoot
                        const c3 = c1 + 1
                        return 1 + c3 * Math.pow(x - 1, 3) + c1 * Math.pow(x - 1, 2)
                    }

                    function begin() {
                        targetLine = null
                        hx = card.width / 2
                        hy = card.midY
                        elapsed = 0
                        drawScale = startScale
                        drawRot = 0
                        targetX = card.width / 2
                        targetY = card.midY
                        targetScale = startScale
                        targetRot = 0
                        markerOpacity = 1
                        revealStarted = false
                        fromX = card.width / 2
                        fromY = card.midY
                        fromScale = startScale
                        fromRot = 0
                    }
                    function beginFrom(x, y, scale, rot) {
                        begin()
                        fromX = x; fromY = y; fromScale = scale; fromRot = rot
                        hx = x; hy = y; drawScale = scale; drawRot = rot
                    }

                    FrameAnimation {
                        running: lyricsSearch.phase === 4
                        onTriggered: {
                            const dt = Math.max(0.001, Math.min(0.05, frameTime))
                            const slot = win.curIndex >= 0 ? lineRepeater.itemAt(win.curIndex) : null
                            const line = slot ? slot.item : null
                            if (line) {
                                lyricsHandoff.targetLine = line
                                lyricsHandoff.targetX = line.markerScreenX
                                lyricsHandoff.targetY = line.markerScreenY
                                lyricsHandoff.targetScale = line.markerScreenScale
                                lyricsHandoff.targetRot = line.markerScreenRotation
                                lyricsHandoff.markerOpacity = line.markerScreenOpacity
                            }

                            lyricsHandoff.elapsed += dt
                            // Fixed-duration ballistic arc to the live marker position. The old
                            // spring chased a moving target and had to snap at the end; this is
                            // exact on the last frame (the ease-out has zero velocity there).
                            const p = Math.max(0, Math.min(1,
                                lyricsHandoff.elapsed / lyricsHandoff.flightDur))
                            // Exponential brake into the word; the arc follows the same progress.
                            const e = lyricsSearch.outExpo(p)
                            const sx = lyricsHandoff.fromX
                            const sy = lyricsHandoff.fromY
                            // Its own arc gives way while the diamond it flies into is up in a hop:
                            // that hop is already in the target, and two arcs make two humps.
                            const air = line ? Math.max(0, Math.min(1, line.markerLiftNow / (line.px * 0.30))) : 0
                            const arc = Math.sin(Math.PI * e) * card.px * 0.55 * (1 - air * air * (3 - 2 * air))
                            lyricsHandoff.hx = sx + (lyricsHandoff.targetX - sx) * e
                            lyricsHandoff.hy = sy + (lyricsHandoff.targetY - sy) * e - arc
                            lyricsHandoff.drawScale = lyricsHandoff.fromScale
                                + (lyricsHandoff.targetScale - lyricsHandoff.fromScale) * e
                            lyricsHandoff.drawRot = lyricsHandoff.fromRot
                                + (lyricsHandoff.targetRot - lyricsHandoff.fromRot) * e
                            if (!lyricsHandoff.revealStarted
                                    && (lyricsHandoff.hy < lyricsHandoff.fromY - card.px * 0.55
                                        || lyricsHandoff.elapsed > (lyricsHandoff.fromX === card.width / 2 ? 0.50 : 0.08))) {
                                lyricsHandoff.revealStarted = true
                                lyricsStack.revealContent()
                            }

                            if (p >= 1) {
                                lyricsHandoff.hx = lyricsHandoff.targetX
                                lyricsHandoff.hy = lyricsHandoff.targetY
                                lyricsHandoff.drawScale = lyricsHandoff.targetScale
                                lyricsHandoff.drawRot = lyricsHandoff.targetRot
                                if (lyricsHandoff.markerOpacity > 0.98
                                        || lyricsHandoff.elapsed > 1.2) {
                                    if (!lyricsHandoff.revealStarted) {
                                        lyricsHandoff.revealStarted = true
                                        lyricsStack.revealContent()
                                    }
                                    lyricsSearch.phase = 0
                                    lyricsSearch.targetIndex = -1
                                }
                            }
                        }
                    }
                }

                // Point at the lyrics: the sync keys appear even with widgets locked,
                // but stay hidden while arranging widgets in Edit Desktop.
                HoverHandler {
                    id: hover
                }

                readonly property bool keysOn: hover.hovered && !EditMode.active
                    && !win.demo

                // Built only while pointed at (and while they fade out): four stickers are 56
                // text items that would otherwise sit there, unseen, for the whole song.
                Loader {
                    id: syncKeys
                    z: 3
                    active: card.keysOn || syncKeys.opacity > 0.01
                    opacity: card.keysOn ? 1 : 0
                    visible: opacity > 0.01
                    x: Math.round((card.width - width) / 2)
                    y: card.height - 70

                    Behavior on opacity {
                        NumberAnimation { duration: 180 }
                    }

                    sourceComponent: Row {
                        spacing: 16

                        LyricsKey {
                            label: "<< earlier"
                            theme: win.mt
                            visible: win.lines.length > 0
                            onClicked: LyricsService.nudge(100)
                        }

                        // This song's nudge; a click clears it.
                        LyricsKey {
                            label: (LyricsService.trackOffsetMs > 0 ? "+" : "") + (LyricsService.trackOffsetMs / 1000).toFixed(1) + " s"
                            theme: win.mt
                            visible: win.lines.length > 0
                            onClicked: LyricsService.setTrackOffset(0)
                        }

                        LyricsKey {
                            label: "later >>"
                            theme: win.mt
                            visible: win.lines.length > 0
                            onClicked: LyricsService.nudge(-100)
                        }

                        // Where the words come from, and what each provider found (LyricsSources.qml).
                    }
                }

                // Left Icon: Always on top (Pin)
                LyricsToggleIcon {
                    id: pinBtn
                    z: 11
                    x: trackTag.x - width - 12
                    y: trackTag.y + Math.round((trackTag.height - height) / 2)
                    visible: trackTag.visible && !win.demo
                    theme: win.mt
                    icon: "pin.svg"
                    tilt: true
                    on: LyricsService.alwaysOnTop
                    onColor: mt.accentCyan
                    onClicked: LyricsService.toggleAlwaysOnTop()
                }

                // Right Icon: Translation toggle
                LyricsToggleIcon {
                    id: transBtn
                    z: 11
                    x: trackTag.x + trackTag.width + 12
                    y: trackTag.y + Math.round((trackTag.height - height) / 2)
                    visible: trackTag.visible && !win.demo
                    theme: win.mt
                    icon: "earth.svg"
                    // Dead when no source has a translation for this track (it turns on and moves
                    // the source itself when one does).
                    usable: LyricsService.translationAvailable
                    on: usable && LyricsService.showTranslation
                    onColor: mt.accentMint
                    hoverColor: mt.accentCyan
                    onClicked: LyricsService.toggleTranslation()
                }

                // What is playing, small, under the lyrics.
                LyricsWord {
                    id: trackTag
                    theme: win.mt
                    outlineColor: win.darkMode ? Qt.darker(win.mt.colBorder, 1.35) : win.mt.colBorder
                    visible: win.tag !== ""
                    text: win.tag
                    pixelSize: 15
                    // It opens the source list, and stays lit while that list is open - the menu
                    // belongs to it.
                    readonly property bool active: trackTagArea.containsMouse || LyricsService.pickerOpen
                    property real lift: trackTagArea.pressed ? 0.8 : (trackTag.active ? -1.5 : 0)
                    opacity: trackTagArea.pressed ? 0.94 : (trackTag.active ? 1.0 : 0.78)
                    fillColor: trackTag.active ? mt.accentMint : "#FFFFFF"
                    scale: trackTagArea.pressed ? 0.95 : (trackTag.active ? 1.04 : 1)
                    transformOrigin: Item.Center
                    transform: Translate { y: trackTag.lift }
                    x: Math.round((card.width - width) / 2)
                    y: card.height - height - 2

                    Behavior on fillColor {
                        ColorAnimation { duration: 180; easing.type: Easing.OutCubic }
                    }
                    Behavior on opacity {
                        NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
                    }
                    Behavior on scale {
                        NumberAnimation {
                            duration: trackTagArea.pressed ? 90 : 200
                            easing.type: trackTagArea.pressed ? Easing.OutQuad : Easing.OutCubic
                        }
                    }
                    Behavior on lift {
                        NumberAnimation {
                            duration: trackTagArea.pressed ? 80 : 180
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                MouseArea {
                    id: trackTagArea
                    z: 10
                    anchors.fill: trackTag
                    anchors.margins: -8
                    enabled: !win.demo && !LyricsService.debug && win.trackTitle !== ""
                    hoverEnabled: true
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    acceptedButtons: Qt.LeftButton
                    preventStealing: true
                    propagateComposedEvents: true
                    onPressed: mouse => {
                        mouse.accepted = true
                    }
                    onClicked: {
                        LyricsService.togglePicker(win.screen ? win.screen.name : "",
                            card.x + card.width / 2, card.y, card.height)
                    }
                }
            }
        }
    }
    }
}
