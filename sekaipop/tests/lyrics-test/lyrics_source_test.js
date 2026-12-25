// The lyrics widget is wired into the shell the way every desktop widget is, and the
// pieces agree with each other. Quickshell can't run here, so the rules are read from
// source. Run: node lyrics_source_test.js
const fs = require("fs"), assert = require("assert"), path = require("path")
const read = f => fs.readFileSync(path.join(__dirname, "..", "..", f), "utf8")
const W = read("modules/sekai/desktopWidgets/LyricsWidget.qml")
const Ln = read("modules/sekai/desktopWidgets/LyricsLine.qml")
const Wd = read("modules/sekai/desktopWidgets/LyricsWord.qml")
const S = read("services/LyricsService.qml")
const shell = read("shell.qml")
const em = read("services/EditMode.qml")

// ---- transparent: nothing is drawn behind the words ----
assert.ok(/color: "transparent"/.test(W), "the window is transparent")
assert.ok(!/Pill\b|Rectangle\s*\{[^}]*fillColor/.test(W), "no housing / card behind the lyrics")
assert.ok(!/\bRectangle\b/.test(W), "the widget draws no rectangle at all")

// ---- the window follows the other desktop widgets ----
assert.ok(/WlrLayershell\.namespace: "sekaipop-lyrics"/.test(W))
assert.ok(/WlrLayershell\.keyboardFocus: WlrKeyboardFocus\.None/.test(W), "it never takes the keyboard")
assert.ok(/FocusGate\s*\{[^}]*widgetId: "lyrics"/.test(W), "Focus Mode hides it")
assert.ok(/mask: Region\s*\{[\s\S]*?item: cardMask/.test(W) && /width: \(!win\.live\) \? 1 : /.test(W), "only the card takes clicks; the rest falls through")
assert.ok(/id: dragArea\s*\n\s*enabled: EditMode\.desktopDragAllowed \|\| chrome\.selected/.test(W), "the card can't be dragged while Lock all is on")
// The preview's widgetId became conditional (blank while the card is being cloned), so the value is
// no longer a bare literal - the wiring is what this asserts, not how it is spelled.
assert.ok(/EditChrome\s*\{[^}]*widgetId: "lyrics"/.test(W) && /EditPreview\s*\{[^}]*widgetId: [^\n]*"lyrics"/.test(W), "Edit Desktop knows it")
assert.ok(/visible: LyricsService\.loaded && \(win\.live \|\| EditMode\.active\)/.test(W), "not mapped while it is off")
// The pin (LyricsService.alwaysOnTop, the icon by the title) keeps the card up over a busy workspace,
// so the gate gained a second way to be satisfied. What is asserted is unchanged: nothing playing,
// no card.
assert.ok(/readonly property bool want: win\.switchedOn && \(gate\.show \|\| LyricsService\.alwaysOnTop\) && \(win\.present \|\| win\.demo\)/.test(W), "it goes away when nothing is playing")

// ---- the time ----
assert.ok(/LM\.observe\(win\.clk, polled/.test(W) && /p\.positionChanged\(\)/.test(W), "the position is polled and a clock runs in between")
assert.ok(!/LM\.retune/.test(W), "the old averaging clock is gone")
assert.ok(/LM\.clockReset\(0, Date\.now\(\)\)/.test(W) && /LM\.clockReset\(base, now\)/.test(W), "a new song and a pause / resume reset the clock's history")
assert.ok(/interval: 250/.test(W))
// win.animating was added later: the card can be up with the song playing and nothing in motion (a
// held line), and then the frame clock has no business running.
assert.ok(/FrameAnimation\s*\{\s*running: win\.live && win\.animating && \(win\.demo \|\| win\.playing\)/.test(W), "frames only run while something moves")
assert.ok(/LyricsService\.syncTotal \/ 1000/.test(W), "the nudges (the player's and this song's) are applied")
assert.ok(/LM\.pollTrust\(/.test(W), "a position that does not move is not trusted")
assert.ok(/readonly property string identSig/.test(W) && /onIdentSigChanged/.test(W) && !/onTrackSigChanged: \{\s*win\.clk/.test(W), "the clock restarts for a new song, not when the length arrives")
assert.ok(/onPlayingChanged:[\s\S]*?LM\.estimate\(win\.clk, now,/.test(W), "pause / resume keeps the clock's place even without a position from the player")
assert.ok(/LyricsKey\s*\{\s*label: "<< earlier"[\s\S]*?LyricsService\.nudge\(100\)/.test(W) && /LyricsService\.nudge\(-100\)/.test(W) && /LyricsService\.setTrackOffset\(0\)/.test(W), "the sync keys")
assert.ok(/keysOn: hover\.hovered && !EditMode\.active\s/.test(W), "the keys show when pointed at, not while editing")
assert.ok(/versionDiff/.test(W), "the tag says when the lyrics are for another cut")
assert.ok(/LM\.cursor\(win\.lines, win\.motionT, /.test(W) && /d: slot\.index - win\.lineCursor\(slot\.index\)/.test(W), "the lines follow the cursor")
assert.ok(/active: Math\.abs\(slot\.index - win\.base\) <= 2/.test(W), "only the lines near the middle are built")

// ---- the line ----
assert.ok(/LM\.takeover\(line\.d, line\.held\)/.test(Ln) && /LM\.tokens\(line\.text\)/.test(Ln) && /line\.hopP/.test(Ln) && /LM\.hit\(/.test(Ln), "the marker rides line.hopP and still stamps with LM.hit")
assert.ok(/(?:DiamondDot|MorphIndicator)/.test(Ln) && /Burst/.test(Ln), "the marker and the burst")
assert.ok(/litOn: !line\.still && \(line\.index === line\.curIndex \|\| line\.index === line\.curIndex - 1 \|\| line\.carried\)/.test(Ln), "the line on, the one before it and one that is still being sung keep the sung layer, no others")
assert.ok(!/localStorage/.test(Ln + W + S))
// ---- timing and ad libs ----
assert.ok(/LM\.songRate\(win\.lines\)/.test(W) && /LM\.sungSpan\(l\.text, room, win\.rate, known\)/.test(W), "a line is as long as the song's own rate says, or as its end stamp says")
assert.ok(/marks: .*\.marks/.test(W) && /bgText: .*\.bg\.text/.test(W) && /bgStart: .*\.bg\.t/.test(W), "the line is given its word timing and the voice that sings along")
assert.ok(/LM\.spansFor\(line\.toks, /.test(Ln) && /LM\.mainIndexes\(line\.toks\)/.test(Ln), "word times from the file when it has them; the marker over the tune's words")
assert.ok(/onKmChanged/.test(Ln) && !/onKChanged/.test(Ln) && /line\.mainIdx\[line\.km\]/.test(Ln), "the puff follows the marker, not the ad libs")
// The theme is read per window (mt) now that two monitors can carry two themes, and the cell settles
// on its colour once (baseLit) instead of spelling the branch out where it is used.
    assert.ok(/modelData\.adlib === true/.test(Ln) && /cell\.ad \? mt\.accentMint : line\.singerColor/.test(Ln) && /litColor: cell\.baseLit/.test(Ln), "ad libs have their own look")
    // The singer's colour is the line's: mint for the other side of a duet, cyan for the main voice.
    assert.ok(/readonly property color singerColor: line\.opposite \? mt\.accentMint : mt\.accentCyan/.test(Ln), "a duet line wears the second accent")
    // ...and it keeps the paint: a narrow window that leans mint, not a flat colour. Swapping two
    // accents alone looks the same either way, so the difference is how WIDE the window is.
    assert.ok(/duetTint/.test(Ln) && /holoB: line\.opposite \? line\.duetTint : mt\.accentMint/.test(Ln), "the duet keeps the paint over a narrow mint window")
    // The voice that sings along is spread by its own word times, not over the whole line.
    assert.ok(/LM\.spansFor\(line\.bgToks, line\.bgStart/.test(Ln) && /line\.bgMarks/.test(Ln), "the bg row keeps its own timing")
assert.ok(/LM\.tokens\(line\.bgText\)/.test(Ln) && /bgRow/.test(Ln), "a voice that sings along is a small row")
assert.ok(/property bool debug: false/.test(S) && /LyricsService\.debug/.test(W) && !/debug/.test(S.slice(S.indexOf("function snapshot"), S.indexOf("function restore"))), "the debug line is not saved")

// ---- fast entries ----
assert.ok(/LM\.foldEchoes\(LM\.parseLrc\(got\.synced/.test(S), "an echo that comes in during a line is folded into it as the lyrics are loaded")
assert.ok(/function bgEndOf/.test(W) && /bgEnd: win\.bgEndOf\(slot\.index\)/.test(W) && /property real bgEnd/.test(Ln), "the voice that sings along can outlast its line")
// a line that is leaving while it is still being sung is HELD (above the new line, strong, still singing),
// then lets go: the old fixed-size "busy" hold is gone, and the pieces agree with each other
assert.ok(!/\bbusy\b/.test(Ln), "the old fixed hold is gone")
// leaveAt and cursor now take the line rate as well: how long a line is held before it starts to
// climb is timed off how fast it is sung, not off a constant.
assert.ok(/function rushAfter\(i\)/.test(W) && /LM\.leaveAt\(l\.t, win\.lines\[i \+ 1\]\.t, win\.lead, win\.rate\)/.test(W) && /rush: win\.rushAfter\(slot\.index\)/.test(W) && /prevRush: win\.rushAfter\(slot\.index - 1\)/.test(W) && /prevEnd: slot\.index > 0 \? win\.endOf\(slot\.index - 1\) : 0/.test(W), "the widget tells each line how much it is held and how much the one before it is")
assert.ok(/function takeAfter\(i\)/.test(W) && /LM\.cursor\(win\.lines, win\.motionT, win\.lead, win\.nextRush, win\.rate, LyricsService\.motionStyle\)/.test(W) && /nextRush: win\.takeAfter\(win\.curIndex\)/.test(W), "the stack climbs a little longer for a takeover")
assert.ok(/LM\.landing\(line\.t - line\.lineStart, line\.entryRush\)/.test(Ln) && /1 \+ 0\.06 \* line\.land/.test(Ln), "the line that took over lands with a swell")
assert.ok(/readonly property bool carried:.*line\.index < line\.curIndex.*line\.t < line\.lineEnd/.test(Ln) && /readonly property bool singing: line\.isCur \|\| line\.carried/.test(Ln), "a line that was taken over is still singing: fill, marker and puff go on")
// (the squash now also passes the word's own character to LM.hit, so the guard and the call are no
// longer on one line - the check is for both halves, not for their layout.)
assert.ok(/line\.singing && line\.playing && line\.km >= 0/.test(Ln) && /line\.singing && line\.playing\)/.test(Ln) && /LM\.hit\(line\.sp, index, line\.t, \{/.test(Ln), "the diamonds and the squash follow a line that is still sung")
assert.ok(/l\.text === ""/.test(W) && /win\.lines\[i\]\.text === ""/.test(W), "a gap in the singing is never held or taken over")

// ---- the word ----
// The outline and shadow rings went with the legacy renderer: LyricsWord.qml is a loader that picks
// SmoothLyricsWord (the sticker shader, which draws its own edges) or LegacyLyricsWord (two ring taps),
// and the sung colour comes from the window's theme.
const Lgw = read("modules/sekai/desktopWidgets/LegacyLyricsWord.qml")
assert.ok(/model: 8/.test(Lgw) && /model: 4/.test(Lgw), "outline and shadow")
assert.ok(/mt\.accentCyan/.test(Wd), "the sung colour comes from the theme")

// ---- the service ----
assert.ok(/lrclib\.net\/api/.test(S) && /Lrclib-Client/.test(S))
// fetched with curl in a Process, like the rest of the shell (not XMLHttpRequest)
assert.ok(/"curl", "-sS", "-m", String\(secs \|\| 10\)/.test(S) && !/XMLHttpRequest/.test(S), "curl, as the weather does")
assert.ok(/interval: 12000/.test(S), "a call that hangs is given up")
assert.ok(/ctx\.answered = true/.test(S) && /status = "offline"/.test(S), "no answer at all is offline, and is not remembered as a miss")
assert.ok(/lyrics-cache\.sh/.test(S) && /lyrics-state\.sh/.test(S))
for (const f of ["scripts/state/lyrics-cache.sh", "scripts/state/lyrics-state.sh"])
    assert.ok(fs.existsSync(path.join(__dirname, "..", "..", f)), f + " exists")
assert.ok(/root\.shown = s\.shown === true/.test(S), "off until added")
assert.ok(/readonly property int syncTotal: root\.syncMs \+ root\.trackOffsetMs/.test(S), "the player-wide and the song's nudge add up")
assert.ok(/function setTrackOffset/.test(S) && /offsets: root\.offsets/.test(S), "a song's nudge is remembered")
assert.ok(/root\.versionDiff = /.test(S) && /got\.duration/.test(S), "the length the lyrics were made for is kept")
// only the artist, title, album and length go out
const urls = [...S.matchAll(/root\.base \+ "\/(get|search)\?/g)]
assert.strictEqual(urls.length, 3, "an exact lookup and two searches")
assert.ok(!/ctx\.(url|path)\b[^;]*encodeURIComponent|encodeURIComponent\(ctx\.url/.test(S))
assert.ok(!/ctx\.url\s*\)?\s*\+|encodeURIComponent\(ctx\.url/.test(S), "the file path is never sent")
assert.ok(/Date\.now\(\) - missed\.at < 600000/.test(S), "a miss is not asked again for ten minutes")

// ---- wired in ----
assert.ok(/id: lyricsGate/.test(shell) && /LyricsWidget \{\}/.test(shell) && /target: "lyrics"/.test(shell), "shell.qml: gate, loader, ipc")
for (const fn of ["toggle", "show", "hide", "nudge", "nudgeAll", "refresh", "debug", "resetPosition"])
    assert.ok(new RegExp('target: "lyrics"[\\s\\S]*?function ' + fn + "\\(").test(shell), "ipc lyrics " + fn)
assert.ok(/id: "lyrics", title: "Lyrics"/.test(em) && /LyricsService\.setShown\(true\)/.test(em) && /LyricsService\.setShown\(false\)/.test(em))
assert.ok(/lyrics: 1/.test(read("modules/common/functions/FocusMath.js")))
assert.ok(/service: LyricsService, skip: \["syncMs", "offsets"\]/.test(read("services/PresetWidgets.qml")))
for (const f of ["modules/sekai/settings/SettingsPageDesktop.qml", "modules/sekai/settings/SettingsPageQuick.qml"])
    assert.ok(/LyricsService\.setShown/.test(read(f)), f + " has the switch")

console.log("lyrics_source_test: all checks passed")

{
    const svc = fs.readFileSync(path.join(__dirname, "../../services/LyricsService.qml"), "utf8")
    for (const id of ["lyricsplus", "netease", "lrclib", "qq", "kugou"])
        assert.ok(new RegExp('\\{ id: "' + id + '"').test(svc), "provider " + id)
    assert.ok(/function gather/.test(svc) && /function finalize/.test(svc) && /LM\.chooseLyrics/.test(svc), "all are asked and the best chosen")
    assert.ok(/property string preferred: "auto"/.test(svc) && /source: root\.preferred/.test(svc), "the chosen provider is remembered")
    assert.ok(!/fromNet|upgradeWords/.test(svc), "the one-provider flow is gone")
    const sh = fs.readFileSync(path.join(__dirname, "../../shell.qml"), "utf8")
    assert.ok(/function source\(id: string\)/.test(sh) && /function sources\(\): string/.test(sh), "ipc lyrics source / sources")
}

{
    const P = fs.readFileSync(path.join(__dirname, "../../modules/sekai/desktopWidgets/LyricsSources.qml"), "utf8")
    const svc = fs.readFileSync(path.join(__dirname, "../../services/LyricsService.qml"), "utf8")
    const sh = fs.readFileSync(path.join(__dirname, "../../shell.qml"), "utf8")
    const W = fs.readFileSync(path.join(__dirname, "../../modules/sekai/desktopWidgets/LyricsWidget.qml"), "utf8")
    assert.ok(/WlrLayershell\.layer: WlrLayer\.Overlay/.test(P) && /visible: LyricsService\.pickerOpen/.test(P), "an overlay that exists only while open")
    assert.ok(/onPressed: LyricsService\.closePicker\(\)/.test(P) && /Keys\.onEscapePressed/.test(P), "a click elsewhere or Esc closes it")
    assert.ok(/win\.mainIds/.test(P) && /win\.restIds/.test(P), "one row per provider")
// Clicking a row pins the source for THIS song (setTrackSource); the global preference is chosen in
    // Settings -> Desktop, which builds its chooser from providers too (asserted below). Auto drops the pin.
    assert.ok(/LyricsService\.useAuto\(\)/.test(P) && /setTrackSource\(line\.modelData\.id, true\)/.test(P), "Auto and each provider can be picked, a click counting as a hand pick")
    for (const t of ["WORD BY WORD", "SYNCED", "Not found", "Unreachable", "Try again"])
        assert.ok(P.indexOf(t) >= 0, "row says " + t)
    assert.ok(/LyricsService\.sourceStates\[/.test(P), "each row shows what that provider found")
    assert.ok(/function openPicker/.test(svc) && /function togglePicker/.test(svc) && /property string sourceKind/.test(svc))
    assert.ok(/LyricsSources \{\}/.test(sh) && /active: LyricsService\.pickerOpen/.test(sh), "built in shell.qml only while open")
    assert.ok(/function picker\(\): void/.test(sh), "ipc lyrics picker")
// The entry point became the song title itself (the tag under the words), which is where the eye
    // already is; the key that used to sit beside it is gone.
    assert.ok(/id: trackTagArea/.test(W) && /LyricsService\.togglePicker\(/.test(W), "clicking the song title opens it")
}

// ---- Apple Music (Spicy Lyrics) first, then the rest in the order they were asked for; changeable ----
{
    const svc = fs.readFileSync(path.join(__dirname, "../../services/LyricsService.qml"), "utf8")
    const sets = fs.readFileSync(path.join(__dirname, "../../modules/sekai/settings/SettingsPageDesktop.qml"), "utf8")
    const P = fs.readFileSync(path.join(__dirname, "../../modules/sekai/desktopWidgets/LyricsSources.qml"), "utf8")
    const list = svc.slice(svc.indexOf("readonly property var providers: ["), svc.indexOf("readonly property var providerIds"))
    const ids = [...list.matchAll(/\{ id: "(\w+)"/g)].map(m => m[1])
    assert.deepStrictEqual(ids, ["spicy", "netease", "qq", "kuwo", "boidu", "lyricsplus", "lrclib", "youtubemusic", "simpmusic", "kugou"], "the order the providers are liked in")
    for (const [id, fn] of [["spicy", "pSpicy"], ["boidu", "pBoidu"], ["youtubemusic", "pYoutubeMusic"], ["simpmusic", "pSimpmusic"], ["lrclib", "pLrclib"], ["netease", "pNetease"], ["qq", "pQq"], ["kugou", "pKugou"], ["lyricsplus", "pLyricsplus"]]) {
        assert.ok(new RegExp('id === "' + id + '"\\)\\s*root\\.' + fn + "\\(ctx, cb\\)").test(svc), id + " is asked through " + fn)
        assert.ok(new RegExp("function " + fn + "\\(ctx, cb\\)").test(svc), fn + " exists")
    }
    // Apple Music, through the Spicy Lyrics API: search by title/artist/length, then by id, and the
    // key comes from the settings file - never from here, or it would be published with the shell.
    assert.ok(/api\.spicylyrics\.org\/v1\/tracks\/search/.test(svc) && /api\.spicylyrics\.org\/v1\/lyrics\//.test(svc), "Spicy Lyrics: search, then the lyric by id")
    assert.ok(/lyrics\.spicyKey/.test(svc) && !/sl_sk_/.test(svc) && !/sl_pk_/.test(svc), "its key is read from the settings file, and no key is in the source")
    assert.ok(/LM\.spicyToLrc\(o\)/.test(svc) && /LM\.spicyPick\(results, ctx\.length\)/.test(svc), "read per syllable, matched by tier and length")
    // No key / a refused key is visible in the picker itself: the user can open the Spicy Lyrics
    // dashboard, paste a key, save it, and replace a key that was refused.
    assert.ok(/setSpicyKey/.test(svc) && /state: "key"/.test(svc) && /state: "badkey"/.test(svc), "the service reports a missing or refused key")
    assert.ok(/keyNeeded/.test(P) && /spicyDashboardUrl/.test(P) && /developers\.spicylyrics\.org\/dashboard/.test(svc) && /setSpicyKey/.test(P), "the picker guides the user to a key and lets them save/change it")
    assert.ok(/property string machineLang: "en"/.test(svc) && /tl=" \+ encodeURIComponent\(root\.machineLang\)/.test(svc), "machine translation has a configurable language")
    assert.ok(/label: "Spicy Lyrics key"/.test(sets) && /label: "Get a Spicy Lyrics key"/.test(sets) && /label: "Machine translation"/.test(sets), "Settings -> Desktop exposes the key and machine language")
    assert.ok(/LM\.cacheExpired\(/.test(svc) && /at: Math\.round\(Date\.now\(\) \/ 1000\)/.test(svc), "an entry it produced is stamped and expires after 30 days")
    assert.ok(/api\.betterlyrics\.org/.test(svc) && /lyrics-api\.boidu\.dev/.test(svc), "Boidu: the new address, then the old one")
assert.ok(/"&a=" \+ encodeURIComponent\(c\.artist\)/.test(svc) && /"&al=" \+/.test(svc) && /"&d=" \+ secs/.test(svc), "Boidu is sent the song, the artist, the album and the length")
    assert.ok(/LM\.ttmlToLrc\(o\.ttml\)/.test(svc) && /trusted:/.test(svc) && /trusted: res\.trusted === true/.test(svc), "its TTML is read, and a sure match is trusted")
    assert.ok(/api-lyrics\.simpmusic\.org/.test(svc) && /LM\.simpmusicPick\(/.test(svc) && /LM\.videoIdOf\(ctx\.url\)/.test(svc), "SimpMusic by the video id")
    assert.ok(/WEB_REMIX/.test(svc) && /ANDROID_MUSIC/.test(svc) && /LM\.ytmLyricsBrowseId\(j\)/.test(svc) && /LM\.ytmTimedLyrics\(j2\)/.test(svc), "YouTube Music: /next -> lyrics tab -> /browse")
    assert.ok(/function post\(url, body, cb, extra\)/.test(svc) && /"--data-binary", body/.test(svc), "the POST helper")
    assert.ok(!/encodeURIComponent\(ctx\.url\)|"videoId": ctx\.url/.test(svc), "the track's address itself is never sent, only a YouTube video id out of it")
    // the choice: every spelling of a name, from the picker, Settings and ipc
    assert.ok(/function providerId\(x\)/.test(svc) && /neteasecloudmusic: "netease"/.test(svc) && /qqmusic: "qq"/.test(svc) && /const v = root\.providerId\(id\)/.test(svc), "ipc lyrics source takes the names as they were written")
    assert.ok(/SettingChoice\s*\{\s*label: "Lyrics source"/.test(sets) && /LyricsService\.setPreferred\(id\)/.test(sets) && /LyricsService\.providers\.map/.test(sets) && /current: LyricsService\.preferred/.test(sets), "Settings -> Desktop has the source chooser")
    assert.ok(/LyricsService\.setWords\(!LyricsService\.wordsOn\)/.test(sets), "and the word-by-word switch")
// The note is the remembered-for-this-song line when there is one, and the provider hint otherwise.
    // The lead the words run ahead of the player is a constant again: 50 ms, what a wired output wants.
    // It was briefly a settings row, which is useless on a machine that only runs the desktop widgets
    // (the panel lives behind the launcher), and a per-song nudge already covers the Bluetooth case.
    assert.ok(/outputLatency: 0\.05/.test(W) && /playerLead: win\.outputLatency/.test(W), "the lead is the measured sink latency, with 50 ms until it is read")
    assert.ok(/output-latency\.sh/.test(W) && /LM\.sinkLatencyMs\(/.test(W), "read through the script and parsed by sinkLatencyMs")
    assert.ok(!/lyrics\.playerLead/.test(W) && !/playerLead/.test(sets), "no settings row it cannot reach")
    assert.ok(/line\.modelData\.name/.test(P) && /win\.noteFor\(/.test(P), "the picker shows each provider and what is true for this song")
    // old cache entries kept as line-synced are asked once more
// cacheRev had stopped being consulted at all: the constant was declared and written into every entry
    // and nothing ever compared it, so an entry from an older provider list was trusted for good. The
    // comparison is LM.cacheOldRev now, and the list changed here (Apple Music), so the revision moved on.
    assert.ok(/readonly property int cacheRev: \d+/.test(svc) && /rev: root\.cacheRev/.test(svc) && /LM\.cacheOldRev\(got, root\.cacheRev\)/.test(svc), "an entry written by an older reader is asked again once")
    console.log("lyrics sources (apple music first): ok")
}
