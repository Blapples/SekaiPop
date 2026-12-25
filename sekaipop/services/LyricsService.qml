pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import "../modules/common/functions/LyricsMath.js" as LM
import "../modules/common/functions/LyricsQuality.js" as LQ
import "../modules/common/functions/ZhConvert.js" as ZC

// The desktop lyrics widget's state (where it sits, whether it is shown, the sync nudge)
// and the lyrics of the track that is playing. LyricsWidget.qml is the only thing that
// draws them; it tells this singleton which track is on (request()) and reads `lines`.
//
//   import qs.services
//   ...
//   LyricsService.nudge(250)
//
// Where the lyrics come from, in order, stopping at the first that has them:
//   1. the cache (~/.cache/sekaipop/lyrics, what an earlier play found);
//   2. a .lrc file beside the music file (same name, ".lrc"), for tracks that are files;
//   3. the providers (see `providers` below, in the order they are liked: Boidu / Better Lyrics,
//      LyricsPlus, LRCLIB, YouTube Music, SimpMusic, NetEase, QQ Music, Kugou), all asked at
//      once with `curl` like every other network call of the shell (so curl and a network
//      connection are needed). What goes out is the artist, the title, the album and the length
//      of the track (and, for the two that work by YouTube video, the video's id when the
//      player gives its address), and nothing else. `ipc lyrics refresh` asks again.
// What is found is kept in the cache, so a track is asked for once. A track with no lyrics
// is not asked for again for ten minutes.
//
// Persistence of the widget's place is the same convention as ClockService: a tiny script
// (lyrics-state.sh) run as a Process. Position is saved straight away, the rest is
// debounced.
Singleton {
    id: root

    // ipc lyrics debug: the lyrics tag shows the clock's numbers (not saved).
    property bool debug: false

    // False until the saved state has been read. Nothing is written before then, or a fresh
    // start would overwrite what is on disk with defaults.
    property bool loaded: false

    property bool shown: false       // off until you add it: ipc lyrics toggle / Edit Desktop
    property real posX: -1           // -1 = never placed; the widget picks a spot
    property real posY: -1
    // The shell scale posX / posY were saved at (see ClockService.posScale).
    property real posScale: 0
    // The card's own size, in design pixels. -1 = never resized; the widget uses its default.
    property real cardW: -1
    property real cardH: -1
    // The monitor the widget was last dropped on (see ClockService.screenName).
    property string screenName: ""
    // Lyrics shown this many milliseconds early (+) or late (-) against the player's clock,
    // for a player (or a speaker) that is always a little off. ipc: lyrics nudgeAll <ms>.
    property int syncMs: 0
    // Word by word: ask a karaoke source for when each WORD is sung and light the words as
    // they are sung (hopping words, bouncing diamond). Off = the WHOLE line lights when it
    // starts and the widget jumps to the next one; only the line starts are used, so a source
    // whose word timing is a little off cannot look off. ipc lyrics words on|off
    property bool wordsOn: true
    // Whole-line display is simply Word by word being off (there is no separate switch).
    readonly property bool lineOnly: !root.wordsOn
    // Say nothing in the middle when a song has no synced lyrics or is an instrumental (the
    // track title under the card stays). ipc lyrics hideNotes on|off
    property bool hideNotes: false
    // "auto" (the best provider for each song) or one provider's id to use whenever it has the song.
    property string preferred: "auto"
    property bool alwaysOnTop: false
    // A second line under the sung one, whenever the source that is on has a translation of it.
    property bool showTranslation: true
    // Target language for the machine-translation fallback. A source's own translation is used
    // when it is in this language (in "language" priority), otherwise Google translates to it.
    property string machineLang: "en"
    // Paint the lyrics with the playing track's cover colours instead of the shell theme.
    property bool coverColor: false
    // The playing track's cover palette as the lyrics widget worked it out (null: none read). Not
    // saved. The source picker wears it while cover colour is on, as the lyrics do.
    property var coverPal: null
    // Each character of a sung word floats up by how long it is sung, and the word drops whole as
    // the marker strikes the next one (the picker row). Held notes keep their crest either way.
    property bool charRise: true
    // The hopping diamond between lines (the picker row): true - it jumps from the line before's
    // last word onto the new line's first word, landing as the line starts; false - the line
    // before's diamond fades out and the new line's grows in on its first word.
    property bool markerJump: true
    // How the diamond moves along a line's words (the picker row): true - it stands on the word
    // being sung and hops only as the next one comes (at most 0.32 s in the air), so each word is
    // squashed under it; false - the old bouncing ball, in the air for the whole word and touching
    // down only on each stamp. The hop's shape (quick fall) and the crouch are the same for both.
    property bool markerStand: false
    // Low-pass the word-to-word hop position (40 ms in flight, 15 ms near the stamp).
    // Off follows the curve directly, which is crisper but can read as jumpy.
    property bool hopLowPass: true
    // The word's paint layers, each switchable on its own (settings > Layers).
    // All on is the full sticker look. They exist as settings because on some
    // GPU/Qt combinations one of these layers paints a dark box around every
    // word, and turning them off one at a time is how that layer is found --
    // and left off, on such a machine. SmoothLyricsWord reads them directly.
    property bool softShadow: true    // the two blurred lifted-shadow layers
    property bool foilGlow: true      // the coloured bounce under a held word
    property bool outlineShadow: true // the sticker ring and its hard shadow
    property bool holoPaint: true     // the holo paint inside the sung line
    // Which curve the line stack climbs with (the picker row): "spring" (the damped spring that
    // matches Apple's scroll, default) or "smooth" (the original cubic ease, no overshoot and no
    // stagger). A saved "bump" (the third curve, dropped) reads back as "spring".
    property string motionStyle: "spring"
    // The picker menu language: "en" (default) or "zh".
    property string menuLang: "en"
    // Font for the lyric stickers: "" = the default stack (Maple Mono NF CN, then the theme
    // font); a family name picked in the menu replaces the first entry.
    property string lyricFont: ""
    // Where the one-click installer puts Maple Mono NF CN (user fonts, no root).
    readonly property string mapleDir: ((Quickshell.env("XDG_DATA_HOME") || ((Quickshell.env("HOME") || "") + "/.local/share")) + "/fonts/MapleMono-NF-CN")
    // Fonts extracted by the installer are not in Qt's font database until loaded; these
    // FontLoaders register them in this process as soon as fontLoadTick bumps.
    property int fontLoadTick: 0
    function loadUserFonts() { root.fontLoadTick += 1 }
    function fontFileUrl(name) {
        const dir = root.mapleDir.split("/").map(s => encodeURIComponent(s)).join("/")
        return "file://" + dir + "/" + encodeURIComponent(name)
    }
    readonly property string spicyDashboardUrl: "https://developers.spicylyrics.org/dashboard"
    // GNOME's actual colour scheme, independent of the shell's saved light/dark mode.
    // UtilButtons.qml watches it the same way; the cover outline must follow the desktop,
    // not a stale ThemeService.dark value.
    property bool systemDark: true
    // Lyrics appearance: "light" / "dark" pin the lyrics surfaces, "auto"
    // follows the system colour scheme. Only the lyrics widget and its
    // picker read lyricsDark; the rest of the shell keeps ThemeService.
    property string appearance: "auto"
    readonly property bool lyricsDark: root.appearance === "dark" ? true
        : root.appearance === "light" ? false : root.systemDark
    function setAppearance(next) {
        if (next !== "light" && next !== "dark" && next !== "auto")
            return
        root.appearance = next
        root.persist()
    }

    FontLoader { source: LyricsService.fontLoadTick > 0 ? LyricsService.fontFileUrl("MapleMono-NF-CN-Regular.ttf") : "" }
    FontLoader { source: LyricsService.fontLoadTick > 0 ? LyricsService.fontFileUrl("MapleMono-NF-CN-Medium.ttf") : "" }
    FontLoader { source: LyricsService.fontLoadTick > 0 ? LyricsService.fontFileUrl("MapleMono-NF-CN-SemiBold.ttf") : "" }
    FontLoader { source: LyricsService.fontLoadTick > 0 ? LyricsService.fontFileUrl("MapleMono-NF-CN-Bold.ttf") : "" }
    FontLoader { source: LyricsService.fontLoadTick > 0 ? LyricsService.fontFileUrl("MapleMono-NF-CN-ExtraBold.ttf") : "" }
    FontLoader { source: LyricsService.fontLoadTick > 0 ? LyricsService.fontFileUrl("MapleMono-NF-CN-Italic.ttf") : "" }
    FontLoader { source: LyricsService.fontLoadTick > 0 ? LyricsService.fontFileUrl("MapleMono-NF-CN-BoldItalic.ttf") : "" }

    Process {
        running: true
        command: [
            "setpriv", "--pdeathsig", "TERM", "bash", "-c",
            "gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null; "
            + "exec gsettings monitor org.gnome.desktop.interface color-scheme 2>/dev/null"
        ]
        stdout: SplitParser {
            onRead: line => root.systemDark = line.indexOf("prefer-dark") !== -1
        }
    }
    // Which providers gave a translation for which track: { trackId: { providerId: true } }.
    property var translationTracks: ({})
    // The translation text itself this session: { trackId: { providerId: lrc } }. Kept per
    // provider on purpose: a translation only lines up with the lyrics it was written for, so
    // another source's is never pasted onto these words.
    property var transCache: ({})
    // The ones that have one for the track on now (empty when nobody has a translation).
    readonly property var translationProviderIds: (root.trackId !== "" && root.translationTracks[root.trackId])
        ? Object.keys(root.translationTracks[root.trackId]) : []
    // There is something to turn on (a source's own translation, or one that can be made): the
    // button is dead otherwise.
    readonly property bool translationAvailable: root.trackId !== "" && root.status === "ready"
        && (root.translationProviderIds.length > 0 || root.machinePossible)

    function noteTranslation(trackId, providerId, text) {
        if (trackId === "" || providerId === "")
            return
        const all = Object.assign({}, root.translationTracks)
        const set = Object.assign({}, all[trackId] || {})
        set[providerId] = true
        all[trackId] = set
        const keys = Object.keys(all)
        for (let i = 0; i < keys.length - 400; i++)
            delete all[keys[i]]
        root.translationTracks = all
        const tr = String(text || "")
        if (tr === "")
            return
        const cache = Object.assign({}, root.transCache)
        const byProvider = Object.assign({}, cache[trackId] || {})
        if (byProvider[providerId] === tr)
            return
        byProvider[providerId] = tr
        cache[trackId] = byProvider
        const ck = Object.keys(cache)
        for (let i = 0; i < ck.length - 40; i++)
            delete cache[ck[i]]
        root.transCache = cache
    }

    // Put a translation on the lines that are already on screen (a new array, so the repeater
    // draws them again: the line objects are changed in place by attachTranslation).
    function attachTranslationNow(text) {
        if (!text || !root.lines || root.lines.length === 0)
            return false
        LM.attachTranslation(root.lines, text)
        root.linesQuietly = true
        root.linesTranslationOnly = true
        root.lines = root.lines.slice()
        return root.lines.some(l => l.trans)
    }

    // ----- a machine translation, when no source has one of its own -----
    // A source's own translation always wins (it was written for that cut of the song); this is
    // only the fallback for a song nobody translates. Google's public endpoint answers one line
    // per `q`, in the order asked, so the lines come back lined up with the ones sent.
    property var machineCache: ({})       // trackId -> LRC of translated lines
    property var machineSeen: ({})        // tracks whose kept translation has been looked at
    property string machineBusy: ""
    // A translation belongs to the words it was made for. Keyed per track AND per source, or the
    // next source's lines get the previous source's timings - which lands every line out of step,
    // or (when nothing lines up) leaves the subtitle empty.
    readonly property string machineKey: root.trackId + "|" + root.source + "|" + root.machineLang
    // The last source the translation service refused to answer for (a captcha or an empty body),
    // so the reason can be shown instead of a silent nothing.
    property string machineBlocked: ""
    property string machineRetried: ""
    // Google's public endpoint refused this network during this session (429 / captcha redirect).
    // Skip straight to the Edge translator until the minute retry, so each batch does not spend a
    // failed round trip before falling back.
    property bool googleDown: false
    // A track whose providers may still be about to answer with a translation of their own.
    property string awaitingTranslation: ""
    // The track whose subtitle on screen came from the machine (so a later batch may add to it,
    // while a source's own translation, once there, must never be overwritten by one).
    property string machineApplied: ""

    // Script counts used by the target-language checks below. This is a heuristic, not a full
    // language detector: it is enough to keep a Chinese source translation from being shown when
    // the listener asked for English, and to leave lines already in the target script alone.
    function scriptCounts(text) {
        const s = String(text || "")
        let han = 0, kana = 0, hangul = 0, latin = 0, cyr = 0, arab = 0, thai = 0, hebrew = 0, greek = 0, deva = 0
        for (let j = 0; j < s.length; j++) {
            const c = s.charCodeAt(j)
            if (c >= 0x4e00 && c <= 0x9fff) han++
            else if (c >= 0x3040 && c <= 0x30ff) kana++
            else if (c >= 0xac00 && c <= 0xd7af) hangul++
            else if ((c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a) || (c >= 0xc0 && c <= 0x24f)) latin++
            else if (c >= 0x400 && c <= 0x4ff) cyr++
            else if (c >= 0x600 && c <= 0x6ff) arab++
            else if (c >= 0xe00 && c <= 0xe7f) thai++
            else if (c >= 0x590 && c <= 0x5ff) hebrew++
            else if (c >= 0x370 && c <= 0x3ff) greek++
            else if (c >= 0x900 && c <= 0x97f) deva++
        }
        return { han: han, kana: kana, hangul: hangul, latin: latin, cyr: cyr, arab: arab, thai: thai, hebrew: hebrew, greek: greek, deva: deva }
    }
    function isChineseTarget(lang) {
        return String(lang || "zh-CN").toLowerCase().indexOf("zh") === 0
    }
    function convertForLang(text, lang) {
        const l = String(lang || "").toLowerCase()
        if (l === "zh-tw" || l === "zh-hk" || l === "zh-hant")
            return ZC.toTraditional(text)
        if (l === "zh-cn" || l === "zh-sg" || l === "zh-hans")
            return ZC.toSimplified(text)
        return text
    }
    function targetScript(lang) {
        const l = String(lang || "zh-CN").toLowerCase()
        if (l.indexOf("zh") === 0) return "han"
        if (l === "ja") return "kana"
        if (l === "ko") return "hangul"
        if (["ru","uk","bg","sr","be","kk","mk"].indexOf(l) >= 0) return "cyr"
        if (["ar","fa","ur","ps","sd"].indexOf(l) >= 0) return "arab"
        if (l === "th") return "thai"
        if (l === "he" || l === "yi") return "hebrew"
        if (l === "el") return "greek"
        if (["hi","mr","ne","sa"].indexOf(l) >= 0) return "deva"
        return "latin"
    }
    function lineNeedsMachine(text, lang) {
        const s = String(text || "")
        if (s.trim() === "") return false
        const c = root.scriptCounts(s)
        const t = root.targetScript(lang || root.machineLang)
        if (t === "han") {
            if (c.kana >= 2 || c.hangul >= 2) return true
            return c.latin > 0 && c.latin >= c.han
        }
        if (t === "kana") return !(c.kana >= 2)
        if (t === "hangul") return !(c.hangul >= 2)
        if (t === "latin") {
            const l = String(lang || root.machineLang).toLowerCase()
            if (l.indexOf("en") === 0)
                return c.han > 0 || c.kana > 0 || c.hangul > 0 || c.cyr > 0 || c.arab > 0 || c.thai > 0 || c.hebrew > 0 || c.greek > 0 || c.deva > 0
            return true                      // non-English Latin target: machine translate every line
        }
        const have = t === "cyr" ? c.cyr : t === "arab" ? c.arab : t === "thai" ? c.thai : t === "hebrew" ? c.hebrew : t === "greek" ? c.greek : c.deva
        return have < 2
    }

    function needsMachine(lines) {
        if (!lines || lines.length === 0)
            return false
        for (let i = 0; i < lines.length; i++)
            if (root.lineNeedsMachine(lines[i].text, root.machineLang))
                return true
        return false
    }
    readonly property bool machinePossible: root.lines.length > 0 && root.needsMachine(root.lines)

    // What the subtitle currently on screen actually is. The source's own translation always
    // wins over the Google fallback; this is also what the source picker prints.
    readonly property string translationOrigin: {
        if (!root.showTranslation)
            return "off"
        const n = root.lines ? root.lines.filter(l => l.trans).length : 0
        if (n === 0)
            return root.machineBusy !== "" ? "asking" : "none"
        return root.machineApplied === root.machineKey ? "machine" : "source"
    }
    readonly property string translationOriginLabel: {
        switch (root.translationOrigin) {
        case "machine": return "机器翻译"
        case "source": return "歌词源翻译（" + root.providerName(root.source) + "）"
        case "asking": return "正在机器翻译…"
        case "off": return "已关闭"
        default: return "暂无"
        }
    }

    function lrcStamp(t) {
        const v = Math.max(0, Number(t) || 0)
        const m = Math.floor(v / 60)
        const s = v - m * 60
        return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s.toFixed(2)
    }

    function bingTarget(lang) {
        const l = String(lang || "zh-CN").toLowerCase()
        if (l === "zh-cn" || l === "zh-sg" || l === "zh-hans") return "zh-Hans"
        if (l === "zh-tw" || l === "zh-hk" || l === "zh-hant") return "zh-Hant"
        return l
    }
    // Fallback when Google's public endpoint refuses this network (429 / captcha redirect):
    // Edge's translator takes a JSON array and answers in the same order.
    function bingTranslate(texts, cb) {
        const body = JSON.stringify(texts)
        const url = "https://edge.microsoft.com/translate/translatetext?to="
            + encodeURIComponent(root.bingTarget(root.machineLang)) + "&isEnterpriseClient=false"
        root.post(url, body, (status, answer) => {
            if (status !== 200) { cb(null); return }
            const arr = root.parseJson(answer)
            if (!Array.isArray(arr) || arr.length !== texts.length) { cb(null); return }
            const out = []
            for (let i = 0; i < texts.length; i++) {
                const item = arr[i]
                const t = item && item.translations && item.translations[0]
                    ? String(item.translations[0].text || "") : ""
                out.push(t)
            }
            cb(out)
        }, ["-H", "User-Agent: Mozilla/5.0"])
    }

    function machineTranslate() {
        if (root.status !== "ready" || !root.showTranslation || root.linesSerial !== root.serial)
            return
        const track = root.trackId
        const mkey = root.machineKey
        if (track === "" || root.machineBusy === mkey)
            return
        if (!root.lines || root.lines.length === 0)
            return
        // Chinese uses a domestic source's own translation when it has one; any other target
        // language always goes through Google, even when a source supplied a Chinese translation.
        if (root.isChineseTarget(root.machineLang) && root.lines.some(l => l.trans))
            return
        if (root.machineApplied === root.machineKey && root.lines.some(l => l.trans))
            return
        // A song that is already Chinese is left alone. (Before, the kept-translation lookup
        // below called this with `force` and slipped past this check: it asked Google to put
        // Chinese into Chinese for a whole track, all of which came back as the same text.)
        if (!root.needsMachine(root.lines))
            return
        const cached = root.machineCache[mkey]
        if (cached) {
            if (root.applyMachine(cached))
                return
            // Kept for a different cut of the song: it does not fit these lines. Drop it and ask
            // again - this used to just return, which left the subtitle empty with no request made.
            const cache = Object.assign({}, root.machineCache)
            delete cache[mkey]
            root.machineCache = cache
        }
        // Once per source: the one kept from an earlier play, if any.
        if (!root.machineSeen[mkey]) {
            const seen = Object.assign({}, root.machineSeen)
            seen[mkey] = true
            root.machineSeen = seen
            const at = root.serial
            root.runScript(["get", Qt.md5(mkey + "#machine")], text => {
                if (at !== root.serial || root.machineKey !== mkey)
                    return
                const o = root.parseJson(String(text).trim())
                const tr = o && typeof o.trans === "string" ? o.trans : ""
                if (tr !== "") {
                    const cache = Object.assign({}, root.machineCache)
                    cache[mkey] = tr
                    root.machineCache = cache
                    if (root.applyMachine(tr))
                        return
                }
                root.machineTranslate()
            })
            return
        }
        const serial = root.serial
        root.machineBusy = mkey
        // A source switch keeps the same serial (same track) but changes machineKey: an old
        // source's request must not finish and paste its translation over the new source's lines.
        const stale = () => serial !== root.serial || root.machineKey !== mkey
        const stop = () => { if (root.machineBusy === mkey) root.machineBusy = "" }
        const asked = []
        for (let i = 0; i < root.lines.length; i++)
            if (root.lines[i].text && root.lineNeedsMachine(root.lines[i].text, root.machineLang))
                asked.push(i)
        if (asked.length === 0) {
            stop()
            return
        }
        const out = {}
        // What has come back so far, as an LRC: put on screen after every batch, not only when the
        // whole song is done (a long one is six answers, and waiting for all of them leaves the
        // subtitle blank for seconds, which reads as "it did not work").
        const flush = () => {
            const parts = []
            for (let i = 0; i < asked.length; i++) {
                const n = asked[i]
                if (out[n])
                    parts.push("[" + root.lrcStamp(root.lines[n].t) + "]" + out[n])
            }
            return parts.length > 0 ? parts.join("\n") : ""
        }
        const step = k => {
            if (stale()) {
                stop()
                return
            }
            if (k >= asked.length) {
                stop()
                const text = flush()
                if (text === "")
                    return
                console.log("[lyrics] machine translation, " + Object.keys(out).length + " lines")
                const cache = Object.assign({}, root.machineCache)
                cache[mkey] = text
                root.machineBlocked = ""
                const keys = Object.keys(cache)
                for (let i = 0; i < keys.length - 40; i++)
                    delete cache[keys[i]]
                root.machineCache = cache
                root.applyMachine(text)
                root.runScript(["put", Qt.md5(mkey + "#machine"), JSON.stringify({ trans: text })], () => {})
                return
            }
            const batch = asked.slice(k, k + 10)
            let url = "https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=auto&tl=" + encodeURIComponent(root.machineLang)
            for (let i = 0; i < batch.length; i++)
                url += "&q=" + encodeURIComponent(root.lines[batch[i]].text)
            // A line long enough to be split into two answers would put every line after it one
            // out of step: when the count does not match, ask that batch one line at a time.
            const oneByOne = (i, then) => {
                if (i >= batch.length) {
                    then()
                    return
                }
                const n = batch[i]
                const askBing = () => root.bingTranslate([root.lines[n].text], arr => {
                    if (stale()) { stop(); return }
                    if (Array.isArray(arr) && arr[0])
                        out[n] = arr[0]
                    oneByOne(i + 1, then)
                })
                if (root.googleDown) {
                    askBing()
                    return
                }
                const u = "https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=auto&tl=" + encodeURIComponent(root.machineLang) + "&q="
                    + encodeURIComponent(root.lines[n].text)
                root.http(u, (s2, b2) => {
                    if (stale()) {
                        stop()
                        return
                    }
                    const a2 = s2 === 200 ? root.parseJson(b2) : null
                    const item = Array.isArray(a2) && a2.length > 0 ? a2[0] : null
                    const t = Array.isArray(item) ? item[0] : (typeof item === "string" ? item : "")
                    if (typeof t === "string" && t !== "") {
                        out[n] = t
                        oneByOne(i + 1, then)
                    } else {
                        root.googleDown = true
                        askBing()
                    }
                }, ["-H", "User-Agent: Mozilla/5.0"])
            }
            const googleFailed = (status) => {
                stop()
                if (root.machineBlocked !== mkey) {
                    root.machineBlocked = mkey
                    console.log("[lyrics] machine translation refused (HTTP " + status + "); the "
                        + "translate service is blocking this network, not a fault in the lyrics")
                }
                if (root.machineRetried !== mkey) {
                    root.machineRetried = mkey
                    machineRetry.restart()
                }
            }
            const askBingBatch = status => {
                root.bingTranslate(batch.map(n => root.lines[n].text), arr => {
                    if (stale()) {
                        stop()
                        return
                    }
                    if (Array.isArray(arr) && arr.length === batch.length) {
                        for (let i = 0; i < batch.length; i++)
                            if (arr[i]) out[batch[i]] = arr[i]
                        const partial = flush()
                        if (partial !== "")
                            root.applyMachine(partial)
                        step(k + 10)
                    } else {
                        googleFailed(status)
                    }
                })
            }
            if (root.googleDown) {
                askBingBatch(0)
                return
            }
            root.http(url, (status, body) => {
                if (stale()) {
                    stop()
                    return
                }
                // A refused answer (a captcha page, a redirect to "sorry", or nothing at all): try
                // the Edge translator before giving up on this network.
                const html = typeof body === "string" && body.replace(/^\s+/, "").charAt(0) === "<"
                if (status !== 200 || html) {
                    root.googleDown = true
                    askBingBatch(status)
                    return
                }
                const arr = root.parseJson(body)
                if (Array.isArray(arr) && arr.length === batch.length) {
                    for (let i = 0; i < batch.length; i++) {
                        const item = arr[i]
                        const t = Array.isArray(item) ? item[0] : (typeof item === "string" ? item : "")
                        if (typeof t === "string" && t !== "")
                            out[batch[i]] = t
                    }
                    const partial = flush()
                    if (partial !== "")
                        root.applyMachine(partial)
                    step(k + 10)
                } else {
                    oneByOne(0, () => {
                        const partial = flush()
                        if (partial !== "")
                            root.applyMachine(partial)
                        step(k + 10)
                    })
                }
            }, ["-H", "User-Agent: Mozilla/5.0"])
        }
        step(0)
    }

    function clearTransLines() {
        if (!root.lines) return
        for (let i = 0; i < root.lines.length; i++) {
            root.lines[i].trans = ""
            root.lines[i].transT = undefined
            root.lines[i].transEnd = undefined
        }
    }
    function applyMachine(lrc) {
        if (!lrc || !root.lines || root.lines.length === 0)
            return false
        if (root.isChineseTarget(root.machineLang) && root.lines.some(l => l.trans) && root.machineApplied === "")
            return false                      // Chinese: a source's own came in first: it wins
        if (root.lines.some(l => l.trans) && root.machineApplied !== root.machineKey)
            root.clearTransLines()            // non-Chinese target or another language: replace it
        LM.attachTranslation(root.lines, root.convertForLang(lrc, root.machineLang))
        root.machineApplied = root.machineKey
        root.linesQuietly = true
        root.linesTranslationOnly = true
        root.lines = root.lines.slice()
        return root.lines.some(l => l.trans)
    }

    // Turn the translated line on - moving the source when the one on screen has none - or off.
    function toggleTranslation() {
        if (root.showTranslation) {
            root.showTranslation = false
            root.persist()
            // If Auto moved to a line-synced source only to get its translation, put the best
            // automatic pick back on screen now that translation is off. A hand-picked source
            // stays where the listener put it.
            if (!root.trackSources[root.trackId] && root.sourceKind !== "word")
                root.refreshWithFade()
            return
        }
        if (!root.translationAvailable)
            return
        root.showTranslation = true
        root.persist()
        if (root.lines.some(l => l.trans)) {
            if (root.machineApplied === root.machineKey)
                return
            if (root.isChineseTarget(root.machineLang) && root.machineApplied === "")
                return                      // Chinese: a source's own translation is already here
            root.refreshTranslation()       // other target language, or an older machine result
            return
        }
        // Non-Chinese target: always machine-translate the words on screen. A source's Chinese
        // translation is irrelevant here, so do not move to another source for it.
        if (!root.isChineseTarget(root.machineLang)) {
            root.machineTranslate()
            return
        }
        // The source on screen has none: this session's text for it, or move to a source that
        // has one (never another source's translation on these words: the lines would not line up).
        // Only a Chinese target accepts a source-provided translation.
        const own = root.isChineseTarget(root.machineLang) ? (root.transCache[root.trackId] || {})[root.source] : ""
        if (own && root.attachTranslationNow(root.convertForLang(own, root.machineLang)))
            return
        const ids = root.translationProviderIds
        const pinned = root.trackSources[root.trackId] || ""
        const byHand = pinned !== "" && root.handPins[root.trackId] === pinned
        if (ids.length === 0 || root.sourceKind === "word" || byHand) {
            root.machineTranslate()         // nobody has one, or these words are worth keeping
            return
        }
        if (ids.indexOf(root.source) >= 0) {
            root.refreshWithFade()          // the source has one: ask it again, the cache has none
            return
        }
        root.refreshWithFade()              // auto: choose again, a translated source now wins
    }
    function toggleAlwaysOnTop() {
        root.alwaysOnTop = !root.alwaysOnTop
        root.persist()
    }
    // Per-track provider overrides, keyed by LM.trackKey; absent keys use global preferred.
    property var trackSources: ({})
    // Of those, the ones the listener picked by hand in the picker (or with `ipc lyrics use`). A pin
    // made by the translation switch is never one of them: switching translation on must not turn
    // into source memory that keeps overriding automatic selection later.
    property var handPins: ({})
    readonly property string effectivePreferred: root.trackSources[root.trackId] || root.preferred
    readonly property string effectiveUsedSource: root.status === "ready" && root.providerIds.indexOf(root.source) >= 0
        ? root.source : root.effectivePreferred
    // The same, for single tracks: a lyrics file is made for one cut of a song, so one track
    // can be off by a different amount than the next. { trackId: ms }, set with the keys that
    // show when you point at the lyrics (or ipc: lyrics nudge <ms>), remembered.
    property var offsets: ({})
    readonly property int trackOffsetMs: (root.trackId !== "" && root.offsets[root.trackId]) ? root.offsets[root.trackId] : 0
    // What the widget applies: the player-wide nudge plus this track's.
    readonly property int syncTotal: root.syncMs + root.trackOffsetMs
    // How much longer (+) or shorter (-) the cut the lyrics were made for is than the track
    // that is playing, in seconds; 0 when either length is not known.
    property real versionDiff: 0

    // ===== the lyrics of the track that is on =====
    // idle (nothing asked) | loading | ready | none (nobody has them) | instrumental | offline
    property string status: "idle"
    // [{ t, text }], sorted; a line with no words is a gap in the singing.
    property var lines: []
    // cache | file | lrclib, for the little tag under the lyrics
    property string source: ""
    property string trackId: ""

    property int serial: 0
    property var misses: ({})

    readonly property string cacheScript: Directories.script("state/lyrics-cache.sh")
    readonly property string base: "https://lrclib.net/api"
    readonly property string wordBase: "https://music.163.com/api"
    // Better Lyrics ("Boidu"): the address its docs give now, then the one it used to have.
    readonly property var boiduBases: ["https://api.betterlyrics.org", "https://lyrics-api.boidu.dev"]
    readonly property string simpBase: "https://api-lyrics.simpmusic.org"
    readonly property string ytmBase: "https://music.youtube.com/youtubei/v1"
    // the public key YouTube Music's own web page uses
    readonly property string ytmKey: "AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30"
    readonly property var ytmHeaders: ["-H", "User-Agent: Mozilla/5.0", "-H", "Origin: https://music.youtube.com", "-H", "Referer: https://music.youtube.com/"]
    // What is kept in the cache says which version of this list asked for it (see apply()):
    // a song kept as line-synced before a provider was added is asked for once more.
    // NOT bumped for the <start+len> change, on purpose. fromCache() throws an entry away when the
    // rev differs and then re-asks the network - and a re-ask that fails (a provider that will not
    // match this cut, a rate limit) leaves the song with NO lyrics where the cache used to serve
    // them. That is exactly what happened on 2026-11-08 when this was bumped to 5: songs that had
    // netease lyrics suddenly had none. A stale entry without word ends only costs the long-note
    // highlight until it expires; a thrown-away entry costs the lyrics. (Entries are re-fetched on
    // their own 30-day expiry, and every song that is asked fresh now carries the ends.)
    readonly property int cacheRev: 4
    readonly property var wordHeaders: ["-H", "Referer: https://music.163.com/", "-H", "User-Agent: Mozilla/5.0"]

    // The widget calls this every time the track may have changed; asking for the same
    // track again does nothing.
    function request(artist, title, album, length, url, force) {
        const a = String(artist || "")
        const t = String(title || "")
        if (t === "") {
            root.clear()
            return
        }
        const len = Number(length) > 0 ? Number(length) : 0
        const id = LM.trackKey(a, t, len)
        if (force !== true && id === root.trackId && root.status !== "idle")
            return
        root.lastArgs = [a, t, album, length, url]
        root.serial += 1
        root.pendingLines = null
        pendingLinesTimer.stop()
        root.linesQuietly = false
        root.linesTranslationOnly = false
        root.trackId = id
        root.awaitingTranslation = ""
        root.machineApplied = ""
        root.lines = []
        root.versionDiff = 0
        root.source = ""
        root.sourceKind = ""
        root.sourceStates = ({})
        // A song searched for by hand is asked under the words given, but kept under its own key,
        // so the next play finds what was found.
        const fix = root.queryFix[id]
        const qa = fix ? fix.artist : a
        const qt = fix ? fix.title : t
        const ctx = {
            serial: root.serial,
            id: id,
            hash: Qt.md5(id),
            artist: qa,
            title: qt,
            album: fix ? "" : String(album || ""),
            length: len,
            url: fix ? "" : String(url || ""),
            cands: LM.candidates(qa, qt),
            answered: false
        }
        // A song looked for in the last ten minutes with nothing found: the sources that said they do
        // not have it are not asked again; the ones that could not be reached (offline, throttled)
        // are. Only when every source said no is the song shown as not found without asking.
        const missed = root.misses[id]
        if (force !== true && !root.trackSources[id] && missed && Date.now() - missed.at < 600000) {
            const left = root.providerIds.filter(p => missed.gone.indexOf(p) < 0)
            if (left.length === 0) {
                const st = {}
                for (const p of root.providerIds) st[p] = "none"
                root.sourceStates = st
                root.status = "none"
                return
            }
            ctx.skip = missed.gone
        }
        root.status = "loading"
        // `force` (ipc lyrics refresh) skips what an earlier play kept.
        if (force === true)
            root.fromCache(ctx, "")
        else
            root.runScript(["get", ctx.hash], text => root.fromCache(ctx, text))
    }

    // Does this player metadata still describe the track the lyrics service is on? Used while
    // Focus Mode tears the MediaSource down and rebuilds it: the new player fills title, artist
    // and length a field at a time, so an empty artist / length must not read as a new song.
    function trackMatches(artist, title, length) {
        if (root.trackId === "")
            return false
        const a = String(artist || "")
        const t = String(title || "")
        if (t === "")
            return false
        const len = Number(length) || 0
        if (LM.trackKey(a, t, len) === root.trackId)
            return true
        if (!root.lastArgs)
            return false
        const la = String(root.lastArgs[0] || "")
        const lt = String(root.lastArgs[1] || "")
        const ll = Number(root.lastArgs[3] || 0)
        if (t.toLowerCase() !== lt.toLowerCase())
            return false
        if (a !== "" && a.toLowerCase() !== la.toLowerCase())
            return false
        if (len > 0 && ll > 0 && Math.abs(len - ll) > 1.5)
            return false
        return true
    }

    // Look for this track's lyrics again, ignoring the cache and the ten-minute "nobody has
    // them" (ipc lyrics refresh): after a wrong match, or once the network is back.
    property var lastArgs: null

    function refresh() {
        if (!root.lastArgs)
            return
        root.misses = ({})
        // asking again is also asking the throttled ones to try once more
        root.coolUntil = ({})
        const a = root.lastArgs
        root.request(a[0], a[1], a[2], a[3], a[4], true)
    }

    // Searching by hand: the player's title and artist are wrong or too noisy for the sources
    // ("Song (Official MV) [4K]", an uploader as the artist). The song on now is looked for under
    // the words typed instead, and that is remembered for it, so the next play asks the same way.
    property var queryFix: ({})
    readonly property var activeFix: root.trackId !== "" && root.queryFix[root.trackId] ? root.queryFix[root.trackId] : null
    // What the song on now is being looked for as (the box opens with these).
    readonly property string queryTitle: root.activeFix ? root.activeFix.title : (root.lastArgs ? String(root.lastArgs[1] || "") : "")
    readonly property string queryArtist: root.activeFix ? root.activeFix.artist : (root.lastArgs ? String(root.lastArgs[0] || "") : "")

    function searchAs(artist, title) {
        if (!root.lastArgs || root.trackId === "") return false
        const a = String(artist || "").trim()
        const t = String(title || "").trim()
        if (t === "") return false
        const fixes = Object.assign({}, root.queryFix)
        if (a === String(root.lastArgs[0] || "").trim() && t === String(root.lastArgs[1] || "").trim())
            delete fixes[root.trackId]
        else
            fixes[root.trackId] = { artist: a, title: t }
        const keys = Object.keys(fixes)
        for (let i = 0; i < keys.length - 400; i++) delete fixes[keys[i]]
        root.queryFix = fixes
        root.forgetPick()
        root.persist()
        if (!root.rechooseFromResults(root.trackSources[root.trackId] || "auto"))
            root.refreshWithFade()
        return true
    }

    // Back to what the player says.
    function clearSearch() {
        if (!root.activeFix) return false
        const fixes = Object.assign({}, root.queryFix)
        delete fixes[root.trackId]
        root.queryFix = fixes
        root.forgetPick()
        root.persist()
        if (!root.rechooseFromResults(root.trackSources[root.trackId] || "auto"))
            root.refreshWithFade()
        return true
    }

    // A source picked for the old words says nothing about the new ones.
    function forgetPick() {
        const sources = Object.assign({}, root.trackSources)
        delete sources[root.trackId]
        root.trackSources = sources
        const hands = Object.assign({}, root.handPins)
        delete hands[root.trackId]
        root.handPins = hands
    }

    // A source switch should not cut the old words off: fade them out, then ask again.
    property int sourceRefreshSerial: 0
    Timer {
        id: sourceRefreshTimer
        interval: 170
        onTriggered: {
            if (root.sourceRefreshSerial === root.serial)
                root.refresh()
        }
    }
    function refreshWithFade() {
        if (root.lines.length > 0) {
            root.sourceRefreshSerial = root.serial
            root.linesFadingOut()
            sourceRefreshTimer.restart()
        } else {
            root.refresh()
        }
    }

    function clear() {
        root.serial += 1
        root.trackId = ""
        root.lines = []
        root.linesQuietly = false
        root.linesTranslationOnly = false
        root.source = ""
        root.sourceKind = ""
        root.sourceStates = ({})
        root.status = "idle"
    }

    // Show THIS track's lyrics `ms` earlier (negative: later). With no track on, the
    // player-wide nudge is changed instead.
    function nudge(ms) {
        const n = Math.round(Number(ms))
        if (!isFinite(n))
            return
        if (root.trackId === "") {
            root.setSync(root.syncMs + n)
            return
        }
        root.setTrackOffset(root.trackOffsetMs + n)
    }

    // The player-wide nudge: every track, for a player or a speaker that is always a little
    // early or late (ipc: lyrics nudgeAll <ms>).
    function nudgeAll(ms) {
        const n = Math.round(Number(ms))
        if (isFinite(n))
            root.setSync(root.syncMs + n)
    }

    function setTrackOffset(ms) {
        if (root.trackId === "")
            return
        const v = Math.max(-10000, Math.min(10000, Math.round(Number(ms) || 0)))
        const o = Object.assign({}, root.offsets)
        if (v === 0) {
            delete o[root.trackId]
        } else {
            o[root.trackId] = v
            // A bounded list: the oldest go first.
            const keys = Object.keys(o)
            for (let i = 0; i < keys.length - 400; i++)
                delete o[keys[i]]
        }
        root.offsets = o
        root.persist()
    }

    // Picking a source (or Auto) when this track's answers are already in: choose again
    // from those, no network. Only a source that never answered needs a fresh gather.
    function rechooseFromResults(wantId) {
        const ctx = root.currentCtx
        if (!ctx || ctx.id !== root.trackId || !ctx.results || ctx.results.length === 0)
            return false
        if (wantId && wantId !== "auto" && !ctx.results.some(r => r.id === wantId))
            return false
        ctx.pinned = root.trackSources[ctx.id] || ""
        ctx.quiet = false
        ctx.shown = false
        ctx.done = false
        root.finalizeNow(ctx)
        return true
    }

    // `id`: a provider's, or "auto". Looks for the song again so it shows at once.
    function setPreferred(id) {
        const v = root.providerId(id)
        if (v === "")
            return false
        root.preferred = v
        root.persist()
        if (!root.rechooseFromResults(v))
            root.refreshWithFade()
        return true
    }

    // The picker's "Automatic" row: this is not just "forget the per-track pin" - if a global
    // provider preference was set earlier, clearing only the track pin still fell straight back
    // to that provider. Auto here means Auto for real.
    function useAuto() {
        root.preferred = "auto"
        if (root.trackId !== "") {
            const sources = Object.assign({}, root.trackSources)
            delete sources[root.trackId]
            root.trackSources = sources
            const hands = Object.assign({}, root.handPins)
            delete hands[root.trackId]
            root.handPins = hands
        }
        root.persist()
        if (!root.rechooseFromResults(root.trackSources[root.trackId] || "auto"))
            root.refreshWithFade()
        return true
    }

    function setTrackSource(id, byHand) {
        const v = root.providerId(id)
        if (v === "" || root.trackId === "") return false
        const sources = Object.assign({}, root.trackSources)
        if (v === "auto")
            delete sources[root.trackId]
        else
            sources[root.trackId] = v
        const keys = Object.keys(sources)
        for (let i = 0; i < keys.length - 400; i++) delete sources[keys[i]]
        root.trackSources = sources
        // Picked by hand (the picker, `ipc lyrics use`): remember that this was a decision, so the
        // word-timing rule leaves it alone. Anything else - the translation switch moving the source
        // to one with a translation - is not, and may be moved again.
        const hands = Object.assign({}, root.handPins)
        if (v === "auto" || byHand !== true)
            delete hands[root.trackId]
        else
            hands[root.trackId] = v
        root.handPins = hands
        root.persist()
        if (!root.rechooseFromResults(root.trackSources[root.trackId] || "auto"))
            root.refreshWithFade()
        return true
    }

    // Either way the song on now is looked for again, so the switch shows at once (what is kept
    // for a song keeps the timing it was chosen with).
    function setWords(on) {
        root.wordsOn = on === true
        root.persist()
        root.refreshWithFade()
    }
    function setHideNotes(on) {
        root.hideNotes = on === true
        root.persist()
    }
    function setCoverColor(on) {
        root.coverColor = on === true
        root.persist()
    }
    function toggleCoverColor() {
        root.setCoverColor(!root.coverColor)
    }
    function setCharRise(on) {
        root.charRise = on === true
        root.persist()
    }
    function toggleCharRise() {
        root.setCharRise(!root.charRise)
    }
    function setMarkerJump(on) {
        root.markerJump = on === true
        root.persist()
    }
    function toggleMarkerJump() {
        root.setMarkerJump(!root.markerJump)
    }
    function setMarkerStand(on) {
        root.markerStand = on === true
        root.persist()
    }
    function toggleMarkerStand() {
        root.setMarkerStand(!root.markerStand)
    }
    function setHopLowPass(on) {
        root.hopLowPass = on === true
        root.persist()
    }
    function toggleHopLowPass() {
        root.setHopLowPass(!root.hopLowPass)
    }
    function setSoftShadow(on) {
        root.softShadow = on === true
        root.persist()
    }
    function toggleSoftShadow() {
        root.setSoftShadow(!root.softShadow)
    }
    function setFoilGlow(on) {
        root.foilGlow = on === true
        root.persist()
    }
    function toggleFoilGlow() {
        root.setFoilGlow(!root.foilGlow)
    }
    function setOutlineShadow(on) {
        root.outlineShadow = on === true
        root.persist()
    }
    function toggleOutlineShadow() {
        root.setOutlineShadow(!root.outlineShadow)
    }
    function setHoloPaint(on) {
        root.holoPaint = on === true
        root.persist()
    }
    function toggleHoloPaint() {
        root.setHoloPaint(!root.holoPaint)
    }
    function setMotionStyle(v) {
        root.motionStyle = v === "smooth" ? "smooth" : "spring"
        root.persist()
    }
    function toggleMotionStyle() {
        root.setMotionStyle(root.motionStyle === "smooth" ? "spring" : "smooth")
    }
    function setMachineLang(v) {
        const lang = String(v || "zh-CN")
        const changed = root.machineLang !== lang
        if (changed)
            root.machineLang = lang
        // Picking a language is an explicit request for the subtitle: turn translation on too, so
        // choosing English never leaves the user staring at a hidden "off" switch with nothing
        // on screen.
        const enabling = !root.showTranslation
        if (enabling)
            root.showTranslation = true
        root.persist()
        if (changed || enabling)
            root.refreshTranslation()
    }
    function refreshTranslation() {
        if (!root.showTranslation || !root.lines || root.lines.length === 0)
            return
        // Clear whatever subtitle is on screen first. For a Chinese target the source's own
        // translation is re-attached with the target script conversion: switching Simplified <->
        // Traditional has to convert the text even when the source translation is already showing.
        const own = root.isChineseTarget(root.machineLang)
            ? ((root.transCache[root.trackId] || {})[root.source] || "") : ""
        root.machineBusy = ""
        root.machineApplied = ""
        root.clearTransLines()
        root.linesQuietly = true
        root.linesTranslationOnly = true
        root.lines = root.lines.slice()
        if (own && root.attachTranslationNow(root.convertForLang(own, root.machineLang)))
            return
        root.machineTranslate()
    }
    function setMenuLang(v) {
        root.menuLang = String(v || "en") === "zh" ? "zh" : "en"
        root.persist()
    }
    function setLyricFont(v) {
        root.lyricFont = String(v || "").trim()
        root.persist()
    }
    function setSpicyKey(v) {
        const key = String(v || "").trim()
        SettingsService.set("lyrics.spicyKey", key)
        const st = Object.assign({}, root.sourceStates)
        st.spicy = key === "" ? "key" : "loading"
        root.sourceStates = st
        root.refresh()
    }
    function setSync(ms) {
        root.syncMs = Math.max(-5000, Math.min(5000, Math.round(Number(ms) || 0)))
        root.persist()
    }

    // ----- where lyrics come from -----
    // Every provider is asked at once (one `curl` after another inside each). The first usable
    // answer is shown at once; when the rest are in (or a word-timed one and a synced one are,
    // or eight seconds after the first) the best is chosen (LM.chooseLyrics): word by word over
    // synced, then the one cut to the track's length, then the one liked best (this order).
    // What was chosen is cached with the provider's name, so later plays do not ask at all.
    // In the order they are liked: the first is the one whose lyrics win when two are as good
    // (same kind of timing, same length). `hint` says what kind of timing the provider usually has (the picker itself only says what each found for the song on now).
    readonly property var providers: [
        { id: "spicy", name: "苹果音乐 Apple Music", hint: "逐字，走 Spicy Lyrics 的苹果接口" },
        { id: "netease", name: "网易云音乐", hint: "有逐字就用逐字，否则整行" },
        { id: "qq", name: "QQ 音乐", hint: "有 QRC 时逐字，否则整行" },
        { id: "kuwo", name: "酷我音乐", hint: "整行同步" },
        { id: "boidu", name: "Boidu 歌词库", hint: "Better Lyrics：逐字，苹果的时间轴" },
        { id: "lyricsplus", name: "LyricsPlus 歌词库", hint: "有逐字时用逐字" },
        { id: "lrclib", name: "LRCLIB 歌词库", hint: "有逐字时用逐字，开放数据库" },
        { id: "youtubemusic", name: "YouTube Music", hint: "整行同步，跟 YouTube Music 一致" },
        { id: "simpmusic", name: "SimpMusic 歌词库", hint: "社区歌词，按 YouTube 视频找" },
        { id: "kugou", name: "酷狗音乐", hint: "有 KRC 时逐字" }
    ]
    readonly property var providerIds: root.providers.map(p => p.id)

    // Other ways to write a provider's name (ipc lyrics source neteasecloudmusic).
    readonly property var aliases: ({
        spicylyrics: "spicy", spicilyrics: "spicy", applemusic: "spicy", apple: "spicy", aml: "spicy",
        betterlyrics: "boidu", better: "boidu",
        ytmusic: "youtubemusic", youtube: "youtubemusic", ytm: "youtubemusic",
        simp: "simpmusic",
        neteasecloudmusic: "netease", neteasemusic: "netease", ne: "netease",
        qqmusic: "qq", tencent: "qq",
        kuwo: "kuwo", kw: "kuwo",
        kugoumusic: "kugou"
    })

    // A provider's id out of however it was written ("QQ Music", "YouTube-Music"); "auto"; or ""
    // when it is none of them.
    function providerId(x) {
        const k = String(x).toLowerCase().replace(/[^a-z0-9]/g, "")
        if (k === "auto")
            return "auto"
        if (root.providerIds.indexOf(k) >= 0)
            return k
        return root.aliases[k] !== undefined ? root.aliases[k] : ""
    }

    // Where each stands for the track on now: "loading", "word", "synced", "none", "offline".
    property var sourceStates: ({})

    // The current track's gather context, kept so picking a source in the menu can
    // re-choose from the answers already in hand instead of asking everyone again.
    property var currentCtx: null

    // "word" or "synced": how the lyrics on screen are timed (known also when they came from
    // the cache, where no provider was asked).
    property string sourceKind: ""


    // ----- the source picker (LyricsSources.qml) -----
    property bool pickerOpen: false
    property string pickerScreen: ""
    property real pickerX: -1       // where to open it, in the widget's design pixels (-1: the screen's middle)
    property real pickerY: -1
    property real pickerH: 0        // the lyrics card's height, so the list can sit clear of it

    function providerName(id) {
        const p = root.providers.find(x => x.id === id)
        return p ? p.name : String(id)
    }

    function openPicker(screenName, x, y, h) {
        root.pickerScreen = screenName !== "" ? screenName : root.screenName
        root.pickerX = x === undefined ? -1 : x
        root.pickerY = y === undefined ? -1 : y
        root.pickerH = h === undefined ? 0 : h
        root.pickerOpen = true
    }

    function closePicker() {
        root.pickerOpen = false
    }

    function togglePicker(screenName, x, y, h) {
        if (root.pickerOpen)
            root.closePicker()
        else
            root.openPicker(screenName, x, y, h)
    }

    function fromCache(ctx, text) {
        if (ctx.serial !== root.serial)
            return
        // An entry the Spicy Lyrics API produced is only kept for 30 days (its rules), so it is
        // dropped here instead of being shown one last time.
        // An entry the Spicy Lyrics API produced is only kept for 30 days (its rules), and one written
        // under an older provider list is asked for once more rather than trusted.
        let got = root.parseStored(text)
        if (LM.cacheExpired(got, got ? got.provider : "", Date.now() / 1000) || LM.cacheOldRev(got, root.cacheRev)
                || LM.translationOldRev(got))
            got = null
        // Whatever is in the cache is a fallback for the rest of this request: a re-ask that comes back
        // with nothing (a provider throttling us, a source that will not match this cut) must not leave
        // the song with no lyrics when a usable answer is sitting on disk.
        if (got !== null && got.synced !== "")
            ctx.fallback = got
        const pinned = root.trackSources[ctx.id]
        if (pinned && (!got || got.provider !== pinned)) {
            const pinnedCache = Object.assign({}, ctx, { pinned: pinned })
            root.runScript(["get-provider", ctx.hash, pinned], cached => {
                if (ctx.serial !== root.serial) return
                const exact = root.parseStored(cached)
                if (exact && exact.provider === pinned && !LM.cacheExpired(exact, pinned, Date.now() / 1000)
                    && !LM.cacheOldRev(exact, root.cacheRev) && !LM.translationOldRev(exact)) {
                    if (!root.wordsOn && exact.synced !== "") exact.synced = LM.stripWords(exact.synced)
                    if (root.showPinnedCache(ctx, exact, pinned)) return
                }
                root.gather(pinnedCache)
            })
            return
        }
        if (pinned && got && got.provider === pinned) {
            if (!root.wordsOn && got.synced !== "") got.synced = LM.stripWords(got.synced)
            if (root.showPinnedCache(ctx, got, pinned)) return
        }
        // with "Word by word" off, a text kept with its word timing is shown line by line too
        if (got !== null && !root.wordsOn && got.synced !== "")
            got.synced = LM.stripWords(got.synced)
        if (got !== null && root.apply(ctx, got, "cache")) {
            if (pinned) root.gather(ctx)
            return
        }
        if (!pinned && ctx.url.indexOf("file://") === 0) {
            root.runScript(["local", ctx.url], t => root.fromFile(ctx, t))
            return
        }
        root.gather(ctx)
    }

    function showPinnedCache(ctx, got, pinned) {
        const lines = LM.foldEchoes(LM.parseLrc(got.synced || ""))
        if (lines.length === 0 || LM.isNoLyricsNotice(lines)) return false
        ctx.pinned = pinned
        ctx.quiet = true
        ctx.cached = got
        ctx.pinnedCached = {
            id: pinned,
            kind: got.words === "yes" ? "word" : "synced",
            text: got.synced,
            lines: lines,
            duration: got.duration || 0
        }
        if (!root.apply(ctx, got, "cache")) return false
        if (ctx.gatherStarted) return true
        root.currentCtx = ctx
        ctx.results = [ctx.pinnedCached]
        ctx.pending = root.providers.length
        ctx.done = false
        ctx.waiting = false
        ctx.shown = true
        ctx.shownId = pinned
        ctx.shownText = got.synced
        const states = {}
        for (const p of root.providers) states[p.id] = "loading"
        root.sourceStates = states
        ctx.gatherStarted = true
        for (const p of root.providers) {
            const id = p.id
            root.ask(id, ctx, res => {
                root.arrived(ctx, id, res)
                if (id !== "boidu") root.boiduRelease(ctx, res)
            })
        }
        return true
    }

    function fromFile(ctx, text) {
        if (ctx.serial !== root.serial)
            return
        if (!ctx.pinned && String(text).trim() !== "" && root.apply(ctx, { synced: text }, "file"))
            return
        root.gather(ctx)
    }

    function gather(ctx) {
        if (ctx.gatherStarted) return
        ctx.gatherStarted = true
        root.currentCtx = ctx
        ctx.results = ctx.pinnedCached ? [ctx.pinnedCached] : []
        const skip = ctx.skip || []
        ctx.pending = root.providers.filter(p => skip.indexOf(p.id) < 0).length
        // what the skipped ones said ten minutes ago still counts as an answer
        if (skip.length > 0) ctx.answered = true
        ctx.done = false
        ctx.waiting = false
        ctx.shown = ctx.quiet === true || !!ctx.pinnedCached
        ctx.shownId = ctx.pinnedCached ? ctx.pinnedCached.id : (ctx.cached && ctx.cached.provider ? ctx.cached.provider : "")
        ctx.shownText = ctx.pinnedCached ? ctx.pinnedCached.text : (ctx.cached ? ctx.cached.synced : "")
        const states = {}
        for (const p of root.providers)
            states[p.id] = skip.indexOf(p.id) >= 0 ? "none" : "loading"
        root.sourceStates = states
        for (const p of root.providers) {
            const id = p.id
            if (skip.indexOf(id) >= 0) continue
            root.ask(id, ctx, res => {
                root.arrived(ctx, id, res)
                if (id !== "boidu")
                    root.boiduRelease(ctx, res)
            })
        }
    }

    function ask(id, ctx, cb) {
        if (id === "spicy")
            root.pSpicy(ctx, cb)
        else if (id === "boidu")
            root.pBoidu(ctx, cb)
        else if (id === "youtubemusic")
            root.pYoutubeMusic(ctx, cb)
        else if (id === "simpmusic")
            root.pSimpmusic(ctx, cb)
        else if (id === "lrclib")
            root.pLrclib(ctx, cb)
        else if (id === "netease")
            root.pNetease(ctx, cb)
        else if (id === "qq")
            root.pQq(ctx, cb)
        else if (id === "kuwo")
            root.pKuwo(ctx, cb)
        else if (id === "kugou")
            root.pKugou(ctx, cb)
        else if (id === "lyricsplus")
            root.pLyricsplus(ctx, cb)
        else
            cb({ state: "none" })
    }

    function arrived(ctx, id, res) {
        if (ctx.serial !== root.serial)
            return
        const st = Object.assign({}, root.sourceStates)
        let usable = false
        if (res.state === "found") {
            const lines = LM.foldEchoes(LM.parseLrc(res.text || ""))
            // A provider's "pure music, no lyrics" notice is not a lyric: the song is an instrumental.
            const notice = lines.length > 0 && LM.isNoLyricsNotice(lines)
            if (notice)
                console.log("[lyrics] " + id + " only has a \"no lyrics\" notice for this song, ignored")
            if (lines.length > 0 && !notice) {
                usable = true
                st[id] = res.kind === "word" ? "word" : "synced"
                // Remember who can translate this track: the button and the auto switch need it.
                if (res.trans)
                    root.noteTranslation(ctx.id, id, res.trans)
                if (!ctx.done)
                    // A provider-matched word-timed result is already the same song from that
                    // provider's own search: use its timing even if another provider wrote the
                    // same lyric with different kana/kanji or punctuation (Kugou KRC vs Apple).
                    ctx.results.push({ id: id, kind: res.kind === "word" ? "word" : "synced", text: res.text, trans: res.trans || "", lines: lines, duration: res.duration || 0, trusted: res.trusted === true || res.kind === "word" })
            } else {
                st[id] = "none"
                if (res.instrumental === true || notice)
                    ctx.instrumental = true
            }
        } else {
            // "absent" is the source saying it has nothing to give for this song at all - YouTube
            // Music answers "Lyrics not available" to every anonymous request now, so calling that
            // "not found" sent the reader looking for a fault in their own setup.
            st[id] = res.state === "throttled" ? "throttled"
                : res.state === "offline" ? "offline"
                : res.state === "absent" ? "absent"
                : res.state === "key" ? "key"
                : res.state === "badkey" ? "badkey" : "none"
        }
        if (res.state !== "offline")
            ctx.answered = true
        root.sourceStates = st
        ctx.pending -= 1
        if (ctx.done)
            return
        root.progress(ctx, usable)
    }

    function choose(ctx) {
        const pinned = ctx.pinned || root.trackSources[ctx.id] || ""
        return LM.chooseTrackLyrics(ctx.results, root.providerIds, ctx.length,
            pinned, root.preferred, root.wordsOn, root.showTranslation,
            pinned !== "" && root.handPins[ctx.id] === pinned)
    }

    function progress(ctx, usable) {
        const pinned = ctx.pinned || root.trackSources[ctx.id]
        const pinnedReady = pinned
            && ctx.results.some(r => r.id === pinned)
        // A source fixed for this track must not be preceded by another provider's quick
        // preview: that preview gets replaced a second later and makes the new song flash.
        // Wait for the pinned source to answer; if it has nothing, fall back then.
        const pinnedState = pinned ? (root.sourceStates[pinned] || "") : ""
        const pinnedStillAsking = !!pinned && !pinnedReady
            && (pinnedState === "" || pinnedState === "loading")
        // A source that only has this song line by line does not settle the question: another
        // provider may still be bringing the same words timed one by one, and that is worth waiting
        // out (chooseTrackLyrics picks it). This is true in Auto too - a slow word-timed answer must
        // not lose to an early line-synced one just because the old fallback timer fired first.
        const haveWord = ctx.results.some(r => r.kind === "word")
        const pinnedByHand = pinned && root.handPins[ctx.id] === pinned
        const waitForWord = root.wordsOn && !haveWord && ctx.pending > 0 && !pinnedByHand
        if (ctx.pending <= 0 || (pinnedReady && !waitForWord)) {
            root.finalize(ctx)
            return
        }
        if (ctx.results.length === 0)
            return
        if (!ctx.shown && !pinnedStillAsking) {
            const ch = root.choose(ctx)
            if (ch) {
                ctx.shown = true
                ctx.shownId = ch.id
                ctx.shownText = ch.text
                root.apply(ctx, { synced: ch.text, trans: ch.trans || "", duration: root.durationOf(ctx, ch.id) }, ch.id, false)
            }
        } else if (ctx.shown) {
            // If a word-timed source lands while a line-synced one is already on screen, show it
            // at once instead of keeping the worse timing until the 8 s fallback expires.
            const ch = root.choose(ctx)
            if (ch && ch.kind === "word"
                    && (ctx.shownId !== ch.id || ctx.shownText !== ch.text)) {
                ctx.shownId = ch.id
                ctx.shownText = ch.text
                root.apply(ctx, { synced: ch.text, trans: ch.trans || "",
                                  duration: root.durationOf(ctx, ch.id) }, ch.id, false)
            }
        }
        if (!ctx.waiting) {
            ctx.waiting = true
            // Providers that fetch in several steps (search -> lyric -> KRC decode) can take past
            // 10 s. While a word-timed answer is still pending, give them enough room to finish;
            // the line already on screen stays interactive meanwhile.
            root.run(["sleep", (waitForWord || pinnedStillAsking) ? "24" : "8"], () => root.finalize(ctx))
        }
    }

    function durationOf(ctx, id) {
        const r = ctx.results.find(x => x.id === id)
        return r ? r.duration : 0
    }

    function finalize(ctx) {
        if (ctx.serial !== root.serial || ctx.done)
            return
        ctx.done = true
        root.finalizeNow(ctx)
    }

    // Get a translation under the words that are on. A source that has one of its own is worth
    // more than a pin that has none - its translation was written for ITS words, so nothing lands
    // a line out of step - unless the words on screen are word-by-word: that timing is worth more
    // than the source's own translation, and a machine one fills in under it instead.
    function fillTranslation(ctx) {
        if (!root.showTranslation || root.lines.length === 0
                || (root.isChineseTarget(root.machineLang) && root.lines.some(l => l.trans)))
            return
        // Chinese uses the words' own provider translation; other targets use Google.
        const own = root.isChineseTarget(root.machineLang) ? (root.transCache[root.trackId] || {})[root.source] : ""
        if (own && root.attachTranslationNow(root.convertForLang(own, root.machineLang)))
            return
        const mkey = root.machineKey
        // A kept machine translation is already exact for these lines: do not sit through the
        // 2.2 s provider-translation grace period before showing it. Probe memory, then disk,
        // and only fall back to that wait when there really is no kept translation.
        const mem = root.machineCache[mkey]
        if (mem !== undefined) {
            if (root.applyMachine(mem))
                return
        }
        if (!root.machineSeen[mkey]) {
            const seen = Object.assign({}, root.machineSeen)
            seen[mkey] = true
            root.machineSeen = seen
            const at = root.serial
            root.runScript(["get", Qt.md5(mkey + "#machine")], text => {
                if (at !== root.serial)
                    return
                const o = root.parseJson(String(text).trim())
                const tr = o && typeof o.trans === "string" ? o.trans : ""
                if (tr !== "") {
                    const cache = Object.assign({}, root.machineCache)
                    cache[mkey] = tr
                    root.machineCache = cache
                    if (root.applyMachine(tr))
                        return
                }
                root.awaitProviderTranslation()
            })
            return
        }
        root.awaitProviderTranslation()
    }

    function awaitProviderTranslation() {
        // Translation is a display choice, not source memory. Selecting a translated provider is
        // handled by chooseLyricsWith(wantTrans) during a refresh; never pin the track here, or
        // turning translation on silently overrides Auto (and survives after it is turned off).
        // A provider may still be answering with a translation of its own (the pick is settled
        // as soon as a pinned source answers, before the others are in): look again in a moment
        // before making one up.
        if (root.awaitingTranslation !== root.trackId) {
            root.awaitingTranslation = root.trackId
            translationDelay.restart()
            return
        }
        root.awaitingTranslation = ""
        root.machineTranslate()
    }

    function finalizeNow(ctx) {
        const ch = root.choose(ctx)
        const kept = ctx.cached || null
        if (ch === null) {
            if (ctx.pinnedCached) {
                root.keep(ctx, ctx.pinnedCached.text, ctx.pinnedCached.duration,
                    ctx.pinnedCached.kind === "word" ? "yes" : "no", ctx.pinnedCached.id,
                    ctx.pinnedCached.trans || "")
            }
            // Before showing nothing: a cached answer beats an empty screen. This is what a throttled
            // (or otherwise unreachable) pinned source used to cost - the pin asked again, the pin
            // answered "slow down", and the lyrics that were in the cache were already dropped.
            if (ctx.fallback && ctx.fallback.synced !== "") {
                const fb = ctx.fallback
                if (!root.wordsOn && fb.synced !== "")
                    fb.synced = LM.stripWords(fb.synced)
                if (root.apply(ctx, fb, "cache")) {
                    console.log("[lyrics] nothing new this time; showing the cached "
                                + (fb.provider || "?") + " instead")
                    return
                }
            }
            if (ctx.pinned || root.trackSources[ctx.id]) {
                root.lines = []
                root.source = ""
                root.sourceKind = ""
                root.status = ctx.answered ? "none" : "offline"
                return
            }
            if (ctx.quiet === true && kept) {
                // stamped as asked only when somebody answered, or it would never be asked again
                if (ctx.answered)
                    root.keep(ctx, kept.synced, kept.duration, "no", kept.provider, kept.trans || "")
            } else if (ctx.shown !== true) {
                if (ctx.instrumental === true)
                    root.apply(ctx, { instrumental: true }, "lrclib", true)
                else
            root.finishMiss(ctx)
            }
            return
        }
        const dur = root.durationOf(ctx, ch.id)
        const words = ch.kind === "word" ? "yes" : "no"
        console.log("[lyrics] using " + ch.id + " (" + (ch.kind === "word" ? "word by word" : "synced") + ")")
        // Only the translation of the source that won: another source's is written against the
        // timings of ITS cut of the song, and pasting it on these words puts it lines out of
        // step. When nobody has one, a machine translation fills in (machineTranslate).
        const trans = ch.trans || ""
        if (ctx.quiet === true && ch.kind !== "word" && kept && !ctx.pinned) {
            // nothing better than what is on screen - unless the one that is on screen has no
            // translation and the cache does not have one either: then show the translated one
            // (and keep it, so the next play has it without asking again)
            if (trans && trans !== (kept.trans || "")) {
                root.apply(ctx, { synced: ch.text, trans: trans, duration: dur, words: words, provider: ch.id }, ch.id, true)
                return
            }
            root.keep(ctx, kept.synced, kept.duration, "no", kept.provider, kept.trans || "")
            return
        }
        if (ctx.shown === true && ctx.shownId === ch.id && ctx.shownText === ch.text) {
            ctx.shownInterim = false
            if (trans && !root.lines.some(l => l.trans))
                root.apply(ctx, { synced: ch.text, trans: trans, duration: dur, words: words, provider: ch.id }, ch.id, true)
            else
                root.keep(ctx, ch.text, dur, words, ch.id, trans)
            return
        }
        root.apply(ctx, { synced: ch.text, trans: trans, duration: dur, words: words, provider: ch.id }, ch.id, true)
    }

    function keep(ctx, synced, duration, words, provider, trans) {
        // `at` is when it was written: the Spicy Lyrics API wants nothing it returns kept for more
        // than 30 days, and an entry cannot expire without knowing its own age.
        const json = JSON.stringify({ synced: synced, trans: trans || "", duration: duration || 0, words: words, provider: provider || "", rev: root.cacheRev, transRev: LM.translationRevOf(provider || ""), at: Math.round(Date.now() / 1000) })
        // one argument to a program is 128 kB at most
        if (json.length >= 120000)
            return
        // A fresh answer must not cost a better one already kept. A re-probe that comes back with
        // line timing only used to overwrite a cached word-by-word entry - on 2026-11-08 that left
        // songs which had netease's syllable timing with plain line timing, and no highlight. Pinned
        // tracks are exempt: there the user chose the source and gets what they asked for.
        if (!!root.trackSources[ctx.id]) {
            root.runScript(["put", ctx.hash, json], () => {})
            return
        }
        root.runScript(["get", ctx.hash], cached => {
            const old = root.parseStored(cached)
            const oldKept = old && old.synced !== "" && old.words === "yes"
                && !LM.cacheExpired(old, old.provider || "", Date.now() / 1000)
            if (oldKept && words !== "yes") {
                console.log("[lyrics] keep: " + provider + " is line timing, the cached "
                            + (old.provider || "?") + " has word timing - keeping it")
                return
            }
            root.runScript(["put", ctx.hash, json], () => {})
        })
    }

    function finishMiss(ctx) {
        if (!ctx.answered) {
            // No provider ever answered (no network, or no curl): nothing was learned about
            // the track, so it is asked again the next time it is requested.
            console.log("[lyrics] no answer from any lyrics service (is curl installed and the network up?)")
            root.status = "offline"
            root.trackId = ""
            return
        }
        // Remember which sources said no (the skipped ones included), keeping the first time: a
        // source that keeps failing to answer must not stretch the others' ten minutes.
        const gone = root.providerIds.filter(p => root.sourceStates[p] === "none" || root.sourceStates[p] === "absent")
        const m = Object.assign({}, root.misses)
        const prev = m[ctx.id]
        if (gone.length > 0)
            m[ctx.id] = { at: prev && Date.now() - prev.at < 600000 ? prev.at : Date.now(), gone: gone }
        else
            delete m[ctx.id]
        root.misses = m
        root.status = "none"
    }

    function fromApi(o) {
        return {
            synced: typeof o.syncedLyrics === "string" ? o.syncedLyrics : "",
            // word timing, when the record has it, is only in the Lyricsfile YAML
            lyricsfile: typeof o.lyricsfile === "string" ? o.lyricsfile : "",
            hasWordSync: o.hasWordSync === true,
            instrumental: o.instrumental === true,
            duration: typeof o.duration === "number" ? o.duration : 0,
            album: typeof o.albumName === "string" ? o.albumName : ""
        }
    }

    property int tokenGeneration: 0

    // One batch process per lyrics revision, guarded against late provider/song responses.
    function prepareTokens(ctx, lines, quiet) {
        const generation = ++root.tokenGeneration
        if (!LQ.dictionaryTokens) { root.publish(ctx, lines, quiet); return }
        const texts = []
        for (const l of lines) {
            // A word-timed line gets the rule-based cut first, so it is never left without tokens while
            // the dictionary answers; the dictionary's words replace it a moment later if they arrive.
            // A line stamped once is a WHOLE-LINE source (Apple's `Line` type writes its start as a
            // single <t>): there is no word timing in it at all, and cutting it by marks gives the
            // whole line as one sticker - "君の街をさまよう" as a single unbreakable word. Those
            // lines are the dictionary's job the same way a plain LRC is.
            l.wordTimed = !!(l.marks && l.marks.length > 1)
            if (l.wordTimed)
                l.tokens = LM.rhythmTokens(LM.timedTokens(l.text, l.marks), l.text)
            // ...and every line that has CJK in it is asked for, word-timed or not. The timings are
            // what make Apple and KRC usable; the WORDS still have to come from somewhere, and the
            // rule-based cut is the reason a held syllable lifted "思いが" instead of "思い".
            if (/[\u3040-\u30ff\u3400-\u9fff\uff66-\uff9f]/.test(l.text) && texts.indexOf(l.text) < 0)
                texts.push(l.text)
            if (l.bg && /[\u3040-\u30ff\u3400-\u9fff]/.test(l.bg.text) && texts.indexOf(l.bg.text) < 0)
                texts.push(l.bg.text)
        }
        const payload = JSON.stringify(texts)
        if (texts.length === 0 || payload.length > 24000) { root.publish(ctx, lines, quiet); return }
        root.run(["python3", Directories.script("lyrics/segment.py"), payload], output => {
            if (ctx.serial !== root.serial || generation !== root.tokenGeneration) return
            try {
                const result = JSON.parse(output)
                if (!Array.isArray(result) || result.length !== texts.length) throw new Error("invalid segmentation")
                // Verify content survives before publishing a new layout.
                for (const l of lines) {
                    const n = texts.indexOf(l.text)
                    if (n < 0 || !root.validTokens(l.text, result[n]))
                        continue
                    // A word-timed line keeps the syllables the SOURCE timed - those are the performance,
                    // and a dictionary has no business cutting inside one (there is no measured time in
                    // the middle of a syllable, only an interpolation). The dictionary only decides
                    // which of those syllables belong to the same word.
                    if (l.wordTimed)
                        l.tokens = LM.groupByWords(LM.timedTokens(l.text, l.marks), result[n].map(t => t.s))
                    else
                        l.tokens = LM.rhythmTokens(result[n], l.text)
                    if (l.bg) {
                        const b = texts.indexOf(l.bg.text)
                        if (b >= 0 && root.validTokens(l.bg.text, result[b])) l.bg.tokens = LM.rhythmTokens(result[b], l.bg.text)
                    }
                }
            } catch (err) { console.warn("[lyrics] dictionary fallback: " + err) }
            root.publish(ctx, lines, quiet)
        })
    }

    // The one place the lines of a track go on screen: keeps the serial they belong to (so a
    // late answer cannot be taken for the track that is on now) and looks for a translation
    // when the source gave none.
    property int linesSerial: 0
    // True for a replacement that is part of the initial provider race, not a user/source
    // switch: the widget swaps it in place without the 170 ms fade-out + reveal.
    property bool linesQuietly: false
    // The replacement only attached subtitles to the same lines (source/machine translation):
    // the lyric rows themselves have not changed and must not be revealed again.
    property bool linesTranslationOnly: false
    // The widget fades the old lines out before a same-track replacement swaps in.
    signal linesFadingOut()
    // A same-track replacement that swaps in at once (a quiet upgrade to a better source found
    // in the background): emitted just before, so the widget can carry its diamond across.
    signal linesReplacing()
    property var pendingLines: null
    property int pendingSerial: 0
    property var pendingCtx: null
    Timer {
        id: pendingLinesTimer
        interval: 170
        onTriggered: {
            if (!root.pendingLines || root.pendingSerial !== root.serial)
                return
            const lines = root.pendingLines
            const ctx = root.pendingCtx
            root.pendingLines = null
            root.pendingCtx = null
            root.lines = lines
            root.linesSerial = root.pendingSerial
            root.afterPublish(ctx, lines)
        }
    }
    // The dictionary tokeniser runs asynchronously, so a line only exists after `publish()`.
    // Translation used to be asked for in `finalize()`, before those lines were on screen: the
    // request saw the old lines (or none) and the new lines arrived without a subtitle until the
    // translation button was flicked off and on. Ask again once the lines are actually live.
    function afterPublish(ctx, lines) {
        if (!root.showTranslation || !lines || lines.length === 0)
            return
        if (root.isChineseTarget(root.machineLang) && lines.some(l => l.trans))
            return
        root.fillTranslation(ctx)
    }
    function publish(ctx, lines, quiet) {
        if (ctx.serial !== root.serial)
            return
        root.linesQuietly = quiet === true
        root.linesTranslationOnly = false
        if (root.lines.length > 0 && quiet !== true) {
            // Let the current lines fade first, then swap (no abrupt cut mid-song).
            const wasPending = root.pendingLines !== null
            root.pendingLines = lines
            root.pendingSerial = ctx.serial
            root.pendingCtx = ctx
            if (!wasPending)
                root.linesFadingOut()
            pendingLinesTimer.restart()
            return
        }
        root.pendingLines = null
        root.pendingCtx = null
        pendingLinesTimer.stop()
        if (root.lines.length > 0)
            root.linesReplacing()
        root.lines = lines
        root.linesSerial = ctx.serial
        root.afterPublish(ctx, lines)
    }

    function validTokens(text, toks) {
        return Array.isArray(toks) && toks.every(t => typeof t.s === "string")
            && toks.map(t => t.s).join("") === text.replace(/[\s()（）]/g, "")
    }

    function apply(ctx, got, source, store) {
        if (ctx.serial !== root.serial)
            return true
        if (got.instrumental === true && !got.synced) {
            root.lines = []
            root.status = "instrumental"
            root.source = source
            if (store)
                root.runScript(["put", ctx.hash, JSON.stringify({ instrumental: true })], () => {})
            return true
        }
        const parsedLines = LM.parseLrc(got.synced || "")
        const from = (source === "cache" && got.provider) ? got.provider : source
        // only THIS source's translation: the stamps of another one's spelling of the song can
        // drift, and a translation pasted a line out of step looks worse than none
        const transText = got.trans || ((root.transCache[ctx.id] || {})[from] || "")
        if (transText) {
            if (root.isChineseTarget(root.machineLang)) {
                LM.attachTranslation(parsedLines, root.convertForLang(transText, root.machineLang))
                root.machineApplied = ""
            }
            if (got.trans)
                root.noteTranslation(ctx.id, from, got.trans)
        }
        const lines = LM.foldEchoes(parsedLines)
        // (also catches a notice kept in the cache or a .lrc file from before it was ignored:
        // false sends the song to the providers again, and it ends up as an instrumental)
        if (lines.length === 0 || LM.isNoLyricsNotice(lines))
            return false
        root.prepareTokens(ctx, lines, false)
        root.versionDiff = (got.duration > 0 && ctx.length > 0) ? got.duration - ctx.length : 0
        root.status = "ready"
        root.source = from
        // A line stamped once is not word timing: calling that "word" put 逐字 on a source that
        // gives one stamp per line, and the picker promised what the sheet did not do.
        root.sourceKind = lines.some(l => l.marks && l.marks.length > 1) ? "word" : "synced"
        if (store)
            // only the source's own translation is kept: a machine one lives under its own key,
            // so it is never mistaken for something this source provided
            root.keep(ctx, got.synced, got.duration, got.words || "", got.provider || source, got.trans || "")
        // Kept from before there were several providers (or before word timing): the lyrics are
        // on, and the others are asked in the background for a better one.
        // (and a song kept as line-synced by an older list of providers is asked once more:
        // one that was added since may have it word by word)
        // Here: every play of a song whose kept lyrics are not word by word asks again (the kept
        // ones stay on screen meanwhile), so a source that has it word by word, Boidu above all,
        // is found once it can answer. A kept word-by-word text is final.
        // (also, with translations on, a kept word-by-word text that has no translation of its
        // own is looked at again once, so a provider that can translate it gets its say)
        if (source === "cache" && (got.words !== "yes" || (root.showTranslation && !transText))) {
            ctx.quiet = true
            ctx.cached = got
            ctx.pinned = root.trackSources[ctx.id] || ""
            root.gather(ctx)
        }
        return true
    }

    // ----- LRCLIB -----
    // The exact lookup, then a search by title and artist, then a free-text search; then the
    // next candidate. Word timed where the record's Lyricsfile carries words (hasWordSync),
    // else the first line-synced record found, held while the remaining steps look for words.
    function pLrclib(ctx, cb) {
        const st = { answered: false }
        const next = i => {
            if (ctx.serial !== root.serial)
                return
            if (i >= ctx.cands.length) {
                cb({ state: st.answered ? "none" : "offline" })
                return
            }
            const c = ctx.cands[i]
            const steps = []
            const sig = "artist_name=" + encodeURIComponent(c.artist) + "&track_name=" + encodeURIComponent(c.title)
            // /get wants all four of artist, title, album and length; without them go to search.
            if (i === 0 && ctx.album !== "" && ctx.length > 0)
                steps.push({ kind: "get", url: root.base + "/get?" + sig + "&album_name=" + encodeURIComponent(ctx.album) + "&duration=" + Math.round(ctx.length) })
            steps.push({ kind: "search", url: root.base + "/search?track_name=" + encodeURIComponent(c.title) + (c.artist !== "" ? "&artist_name=" + encodeURIComponent(c.artist) : "") })
            steps.push({ kind: "search", url: root.base + "/search?q=" + encodeURIComponent((c.artist + " " + c.title).trim()) })
            root.lrclibStep(ctx, steps, 0, st, found => found ? cb(found) : next(i + 1))
        }
        next(0)
    }

    function lrclibStep(ctx, steps, k, st, done) {
        if (ctx.serial !== root.serial)
            return
        if (k >= steps.length) {
            done(st.fallback || null)
            return
        }
        const step = steps[k]
        console.log("[lyrics] lrclib " + step.kind + " " + step.url)
        root.http(step.url, (status, body) => {
            if (ctx.serial !== root.serial)
                return
            // 200 and 404 are the service answering; anything else is not.
            if (status === 200 || status === 404)
                st.answered = true
            let best = null
            if (status === 200) {
                const parsed = root.parseJson(body)
                if (step.kind === "get")
                    best = (parsed && typeof parsed === "object" && !Array.isArray(parsed)) ? parsed : null
                else
                    best = Array.isArray(parsed) ? LM.pickBest(parsed, ctx.length) : null
            }
            if (best) {
                const a = root.fromApi(best)
                if (a.instrumental && !a.synced && !a.hasWordSync) {
                    done({ state: "found", instrumental: true, text: "", duration: a.duration })
                    return
                }
                if (a.hasWordSync && a.lyricsfile !== "") {
                    const w = LM.lyricsfileToLrc(a.lyricsfile)
                    if (w.word && LM.parseLrc(w.text).length > 0) {
                        done({ state: "found", kind: "word", text: w.text, duration: a.duration, album: a.album })
                        return
                    }
                }
                // A line-synced record is held, not answered with yet: the exact lookup often
                // lands on one while a search result for the same cut is word timed, and the
                // steps left are the ones that would have run anyway had this found nothing.
                if (a.synced && LM.parseLrc(a.synced).length > 0 && !st.fallback)
                    st.fallback = { state: "found", kind: "synced", text: a.synced, duration: a.duration, album: a.album }
            }
            root.lrclibStep(ctx, steps, k + 1, st, done)
        })
    }

    // ----- NetEase Cloud Music: word by word ("yrc") where it has it, else synced -----
    function pNetease(ctx, cb) {
        root.searchSong(ctx, "netease", root.wordBase + "/search/get/web?csrf_token=&hlpretag=&hlposttag=&type=1&offset=0&total=true&limit=8&s=",
                        body => {
                            const o = root.parseJson(body)
                            return o && o.result && Array.isArray(o.result.songs) ? o.result.songs : null
                        }, root.wordHeaders, (id, st, done) => root.neteaseLyric(ctx, id, st, done), cb)
    }

    function neteaseLyric(ctx, id, st, done) {
        const urls = [
            root.wordBase + "/song/lyric/v1?id=" + id + "&lv=-1&kv=-1&tv=-1&rv=-1&yv=-1&ytv=-1&yrv=-1",
            root.wordBase + "/song/lyric/v1?id=" + id + "&lv=1&yv=1&tv=-1"
        ]
        let plain = ""
        const tryUrl = k => {
            if (ctx.serial !== root.serial)
                return
            if (k >= urls.length) {
                done(plain !== "" ? { state: "found", kind: "synced", text: plain, duration: 0 } : null)
                return
            }
            console.log("[lyrics] netease lyric " + urls[k])
            root.http(urls[k], (status, body) => {
                if (ctx.serial !== root.serial)
                    return
                if (status === 200 && root.throttledBody(body)) {
                    root.coolDown("netease")
                    tryUrl(k + 1)
                    return
                }
                if (status === 200)
                    st.answered = true
                const o = status === 200 ? root.parseJson(body) : null
                const yrc = o && o.yrc && typeof o.yrc.lyric === "string" ? o.yrc.lyric : ""
                // The WORD-BY-WORD translation (ytlrc) before the line-by-line one (tlyric).
                //
                // Both carry the same translated text, but only ytlrc shares the yrc clock: measured
                // on 酔いどれ知らず, ytlrc's stamps match yrc's to 0.000 s on every line while tlyric
                // drifts - mean 0.500 s, worst 1.065 s. Those hundredths are not cosmetic: the
                // pairing in LyricsMath.attachTranslation is a stamp match, so half a second of drift
                // is what put a whole chorus on the wrong line and left others bare. When the source
                // hands us translation rows already aligned to the lyrics we are singing, there is
                // nothing left to guess.
                const tY = o && o.ytlrc && typeof o.ytlrc.lyric === "string" ? o.ytlrc.lyric : ""
                const tL = o && o.tlyric && typeof o.tlyric.lyric === "string" ? o.tlyric.lyric : ""
                // ytlrc is the only one of the two that knows where each line is: on Believer its
                // stamps match yrc 65 out of 65, while tlyric matches 0 out of 65 (it is offset by a
                // few hundredths on every line, and by a full second on 酔いどれ知らず). So it wins -
                // but not unconditionally: it is also the one that gets LEFT SHORT when a translation
                // is incomplete (Believer's own ytlrc has 65 rows to tlyric's 71). A translation with
                // a hole in it is worse than one with sloppy stamps, so a ytlrc that is clearly
                // thinner hands over to tlyric.
                const tYn = tY !== "" ? LM.parseLrc(tY).length : 0
                const tLn = tL !== "" ? LM.parseLrc(tL).length : 0
                const trans = (tYn > 0 && tYn * 10 >= tLn * 9) ? tY : tL
                const text = yrc !== "" ? LM.yrcToLrc(yrc, 0) : ""
                if (LM.parseLrc(text).length >= 3) {
                    done({ state: "found", kind: "word", text: text, trans: trans, duration: 0 })
                    return
                }
                if (plain === "" && o && o.lrc && typeof o.lrc.lyric === "string" && LM.parseLrc(o.lrc.lyric).length > 0)
                    plain = o.lrc.lyric
                if (plain !== "") {
                    done({ state: "found", kind: "synced", text: plain, trans: trans, duration: 0 })
                    return
                }
                tryUrl(k + 1)
            }, root.wordHeaders)
        }
        tryUrl(0)
    }

    // ----- QQ Music: synced -----

    // ----- Kuwo Music: synced -----
    function pKuwo(ctx, cb) {
        // The title alone as a second round: a long "artist title" query buries the answer, and Kuwo
        // only ever got one query ("rn=3" and take the first hit with an id), so a song it does have
        // could come back as not found.
        const cs = ctx.cands.slice(0, 2)
        const qs = []
        for (let i = 0; i < cs.length; i++) qs.push((cs[i].artist + " " + cs[i].title).trim())
        for (let i = 0; i < cs.length; i++)
            if (cs[i].title && cs[i].title.trim() !== "") qs.push(cs[i].title.trim())
        const heads = ["-H", "User-Agent: Mozilla/5.0 (iPhone; CPU iPhone OS 15_0 like Mac OS X)", "-H", "Referer: https://m.kuwo.cn/"]
        let answered = false
        const tryQ = i => {
            if (ctx.serial !== root.serial)
                return
            if (i >= qs.length) {
                cb({ state: answered ? "none" : "offline" })
                return
            }
            const searchUrl = "https://search.kuwo.cn/r.s?client=kt&all=" + encodeURIComponent(qs[i])
                            + "&ft=music&cluster=0&itemset=web_2013&rformat=json&encoding=utf8&rn=3"
            console.log("[lyrics] kuwo search " + searchUrl)
            root.http(searchUrl, (status, body) => {
                if (ctx.serial !== root.serial) return
                if (status === 200) answered = true
                let rid = ""
                if (status === 200 && body !== "") {
                    try {
                        const jsonSafe = String(body).replace(/'/g, '"')
                        const data = JSON.parse(jsonSafe)
                        const list = data && Array.isArray(data.abslist) ? data.abslist : []
                        for (let k = 0; k < list.length; k++) {
                            const s = list[k]
                            const targetId = s.DC_TARGETID || (s.MUSICRID ? String(s.MUSICRID).replace("MUSIC_", "") : "")
                            if (targetId && targetId !== "0") { rid = targetId; break }
                        }
                    } catch (e) {
                        const m = String(body).match(/DC_TARGETID\s*:\s*['"]?(\d+)['"]?/)
                        if (m) rid = m[1]
                    }
                }
                if (!rid) { tryQ(i + 1); return }
                const lrcUrl = "https://m.kuwo.cn/newh5/singles/songinfoandlrc?musicId=" + encodeURIComponent(rid) + "&httpsStatus=1"
                console.log("[lyrics] kuwo lrc " + lrcUrl)
                root.http(lrcUrl, (status2, body2) => {
                    if (ctx.serial !== root.serial) return
                    let text = ""
                    if (status2 === 200 && body2 !== "") {
                        try {
                            const ldata = JSON.parse(body2)
                            const lrclist = ldata && ldata.data && Array.isArray(ldata.data.lrclist) ? ldata.data.lrclist : []
                            const lines = []
                            for (let k = 0; k < lrclist.length; k++) {
                                const item = lrclist[k]
                                if (item.lineLyric && item.time) {
                                    const sec = parseFloat(item.time)
                                    if (!isNaN(sec)) {
                                        const m = Math.floor(sec / 60)
                                        const s = (sec % 60).toFixed(2)
                                        lines.push("[" + (m < 10 ? "0" + m : m) + ":" + (parseFloat(s) < 10 ? "0" + s : s) + "]" + item.lineLyric)
                                    }
                                }
                            }
                            text = lines.join("
")
                        } catch (e) {}
                    }
                    if (LM.parseLrc(text).length > 0) {
                        cb({ state: "found", kind: "synced", text: text, duration: 0 })
                        return
                    }
                    tryQ(i + 1)
                }, heads)
            })
        }
        tryQ(0)
    }
    // ----- QQ Music: word by word when the song has a QRC, line synced otherwise -----
    // lyric_download.fcg (lrctype=4) carries the karaoke file encrypted as hex: QQ's own 3DES
    // variant then zlib. contentts is the translation LRC, contentroma another QRC. qrc-decode.py
    // turns them into the KRC-shaped text krcToLrc already reads; the old lrc endpoint is the
    // fallback and the only source for songs with no QRC.
    function pQq(ctx, cb) {
        const heads = ["-H", "Referer: https://y.qq.com/", "-H", "User-Agent: Mozilla/5.0"]
        const cdata = (body, tag) => {
            const m = String(body).match(new RegExp("<" + tag + "(?:\\s[^>]*)?>([\\s\\S]*?)</" + tag + ">"))
            if (!m)
                return ""
            let s = m[1].trim()
            if (s.indexOf("<![CDATA[") === 0)
                s = s.slice(9)
            if (s.slice(-3) === "]]>")
                s = s.slice(0, -3)
            return s.trim()
        }
        // Search goes through the web player's musicu gateway now: the old client_search_cp
        // endpoint answers 500. No comm block - with comm.ct=24 the gateway answers code 0
        // with an empty song list (verified 2026-12-23).
        root.searchSong(ctx, "qq", q => ({
                            url: "https://u.y.qq.com/cgi-bin/musicu.fcg",
                            body: JSON.stringify({ req: {
                                method: "DoSearchForQQMusicDesktop",
                                module: "music.search.SearchCgiService",
                                param: { num_per_page: 8, page_num: 1, query: q, search_type: 0 }
                            } })
                        }),
                        body => {
                            const o = root.parseJson(body)
                            const list = o && o.req && o.req.data && o.req.data.body && o.req.data.body.song
                                ? o.req.data.body.song.list : null
                            if (!Array.isArray(list))
                                return null
                            return list.map(s => ({
                                id: { mid: s.mid, musicId: Number(s.id || s.songid || 0) },
                                name: s.name || s.songname || s.title || "",
                                artists: s.singer || [],
                                duration: (Number(s.interval) || 0) * 1000
                            }))
                        }, heads, (song, st, done) => {
                            const mid = song && song.mid ? song.mid : ""
                            const musicId = song && song.musicId ? Number(song.musicId) : 0
                            const fallback = () => {
                                const url = "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg?g_tk=5381&format=json&inCharset=utf8&outCharset=utf-8&nobase64=1&songmid=" + encodeURIComponent(mid)
                                console.log("[lyrics] qq lyric " + url)
                                root.http(url, (status, body) => {
                                    if (ctx.serial !== root.serial)
                                        return
                                    if (status === 200)
                                        st.answered = true
                                    const o = status === 200 ? root.parseJson(body) : null
                                    const text = o && typeof o.lyric === "string" ? LM.unescapeEntities(o.lyric) : ""
                                    const trans = o && typeof o.trans === "string" ? LM.unescapeEntities(o.trans) : ""
                                    done(LM.parseLrc(text).length > 0
                                        ? { state: "found", kind: "synced", text: text,
                                            trans: LM.parseLrc(trans).length > 0 ? trans : "", duration: 0 }
                                        : null)
                                }, heads)
                            }
                            if (!mid) {
                                done(null)
                                return
                            }
                            if (musicId <= 0) {
                                fallback()
                                return
                            }
                            const qurl = "https://c.y.qq.com/qqmusic/fcgi-bin/lyric_download.fcg?version=15&miniversion=82&lrctype=4&musicid=" + encodeURIComponent(musicId)
                            console.log("[lyrics] qq qrc " + qurl)
                            root.http(qurl, (status, body) => {
                                if (ctx.serial !== root.serial)
                                    return
                                if (status === 200)
                                    st.answered = true
                                if (status !== 200) {
                                    fallback()
                                    return
                                }
                                const content = cdata(body, "content")
                                if (!content) {
                                    fallback()
                                    return
                                }
                                const payload = JSON.stringify({
                                    content: content,
                                    ts: cdata(body, "contentts"),
                                    roma: cdata(body, "contentroma")
                                })
                                root.run(["python3", Directories.script("lyrics/qrc-decode.py"), payload], text => {
                                    if (ctx.serial !== root.serial)
                                        return
                                    const got = LM.krcToLrc(String(text === undefined || text === null ? "" : text))
                                    if (got.word && LM.parseLrc(got.text).length > 0) {
                                        done({ state: "found", kind: "word", text: got.text,
                                            trans: got.trans || "", duration: 0 })
                                        return
                                    }
                                    fallback()
                                })
                            }, heads)
                        }, cb)
    }

    // ----- Kugou: word by word (KRC); line synced when the song has no KRC -----
    // KRC is the file Kugou's own client plays: timed per character (per syllable in kana/latin),
    // which is the grain the marker already hops at. Only some lyric files have one - a plain lrc
    // is what this provider used to ask for and is still the fallback.
    function pKugou(ctx, cb) {
        const heads = ["-H", "User-Agent: Mozilla/5.0"]
        // One download, in one of the two formats, read into the same answer.
        const pull = (c, fmt, done) => {
            const dl = "https://lyrics.kugou.com/download?ver=1&client=pc&fmt=" + fmt + "&charset=utf8&id="
                     + encodeURIComponent(c.id) + "&accesskey=" + encodeURIComponent(c.accesskey)
            console.log("[lyrics] kugou " + fmt + " " + dl)
            root.http(dl, (status, body) => {
                if (ctx.serial !== root.serial)
                    return
                const d = status === 200 ? root.parseJson(body) : null
                if (!d || typeof d.content !== "string" || d.content === "") {
                    done(null)
                    return
                }
                const take = text => {
                    const t = String(text).replace(/^\ufeff/, "")
                    const got = fmt === "krc" ? LM.krcToLrc(t) : { text: t, word: false, trans: "" }
                    done(LM.parseLrc(got.text).length > 0
                         ? { state: "found", kind: got.word ? "word" : "synced", text: got.text,
                             trans: got.trans || "", duration: 0 }
                         : null)
                }
                if (fmt === "krc")
                    // base64 + XOR + inflate, and the XORed body is not text: see the script
                    root.run(["python3", Directories.script("lyrics/krc-decode.py"), d.content], take)
                else
                    // the plain lrc comes as base64 of UTF-8 text
                    root.run(["sh", "-c", "printf %s \"$1\" | base64 -d", "sh", d.content], take)
            }, heads)
        }
        root.searchSong(ctx, "kugou", "https://mobileservice.kugou.com/api/v3/search/song?format=json&page=1&pagesize=8&showtype=1&keyword=",
                        body => {
                            const o = root.parseJson(body)
                            const list = o && o.data ? o.data.info : null
                            if (!Array.isArray(list))
                                return null
                            return list.map(s => ({ id: s.hash, name: s.songname || "", artists: [{ name: s.singername || "" }], duration: (Number(s.duration) || 0) * 1000 }))
                        }, heads, (hash, st, done) => {
                            const q = (ctx.cands[0].artist + " " + ctx.cands[0].title).trim()
                            const url = "https://lyrics.kugou.com/search?ver=1&man=yes&client=pc&hash=" + encodeURIComponent(hash)
                                      + "&duration=" + Math.round(ctx.length * 1000) + "&keyword=" + encodeURIComponent(q)
                            console.log("[lyrics] kugou lyric search " + url)
                            root.http(url, (status, body) => {
                                if (ctx.serial !== root.serial)
                                    return
                                if (status === 200)
                                    st.answered = true
                                const o = status === 200 ? root.parseJson(body) : null
                                const list = o && Array.isArray(o.candidates) ? o.candidates.slice(0, 3) : []
                                // A song carries several lyric files (a live cut, a fan upload): take
                                // the first that yields a KRC, and settle for the first one's plain
                                // text if none of them does.
                                const plain = []
                                const nextC = i => {
                                    if (ctx.serial !== root.serial)
                                        return
                                    if (i >= list.length) {
                                        if (plain.length === 0) {
                                            done(null)
                                            return
                                        }
                                        pull(plain[0], "lrc", res => done(res))
                                        return
                                    }
                                    const c = list[i]
                                    if (!c || c.id === undefined || !c.accesskey) {
                                        nextC(i + 1)
                                        return
                                    }
                                    pull(c, "krc", res => {
                                        if (res) {
                                            done(res)
                                            return
                                        }
                                        plain.push(c)
                                        nextC(i + 1)
                                    })
                                }
                                nextC(0)
                            }, heads)
                        }, cb)
    }

    // ----- LyricsPlus: word by word (Apple Music, Musixmatch) where it has it -----
    function pLyricsplus(ctx, cb) {
        const st = { answered: false, line: null, done: false }
        const cs = ctx.cands.slice(0, 2)
        // Two public mirrors of the same backend: binimum first (the prjktla server was down
        // and its workers.dev host gone when this was checked, 2026-12-22). The backend
        // answers with the first source in the list that has the song, word-timed or not,
        // and a single source can hang upstream (QQ did, 2026-12-22), so sources are asked
        // in parallel, one request each with a short timeout: a word-timed answer wins at
        // once, a line-timed one is kept as a fallback until every source has answered,
        // and only then is the line one used. The other mirror is tried only when the
        // first answered nothing at all. No album is sent: a mismatched album name made
        // the backend miss songs it has (checked 2026-12-22).
        const bases = ["https://lyricsplus.binimum.org", "https://lyricsplus.prjktla.my.id"]
        const sources = ["qq", "musixmatch-word", "apple", "lyricsplus", "musixmatch", "spotify"]
        const ask = (i, b) => {
            if (ctx.serial !== root.serial || st.done)
                return
            if (i >= cs.length) {
                st.done = true
                if (st.line !== null)
                    cb({ state: "found", kind: "synced", text: st.line, duration: 0 })
                else
                    cb({ state: st.answered ? "none" : "offline" })
                return
            }
            let pending = sources.length
            let answeredHere = false
            const settle = () => {
                if (ctx.serial !== root.serial || st.done)
                    return
                if (--pending > 0)
                    return
                if (!answeredHere && b + 1 < bases.length)
                    ask(i, b + 1)
                else if (st.line !== null) {
                    st.done = true
                    cb({ state: "found", kind: "synced", text: st.line, duration: 0 })
                } else
                    ask(i + 1, 0)
            }
            for (const src of sources) {
                const url = bases[b] + "/v2/lyrics/get?title=" + encodeURIComponent(cs[i].title)
                          + "&artist=" + encodeURIComponent(cs[i].artist)
                          + (ctx.length > 0 ? "&duration=" + Math.round(ctx.length) : "")
                          + "&source=" + encodeURIComponent(src)
                console.log("[lyrics] lyricsplus " + url)
                root.http(url, (status, body) => {
                    console.log("[lyrics] lyricsplus " + src + " -> " + status)
                    if (ctx.serial !== root.serial || st.done)
                        return
                    const o = root.parseJson(body)
                    // Only a real answer is an answer. Cloudflare puts its own failures in the
                    // BODY of a plain 404 or 530 - outages, not "no lyrics for this song".
                    if (status === 200 || (status === 404 && o !== null)) {
                        st.answered = true
                        answeredHere = true
                    }
                    const got = o ? LM.lyricsplusToLrc(o) : null
                    if (got && LM.parseLrc(got.text).length > 0) {
                        if (got.word) {
                            st.done = true
                            cb({ state: "found", kind: "word", text: got.text, duration: 0 })
                            return
                        }
                        if (st.line === null)
                            st.line = got.text
                    }
                    settle()
                }, ["-H", "User-Agent: Mozilla/5.0"], 8)
            }
        }
        ask(0, 0)
    }

    // ----- Apple Music, through the Spicy Lyrics API -----
    // GET /v1/tracks/search?title=&artist=&album=&duration= -> Body.results[] (each with a `tier`)
    // GET /v1/lyrics/{id}                                  -> Body (Type Syllable / Line)
    // The API decides which catalogue answers - a community sync, then Apple Music, then Spotify -
    // and names it in Body.source, which is what the credit under the lyrics has to show. It needs
    // a key: `lyrics.spicyKey` in ~/.config/sekaipop/settings.json, never in this repo.
    // Their rules: name the provider, credit the uploader/maker of a community sync (read from the
    // response, never hard-coded), and keep no response for more than 30 days.
    function pSpicy(ctx, cb) {
        const key = String(SettingsService.get("lyrics.spicyKey") || "").trim()
        if (key === "") {
            console.log("[lyrics] spicy: no key set (lyrics.spicyKey)")
            cb({ state: "key" })
            return
        }
        const st = { answered: false }
        const heads = ["-H", "User-Agent: Mozilla/5.0", "-H", "Authorization: Bearer " + key]
        const cs = ctx.cands.slice(0, 2)
        const askLyrics = (id, done) => {
            const url = "https://api.spicylyrics.org/v1/lyrics/" + encodeURIComponent(id)
            console.log("[lyrics] spicy " + url)
            root.http(url, (status, body) => {
                if (ctx.serial !== root.serial)
                    return
                if (status === 401 || status === 403) {
                    console.log("[lyrics] spicy: the key was refused (" + status + ")")
                    done({ state: "badkey" })
                    return
                }
                if (status === 200 || status === 404)
                    st.answered = true
                const d = status === 200 ? root.parseJson(body) : null
                const o = d ? d.Body : null
                if (!o) {
                    done(null)
                    return
                }
                console.log("[lyrics] spicy source " + o.source + " type " + o.Type)
                const got = LM.spicyToLrc(o)
                done(LM.parseLrc(got.text).length > 0
                     ? { state: "found", kind: got.word ? "word" : "synced", text: got.text,
                         // its own subtitle (a translation, or the romanisation when there is none):
                         // the source's own always wins over a machine translation
                         trans: got.trans || "", duration: 0 }
                     : null)
            }, heads)
        }
        const next = i => {
            if (ctx.serial !== root.serial)
                return
            if (i >= cs.length) {
                cb({ state: st.answered ? "none" : "offline" })
                return
            }
            const url = "https://api.spicylyrics.org/v1/tracks/search?title=" + encodeURIComponent(cs[i].title)
                      + "&artist=" + encodeURIComponent(cs[i].artist) + (ctx.album !== "" ? "&album=" + encodeURIComponent(ctx.album) : "")
                      + (ctx.length > 0 ? "&duration=" + Math.round(ctx.length) : "")
            console.log("[lyrics] spicy search " + url)
            root.http(url, (status, body) => {
                if (ctx.serial !== root.serial)
                    return
                if (status === 401 || status === 403) {
                    console.log("[lyrics] spicy: the key was refused (" + status + ")")
                    cb({ state: "badkey" })
                    return
                }
                if (status === 200 || status === 401 || status === 404)
                    st.answered = true
                if (status === 401)
                    console.log("[lyrics] spicy: the key was refused (401)")
                const d = status === 200 ? root.parseJson(body) : null
                const results = d && d.Body ? d.Body.results : null
                const id = results ? LM.spicyPick(results, ctx.length) : ""
                if (id === "") {
                    next(i + 1)
                    return
                }
                askLyrics(id, res => res ? cb(res) : next(i + 1))
            }, heads)
        }
        next(0)
    }

    // ----- Boidu (Better Lyrics): word by word, Apple Music's own timing -----
    // GET /getLyrics?s=<title>&a=<artist>&al=<album>&d=<seconds> answers { ttml, score? }: TTML
    // with a time for every syllable (LM.ttmlToLrc). Its docs ask for all four, because the key
    // of its cache includes the album and the length. A song nobody has played through the
    // Better Lyrics extension yet is not cached, and a fresh fetch needs a key (401, which
    // keys are not being given out for now): that is "Not found" here, and the next provider
    // is the one that shows. `score` (0..1) is how sure it is of its match; a word-timed answer
    // that it is sure of (or that came from its cache, which sends no score) is `trusted`: it
    // is used even where a synced text of another provider reads a little differently.
    function pBoidu(ctx, cb) {
        // `len` and `hint` (an album) are what Boidu is asked with. The player often gives no
        // length (a replay LiMusic did not re-measure) and no album (a card play: LiMusic finds
        // it out later), and Boidu's cache key has both in it. So it asks with what it has, and
        // again whenever another source (LRCLIB ...) tells it more (boiduRelease), as LiMusic
        // does with its own next().
        ctx.bd = { cb: cb, len: ctx.length > 0 ? ctx.length : 0, hint: "", asked: ({}), busy: false, fin: false, st: { answered: false } }
        root.boiduAttempt(ctx)
    }

    function boiduFinish(ctx, res) {
        const bd = ctx.bd
        if (!bd || bd.fin)
            return
        bd.fin = true
        bd.busy = false
        bd.cb(res)
    }

    // Called after every other source answers: it may have named the length or the album.
    function boiduRelease(ctx, res) {
        const bd = ctx.bd
        if (!bd || bd.fin || ctx.serial !== root.serial)
            return
        if (res && res.state === "found") {
            if (bd.len <= 0 && Number(res.duration) > 0)
                bd.len = Number(res.duration)
            if (bd.hint === "" && typeof res.album === "string")
                bd.hint = res.album
        }
        root.boiduAttempt(ctx)
    }

    // Asks every form not asked yet. A song may be cached with its album or without one
    // ("Spring Day" only with, "Ditto" only without), so each title is asked with the album first
    // (the player's, then the one another source named), then bare. A miss (401) costs a request.
    function boiduAttempt(ctx) {
        const bd = ctx.bd
        if (!bd || bd.fin || bd.busy || ctx.done === true || ctx.serial !== root.serial)
            return
        const tries = []
        if (bd.len > 0) {
            // The cache key has the length in whole seconds, and which way a player rounds
            // 198.5 is its own business: the rounded one first, then the other whole second.
            const lens = []
            for (const n of [Math.round(bd.len), Math.floor(bd.len), Math.ceil(bd.len)])
                if (n > 0 && lens.indexOf(n) < 0)
                    lens.push(n)
            const albums = []
            for (const al of [ctx.album, bd.hint]) {
                const a = String(al || "")
                if (a !== "" && albums.indexOf(a) < 0)
                    albums.push(a)
            }
            albums.push("")
            for (const secs of lens) {
                for (const c of ctx.cands.slice(0, 2)) {
                    for (const al of albums) {
                        const q = "/getLyrics?s=" + encodeURIComponent(c.title) + "&a=" + encodeURIComponent(c.artist)
                                + (al !== "" ? "&al=" + encodeURIComponent(al) : "") + "&d=" + secs
                        if (bd.asked[q] !== true) {
                            bd.asked[q] = true
                            tries.push(q)
                        }
                    }
                }
            }
        }
        if (tries.length === 0) {
            // nothing new to ask: when every other source is in, that is the answer
            if (ctx.pending <= 1)
                root.boiduFinish(ctx, { state: (bd.st.answered || Object.keys(bd.asked).length === 0) ? "none" : "offline" })
            return
        }
        bd.busy = true
        const heads = ["-H", "User-Agent: Mozilla/5.0", "-H", "Accept: application/json"]
        const next = i => {
            if (ctx.serial !== root.serial || ctx.done === true)
                return
            if (i >= tries.length) {
                bd.busy = false
                root.boiduAttempt(ctx)
                return
            }
            root.boiduGet(ctx, tries[i], bd.st, heads, 0, res => res ? root.boiduFinish(ctx, res) : next(i + 1))
        }
        next(0)
    }

    // One question, to the first address that answers (the next one when the service is down
    // or says "slow down").
    function boiduGet(ctx, query, st, heads, b, done) {
        if (ctx.serial !== root.serial)
            return
        if (b >= root.boiduBases.length) {
            done(null)
            return
        }
        const url = root.boiduBases[b] + query
        console.log("[lyrics] boidu " + url)
        root.http(url, (status, body) => {
            if (ctx.serial !== root.serial)
                return
            // 401 (not cached), 404 and 422 (no such song) are the service answering.
            if (status === 200 || status === 401 || status === 404 || status === 422)
                st.answered = true
            if (status === 0 || status === 429 || status >= 500) {
                root.boiduGet(ctx, query, st, heads, b + 1, done)
                return
            }
            const o = status === 200 ? root.parseJson(body) : null
            const got = o && typeof o.ttml === "string" ? LM.ttmlToLrc(o.ttml) : null
            if (got && LM.parseLrc(got.text).length > 0) {
                const score = typeof o.score === "number" ? o.score : -1
                done({ state: "found", kind: got.word ? "word" : "synced", text: got.text, duration: 0, trusted: got.word && (score < 0 || score >= 0.6) })
                return
            }
            // A miss at one address is tried at the other too: LiMusic asks lyrics-api.boidu.dev,
            // the shell's first address is api.betterlyrics.org, and the two may not hold the same.
            if (b + 1 < root.boiduBases.length)
                root.boiduGet(ctx, query, st, heads, b + 1, done)
            else
                done(null)
        }, heads)
    }

    // ----- SimpMusic: a community database, keyed by YouTube video id -----
    // GET /v1/<videoId> (the id out of the player's address when it is a YouTube one), else a
    // search by artist and title (/v1/search?q=). { success, data: [ { syncedLyrics,
    // richSyncLyrics (word by word, when an entry has it), durationSeconds ... } ] }.
    // The service allows 30 requests a minute from one address.
    function pSimpmusic(ctx, cb) {
        const st = { answered: false }
        const heads = ["-H", "User-Agent: Mozilla/5.0", "-H", "Accept: application/json"]
        const byId = (id, then) => {
            const url = root.simpBase + "/v1/" + encodeURIComponent(id)
            console.log("[lyrics] simpmusic " + url)
            root.http(url, (status, body) => {
                if (ctx.serial !== root.serial)
                    return
                if (status === 200 || status === 404)
                    st.answered = true
                const got = status === 200 ? LM.simpmusicPick(root.parseJson(body), ctx.length) : null
                then(got ? { state: "found", kind: got.word ? "word" : "synced", text: got.text, duration: got.duration } : null)
            }, heads)
        }
        const cs = ctx.cands.slice(0, 2)
        const search = i => {
            if (ctx.serial !== root.serial)
                return
            if (i >= cs.length) {
                cb({ state: st.answered ? "none" : "offline" })
                return
            }
            const url = root.simpBase + "/v1/search?limit=10&q=" + encodeURIComponent((cs[i].artist + " " + cs[i].title).trim())
            console.log("[lyrics] simpmusic search " + url)
            root.http(url, (status, body) => {
                if (ctx.serial !== root.serial)
                    return
                if (status === 200 || status === 404)
                    st.answered = true
                const songs = status === 200 ? LM.simpmusicSongs(root.parseJson(body)) : []
                const id = LM.pickWordSong(songs, cs[i].artist, cs[i].title, ctx.length)
                if (id === null || id === undefined || id === "") {
                    search(i + 1)
                    return
                }
                byId(id, res => res ? cb(res) : search(i + 1))
            }, heads)
        }
        const vid = LM.videoIdOf(ctx.url)
        if (vid !== "")
            byId(vid, res => res ? cb(res) : search(0))
        else
            search(0)
    }

    // ----- YouTube Music: the lyrics tab's own timed lines -----
    // The video's id (out of the player's address, else the first search result that is this
    // song) -> /next, which names the lyrics tab -> /browse of that tab, which has the timed
    // lines (line by line only). YouTube's own page does the same; it is not given out in every
    // country, and a video with no lyrics tab is "Not found".
    function pYoutubeMusic(ctx, cb) {
        const st = { answered: false }
        const web = { clientName: "WEB_REMIX", clientVersion: "1.20240101.01.00" }
        const ask = (path, body, then) => {
            console.log("[lyrics] youtubemusic " + path)
            root.post(root.ytmBase + "/" + path + "?alt=json&key=" + root.ytmKey, JSON.stringify(body), (status, text) => {
                if (ctx.serial !== root.serial)
                    return
                if (status === 200)
                    st.answered = true
                then(status === 200 ? root.parseJson(text) : null)
            }, root.ytmHeaders)
        }
        const fromVideo = (vid, done) => {
            ask("next", { context: { client: web }, videoId: vid }, j => {
                const tab = j ? LM.ytmLyricsBrowseId(j) : ""
                if (tab === "") {
                    done(null)
                    return
                }
                ask("browse", { context: { client: { clientName: "ANDROID_MUSIC", clientVersion: "7.21.50" } }, browseId: tab }, j2 => {
                    const text = j2 ? LM.ytmTimedLyrics(j2) : ""
                    if (LM.parseLrc(text).length > 0) {
                        done({ state: "found", kind: "synced", text: text, duration: 0 })
                        return
                    }
                    // The lyrics tab DID answer - and what it said was "Lyrics not available". That is
                    // YouTube refusing an anonymous request, not a fault in this machine (tried:
                    // WEB_REMIX / ANDROID_MUSIC / ANDROID / IOS, with and without visitorData and
                    // params, on four songs - every one the same answer). Saying "not found" here sent
                    // the reader hunting for a broken setting of their own.
                    if (j2 && LM.ytmSaysNoLyrics(j2))
                        st.absent = true
                    done(null)
                })
            })
        }
        const cs = ctx.cands.slice(0, 2)
        const search = i => {
            if (ctx.serial !== root.serial)
                return
            if (i >= cs.length) {
                cb({ state: st.absent ? "absent" : (st.answered ? "none" : "offline") })
                return
            }
            // EgWK...: the "songs" filter of the search
            ask("search", { context: { client: web }, query: (cs[i].artist + " " + cs[i].title).trim(), params: "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D" }, j => {
                const id = j ? LM.pickWordSong(LM.ytmSongs(j), cs[i].artist, cs[i].title, ctx.length) : null
                if (id === null || id === undefined || id === "") {
                    search(i + 1)
                    return
                }
                fromVideo(id, res => res ? cb(res) : search(i + 1))
            })
        }
        const vid = LM.videoIdOf(ctx.url)
        if (vid !== "")
            fromVideo(vid, res => res ? cb(res) : search(0))
        else
            search(0)
    }

    // The shape of the providers that find a song by search and then fetch its lyric by id:
    // search `base + query`, `pull(body)` the songs out of it, take the one that is this track
    // (LM.pickWordSong), `fetchOne(id, st, done)` its lyric; the next candidate when it has none.
    // NetEase throttles with HTTP 200 and {"code":405,"msg":"操作频繁，请稍候再试"} - a polite refusal,
    // not an answer. Reading it as "the request went through and there is nothing here" is exactly
    // what made sources that DO have a song show up as not found. It is also a reason to stop asking
    // for a while instead of hammering (which makes the throttle last longer).
    property var coolUntil: ({})
    property var coolHits: ({})
    readonly property string coolDir: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/sekaipop/cool"
    // A block is not over in two minutes: NetEase answers "操作频繁" for a long while once it has
    // decided this address is scraping, and every further request makes it last longer. So the rest
    // grows - 2, 5, 15, 30 minutes - and it is kept on disk, because restarting the service (which
    // happens a lot here) used to forget it and go and get blocked again straight away.
    readonly property var coolSteps: [120000, 300000, 900000, 1800000]
    function cooling(name) {
        return (root.coolUntil[name] || 0) > Date.now()
    }
    function loadCool() {
        root.run(["sh", "-c", "d='" + root.coolDir + "'; for f in $d/*; do [ -f $f ] && echo $(basename $f) $(cat $f); done; true"], text => {
            const m = {}
            const h = {}
            String(text).split("
").forEach(line => {
                const p = line.trim().split(/\s+/)
                if (p.length === 2 && isFinite(Number(p[1])) && Number(p[1]) > Date.now()) {
                    m[p[0]] = Number(p[1])
                    h[p[0]] = 1
                }
            })
            root.coolUntil = m
            root.coolHits = h
            if (Object.keys(m).length > 0)
                console.log("[lyrics] still resting from before: " + Object.keys(m).join(", "))
        })
    }
    Component.onCompleted: root.loadCool()
    function coolDown(name) {
        const m = Object.assign({}, root.coolUntil)
        const h = Object.assign({}, root.coolHits)
        const step = root.coolSteps[Math.min(h[name] || 0, root.coolSteps.length - 1)]
        h[name] = (h[name] || 0) + 1
        m[name] = Date.now() + step
        root.coolUntil = m
        root.coolHits = h
        root.run(["sh", "-c", "mkdir -p '" + root.coolDir + "' && echo " + m[name]
            + " > '" + root.coolDir + "/" + name + "'"], () => {})
        // Say so in the menu straight away: a source that was already listed as "not found" would
        // otherwise keep saying that for the whole cooldown, which is the lie the user complained
        // about - the song may well be there.
        const st = Object.assign({}, root.sourceStates)
        st[name] = "throttled"
        root.sourceStates = st
        console.log("[lyrics] " + name + " is throttling, resting for " + Math.round(step / 60000) + " minutes")
    }
    function throttledBody(body) {
        const b = String(body)
        return b.indexOf("操作频繁") >= 0 || /"code"\s*:\s*405/.test(b)
    }

    function searchSong(ctx, name, base, pull, heads, fetchOne, cb) {
        if (root.cooling(name)) {
            cb({ state: "throttled" })
            return
        }
        const st = { answered: false }
        const cs = ctx.cands.slice(0, 2)
        // "artist title" first (it is what keeps a cover out), then the title on its own: a long query
        // pushes the right answer out of the first page - NetEase found nothing for "Venoflame I Got
        // Smoke" while "I Got Smoke" had the track (246 s, exactly the length asked for) third. The
        // matcher still demands the title and the length, so the wider net costs no accuracy.
        const qs = []
        for (let i = 0; i < cs.length; i++) qs.push({ q: (cs[i].artist + " " + cs[i].title).trim(), c: cs[i] })
        for (let i = 0; i < cs.length; i++)
            if (cs[i].title && cs[i].title.trim() !== "") qs.push({ q: cs[i].title.trim(), c: cs[i] })
        const next = i => {
            if (ctx.serial !== root.serial)
                return
            if (i >= qs.length) {
                // a source that answered "slow down" along the way is not a source that has no lyrics
                cb({ state: root.cooling(name) ? "throttled" : (st.answered ? "none" : "offline") })
                return
            }
            const cs_i = qs[i].c
            // base is a URL prefix for a GET search, or a function building {url, body} for a
            // POST search (QQ's musicu gateway).
            const spec = typeof base === "function" ? base(qs[i].q) : null
            const url = spec ? spec.url : base + encodeURIComponent(qs[i].q)
            console.log("[lyrics] " + name + " search " + url)
            const answer = (status, body) => {
                if (ctx.serial !== root.serial)
                    return
                if (status === 200 && root.throttledBody(body)) {
                    root.coolDown(name)
                    cb({ state: "throttled" })
                    return
                }
                if (status === 200)
                    st.answered = true
                const songs = status === 200 ? pull(body) : null
                const id = LM.pickWordSong(songs, cs_i.artist, cs_i.title, ctx.length)
                if (id === null || id === undefined || id === "") {
                    // The search came back with songs, so this is a MATCHING decision, not a rate limit
                    // or a block. Say what the candidates were, or there is no way to tell "we could not
                    // reach it" from "nothing here is this song" when a source shows up as not found.
                    if (songs && songs.length > 0) {
                        const show = s => {
                            const ar = (s.artists || s.ar || s.singer || [{}])[0] || {}
                            return (s.name || s.title || "?") + " · " + (ar.name || "") + " · "
                                 + Math.round(Number(s.duration || s.dt || s.interval || 0) / 1000) + "s"
                        }
                        console.log("[lyrics] " + name + " no match for 「" + cs_i.title + " / "
                            + cs_i.artist + " / " + Math.round(ctx.length) + "s」 among "
                            + songs.length + ": " + songs.slice(0, 3).map(show).join("  |  "))
                    }
                    next(i + 1)
                    return
                }
                fetchOne(id, st, res => res ? cb(res) : next(i + 1))
            }
            if (spec)
                root.post(url, spec.body, answer, heads)
            else
                root.http(url, answer, heads)
        }
        next(0)
    }

    // The providers and where each stands, one a line: what `ipc lyrics sources` prints.
    function sourceReport() {
        const words = { loading: "asking...", word: "word by word", synced: "synced", none: "not found", offline: "unreachable", throttled: "throttled (rate limited)", key: "needs key", badkey: "key refused" }
        let out = "source: " + root.effectiveUsedSource
        if (root.trackSources[root.trackId]) out += " (remembered for this track)"
        else out += " (current result; global preference: " + root.preferred + ")"
        out += "\n"
        for (const p of root.providers) {
            const s = root.cooling(p.id) ? "throttled" : root.sourceStates[p.id]
            out += (root.source === p.id ? "* " : "  ") + p.id + "  " + p.name + "  " + (s ? words[s] : "-") + "\n"
        }
        if (root.source !== "" && root.providerIds.indexOf(root.source) < 0)
            out += "showing: " + root.source + "\n"
        out += "translation: " + (root.translationProviderIds.length > 0 ? root.translationProviderIds.join(", ") : "none")
            + (root.showTranslation ? (root.translationAvailable ? " (on)" : " (on, nothing to show)") : " (off)") + "\n"
        const translated = root.lines ? root.lines.filter(l => l.trans).length : 0
        const transOrigin = root.translationOrigin === "machine" ? "machine"
            : root.translationOrigin === "source" ? "source: " + root.source : root.translationOrigin
        const machineNote = (root.machineBlocked !== "" && root.machineBlocked === root.machineKey)
            ? " (machine refused by the service)" : ""
        out += "translated: " + translated + "/" + (root.lines ? root.lines.length : 0) + " lines (" + transOrigin + ")"
            + (root.machineBusy !== "" ? " (asking...)" : machineNote) + "\n"
        return out
    }

    function parseStored(text) {
        const o = root.parseJson(String(text).trim())
        if (!o || typeof o !== "object")
            return null
        return {
            synced: typeof o.synced === "string" ? o.synced : "",
            trans: typeof o.trans === "string" ? o.trans : "",
            instrumental: o.instrumental === true,
            duration: typeof o.duration === "number" ? o.duration : 0,
            words: o.words === "yes" || o.words === "no" ? o.words : "",
            provider: typeof o.provider === "string" ? o.provider : "",
            rev: typeof o.rev === "number" ? o.rev : 0
        }
    }

    function parseJson(text) {
        try {
            return JSON.parse(text)
        } catch (e) {
            return null
        }
    }

    // ===== plumbing =====
    // One short-lived Process per call, so two requests never share one. It is given up
    // after 12 seconds whatever happens (a missing program, a hung connection), and the
    // answer is then empty, the same as no network.
    Component {
        id: runner

        QtObject {
            id: job

            property var command: []
            property var done: null
            property bool called: false

            function finish(text) {
                if (job.called)
                    return
                job.called = true
                limit.stop()
                late.stop()
                job.done(text)
                job.destroy()
            }

            property Process proc: Process {
                command: job.command
                stdout: StdioCollector {
                    onStreamFinished: job.finish(text)
                }
                // The output normally arrives first; this is for a program that never
                // started or never printed.
                onExited: late.restart()
            }

            property Timer late: Timer {
                interval: 150
                onTriggered: job.finish("")
            }

            property Timer limit: Timer {
                interval: 12000
                onTriggered: {
                    job.proc.running = false
                    job.finish("")
                }
            }

            Component.onCompleted: {
                job.proc.running = true
                job.limit.start()
            }
        }
    }

    function run(command, cb) {
        runner.createObject(root, { command: command, done: cb })
    }

    function runScript(args, cb) {
        root.run(["sh", root.cacheScript].concat(args), cb)
    }

    // GET `url` with curl: cb(status, body). Status 0 means it never got an answer (no curl,
    // no network, a timeout). `-w` puts the HTTP status on a last line.
    function http(url, cb, extra, secs) {
        root.curl(extra ? extra : ["-H", "Lrclib-Client: sekaipop-quickshell"], url, cb, secs)
    }

    // POST a JSON `body`: cb(status, answer), the same as http().
    function post(url, body, cb, extra) {
        root.curl((extra ? extra : []).concat(["-X", "POST", "-H", "Content-Type: application/json", "--data-binary", body]), url, cb)
    }

    function curl(head, url, cb, secs) {
        root.run(["curl", "-sS", "-m", String(secs || 10)].concat(head).concat(["-w", "\n%{http_code}", url]), text => {
            const t = String(text)
            const cut = t.lastIndexOf("\n")
            if (cut < 0) {
                cb(0, "")
                return
            }
            const code = Number(t.slice(cut + 1).trim())
            cb(isFinite(code) ? code : 0, t.slice(0, cut))
        })
    }

    // ===== the widget's place =====
    function setPosition(x, y, screen, scale) {
        if (!root.loaded)
            return
        root.posX = x
        root.posY = y
        if (typeof scale === "number" && scale > 0)
            root.posScale = scale
        if (typeof screen === "string" && screen !== "")
            root.screenName = screen
        saveTimer.stop()
        saver.save(root.snapshot())
    }

    // The card was resized in Edit Desktop. Saved like the position - it is the same kind of
    // decision about the widget's place on the desktop.
    function setCardSize(w, h) {
        if (!root.loaded)
            return
        if (typeof w === "number" && w > 0)
            root.cardW = Math.round(w)
        if (typeof h === "number" && h > 0)
            root.cardH = Math.round(h)
        saveTimer.stop()
        saver.save(root.snapshot())
    }

    function setShown(value) {
        root.shown = value
        root.persist()
    }

    // ===== persistence =====
    readonly property string script: Directories.script("state/lyrics-state.sh")

    function snapshot() {
        return JSON.stringify({
            x: root.posX,
            y: root.posY,
            scale: root.posScale,
            cardW: root.cardW,
            cardH: root.cardH,
            screen: root.screenName,
            shown: root.shown,
            syncMs: root.syncMs,
            wordsOn: root.wordsOn,
            hideNotes: root.hideNotes,
            source: root.preferred,
            trackSources: root.trackSources,
            handPins: root.handPins,
            queryFix: root.queryFix,
            alwaysOnTop: root.alwaysOnTop,
            showTranslation: root.showTranslation,
            machineLang: root.machineLang,
            coverColor: root.coverColor,
            charRise: root.charRise,
            markerJump: root.markerJump,
            markerStand: root.markerStand,
            hopLowPass: root.hopLowPass,
            softShadow: root.softShadow,
            foilGlow: root.foilGlow,
            outlineShadow: root.outlineShadow,
            holoPaint: root.holoPaint,
            motionStyle: root.motionStyle,
            menuLang: root.menuLang,
            lyricFont: root.lyricFont,
            appearance: root.appearance,
            offsets: root.offsets
        })
    }

    function restore(text) {
        let cleaned = false
        try {
            const s = JSON.parse(text)
            if (typeof s.x === "number")
                root.posX = s.x
            if (typeof s.y === "number")
                root.posY = s.y
            if (typeof s.scale === "number" && s.scale > 0)
                root.posScale = s.scale
            if (typeof s.cardW === "number" && s.cardW > 0)
                root.cardW = s.cardW
            if (typeof s.cardH === "number" && s.cardH > 0)
                root.cardH = s.cardH
            if (typeof s.screen === "string")
                root.screenName = s.screen
            // Off until added: a missing `shown` is off, unlike the older cards.
            root.shown = s.shown === true
            if (typeof s.wordsOn === "boolean")
                root.wordsOn = s.wordsOn
            // An older state had a separate "whole line only" switch: it now means Word by word off.
            if (s.lineOnly === true)
                root.wordsOn = false
            if (typeof s.hideNotes === "boolean")
                root.hideNotes = s.hideNotes
            if (typeof s.alwaysOnTop === "boolean")
                root.alwaysOnTop = s.alwaysOnTop
            if (typeof s.showTranslation === "boolean")
                root.showTranslation = s.showTranslation
            if (typeof s.machineLang === "string" && s.machineLang !== "")
                root.machineLang = s.machineLang
            if (typeof s.coverColor === "boolean")
                root.coverColor = s.coverColor
            if (typeof s.charRise === "boolean")
                root.charRise = s.charRise
            if (typeof s.markerJump === "boolean")
                root.markerJump = s.markerJump
            if (typeof s.markerStand === "boolean")
                root.markerStand = s.markerStand
            if (typeof s.hopLowPass === "boolean")
                root.hopLowPass = s.hopLowPass
            if (typeof s.softShadow === "boolean")
                root.softShadow = s.softShadow
            if (typeof s.foilGlow === "boolean")
                root.foilGlow = s.foilGlow
            if (typeof s.outlineShadow === "boolean")
                root.outlineShadow = s.outlineShadow
            if (typeof s.holoPaint === "boolean")
                root.holoPaint = s.holoPaint
            if (typeof s.motionStyle === "string")
                root.motionStyle = s.motionStyle === "smooth" ? "smooth" : "spring"
            if (s.menuLang === "en" || s.menuLang === "zh")
                root.menuLang = s.menuLang
            if (typeof s.lyricFont === "string")
                root.lyricFont = s.lyricFont
            if (s.appearance === "light" || s.appearance === "dark" || s.appearance === "auto")
                root.appearance = s.appearance
            if (typeof s.source === "string" && (s.source === "auto" || root.providerIds.indexOf(s.source) >= 0))
                root.preferred = s.source
            const pins = {}
            if (s.transPins && typeof s.transPins === "object" && !Array.isArray(s.transPins)) {
                for (const k in s.transPins)
                    if (root.providerIds.indexOf(s.transPins[k]) >= 0) pins[k] = s.transPins[k]
            }
            const hands = {}
            if (s.handPins && typeof s.handPins === "object" && !Array.isArray(s.handPins)) {
                for (const k in s.handPins)
                    if (root.providerIds.indexOf(s.handPins[k]) >= 0) hands[k] = s.handPins[k]
                const keys = Object.keys(hands)
                for (let i = 0; i < keys.length - 400; i++) delete hands[keys[i]]
            }
            root.handPins = hands
            if (s.trackSources && typeof s.trackSources === "object" && !Array.isArray(s.trackSources)) {
                const saved = {}
                for (const k in s.trackSources) {
                    const v = s.trackSources[k]
                    if (root.providerIds.indexOf(v) < 0)
                        continue
                    // Migration: older builds wrote the translation switch's pick into trackSources.
                    // That made "Auto" a lie and kept a line-synced NetEase lock long after the user
                    // had switched translation on once. Those entries were never hand-picked, so
                    // drop them; genuine hand picks remain.
                    if (pins[k] === v && hands[k] !== v) {
                        cleaned = true
                        continue
                    }
                    saved[k] = v
                }
                const keys = Object.keys(saved)
                for (let i = 0; i < keys.length - 400; i++) delete saved[keys[i]]
                root.trackSources = saved
            }
            if (s.queryFix && typeof s.queryFix === "object" && !Array.isArray(s.queryFix)) {
                const q = {}
                for (const k in s.queryFix) {
                    const v = s.queryFix[k]
                    if (v && typeof v.title === "string" && v.title !== "")
                        q[k] = { artist: typeof v.artist === "string" ? v.artist : "", title: v.title }
                }
                const keys = Object.keys(q)
                for (let i = 0; i < keys.length - 400; i++) delete q[keys[i]]
                root.queryFix = q
            }
            if (typeof s.syncMs === "number")
                root.syncMs = Math.max(-5000, Math.min(5000, Math.round(s.syncMs)))
            if (s.offsets && typeof s.offsets === "object" && !Array.isArray(s.offsets)) {
                const o = {}
                for (const k in s.offsets) {
                    if (typeof s.offsets[k] === "number" && isFinite(s.offsets[k]))
                        o[k] = Math.max(-10000, Math.min(10000, Math.round(s.offsets[k])))
                }
                root.offsets = o
            }
        } catch (e) {
            // No file yet (first run) or an unreadable one: keep the defaults.
        }
        root.loaded = true
        if (cleaned)
            root.persist()
    }

    // Runs once, at startup.
    Process {
        running: true
        command: ["sh", root.script, "load"]
        stdout: StdioCollector {
            onStreamFinished: root.restore(text)
        }
    }

    function persist() {
        if (root.loaded)
            saveTimer.restart()
    }

    Timer {
        id: saveTimer
        interval: 300
        onTriggered: saver.save(root.snapshot())
    }

    // One more look for a translation of the track on, once the slow providers have answered.
    Timer {
        id: translationDelay
        interval: 2200
        onTriggered: {
            if (root.awaitingTranslation !== root.trackId)
                return
            root.fillTranslation(null)
        }
    }

    // The service said no (a captcha page or an empty answer): once, a minute later, in case it was
    // a passing block rather than a wall.
    Timer {
        id: machineRetry
        interval: 60000
        onTriggered: {
            root.googleDown = false
            if (root.showTranslation)
                root.machineTranslate()
        }
    }

    // Fire-and-forget save. Queues at most one pending snapshot behind an in-flight save
    // rather than dropping it, so the *last* state is what ends up on disk.
    Process {
        id: saver

        property var pending: null

        function save(json) {
            if (saver.running) {
                saver.pending = json
                return
            }
            saver.pending = null
            saver.exec(["sh", root.script, "save", json])
        }

        onExited: {
            if (saver.pending !== null) {
                const json = saver.pending
                saver.pending = null
                saver.exec(["sh", root.script, "save", json])
            }
        }
    }
}
