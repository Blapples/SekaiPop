
.pragma library


// The maths behind the desktop lyrics widget (LyricsWidget.qml / services/LyricsService.qml).
// Pure functions on plain numbers and strings, so it can be unit-tested with node:
// tests/lyrics-test/lyrics_unit.js.
//
//   parseLrc(text)            "[01:23.45] words" lines -> [{ t, text, end?, marks?, bg?, adlib? }],
//                             sorted, with long gaps as "" (see "LRC" below for what each field is)
//   isNoLyricsNotice(lines)   true when the "lyrics" are only a provider's "pure music, no lyrics" notice
//   tokens(text)              a line cut into the things the marker hops over; "(ad libs)" are flagged
//   lineUnits / songRate      how much singing a line holds, and how fast THIS song is sung
//   sungSpan(text, room, rate, known)   how long a line takes to sing
//   spans / spansFor          each token's { from, to }, shared out by syllable, or read off word tags
//   foldEchoes(lines)         an ad-lib line stamped while the line before it is still being sung
//                             becomes that line's "sings along" row instead of taking the stage
//   lineIndexAt / cursor      which line is on, and where the scrolling stack is between lines
//   pose(d)                   where / how big / how faint a line that is `d` lines from the middle is
//   leaveAt / overrun / rushOf / hold / takeover / landing
//                             a line that is still being sung when the stack climbs away from it (a
//                             fast entry, a held last word): how far it runs on, how much of a
//                             takeover that is, how long the line is held above the new one, where
//                             it sits while held, and how the line that took over lands
//   wordAt / hop / hit        the bouncing marker and the squash of the word it lands on
//   mainIndexes               the words the marker hops over (ad libs are skipped)
//   cleanTitle / cleanArtist / candidates / pickBest      asking a lyrics service the right question
//   clockReset / observe / estimate / pollTrust           a play clock that sits between the
//                             player's (coarse, late) position reports without wobbling
// ===== LRC =====
// A parsed line is { t, text } and, only when the file says so:
//   end    when its singing stops: a stamp with no words right after it ("[00:14.20]"), or a
//          closing word tag. It is the one thing a plain lyrics file can say about duration.
//   marks  [{ cs, t }] word timing from an enhanced file ("<00:12.40>want"): `cs` is how many
//          characters (not counting spaces and brackets) came before the word.
//   bg     { t, text } a voice that sings along with the line: a second line stamped at the same
//          moment, or a "[bg: ...]" tag. It starts at `t`.
//   adlib  true when the whole line is "(ooh ooh)".

// A stamp with no words that follows a line by less than this is only the end of that
// line (a breath), not an instrumental part worth three diamonds.
var GAP_MIN = 3.5

function parseTime(m, s, f) {
    var t = Number(m) * 60 + Number(s)
    if (f !== undefined && f !== "")
        t += Number(f) / Math.pow(10, f.length)
    return t
}

function squash(s) {
    return String(s).replace(/\s+/g, " ").trim()
}

// Some providers answer a song that has no words with a made-up "lyric": a line that says so,
// stamped at 0:00 (NetEase / QQ: "this song is pure music without lyrics, please enjoy"). It
// is not a lyric and must not be sung: the song is an instrumental. Only a very short text is
// taken for one (a few lines, under 60 characters), so a real song that happens to use one
// of these words is left alone. Chinese (simplified and traditional) and English.
var NOTICE_CJK = /\u7eaf\u97f3\u4e50|\u7d14\u97f3\u6a02|(\u6ca1|\u6c92)\u6709(\u586b\u8bcd|\u586b\u8a5e|\u6b4c\u8bcd|\u6b4c\u8a5e)|(\u6682|\u66ab)(\u65e0|\u7121)\u6b4c(\u8bcd|\u8a5e)|(\u65e0|\u7121)\u6b4c(\u8bcd|\u8a5e)|\u8bf7(\u60a8)?\u6b23\u8d4f|\u8acb(\u60a8)?\u6b23\u8cde/
var NOTICE_EN = /\b(instrumental|pure music|no lyrics|without lyrics|no words|lyrics? (is |are )?(not|un)available)\b/i

function isNoLyricsNotice(lines) {
    var n = 0
    var total = 0
    var joined = ""
    for (var i = 0; i < (lines ? lines.length : 0); i++) {
        var s = lines[i] && lines[i].text ? String(lines[i].text) : ""
        if (s === "")
            continue
        n++
        total += s.length
        joined += s + " "
    }
    if (n === 0 || n > 4 || total > 60)
        return false
    return NOTICE_CJK.test(joined) || NOTICE_EN.test(joined)
}

// "(oh oh)" or "(oh oh) ..." : bracketed ad libs, ASCII or full-width.
function isAdlibLine(text) {
    var s = String(text)
    var rest = s.replace(/\([^)]*\)|\uff08[^\uff09]*\uff09/g, "")
    if (rest === s)
        return false
    return rest.replace(/[\s\u3000.,!?~\-\u2013\u2014\u2026\u3001\u3002\uff01\uff1f\u266a\u266b]+/g, "") === ""
}

// The text of a row cut at its "<mm:ss.xx>" word tags: the words, where each word starts
// (`marks`), and, when the row ends with a tag, where the line ends.
function readBody(body) {
    var re = /<(\d+):(\d{1,2})(?:[.:](\d{1,3}))?(?:\+(\d+))?>/g
    var text = ""
    var marks = []
    var end = -1
    var curT = null
    var curE = null
    var last = 0
    var m
    function add(chunk) {
        var s = chunk.replace(/\s+/g, " ")
        if (text === "" || text.charAt(text.length - 1) === " ")
            s = s.replace(/^ /, "")
        if (s === "")
            return
        if (curT !== null) {
            var mk = { cs: text.replace(/[\s()\uff08\uff09]/g, "").length, t: curT }
            if (curE !== null && curE > curT)
                mk.e = curE
            marks.push(mk)
        }
        text += s
    }
    while ((m = re.exec(body)) !== null) {
        add(body.slice(last, m.index))
        curT = parseTime(m[1], m[2], m[3])
        curE = m[4] === undefined ? null : curT + Number(m[4]) / 1000
        last = m.index + m[0].length
    }
    var tail = body.slice(last)
    if (tail.trim() === "" && curT !== null && marks.length > 0)
        end = curT
    else
        add(tail)
    return { text: text.replace(/ $/, ""), marks: marks, end: end }
}

// When a voice that sings along actually starts: its first measured syllable, not the stamp of the
// line it happened to be attached to.
function bgFirstTime(bg) {
    if (!bg)
        return 0
    var marks = bg.marks
    if (marks && marks.length > 0 && marks[0] && typeof marks[0].t === "number")
        return marks[0].t
    return typeof bg.t === "number" ? bg.t : 0
}

// Credits/metadata rows (Kugou KRC and many LRC files carry them): 作词/作曲/编曲/制作人 etc.
// They are not sung and must not be merged with a real lyric line as an echo.
function isCreditLine(s) {
    var t = String(s === undefined || s === null ? "" : s).trim()
    if (t === "")
        return false
    if (/^(?:作词|作詞|作曲|编曲|編曲|作词人|作詞人|作曲人|编曲人|編曲人|词|詞|曲|制作人|製作人|监制|監製|混音|母带|母帶|录音|錄音|吉他|贝斯|ベース|鼓|键盘|鍵盤|和声|和聲|配唱|统筹|統籌|企划|企劃|出品|发行|發行|原唱|演唱|歌手|音乐|音樂|制作|製作|录音师|錄音師|混音师|混音師|母带师|母帶師|OP|SP)\s*[:：]/i.test(t))
        return true
    if (/^(?:lyrics?|composed?|composer|arranged?|arranger|produced?|producer|produced\s+by|mixed?|mastered?|mastering|recorded?|recording|vocal(?:s)?(?:\s+by)?|music(?:\s+by)?|sound|guitar|bass|drums?|keyboard|engineer(?:ing)?|supervis(?:ed|or))\b\s*(?:by\b\s*)?[:：]/i.test(t))
        return true
    if (/^(?:lyrics|music|composed|arranged|produced|mixed|mastered|recorded|vocals?)\s+by\b/i.test(t))
        return true
    return false
}

// Drop a leading `Title - Artist` header row (Kugou KRC and some LRC files) when it is really
// the track metadata, not a lyric. The row is replaced with an intro gap only when the first
// real lyric is far enough away that the widget would otherwise sit empty.
function stripTitleHeader(lines, artist, title) {
    if (!lines || lines.length === 0)
        return lines
    var a = String(artist || "").toLowerCase().replace(/[\s\u3000\-–—:：/|·・'"「」『』()（）\[\]~〜]/g, "")
    var t = String(title || "").toLowerCase().replace(/[\s\u3000\-–—:：/|·・'"「」『』()（）\[\]~〜]/g, "")
    if (a === "" || t === "")
        return lines
    var i = 0
    while (i < lines.length && !lines[i].text) i++
    if (i >= lines.length || i > 2)
        return lines
    var n = String(lines[i].text).toLowerCase()
        .replace(/[\s\u3000\-–—:：/|·・'"「」『』()（）\[\]~〜]/g, "")
    var raw = String(lines[i].text)
    var hasSep = /[\-–—:：/|・]/.test(raw)
    // Player metadata can spell the artist differently from the lyric header (Nanatsukaze
    // vs ナナツカゼ). A leading title + separator is still clearly the title/artist header.
    var titleOnlyHeader = hasSep && t !== ""
        && (n.indexOf(t) === 0 || n.lastIndexOf(t) === n.length - t.length)
        && n.length <= t.length + 28
    var exactHeader = n === a + t || n === t + a
        || (n.indexOf(t) >= 0 && n.indexOf(a) >= 0 && n.length <= a.length + t.length + 8)
        || titleOnlyHeader
    if (!exactHeader)
        return lines
    var removedT = lines[i].t
    lines.splice(i, 1)
    var next = lines[i] || null
    if (i === 0 && removedT <= 0.5 && (!next || next.t - removedT > 1.0))
        lines.unshift({ t: removedT, text: "" })
    return lines
}

function parseLrc(text) {
    var out = []
    var offset = 0
    var rows = String(text === undefined || text === null ? "" : text).split(/\r?\n/)
    for (var i = 0; i < rows.length; i++) {
        var head = rows[i].match(/^\s*((?:\[[^\]]*\]\s*)+)(.*)$/)
        if (!head)
            continue
        var tagText = head[1]
        var off = tagText.match(/\[offset:\s*([+-]?\d+)\s*\]/i)
        if (off) {
            offset = Number(off[1])
            continue
        }
        var bgTag = tagText.match(/\[bg:\s*([^\]]*)\]/i)
        var bgRaw = bgTag ? bgTag[1] : ""
        var body = head[2]
        // the same tag after the words ("[00:05.00]hold me [bg: (ooh)]")
        var inl = body.match(/\[bg:\s*([^\]]*)\]/i)
        if (inl) {
            if (bgRaw.trim() === "")
                bgRaw = inl[1]
            body = body.replace(/\[bg:\s*[^\]]*\]/gi, " ")
        }
        // A bg tag may carry its OWN word marks: [bg:<00:20.50>ooh<00:21.10>oh]. A voice that sings
        // along is timed like any other line, and spreading it evenly across the line (what happened
        // before this) put its words seconds away from where they are actually sung.
        var bgRead = bgRaw.trim() !== "" ? readBody(bgRaw) : null
        var bgText = bgRead ? bgRead.text : ""
        // The other side of a duet. Apple marks those lines with a ttm:agent of their own; here the
        // line simply says so.
        var opposite = /\[opp\]/i.test(tagText)
        var read = readBody(body)
        // A credit row is not a lyric: drop it before the timestamp-merge pass below, or
        // closely-stamped Kugou credit rows get folded into the first real line as backing text.
        if (read.text !== "" && isCreditLine(read.text))
            continue
        var re = /\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\]/g
        var m
        var base = -1
        var stamped = false
        while ((m = re.exec(tagText)) !== null) {
            stamped = true
            var st = parseTime(m[1], m[2], m[3])
            if (base < 0)
                base = st
            var shift = st - base
            var e = { t: st, text: read.text, n: out.length }
            if (opposite)
                e.opposite = true
            if (read.text !== "") {
                if (read.marks.length > 0) {
                    e.marks = []
                    for (var q = 0; q < read.marks.length; q++) {
                        var mk = { cs: read.marks[q].cs, t: read.marks[q].t + shift }
                        // the word's own length travels with it (see spansFor)
                        if (read.marks[q].e !== undefined)
                            mk.e = read.marks[q].e + shift
                        e.marks.push(mk)
                    }
                }
                if (read.end >= 0)
                    e.end = read.end + shift
                // `t` is the LINE's stamp, as it is for every other provider's bg row: the row is laid
                // out and faded in by that, exactly like the ones that were already tuned. Only the
                // word fills use the tag's own times, which is the part that was wrong before.
                if (bgText !== "")
                    e.bg = (bgRead && bgRead.marks.length > 0)
                        ? { t: st, text: bgText, marks: bgRead.marks }
                        : { t: st, text: bgText }
            } else if (bgText !== "") {
                // a stamp that carries only a [bg: ...] tag is a line of ad libs
                e.text = bgText
                e.adlib = true
            }
            if (e.text !== "" && e.adlib !== true && isAdlibLine(e.text))
                e.adlib = true
            out.push(e)
        }
        // a "[bg: ...]" row with no stamp of its own sings along with the row before it
        if (!stamped && bgText !== "" && out.length > 0 && read.text === "" && !out[out.length - 1].bg)
            out[out.length - 1].bg = { t: out[out.length - 1].t, text: bgText }
    }
    if (out.length === 0)
        return []
    // The offset tag: positive shows the lyrics earlier.
    for (var j = 0; j < out.length; j++) {
        var o = out[j]
        o.t = Math.max(0, o.t - offset / 1000)
        if (o.end !== undefined)
            o.end = Math.max(0, o.end - offset / 1000)
        if (o.bg)
            o.bg.t = Math.max(0, o.bg.t - offset / 1000)
        if (o.marks)
            for (var w = 0; w < o.marks.length; w++)
                o.marks[w].t = Math.max(0, o.marks[w].t - offset / 1000)
    }
    out.sort(function (a, b) { return a.t - b.t || a.n - b.n })

    // Two lines stamped at the same moment: one is sung over the other (an echo, a backing
    // voice). The one that is not in brackets stays the line; the other sings along with it.
    var merged = []
    for (var k = 0; k < out.length; k++) {
        var cur = out[k]
        var p = merged.length > 0 ? merged[merged.length - 1] : null
        if (p && p.text !== "" && cur.text !== "" && Math.abs(cur.t - p.t) <= 0.15) {
            var main = (p.adlib && !cur.adlib) ? cur : p
            var side = main === p ? cur : p
            var joined = (main.bg ? main.bg.text + " " : "") + side.text
            main.bg = { t: Math.max(main.t, side.t), text: joined }
            merged[merged.length - 1] = main
            continue
        }
        merged.push(cur)
    }

    // A gap is a line with no words. Two in a row are one; one that only marks the end of
    // the line before it (it is followed within GAP_MIN) is not shown, but tells how long
    // that line is sung; a long wait before the first line is one too (the intro).
    var lines = []
    for (var a = 0; a < merged.length; a++) {
        var c = merged[a]
        var prev = lines.length > 0 ? lines[lines.length - 1] : null
        if (c.text === "") {
            if (prev && prev.text === "")
                continue
            if (prev && prev.end === undefined && c.t - prev.t > 0.2 && c.t - prev.t <= 12)
                prev.end = c.t
            var nextT = Infinity
            for (var z = a + 1; z < merged.length; z++) {
                if (merged[z].text !== "") {
                    nextT = merged[z].t
                    break
                }
            }
            if (nextT - c.t < GAP_MIN)
                continue
        }
        var line = { t: c.t, text: c.text }
        if (c.end !== undefined)
            line.end = c.end
        if (c.marks)
            line.marks = c.marks
        if (c.bg)
            line.bg = c.bg
        if (c.adlib)
            line.adlib = true
        if (c.opposite)
            line.opposite = true
        lines.push(line)
    }
    if (lines.length === 0)
        return []
    // If song starts without long intro (first lyric at t < 3s, or directly at t ~ 0)
    // Ensure a zero-pad anchor exists so clock estimation never starts with an empty/undefined initial state
    if (lines[0].text !== "" && lines[0].t > 1.2)
        lines.unshift({ t: 0, text: "" })
    // A silence between the end of one line and the start of the next is an interlude, and it gets the
    // same three-diamond marker as a gap the file spells out with an empty stamp. The word-timed
    // sources never write that empty line - they write where each line ENDS - so without this an
    // instrumental in the middle of a song showed as the last line just hanging there with the
    // marker parked on its last word.
    if (lines.length > 1) {
        var spread = []
        for (var g = 0; g < lines.length; g++) {
            var here = lines[g]
            spread.push(here)
            var after = g + 1 < lines.length ? lines[g + 1] : null
            // Nothing to add before a line that has no words, or before one that is already a gap.
            if (!after || here.text === "" || after.text === "")
                continue
            // Only a known end can prove a silence: with no end stamp the file is saying nothing
            // about when this line stops being sung, and a guess would put diamonds over a held note.
            if (!(here.end !== undefined && here.end > here.t))
                continue
            if (after.t - here.end < GAP_MIN)
                continue
            var gap = { t: here.end, text: "" }
            // A backing voice can be written on the line before it, yet not begin until after that
            // line has been sung. It belongs to the instrumental then, on the three diamonds - not
            // floating above the finished lyric for the whole length of the previous line.
            if (here.bg && bgFirstTime(here.bg) > here.end + 0.05) {
                gap.bg = here.bg
                gap.bg.t = bgFirstTime(here.bg)
                delete here.bg
            }
            spread.push(gap)
        }
        lines = spread
    }
    return lines
}

// Attach translation lines to parsed lyrics lines by timestamp matching.
//
// The two files are NOT line-for-line. A provider's translation routinely merges or splits where the
// lyrics did, and the stamps drift: on one measured song (netease, "酔いどれ知らず") the offsets ran to
// 1.9 s on merged lines, and the translation even carried a stamp with no lyric under it at all.
// The old rule - nearest stamp within 0.85 s, and once a translation line is used it is gone -
// dropped 18 of 46 lines on that song, and worse, it handed a stamp to a credit line (作词/作曲)
// that sat nearer to it than the real lyric did, so the lyric that owned it could never see it.
//
// So: a single monotone pass over both lists in time order, each side allowed to skip forward when
// that costs less than pairing. It cannot give the same stamp to two lines, and it cannot let an
// early line steal the stamp of a later one, because it never looks backwards.
function attachTranslation(lines, transLrc) {
    if (!lines || lines.length === 0 || !transLrc) return lines
    var transLines = parseLrc(transLrc)
    if (!transLines || transLines.length === 0) return lines
    // Every translated line's own stamp, so the subtitle row can run on its own clock
    // (LyricsLine drives its fade and its word fill from it instead of the sung line's).
    var times = []
    for (var a = 0; a < transLines.length; a++)
        if (transLines[a].t !== undefined) times.push(transLines[a].t)
    times.sort(function (x, y) { return x - y })
    function nextAfter(t) {
        for (var i = 0; i < times.length; i++)
            if (times[i] > t + 0.01) return times[i]
        return 0
    }
    // The two files do not share a clock, and the difference is not a constant.
    //
    // Measured on netease files: the translation stamps drift from the lyrics by anything from a
    // few tenths of a second to tens of seconds, and the drift is not random - it is CONSTANT over a
    // stretch and then steps. One song sat at -1.5 s for its first half and +3.8 s for its second,
    // a clean 5 s step in the middle. A single tolerance cannot express that: tight enough to be
    // right at one end is too tight at the other, which is why whole passages came out with no
    // subtitle at all.
    //
    // So estimate the LOCAL offset first, then match against it. The estimate comes from an index
    // coarse pass: the two files are usually close to line-for-line even when their stamps are not
    // (a provider that merges a couple of lines is the exception, not the rule), so pairing by
    // position gives a rough offset per stretch, and the median of a small window makes that robust
    // to the occasional merged or extra row.
    // Rows that are credits, not lyrics. A sung file often carries 作词/作曲/编曲 that the
    // translation leaves out, and if those are counted as lyric rows every pair below them is
    // shifted by exactly that many lines - the offset still looks steady, it is just steady against
    // the wrong partner, and the whole song comes out a row or two out of step.
    // Only real lyric rows take part in the alignment - on BOTH sides. Excluding the credits from
    // the sung list alone was not enough: the positional map still divided by a length that counted
    // them, so every pair under the credit block landed one row off and the minus/plus step in the
    // offset was measured against the wrong partners.
    var sung = []
    for (var si = 0; si < lines.length; si++)
        if (lines[si].text && !isCreditLine(lines[si].text)) sung.push(si)
    if (sung.length === 0) return lines
    var tr = []
    for (var ti = 0; ti < transLines.length; ti++)
        if (transLines[ti].text && !isCreditLine(transLines[ti].text)) tr.push(ti)
    if (tr.length === 0) return lines
    // A LOCAL offset was tried here and it is what broke a song: the estimate was a sliding median
    // over positionally mapped pairs, and position stops meaning anything once one file has an extra
    // row. On "Japan" (Fontaines D.C., 28 lyric rows to 26 translation rows) the mapping put the
    // partner six seconds away for the whole middle of the song, the median came out -6.45 s, and
    // every line from 57 s to 126 s was captioned with the wrong row - while the stamps themselves
    // agreed to the millisecond.
    //
    // A single global offset is the honest estimator, and it is what the data supports: of 56 netease
    // files, the median drift is 0.0 s and the worst is 0.58 s. The wildly-drifting files (a stamp
    // tens of seconds out) are exactly the ones where position mapping is meaningless anyway.
    // ...and the offset must not be estimated positionally at all when the counts differ.
    //
    // That is what broke "Japan" the SECOND time: 21 lyric rows to 19 translation rows, mapping each
    // row through its 0..1 position, and the whole middle of the song reported a drift of -6.45 s
    // (the drift list came out as -13.8, -11.6, ..., 0, 0, 0 - half of it was pure mapping error).
    // Position-mapping arithmetic is only valid when one row corresponds to one row; with rows
    // missing it manufactures a slope that is not in the data.
    //
    // With equal counts, position is trustworthy and the median of the per-row drift is a real
    // offset. With unequal counts the stamps are all there is, and the honest starting point is
    // zero: the netease files that carry both fields are stamped against the same clock (measured:
    // median drift 0.0 s across 56 files), so the common case needs no correction at all.
    var globalOffset = 0
    if (sung.length === tr.length) {
        var drift = []
        for (var dk = 0; dk < sung.length; dk++)
            drift.push(transLines[tr[dk]].t - lines[sung[dk]].t)
        drift.sort(function (a, b) { return a - b })
        globalOffset = drift[drift.length >> 1]
    }
    var offsets = []
    for (var k = 0; k < sung.length; k++) offsets.push(globalOffset)
    // Two tolerances. NEAR is what the stamp is expected to be off after the local offset is taken
    // out (a stamp sitting between the two lines a merged translation covers); FAR is the outer
    // limit past which the line is left bare rather than captioned with someone else's text.
    var MATCH_NEAR = 1.2
    var MATCH_FAR = 2.6
    // Row counts agreeing is the strongest signal these two files can give: a provider that
    // translates line for line produces exactly one translation row per lyric row, stamps or no
    // stamps. When they agree, position IS the pairing - and trusting the stamp instead is what put
    // "醉汉不知" (the chorus repeat) on "夢が覚めた" and left the real line bare, on a song whose
    // rows matched 43 to 43 exactly. Position is used whenever the counts agree; the offset machinery
    // below is for the files that merge or drop rows, where position alone cannot be trusted.
    // ...but only when the stamps at least roughly agree on order: if position pairing would put a
    // translation tens of seconds away from its lyric, the counts matching is a coincidence and the
    // offset path is the safer one.
    var positionalSane = false
    if (sung.length === tr.length) {
        var drifts = []
        for (var pz = 0; pz < sung.length; pz++)
            drifts.push(transLines[tr[pz]].t - lines[sung[pz]].t)
        drifts.sort(function (a, b) { return a - b })
        positionalSane = Math.abs(drifts[drifts.length >> 1]) <= 12
    }
    if (positionalSane) {
        for (var q = 0; q < sung.length; q++) {
            var lq = lines[sung[q]]
            var tq = transLines[tr[q]]
            if (bareText(tq.text) === bareText(lq.text))
                continue
            assignTranslation(lq, lines, sung, q, tq.text, tq.t, nextAfter)
        }
        return lines
    }
    var j = 0
    for (var i = 0; i < lines.length; i++) {
        var l = lines[i]
        if (!l.text) continue
        // A credit row is not a lyric and gets no subtitle. Skipping it here also keeps it from
        // consuming the translation row that belongs to the lyric below it: 作词/作曲/编曲 sit a
        // few tenths of a second apart, right next to the first real line, so letting them through
        // meant the first three subtitles went to them and every line after was one row out.
        if (isCreditLine(l.text)) continue
        var off = offsets[sung.indexOf(i)] || 0
        var want = l.t + off
        // Skip translation rows that are already behind this line by more than the outer limit.
        while (j < transLines.length && (!transLines[j].text || transLines[j].t < want - MATCH_FAR))
            j++
        if (j >= transLines.length) break
        var best = null, bestT = 0
        var cand = j
        var diff0 = Math.abs(transLines[cand].t - want)
        if (cand + 1 < transLines.length && transLines[cand + 1].text) {
            var diff1 = Math.abs(transLines[cand + 1].t - want)
            if (diff1 < diff0) { cand = cand + 1; diff0 = diff1 }
        }
        // A stamp further than this is not this line's translation; leave the line bare rather
        // than caption it with something else.
        if (diff0 > MATCH_FAR) continue
        // A stamp belongs to the line it is actually nearest to, not the first line that can see
        // it. Both lists are monotone, so the only rivals are the neighbours. This has to hold
        // inside NEAR too: a Kugou file opens with a Title - Artist header row 1.0 s before the
        // first real lyric, the translation has no row for that header, and the header (with no
        // subtitle of its own) used to swallow the first lyric's one - the 1.161 stamp sat
        // 1.001 s from the header, inside NEAR, and the real line went bare.
        var pos = sung.indexOf(i)
        var prevT = pos > 0 ? lines[sung[pos - 1]].t : -Infinity
        var nextT = pos + 1 < sung.length ? lines[sung[pos + 1]].t : Infinity
        var prevGap = Math.abs(transLines[cand].t - (prevT + off))
        var nextGap = Math.abs(transLines[cand].t - (nextT + off))
        if (diff0 > Math.min(prevGap, nextGap) + 0.35) continue
        best = transLines[cand].text
        bestT = transLines[cand].t
        j = cand + 1
        // A "translation" that only repeats the line (a source tagging a Chinese song with a
        // Chinese translation of itself) is noise on screen, not a subtitle: leave it off.
        if (bareText(best) === bareText(l.text))
            continue
        assignTranslation(l, lines, sung, sung.indexOf(i), best, bestT, nextAfter)
    }
    return lines
}

// Put one translation row on one lyric line, with the window it should be shown for.
// `sung`/`pos` are the lined-up lyric rows (credits already removed) - the end is the next LYRIC's
// start, not the next row's, so a credit block does not cut a subtitle short.
function assignTranslation(l, lines, sung, pos, text, tStamp, nextAfter) {
    l.trans = text
    l.transT = tStamp
    var nx = nextAfter(tStamp)
    // The subtitle stops where its LINE stops, not where the next translated line starts: those can
    // be a whole interlude apart, and spreading the row over that silence left it still crawling
    // while the three diamonds were already counting down the break.
    var done = l.end !== undefined && l.end > tStamp
    var nextLyric = (pos + 1 < sung.length) ? lines[sung[pos + 1]].t : 0
    var ownEnd = done ? l.end : (nextLyric > tStamp ? nextLyric : 0)
    if (ownEnd > tStamp)
        l.transEnd = (nx > tStamp) ? Math.min(nx, ownEnd) : ownEnd
    else
        l.transEnd = nx > tStamp ? nx : tStamp + 3
}

// A line with the punctuation, the quotes and the spacing taken out, for telling a real
// translation from a copy of the line.
function bareText(s) {
    return String(s === undefined || s === null ? "" : s)
        .replace(/[\s\u3000()（）\[\]【】<>《》\u201c\u201d\u2018\u2019"'`\u3001\u3002,\.!\?!\?\uff01\uff1f:\uff1a;\uff1b~\u301c\u2026\u2014\-]/g, "")
        .toLowerCase()
}

// ===== a line, cut up =====

function isCjk(c) {
    return (c >= 0x3040 && c <= 0x30ff) || (c >= 0x3400 && c <= 0x4dbf) || (c >= 0x4e00 && c <= 0x9fff)
        || (c >= 0xf900 && c <= 0xfaff) || (c >= 0xff66 && c <= 0xff9f) || (c >= 0xac00 && c <= 0xd7af)
}

function isKanji(c) {
    return (c >= 0x4e00 && c <= 0x9fff) || (c >= 0x3400 && c <= 0x4dbf) || (c >= 0xf900 && c <= 0xfaff)
}

var JP_PARTICLES = new Set([0x306f, 0x304c, 0x3092, 0x306b, 0x3078, 0x3068, 0x3067, 0x3082, 0x3088, 0x306d, 0x304b])

// Single-character heavy focus words in Chinese vocal delivery: verbs, adverbs, prepositions
// 眨(0x7728), 才(0x624d), 像(0x50cf), 但(0x4f46), 却(0x5374/0x537b), 在(0x5728), 到(0x5230), 从(0x4ece/0x5f9e), 把(0x628a), 被(0x88ab), 让(0x8ba9/0x8b93), 等(0x7b49)
var ZH_ISOLATES = new Set([
    0x7728, 0x624d, 0x50cf, 0x4f46, 0x5374, 0x537b, 0x5728, 0x5230, 0x4ece, 0x5f9e, 0x628a, 0x88ab, 0x8ba9, 0x8b93, 0x7b49
])

// ===== the words a tune does not lean on =====
// Timing alone cannot tell a held note from a particle. A word-ended source (Apple / KRC / yrc)
// hands は or の its own slice of the line exactly like a real word, and on a line with a breath
// in it a particle can come out the longest thing there - so the lift lands on は while the word
// the singer actually leaned on stays flat. Nothing is held on a particle: the note goes where the
// sentence's meaning is. So these are passed over however long the file says they were.
//
// Matched WHOLE and only whole: a token that IS one of these is passed over, a longer word that
// merely has one inside it is not (だから, のは, きみの, 为了 are all judged as usual).
//
// Deliberately NOT here:
//   - ね よ さ な わ ぞ ぜ か and 呢 吗 吧 啊 呀 哦 嗯 啦 嘛 - these end a phrase and singers
//     stretch exactly those ("そうだねー") more often than any other one-syllable word.
//   - 就 都 也 很 还 又 才 在 到 - adverbs/complements that take the stress in Chinese delivery.
//   - every Latin word, the, a, and, of included: word-level Latin timings are already honest,
//     and "and" holds a note in plenty of songs.
var EMPH_COLD = new Set([
    // Japanese: the particles that pin a clause together, and the copulas
    "は", "が", "を", "に", "で", "と", "も", "の", "や", "へ",
    "から", "まで", "より", "だけ", "しか", "ので", "のに", "ため", "って", "ば",
    "たら", "なら", "では", "じゃ", "です", "ます", "でした", "ません",
    // Chinese: the structural characters with no stress of their own
    "的", "地", "得", "了", "着", "过", "和", "与", "之", "而", "且", "及", "或",
    "于", "以", "被", "把", "给", "让",
    // Korean: case and topic markers
    "은", "는", "을", "를", "의", "에"
])

// The bare word a token is: punctuation off, spaces off, katakana folded to hiragana (ハ and は
// are the same word), Latin lowered.
function coldWord(s) {
    var str = String(s === undefined || s === null ? "" : s)
    var out = ""
    for (var i = 0; i < str.length; i++) {
        var c = str.charCodeAt(i)
        if (isMark(c) || c === 0x20 || c === 0x3000)
            continue
        if (c >= 0x30a1 && c <= 0x30f6)
            out += String.fromCharCode(c - 0x60)
        else
            out += str.charAt(i)
    }
    return out.toLowerCase()
}

function isSmallKana(c) {
    return c === 0x3041 || c === 0x3043 || c === 0x3045 || c === 0x3047 || c === 0x3049
        || c === 0x3083 || c === 0x3085 || c === 0x3087 || c === 0x308e
        || c === 0x30a1 || c === 0x30a3 || c === 0x30a5 || c === 0x30a7 || c === 0x30a9
        || c === 0x30e3 || c === 0x30e5 || c === 0x30e7 || c === 0x30ee
        || c === 0x3095 || c === 0x3096 || c === 0x30f5 || c === 0x30f6
        || c === 0x3063 || c === 0x30c3
}

function isMark(c) {
    // Punctuation sticks to the word before it: CJK and full-width marks, and the ASCII ones.
    return (c >= 0x3000 && c <= 0x303f) || (c >= 0xff01 && c <= 0xff0f) || (c >= 0xff1a && c <= 0xff20)
        || c === 0x2026 || c === 0x2014 || c === 0x2019 || c === 0x2018 || c === 0x3f || c === 0x21 || c === 0x2c || c === 0x2e
}

// Words are the things between spaces. Text with no spaces (Japanese, Chinese, Korean) is
// cut with cadence awareness (particles, kanji-to-kana, 2-character rhythms), so the marker hops
// character. Returns [{ s, gap, adlib? }]: `gap` is true when a space came before it, and
// `adlib` is true for words inside brackets, "(oh oh)", which are sung over or between the
// words of the line rather than being part of its tune; the brackets themselves are dropped.
// Honour supplied timestamp boundaries rather than imposing dictionary guesses on them.
// The words that stand on their own in a Japanese line: one-kana particles, the two-kana ones, and
// the endings that are grammar rather than meaning. A marker may hop over them and the paint may
// pass them, but they are not part of the word in front of them - gluing them on is what turned
// "思い / が" into "思いが" and made a held note light up three characters at once.
var JP_OWN = new Set([
    // one kana
    "は", "が", "を", "に", "で", "と", "も", "の", "や", "か", "ね", "よ", "へ", "ぞ", "ぜ", "わ", "な",
    // and the two-or-more kana particles, which are words of their own too
    "には", "では", "とも", "って", "から", "まで", "だけ", "より", "ので", "のに", "のだ", "のは", "けど"
])
function isOwnWord(s) {
    return JP_OWN.has(String(s))
}

// A piece of one Latin word. Apple gives English one syllable at a time and puts the word gap in
// front of the first one; every later syllable has gap=false and must be joined back. Without this,
// "somebody" was drawn as three stickers (some / bo / dy) and read as "some body".
function latinPiece(s) {
    s = String(s === undefined || s === null ? "" : s)
    return /[A-Za-z]/.test(s) && !/[\u3040-\u30ff\u3400-\u9fff]/.test(s)
}

// Grouping the syllables the source timed into the words a marker hops over.
//
// The source's own chunks are the starting point (they are per-syllable and close to words), and the
// only thing this does is join the ones that clearly belong together: kana that continues the word
// before it, up to four characters. It does NOT join a particle onto the word in front of it - that
// was the rule that produced "思いが", "しまうのだ" and "ほしいのに", where a long sung syllable
// lights up a chunk of the sentence instead of a word (and "あた|し" split the singer's own name).
function rhythmTokens(toks, text) {
    if (!hasKana(text)) {
        var latin = []
        for (var j = 0; j < toks.length; j++) {
            var lt = toks[j], lp = latin.length ? latin[latin.length - 1] : null
            if (lp && !lt.gap && !!lp.adlib === !!lt.adlib
                    && latinPiece(lp.s) && latinPiece(lt.s)
                    && lp.s.length + lt.s.length <= 32) {
                lp.s += lt.s
            } else {
                var lc = {s: lt.s, gap: lt.gap}
                if (lt.adlib) lc.adlib = true
                latin.push(lc)
            }
        }
        return latin
    }
    var out = []
    for (var i = 0; i < toks.length; i++) {
        var tok = toks[i], prev = out.length ? out[out.length - 1] : null
        var tokKana = /^[\u3040-\u30ff]+$/.test(tok.s)
        var prevKana = prev !== null && /^[\u3040-\u30ff]+$/.test(prev.s)
        // A mixed line (English over Japanese) may still have a Latin word cut by syllable marks.
        if (prev && !tok.gap && !!prev.adlib === !!tok.adlib
                && latinPiece(prev.s) && latinPiece(tok.s)
                && prev.s.length + tok.s.length <= 32) {
            prev.s += tok.s
            continue
        }
        if (prev && !tok.gap && !!prev.adlib === !!tok.adlib
                && !isOwnWord(tok.s) && !isOwnWord(prev.s)
                && prev.s.length + tok.s.length <= 5
                // A short piece takes one more syllable (ほ|しい), but a pure-kana run that has
                // already reached three characters is a word of its own - letting it keep eating
                // is what turned "伝わって|ほ|しい" into "伝わってほ" and then cut ほしい in half.
                && (prev.s.length < 2 || (tokKana && tok.s.length <= 2 && !(prevKana && prev.s.length >= 3)))) {
            prev.s += tok.s
        } else {
            var copy = {s: tok.s, gap: tok.gap}
            if (tok.adlib) copy.adlib = true
            out.push(copy)
        }
    }
    return out
}

// The syllables the source timed are the performance: their boundaries are where the singer's phrase
// actually broke. A dictionary knows the WRITTEN words, not the singing, so it may never cut inside
// one of those syllables - there is no measured time in the middle of one, only an interpolation, i.e.
// a time made up. (That is the whole answer to "but what if the singer phrases it that way": the
// audio decides where a phrase broke; the dictionary only decides what to call the pieces.)
//
// So each source syllable keeps its own start and end; the dictionary is used only to say which
// syllables belong to the same word. A word boundary that falls inside a syllable is ignored, and
// that syllable stays whole - its start is what the dictionary word it lands in began with.
function groupByWords(chunks, words) {
    if (!chunks || chunks.length === 0)
        return chunks
    if (!words || words.length === 0)
        return chunks
    var out = []
    var pos = 0          // character offset of the chunk being placed
    var wi = 0           // the dictionary word that offset lands in
    var wStart = 0       // ...and where that word begins
    var cur = null
    var curWord = -1
    for (var i = 0; i < chunks.length; i++) {
        var c = chunks[i]
        var at = pos
        pos += c.s.length
        while (wi < words.length && at >= wStart + words[wi].length) {
            wStart += words[wi].length
            wi++
        }
        // Same dictionary word: join. (The syllable that straddles a word boundary stays where it is,
        // which is what keeps the measured start on the right side of the join.)
        if (cur !== null && wi === curWord && !c.gap && !!cur.adlib === !!c.adlib) {
            cur.s += c.s
            continue
        }
        cur = { s: c.s, gap: c.gap }
        if (c.adlib) cur.adlib = true
        curWord = wi
        out.push(cur)
    }
    // The dictionary cuts a verb off its own ending (くれ|た, しま|う, 呼ん|で). That ending is part
    // of the word - and the singer usually holds the LAST syllable of a phrase, so leaving た on its
    // own meant the note lifted a lone character instead of the word it belongs to. A single kana
    // that is not a particle is folded back into the piece before it.
    var fixed = []
    for (var k = 0; k < out.length; k++) {
        var t = out[k]
        var prev = fixed.length ? fixed[fixed.length - 1] : null
        if (prev !== null && t.s.length === 1 && !t.gap && t.s !== "ん"
                && !isOwnWord(t.s) && isKana(t.s.charCodeAt(0))
                && /[\u3040-\u30ff\u4e00-\u9fff]$/.test(prev.s)
                && !!prev.adlib === !!t.adlib && prev.s.length + 1 <= 8) {
            prev.s += t.s
            continue
        }
        fixed.push(t)
    }
    return fixed
}

var RISE_GROUPS = 8
// The fall: the word is let go RISE_DROP before the marker strikes the next word and reaches the
// line exactly on that strike, gathering speed all the way down.
var RISE_DROP = 0.11
// How high each character of a word floats, 0..1, by how long it is sung: a quick syllable a
// little, a long one the full height. Up to 8 groups (a longer word is shared out over 8; a word
// with no CJK is one group). Worked out once per line - it does not depend on the clock. The
// float itself is NOT per character: it is a smooth ramp that follows the colour across the word
// (sticker.frag), so nothing starts on its own frame and the type never steps.
function riseWeights(span, marks, start, length, oneGroup) {
    var res = { n: 0, w: [0, 0, 0, 0, 0, 0, 0, 0] }
    if (span === undefined || span === null || length <= 0)
        return res
    var groups = oneGroup === true ? 1 : (length > RISE_GROUPS ? RISE_GROUPS : length)
    var pos = [start], tim = [span.from], end = start + length
    if (marks)
        for (var i = 0; i < marks.length; i++) {
            var m = marks[i]
            if (m.cs <= start || m.cs >= end) continue
            pos.push(m.cs)
            tim.push(Math.max(tim[tim.length - 1], Math.min(span.to, m.t)))
        }
    pos.push(end); tim.push(span.to)
    function at(c) {
        for (var k = 1; k < pos.length; k++)
            if (c <= pos[k]) {
                var f = (c - pos[k - 1]) / Math.max(0.0001, pos[k] - pos[k - 1])
                return tim[k - 1] + (tim[k] - tim[k - 1]) * f
            }
        return span.to
    }
    res.n = groups
    // A quick word floats less: under RISE_SHORT the whole word's height comes down with its length,
    // so a run of fast words reads as a ripple instead of every one jumping to the same 35 % floor.
    // Words of RISE_SHORT and longer are exactly as before.
    var quick = Math.max(0.3, Math.min(1, (span.to - span.from) / RISE_SHORT))
    for (var g = 0; g < groups; g++) {
        var dur = Math.max(0, at(start + length * (g + 1) / groups) - at(start + length * g / groups))
        res.w[g] = (0.35 + 0.65 * Math.max(0, Math.min(1, (dur - 0.08) / 0.55))) * quick
    }
    return res
}
var RISE_SHORT = 0.25
// How long a word takes to come down. RISE_DROP for any word of a quarter second or more; a
// quicker word falls in proportion (never under 50 ms), so it is not let go almost as soon as it
// rose - on a fast song a fixed 0.11 s fall started before the word had finished going up.
function riseDropDur(span) {
    if (span === undefined || span === null) return RISE_DROP
    return Math.max(0.05, Math.min(RISE_DROP, 0.45 * (span.to - span.from)))
}
// A quick word with the next word right behind it does not land on its own: it hands its height on
// - it is still coming down while the next one goes up, and only the last word of the run squashes.
function riseLinked(span, next) {
    if (span === undefined || span === null || next === undefined || next === null) return false
    return (span.to - span.from) < 0.3 && next.from - span.to < 0.04
}
// The whole word's share of its float: 1 while it is up, falling (accelerating) over the last
// RISE_DROP before the marker strikes the next word, 0 from that strike on.
function riseDown(t, dropT, dur) {
    var d = (dur === undefined || dur <= 0) ? RISE_DROP : dur
    if (t >= dropT) return 0
    if (t <= dropT - d) return 1
    var x = (t - (dropT - d)) / d
    return 1 - x * x
}
// 2026-12-21: an ordinary word's float comes down AFTER the strike instead of being finished by
// it. riseDown (above) fell accelerating into the very frame the marker landed on the next word,
// with a squash on top - it read as the word being stepped on by a second, invisible diamond. Now
// it starts as the next word starts and settles over RISE_SETTLE, easing in and out: it is let go,
// not hit. Held words keep riseDown and their landing.
var RISE_SETTLE = 0.22
function riseSettle(t, startT) {
    if (t <= startT) return 1
    if (t >= startT + RISE_SETTLE) return 0
    var x = (t - startT) / RISE_SETTLE
    return 1 - x * x * (3 - 2 * x)
}
// A hop's height, held under the room above the line: untouched up to 70 % of the room, then
// eased into it, so a long or loud hop flattens against the top instead of being cut by it.
function softCap(h, room) {
    if (!(room > 0)) return h
    var k = 0.7 * room
    if (h <= k) return h
    var r = room - k
    return k + r * (1 - Math.exp(-(h - k) / r))
}
// The word's own small squash as it lands on that strike, scaled by how high it was (peak 0..1).
function riseLand(t, dropT, peak) {
    var dt = t - dropT, settle = 0.24
    if (dt <= 0 || dt >= settle) return 0
    var u = dt / settle
    var sw = Math.cos(u * Math.PI)
    return peak * (sw >= 0 ? sw : sw * 0.4) * (1 - u)
}

// Preserve timing INSIDE a grouped word too; grouping only changes marker hop targets.
function sungTimed(span, t, marks, start, length) {
    if (!marks || marks.length === 0) return sung(span, t)
    var prevT = span.from, prevC = start, end = start + length
    for (var i = 0; i < marks.length; i++) {
        var mark = marks[i]
        if (mark.cs <= start || mark.cs >= end) continue
        var nextT = Math.max(prevT, Math.min(span.to, mark.t))
        if (t < nextT)
            return Math.max(0, Math.min(1, (prevC - start + (mark.cs - prevC) * Math.max(0, (t - prevT) / Math.max(0.0001, nextT - prevT))) / length))
        prevT = nextT; prevC = mark.cs
    }
    return Math.max(0, Math.min(1, (prevC - start + (end - prevC) * Math.max(0, (t - prevT) / Math.max(0.0001, span.to - prevT))) / length))
}

function timedTokens(text, marks) {
    if (!marks || marks.length === 0)
        return tokens(text)
    var boundaries = {}
    for (var m = 0; m < marks.length; m++)
        if (Number.isInteger(marks[m].cs) && marks[m].cs > 0)
            boundaries[marks[m].cs] = true
    var out = [], cur = "", off = 0, gap = false, ad = false
    function flush() {
        if (cur !== "") {
            var tok = { s: cur, gap: gap }
            if (ad) tok.adlib = true
            out.push(tok)
            gap = false
            cur = ""
        }
    }
    for (var i = 0; i < text.length; i++) {
        var ch = text.charAt(i)
        if (ch === "(" || ch === "（" || ch === ")" || ch === "）") {
            flush()
            ad = ch === "(" || ch === "（"
        } else if (/\s/.test(ch)) {
            flush()
            gap = out.length > 0
        } else {
            if (boundaries[off]) flush()
            cur += ch
            off++
        }
    }
    flush()
    return out
}

function tokens(text) {
    var s = String(text === undefined || text === null ? "" : text)
    var out = []
    var cur = ""
    var gap = false
    var paren = false
    function flush() {
        if (cur !== "") {
            var tok = { s: cur, gap: gap }
            if (paren)
                tok.adlib = true
            out.push(tok)
            gap = false
        }
        cur = ""
    }
    for (var i = 0; i < s.length; i++) {
        var ch = s.charAt(i)
        var c = s.charCodeAt(i)
        if (ch === "(" || c === 0xff08) {
            flush()
            paren = true
            continue
        }
        if (ch === ")" || c === 0xff09) {
            flush()
            paren = false
            continue
        }
        if (/\s/.test(ch)) {
            flush()
            if (out.length > 0)
                gap = true
            continue
        }
        if (isMark(c)) {
            if (cur !== "") {
                cur += ch
            } else if (out.length > 0) {
                // A mark straight after another mark stays on the same word. It used to be dropped
                // here (the branch only appended when the word being built was non-empty), so
                // "Hello!!!" came out "Hello!" and a line that was nothing but marks - "!!" -
                // produced no tokens at all, i.e. nothing to draw.
                out[out.length - 1].s += ch
            } else {
                // A mark with no word in front of it starts one instead of vanishing: the opening
                // "「" of "「hello」" used to be thrown away, and it is a character on screen.
                cur += ch
                continue
            }
            flush()
            continue
        }
        if (isCjk(c)) {
            if (cur !== "" && !isCjk(cur.charCodeAt(0)))
                flush()
            // If current char is an isolated heavy single word (e.g. 眨, 才, 像, 但, 在)
            if (ZH_ISOLATES.has(c)) {
                flush()
                out.push({ s: ch, gap: gap })
                gap = false
                continue
            }
            cur += ch
            var nextC = (i + 1 < s.length) ? s.charCodeAt(i + 1) : 0
            var nextIsMark = isMark(nextC)
            if (ZH_ISOLATES.has(nextC)) {
                flush()
                continue
            }
            var left = 0
            for (var j = i + 1; j < s.length && isCjk(s.charCodeAt(j)); j++)
                if (!ZH_ISOLATES.has(s.charCodeAt(j)))
                    left++
                else
                    break
            if (!nextIsMark && left > 0) {
                if (isSmallKana(nextC))
                    continue
                if (cur.length >= 2 && JP_PARTICLES.has(c) && isKana(c)) {
                    if (left > 1) { flush(); continue }
                }
                if (cur.length >= 2 && isKanji(cur.charCodeAt(cur.length - 1)) && isKana(nextC)) {
                    if (left >= 2) { flush(); continue }
                }
                if (isKanji(c) && isKanji(nextC)) {
                    // Don't split "了星星" into "了星" and "星" (avoid stranding single char at end of run)
                    if (cur.length >= 2 && left >= 2) {
                        flush(); continue
                    }
                }
                if (cur.length >= 3 && left !== 1) {
                    flush(); continue
                }
                if (cur.length >= 4) {
                    flush(); continue
                }
            }
            continue
        }
        if (cur !== "" && isCjk(cur.charCodeAt(0)))
            flush()
        cur += ch
    }
    flush()
    return out
}

// Translation and romanisation are subtitles, not a second performance. Nothing hops over
// them and no syllable timing is being guessed, so the CJK cadence cutter above must not
// touch them: run a Chinese translation through tokens() and it comes out as
// "我努 / 力保 / 持冷静 / 但 / 是". Keep the provider's own spacing, and split Latin subtitles
// on their spaces exactly as the source wrote them. Punctuation stays on its phrase.
function subtitleTokens(text) {
    var s = String(text === undefined || text === null ? "" : text)
    var out = []
    var cur = ""
    var gap = false
    function flush() {
        if (cur !== "") {
            out.push({ s: cur, gap: gap })
            gap = false
            cur = ""
        }
    }
    for (var i = 0; i < s.length; i++) {
        var ch = s.charAt(i)
        if (/\s/.test(ch)) {
            flush()
            if (out.length > 0)
                gap = true
            continue
        }
        cur += ch
    }
    flush()
    return out
}

// ===== how much singing a line holds =====
// A lyrics file only says when a line STARTS. To guess when each word is sung, the time is
// shared out by how much there is to sing: syllables in Latin text, morae in Japanese (a
// kana is one, a kanji about two, a small ya / yu / yo and the like none: they are said
// with the kana before them), one per Hangul block.

function isKana(c) {
    return (c >= 0x3041 && c <= 0x30ff && c !== 0x30fb) || (c >= 0xff66 && c <= 0xff9f)
}

function isSmallKana(c) {
    return c === 0x3041 || c === 0x3043 || c === 0x3045 || c === 0x3047 || c === 0x3049
        || c === 0x3083 || c === 0x3085 || c === 0x3087 || c === 0x308e
        || c === 0x30a1 || c === 0x30a3 || c === 0x30a5 || c === 0x30a7 || c === 0x30a9
        || c === 0x30e3 || c === 0x30e5 || c === 0x30e7 || c === 0x30ee
        || c === 0x3095 || c === 0x3096 || c === 0x30f5 || c === 0x30f6
}

function hasKana(s) {
    for (var i = 0; i < s.length; i++)
        if (isKana(s.charCodeAt(i)))
            return true
    return false
}

// Syllables of a Latin word, near enough: the groups of vowels, less a silent final e
// ("love", "time") and the "ed" that is not a syllable ("kissed"). Never fewer than one.
function latinSyllables(w) {
    var s = String(w).toLowerCase().replace(/[^a-z0-9\u00e0-\u00ff]/g, "")
    if (s === "")
        return 0
    if (/^[0-9]+$/.test(s))
        return s.length
    var groups = s.match(/[aeiouy\u00e0-\u00e6\u00e8-\u00ef\u00f2-\u00f6\u00f9-\u00fc]+/g)
    var n = groups ? groups.length : 0
    if (n > 1 && /[^aeiouy]e$/.test(s) && !/[^aeiouy]le$/.test(s))
        n--
    else if (n > 1 && /[^aeiouydt]ed$/.test(s))
        n--
    return Math.max(1, n)
}

// How many syllables / morae a word holds. `kanjiW`: what a kanji is worth (2 in a line
// that has kana in it, 1 in Chinese).
function wordUnits(s, kanjiW) {
    var str = String(s)
    var total = 0
    var run = ""
    for (var i = 0; i < str.length; i++) {
        var c = str.charCodeAt(i)
        var cjk = isCjk(c)
        if (!cjk) {
            if (!isMark(c))
                run += str.charAt(i)
            continue
        }
        if (run !== "") {
            total += latinSyllables(run)
            run = ""
        }
        if (isSmallKana(c))
            continue
        if (isKana(c) || (c >= 0xac00 && c <= 0xd7af))
            total += 1
        else
            total += kanjiW
    }
    if (run !== "")
        total += latinSyllables(run)
    return total
}

function kanjiWeight(toks) {
    var all = ""
    for (var i = 0; i < toks.length; i++)
        all += toks[i].s
    return hasKana(all) ? 2 : 1
}

// Ad libs ("(oh oh)") are sung over the line or squeezed between its words, so they take
// less of its time than the same number of words would.
var ADLIB_SHARE = 0.6

// The amount of singing in a line, in syllables (a bracketed word counts for less).
function lineUnits(text) {
    var toks = tokens(text)
    var kw = kanjiWeight(toks)
    var total = 0
    for (var i = 0; i < toks.length; i++)
        total += wordUnits(toks[i].s, kw) * (toks[i].adlib ? ADLIB_SHARE : 1)
    return total
}

// What a song is sung at when nothing says otherwise: about four syllables a second.
var DEFAULT_RATE = 4.2

// How fast THIS song is sung, in syllables a second, learned from the lines that say how
// long they are sung: the ones with an end stamp, and the ones another line follows closely
// (those are sung over most of the room before it). The middle one of them, so one slow
// line or one fast rap does not decide it. With fewer than four such lines, the default.
function songRate(lines) {
    var rates = []
    for (var i = 0; i < (lines ? lines.length : 0); i++) {
        var l = lines[i]
        if (!l || l.text === "")
            continue
        var u = lineUnits(l.text)
        if (u < 3)
            continue
        var dur = -1
        if (l.end !== undefined && l.end > l.t) {
            dur = l.end - l.t
        } else {
            var nx = lines[i + 1]
            if (nx && nx.text !== "" && nx.t - l.t >= 0.8 && nx.t - l.t <= 6.5)
                dur = (nx.t - l.t) * 0.92
        }
        if (dur > 0.5 && dur <= 12)
            rates.push(u / dur)
    }
    if (rates.length < 4)
        return DEFAULT_RATE
    rates.sort(function (a, b) { return a - b })
    return Math.max(2.0, Math.min(9.0, rates[rates.length >> 1]))
}

// The next line is stamped before this one could be sung when the room before it is under
// this share of the line's own length at the song's pace: an echo, a quick answer, voices
// that overlap. (A song with lines that follow at once has a pace that fits them, so they
// are not "fast entries": the room is about what the pace says.)
var OVERLAP_BELOW = 0.65

// How far past the next line's stamp a fast-entry line is let run on (seconds).
var MAX_OVERLAP = 1.5

// How long singing the line takes. `known`: the line says itself (an end stamp), taken as
// it is. Otherwise it is the amount of singing at the song's rate, a fifth longer (the last
// note is held), but never more than most (92 %) of the room before the next line, so a line
// that is followed at once is sung right up to it, and a line with a break after it is not
// stretched over the break. A FAST ENTRY (the next stamp is far sooner than this line could
// be sung) is not squeezed into the room: that made its words rush through and the line
// finish at once, out of step with the voice. It takes nearly its own time and runs on a
// little under the next line (which is when the line before keeps its place, see
// LyricsLine.qml).
function sungSpan(text, room, rate, known) {
    var roomOk = isFinite(room) && room > 0
    if (known !== undefined && known > 0)
        return roomOk ? Math.min(known, room + 2) : known
    var r = rate > 0 ? rate : DEFAULT_RATE
    var raw = lineUnits(text) / r
    var want = (raw + 0.25) * 1.2
    if (!roomOk)
        return want
    var span = Math.min(room * 0.92, want)
    if (room < raw * OVERLAP_BELOW)
        span = Math.max(span, Math.min(raw * 0.9, room + MAX_OVERLAP))
    return Math.max(span, Math.min(room, 0.4))
}

// A line of ad libs, "(about you)", that is stamped while the line before it is still being
// sung (before that line's end stamp, or in the first 60 % of the time it takes at the
// song's pace) is an echo of it, not a line of its own: it becomes that line's "sings along"
// row, starting at its own stamp, so it does not take the stage and cut the line short.
function foldEchoes(lines) {
    if (!lines || lines.length < 2)
        return lines || []
    var rate = songRate(lines)
    var out = []
    for (var i = 0; i < lines.length; i++) {
        var l = lines[i]
        var p = out.length > 0 ? out[out.length - 1] : null
        if (l.adlib && p && p.text !== "" && !p.adlib && l.t - p.t >= 0.15) {
            var overlaps = p.end !== undefined
                ? l.t < p.end - 0.3
                : l.t < p.t + 0.6 * lineUnits(p.text) / rate
            if (overlaps) {
                var np = {}
                for (var key in p)
                    np[key] = p[key]
                np.bg = p.bg ? { t: p.bg.t, text: p.bg.text + " " + l.text } : { t: l.t, text: l.text }
                out[out.length - 1] = np
                continue
            }
        }
        out.push(l)
    }
    return out
}

// The share of a line's time each token gets: its syllables (and a little for the breath
// before it), an ad lib's less, and the last word of the line a bit more (it is the one
// that is held).
function tokenWeights(toks) {
    var kw = kanjiWeight(toks)
    var w = []
    var lastMain = -1
    for (var i = 0; i < toks.length; i++) {
        w.push((wordUnits(toks[i].s, kw) + 0.35) * (toks[i].adlib ? ADLIB_SHARE : 1))
        if (!toks[i].adlib)
            lastMain = i
    }
    if (lastMain > 0)
        w[lastMain] *= 1.3
    return w
}

// Splits `dur` seconds from `t0` over the tokens, by their weights.
function spans(toks, t0, dur) {
    var w = tokenWeights(toks)
    var total = 0
    for (var i = 0; i < w.length; i++)
        total += w[i]
    var out = []
    var acc = 0
    for (var k = 0; k < toks.length; k++) {
        out.push({ from: t0 + dur * acc / total, to: t0 + dur * (acc + w[k]) / total })
        acc += w[k]
    }
    return out
}

// The same, but where the file gave word timing ("<00:12.40>want", `marks`) a word starts
// when its tag says so (a word the tags only reach part of the way in is placed between
// the tags either side of it). Without marks it is spans().
function spansFor(toks, t0, dur, marks) {
    if (!marks || marks.length === 0 || toks.length === 0)
        return spans(toks, t0, dur)
    var t1 = t0 + dur
    var starts = []
    var off = 0
    for (var i = 0; i < toks.length; i++) {
        starts.push(off)
        off += toks[i].s.length
    }
    var total = off
    function timeAt(cs) {
        var j = -1
        for (var m = 0; m < marks.length; m++) {
            if (marks[m].cs <= cs)
                j = m
            else
                break
        }
        if (j < 0) {
            var f = marks[0]
            return f.cs > 0 ? t0 + (f.t - t0) * cs / f.cs : t0
        }
        var a = marks[j]
        var nxt = marks[j + 1]
        var bT = Math.max(a.t, nxt ? nxt.t : t1)
        var bC = nxt ? nxt.cs : total
        if (bC <= a.cs)
            return a.t
        return a.t + (bT - a.t) * (cs - a.cs) / (bC - a.cs)
    }
    // A mark that carries its own end (Apple's syllables and KRC's words both do) says how long that
    // word was actually sung. Without it a word can only be measured as far as the next word starts,
    // so the breath after a phrase lands inside the word before it - and then a held note and a pause
    // are the same number, which is why the highlights kept landing on phrase-final words.
    // The token can cover several syllables (Apple's IsPartOfWord glues "oh-" to "ooh"), so its own
    // end is the end of the LAST syllable inside it - not the one it starts on.
    function ownEnd(csFrom, csTo) {
        var last = null
        for (var m = 0; m < marks.length; m++)
            if (marks[m].cs >= csFrom && marks[m].cs < csTo)
                last = marks[m]
        if (last !== null && last.e !== undefined && last.e > last.t)
            return last.e
        return undefined
    }
    var out = []
    var prev = t0
    for (var k = 0; k < toks.length; k++) {
        var from = Math.max(prev, timeAt(starts[k]))
        var to = Math.max(from, k + 1 < toks.length ? timeAt(starts[k + 1]) : t1)
        var own = ownEnd(starts[k], k + 1 < toks.length ? starts[k + 1] : total)
        if (own !== undefined)
            to = Math.max(from, Math.min(own, to))
        out.push({ from: from, to: to })
        prev = from
    }
    return out
}

// ===== the stack of lines =====

function lineIndexAt(lines, t) {
    var lo = 0
    var hi = lines.length - 1
    var ans = -1
    while (lo <= hi) {
        var mid = (lo + hi) >> 1
        if (lines[mid].t <= t) {
            ans = mid
            lo = mid + 1
        } else {
            hi = mid - 1
        }
    }
    return ans
}

function smooth(u) {
    u = Math.max(0, Math.min(1, u))
    return u < 0.5 ? 4 * u * u * u : 1 - Math.pow(-2 * u + 2, 3) / 2
}

// Where the stack is: the index of the line that is on, plus how far the next one has
// climbed into its place. The climb takes the last `lead` seconds before it starts (less for
// a line that is on only briefly). `rush` (0 .. 1, optional) is how much the next line takes
// over a line that is still being sung when it starts (rushOf of how far the line runs on past
// the next one's start): the move is bigger then (the line that is leaving goes higher and
// stays strong), so it gets a little longer to do it in.
// The stack's advance over the climb, taken from Apple Music's own line scroll (measured off a
// 60 fps screen recording of it): a damped spring - the second-order step response - not an ease.
//   S(p) = 1 - e^(-a p) (cos(wd p) + (a/wd) sin(wd p)),   a = ZETA*OMEGA, wd = OMEGA*sqrt(1-ZETA^2)
// Fitted there: zeta ~ 0.8, omega ~ 4.85 (p over the lead). Its speed peaks at ~30 % of the climb
// at 2.1x the average - a cubic ease peaks at the middle at 3x, and that is the difference that
// read as stiff. It crosses the target, overshoots ~1.4 % and settles in an exponential tail that
// keeps running for a moment after the line has started (the tail branch in cursor()).
var CLIMB_ZETA = 0.8
var CLIMB_OMEGA = 4.85
function climbAdvance(p) {
    if (!(p > 0)) return 0
    var wd = CLIMB_OMEGA * Math.sqrt(1 - CLIMB_ZETA * CLIMB_ZETA)
    var a = CLIMB_ZETA * CLIMB_OMEGA
    return 1 - Math.exp(-a * p) * (Math.cos(wd * p) + (a / wd) * Math.sin(wd * p))
}

// Which of the two the stack uses (LyricsService.motionStyle, the picker's row):
//   "spring"  the damped spring above (default - Apple's scroll)
//   "smooth"  the original cubic ease, no overshoot and no per-row stagger
// (A third, "bump" - the cubic ease plus a sine overshoot - was dropped on 2026-12-19: it ended dead
// on the target, which read as stiff, and two choices are easier to tell apart than three.)
function cursor(lines, t, lead, rush, rate, style) {
    var st = style === "smooth" ? "smooth" : "spring"
    var i = lineIndexAt(lines, t)
    if (i + 1 < lines.length) {
        var nextT = lines[i + 1].t
        var room = i >= 0 ? nextT - lines[i].t : Infinity
        var ld = climbLead(room, rush, rate, lead)
        if (t > nextT - ld) {
            var p = (t - (nextT - ld)) / ld
            if (st === "smooth") return i + smooth(p)
            return i + climbAdvance(p)
        }
    }
    // The spring's tail: once the line has started, the climb that delivered it is still settling
    // (the overshoot decaying back to the line's place). Without this the curve stopped dead at
    // the target on the frame it arrived. The lead of that climb is rebuilt from the pair's room
    // (the takeover rush is not known here; it only stretches the tail a little).
    if (st === "spring" && i >= 1 && i < lines.length) {
        var ldPrev = climbLead(lines[i].t - lines[i - 1].t, 0, rate, lead)
        if (ldPrev > 0.02) {
            var q = (t - (lines[i].t - ldPrev)) / ldPrev
            if (q >= 1 - 1e-6) {
                var tail = climbAdvance(q) - 1
                // The spring crosses back through its target at q ~ 1.62 (the last of the
                // overshoot). What is left past that is a tiny negative wake: fade it with a
                // zero-slope window instead of cutting it - a step in d is a step in the measured
                // velocity, which showed up as the last ring of the motion blur popping off.
                if (q > 1.62)
                    tail *= 1 - smooth((q - 1.62) / 0.22)
                if (Math.abs(tail) > 1e-4)
                    return i + tail
            }
        }
    }
    return i
}

// How long before the next line starts the stack begins to climb to it. The lead is quoted for
// the average rate and scaled by the song's own (a rap line's climb is short, a ballad's is
// long); a line whose room is short gets the last 40 % of that room instead, never under 50 ms.
// ONE function for it, because cursor() and leaveAt() are the two halves of the same moment: the
// climb, and "this line is still being sung when it has to go". They used to disagree - cursor()
// ignored the lead it was handed and used one of its own, so the rushed/held line was decided
// against a moment the climb never used (measured 0.26 s apart at the default rate), while
// leaveAt's own comment claimed to do "exactly as cursor() does it".
var LEAD_FOR_RATE = 4.2

function climbLead(room, rush, rate, lead) {
    var r = (typeof rate === "number" && rate > 0) ? Math.max(2.0, Math.min(8.0, rate)) : LEAD_FOR_RATE
    var base = (typeof lead === "number" && lead > 0) ? lead : 3.8 / LEAD_FOR_RATE
    var adaptiveLead = base * (LEAD_FOR_RATE / r)
    var ahead = rush > 0 ? adaptiveLead * (1 + RUSH_LEAD * Math.min(1, rush)) : adaptiveLead
    return Math.min(ahead, Math.max(0.05, isFinite(room) ? room * 0.4 : adaptiveLead))
}

// The three-diamond interlude, as numbers: entrance, per-bead fill, group breath and exit.
// Shared by the real gap line and the lyric-search handoff so both drive InterludeDots with
// the exact same timing. `fillOverride >= 0` pins the bead colour (search has no fill phase).
// `returns`: the next line is sung and its diamond comes back out of the beads (GapReturn): the
// swell and the star stay, but instead of shrinking away the side beads are drawn into the middle
// one (`gather` 0 -> 1 over the last 30 %), which settles at its normal size and leaves as the
// next line's diamond.
function interludeState(t, lineStart, lineEnd, nextStart, rush, rate, playing, isCur, fillOverride, returns) {
    var room = lineStart !== undefined && nextStart > lineStart ? nextStart - lineStart : 0
    var lead = room > 0 ? climbLead(room, rush || 0, rate, 0.9) : 0
    var exitDur = lead > 0 ? Math.max(0.30, Math.min(0.72, lead * 0.55)) : 0.5
    // The arriving line starts its climb 'lead' seconds before its stamp (cursor() uses the same
    // climbLead). The three diamonds must be gone by then, not still playing into that climb:
    // with the damped spring the climb is a sixth of the way up almost the moment exitPhase
    // leaves 0, so ending the exit at nextStart - lead * 0.60 had the line visibly moving while
    // the final glow-and-shrink was only starting.
    var exitEnd = lead > 0
        ? Math.max(lineStart + 0.1, nextStart - lead)
        : lineEnd
    var breathRoom = Math.max(0, exitEnd - lineStart - 0.5)
    var breath = 1
    if (isCur && playing && breathRoom >= 2.6) {
        var cycles = Math.max(1, Math.round(breathRoom / 4.2))
        var phase = Math.max(0, Math.min(cycles,
            (t - lineStart) / Math.max(0.1, breathRoom / cycles)))
        var cycle = phase - Math.floor(phase)
        var bell = 0.5 - 0.5 * Math.cos(2 * Math.PI * cycle)
        breath = 1 + 0.16 * smooth(bell)
    }
    var exitPhase = isCur
        ? Math.max(0, Math.min(1, (t - (exitEnd - exitDur)) / exitDur)) : 0
    var gather = returns ? smooth((exitPhase - 0.70) / 0.30) : 0
    var exitScale = exitPhase < 0.70
        ? 1 + 0.35 * smooth(exitPhase / 0.70)
        : returns ? 1.35 - 0.35 * gather
        : 1.35 * Math.pow(Math.max(0, 1 - (exitPhase - 0.70) / 0.30), 2)
    var dotRoom = Math.max(0.5, exitEnd - lineStart)
    var dotThird = Math.max(0.1, (dotRoom - 0.5) / 3)
    var fill = [0, 0, 0]
    var enter = [0, 0, 0]
    for (var i = 0; i < 3; i++) {
        var dotStart = lineStart + i * dotThird
        var dotFill = isCur
            ? 0.5 - 0.5 * Math.cos(Math.PI * Math.max(0, Math.min(1,
                (t - dotStart) / dotThird))) : 0
        fill[i] = (fillOverride !== undefined && fillOverride >= 0) ? fillOverride : dotFill
        enter[i] = isCur ? smooth((t - lineStart - i * 0.12) / 0.65) : 0
    }
    return {
        enter: enter,
        fill: fill,
        groupScale: breath * exitScale,
        exitPhase: exitPhase,
        exitScale: exitScale,
        breath: breath,
        exitEnd: exitEnd,
        exitDur: exitDur,
        gather: gather
    }
}

var POSES = [
    { d: -2, y: -130, s: 0.42, o: 0, r: 4.8 },
    { d: -1, y: -68, s: 0.58, o: 0.55, r: 2.4 },
    { d: 0, y: 0, s: 1, o: 1, r: 0 },
    { d: 1, y: 76, s: 0.66, o: 0.65, r: -2.4 },
    { d: 2, y: 136, s: 0.46, o: 0, r: -4.8 }
]

// `d` lines from the middle, in between the poses of a table (smooth between two of them,
// flat beyond the ends).
function blend(table, d) {
    if (d <= table[0].d)
        return { y: table[0].y, scale: table[0].s, opacity: table[0].o, rot: table[0].r }
    var last = table[table.length - 1]
    if (d >= last.d)
        return { y: last.y, scale: last.s, opacity: last.o, rot: last.r }
    for (var i = 0; i < table.length - 1; i++) {
        var a = table[i]
        var b = table[i + 1]
        if (d >= a.d && d <= b.d) {
            // Partly eased, partly straight: see POSE_EASE. At 1 (the old behaviour) this
            // compounds with cursor() into a double ease - dead at both ends of a climb and a
            // 6.1x dash through the middle - and at 0 the letters slide through the poses instead
            // of landing on them, which reads just as wrong (soft rather than mechanical).
            var f = (d - a.d) / (b.d - a.d)
            var u = f + (smooth(f) - f) * POSE_EASE
            return {
                y: a.y + (b.y - a.y) * u,
                scale: a.s + (b.s - a.s) * u,
                opacity: a.o + (b.o - a.o) * u,
                rot: a.r + (b.r - a.r) * u
            }
        }
    }
    return { y: 0, scale: 1, opacity: 1, rot: 0 }
}

// The four things a pose carries do not have to arrive together, and it is their arriving
// together that reads as mechanical: with one shared easing, every property starts and stops on
// the very same frame, so the line moves like a picture being dragged rather than like something
// with weight. A line that is leaving should stay readable while it starts to go, and its size
// should catch up after the move instead of with it.
// The lag is an offset in `d` itself - how far along the trajectory that property is sampled -
// faded in and out within each slot so it is widest half-way through a move and exactly zero at
// rest (`4f(1-f)` over the fraction of a slot). That matters: the settled poses are then
// bit-for-bit what POSES says, and nothing about the resting look changes - only the move.
// The per-property lag is OFF (all zeros). It is kept as a knob because it was worth trying, not
// because it does nothing: measured at the exact middle of a handover, the two visible lines came
// out 0.815 and 0.871 in size - they are 0.66 and 1.00 at rest, a gap of 0.34 - and the leaving
// line was still at 0.846 opacity instead of 0.680. Two lines of nearly the same size and
// strength, neither giving way, and the user's word for it was "软绵绵" (limp). A handover wants
// the two lines to be *different*; staggering their properties makes them the same.
var POSE_LAG = { y: 0, scale: 0, opacity: 0, rot: 0 }
var POSE_LAG_IN = { scale: 0 }
var POSE_LAG_OUT = { scale: 0, opacity: 0, rot: 0 }

// How much of the ease happens INSIDE the pose table - 0 straight lines between the poses, 1 the
// full cubic (which is what the old double ease was). This is the "settles on its mark" half of
// the motion: high, the line hangs near a pose and then crosses to the next quickly; at 0 it
// slides through them. Straight lines read soft as well (the letters glide rather than arrive),
// so a share of it is back. The other half of the ease is in time, in cursor().
var POSE_EASE = 0.45

function sampled(table, d, lag) {
    if (lag === 0)
        return blend(table, d)
    var f = d - Math.floor(d)
    return blend(table, d + lag * 4 * f * (1 - f))
}

function poseProps(table, d) {
    var out = d < 0
    return {
        y: sampled(table, d, POSE_LAG.y).y,
        scale: sampled(table, d, out ? POSE_LAG_OUT.scale : POSE_LAG_IN.scale).scale,
        opacity: sampled(table, d, out ? POSE_LAG_OUT.opacity : POSE_LAG.opacity).opacity,
        rot: sampled(table, d, out ? POSE_LAG_OUT.rot : POSE_LAG.rot).rot
    }
}

// A line `d` lines from the middle (negative = already sung), in between the poses above.
function pose(d) {
    return poseProps(POSES, d)
}

// ===== a line that is taken over =====
// Some lines are still being sung when the stack starts to climb away from them, or when the
// next one has begun: voices that overlap, a quick answer, a line stamped close behind a long
// one (a fast entry, see sungSpan), or just a last word that is held. Dropping such a line
// into the faded "already sung" slot cut its singing off in mid-word. Instead it is HELD: it
// sits just above the new line, a little smaller, still strong, and goes on singing there;
// once its last word is done it lets go and settles into the faded slot. How much of that a
// line is held (`rush`) is how long it is still being sung once it has to go (from leaveAt);
// how much of a TAKEOVER the next line makes (the longer climb, the swell as it lands) is how
// long it is still being sung once the next line has begun. All of it is worked out from the
// lyrics clock `t`, so a pause or a seek leaves it in the right place.

// When the stack starts to climb away from line `startT` towards the next one, `nextT`: `lead`
// seconds before the next starts (less for a line that is on only briefly), exactly as
// cursor() does it. A line that is still being sung from here on is leaving mid-word.
function leaveAt(startT, nextT, lead, rate) {
    return nextT - climbLead(nextT - startT, 0, rate, lead)
}

// How far a line is still being sung past `from` (a time: when it starts to leave, leaveAt, or
// when the next line starts), in seconds; 0 when it has been sung by then. `end` is when it
// has been sung by (the widget's endOf).
function overrun(end, from) {
    if (!isFinite(end) || !isFinite(from))
        return 0
    return Math.max(0, end - from)
}

// Still being sung for less than this once it has to go is nothing; for this long or more it
// is a full takeover. In between the takeover fades in, so nothing flips at a threshold.
var RUSH_FROM = 0.04
var RUSH_FULL = 0.3

// 0 .. 1: how much of a takeover running on by `over` seconds is.
function rushOf(over) {
    return smooth((over - RUSH_FROM) / (RUSH_FULL - RUSH_FROM))
}

// After its last word the line is held a moment (the note rings), then lets go over RELEASE.
var HOLD_TAIL = 0.12
var RELEASE = 0.6

// How much a line is held (0 .. `rush`): full while it is being sung and a moment after, then
// easing off to 0 as it lets go. 0 for a line that is not taken over at all.
function hold(t, end, rush) {
    if (!(rush > 0))
        return 0
    return Math.min(1, rush) * (1 - smooth((t - end - HOLD_TAIL) / RELEASE))
}

// Where a line sits while it is held: the same stack as POSES, but the line that has gone
// (d = -1) stays high and strong, just above the new line, instead of faded. (Higher than
// the faded slot by a little, so the new line's marker, which hops lower while a line is
// held above it, has room.)
var HELD_POSES = [
    { d: -2, y: -118, s: 0.42, o: 0, r: 4.8 },
    { d: -1, y: -76, s: 0.64, o: 0.78, r: 2.4 },
    { d: 0, y: 0, s: 1, o: 1, r: 0 },
    { d: 1, y: 68, s: 0.66, o: 0.55, r: -2.4 },
    { d: 2, y: 122, s: 0.46, o: 0, r: -4.8 }
]

// The pose of a line `d` lines from the middle that is held by `h` (0 .. 1): in between the
// usual pose and the held one. With h = 0 it is exactly pose(d); at d = 0 the two are the
// same, so a line is not moved by being held until the next one starts to take its place.
function takeover(d, h) {
    var a = poseProps(POSES, d)
    if (!(h > 0))
        return a
    var b = poseProps(HELD_POSES, d)
    var k = Math.min(1, h)
    return {
        y: a.y + (b.y - a.y) * k,
        scale: a.scale + (b.scale - a.scale) * k,
        opacity: a.opacity + (b.opacity - a.opacity) * k,
        rot: a.rot + (b.rot - a.rot) * k
    }
}

// How much longer than the usual lead a full takeover's climb takes (a share of it).
var RUSH_LEAD = 0.3

// The landing of a line that has taken over (`tau`: seconds since it started, `rush`: how
// much of a takeover its entry was): a soft pulse, 0 .. 1 .. 0 over LANDING seconds, that the
// line uses to swell a little as it lands, like the word the marker lands on squashes. It
// starts and ends with no speed at all, so it adds an impact without making anything move
// faster. 0 for an ordinary entry.
var LANDING = 0.38

function landing(tau, rush) {
    if (!(rush > 0) || !(tau > 0) || tau >= LANDING)
        return 0
    var s = Math.sin(Math.PI * tau / LANDING)
    return Math.min(1, rush) * s * s
}

// A line wider than the room is shrunk to fit it, but not past a point.
function fit(naturalW, maxW) {
    if (naturalW <= 0 || naturalW <= maxW)
        return 1
    return Math.max(0.72, maxW / naturalW)
}

// ===== the marker =====

function wordAt(sp, t) {
    var ans = -1
    for (var i = 0; i < sp.length; i++) {
        // (a line's words and their times are swapped one after the other when a new song's
        // lyrics arrive, so for a moment a time can be missing)
        if (sp[i] === undefined)
            break
        if (sp[i].from <= t)
            ans = i
        else
            break
    }
    return ans
}

// How long the diamond's jump to the next line takes, from what both lines know: when the line
// before started and ended, when the next one starts, and the song's pace (the line before's
// typical word-to-word time). A fast song throws it quick (0.22 s), a slow one lets it fly
// (up to 0.45 s). When the line before ends right on the next one's start, the jump may start no
// earlier than half a word before that end, so it does not leave a word still being sung; and it
// never takes more than half the time between the two lines' starts.
function crossDur(prevStart, prevEnd, nextStart, pace, prevLastFrom) {
    if (!(nextStart > prevStart)) return 0
    var p = pace > 0 ? pace : 0.3
    var base = Math.max(0.22, Math.min(0.45, 1.4 * p))
    var gap = nextStart - prevEnd
    var d = base
    if (gap < base)
        d = Math.max(0.6 * base, Math.min(base, Math.max(0, gap) + 0.5 * p))
    // Never quicker than 0.2 s - a faster throw is a blink, not a jump. On lines sung back to back
    // that can mean leaving the last word as soon as it is landed on: it bounces off it.
    if (prevLastFrom !== undefined && prevLastFrom > prevStart)
        d = Math.max(d, Math.min(0.2, nextStart - prevLastFrom))
    return Math.max(0, Math.min(d, 0.5 * (nextStart - prevStart)))
}
// A line's pace: the median time between its words' starts (its first eight), or 0 if it has
// fewer than two words.
function linePace(sp) {
    if (!sp || sp.length < 2) return 0
    var d = []
    for (var i = 1; i < sp.length && i <= 8; i++) {
        if (sp[i] === undefined || sp[i - 1] === undefined) break
        var x = sp[i].from - sp[i - 1].from
        if (x > 0.02) d.push(x)
    }
    if (d.length === 0) return 0
    d.sort(function (a, b) { return a - b })
    return d[Math.floor(d.length / 2)]
}

// The arch of a hop: 0 on the ground, 1 at the top.
function arch(p) {
    return 4 * p * (1 - p)
}

// The word hop's height: two parabolas meeting at a top past the middle (0.58), so it rises
// over most of the hop and comes down quicker than it went up - it lands on the word rather than
// floating onto it. Same height (1 at the top), 0 at both ends.
function hopArch(p) {
    if (!(p > 0) || p >= 1) return 0
    var top = 0.58
    var u = p < top ? (top - p) / top : (p - top) / (1 - top)
    return 1 - u * u
}

// A mild, bounded change in leap height for wider/narrower word-to-word gaps.
function hopHeight(distance, pixelSize) {
    if (!(pixelSize > 0)) return 1
    return Math.max(0.9, Math.min(1.3, 1 + (Math.abs(distance) / pixelSize - 1.2) * 0.08))
}

function blurTarget(distance, frameTime) {
    if (!(frameTime > 0)) return 0
    return Math.max(0, Math.min(0.8, Math.abs(distance) / frameTime * 0.35))
}

function smoothToward(current, target, dt) {
    var tau = target > current ? 0.07 : 0.16
    return current + (target - current) * (1 - Math.exp(-Math.max(0, dt) / tau))
}

// The entrance wave is measured in line-stack distance, which gets shorter in real time as the
// song gets faster. Without compensation, a fast long line inherits the same phase step and its
// words move through a much shorter window. At the default pace this is the original formula.
// Faster songs get a smaller step (a wider float); slower songs stay exactly as they were.
function entryStagger(count, rate) {
    count = Math.max(1, Number(count) || 1)
    rate = Math.max(2.0, Number(rate) || DEFAULT_RATE)
    var base = Math.max(0.045, Math.min(0.14, 0.85 / count))
    var pace = Math.max(0.35, Math.min(1.0, DEFAULT_RATE / rate))
    return Math.max(0.02, Math.min(0.14, base * pace))
}

// The squash of a word the marker has just landed on: 1 on landing, 0 a moment later.
// The optional object follows the Apple-style emphasis rules: an ordinary word barely moves,
// a long-sung word gets a real impact, a held word a little more, and the last word of the line
// the most. Without it, the old fixed curve is kept for callers and tests that only pass time.
function hit(sp, k, t, opts) {
    if (k < 0 || k >= sp.length || sp[k] === undefined || t < sp[k].from)
        return 0
    var dt = t - sp[k].from
    if (opts && typeof opts === "object") {
        // The marker has just landed on this word. Two things answer to its length, and only one of
        // them belongs in the DEPTH:
        //
        //   HOW LONG IT TAKES TO COME BACK - this is where the length belongs. A short syllable is
        //   under the marker for a moment and the sticker springs back at once; a long note holds
        //   the squash and releases it slowly, which is what makes the length audible in the picture.
        //
        //   HOW HARD - nearly the same for every word. Scaling the depth by duration (the old
        //   strength^3 curve) left a fast line as a row of words that did not visibly move at all,
        //   which read as the effect being broken rather than as restraint.
        const wordDur = Math.max(0.04, Number(opts.dur) || 0.4)
        // 0 .. 1 across the useful range of syllable lengths. It runs to 2 s rather than 0.9 s: a
        // held note is where the slow release is supposed to be felt, and saturating the curve at
        // nine tenths made every note longer than a beat snap back identically.
        const lenK = Math.max(0, Math.min(1, (wordDur - 0.15) / 1.85))
        // Settle window: a short syllable is gone in a little over a twentieth of a second, a held
        // note in about a seventh. It is deliberately NOT allowed to run long: a held note already
        // has the wave travelling through it (the crest and the stick being peeled up), and a squash
        // still unwinding underneath that is two motions arguing on the same word.
        const settle = (0.30 + 0.36 * Math.sqrt(lenK)) * (opts.last === true ? 1.10 : 1)
        if (dt >= settle)
            return 0
        const u = dt / settle
        // Depth: a floor that every syllable reaches (so a short word still reads as hit), a gentle
        // lift for long ones, and the line's last word landing a little harder than the rest.
        let amp = 0.80 + 0.20 * lenK
        if (opts.held === true) amp *= 1.15
        if (opts.last === true) amp *= 1.20
        amp = Math.max(0.75, Math.min(1.20, amp))
        // ---- the shape ----
        // This is a marker LANDING on a sticker: pressed down, springs back past level, and settles.
        // A one-sided decay cannot do that - it only fades, and a short syllable (which is all a fast
        // line has room for) then reads as a single stiff flick.
        //
        // A damped cosine alone was tried and left a different fault: at the end of its window the
        // curve was still well below zero (-0.16) and the window simply closed, so the word snapped
        // from "springing up" to "level" in one frame - a visible catch at the top of the rebound.
        //
        // So the cosine is multiplied by (1 - u), a linear envelope that reaches zero exactly at the
        // window's end with a shallow slope (the same curve without it ended on a 0.11-per-frame
        // step, which the eye catches as the word finishing in a jump).
        //
        // The rebound above level is kept deliberately SMALL - about a twentieth of the squash, not
        // the third it was. A word is not a ball: past a faint acknowledgement that it came back up,
        // a big overshoot reads as the type bouncing, and on a held note it fights the wave that is
        // travelling through the same letters.
        const envelope = Math.max(0, 1.0 - u)
        const swing = Math.cos(u * Math.PI)
        return amp * (swing >= 0 ? swing : swing * 0.4) * envelope
    }
    if (dt >= 0.36)
        return 0
    var x = dt / 0.36
    return Math.exp(-3.2 * x) * Math.cos(x * Math.PI * 2.2)
}

// How far a word has been sung (0 .. 1).
function sung(span, t) {
    if (span.to <= span.from)
        return t >= span.to ? 1 : 0
    return Math.max(0, Math.min(1, (t - span.from) / (span.to - span.from)))
}

// ===== a held word gets a lift of its own =====
// None of the sources in use say which words are held: Apple's own highlighted word is not in the
// API (see the notes), and the others have nothing of the kind. What a held note IS, though, is
// timing, and the timing is right there: a word that lasts a good while AND lasts much longer than
// the words around it. Measured per line against that line's own median, so it needs no word list
// and cannot be wrong about a song it has never seen - a slow ballad, where every word is long,
// lifts nothing, and a fast line with one drawn-out word lifts that one.
var EMPH_MIN = 0.65     // seconds: a word shorter than this is never a held note
// How many times the line's median syllable a word has to last to count as held. 2.6 was tuned
// against machine timings, where the gaps made long words look held; with real word ends (Apple /
// KRC / yrc) the measure is honest, so the bar comes down and more of the words that ARE held show
// up: measured on four songs, 2.6 -> 2.0 takes 當你 from 6 to 8 hits and 打上花火 from 1 to 4, and
// 1.8 would take 當你 to 12 / 4.2%. EMphS_MIN guards the other end.
var EMPH_RATIO = 2.0
// A word with more syllables in it is harder to be an outlier BY AVERAGING: four syllables give the
// per-syllable figure four chances to even out, so a long word rarely clears a bar set for a single
// character - it was lighting up 姿 and 道 while 欲しかった (2.95 s over six syllables) stayed dark.
// So the bar comes down for every extra syllable, to a floor.
var EMPH_PER_UNIT = 0.15
var EMPH_RATIO_MIN = 1.40
var EMPH_MAX = 2        // per line: more than a couple and pointing at them stops meaning anything
// The first word of a line is not judged. Machine word timing (NetEase's word-level is the usual
// one here) stamps the line where the machine guesses the phrase begins, and the gap between that
// stamp and the voice slips into the first word: on one song the first word measured 1.34, 1.32,
// 1.22 and 1.31 s on four different lines, whatever the word was. That is slack, not a held note,
// and it is always the longest single syllable on its line, so without this it wins every time.
var EMPH_SKIP_LEAD = true
// A note held inside ONE word (see peakSyllable): a longer bar than the average case, and long in
// absolute terms too. Tuned on the cache: without this 13.6% of lines lift something, with it 15.9%
// - and the climax line 呼んでくれた (last syllable 1.11 s over a 0.30 s median) lights up.
// 1.0 s, not 1.1: the same line sung twice in one song held 1.106 s and 1.066 s, and a bar between
// them made the second chorus of "呼んでくれた" silent while the first lit up. The ratio carries
// the discrimination anyway (3.0x against the line's own median).
var EMPH_PEAK_MIN = 1.0
var EMPH_PEAK_RATIO = 3.0
var EMPH_RISE = 0.09    // how long the lift takes to come up
var EMPH_TAIL = 0.20    // ...and to let go, after the word is done (the floor)
var EMPH_TAIL_SHARE = 0.42  // of the word's own length, so the wave's exit is never cut short
// Timing can point at a particle (EMPH_COLD): a note is never held on one, so a candidate that is
// nothing but は / の / 的 / 了 is passed over no matter how long the file says it lasted. This is
// a veto on the pick only - the line's own median is still worked out from every word, so a line
// that already lifted something keeps lifting exactly that.
var EMPH_VETO = true

// 0/1 for each token, aligned with the spans array. Ad libs and empty words are 0.
//
// The yardstick is TIME PER SYLLABLE, not the word's total time. A line's time is shared out by
// syllable count (tokenWeights), and a real word-timed file does the same thing by nature - a word
// of six syllables takes about six times as long to sing as a word of one. Measured as a total, the
// long words win on length alone ("字越多越容易高亮", the user's exact complaint) and the rule ends
// up pointing at whatever is longest instead of at whatever was held.
// The longest single syllable inside one token, in seconds. A mark that carries its own end says how
// long that syllable was sung; one without an end is measured to the next mark.
function peakSyllable(marks, csFrom, csTo) {
    if (!marks || marks.length === 0)
        return 0
    var peak = 0
    for (var i = 0; i < marks.length; i++) {
        var m = marks[i]
        if (!m || m.cs < csFrom || m.cs >= csTo)
            continue
        var end = (m.e !== undefined && m.e > m.t) ? m.e : undefined
        if (end === undefined) {
            var nxt = marks[i + 1]
            if (nxt && nxt.cs < csTo)
                end = nxt.t
        }
        if (end !== undefined && end - m.t > peak)
            peak = end - m.t
    }
    return peak
}

function emphasis(toks, sp, marks, exactPeakOnly) {
    var n = sp.length
    var out = []
    var per = []
    var i, s, u, d
    var kw = kanjiWeight(toks)
    // where each token sits in the line's character stream (the marks are keyed by that)
    var starts = []
    var acc = 0
    for (i = 0; i < n; i++) {
        starts.push(acc)
        acc += (toks[i] && toks[i].s) ? toks[i].s.length : 0
    }
    // the tune's words in order (ad libs are not judged at all)
    var order = []
    for (i = 0; i < n; i++)
        if (!(toks[i] && toks[i].adlib))
            order.push(i)
    // ...but only when the source cannot say how long a word was sung. A source that carries real
    // word ends (Apple/KRC) is trusted at the head of the line too.
    var exact = false
    if (marks)
        for (i = 0; i < marks.length; i++)
            if (marks[i] && marks[i].e !== undefined) { exact = true; break }
    var skip = {}
    if (EMPH_SKIP_LEAD && !exact && order.length > 0)
        skip[order[0]] = true
    for (i = 0; i < n; i++) {
        out.push(0)
        s = sp[i]
        if (s === undefined || !(s.to > s.from))
            continue
        if (toks[i] && toks[i].adlib)
            continue
        if (skip[i])
            continue
        d = s.to - s.from
        u = Math.max(1, wordUnits(toks[i] ? toks[i].s : "", kw))
        per.push(d / u)
    }
    // Two or three words say nothing about what is long for this line. Apple's syllable source
    // is different: its held-note rule can work from absolute end times even on a short line.
    if (per.length < 4 && !(exactPeakOnly && exact))
        return out
    var sorted = per.slice().sort(function (a, b) { return a - b })
    var med = sorted[sorted.length >> 1]
    var pick = []
    var pickedPeak = {}
    for (i = 0; i < n; i++) {
        s = sp[i]
        if (s === undefined || !(s.to > s.from) || (toks[i] && toks[i].adlib))
            continue
        if (skip[i])
            continue
        d = s.to - s.from
        u = Math.max(1, wordUnits(toks[i] ? toks[i].s : "", kw))
        // Long for its syllable count AND long in the absolute (a one-syllable word is over in a
        // blink however slow the line is).
        var need = Math.max(EMPH_RATIO_MIN, EMPH_RATIO - EMPH_PER_UNIT * (u - 1))
        // (a token that is nothing but punctuation has no syllables and is not a word to point at -
        // it used to be able to light up all on its own)
        if (wordUnits(toks[i] ? toks[i].s : "", kw) <= 0)
            continue
        // ...and neither is a word the tune does not lean on, however long it was stamped
        if (EMPH_VETO) {
            var cw = coldWord(toks[i] ? toks[i].s : "")
            if (EMPH_COLD.has(cw))
                continue
            // A lone PARTICLE lifts nothing (the list above is that). A lone kana that is left over
            // after the dictionary and the tail-folding is still a fragment of a word - た alone rather
            // than くれた - and a fragment coming off the line reads as a glitch.
            if (cw.length === 1 && isKana(cw.charCodeAt(0)))
                continue
        }
        // Held by the word's own average...
        var byAverage = !(exactPeakOnly && exact) && d >= EMPH_MIN && d / u >= med * need
        // ...or held on ONE syllable of it. A singer stretches a word's last syllable far more often
        // than the whole word, and an average divides that long note by every syllable beside it:
        // 呼んでくれた runs 2.10 s over seven syllables (0.30 each) while its last one alone held 1.11 s
        // - a climax line that lit nothing at all.
        var byPeak = false
        if (!byAverage && marks && marks.length > 0) {
            var len = (toks[i] && toks[i].s) ? toks[i].s.length : 0
            var peak = peakSyllable(marks, starts[i], starts[i] + len)
            // A peak is easier to hit than an average (it is the best of several syllables), and a
            // held note has to be long in the absolute as well - a short syllable that merely stands
            // out from a very fast line is not a note anyone hears as held.
            // Apple's native held-note display behaves like an absolute long-note rule: a measured
            // syllable of at least a second is emphasized even when the line's median is high.
            // Keep the relative peak rule for other sources.
            if (exactPeakOnly && exact) {
                if (peak >= EMPH_PEAK_MIN) {
                    byPeak = true
                    pickedPeak[i] = peak
                }
            } else if (peak >= EMPH_PEAK_MIN && peak >= med * EMPH_PEAK_RATIO) {
                byPeak = true
            }
        }
        if (byAverage || byPeak)
            pick.push(i)
    }
    if (pick.length > EMPH_MAX) {
        if (exactPeakOnly && exact) {
            // Apple emphasizes the longest held notes in the line, not the best per-syllable
            // averages: joker 2.042s must outrank and 1.369s even though joker has two units.
            pick.sort(function (a, b) { return (pickedPeak[b] || 0) - (pickedPeak[a] || 0) })
        } else {
            pick.sort(function (a, b) {
                var ua = Math.max(1, wordUnits(toks[a] ? toks[a].s : "", kw))
                var ub = Math.max(1, wordUnits(toks[b] ? toks[b].s : "", kw))
                return ((sp[b].to - sp[b].from) / ub) - ((sp[a].to - sp[a].from) / ua)
            })
        }
        pick = pick.slice(0, EMPH_MAX)
    }
    for (i = 0; i < pick.length; i++)
        out[pick[i]] = 1
    return out
}

// The strength of an emphasis that has already been selected. `emphasis()` answers whether a
// token is worth lifting; this answers how hard it should lift. Use the longest measured syllable
// inside the token when the source gives ends (Apple/KRC), otherwise the token's per-unit average.
// A floor keeps a short selected word visible; the cap stops a very long note from tearing the
// sticker off the line. This is deliberately independent of the selection thresholds.
function emphasisStrength(toks, sp, marks) {
    var out = []
    var n = toks ? toks.length : 0
    var kw = kanjiWeight(toks || [])
    var starts = []
    var acc = 0
    var i
    for (i = 0; i < n; i++) {
        starts.push(acc)
        acc += (toks[i] && toks[i].s) ? toks[i].s.length : 0
        out.push(1)
    }
    for (i = 0; i < n; i++) {
        var tok = toks[i] || {s: ""}
        var span = sp ? sp[i] : null
        if (!span || !(span.to > span.from))
            continue
        var units = Math.max(1, wordUnits(tok.s, kw))
        var peak = 0
        if (marks && marks.length > 0)
            peak = peakSyllable(marks, starts[i], starts[i] + tok.s.length)
        var basis = peak > 0 ? peak : (span.to - span.from) / units
        var x = Math.max(0, Math.min(1,
            (basis - EMPH_MIN) / Math.max(0.1, EMPH_STRENGTH_MAX - EMPH_MIN)))
        out[i] = EMPH_STRENGTH_FLOOR + (1 - EMPH_STRENGTH_FLOOR) * x
    }
    return out
}

var EMPH_STRENGTH_FLOOR = 0.45
var EMPH_STRENGTH_MAX = 2.0

// How much of the lift a word carries at `t`, 0 .. 1: up over EMPH_RISE, held while it is being
// sung and a moment after, then let go over EMPH_TAIL. No overshoot and no breathing - a sticker
// being picked up a little, not a heartbeat. Worked out from the clock alone, so a pause or a seek
// leaves it exactly where it should be.
function emphLift(span, t) {
    if (span === undefined || span === null)
        return 0
    var a = t - span.from
    if (a <= 0)
        return 0
    var inK = 1
    if (a < EMPH_RISE) {
        var x = a / EMPH_RISE
        inK = x * x * (3 - 2 * x)
    }
    // The lift has to outlast the wave's own exit: past its last letter the crest keeps travelling
    // (sticker.frag, about 1.2 advances) before it has faded, so a fixed 160 ms tail cut the ending
    // off on every long note - the wave was still leaving when this envelope switched it off.
    var tail = Math.max(EMPH_TAIL, EMPH_TAIL_SHARE * Math.max(0, span.to - span.from))
    var b = t - span.to
    var outK = 1
    if (b >= tail) {
        outK = 0
    } else if (b > 0) {
        var y = b / tail
        outK = 1 - y * y * (3 - 2 * y)
    }
    return inK * outK
}

// Where the crest has reached inside a held word. Before the word ends this follows the source's
// own syllable marks, so the bulge sits on the syllable the singer is actually on instead of
// sliding at the word's average speed. After the word ends it keeps moving for another word-length
// (clamped by the shader at 1.5) so the wave exits rather than parking on the final letter.
function emphWave(span, t, marks, start, length) {
    if (span === undefined || span === null)
        return 0
    if (t <= span.to)
        return Math.max(0, Math.min(1, sungTimed(span, t, marks, start, length)))
    var dur = Math.max(0.05, span.to - span.from)
    return Math.max(1, Math.min(1.5, 1 + (t - span.to) / dur))
}

// The ad libs are not part of the tune: the marker hops over the other words only (a
// line that is nothing but ad libs is hopped over whole).
function mainIndexes(toks) {
    var out = []
    var i
    for (i = 0; i < toks.length; i++)
        if (!toks[i].adlib)
            out.push(i)
    if (out.length === 0)
        for (i = 0; i < toks.length; i++)
            out.push(i)
    return out
}

// ===== a play clock =====
// The player reports its position now and then (four times a second here); the clock runs on
// its own between reports. The state is { pos, at, hist, cand }: the clock says `pos` at the
// wall time `at` (ms) and runs from there. `hist` is the last few readings, as the player's
// position minus the wall time, which is the same number all through a steadily playing
// song, and `cand` a reading far off the clock that is waiting to be believed.
//
// What the readings get wrong, they get wrong in ONE direction: a reading is the position
// when the player last worked it out, so it can only be older than the truth (a player that
// moves its position once a second, a busy bus, a slow reply), never newer. So the right
// clock is not the average of the readings (which sags behind by half the lateness and
// jumps about when the lateness does: the lyrics are early, then late, then early) but the
// best one of the last few, the one that was least late. A reading better than the clock
// moves it at once (and a big one is a seek forward); a reading worse than the clock
// is ignored, unless it keeps saying the same thing (a seek back) or is far off.

// How many readings the clock looks back over (two and a half seconds at four a second:
// longer than a player that moves its position once a second takes between moves).
var CLOCK_WINDOW = 10

function clockReset(pos, nowMs) {
    return { pos: pos, at: nowMs, hist: [], cand: null }
}

function estimate(state, nowMs, playing) {
    if (!playing)
        return state.pos
    return state.pos + (nowMs - state.at) / 1000
}

function observe(state, polled, nowMs, playing) {
    if (!playing)
        return { pos: polled, at: nowMs, hist: [], cand: null }
    var o = polled - nowMs / 1000
    var hist = state.hist || []
    if (hist.length === 0)
        return { pos: polled, at: nowMs, hist: [o], cand: null }
    var d = o - (state.pos - state.at / 1000)
    // a seek, either way, by more than a late reading can be: taken at once
    if (Math.abs(d) >= 1.5)
        return { pos: polled, at: nowMs, hist: [o], cand: null }
    if (d < -0.35) {
        // behind the clock: a late reading (a stale one keeps getting later, so it never
        // repeats; a slow reply is gone the next time) or a seek back (it stays where it is):
        // believed when enough in a row agree. A jump back of under 0.8 s is nearly always a
        // late reading and hardly ever a seek, so it takes two seconds of saying the same
        // thing; a bigger one takes three readings.
        var c = state.cand
        var n = (c && Math.abs(o - c.o) < 0.12) ? c.n + 1 : 1
        if (n >= (d > -0.8 ? 8 : 3))
            return { pos: polled, at: nowMs, hist: [o], cand: null }
        return { pos: state.pos, at: state.at, hist: hist, cand: { o: o, n: n } }
    }
    var next = hist.concat([o])
    if (next.length > CLOCK_WINDOW)
        next = next.slice(next.length - CLOCK_WINDOW)
    var best = next[0]
    for (var i = 1; i < next.length; i++)
        if (next[i] > best)
            best = next[i]
    return { pos: best + nowMs / 1000, at: nowMs, hist: next, cand: null }
}

// How long the sound takes to leave the sink, in ms, read out of the pw-dump of that node. PipeWire
// publishes it as a Latency param in nanoseconds, and it is the one honest answer to "how far ahead
// of the player's clock should the words run": an A2DP headset says ~200 ms, a USB DAC a few tens.
// -1 when the node says nothing (a suspended sink reports none), so the caller keeps its own number
// instead of being handed a zero.
function sinkLatencyMs(text) {
    var d = null
    try { d = JSON.parse(String(text === undefined || text === null ? "" : text)) } catch (e) { return -1 }
    if (!d)
        return -1
    var nodes = d instanceof Array ? d : [d]
    for (var i = 0; i < nodes.length; i++) {
        var params = nodes[i] && nodes[i].info ? nodes[i].info.params : null
        var lat = params ? params.Latency : null
        if (!lat || lat.length === 0)
            continue
        var v = lat[0] || {}
        var lo = Number(v.minNs) || 0
        var hi = Number(v.maxNs) || 0
        var ns = (lo > 0 && hi > 0) ? Math.min(lo, hi) : Math.max(lo, hi)
        if (ns > 0)
            return ns / 1e6
    }
    return -1
}

// How far apart the recent readings were, in milliseconds: how much a plain average of them
// would have wobbled. For the debug line.
function clockSpread(state) {
    var h = state && state.hist ? state.hist : []
    if (h.length < 2)
        return 0
    var lo = h[0]
    var hi = h[0]
    for (var i = 1; i < h.length; i++) {
        lo = Math.min(lo, h[i])
        hi = Math.max(hi, h[i])
    }
    return Math.round((hi - lo) * 1000)
}

// Some players (a browser tab, mostly) report a position that does not move while they play.
// Trusting it would pull the clock back to the same spot at every reading. `prev` is the
// last reading, `stale` how many readings in a row were the same while playing. Returns
// whether to use this reading, and the new count: three equal readings in a row while
// playing mean the player's position is not being kept, and the clock runs on its own
// until the position moves again (a seek or a real update).
function pollTrust(prev, polled, stale, playing) {
    if (!playing)
        return { use: true, stale: 0 }
    if (Math.abs(polled - prev) < 0.001) {
        stale = stale + 1
        return { use: stale < 3, stale: stale }
    }
    return { use: true, stale: 0 }
}

// ===== asking a lyrics service =====

function cleanTitle(s) {
    var t = String(s === undefined || s === null ? "" : s)
    var noise = "official|video|audio|lyric|lyrics|mv|m/v|hd|hq|4k|remaster|remastered|music video|visualizer|full ver|short ver|feat|ft\\."
    t = t.replace(new RegExp("\\s*[\\(\\[\\uff08\\u3010][^\\)\\]\\uff09\\u3011]*(?:" + noise + ")[^\\)\\]\\uff09\\u3011]*[\\)\\]\\uff09\\u3011]", "gi"), "")
    t = t.replace(/\s+[-\u2013|]\s*(?:official|lyrics?|audio|video|mv)\b.*$/i, "")
    return t.replace(/\s+/g, " ").trim()
}

function cleanArtist(s) {
    var a = String(s === undefined || s === null ? "" : s)
    a = a.replace(/\s*-\s*Topic$/i, "").replace(/\s*VEVO$/i, "").replace(/\s*Official$/i, "")
    return a.replace(/\s+/g, " ").trim()
}

function firstArtist(s) {
    return String(s).split(/\s*(?:[,;\u00d7&]|\bfeat\.?\b|\bft\.?\b|\bx\b)\s*/i)[0].trim()
}

// The questions to ask, best first: as the player says it, with only the first artist,
// and the "Artist - Title" a video site puts in the title.
function candidates(artist, title) {
    var a = cleanArtist(artist)
    var t = cleanTitle(title)
    var out = []
    function add(x, y) {
        if (y === "")
            return
        for (var i = 0; i < out.length; i++)
            if (out[i].artist === x && out[i].title === y)
                return
        out.push({ artist: x, title: y })
    }
    add(a, t)
    if (a !== "" && firstArtist(a) !== a)
        add(firstArtist(a), t)
    var dash = t.match(/^(.+?)\s+[-\u2013]\s+(.+)$/)
    if (dash)
        add(cleanArtist(dash[1]), cleanTitle(dash[2]))
    return out
}

// Out of a search's results: the one with synced lyrics whose length is closest to the
// track's (within four seconds when the length is known).
function pickBest(results, duration) {
    var best = null
    var bestDiff = 1e9
    var bestWord = false
    for (var i = 0; i < (results ? results.length : 0); i++) {
        var r = results[i]
        if (!r)
            continue
        var hasSynced = typeof r.syncedLyrics === "string" && r.syncedLyrics.trim() !== ""
        // LRCLIB word timing lives in the Lyricsfile, not in syncedLyrics (see lyricsfileToLrc).
        var hasWord = r.hasWordSync === true && typeof r.lyricsfile === "string" && r.lyricsfile !== ""
        if (!hasSynced && !hasWord)
            continue
        var diff = (duration > 0 && typeof r.duration === "number") ? Math.abs(r.duration - duration) : 0
        if (duration > 0 && typeof r.duration === "number" && diff > 4)
            continue
        // Among records cut to this track's length (the same 1.5 s chooseLyrics calls close) a
        // word-timed one wins; a word-timed record far off the length is another cut of the song
        // and does not beat a line-synced one that fits.
        var close = diff <= 1.5
        var bestClose = bestDiff <= 1.5
        if (best === null || (close && !bestClose)
                || (close === bestClose && ((hasWord && !bestWord)
                    || (hasWord === bestWord && diff < bestDiff)))) {
            best = r
            bestDiff = diff
            bestWord = hasWord
        }
    }
    return best
}

// What a track is called in the cache and in "have I just asked for this".
function trackKey(artist, title, length) {
    return (cleanArtist(artist) + "|" + cleanTitle(title)).toLowerCase() + "|" + Math.round(length > 0 ? length : 0)
}

// ===== word timing from a karaoke source =====
// A source that times every word (NetEase's "yrc") says each line as
//   [start_ms,length_ms](start_ms,length_ms,0)word(start_ms,length_ms,0)word ...
// It is turned into the "<mm:ss.xxx>word" form parseLrc already reads, so the words of the
// line are placed by when they are SUNG (spansFor) rather than by their share of the line.

function stampOf(ms) {
    var t = Math.max(0, Math.round(ms))
    var m = Math.floor(t / 60000)
    var s = Math.floor((t % 60000) / 1000)
    var f = t % 1000
    return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s + "." + (f < 100 ? (f < 10 ? "00" : "0") : "") + f
}

// `shiftS`: seconds added to every time (see alignShift). "" when there is no timed line.
function yrcToLrc(text, shiftS) {
    var shift = Math.round((Number(shiftS) || 0) * 1000)
    var rows = String(text === undefined || text === null ? "" : text).split(/\r?\n/)
    var out = []
    for (var i = 0; i < rows.length; i++) {
        var head = rows[i].match(/^\s*\[(\d+),(\d+)\](.*)$/)
        if (!head)
            continue
        var re = /\((\d+),(\d+),-?\d+\)/g
        var body = head[3]
        var m
        var tags = []
        while ((m = re.exec(body)) !== null)
            tags.push({ at: m.index, len: m[0].length, t: Number(m[1]), d: Number(m[2]) })
        if (tags.length === 0)
            continue
        var line = ""
        var first = -1
        var endT = -1
        var any = false
        for (var k = 0; k < tags.length; k++) {
            var from = tags[k].at + tags[k].len
            var to = k + 1 < tags.length ? tags[k + 1].at : body.length
            var chunk = body.slice(from, to).replace(/[\r\n]/g, "")
            endT = Math.max(endT, tags[k].t + tags[k].d)
            if (chunk.replace(/\s+/g, "") === "") {
                // a space (or nothing) that has a time of its own: it belongs to the word before
                if (line !== "" && chunk !== "")
                    line += " "
                continue
            }
            if (first < 0)
                first = tags[k].t
            // YRC carries each word's length as well as its start; keep it, so the word's span ends
            // where it was sung instead of running on into the breath after it.
            line += "<" + stampOf(tags[k].t + shift) + (tags[k].d > 0 ? "+" + Math.round(tags[k].d) : "") + ">" + chunk
            any = true
        }
        if (!any)
            continue
        out.push("[" + stampOf(first + shift) + "]" + line.replace(/\s+$/, "") + "<" + stampOf(endT + shift) + ">")
    }
    return out.join("\n")
}

function medianOf(v) {
    var s = v.slice().sort(function (a, b) { return a - b })
    return s[s.length >> 1]
}

// How many seconds to add to the word-timed lines so they agree with the lines the player's
// own version of the song was given (`ref`, from parseLrc): the middle of how far apart
// each line and the nearest line of the other are. null when they do not agree on where the
// singing is at all (another cut of the song, another song): then the word timing is not used.
function alignShift(words, ref) {
    var w = []
    var r = []
    var i
    for (i = 0; i < (words ? words.length : 0); i++)
        if (words[i].text !== "")
            w.push(words[i].t)
    for (i = 0; i < (ref ? ref.length : 0); i++)
        if (ref[i].text !== "")
            r.push(ref[i].t)
    if (w.length < 3 || r.length < 3)
        return null
    var diffs = []
    for (i = 0; i < w.length; i++) {
        var best = null
        for (var j = 0; j < r.length; j++)
            if (best === null || Math.abs(r[j] - w[i]) < Math.abs(best - w[i]))
                best = r[j]
        if (best !== null && Math.abs(best - w[i]) <= 5)
            diffs.push(best - w[i])
    }
    if (diffs.length < 3 || diffs.length < w.length * 0.6)
        return null
    var med = medianOf(diffs)
    var close = 0
    for (i = 0; i < diffs.length; i++)
        if (Math.abs(diffs[i] - med) <= 0.7)
            close++
    if (close < diffs.length * 0.7 || Math.abs(med) > 4)
        return null
    return Math.abs(med) < 0.05 ? 0 : Math.round(med * 1000) / 1000
}

function letters(s) {
    return String(s).toLowerCase().replace(/[\s\u3000\-_.,'"!?()\[\]\uff08\uff09\u3010\u3011~\u30fb\u00b7&:;\u2019\u2026\u3001\u3002\uff01\uff1f]/g, "")
}

// The share of the first text's letter pairs the second must have too to be "the same words"
// (two cuts of one song differ in punctuation and a word or two, not in a third of it).
var SAME_WORDS = 0.8

// Whether two sets of lines are the same words (a share of the first one's letter pairs that
// the second one has too): a word-timed text of another song must not replace the lyrics.
function sameWords(a, b) {
    var sa = ""
    var sb = ""
    var i
    for (i = 0; i < (a ? a.length : 0); i++)
        sa += letters(a[i].text)
    for (i = 0; i < (b ? b.length : 0); i++)
        sb += letters(b[i].text)
    if (sa.length < 8 || sb.length < 8)
        return false
    var have = {}
    for (i = 0; i + 1 < sb.length; i++)
        have[sb.substr(i, 2)] = true
    var hit = 0
    var n = 0
    for (i = 0; i + 1 < sa.length; i++) {
        n++
        if (have[sa.substr(i, 2)])
            hit++
    }
    return n > 0 && hit / n >= SAME_WORDS
}

// The song's id out of a NetEase search (`songs`): the title has to match, the artist counts,
// and the length must be within three seconds of the track's when that is known. null if none.
// The same title in the other script. Spotify hands out 當你 and NetEase answers 当你: neither side
// can be asked to convert here (there is no traditional/simplified table in a shader-side lyrics
// widget, and a wrong conversion is worse than none), but the two do share their length and about
// half their characters in the same places. That alone is too weak to identify a song, so the
// caller only accepts it with a duration that agrees to the second - and every Chinese song was
// being dropped as "not found" before this, while Japanese ones were unaffected.
function scriptTwin(a, b) {
    if (a === "" || b === "" || a.length !== b.length || a.length < 2)
        return false
    var same = 0
    for (var i = 0; i < a.length; i++)
        if (a.charAt(i) === b.charAt(i))
            same++
    return same * 2 >= a.length
}

function pickWordSong(songs, artist, title, lengthS) {
    var wantT = letters(cleanTitle(title))
    var wantA = letters(firstArtist(cleanArtist(artist)))
    var best = null
    var bestScore = 0
    for (var i = 0; i < (songs ? songs.length : 0); i++) {
        var s = songs[i]
        if (!s || s.id === undefined)
            continue
        var name = letters(cleanTitle(s.name || ""))
        var score = 0
        var twin = false
        if (name !== "" && name === wantT)
            score += 4
        else if (name !== "" && wantT !== "" && (name.indexOf(wantT) >= 0 || wantT.indexOf(name) >= 0))
            score += 2
        else if (scriptTwin(name, wantT)) {
            twin = true
            score += 2
        }
        if (score === 0)
            continue
        var names = s.artists || s.ar || []
        var artistHit = false
        for (var k = 0; k < names.length; k++) {
            var an = letters(names[k] && names[k].name ? names[k].name : "")
            if (wantA !== "" && an !== "" && (an.indexOf(wantA) >= 0 || wantA.indexOf(an) >= 0
                    || scriptTwin(an, wantA))) {
                score += 2
                artistHit = true
                break
            }
        }
        var dur = Number(s.duration || s.dt || 0) / 1000
        if (lengthS > 0 && dur > 0) {
            var d = Math.abs(dur - lengthS)
            // The same title AND the same artist is this cut even if the masters differ by a couple of
            // seconds - 當你 is 249.2 s on Spotify and 251.3 s on NetEase, and the flat 3 s line was
            // showing songs that are plainly there as "not found".
            var slack = (name === wantT && wantT !== "" && (artistHit || wantA === "")) ? 5 : 3
            if (d > slack)
                continue
            score += d <= 1.5 ? 2 : 1
        } else if (twin) {
            continue     // no length to confirm the guess with
        }
        if (score > bestScore) {
            best = s.id
            bestScore = score
        }
    }
    return best
}

// ===== several providers, the best one for each song =====

// "&#10;" and "&apos;" in a lyric a service sent as HTML text.
function unescapeEntities(s) {
    return String(s === undefined || s === null ? "" : s)
        .replace(/&#(\d+);/g, function (m, n) { return String.fromCharCode(Number(n)) })
        .replace(/&apos;/g, "'").replace(/&quot;/g, "\"").replace(/&lt;/g, "<").replace(/&gt;/g, ">")
        .replace(/&amp;/g, "&")
}

// Every "[mm:ss.xx]" and "<mm:ss.xx>" stamp of a text moved by `shiftS` seconds.
function shiftLrc(text, shiftS) {
    var d = Math.round((Number(shiftS) || 0) * 1000)
    if (d === 0)
        return String(text)
    // a word tag's own length rides along untouched: only its start moves
    return String(text).replace(/([\[<])(\d+):(\d{1,2})(?:[.:](\d{1,3}))?(\+\d+)?([\]>])/g, function (all, o, m, s, f, len, c) {
        return o + stampOf(parseTime(m, s, f) * 1000 + d) + (len === undefined ? "" : len) + c
    })
}

// The same lyrics with the word tags taken out: line timing only.
function stripWords(text) {
    // (a word tag may carry the word's length as well: <mm:ss.mmm+len>)
    return String(text).replace(/<\d+:\d{1,2}(?:[.:]\d{1,3})?(?:\+\d+)?>/g, "")
}

// One line out of timed pieces ({t, d, text} in ms): "[start]<t>piece<t>piece<end>".
function wordRow(chunks, shiftS) {
    var shift = Math.round((Number(shiftS) || 0) * 1000)
    var line = ""
    var first = -1
    var endT = -1
    for (var k = 0; k < chunks.length; k++) {
        var c = chunks[k]
        var text = String(c.text === undefined || c.text === null ? "" : c.text).replace(/[\r\n]/g, "")
        endT = Math.max(endT, c.t + (c.d > 0 ? c.d : 0))
        if (text.replace(/\s+/g, "") === "") {
            if (line !== "" && text !== "")
                line += " "
            continue
        }
        if (first < 0)
            first = c.t
        // The word's own length rides along as "<start+len>". Without it a word's span can only be
        // measured as far as the NEXT word's start, which quietly puts the breath after every
        // phrase inside the word before it - and then no timing rule can tell a held note from a
        // pause (both look long). Apple's syllables and KRC's words both carry a real end.
        line += "<" + stampOf(c.t + shift) + (c.d > 0 ? "+" + Math.round(c.d) : "") + ">" + text
    }
    if (first < 0)
        return ""
    return "[" + stampOf(first + shift) + "]" + line.replace(/\s+$/, "") + "<" + stampOf(Math.max(endT, first) + shift) + ">"
}

// LyricsPlus (a service that has word timing of Apple Music and Musixmatch):
//   { lyrics: [ { time, duration, text, syllabus: [ { time, duration, text } ] } ] }  (ms)
// -> { text, word } ; word is true when any line is timed by its words.
function lyricsplusToLrc(o) {
    var rows = o && o.lyrics
    var out = []
    var word = false
    for (var i = 0; i < (rows ? rows.length : 0); i++) {
        var r = rows[i]
        if (!r || typeof r.time !== "number")
            continue
        var sy = r.syllabus
        if (sy && sy.length > 0) {
            var chunks = []
            for (var k = 0; k < sy.length; k++)
                if (sy[k] && typeof sy[k].time === "number")
                    chunks.push({ t: sy[k].time, d: Number(sy[k].duration) || 0, text: sy[k].text })
            var row = wordRow(chunks, 0)
            if (row !== "") {
                out.push(row)
                word = true
                continue
            }
        }
        var txt = squash(r.text === undefined || r.text === null ? "" : r.text)
        if (txt !== "")
            out.push("[" + stampOf(r.time) + "]" + txt)
    }
    return { text: out.join("\n"), word: word }
}

// Kugou KRC: the file Kugou's own client plays, timed per character (per syllable in kana/latin).
//   [ti:...] head lines, then
//   [lineStartMs,lineEndMs]<offsetMs,durMs,0>text<offsetMs,durMs,0>text
// The <...> offsets are from the start of their OWN line, and a line's stamp is that start. The
// chunks are already the grain the marker hops over, so they go straight into wordRow().
// -> { text, word }, the same shape as lyricsplusToLrc.
function krcToLrc(krc) {
    var rawParts = String(krc === undefined || krc === null ? "" : krc).split("\n[translation]\n")
    var rows = rawParts[0].split(/\r?\n/)
    var trans = rawParts.length > 1 ? rawParts.slice(1).join("\n[translation]\n").trim() : ""
    var out = []
    var word = false
    for (var i = 0; i < rows.length; i++) {
        var head = rows[i].match(/^(\[opp\])?\[(\d+),(\d+)\]/)
        if (!head)
            continue
        var opp = head[1] ? "[opp]" : ""
        var t0 = Number(head[2])
        var chunks = []
        var re = /<(\d+),(\d+),\d+>([^<]*)/g
        var g
        while ((g = re.exec(rows[i])) !== null)
            chunks.push({ t: t0 + Number(g[1]), d: Number(g[2]), text: g[3] })
        if (chunks.length === 0)
            continue
        var row = wordRow(chunks, 0)
        if (row !== "") {
            out.push(opp + row)
            word = true
        }
    }
    return { text: out.join("\n"), word: word, trans: trans }
}

// LRCLIB's Lyricsfile: a YAML document every record carries, and the only place its word timing
// lives (hasWordSync says whether it is there; syncedLyrics is always line by line). The shape:
//   lines:
//   - text: I'm not a fan
//     start_ms: 9520
//     end_ms: 11992
//     words:
//     - text: 'I''m '
//       start_ms: 9520
//     - text: fan
//       start_ms: 11808
//   plain: |
//     ...the plain lyrics, which are not read here
// Only that subset is read -- no YAML library for one known shape. Word texts keep their trailing
// space (it is inside the quotes), a doubled '' is one quote, and the last word of a line takes
// the line's end as its own length; the words before it get none, so a breath between phrases is
// not handed to the word before it. A line with no words stays a line.
// -> { text, word }, the same shape as lyricsplusToLrc.
function lyricsfileToLrc(yaml) {
    var rows = String(yaml === undefined || yaml === null ? "" : yaml).split(/\r?\n/)
    var lines = []
    var cur = null
    var word = null
    var inLines = false
    function scalar(v) {
        v = String(v).trim()
        if (v.length >= 2 && v.charAt(0) === "'" && v.charAt(v.length - 1) === "'")
            return v.slice(1, -1).replace(/''/g, "'")
        if (v.length >= 2 && v.charAt(0) === '"' && v.charAt(v.length - 1) === '"') {
            try { return JSON.parse(v) } catch (e) { return v.slice(1, -1) }
        }
        return v
    }
    function setField(obj, key, val) {
        if (key === "text")
            obj.text = scalar(val)
        else if (key === "start_ms")
            obj.start = Number(val)
        else if (key === "end_ms")
            obj.end = Number(val)
    }
    for (var i = 0; i < rows.length; i++) {
        var row = rows[i]
        if (/^lines:\s*$/.test(row)) {
            inLines = true
            continue
        }
        if (!inLines)
            continue
        if (/^\S/.test(row) && row.indexOf("- ") !== 0)
            break   // plain: (or anything else at the top level) -- the lines are done
        var m = row.match(/^- (\w+):\s?(.*)$/)
        if (m) {
            cur = { text: "", start: -1, end: -1, words: [] }
            lines.push(cur)
            word = null
            setField(cur, m[1], m[2])
            continue
        }
        if (!cur)
            continue
        m = row.match(/^  - (\w+):\s?(.*)$/)
        if (m) {
            word = { text: "", start: -1, end: -1 }
            cur.words.push(word)
            setField(word, m[1], m[2])
            continue
        }
        m = row.match(/^    (\w+):\s?(.*)$/)
        if (m && word) {
            setField(word, m[1], m[2])
            continue
        }
        m = row.match(/^  (\w+):\s?(.*)$/)
        if (m)
            setField(cur, m[1], m[2])
    }
    var out = []
    var anyWord = false
    for (var j = 0; j < lines.length; j++) {
        var l = lines[j]
        var chunks = []
        for (var k = 0; k < l.words.length; k++) {
            var w = l.words[k]
            if (!(w.start >= 0))
                continue
            var d = 0
            if (w.end > w.start)
                d = w.end - w.start
            else if (k === l.words.length - 1 && l.end > w.start)
                d = l.end - w.start
            chunks.push({ t: w.start, d: d, text: w.text })
        }
        var rowOut = chunks.length > 0 ? wordRow(chunks, 0) : ""
        if (rowOut !== "") {
            out.push(rowOut)
            anyWord = true
        } else if (l.start >= 0 && squash(l.text) !== "") {
            out.push("[" + stampOf(l.start) + "]" + squash(l.text))
        }
    }
    return { text: out.join("\n"), word: anyWord }
}

// ===== Spicy Lyrics (Apple Music), Better Lyrics ("Boidu"), SimpMusic and YouTube Music =====

// Spicy Lyrics' API (developers.spicylyrics.org): one endpoint, and it picks the source itself - a
// community sync, then Apple Music, then Spotify - and says which in `source`. Word timed where the
// source has it:
//   Body.Content[].Lead.Syllables[] = { Text, StartTime, EndTime, IsPartOfWord }   (seconds)
// A line-typed answer instead carries Content[].Text with the line's own times.
// -> { text, word }, the same shape as the others. The syllables are characters, so a syllable
// that starts a new word gets the space put in front of it: the text then reads like the song
// while the times stay per character, which is the grain the marker wants anyway.
function spicyToLrc(body) {
    var rows = body && body.Content
    var out = []
    var word = false
    var trans = []
    // A voice that sings along (Apple's "x-bg"): its own syllables, its own times, and the group is
    // written as a [bg:...] tag carrying those times, so parseLrc can spread it by them instead of
    // over the whole line. Every group of a line is joined into one row, spaced apart.
    function bgTagOf(line) {
        var groups = line && line.Background
        if (!groups || groups.length === 0)
            return ""
        var parts = []
        for (var g = 0; g < groups.length; g++) {
            var gs = groups[g] && groups[g].Syllables
            var first = true
            for (var q = 0; q < (gs ? gs.length : 0); q++) {
                var s = gs[q]
                if (!s || typeof s.StartTime !== "number")
                    continue
                var text = String(s.Text === undefined || s.Text === null ? "" : s.Text)
                if (text === "")
                    continue
                var prev = q > 0 ? gs[q - 1] : null
                if (!first && prev && prev.IsPartOfWord !== true && text.charAt(0) !== " ")
                    text = " " + text
                if (!first && !prev && g > 0)
                    text = " " + text
                parts.push("<" + stampOf(s.StartTime * 1000) + ">" + text)
                first = false
            }
        }
        return parts.length > 0 ? "[bg:" + parts.join("") + "]" : ""
    }
    // The other side of a duet: Apple says so per line, and the widget tints those lines differently.
    function oppOf(line) {
        return line && line.OppositeAligned === true ? "[opp]" : ""
    }
    // The subtitle for a line: the translation if it has one, otherwise its romanisation (Apple's
    // x-translation / x-roman; the community syncs carry both far more often than Apple does). The
    // widget has one subtitle row, so the row takes whichever the line has - a translation and a
    // romanisation of the same words saying the same thing twice is worse than either alone.
    function auxText(r) {
        var lead = r && r.Lead
        if (!lead)
            return ""
        var tr = typeof lead.TranslatedText === "string" ? squash(lead.TranslatedText) : ""
        if (tr !== "")
            return tr
        var sy = lead.Syllables
        var out = ""
        for (var k = 0; k < (sy ? sy.length : 0); k++) {
            var s = sy[k]
            var t = s && typeof s.TransliteratedText === "string" ? s.TransliteratedText : ""
            if (t === "")
                continue
            var prev = k > 0 ? sy[k - 1] : null
            if (out !== "" && prev && prev.TransliteratedIsPartOfWord !== true && t.charAt(0) !== " ")
                out += " "
            out += t
        }
        return squash(out)
    }
    for (var i = 0; i < (rows ? rows.length : 0); i++) {
        var r = rows[i]
        if (!r)
            continue
        var sy = r.Lead && r.Lead.Syllables
        if (!sy || sy.length === 0) {
            var txt = squash(r.Text === undefined || r.Text === null ? "" : r.Text)
            if (txt !== "" && typeof r.StartTime === "number") {
                // The line's own end matters even here: it is what tells parseLrc how long the line is
                // sung, and that is the only thing that can show an instrumental in the middle of a
                // song as three diamonds instead of a marker parked on the last word.
                // The start is written twice on purpose: as the line's stamp, and as a marker on its
                // first word. readBody() only reads a trailing "<end>" as the line's end when the row
                // has at least one marker inside it (a line that carries no timing at all is just
                // text), so the marker is what makes the end readable.
                var at = stampOf(r.StartTime * 1000)
                var tail = (typeof r.EndTime === "number" && r.EndTime > r.StartTime)
                    ? "<" + stampOf(r.EndTime * 1000) + ">" : ""
                out.push(oppOf(r) + "[" + at + "]" + "<" + at + ">" + txt + tail + bgTagOf(r))
                // A line-typed answer carries its romanisation at the line, not at syllables.
                var auxLine = typeof r.TransliteratedText === "string" ? squash(r.TransliteratedText) : ""
                if (auxLine !== "")
                    trans.push("[" + at + "]" + auxLine)
            }
            continue
        }
        var chunks = []
        for (var k = 0; k < sy.length; k++) {
            var s = sy[k]
            if (!s || typeof s.StartTime !== "number")
                continue
            var text = String(s.Text === undefined || s.Text === null ? "" : s.Text)
            if (text === "")
                continue
            // IsPartOfWord belongs to the syllable BEFORE the space it decides: it says "the next one
            // continues this word". Read on the syllable itself it lands one place late, and that is
            // what glued "been," to "oh-" in Believer while splitting the "oh-ooh" that belongs
            // together (Apple marks oh- as part of the next syllable and nothing else).
            var prevPart = k > 0 ? sy[k - 1] : null
            if (prevPart && prevPart.IsPartOfWord !== true && text.charAt(0) !== " ")
                text = " " + text
            var end = typeof s.EndTime === "number" ? s.EndTime : s.StartTime
            chunks.push({ t: Math.round(s.StartTime * 1000), d: Math.max(0, Math.round((end - s.StartTime) * 1000)), text: text })
        }
        var row = chunks.length > 0 ? wordRow(chunks, 0) : ""
        if (row !== "") {
            out.push(oppOf(r) + row + bgTagOf(r))
            word = true
        }
        // Stamped where the words are stamped, which is how attachTranslation marries the two.
        if (chunks.length > 0) {
            var aux = auxText(r)
            if (aux !== "")
                trans.push("[" + stampOf(chunks[0].t) + "]" + aux)
        }
    }
    return { text: out.join("\n"), word: word, trans: trans.join("\n") }
}

// Which search result is this track. The API's own `tier` is the judgement, and its top result is
// only safe to take when the tier says it is the same recording - a cover of the same title is the
// wrong timings, not a typo. So a weaker tier has to also be the same LENGTH. (`other_artist` is
// what Apple's spelling of a Chinese artist looks like from here: 周杰伦 is "Jay Chou" there.)
function spicyPick(results, lengthS) {
    var list = results || []
    var len = Number(lengthS) || 0
    var weak = null
    for (var i = 0; i < list.length; i++) {
        var r = list[i]
        if (!r || !r.id)
            continue
        var tier = String(r.tier === undefined || r.tier === null ? "" : r.tier)
        if (tier === "exact" || tier === "likely")
            return r.id
        if (weak === null && len > 0 && Math.abs(Number(r.duration) - len) <= 3)
            weak = r.id
    }
    return weak === null ? "" : weak
}

// The Spicy Lyrics API asks that nothing it answers is kept for longer than 30 days, so an entry from
// it carries the moment it was written and is dropped once it is that old. An entry with no stamp is
// from before this rule, and is treated as stale for that provider only - the other providers' rules
// are not ours to impose on the cache.
var SPICY_CACHE_DAYS = 30
function cacheExpired(got, provider, nowS) {
    if (!got || provider !== "spicy")
        return false
    var at = Number(got.at) || 0
    if (at <= 0)
        return true
    return (Number(nowS) || 0) - at > SPICY_CACHE_DAYS * 86400
}

// An entry written by an older list of providers (or an older way of reading one of them) is not
// trusted: the song is asked once more and the answer written over it. `cacheRev` in the service is
// the version of that list, and an entry carries the one it was written under, so bumping it is all
// it takes to have everything refetched once - which is what adding a provider has to do, or a song
// first heard under the old list would keep those lyrics for good.
function cacheOldRev(got, rev) {
    if (!got)
        return false
    return (Number(got.rev) || 0) < (Number(rev) || 0)
}

// A stored entry whose TRANSLATION was taken from the wrong field still looks current: its `rev` is
// whatever the code was at the time, so bumping the global rev would throw away every provider's
// cache to fix one of them. This is the per-provider version instead - one that only concerns how
// that provider's translation is sourced.
//
// netease 1: the translation now comes from `ytlrc` (word-by-word, stamped with the same clock as
//            the yrc we sing) rather than `tlyric` (line-by-line, which drifts by up to a second).
//            An entry written before this still holds the drifting stamps, so it is re-asked.
// qq 2: the QRC parser stopped at the first unescaped double quote inside a lyric (the file
// played to ~60 s and stopped); qq 3: duet role labels (男：/女：/…) were still in the text.
var TRANS_REV = { netease: 1, kugou: 1, qq: 3 }

// The version to stamp on a NEW entry for this provider (0 when it has no special casing).
function translationRevOf(provider) {
    var v = TRANS_REV[provider]
    return v === undefined ? 0 : v
}

function translationOldRev(got) {
    if (!got || !got.provider)
        return false
    var want = TRANS_REV[got.provider]
    if (want === undefined)
        return false
    return (Number(got.transRev) || 0) < want
}

// A time out of a TTML file -- "HH:MM:SS.mmm", "M:SS.mmm", "SS.mmm" or "12.5s" -- in ms;
// -1 when it is none of those.
function ttmlTime(s) {
    var str = String(s === undefined || s === null ? "" : s).trim()
    if (str === "")
        return -1
    var sec = str.match(/^(\d+(?:\.\d+)?)s$/)
    if (sec)
        return Math.round(Number(sec[1]) * 1000)
    var parts = str.split(":")
    var v = 0
    for (var i = 0; i < parts.length; i++) {
        var n = Number(parts[i])
        if (!isFinite(n) || n < 0)
            return -1
        v = v * 60 + n
    }
    return Math.round(v * 1000)
}

// The value of attribute `name` in the inside of a tag ("" when it has none).
function ttmlAttr(tag, name) {
    var m = String(tag).match(new RegExp("(?:^|\\s)" + name + "\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')"))
    return m ? (m[1] !== undefined ? m[1] : m[2]) : ""
}

// The space between two timed spans (the file has no tag there, only the space itself).
function ttmlGap(list) {
    if (list.length === 0)
        return
    var last = list[list.length - 1]
    list.push({ t: last.t + (last.d > 0 ? last.d : 0), d: 0, text: " " })
}

// Better Lyrics (lyrics-api.boidu.dev / api.betterlyrics.org) answers with TTML, Apple Music's
// format: <p begin end> is a line, a <span begin end> inside it a word or a syllable (the space
// between two spans is a space of the text, so the file must not be pretty-printed),
// <span ttm:role="x-bg"> holds the backing voice. Read with regular expressions: the JS of QML
// has no DOMParser. -> { text, word } in the "[mm:ss.xxx]<mm:ss.xxx>word ..." form parseLrc
// reads; `word` is true when any line is timed by its words. The backing voice becomes a
// "[start][bg: ...]" row, which foldEchoes puts on the line it is sung over. Translations and
// romanizations (other ttm:roles) are left out.
function ttmlToLrc(ttml) {
    var src = String(ttml === undefined || ttml === null ? "" : ttml)
    var out = []
    var word = false
    var pre = /<p\b([^>]*)>([\s\S]*?)<\/p>/g
    var pm
    while ((pm = pre.exec(src)) !== null) {
        var pBegin = ttmlTime(ttmlAttr(pm[1], "begin"))
        var main = []
        var back = []
        var plain = ""
        var stack = []
        var tre = /<(\/?)([A-Za-z][\w:.\-]*)([^>]*?)(\/?)>|([^<]+)/g
        var tm
        var k
        while ((tm = tre.exec(pm[2])) !== null) {
            var top = stack.length > 0 ? stack[stack.length - 1] : null
            if (tm[5] !== undefined) {
                if (top && top.skip)
                    continue
                var txt = unescapeEntities(tm[5])
                var timed = null
                for (var q = stack.length - 1; q >= 0; q--) {
                    if (stack[q].timed) {
                        timed = stack[q]
                        break
                    }
                }
                if (timed)
                    timed.text += txt
                else if (/^\s*$/.test(txt))
                    ttmlGap(top && top.bg ? back : main)
                else if (stack.length === 0)
                    plain += txt
                continue
            }
            var name = tm[2].toLowerCase()
            if (name === "br") {
                ttmlGap(top && top.bg ? back : main)
                continue
            }
            if (name !== "span")
                continue
            if (tm[1] === "/") {
                var done = stack.pop()
                if (done && done.timed && !done.skip)
                    (done.bg ? back : main).push({ t: done.t, d: done.d, text: done.text })
                continue
            }
            if (tm[4] === "/")
                continue
            var role = ttmlAttr(tm[3], "ttm:role")
            var b = ttmlTime(ttmlAttr(tm[3], "begin"))
            var e = ttmlTime(ttmlAttr(tm[3], "end"))
            stack.push({
                timed: b >= 0,
                bg: role === "x-bg" || (top !== null && top.bg),
                skip: (top !== null && top.skip) || (role !== "" && role !== "x-bg"),
                t: b,
                d: (b >= 0 && e >= b) ? e - b : 0,
                text: ""
            })
        }
        var row = ""
        var hasWords = false
        for (k = 0; k < main.length; k++)
            if (main[k].text.replace(/\s+/g, "") !== "")
                hasWords = true
        if (hasWords) {
            row = wordRow(main, 0)
            if (row !== "")
                word = true
        } else if (squash(plain) !== "" && pBegin >= 0) {
            row = "[" + stampOf(pBegin) + "]" + squash(plain)
        }
        if (row !== "")
            out.push(row)
        var bt = ""
        var bFirst = -1
        for (k = 0; k < back.length; k++) {
            if (back[k].text.replace(/\s+/g, "") !== "") {
                if (bFirst < 0)
                    bFirst = back[k].t
                bt += back[k].text
            } else if (bt !== "") {
                bt += " "
            }
        }
        bt = squash(bt.replace(/[\[\]]/g, ""))
        var bStart = bFirst >= 0 ? bFirst : pBegin
        if (bt !== "" && bStart >= 0)
            out.push("[" + stampOf(bStart) + "][bg: " + bt + "]")
    }
    return { text: out.join("\n"), word: word }
}

// A word-timed text in Musixmatch's "rich sync" shape, [ { ts, te, l: [ { c, o } ] } ] (seconds;
// `o` is when the piece `c` starts, after `ts`), as the array or as JSON text -> the same
// "[start]<t>piece<t>piece<end>" rows. "" when it is not that.
function richSyncToLrc(v) {
    var arr = v
    if (typeof v === "string") {
        try {
            arr = JSON.parse(v)
        } catch (e) {
            return ""
        }
    }
    if (!Array.isArray(arr))
        return ""
    var out = []
    for (var i = 0; i < arr.length; i++) {
        var r = arr[i]
        if (!r || typeof r.ts !== "number" || !Array.isArray(r.l))
            continue
        var chunks = []
        for (var k = 0; k < r.l.length; k++) {
            var w = r.l[k]
            if (!w || typeof w.c !== "string")
                continue
            chunks.push({ t: Math.round((r.ts + (Number(w.o) || 0)) * 1000), d: 0, text: w.c })
        }
        for (var n = 0; n < chunks.length; n++) {
            var until = n + 1 < chunks.length ? chunks[n + 1].t : (typeof r.te === "number" ? Math.round(r.te * 1000) : chunks[n].t)
            chunks[n].d = Math.max(0, until - chunks[n].t)
        }
        var row = wordRow(chunks, 0)
        if (row !== "")
            out.push(row)
    }
    return out.join("\n")
}

// SimpMusic (a community database keyed by YouTube video id) answers
//   { success, data: [ { songTitle, artistName, durationSeconds, syncedLyrics, richSyncLyrics, ... } ] }
// -> { text, word, duration } of the entry that has synced lyrics and is cut closest to the
// track's length (within 4 s when both are known); the word-timed text of an entry when it has
// one. null when none.
function simpmusicPick(o, lengthS) {
    var list = o && Array.isArray(o.data) ? o.data : (o && o.data && typeof o.data === "object" ? [o.data] : [])
    var best = null
    var bestDiff = 1e9
    for (var i = 0; i < list.length; i++) {
        var r = list[i]
        if (!r || typeof r !== "object")
            continue
        var dur = Number(r.durationSeconds !== undefined ? r.durationSeconds : r.duration) || 0
        var diff = (lengthS > 0 && dur > 0) ? Math.abs(dur - lengthS) : 0
        if (lengthS > 0 && dur > 0 && diff > 4)
            continue
        var rich = richSyncToLrc(r.richSyncLyrics)
        var text = rich !== "" ? rich : (typeof r.syncedLyrics === "string" ? r.syncedLyrics : "")
        if (parseLrc(text).length === 0)
            continue
        if (diff < bestDiff) {
            best = { text: text, word: rich !== "", duration: dur }
            bestDiff = diff
        }
    }
    return best
}

// The songs of a SimpMusic search, in the shape pickWordSong reads (id = the video id).
function simpmusicSongs(o) {
    var list = o && Array.isArray(o.data) ? o.data : []
    var out = []
    for (var i = 0; i < list.length; i++) {
        var r = list[i]
        if (!r || typeof r.videoId !== "string" || r.videoId === "")
            continue
        out.push({
            id: r.videoId,
            name: r.songTitle || "",
            artists: [{ name: r.artistName || "" }],
            duration: (Number(r.durationSeconds !== undefined ? r.durationSeconds : r.duration) || 0) * 1000
        })
    }
    return out
}

// The YouTube video id in a track's address ("" when it is not a YouTube one).
function videoIdOf(url) {
    var u = String(url === undefined || url === null ? "" : url)
    if (!/youtube\.com|youtu\.be/i.test(u))
        return ""
    var m = u.match(/[?&]v=([A-Za-z0-9_-]{11})(?:[&#]|$)/)
        || u.match(/youtu\.be\/([A-Za-z0-9_-]{11})/)
        || u.match(/\/(?:shorts|embed|live)\/([A-Za-z0-9_-]{11})/)
    return m ? m[1] : ""
}

// Every value of `key` in a parsed JSON, in document order (at most `limit` when it is given):
// YouTube's answers are deep and their layout changes, so what is wanted is looked for by name.
function jsonFind(root, key, limit) {
    var found = []
    var stack = [root]
    var seen = 0
    while (stack.length > 0 && seen < 300000) {
        var o = stack.pop()
        seen++
        if (o === null || typeof o !== "object")
            continue
        var i
        if (Array.isArray(o)) {
            for (i = o.length - 1; i >= 0; i--)
                if (o[i] !== null && typeof o[i] === "object")
                    stack.push(o[i])
            continue
        }
        if (o[key] !== undefined) {
            found.push(o[key])
            if (limit > 0 && found.length >= limit)
                break
        }
        var keys = Object.keys(o)
        for (i = keys.length - 1; i >= 0; i--)
            if (o[keys[i]] !== null && typeof o[keys[i]] === "object")
                stack.push(o[keys[i]])
    }
    return found
}

// YouTube Music's /next answer for a video: the id of its lyrics tab ("" when it has none).
function ytmLyricsBrowseId(j) {
    var eps = jsonFind(j, "browseEndpoint")
    for (var i = 0; i < eps.length; i++) {
        var ep = eps[i]
        var cfg = ep ? ep.browseEndpointContextSupportedConfigs : null
        var pt = cfg && cfg.browseEndpointContextMusicConfig ? cfg.browseEndpointContextMusicConfig.pageType : ""
        if (pt === "MUSIC_PAGE_TYPE_TRACK_LYRICS" && typeof ep.browseId === "string" && ep.browseId !== "")
            return ep.browseId
    }
    return ""
}

// Does that /browse answer say the song simply has no lyrics here? YouTube Music answers an
// anonymous request with a messageRenderer reading "Lyrics not available" - an answer, not a failure.
function ytmSaysNoLyrics(j) {
    var ms = jsonFind(j, "messageRenderer", 1)
    for (var i = 0; i < ms.length; i++) {
        var t = ms[i] && ms[i].text ? ms[i].text : null
        var runs = t && t.runs ? t.runs : []
        var line = ""
        for (var k = 0; k < runs.length; k++)
            line += runs[k] && runs[k].text ? runs[k].text : ""
        if (/lyrics\s+not\s+available/i.test(line))
            return true
    }
    return false
}

// The lyrics tab's /browse answer: its timed lines as "[mm:ss.xxx]words" ("" when it has only
// plain text, or none). A short silence after a line is marked with an empty row, which is how
// parseLrc learns when the line ends.
function ytmTimedLyrics(j) {
    var models = jsonFind(j, "timedLyricsModel", 1)
    var data = models.length > 0 && models[0] && models[0].lyricsData ? models[0].lyricsData.timedLyricsData : null
    if (!Array.isArray(data))
        return ""
    var rows = []
    for (var i = 0; i < data.length; i++) {
        var d = data[i]
        var cue = d && d.cueRange ? d.cueRange : null
        if (!cue)
            continue
        var st = Number(cue.startTimeMilliseconds)
        if (!isFinite(st))
            continue
        var en = Number(cue.endTimeMilliseconds)
        rows.push({ t: st, end: isFinite(en) ? en : -1, text: squash(d.lyricLine === undefined || d.lyricLine === null ? "" : d.lyricLine) })
    }
    var out = []
    for (var k = 0; k < rows.length; k++) {
        out.push("[" + stampOf(rows[k].t) + "]" + rows[k].text)
        var next = k + 1 < rows.length ? rows[k + 1].t : Infinity
        if (rows[k].text !== "" && rows[k].end > rows[k].t + 200 && next - rows[k].end > 500)
            out.push("[" + stampOf(rows[k].end) + "]")
    }
    return out.join("\n")
}

// The text runs of one column of a YouTube Music search row.
function ytmRuns(c) {
    var r = c && c.musicResponsiveListItemFlexColumnRenderer && c.musicResponsiveListItemFlexColumnRenderer.text
        ? c.musicResponsiveListItemFlexColumnRenderer.text.runs : null
    return Array.isArray(r) ? r : []
}

// YouTube Music's search answer as songs for pickWordSong: { id (video id), name, artists, duration }.
function ytmSongs(j) {
    var items = jsonFind(j, "musicResponsiveListItemRenderer")
    var out = []
    for (var i = 0; i < items.length; i++) {
        var it = items[i]
        if (!it || typeof it !== "object")
            continue
        var vid = it.playlistItemData && typeof it.playlistItemData.videoId === "string" ? it.playlistItemData.videoId : ""
        if (vid === "") {
            var w = jsonFind(it, "watchEndpoint", 1)
            if (w.length > 0 && w[0] && typeof w[0].videoId === "string")
                vid = w[0].videoId
        }
        if (vid === "")
            continue
        var cols = Array.isArray(it.flexColumns) ? it.flexColumns : []
        var title = ytmRuns(cols[0]).map(function (r) { return r && r.text ? r.text : "" }).join("")
        var meta = ytmRuns(cols[1])
        var names = []
        var dur = 0
        for (var m = 0; m < meta.length; m++) {
            var tx = meta[m] && typeof meta[m].text === "string" ? meta[m].text : ""
            var tmatch = tx.match(/^(?:(\d+):)?(\d{1,2}):(\d{2})$/)
            if (tmatch)
                dur = (Number(tmatch[1] || 0) * 3600 + Number(tmatch[2]) * 60 + Number(tmatch[3])) * 1000
            else if (tx.replace(/[\s\u2022]/g, "") !== "")
                names.push({ name: tx })
        }
        out.push({ id: vid, name: title, artists: names, duration: dur })
    }
    return out
}

// Out of what the providers found (each { id, kind: "word" | "synced", text, lines, duration })
// the one to show. `order`: the provider ids, best liked first. `lengthS`: the track's length.
//  - a word-timed one wins over a synced one; between the same kind, the one cut to the
//    track's length (within 1.5 s, or no length known), then the one liked best;
//  - a word-timed one is only used when it is the same text as a synced one and agrees with
//    its timing (it is shifted to it), or, with no synced one at all, when it is not of another
//    length than the track's;
//  - `preferred` (not "auto"): that provider's, if it has something usable.
// Returns { id, kind, text } or null.
function chooseLyrics(results, order, lengthS, preferred, wordsOn) {
    return chooseLyricsWith(results, order, lengthS, preferred, wordsOn, false)
}

// The same, with `wantTrans` on: among results of the same kind and length, one that carries a
// translation is taken over one that does not. Word timing and a matching cut still come first,
// so turning translations on never costs a better timed source for a worse one.
function chooseLyricsWith(results, order, lengthS, preferred, wordsOn, wantTrans) {
    var rank = {}
    for (var i = 0; i < order.length; i++)
        rank[order[i]] = i
    var list = []
    for (i = 0; i < (results ? results.length : 0); i++)
        if (results[i] && results[i].lines && results[i].lines.length > 0)
            list.push(results[i])
    function close(r) {
        return !(lengthS > 0 && r.duration > 0 && Math.abs(r.duration - lengthS) > 1.5)
    }
    function better(a, b) {
        var ka = a.kind === "word" ? 0 : 1
        var kb = b.kind === "word" ? 0 : 1
        if (ka !== kb)
            return ka - kb
        var ca = close(a) ? 0 : 1
        var cb = close(b) ? 0 : 1
        if (ca !== cb)
            return ca - cb
        if (wantTrans) {
            var ta = a.trans ? 0 : 1
            var tb = b.trans ? 0 : 1
            if (ta !== tb)
                return ta - tb
        }
        return (rank[a.id] === undefined ? 99 : rank[a.id]) - (rank[b.id] === undefined ? 99 : rank[b.id])
    }
    var synced = list.filter(function (r) { return r.kind !== "word" }).sort(better)
    var ref = synced.length > 0 ? synced[0].lines : null
    var usable = []
    for (i = 0; i < list.length; i++) {
        var r = list[i]
        var u = { id: r.id, kind: "synced", duration: r.duration, text: r.text }
        u.trans = r.trans || ""
        if (r.kind === "word" && !wordsOn) {
            u.text = stripWords(r.text)
        } else if (r.kind === "word") {
            var shift = 0
            if (r.trusted === true) {
                // a trusted provider (Boidu, when it is sure of its match) keeps its own timing as
                // it is: it is not moved onto the synced text of another provider, whose lines may
                // be off by a little themselves
            } else if (ref && sameWords(ref, r.lines)) {
                var aligned = alignShift(r.lines, ref)
                if (aligned !== null)
                    shift = aligned
                else {
                    const sameCut = lengthS > 0 && r.duration > 0
                        && Math.abs(r.duration - lengthS) <= 1.5
                    if (!sameCut)
                        continue
                }
            } else {
                // Different wording from the synced reference is fine only when the provider
                // gave a duration that matches the track (a paraphrase of the same cut). With no
                // reference at all keep the old loose check; with no known length, reject.
                const matchingCut = lengthS > 0 && r.duration > 0
                    && Math.abs(r.duration - lengthS) <= 1.5
                if (ref ? !matchingCut : !close(r))
                    continue
            }
            u.kind = "word"
            u.text = shiftLrc(r.text, shift)
            if (u.trans) u.trans = shiftLrc(u.trans, shift)
        }
        usable.push(u)
    }
    if (usable.length === 0)
        return null
    usable.sort(better)
    var pick = usable[0]
    if (preferred && preferred !== "auto")
        for (i = 0; i < usable.length; i++)
            if (usable[i].id === preferred)
                pick = usable[i]
    return { id: pick.id, kind: pick.kind, text: pick.text, trans: pick.trans || "" }
}

// A per-track source pin is strict: if that provider has no usable result, return none.
function chooseTrackLyrics(results, order, lengthS, pinned, preferred, wordsOn, wantTrans, handPicked) {
    if (pinned && pinned !== "auto") {
        var onlyPinned = (results || []).filter(function (r) { return r && r.id === pinned })
        var mine = chooseLyricsWith(onlyPinned, order, lengthS, pinned, wordsOn, wantTrans)
        // A pin chooses the CATALOGUE, not the quality. Apple carries some songs only line by line,
        // and a source that has this song timed one by one is worth more than the pin is: the karaoke
        // timing is the whole point of the widget, a slightly different wording is not.
        //
        // The whole result is taken, not its timing grafted onto the pinned one - its text and its
        // timing belong together, so nothing can land a line out of step. (That is why the sameWords
        // gate that guards grafting elsewhere does not apply: there is nothing being grafted.) What
        // is checked is that it is the same length of song, so a different cut cannot slip in.
        // With "Word by word" off every candidate is line-synced and the pin wins as before - that
        // is the way back to it.
        //
        // ...and none of it applies to a source the listener picked BY HAND in the picker: that is a
        // decision, not a guess, and second-guessing it means the row they clicked does not stick.
        if (mine && wordsOn !== false && mine.kind !== "word" && handPicked !== true) {
            var words = (results || []).filter(function (r) {
                return r && r.kind === "word" && r.id !== mine.id
                    && !(lengthS > 0 && r.duration > 0 && Math.abs(r.duration - lengthS) > 1.5)
            })
            if (words.length > 0) {
                var best = chooseLyricsWith(words, order, lengthS, "", wordsOn, wantTrans)
                if (best && best.kind === "word")
                    return best
            }
        }
        if (!mine) {
            // The pinned source has nothing usable for this track right now (throttled, offline,
            // no match). Fall back to whatever other requested source did answer, keeping the pin
            // remembered for when it works again.
            return chooseLyricsWith(results || [], order, lengthS, preferred, wordsOn, wantTrans)
        }
        return mine
    }
    return chooseLyricsWith(results, order, lengthS, preferred, wordsOn, wantTrans)
}

// The provider to move to when a translation is asked for and the one on screen cannot give
// one: the first of `ids` in the order providers are liked (see `providers` in LyricsService).
function pickTranslationSource(ids, order) {
    var list = ids || []
    for (var i = 0; i < (order || []).length; i++)
        if (list.indexOf(order[i]) >= 0) return order[i]
    return list.length > 0 ? list[0] : ""
}

// ===== seeking to another line: the stack scrolls there =====
// The scroll's progress: an exponential brake with a damped start (the same curve the diamond's
// flights use): the speed builds from 0 over the first quarter, then halves every tenth of the
// way into an exact stop.
function seekEase(u) {
    var x = Math.max(0, Math.min(1, u))
    if (x >= 1) return 1
    var r = Math.min(1, x / 0.25)
    return (1 - Math.pow(2, -10 * x)) / (1 - Math.pow(2, -10)) * r * r * (3 - 2 * r)
}
// How far the stack starts from where it ends (in lines, the sign as the cursor moves) and how
// long the scroll takes (0.56 / 0.65 / 0.74 s for 1 / 2 / 3+ lines). Up to three lines it
// scrolls the whole way. Further than that is the `far` case: first the stack goes soft where it
// is (`pre`, 0.12 s, the clock held on the old spot), then under the blur it is put three lines
// short of the target and scrolls in from there as the blur clears.
function seekPlan(lines) {
    var n = Math.abs(lines)
    var k = Math.min(n, 3)
    var far = n > 3
    return {
        start: (lines < 0 ? -1 : 1) * k,
        dur: Math.min(0.75, 0.47 + 0.09 * k),
        far: far,
        pre: far ? 0.12 : 0
    }
}
// The stack's offset (lines) and the veil (0..1) at `t` seconds into a seek that started `full`
// lines away. During `pre` the stack stands where it was; then it runs from plan.start to 0.
function seekState(plan, full, t) {
    if (t < plan.pre) {
        var a = Math.max(0, Math.min(1, t / plan.pre))
        return { scroll: full, veil: a * a * (3 - 2 * a), done: false }
    }
    var u = Math.max(0, Math.min(1, (t - plan.pre) / plan.dur))
    var v = 0
    if (plan.far) {
        var b = Math.max(0, Math.min(1, u / 0.35))
        v = 1 - b * b * (3 - 2 * b)
    }
    return { scroll: plan.start * (1 - seekEase(u)), veil: v, done: u >= 1 }
}
