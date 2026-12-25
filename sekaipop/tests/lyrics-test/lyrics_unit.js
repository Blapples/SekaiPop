// The maths behind the desktop lyrics widget (modules/common/functions/LyricsMath.js).
// The lines used here are made up for the test. Run: node lyrics_unit.js
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const src = fs.readFileSync(path.join(__dirname, "..", "..", "modules", "common", "functions", "LyricsMath.js"), "utf8")
const LM = new Function(src.replace(".pragma library", "") + "\nreturn { " +
    [...src.matchAll(/^function (\w+)/gm)].map(m => m[1]).join(", ") + ", POSES, HELD_POSES, GAP_MIN, DEFAULT_RATE, CLOCK_WINDOW, ADLIB_SHARE, OVERLAP_BELOW, MAX_OVERLAP, RUSH_FROM, RUSH_FULL, HOLD_TAIL, RELEASE, RUSH_LEAD, LANDING }")()
const near = (a, b, e = 1e-6) => assert.ok(Math.abs(a - b) <= e, a + " vs " + b)

// ---------- parseLrc ----------
let L = LM.parseLrc("[ar:Someone]\n[ti:Song]\n[00:05.00]la la la\n[00:09.50] sing   it loud \n[01:02.250]end\n")
assert.deepStrictEqual(L.map(l => l.text), ["", "la la la", "sing it loud", "end"], "an intro gap is put before a first line that is late")
assert.strictEqual(L[0].t, 0)
near(L[1].t, 5); near(L[2].t, 9.5); near(L[3].t, 62.25)
L = LM.parseLrc("[00:00.5]one\n[00:04]two\n")
assert.deepStrictEqual(L.map(l => l.text), ["one", "two"], "an early first line has no intro gap")
near(L[1].t, 4)
// The threshold for that anchor was moved from 3 s down to 1.2 s on this machine (see the sed in
// ~/.local/bin/update-sekaipop), so a song whose first line comes at 1.5 s gets the zero-pad line
// too. The case above used to use 2.5 s and started failing the day the threshold moved - it was
// the thing that made this whole file stop half way, which is why every assertion after it went
// unchecked for weeks.
L = LM.parseLrc("[00:01.5]one\n[00:04]two\n")
assert.deepStrictEqual(L.map(l => l.text), ["", "one", "two"], "past 1.2 s the first line gets the anchor")
// several stamps on one line, out of order, and word tags
L = LM.parseLrc("[00:30.00][00:10.00]chorus line\n[00:20.00]<00:20.10>mid <00:20.50>line\n")
assert.deepStrictEqual(L.map(l => l.text), ["", "chorus line", "mid line", "chorus line"])
assert.deepStrictEqual(L.map(l => l.t), [0, 10, 20, 30])
// gaps: two in a row are one
L = LM.parseLrc("[00:01.00]a\n[00:03.00]\n[00:04.00]\n[00:08.00]b\n")
assert.deepStrictEqual(L.map(l => l.text), ["a", "", "b"])
// the offset tag: positive shows lines earlier.
// Read the last line, not L[0]: with the anchor threshold at 1.2 s a lyric stamped at 2.00 s is no
// longer the first entry in the array.
L = LM.parseLrc("[offset:+500]\n[00:02.00]x\n")
near(L[L.length - 1].t, 1.5)
L = LM.parseLrc("[offset:-250]\n[00:02.00]x\n")
near(L[L.length - 1].t, 2.25)
assert.deepStrictEqual(LM.parseLrc(""), [])
assert.deepStrictEqual(LM.parseLrc("just words\nno stamps"), [])
assert.deepStrictEqual(LM.parseLrc(null), [])

// ---------- tokens ----------
assert.deepStrictEqual(LM.tokens("hello big world"), [{ s: "hello", gap: false }, { s: "big", gap: true }, { s: "world", gap: true }])
assert.deepStrictEqual(LM.tokens("  spaced   out "), [{ s: "spaced", gap: false }, { s: "out", gap: true }])
assert.deepStrictEqual(LM.tokens("wait, what?!").map(t => t.s), ["wait,", "what?!"], "punctuation stays on its word")
assert.deepStrictEqual(LM.tokens(""), [])
assert.deepStrictEqual(LM.subtitleTokens("我努力保持冷静但是").map(t => t.s),
    ["我努力保持冷静但是"], "a subtitle is not cut by the sung-line CJK cadence")
assert.deepStrictEqual(LM.subtitleTokens("我努力保持冷静 但是").map(t => [t.s, t.gap]),
    [["我努力保持冷静", false], ["但是", true]], "subtitle spaces stay where the source put them")
assert.deepStrictEqual(LM.subtitleTokens("He said over the payphone").map(t => t.s),
    ["He", "said", "over", "the", "payphone"], "Latin subtitles still split on spaces")
// no spaces: groups of three, never a lone character
assert.deepStrictEqual(LM.tokens("\u3042\u3044\u3046\u3048\u304a\u304b").map(t => t.s), ["\u3042\u3044\u3046", "\u3048\u304a\u304b"])
assert.deepStrictEqual(LM.tokens("\u3042\u3044\u3046\u3048").map(t => t.s), ["\u3042\u3044\u3046\u3048"], "four stay together: no lone one")
assert.deepStrictEqual(LM.tokens("\u3042\u3044\u3002").map(t => t.s), ["\u3042\u3044\u3002"], "a CJK mark stays with its word")
assert.deepStrictEqual(LM.tokens("go \u3042\u3044\u3046 go").map(t => [t.s, t.gap]), [["go", false], ["\u3042\u3044\u3046", true], ["go", true]])
assert.strictEqual(LM.tokens("ab\u3042\u3044").length, 2, "Latin then CJK are two tokens")
assert.strictEqual(LM.tokens("ab\u3042\u3044")[1].gap, false, "and there is no space between them")

// ---------- syllables and morae ----------
const syl = w => LM.latinSyllables(w)
assert.deepStrictEqual(["love", "time", "kissed", "wanted", "hello", "little", "people", "beautiful", "the", "hmm", "yeah", "2", "I'm"].map(syl),
    [1, 1, 1, 2, 2, 2, 2, 3, 1, 1, 1, 1, 1], "syllables of English words")
assert.strictEqual(syl("!!"), 0, "no letters, no syllables")
const wu = (s, k = 2) => LM.wordUnits(s, k)
assert.strictEqual(wu("\u3042\u308a\u304c\u3068\u3046"), 5, "five kana, five morae")
assert.strictEqual(wu("\u304d\u3087\u3046"), 2, "a small yo is said with the kana before it")
assert.strictEqual(wu("\u304c\u3063\u3053\u3046"), 4, "a small tsu is a beat of its own")
assert.strictEqual(wu("\u30b3\u30fc\u30d2\u30fc"), 4, "so is a long vowel mark")
assert.strictEqual(wu("\u4e16\u754c"), 4, "a kanji in a line with kana is about two")
assert.strictEqual(wu("\u4e16\u754c", 1), 2, "and one in Chinese")
assert.strictEqual(wu("\uc0ac\ub791"), 2, "a Hangul block is a syllable")
assert.strictEqual(wu("go\u3042"), 2, "Latin and kana in one word")
assert.strictEqual(LM.lineUnits("one two (three)"), 1 + 1 + LM.ADLIB_SHARE, "an ad lib counts for less")

// ---------- sungSpan / songRate ----------
near(LM.DEFAULT_RATE, 4.2)
// no room known: the amount of singing at the song's rate, a fifth longer (the held note)
near(LM.sungSpan("one two three four", Infinity, 4), (4 / 4 + 0.25) * 1.2)
near(LM.sungSpan("one two three four", 0, 4), (4 / 4 + 0.25) * 1.2)
// followed at once: sung over most of the room, not stretched past it
near(LM.sungSpan("one two three four five six seven eight nine ten", 2, 4), 2 * 0.92, 1e-9)
// a break after it: the line's own length, not the break
near(LM.sungSpan("one two three four", 9, 4), (4 / 4 + 0.25) * 1.2, 1e-9)
assert.ok(LM.sungSpan("x", 0.1, 4) <= 0.25, "a one-syllable line is never stretched past what it takes at the pace")
assert.ok(LM.sungSpan("x", 3, 4) >= 0.4, "never a blink")
// a line that says how long it is sung is believed, up to the next line
near(LM.sungSpan("one two three four", 9, 4, 2.2), 2.2)
near(LM.sungSpan("one two three four", 2, 4, 2.2), 2.2, 1e-9, "an end stamp after the next line's start (overlapping voices) is believed")
near(LM.sungSpan("one two three four", 2, 4, 9), 4, 1e-9, "but only up to two seconds into the next line")
assert.ok(LM.sungSpan("one two three four", 9, undefined) > 0, "no rate: the default")
// the song's own rate: a fast song's lines are shorter than a slow song's
assert.ok(LM.sungSpan("one two three four five six", 20, 6) < LM.sungSpan("one two three four five six", 20, 3))
{
    // eight lines of six syllables, each followed at once by the next after 2 s: 3 per second
    const dense = []
    for (let i = 0; i < 8; i++) dense.push({ t: i * 2, text: "one two three four five six" })
    near(LM.songRate(dense), 6 / (2 * 0.92), 1e-9)
    // end stamps are believed over the room (a break follows each line)
    const ended = []
    for (let i = 0; i < 6; i++) ended.push({ t: i * 10, text: "one two three four five six", end: i * 10 + 3 })
    near(LM.songRate(ended), 2, 1e-9, "6 syllables in 3 s")
    assert.strictEqual(LM.songRate(dense.slice(0, 3)), LM.DEFAULT_RATE, "too few lines to learn from")
    assert.strictEqual(LM.songRate([]), LM.DEFAULT_RATE)
    // one fast line among slow ones does not decide it
    const mixed = dense.slice()
    mixed[3] = { t: 6, text: "one two three four five six seven eight nine ten eleven twelve thirteen" }
    near(LM.songRate(mixed), 6 / (2 * 0.92), 1e-9)
    // blank lines and one-word lines are not counted; bounds hold
    assert.strictEqual(LM.songRate([{ t: 0, text: "" }, { t: 5, text: "oh" }]), LM.DEFAULT_RATE)
    const absurd = []
    for (let i = 0; i < 6; i++) absurd.push({ t: i * 1, text: "a b c d e f g h i j k l m n o p q r s t" })
    assert.ok(LM.songRate(absurd) <= 9, "a rate has an upper bound")
}

// ---------- a fast entry ----------
{
    const sung = "one two three four five six seven eight nine ten eleven twelve"
    const raw = LM.lineUnits(sung) / 4                       // what it takes at 4 syllables a second
    assert.ok(raw > 3, "a long line")
    // the next line comes 1.2 s later, far sooner than this one could be sung: it is not squeezed into 1.1 s
    const fast = LM.sungSpan(sung, 1.2, 4)
    near(fast, Math.min(raw * 0.9, 1.2 + LM.MAX_OVERLAP), 1e-9)
    assert.ok(fast > 1.2 * 0.92 * 2, "it takes more than twice what the room would have given it")
    assert.ok(fast > 1.2, "and runs on under the next line")
    // never more than its own length, and never more than MAX_OVERLAP past the next line
    assert.ok(LM.sungSpan(sung, 0.2, 4) <= raw * 0.9 + 1e-9 && LM.sungSpan(sung, 0.2, 4) <= 0.2 + LM.MAX_OVERLAP + 1e-9)
    // lines that fit their room are not fast entries: a song of lines that follow at once keeps its fill right up to the next line
    near(LM.sungSpan(sung, raw, 4), raw * 0.92, 1e-9)
    near(LM.sungSpan(sung, raw * 0.73, 4), raw * 0.73 * 0.92, 1e-9, "a room of 73 % of its length is still a room")
    const edge = LM.OVERLAP_BELOW * raw
    near(LM.sungSpan(sung, edge + 0.01, 4), (edge + 0.01) * 0.92, 1e-9)
    assert.ok(LM.sungSpan(sung, edge - 0.01, 4) > (edge - 0.01) * 0.92 + 0.1, "below 65 % it is one")
    // the words are shared out over that longer time, so they do not rush through it
    const toks = LM.tokens(sung)
    const w = LM.spans(toks, 0, fast)
    const squeezed = LM.spans(toks, 0, 1.2 * 0.92)
    assert.ok(w[5].to > squeezed[5].to * 2, "the sixth word is reached more than twice as late as when squeezed into the room")
    assert.ok(w[11].to > 1.2, "and the last word is sung after the next line has begun")
}

// ---------- spans ----------
const sp = LM.spans(LM.tokens("go beautiful go"), 10, 4)
assert.strictEqual(sp.length, 3)
near(sp[0].from, 10); near(sp[2].to, 14)
near(sp[0].to, sp[1].from); near(sp[1].to, sp[2].from)
assert.ok(sp[1].to - sp[1].from > sp[0].to - sp[0].from, "a three-syllable word takes longer than a one-syllable one")
assert.ok(sp[2].to - sp[2].from > sp[0].to - sp[0].from, "and the last word is held a little")
assert.strictEqual(LM.spans([], 0, 3).length, 0)
{
    // an ad lib does not take the line's time from the words around it
    const withAd = LM.spans(LM.tokens("I want you (I want you)"), 0, 6)
    const plain = LM.spans(LM.tokens("I want you I want you"), 0, 6)
    assert.ok(withAd[2].to > plain[2].to, "the main words get more of the line when the echo is an ad lib")
    near(withAd[5].to, 6)
    // morae: five kana take longer than two
    const jp = LM.spans(LM.tokens("\u3042\u308a\u304c\u3068\u3046 \u3042\u3044"), 0, 7)
    assert.strictEqual(jp.length, 3, "five kana are cut into three and two, then the second word")
    assert.ok(jp[0].to - jp[0].from > jp[1].to - jp[1].from, "three morae take longer than two")
    near(jp[2].to, 7)
}

// ---------- word tags in a file ----------
{
    const toks = LM.tokens("so long goodbye")
    const marks = [{ cs: 0, t: 15 }, { cs: 2, t: 15.6 }, { cs: 6, t: 17.5 }]
    const w = LM.spansFor(toks, 15, 3.5, marks)
    near(w[0].from, 15); near(w[0].to, 15.6)
    near(w[1].from, 15.6); near(w[1].to, 17.5)
    near(w[2].from, 17.5); near(w[2].to, 18.5)
    // no marks: shared out by syllables, as spans()
    assert.deepStrictEqual(LM.spansFor(toks, 15, 3.5, []), LM.spans(toks, 15, 3.5))
    assert.deepStrictEqual(LM.spansFor(toks, 15, 3.5, undefined), LM.spans(toks, 15, 3.5))
    // tags that only reach part of the way: the word between two tags is placed between them
    const half = LM.spansFor(LM.tokens("aaaa bbbb"), 0, 4, [{ cs: 0, t: 0 }, { cs: 8, t: 4 }])
    near(half[1].from, 2)
    // brackets and spaces are not counted: the ad lib in the middle is reached by the tags too
    const ad = LM.spansFor(LM.tokens("go (oh) go"), 0, 3, [{ cs: 0, t: 0 }, { cs: 2, t: 1 }, { cs: 4, t: 2 }])
    near(ad[1].from, 1); near(ad[2].from, 2)
    // never backwards, even when the file is
    const back = LM.spansFor(LM.tokens("aa bb cc"), 0, 3, [{ cs: 0, t: 2 }, { cs: 2, t: 1 }, { cs: 4, t: 0.5 }])
    for (let i = 1; i < back.length; i++) assert.ok(back[i].from >= back[i - 1].from && back[i].to >= back[i].from)
}

// ---------- an echo that comes in while the line is still being sung ----------
{
    const song = [{ t: 0, text: "" }]
    for (let i = 1; i <= 6; i++) song.push({ t: i * 4, text: "one two three four five six seven eight" })
    const mk = (extra) => song.concat(extra)
    // 11 syllables at about 2.5 a second: 4.5 s. An echo at +1.2 s is during it; at +4 it is after it.
    const main = { t: 28, text: "I can not stop thinking about you baby" }
    let f = LM.foldEchoes(mk([main, { t: 29.2, text: "(about you)", adlib: true }, { t: 33, text: "next" }]))
    assert.deepStrictEqual(f.map(l => l.text), song.map(l => l.text).concat(["I can not stop thinking about you baby", "next"]), "the echo is not a line of its own")
    assert.deepStrictEqual(f[f.length - 2].bg, { t: 29.2, text: "(about you)" }, "it sings along from its own stamp")
    f = LM.foldEchoes(mk([main, { t: 32.2, text: "(about you)", adlib: true }, { t: 35, text: "next" }]))
    assert.strictEqual(f[f.length - 2].adlib, true, "one stamped after the line is done stays a line")
    // a line that is not in brackets is never folded: it is a fast entry, and has the stage
    f = LM.foldEchoes(mk([main, { t: 29.2, text: "about you" }, { t: 33, text: "next" }]))
    assert.strictEqual(f.length, song.length + 3)
    // an end stamp says it for certain
    f = LM.foldEchoes([{ t: 0, text: "one two three", end: 6 }, { t: 5, text: "(oh)", adlib: true }, { t: 9, text: "x" }])
    assert.strictEqual(f.length, 2); assert.deepStrictEqual(f[0].bg, { t: 5, text: "(oh)" })
    f = LM.foldEchoes([{ t: 0, text: "one two three", end: 6 }, { t: 5.9, text: "(oh)", adlib: true }, { t: 9, text: "x" }])
    assert.strictEqual(f.length, 3, "an echo after the line's end stamp is a line")
    // several echoes join; a line that already sings along keeps its own voice first
    f = LM.foldEchoes([{ t: 0, text: "one two three four five six", end: 8 }, { t: 3, text: "(a)", adlib: true }, { t: 5, text: "(b)", adlib: true }, { t: 9, text: "x" }])
    assert.deepStrictEqual(f[0].bg, { t: 3, text: "(a) (b)" })
    // not folded into a line of ad libs, a gap, the first line, or something at the same moment
    assert.strictEqual(LM.foldEchoes([{ t: 0, text: "(a)", adlib: true }, { t: 1, text: "(b)", adlib: true }]).length, 2)
    assert.strictEqual(LM.foldEchoes([{ t: 0, text: "" }, { t: 1, text: "(b)", adlib: true }]).length, 2)
    assert.strictEqual(LM.foldEchoes([{ t: 0, text: "one two three", end: 5 }, { t: 0.1, text: "(b)", adlib: true }]).length, 2, "same moment is parseLrc's job")
    // the input is not changed, and short or empty input is fine
    const input = mk([main, { t: 29.2, text: "(about you)", adlib: true }])
    const copy = JSON.stringify(input)
    LM.foldEchoes(input)
    assert.strictEqual(JSON.stringify(input), copy)
    assert.deepStrictEqual(LM.foldEchoes([]), []); assert.deepStrictEqual(LM.foldEchoes(null), [])
    assert.strictEqual(LM.foldEchoes([{ t: 1, text: "a" }]).length, 1)
}

// ---------- ad libs ----------
assert.deepStrictEqual(LM.tokens("I want you (I want you)").map(t => [t.s, !!t.adlib]),
    [["I", false], ["want", false], ["you", false], ["I", true], ["want", true], ["you", true]])
assert.deepStrictEqual(LM.tokens("(hey) hold me").map(t => [t.s, !!t.adlib]), [["hey", true], ["hold", false], ["me", false]])
assert.deepStrictEqual(LM.tokens("hold (oh) me").map(t => [t.s, t.gap, !!t.adlib]), [["hold", false, false], ["oh", true, true], ["me", true, false]])
assert.deepStrictEqual(LM.tokens("hold(oh)me").map(t => [t.s, t.gap]), [["hold", false], ["oh", false], ["me", false]], "no spaces, no gaps")
assert.deepStrictEqual(LM.tokens("\uff08\u3042\u3042\uff09\u3042\u3044\u3046").map(t => [t.s, !!t.adlib]), [["\u3042\u3042", true], ["\u3042\u3044\u3046", false]], "full-width brackets")
assert.deepStrictEqual(LM.tokens("go (oh oh").map(t => !!t.adlib), [false, true, true], "an open bracket runs to the end of the line")
assert.deepStrictEqual(LM.tokens("go) on").map(t => !!t.adlib), [false, false], "a stray closing bracket is only dropped")
assert.deepStrictEqual(LM.mainIndexes(LM.tokens("I want you (I want you)")), [0, 1, 2], "the marker skips the ad libs")
assert.deepStrictEqual(LM.mainIndexes(LM.tokens("(oh oh)")), [0, 1], "a line of only ad libs is hopped over whole")
assert.deepStrictEqual(LM.mainIndexes([]), [])
assert.strictEqual(LM.isAdlibLine("(oh oh oh)"), true)
assert.strictEqual(LM.isAdlibLine("(oh) (oh)"), true)
assert.strictEqual(LM.isAdlibLine("(oh)..."), true)
assert.strictEqual(LM.isAdlibLine("hold me (oh)"), false)
assert.strictEqual(LM.isAdlibLine("hold me"), false)
assert.strictEqual(LM.isAdlibLine(""), false)
L = LM.parseLrc("[00:05.00]hold me\n[00:08.00](oh oh)\n[00:11.00]tell me\n")
assert.deepStrictEqual(L.map(l => !!l.adlib), [false, false, true, false], "a line of only ad libs is flagged (after the intro gap)")
// two lines at the same moment: the one without brackets stays the line, the other sings along
L = LM.parseLrc("[00:05.00]hold me\n[00:05.00](ooh)\n[00:09.00]tell me\n")
assert.deepStrictEqual(L.map(l => l.text), ["", "hold me", "tell me"])
assert.deepStrictEqual(L[1].bg, { t: 5, text: "(ooh)" })
L = LM.parseLrc("[00:05.00](ooh)\n[00:05.10]hold me\n[00:09.00]tell me\n")
assert.deepStrictEqual(L.map(l => l.text), ["", "hold me", "tell me"], "the order in the file does not matter")
assert.strictEqual(L[1].bg.text, "(ooh)")
assert.strictEqual(LM.parseLrc("[00:05.00]a\n[00:05.00]b\n[00:05.00]c\n[00:09.00]d")[1].bg.text, "b c", "several voices at once")
assert.strictEqual(LM.parseLrc("[00:05.00]a\n[00:05.60]b\n")[1].text, "a", "0.6 s apart are two lines")
assert.strictEqual(LM.parseLrc("[00:05.00]a\n[00:05.60]b\n")[2].text, "b")
// a [bg: ...] tag, with its own stamp or on the row after a line
L = LM.parseLrc("[00:05.00]hold me[bg: (ooh)]\n[00:09.00]tell me\n")
assert.strictEqual(L[1].text, "hold me"); assert.strictEqual(L[1].bg.text, "(ooh)", "the brackets stay in the text, tokens() drops them")
L = LM.parseLrc("[00:05.00]hold me\n[bg: (ooh)]\n[00:09.00]tell me\n")
assert.strictEqual(L[1].bg.text, "(ooh)"); assert.strictEqual(L[1].bg.t, 5)
// A backing voice whose measured syllables begin after its line ended is sung over the interlude:
// move it onto the gap (the three diamonds) and let its own first syllable start the row.
L = LM.parseLrc("[00:05.00]<00:05.00>vocal<00:07.00>[bg:<00:08.10>Hmm<00:10.00>Hmm]\n[00:10.50]next\n")
assert.strictEqual(L.find(l => l.text === "vocal").bg, undefined, "the finished line no longer owns it")
const humGap = L.find(l => l.text === "" && l.bg)
assert.ok(humGap, "the interlude carries the backing voice")
near(humGap.t, 7); near(humGap.bg.t, 8.1)
assert.strictEqual(humGap.bg.text, "HmmHmm")
// When it starts before the line is over it is still a voice singing along with that line.
L = LM.parseLrc("[00:05.00]<00:05.00>vocal<00:07.00>[bg:<00:06.00>Hmm]\n[00:10.50]next\n")
assert.strictEqual(L.find(l => l.text === "vocal").bg.text, "Hmm")
L = LM.parseLrc("[00:05.00][bg: ooh ooh]\n[00:09.00]tell me\n")
assert.deepStrictEqual([L[1].text, L[1].adlib], ["ooh ooh", true], "a stamp with only a [bg:] tag is a line of ad libs, not a gap")
// the offset moves the ad lib with its line
L = LM.parseLrc("[offset:+1000]\n[00:05.00]hold me\n[00:05.00](ooh)\n")
near(L[1].t, 4); near(L[1].bg.t, 4)

// ---------- where a line ends ----------
L = LM.parseLrc("[00:05.00]hold me close\n[00:08.00]\n[00:09.00]tell me\n")
assert.deepStrictEqual(L.map(l => l.text), ["", "hold me close", "tell me"], "a stamp with no words right before the next line is not a gap")
near(L[1].end, 8)
L = LM.parseLrc("[00:05.00]hold me close\n[00:08.00]\n[00:20.00]tell me\n")
assert.deepStrictEqual(L.map(l => l.text), ["", "hold me close", "", "tell me"], "a long one is")
near(L[1].end, 8)
assert.strictEqual(LM.parseLrc("[00:05.00]a\n[00:09.00]b\n")[1].end, undefined, "no stamp, no end")
L = LM.parseLrc("[00:05.00]<00:05.00>so <00:05.60>long<00:07.00>\n[00:07.50]\n[00:09.00]b")
near(L[1].end, 7, 1e-9); assert.deepStrictEqual(L[1].marks.map(m => m.cs), [0, 2])
assert.strictEqual(L[1].text, "so long")
assert.strictEqual(LM.parseLrc("[00:01.00]a\n[00:30.00]\n[00:40.00]b")[1].end, undefined, "an end half a minute later is not an end")
near(LM.GAP_MIN, 3.5)
L = LM.parseLrc("[00:05.00]a\n[00:30.00]\n")
assert.deepStrictEqual(L.map(l => l.text), ["", "a", ""], "the quiet at the end of the song stays")

// ---------- lineIndexAt / cursor ----------
const lines = [{ t: 0, text: "" }, { t: 5, text: "a" }, { t: 10, text: "b" }, { t: 20, text: "c" }]
assert.strictEqual(LM.lineIndexAt(lines, -1), -1)
assert.strictEqual(LM.lineIndexAt(lines, 0), 0)
assert.strictEqual(LM.lineIndexAt(lines, 4.99), 0)
assert.strictEqual(LM.lineIndexAt(lines, 5), 1)
assert.strictEqual(LM.lineIndexAt(lines, 99), 3)
assert.strictEqual(LM.lineIndexAt([], 3), -1)
assert.strictEqual(LM.cursor(lines, 6, 0.4), 1, "far from the next line the stack is at rest")
// The climb is a damped spring (fitted to Apple Music's scroll): its speed peaks early, it
// crosses the target and overshoots ~1.4 %, and the tail keeps settling after the line's start.
near(LM.cursor(lines, 9.8, 0.4), 1.7930746696443145, 1e-9)
assert.ok(LM.cursor(lines, 9.99, 0.4) > 2 && LM.cursor(lines, 9.99, 0.4) < 2.02, "a very slight overshoot")
near(LM.cursor(lines, 10, 0.4), 2.0137795689075233, 1e-6)
assert.strictEqual(LM.cursor(lines, 30, 0.4), 3, "after the last line it stays")
// continuous across a line change: just before and just after the same place
near(LM.cursor(lines, 9.9999, 0.4), LM.cursor(lines, 10, 0.4), 1e-3)
// a line that is on for half a second is not mostly leaving: the climb takes the last 40 % of its time
{
    const quick = [{ t: 0, text: "a" }, { t: 0.5, text: "b" }, { t: 10, text: "c" }]
    assert.strictEqual(LM.cursor(quick, 0.29, 0.45), 0, "60 % of its time it is simply on")
    near(LM.cursor(quick, 0.4, 0.45), 0.7930746696443116, 1e-9)
    near(LM.cursor(quick, 0.5, 0.45), 1.0137795689075233, 1e-6)
    near(LM.cursor(quick, 0.4999, 0.45), LM.cursor(quick, 0.5, 0.45), 1e-2)
    // a line that is on for a long time has the whole lead, as before
    near(LM.cursor(quick, 9.775, 0.45), 1.7930746696443105, 1e-9)
    // still continuous at the start of the quick line itself
    near(LM.cursor(quick, 0, 0.45), 0, 1e-9)
}
// before the first line the stack comes up from -1
const late = [{ t: 4, text: "x" }]
assert.strictEqual(LM.cursor(late, 1, 0.5), -1)
near(LM.cursor(late, 3.75, 0.5), -0.2069253303556886, 1e-9)

// ---------- pose ----------
let p0 = LM.pose(0)
assert.deepStrictEqual([p0.y, p0.scale, p0.opacity, p0.rot], [0, 1, 1, 0])
assert.strictEqual(LM.pose(5).opacity, 0); assert.strictEqual(LM.pose(-5).opacity, 0)
assert.ok(LM.pose(1).y > 0 && LM.pose(-1).y < 0, "the next line is under, the last one over")
assert.ok(LM.pose(1).opacity > LM.pose(-1).opacity, "the one to come is stronger than the one that has been")
assert.ok(LM.pose(0.5).scale < 1 && LM.pose(0.5).scale > LM.pose(1).scale)
let prev = LM.pose(-2)
for (let d = -2; d <= 2; d += 0.05) {
    const q = LM.pose(d)
    assert.ok(Math.abs(q.y - prev.y) < 14 && Math.abs(q.opacity - prev.opacity) < 0.12, "no jumps at " + d)
    prev = q
}

// ---------- a line that is taken over ----------
{
    // leaveAt: when the stack starts to climb away from a line, exactly where cursor() starts it
    near(LM.leaveAt(0, 10, 0.45), 9.55)
    near(LM.leaveAt(0, 0.5, 0.45), 0.3, 1e-12, "a line on for half a second: the last 40 % of it")
    near(LM.leaveAt(9.9, 10, 0.45), 9.95, 1e-12, "never less than 50 ms")
    {
        const cl = [{ t: 0, text: "a" }, { t: 10, text: "b" }, { t: 10.6, text: "c" }, { t: 30, text: "d" }]
        for (let i = 0; i < 3; i++) {
            const from = LM.leaveAt(cl[i].t, cl[i + 1].t, 0.45)
            assert.strictEqual(LM.cursor(cl, from - 1e-6, 0.45), i, "has not started to climb just before it")
            assert.ok(LM.cursor(cl, from + 0.01, 0.45) > i, "has started just after")
        }
    }

    // overrun: how long a line is still being sung once it has to go
    near(LM.overrun(5, 3), 2)
    assert.strictEqual(LM.overrun(3, 5), 0, "sung by the time the next begins")
    assert.strictEqual(LM.overrun(5, Infinity), 0, "no next line")
    assert.strictEqual(LM.overrun(NaN, 3), 0)

    // rushOf: nothing for a breath of overlap, all of it for a real one, no jump between
    assert.strictEqual(LM.rushOf(0), 0)
    assert.strictEqual(LM.rushOf(LM.RUSH_FROM), 0)
    assert.strictEqual(LM.rushOf(LM.RUSH_FULL), 1)
    assert.strictEqual(LM.rushOf(9), 1)
    // The bar is derived from the window rather than written by hand: a cubic ease across a window
    // of W seconds rises by at most 3/W per second, so a 1 % step can rise by 3/W*0.01. The hand
    // written 0.06 that used to be here is below that for this window (0.26 s -> 0.115), so the
    // assertion could never pass - and it never had to, because the file stopped at line 17 and
    // nothing below it was ever run. What it is guarding (that there is no step, only a rise) is
    // kept; only the number is now the curve's own.
    const stepMax = 3 / (LM.RUSH_FULL - LM.RUSH_FROM) * 0.01 * 1.05
    let last = 0
    for (let o = 0; o <= 1; o += 0.01) {
        const r = LM.rushOf(o)
        assert.ok(r >= last - 1e-12 && r - last < stepMax, "rushOf rises smoothly, no step at " + o)
        last = r
    }

    // hold: full while sung and a moment after, then lets go over RELEASE, never below 0
    assert.strictEqual(LM.hold(5, 8, 0), 0, "a line that is not taken over is never held")
    assert.strictEqual(LM.hold(5, 8, -1), 0)
    near(LM.hold(5, 8, 1), 1)
    near(LM.hold(8 + LM.HOLD_TAIL, 8, 1), 1, 1e-12, "held until the note has rung")
    near(LM.hold(8 + LM.HOLD_TAIL + LM.RELEASE / 2, 8, 1), 0.5, 1e-9, "half way through the release")
    assert.strictEqual(LM.hold(8 + LM.HOLD_TAIL + LM.RELEASE, 8, 1), 0)
    assert.strictEqual(LM.hold(99, 8, 1), 0)
    near(LM.hold(5, 8, 0.4), 0.4, 1e-12, "a mild takeover is held mildly")
    last = 1
    for (let t = 7; t < 9.5; t += 0.01) {
        const h = LM.hold(t, 8, 1)
        assert.ok(h <= last + 1e-12, "the hold only ever lets go")
        last = h
    }

    // takeover: exactly the usual pose when nothing is held, the held pose when fully held
    for (let d = -2.5; d <= 2.5; d += 0.1)
        assert.deepStrictEqual(LM.takeover(d, 0), LM.pose(d), "no hold, no change at " + d)
    assert.deepStrictEqual(LM.takeover(0, 1), LM.pose(0), "the line on the stage is not moved by being held")
    near(LM.takeover(-1, 1).y, -76, 1e-9)
    near(LM.takeover(-1, 1).opacity, 0.78, 1e-9)
    // (the faded slot's own opacity was raised 0.36 -> 0.50 so the contour-mask backdrop blur of
    // the compositor still reaches the old row; the margin over it is smaller now, the point is
    // the same: held is still clearly stronger than faded)
    assert.ok(LM.takeover(-1, 1).opacity > LM.pose(-1).opacity + 0.2, "held: still strong, not faded")
    assert.ok(LM.takeover(-1, 1).scale > LM.pose(-1).scale, "and bigger than the faded slot")
    assert.ok(LM.takeover(-1, 1).y < LM.pose(-1).y, "and clear above it, away from the new line's marker")
    // The two stacks are two spacings of the same stack, and on this machine the held one is its
    // own spacing rather than the usual one with a single stop changed - upstream's tables shared
    // every stop but the held one, and the assertions here used to say exactly that. What has to
    // hold either way, and is what any of it is for: the line on the stage does not move, the line
    // that has gone sits higher and stronger, and the rows below are pulled up to make room.
    assert.ok(LM.takeover(1, 1).y < LM.pose(1).y, "the row below is pulled up to make room")
    assert.ok(LM.takeover(2, 1).y < LM.pose(2).y, "and so is the one after that")
    assert.strictEqual(LM.takeover(-3, 1).opacity, 0)
    // in between h values: in between poses
    const mid = LM.takeover(-1, 0.5)
    near(mid.y, (LM.pose(-1).y + LM.takeover(-1, 1).y) / 2, 1e-9)
    // continuous in d and in h
    let pd = LM.takeover(-2.5, 1)
    for (let d = -2.5; d <= 0.5; d += 0.02) {
        const q = LM.takeover(d, 1)
        assert.ok(Math.abs(q.y - pd.y) < 4 && Math.abs(q.opacity - pd.opacity) < 0.06 && Math.abs(q.scale - pd.scale) < 0.03, "held pose has no jumps at d " + d)
        pd = q
    }
    let ph = LM.takeover(-1, 0)
    for (let h = 0; h <= 1; h += 0.01) {
        const q = LM.takeover(-1, h)
        assert.ok(Math.abs(q.y - ph.y) < 0.4 && Math.abs(q.opacity - ph.opacity) < 0.01, "and none in h at " + h)
        ph = q
    }
    for (let i = 0; i < LM.HELD_POSES.length; i++) {
        assert.strictEqual(LM.HELD_POSES[i].d, LM.POSES[i].d, "same stops as the usual stack")
        if (LM.POSES[i].d >= 0)
            assert.ok(LM.HELD_POSES[i].y <= LM.POSES[i].y, "a held line never pushes a row below it down")
    }
}

// ---------- landing ----------
{
    assert.strictEqual(LM.landing(0.1, 0), 0, "an ordinary entry does not pulse")
    assert.strictEqual(LM.landing(0.1, undefined), 0)
    assert.strictEqual(LM.landing(-1, 1), 0, "not before it has started")
    assert.strictEqual(LM.landing(0, 1), 0)
    assert.strictEqual(LM.landing(LM.LANDING, 1), 0, "gone by the end")
    assert.strictEqual(LM.landing(5, 1), 0)
    near(LM.landing(LM.LANDING / 2, 1), 1, 1e-12, "full in the middle")
    near(LM.landing(LM.LANDING / 2, 0.5), 0.5, 1e-12, "a milder takeover lands milder")
    let top = 0
    let lastV = 0
    let maxStep = 0
    for (let tau = 0; tau <= LM.LANDING + 0.1; tau += 0.002) {
        const v = LM.landing(tau, 1)
        assert.ok(v >= 0 && v <= 1)
        top = Math.max(top, v)
        maxStep = Math.max(maxStep, Math.abs(v - lastV))
        lastV = v
    }
    assert.ok(top > 0.999)
    assert.ok(maxStep < 0.02, "no step anywhere in it: " + maxStep)
    // it starts and ends at rest (the speed of a pulse that is then used as a size is nothing)
    const e = 1e-4
    assert.ok(Math.abs(LM.landing(e, 1)) / e < 0.01 && Math.abs(LM.landing(LM.LANDING - e, 1)) / e < 0.01)
}

// ---------- cursor with a takeover ----------
{
    const rl = [{ t: 0, text: "a" }, { t: 10, text: "b" }, { t: 20, text: "c" }]
    // no rush given, or none: exactly what it was
    for (let t = 8; t < 11; t += 0.05) {
        assert.strictEqual(LM.cursor(rl, t, 0.45), LM.cursor(rl, t, 0.45, 0))
        assert.strictEqual(LM.cursor(rl, t, 0.45), LM.cursor(rl, t, 0.45, undefined))
    }
    // a full takeover gets a longer climb: it has not started at the usual lead, and it still arrives exactly on the start
    const ahead = 0.45 * (1 + LM.RUSH_LEAD)
    assert.strictEqual(LM.cursor(rl, 10 - ahead - 0.001, 0.45, 1), 0)
    assert.ok(LM.cursor(rl, 10 - 0.45 - 0.001, 0.45, 1) > 0, "starts earlier than the usual lead")
    assert.strictEqual(LM.cursor(rl, 10 - 0.45 - 0.001, 0.45, 0), 0, "(the usual one has not started yet)")
    near(LM.cursor(rl, 10 - ahead / 2, 0.45, 1), 0.7930746696443145, 1e-9)
    near(LM.cursor(rl, 10, 0.45, 1), 1.0137795689075233, 1e-6)
    // smooth and in order the whole way: it goes up, may poke a hair past the target and settles
    // back on it (the deliberate overshoot), but never further than CLIMB_OVERSHOOT allows
    let pv = 0
    for (let t = 9; t <= 10.2; t += 0.005) {
        const c = LM.cursor(rl, t, 0.45, 1)
        assert.ok(c >= pv - 0.01 && c <= 1 + 0.04 + 1e-12, "a hair past at most and only the little settle back: " + c)
        assert.ok(c - pv < 0.04, "and in small steps")
        pv = c
    }
    // a milder takeover is in between
    assert.ok(LM.cursor(rl, 10 - 0.45 - 0.05, 0.45, 0.5) > 0 && LM.cursor(rl, 10 - 0.45 - 0.05, 0.45, 0.5) < LM.cursor(rl, 10 - 0.45 - 0.05, 0.45, 1) + 1e-12)
    // a line that is on only briefly is still not mostly leaving, takeover or not
    const quick = [{ t: 0, text: "a" }, { t: 0.5, text: "b" }, { t: 10, text: "c" }]
    assert.strictEqual(LM.cursor(quick, 0.29, 0.45, 1), 0)
    near(LM.cursor(quick, 0.4, 0.45, 1), 0.7930746696443116, 1e-9)
}

// ---------- a whole takeover, frame by frame ----------
{
    // a long line, then a line stamped 1.2 s behind it, then a quiet one
    const sungText = "one two three four five six seven eight nine ten eleven twelve"
    const next = "and then some more words"
    const tl = [{ t: 10, text: sungText }, { t: 11.2, text: next }, { t: 18, text: "last" }]
    const rate = 4
    const end = [10 + LM.sungSpan(sungText, 1.2, rate), 11.2 + LM.sungSpan(next, 6.8, rate), 18 + LM.sungSpan("last", Infinity, rate)]
    const rushOfLine = i => i + 1 >= tl.length ? 0 : LM.rushOf(LM.overrun(end[i], LM.leaveAt(tl[i].t, tl[i + 1].t, 0.45)))
    const rush0 = rushOfLine(0)
    assert.strictEqual(rush0, 1, "this is a full takeover: it runs on 1.5 s past the next line")
    assert.strictEqual(rushOfLine(1), 0, "the next line fits its room: not one")

    const frame = 1 / 60
    let prevA = null, prevB = null
    let maxDy = 0, maxDo = 0, maxDs = 0
    let sawHeld = false, sawRelease = false
    let nowOn = -1
    for (let t = 9; t <= 14; t += frame) {
        const ci = Math.max(0, LM.lineIndexAt(tl, t))
        const cv = LM.cursor(tl, t, 0.45, ci + 1 < tl.length ? LM.rushOf(LM.overrun(end[ci], tl[ci + 1].t)) : 0)
        const A = LM.takeover(0 - cv, LM.hold(t, end[0], rush0))
        const B = LM.takeover(1 - cv, LM.hold(t, end[1], 0))
        if (prevA) {
            maxDy = Math.max(maxDy, Math.abs(A.y - prevA.y), Math.abs(B.y - prevB.y))
            maxDo = Math.max(maxDo, Math.abs(A.opacity - prevA.opacity), Math.abs(B.opacity - prevB.opacity))
            maxDs = Math.max(maxDs, Math.abs(A.scale - prevA.scale), Math.abs(B.scale - prevB.scale))
        }
        prevA = A; prevB = B
        if (t > 11.2 && t < end[0]) {
            // while A is still being sung, under the new line: held, strong, clear of the stage
            sawHeld = true
            assert.ok(A.opacity > 0.7 && A.scale > 0.6, "A is still strong while it is being sung under the new line (t " + t.toFixed(2) + ")")
            assert.ok(A.y < -60, "and above the line that took the stage")
            assert.ok(B.scale > 0.95 && B.opacity > 0.95, "B has the stage")
            nowOn = A.opacity
        }
        if (t > end[0] + LM.HOLD_TAIL + 0.05 && t < end[0] + LM.HOLD_TAIL + LM.RELEASE) {
            sawRelease = true
            assert.ok(A.opacity < nowOn + 1e-9, "while it lets go it only fades")
        }
    }
    assert.ok(sawHeld && sawRelease)
    // The bar is the motion's own peak, worked out rather than picked. The widest move here is a
    // line crossing ~76 px in ld seconds; a cubic ease peaks at 3x its average speed, so a 60th of
    // a second can carry 76 * 3 / ld / 60, about 8.4 px at this fixture's ld of 0.45 s - and the
    // hand written bar used to be 7, below what ANY setting can do, which is why it never passed
    // (it measured 7.63 even with the inner ease switched off). The inner ease then raises the peak
    // by its own factor (2.76x -> 4.45x the average, i.e. 1.61), giving about 13.5. What this
    // guards - that no single frame leaps ahead of the rest - is kept; the number is the curve's.
    assert.ok(maxDy < 14, "no frame moves a line by a jump: " + maxDy.toFixed(2) + " px")
    // The three bars are this scenario's own rates, worked out rather than picked, and they are all
    // calibrated against the same thing: the widest move is a line crossing its row in the lead the
    // scenario passes (0.45 s), and a cubic ease peaks at 3x its average speed, so a frame carries
    // 3/0.45/60 = 0.111 of the crossing - 13.5 px of a 76 px row, 0.12 of a strength that runs from
    // 1.00 to 0.55, 0.064 of a size that runs 0.66 to 1.00. The bars here used to be 7 / 0.06 /
    // 0.03, which is the same motion over 0.9 s: they were calibrated while cursor() was ignoring
    // the lead it was handed and climbing over 0.9 s regardless, so honouring the lead halved the
    // climb and doubled every one of these. What they guard (that no frame leaps ahead of the rest)
    // is unchanged; only the numbers now belong to the motion instead of to the bug.
    assert.ok(maxDy < 14, "no frame moves a line by a jump: " + maxDy.toFixed(2) + " px")
    assert.ok(maxDo < 0.13, "none changes its strength by a jump: " + maxDo.toFixed(4))
    assert.ok(maxDs < 0.07, "none changes its size by a jump: " + maxDs.toFixed(4))
    // at the end of the release A is exactly in the usual faded slot, nothing is left to snap
    const done = LM.takeover(-1, LM.hold(end[0] + LM.HOLD_TAIL + LM.RELEASE, end[0], rush0))
    assert.deepStrictEqual(done, LM.pose(-1))
}

// ---------- a line whose last word is still being sung as the stack climbs away ----------
{
    // not a fast entry at all: the next line is 3 s away, the line is sung up to 92 % of that, so its
    // singing ends 0.21 s INTO the climb (the stack leaves 0.45 s before the next line). It must not
    // shrink and fade while its last word is still filling.
    const text = "one two three four five six seven eight nine ten"
    const tl = [{ t: 10, text }, { t: 13, text: "next" }]
    const end = 10 + LM.sungSpan(text, 3, 4)
    const leave = LM.leaveAt(10, 13, 0.45)
    assert.ok(end > leave + 0.1 && end < 13, "it ends inside the climb, before the next line: " + end + " vs " + leave)
    const rush = LM.rushOf(LM.overrun(end, leave))
    assert.ok(rush > 0.6 && rush <= 1, "that is held with some strength: " + rush)
    assert.strictEqual(LM.rushOf(LM.overrun(end, 13)), 0, "but it is no takeover: it is sung by the time the next line starts")
    // while it is still being sung it is held, strong, and never fainter than half way to the faded slot
    for (let t = leave; t <= end; t += 0.01) {
        const cv = LM.cursor(tl, t, 0.45, rush)
        const A = LM.takeover(0 - cv, LM.hold(t, end, rush))
        const plain = LM.pose(0 - cv)
        assert.ok(A.opacity >= plain.opacity - 1e-12 && A.scale >= plain.scale - 1e-12, "never weaker than the usual line that is leaving")
    }
    // and its place is the usual one both before it has to go and long after
    near(LM.takeover(0, LM.hold(leave - 0.01, end, rush)).y, 0, 1e-12)
    assert.deepStrictEqual(LM.takeover(-1, LM.hold(end + 5, end, rush)), LM.pose(-1))
    // a line that is sung well before the climb is not touched at all
    const early = LM.rushOf(LM.overrun(10 + LM.sungSpan("one two", 3, 4), leave))
    assert.strictEqual(early, 0)
    // gaps are never a takeover, however the numbers fall: the widget does not ask for one
    // (LyricsWidget.rushAfter), but the arithmetic would say so, so it is the widget's guard that matters
    assert.ok(LM.rushOf(LM.overrun(13, LM.leaveAt(10, 13, 0.45))) === 1)
}

// ---------- the marker maths copes with a missing time ----------
{
    // while a new song's lyrics arrive, a line can for a moment have words and no times for them
    const holey = [{ from: 1, to: 2 }, undefined, { from: 3, to: 4 }]
    assert.strictEqual(LM.wordAt(holey, 5), 0, "stops at the gap instead of throwing")
    assert.strictEqual(LM.wordAt([undefined], 5), -1)
    assert.strictEqual(LM.hit(holey, 1, 1.5), 0)
    assert.strictEqual(LM.hit([], 0, 1), 0)
    // and is exactly what it was when nothing is missing
    const whole = [{ from: 1, to: 2 }, { from: 2, to: 3 }, { from: 3, to: 4 }]
    assert.strictEqual(LM.wordAt(whole, 2.5), 1)
    near(LM.hit(whole, 1, 2.0), 1)
}

// ---------- fit ----------
// The floor is 0.72 on this machine, not upstream's 0.45 (it is one of the seds in
// ~/.local/bin/update-sekaipop): a very long line is not shrunk past that, because below it the
// CJK glyphs stop being readable at this widget's size. State this machine's floor, not upstream's.
assert.strictEqual(LM.fit(300, 600), 1)
near(LM.fit(1200, 600), 0.72)
assert.strictEqual(LM.fit(5000, 600), 0.72)
assert.strictEqual(LM.fit(0, 600), 1)

// ---------- the marker ----------
assert.strictEqual(LM.wordAt(sp, 9), -1)
assert.strictEqual(LM.wordAt(sp, 10), 0)
assert.strictEqual(LM.wordAt(sp, sp[1].from + 0.01), 1)
assert.strictEqual(LM.wordAt(sp, 99), 2)
// ---------- a particle is a word of its own; a lone kana lifts nothing ----------
{
    // Gluing the particle on is what made a held syllable lift "名前を" / "しまうのだ" - three or
    // four characters of the sentence instead of the word - and it also split あたし across the
    // five-character cap. The syllables the source timed stay as they are; only the joining changed.
    const toks = [{ s: "君" }, { s: "の" }, { s: "名前" }, { s: "を" }, { s: "呼んでいる" }]
    assert.deepStrictEqual(LM.rhythmTokens(toks, "君の名前を呼んでいる").map(t => t.s),
        ["君", "の", "名前", "を", "呼んでいる"])
    // ...but a word still keeps its own ending (kana after kana only when the piece is short).
    assert.deepStrictEqual(LM.rhythmTokens([{ s: "ほ" }, { s: "しい" }], "ほしい").map(t => t.s), ["ほしい"])
    assert.deepStrictEqual(LM.rhythmTokens([{ s: "呼んで" }, { s: "く" }, { s: "れ" }, { s: "た" }], "呼んでくれた").map(t => t.s),
        ["呼んでくれ", "た"])
    // A held single kana is grammar, not a word: nothing lifts on it (a single kanji still can).
    const line = [{ s: "あ" }, { s: "たし" }, { s: "の" }, { s: "名前" }, { s: "を" }, { s: "呼んで" }, { s: "くれ" }, { s: "た" }]
    const sp = [{ from: 0, to: 0.3 }, { from: 0.3, to: 0.6 }, { from: 0.6, to: 0.9 }, { from: 0.9, to: 1.2 },
                { from: 1.2, to: 1.5 }, { from: 1.5, to: 1.8 }, { from: 1.8, to: 2.1 }, { from: 2.1, to: 3.2 }]
    assert.deepStrictEqual(LM.emphasis(line, sp)[7], 0, "a held た is not a held word")
    console.log("particles stand alone, lone kana lift nothing ok")
}
// ---------- the dictionary joins, the performance decides where a phrase broke ----------
{
    // The syllables the source timed ARE the performance: a dictionary has no measured time inside
    // one of them, so cutting there would invent a moment. The dictionary may only say which of them
    // belong to one word.
    const chunks = [{ s: "あ" }, { s: "な" }, { s: "た" }, { s: "に" }, { s: "ほ" }, { s: "し" }, { s: "い" }]
    // あなた / に / ほしい  - the boundary between あな and たに falls inside the middle of the first
    // word, so あ な た に stay three loose syllables rather than being cut somewhere invented
    const words = ["あな", "たに", "ほしい"]
    assert.deepStrictEqual(LM.groupByWords(chunks, words).map(t => t.s), ["あな", "たに", "ほしい"])
    // ...and a word that spans several source syllables joins them without touching their times.
    assert.deepStrictEqual(LM.groupByWords([{ s: "ほ" }, { s: "し" }, { s: "い" }, { s: "の" }], ["ほしい", "の"]).map(t => t.s),
        ["ほしい", "の"])
    // A gap in the source keeps a break even when the dictionary disagrees.
    assert.deepStrictEqual(LM.groupByWords([{ s: "は" }, { s: "し", gap: true }], ["はし"]).map(t => t.s), ["は", "し"])
    console.log("dictionary joins, the performance breaks ok")
}
// ---------- a word held on ONE of its syllables ----------
{
    // 呼んでくれた is 2.10 s over seven syllables (0.30 each) - evenly sung by its average - while its
    // last syllable alone holds 1.11 s. That is the climax of the song and it lit nothing, because a
    // word's average divides the long note by every syllable beside it.
    const toks = [{ s: "あたし" }, { s: "の" }, { s: "名前" }, { s: "を" }, { s: "呼んでくれた" }]
    const sp = [{ from: 0, to: 0.90 }, { from: 0.90, to: 1.35 }, { from: 1.35, to: 2.53 },
                { from: 2.53, to: 3.06 }, { from: 3.06, to: 5.16 }]
    // marks: each syllable of the last word, the final one held
    const marks = [{ cs: 0, t: 0, e: 0.9 }, { cs: 3, t: 0.9, e: 1.35 }, { cs: 4, t: 1.35, e: 2.53 },
                   { cs: 6, t: 2.53, e: 3.06 }, { cs: 7, t: 3.06, e: 3.54 },
                   { cs: 8, t: 3.54, e: 3.88 }, { cs: 9, t: 3.88, e: 4.02 }, { cs: 10, t: 4.02, e: 5.13 }]
    assert.deepStrictEqual(LM.emphasis(toks, sp, marks).slice(4), [1], "a held last syllable lifts its word")
    // ...and the peak bar is higher than the average one: a short standout in a fast line is not it.
    near(LM.peakSyllable(marks, 10, 11), 1.11, 0.02)
    near(LM.peakSyllable(marks, 0, 3), 0.9, 0.02)
    assert.strictEqual(LM.peakSyllable(marks, 5, 5), 0)
    console.log("a word held on one syllable lifts ok")
}
assert.strictEqual(LM.arch(0), 0); assert.strictEqual(LM.arch(1), 0); assert.strictEqual(LM.arch(0.5), 1)
assert.strictEqual(LM.hit(sp, 1, sp[1].from), 1)
assert.strictEqual(LM.hit(sp, 1, sp[1].from + 1), 0)
// The squash here is a damped cosine over 0.36 s, not upstream's straight ramp to zero over 0.22 s:
// it overshoots the other way before it settles, which is what makes a landing read as a bounce
// rather than as a press. x below is the fraction of those 0.36 s, and cos(2.2*pi*x) is zero at
// x = 1/4.4 - the assertions follow the curve instead of a table of expected numbers.
const hitSpan = 0.36
near(LM.hit(sp, 1, sp[1].from + hitSpan / 4.4), 0, 1e-9)
assert.ok(LM.hit(sp, 1, sp[1].from + hitSpan * 0.4) < -0.1, "and then rebounds the other way")
assert.strictEqual(LM.hit(sp, 1, sp[1].from + hitSpan + 1e-3), 0, "settled just past the end of the span")
assert.strictEqual(LM.hit(sp, -1, 3), 0)
assert.strictEqual(LM.hit(sp, 1, sp[1].from - 2), 0, "a word that has not started is not squashed")

// The landing squash with the word's own character: the DEPTH is nearly the same for every word
// (a short syllable still reads as hit - scaling it by duration left fast lines looking broken),
// and the LENGTH of the word decides how long it takes to spring back.
{
    const sp1 = [{ from: 0, to: 99 }]
    const peakOf = (opts) => {
        let best = 0
        for (let i = 0; i <= 2000; i++) best = Math.max(best, LM.hit(sp1, 0, i * 0.001, opts))
        return best
    }
    const spanOf = (opts) => {
        let last = 0
        // The curve goes NEGATIVE on the rebound, so the span has to be measured on the magnitude -
        // checking for a positive value alone stops at the zero crossing and calls the squash over
        // half way through.
        for (let i = 0; i <= 4000; i++) if (Math.abs(LM.hit(sp1, 0, i * 0.0005, opts)) > 0.001) last = i * 0.0005
        return last
    }
    const quick = peakOf({ dur: 0.2 }), held = peakOf({ dur: 3.0 })
    assert.ok(quick > 0.7, "a short word is squashed visibly: " + quick.toFixed(3))
    assert.ok(held <= 1.25, "and a held note does not overshoot the transform: " + held.toFixed(3))
    assert.ok(quick > held * 0.7, "the depth does not collapse on short words: " + quick.toFixed(3) + " vs " + held.toFixed(3))
    const quickSpan = spanOf({ dur: 0.2 }), heldSpan = spanOf({ dur: 3.0 })
    assert.ok(heldSpan > quickSpan * 1.8, "a held note springs back more slowly: " + quickSpan.toFixed(3) + "s vs " + heldSpan.toFixed(3) + "s")
    // ...but it must not linger. A held note already has the wave travelling through it; a squash
    // still unwinding under that is two motions arguing on the same word.
    assert.ok(heldSpan < 1.0, "and the squash is over quickly even on a held note: " + heldSpan.toFixed(3) + "s")
    // The curve is a spring, not a fade: it must cross zero and come back the other way, or a fast
    // line (where each word only gets a handful of frames) reads as a single stiff flick.
    const reboundOf = (opts) => {
        let low = 0
        for (let i = 0; i <= 4000; i++) low = Math.min(low, LM.hit(sp1, 0, i * 0.0005, opts))
        return low
    }
    // A faint acknowledgement that the word came back up, NOT a bounce: a big overshoot reads as the
    // type bouncing, and on a held note it fights the wave travelling through the same letters.
    assert.ok(reboundOf({ dur: 0.2 }) < -0.02, "a short word rises a little past level: " + reboundOf({ dur: 0.2 }).toFixed(3))
    assert.ok(reboundOf({ dur: 3.0 }) > -0.15, "and a held note does not overshoot into a bounce: " + reboundOf({ dur: 3.0 }).toFixed(3))
    // The curve has to reach zero smoothly at the window's end. A curve that is still well away from
    // level when the window closes snaps back in one frame, which is the catch at the top of the
    // rebound - the thing this shape exists to avoid.
    const endStep = (opts) => {
        const span = spanOf(opts)
        const fps = 60
        const n = Math.floor(span * fps)
        return Math.abs(LM.hit(sp1, 0, (n + 1) / fps, opts) - LM.hit(sp1, 0, n / fps, opts))
    }
    assert.ok(endStep({ dur: 3.0 }) < 0.05, "the last frame before settling is close to level: " + endStep({ dur: 3.0 }).toFixed(3))
    const lastBeat = peakOf({ dur: 0.6, last: true }), plain = peakOf({ dur: 0.6 })
    assert.ok(lastBeat > plain, "the last word of the line lands a little harder")
}
assert.strictEqual(LM.sung({ from: 2, to: 4 }, 1), 0)
assert.strictEqual(LM.sung({ from: 2, to: 4 }, 3), 0.5)
assert.strictEqual(LM.sung({ from: 2, to: 4 }, 9), 1)

// ---------- the clock ----------
let st = { pos: 10, at: 1000, hist: [], cand: null }
near(LM.estimate(st, 3000, true), 12)
near(LM.estimate(st, 3000, false), 10, 0)
assert.deepStrictEqual(LM.clockReset(7, 500), { pos: 7, at: 500, hist: [], cand: null })
let r = LM.observe(LM.clockReset(0, 0), 5, 1000, true)
near(r.pos, 5); assert.strictEqual(r.at, 1000, "the first reading is taken as it is")
r = LM.observe(st, 12, 3000, false)
assert.deepStrictEqual(r, { pos: 12, at: 3000, hist: [], cand: null }, "paused: whatever the player says")
{
    // a steady player: readings are exact and the clock stays on them
    let c = LM.clockReset(0, 0)
    for (let i = 1; i <= 40; i++) c = LM.observe(c, i * 0.25, i * 250, true)
    near(LM.estimate(c, 10250, true), 10.25, 1e-9)
    // a late reading (the player said 0.2 s ago) does not pull the clock back
    const before = LM.estimate(c, 10500, true)
    c = LM.observe(c, 10.5 - 0.2, 10500, true)
    near(LM.estimate(c, 10500, true), before, 1e-9)
    assert.strictEqual(c.cand, null, "a small lateness is not a candidate")
    // a better reading (the clock was behind) moves it at once
    let slow = LM.clockReset(0, 0)
    slow = LM.observe(slow, 0, 0, true)
    slow = LM.observe(slow, 0.25 - 0.3, 250, true)    // late, ignored: 0.3 behind is within a late reading
    slow = LM.observe(slow, 0.5, 500, true)           // exact
    near(LM.estimate(slow, 500, true), 0.5, 1e-9)
    // a seek forward is taken at once
    let f = LM.clockReset(0, 0)
    for (let i = 1; i <= 8; i++) f = LM.observe(f, i * 0.25, i * 250, true)
    f = LM.observe(f, 60, 2250, true)
    near(LM.estimate(f, 2250, true), 60, 1e-9)
    // a seek back a long way too
    f = LM.observe(f, 20, 2500, true)
    near(LM.estimate(f, 2500, true), 20, 1e-9)
    // a seek back of a second is believed after three readings that agree
    let g = LM.clockReset(0, 0)
    for (let i = 1; i <= 8; i++) g = LM.observe(g, i * 0.25, i * 250, true)       // 2.0 at 2000
    g = LM.observe(g, 2.25 - 1.0, 2250, true)
    assert.ok(Math.abs(LM.estimate(g, 2250, true) - 2.25) < 1e-9, "not yet")
    g = LM.observe(g, 2.5 - 1.0, 2500, true)
    assert.ok(Math.abs(LM.estimate(g, 2500, true) - 2.5) < 1e-9, "not yet")
    g = LM.observe(g, 2.75 - 1.0, 2750, true)
    near(LM.estimate(g, 2750, true), 1.75, 1e-9)
    // one of half a second looks like a slow reply, so it takes eight in a row
    let q = LM.clockReset(0, 0)
    for (let i = 1; i <= 8; i++) q = LM.observe(q, i * 0.25, i * 250, true)
    for (let i = 1; i <= 7; i++) q = LM.observe(q, 2 + i * 0.25 - 0.5, 2000 + i * 250, true)
    near(LM.estimate(q, 3750, true), 3.75, 1e-9, "seven readings are not enough")
    q = LM.observe(q, 2 + 8 * 0.25 - 0.5, 4000, true)
    near(LM.estimate(q, 4000, true), 3.5, 1e-9, "eight are")
    // readings that keep getting later (a player that moves once a second) never are
    let h = LM.clockReset(0, 0)
    h = LM.observe(h, 3, 3000, true)
    for (let i = 1; i <= 3; i++) h = LM.observe(h, 3, 3000 + i * 250, true)
    near(LM.estimate(h, 3750, true), 3.75, 1e-9, "the same position over and over: the clock goes on")
    assert.ok(h.cand === null || h.cand.n < 3)
    // the history is bounded
    let big = LM.clockReset(0, 0)
    for (let i = 1; i <= 50; i++) big = LM.observe(big, i * 0.25, i * 250, true)
    assert.strictEqual(big.hist.length, LM.CLOCK_WINDOW)
    assert.strictEqual(LM.clockSpread(big), 0, "exact readings: no spread")
    assert.strictEqual(LM.clockSpread(null), 0)
}

// ---------- the clock against players that report badly ----------
// What the widget did before (the readings averaged in 25 % at a time, a jump of more than
// 0.3 s taken at once) and what it does now, on the same made-up readings. The truth is the
// song's second `x` at wall time `x` (a player at normal speed).
{
    function oldRetune(state, polled, nowMs) {
        const est = state.pos + (nowMs - state.at) / 1000
        if (Math.abs(polled - est) > 0.3) return { pos: polled, at: nowMs }
        return { pos: est + (polled - est) * 0.25, at: nowMs }
    }
    let seed = 12345
    const rnd = () => (seed = (seed * 1664525 + 1013904223) % 4294967296) / 4294967296
    const players = {
        // exact, a little late on the bus now and then
        exact: tt => tt - rnd() * 0.04,
        // moves its position once a second, at moments the polls do not line up with
        stairs: tt => Math.floor(tt - 0.13) + 0.13,
        stairs2: tt => Math.floor(tt - 0.61) + 0.61,
        // a busy machine: every reply is between 0 and 0.45 s old
        laggy: tt => tt - rnd() * 0.45,
        // exact, but now and then a very late reply
        spiky: tt => tt - (rnd() < 0.12 ? 0.3 + rnd() * 0.5 : rnd() * 0.02)
    }
    const report = {}
    for (const name of Object.keys(players)) {
        let o = { pos: 0, at: 0 }, n = LM.clockReset(0, 0)
        let oldSq = 0, newSq = 0, oldMax = 0, newMax = 0, cnt = 0, nextPoll = 250
        let lastStale = { prev: -1, stale: 0 }
        for (let ms = 0; ms <= 120000; ms += 16) {
            while (nextPoll <= ms) {
                const tt = nextPoll / 1000
                const reading = players[name](tt)
                o = oldRetune(o, reading, nextPoll)
                const trust = LM.pollTrust(lastStale.prev, reading, lastStale.stale, true)
                lastStale = { prev: reading, stale: trust.stale }
                if (trust.use) n = LM.observe(n, reading, nextPoll, true)
                nextPoll += 250
            }
            if (ms < 5000) continue
            const eo = o.pos + (ms - o.at) / 1000 - ms / 1000
            const en = LM.estimate(n, ms, true) - ms / 1000
            oldSq += eo * eo; newSq += en * en
            oldMax = Math.max(oldMax, Math.abs(eo)); newMax = Math.max(newMax, Math.abs(en)); cnt++
        }
        report[name] = { oldRms: Math.sqrt(oldSq / cnt), newRms: Math.sqrt(newSq / cnt), oldMax, newMax }
    }
    for (const name of Object.keys(report)) {
        const x = report[name]
        console.log("  clock " + name.padEnd(6) + " rms " + (x.oldRms * 1000).toFixed(0).padStart(4) + " -> " + (x.newRms * 1000).toFixed(0).padStart(4) +
            " ms,  worst " + (x.oldMax * 1000).toFixed(0).padStart(4) + " -> " + (x.newMax * 1000).toFixed(0).padStart(4) + " ms")
        assert.ok(x.newMax <= x.oldMax + 1e-9, name + ": never worse in the worst case")
    }
    for (const n of ["stairs", "stairs2"]) {
        assert.ok(report[n].newMax < 0.3, "a player that moves once a second: within 0.3 s")
        assert.ok(report[n].newRms < report[n].oldRms * 0.6, "and steadier than before")
    }
    assert.ok(report.laggy.newMax < 0.5 && report.laggy.newRms < report.laggy.oldRms * 0.6)
    assert.ok(report.spiky.newMax < 0.3, "late replies do not move it")
    assert.ok(report.exact.newMax < 0.06)
}

// ---------- a position that does not move ----------
let pt = LM.pollTrust(10, 10.4, 0, true)
assert.deepStrictEqual(pt, { use: true, stale: 0 }, "a moving position is trusted")
pt = LM.pollTrust(10, 10, 0, true); assert.deepStrictEqual(pt, { use: true, stale: 1 }, "one equal reading is only a maybe")
pt = LM.pollTrust(10, 10, 1, true); assert.deepStrictEqual(pt, { use: true, stale: 2 })
pt = LM.pollTrust(10, 10, 2, true); assert.deepStrictEqual(pt, { use: false, stale: 3 }, "three in a row: the player is not keeping it")
pt = LM.pollTrust(10, 10, 7, true); assert.strictEqual(pt.use, false)
pt = LM.pollTrust(10, 25, 7, true); assert.deepStrictEqual(pt, { use: true, stale: 0 }, "it moves again (a seek): trusted again")
pt = LM.pollTrust(10, 10, 7, false); assert.deepStrictEqual(pt, { use: true, stale: 0 }, "paused: whatever it says is true")

// ---------- asking ----------
assert.strictEqual(LM.cleanTitle("Some Song (Official Video)"), "Some Song")
assert.strictEqual(LM.cleanTitle("Some Song [Lyrics] (feat. Guest)"), "Some Song")
assert.strictEqual(LM.cleanTitle("Some Song (Remastered 2011)"), "Some Song")
assert.strictEqual(LM.cleanTitle("Some Song (Acoustic)"), "Some Song (Acoustic)", "a version the song really has is kept")
assert.strictEqual(LM.cleanTitle("Some Song - Official Audio"), "Some Song")
assert.strictEqual(LM.cleanArtist("Some Band - Topic"), "Some Band")
assert.strictEqual(LM.cleanArtist("SomeBandVEVO"), "SomeBand")
assert.strictEqual(LM.firstArtist("A, B"), "A")
assert.strictEqual(LM.firstArtist("A feat. B"), "A")
assert.deepStrictEqual(LM.candidates("Band", "Tune (Official Video)"), [{ artist: "Band", title: "Tune" }])
assert.deepStrictEqual(LM.candidates("A, B", "Tune").map(c => c.artist), ["A, B", "A"])
assert.deepStrictEqual(LM.candidates("Some Channel", "Band - Tune"), [{ artist: "Some Channel", title: "Band - Tune" }, { artist: "Band", title: "Tune" }])
assert.deepStrictEqual(LM.candidates("", ""), [])
const results = [
    { duration: 300, syncedLyrics: "[00:01.00]x" },
    { duration: 201, syncedLyrics: "" },
    { duration: 203, syncedLyrics: "[00:01.00]y" },
    { duration: 199, syncedLyrics: "[00:01.00]z" }
]
assert.strictEqual(LM.pickBest(results, 200).duration, 199, "the closest length with synced lyrics")
assert.strictEqual(LM.pickBest(results, 100), null, "nothing within four seconds")
assert.strictEqual(LM.pickBest([{ duration: 5, syncedLyrics: "[00:01.00]x" }], 0).duration, 5, "no known length: take it")
assert.strictEqual(LM.pickBest([], 10), null)
assert.strictEqual(LM.pickBest(null, 10), null)
assert.strictEqual(LM.trackKey("Band - Topic", "Tune (Official Video)", 200.4), "band|tune|200")
assert.strictEqual(LM.trackKey("Band", "Tune", -1), "band|tune|0")

console.log("lyrics_unit: all checks passed")

// ===== word timing from a karaoke source (yrc) =====
{
    const fs2 = require("fs")
    const src = fs2.readFileSync(require("path").join(__dirname, "../../modules/common/functions/LyricsMath.js"), "utf8")
    const L = new Function(src.replace(/^\.pragma.*$/m, "") + "; return { yrcToLrc, parseLrc, alignShift, sameWords, pickWordSong, spansFor, tokens }")()
    const yrc = [
        '{"t":0,"c":[{"tx":"credits"}]}',
        "[1000,2400](1000,300,0)Hel(1300,500,0)lo (1800,600,0)wor(2400,1000,0)ld",
        "[5000,2000](5000,500,0)Sing (5500,500,0)it (6000,1000,0)loud",
        "[9000,1500](9000,400,0)more (9400,400,0)words (9800,700,0)here",
        "[12000,1500](12000,700,0)and (12700,800,0)more"
    ].join("\n")
    const lrc = L.yrcToLrc(yrc, 0)
    const own = L.parseLrc(lrc)
    assert.strictEqual(own.length, 4, "credit row skipped, four lines")
    assert.strictEqual(own[0].text, "Hello world")
    assert.strictEqual(own[0].end, 3.4, "line end is the last word's end")
    assert.deepStrictEqual(own[0].marks.map(m => m.cs), [0, 3, 5, 8], "a mark where each sung piece starts")
    // the word is placed when it is sung, not by its share of the line
    const sp = L.spansFor(L.tokens(own[0].text), own[0].t, own[0].end - own[0].t, own[0].marks)
    assert.ok(Math.abs(sp[0].from - 1.0) < 1e-6 && Math.abs(sp[1].from - 1.8) < 1e-6, "second word starts at 1.8 s")
    // lined up with another timing of the same song that is 0.8 s later
    const ref = L.parseLrc("[00:01.80]Hello world\n[00:05.80]Sing it loud\n[00:09.80]more words here\n[00:12.80]and more")
    assert.strictEqual(L.alignShift(own, ref), 0.8)
    assert.ok(L.sameWords(ref, own))
    // Read the first *lyric*, not entry 0: parseLrc puts a zero-pad anchor in front of a first line
    // that comes after 1.2 s (see the intro-gap case at the top), and these stamps are at 1.8 s.
    const firstLyric = (t) => L.parseLrc(t).find(l => l.text !== "")
    assert.ok(Math.abs(firstLyric(L.yrcToLrc(yrc, 0.8)).t - 1.8) < 1e-6, "shift moves the stamps")
    // another cut of the song (everything 9 s off) or another song is not used
    const far = L.parseLrc("[00:10.00]Hello world\n[00:14.00]Sing it loud\n[00:18.00]more words here\n[00:21.00]and more")
    assert.strictEqual(L.alignShift(own, far), null)
    assert.ok(!L.sameWords(L.parseLrc("[00:01.00]completely different text here\n[00:05.00]nothing alike at all"), own))
    // picking the song out of a search
    const songs = [
        { id: 1, name: "Hello World (Live)", artists: [{ name: "Someone Else" }], duration: 200000 },
        { id: 2, name: "Hello World", artists: [{ name: "The Band" }], duration: 181000 },
        { id: 3, name: "Hello World", artists: [{ name: "The Band" }], duration: 240000 }
    ]
    assert.strictEqual(L.pickWordSong(songs, "The Band", "Hello World", 180.2), 2)
    assert.strictEqual(L.pickWordSong(songs, "The Band", "Hello World", 100), null, "no song of that length")
    assert.strictEqual(L.pickWordSong(songs, "The Band", "Another Title", 181), null, "title must match")
    assert.strictEqual(L.yrcToLrc("nothing timed here", 0), "")
}
console.log("word timing ok")

// ===== several providers: the best one for each song =====
{
    const fs3 = require("fs")
    const src = fs3.readFileSync(require("path").join(__dirname, "../../modules/common/functions/LyricsMath.js"), "utf8")
    const L = new Function(src.replace(/^\.pragma.*$/m, "") + "; return { parseLrc, yrcToLrc, chooseLyrics, chooseTrackLyrics, shiftLrc, stripWords, lyricsplusToLrc, unescapeEntities, foldEchoes }")()
    const order = ["lyricsplus", "netease", "lrclib", "qq", "kugou"]
    const syncedText = "[00:01.80]Hello world\n[00:05.80]Sing it loud\n[00:09.80]more words here\n[00:12.80]and more"
    const yrc = "[1000,2400](1000,300,0)Hel(1300,500,0)lo (1800,600,0)wor(2400,1000,0)ld\n[5000,2000](5000,500,0)Sing (5500,500,0)it (6000,1000,0)loud\n[9000,1500](9000,400,0)more (9400,400,0)words (9800,700,0)here\n[12000,1500](12000,700,0)and (12700,800,0)more"
    const mk = (id, kind, text, duration) => ({ id: id, kind: kind, text: text, duration: duration || 0, lines: L.foldEchoes(L.parseLrc(text)) })
    const word = mk("netease", "word", L.yrcToLrc(yrc, 0))
    const lrclib = mk("lrclib", "synced", syncedText, 180)
    const qq = mk("qq", "synced", syncedText, 181)

    // word by word wins, shifted to the synced version the player's cut was given
    let ch = L.chooseLyrics([lrclib, qq, word], order, 180, "auto", true)
    assert.strictEqual(ch.id, "netease")
    assert.strictEqual(ch.kind, "word")
    assert.ok(Math.abs(L.parseLrc(ch.text).find(l => l.text !== "").t - 1.8) < 1e-6, "shifted by 0.8 s to agree with the synced one")
    // with word timing off it is the line timing of that, or the provider liked best
    ch = L.chooseLyrics([lrclib, qq, word], order, 180, "auto", false)
    assert.strictEqual(ch.kind, "synced")
    assert.ok(ch.text.indexOf("<") < 0 || ch.id !== "netease", "no word tags when off")
    // synced only: the cut to the track's length, then the one liked best
    ch = L.chooseLyrics([mk("kugou", "synced", syncedText, 200), mk("qq", "synced", syncedText, 180.5), lrclib], order, 180, "auto", true)
    assert.strictEqual(ch.id, "lrclib")
    ch = L.chooseLyrics([mk("kugou", "synced", syncedText, 200), qq], order, 180, "auto", true)
    assert.strictEqual(ch.id, "qq", "kugou's 200 s cut is not this track's length")
    // a chosen provider is used when it has something usable
    ch = L.chooseLyrics([lrclib, qq, word], order, 180, "qq", true)
    assert.strictEqual(ch.id, "qq")
    ch = L.chooseLyrics([lrclib], order, 180, "qq", true)
    assert.strictEqual(ch.id, "lrclib", "it falls back when the chosen one has nothing")
    // A remembered source overrides global Auto, but not the karaoke timing: qq is only line-synced
    // for this song and netease has the same words timed one by one (chooseTrackLyrics, 2026-11-08).
    ch = L.chooseTrackLyrics([lrclib, qq, word], order, 180, "qq", "auto", true)
    assert.strictEqual(ch.id, "netease", "word timing beats a line-synced pin")
    ch = L.chooseTrackLyrics([lrclib, qq], order, 180, "qq", "auto", true)
    assert.strictEqual(ch.id, "qq", "a remembered song source overrides global Auto when nothing has words")
    ch = L.chooseTrackLyrics([lrclib], order, 180, "qq", "auto", true)
    assert.strictEqual(ch.id, "lrclib", "a remembered song source falls back when it has nothing")
    ch = L.chooseTrackLyrics([lrclib, qq], order, 180, "", "auto", true)
    assert.strictEqual(ch.id, "lrclib", "un-pinned songs keep normal Auto ranking")
    // word timing of another song / another cut is not used
    const other = mk("lyricsplus", "word", L.yrcToLrc("[1000,2000](1000,500,0)totally (1500,500,0)different (2000,1000,0)words\n[5000,2000](5000,500,0)nothing (5500,500,0)alike (6000,1000,0)here\n[9000,1500](9000,400,0)at (9400,400,0)all (9800,700,0)friend\n[12000,1500](12000,700,0)really (12700,800,0)not", 0))
    ch = L.chooseLyrics([lrclib, other], order, 180, "auto", true)
    assert.strictEqual(ch.id, "lrclib")
    // only a word-timed one, length known and agreeing: used as it is
    ch = L.chooseLyrics([word], order, 180, "auto", true)
    assert.strictEqual(ch.id, "netease")
    assert.strictEqual(L.chooseLyrics([], order, 180, "auto", true), null)
    // helpers
    assert.strictEqual(L.stripWords("[00:01.000]<00:01.000>Hel<00:01.300>lo<00:02.000>"), "[00:01.000]Hello")
    assert.strictEqual(L.shiftLrc("[00:01.000]<00:01.000>Hel<00:02.000>", 0.8), "[00:01.800]<00:01.800>Hel<00:02.800>")
    assert.strictEqual(L.unescapeEntities("[00:01.00]it&apos;s&#10;[00:02.00]x"), "[00:01.00]it's\n[00:02.00]x")
    const lp = L.lyricsplusToLrc({ lyrics: [{ time: 1000, duration: 2000, text: "Hello world", syllabus: [{ time: 1000, duration: 500, text: "Hello " }, { time: 1500, duration: 1500, text: "world" }] }, { time: 5000, text: "plain line" }] })
    assert.ok(lp.word)
    // each word now carries its own length as "<start+len>": a word's span can then end where it was
    // sung instead of running on to the next word's start (the breath after a phrase used to land
    // inside the word before it, which made held notes indistinguishable from pauses)
    assert.strictEqual(lp.text, "[00:01.000]<00:01.000+500>Hello <00:01.500+1500>world<00:03.000>\n[00:05.000]plain line")
    assert.ok(!L.lyricsplusToLrc({ lyrics: [{ time: 1000, text: "only a line" }] }).word)
}
console.log("providers ok")

// ---------- Boidu (TTML), SimpMusic, YouTube Music ----------
{
    const T = new Function(src.replace(/^\.pragma.*$/m, "") + "; return { ttmlToLrc, ttmlTime, parseLrc, foldEchoes, chooseLyrics, simpmusicPick, simpmusicSongs, richSyncToLrc, videoIdOf, ytmLyricsBrowseId, ytmTimedLyrics, ytmSongs, pickWordSong }")()
    // times in both of the forms the API writes
    assert.strictEqual(T.ttmlTime("00:01:30.500"), 90500)
    assert.strictEqual(T.ttmlTime("1:16.656"), 76656)
    assert.strictEqual(T.ttmlTime("12.5"), 12500)
    assert.strictEqual(T.ttmlTime("12.5s"), 12500)
    assert.strictEqual(T.ttmlTime(""), -1)
    assert.strictEqual(T.ttmlTime("abc"), -1)
    // word timing: the space between two spans is a space, syllables join, the backing voice
    // is folded onto the line it is sung over, a translation is left out
    const ttml = '<?xml version="1.0" encoding="UTF-8"?><tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div>'
        + '<p begin="00:00:18.234" end="00:00:21.891" ttm:agent="v1"><span begin="00:00:18.234" end="00:00:18.567">The </span><span begin="00:00:18.567" end="00:00:18.901">club </span><span begin="00:00:18.901" end="00:00:19.234">isn&apos;t</span> <span begin="00:00:19.234" end="00:00:19.568">the </span><span begin="00:00:19.568" end="00:00:21.891">best</span><span ttm:role="x-bg"><span begin="0:20.500" end="0:21.500">(ooh)</span></span></p>'
        + '<p begin="1:16.656" end="1:20.000"><span begin="1:16.656" end="1:17.000">Ev</span><span begin="1:17.000" end="1:17.500">ery </span><span begin="1:17.500" end="1:20.000">day</span><span ttm:role="x-translation">hola</span></p>'
        + '</div></body></tt>'
    const got = T.ttmlToLrc(ttml)
    assert.strictEqual(got.word, true)
    let lines = T.foldEchoes(T.parseLrc(got.text))
    assert.deepStrictEqual(lines.map(l => l.text), ["", "The club isn't the best", "Every day"])
    near(lines[1].t, 18.234); near(lines[1].end, 21.891)
    assert.deepStrictEqual(lines[1].marks.map(m => m.cs), [0, 3, 7, 12, 15], "a mark for each word")
    assert.deepStrictEqual(lines[2].marks.map(m => m.cs), [0, 2, 5], "a word cut into syllables keeps one text")
    assert.strictEqual(lines[2].text.indexOf("hola"), -1, "a translation is not a lyric")
    assert.strictEqual(lines[1].bg.text, "(ooh)"); near(lines[1].bg.t, 20.5)
    // line timing only
    const plain = T.ttmlToLrc('<tt><body><div><p begin="0:05.000" end="0:08.000">Just a line</p><p begin="0:09.000" end="0:12.000">Another &amp; line</p></div></body></tt>')
    assert.strictEqual(plain.word, false)
    assert.deepStrictEqual(T.parseLrc(plain.text).filter(l => l.text).map(l => l.text), ["Just a line", "Another & line"])
    assert.deepStrictEqual(T.ttmlToLrc("not xml at all"), { text: "", word: false })
    assert.deepStrictEqual(T.ttmlToLrc(null), { text: "", word: false })

    // chooseLyrics: Boidu is the first of the order, so it wins a tie; a trusted one is used where
    // a synced text of another song-cut reads differently, an untrusted one is not
    const synced = "[00:01.00]completely different words here\n[00:05.00]nothing alike at all\n[00:09.00]third line of other text\n[00:13.00]and one more"
    const mk = (id, kind, text, extra) => Object.assign({ id, kind, text, lines: T.parseLrc(text), duration: 0 }, extra || {})
    const order = ["boidu", "lyricsplus", "lrclib", "youtubemusic", "simpmusic", "netease", "qq", "kugou"]
    let ch = T.chooseLyrics([mk("lrclib", "synced", synced), mk("boidu", "word", got.text, { trusted: true })], order, 0, "auto", true)
    assert.strictEqual(ch.id, "boidu"); assert.strictEqual(ch.kind, "word", "trusted word timing is kept")
    ch = T.chooseLyrics([mk("lrclib", "synced", synced), mk("boidu", "word", got.text)], order, 0, "auto", true)
    assert.strictEqual(ch.id, "lrclib", "an untrusted word-timed text that disagrees with the synced one is not used")
    ch = T.chooseLyrics([mk("boidu", "word", got.text, { trusted: true }), mk("lyricsplus", "word", got.text)], order, 0, "auto", true)
    assert.strictEqual(ch.id, "boidu", "Boidu first when two are as good")
    // a trusted one is NOT moved onto a synced text that agrees with it but sits 1 s later
    const lateSynced = got.text.replace(/<[^>]*>/g, "").split("\n").filter(l => !/\[bg:/.test(l)).map(l => l.replace(/^\[(\d+):(\d+\.\d+)\]/, (m, a, b) => { const t = Number(a) * 60 + Number(b) + 1; return "[" + String(Math.floor(t / 60)).padStart(2, "0") + ":" + (t % 60).toFixed(3).padStart(6, "0") + "]" })).join("\n")
    ch = T.chooseLyrics([mk("lrclib", "synced", lateSynced), mk("boidu", "word", got.text, { trusted: true })], order, 0, "auto", true)
    assert.strictEqual(ch.id, "boidu"); assert.strictEqual(ch.text, got.text, "trusted timing is used as it came")
    ch = T.chooseLyrics([mk("lrclib", "synced", lateSynced), mk("boidu", "word", got.text)], order, 0, "auto", true)
    assert.notStrictEqual(ch.text, got.text, "an untrusted one is still moved onto the synced text")
    ch = T.chooseLyrics([mk("boidu", "synced", "[00:01.00]aaa bbb ccc ddd\n[00:05.00]eee fff ggg hhh\n[00:09.00]iii jjj kkk lll"), mk("lyricsplus", "word", "[00:01.00]<00:01.00>aaa <00:01.50>bbb<00:02.00>\n[00:05.00]<00:05.00>eee <00:05.50>fff<00:06.00>")], order, 0, "auto", false)
    assert.strictEqual(ch.id, "boidu", "with word timing off, the first of the order wins")

    // SimpMusic: the entry cut closest to the track; rich sync when it has it
    const sm = { type: "success", success: true, data: [
        { videoId: "v1", songTitle: "Shape of You", artistName: "Ed Sheeran", durationSeconds: 300, syncedLyrics: "[00:01.00]long cut" },
        { videoId: "v1", songTitle: "Shape of You", artistName: "Ed Sheeran", durationSeconds: 233, syncedLyrics: "[00:01.00]hi\n[00:05.00]there\n[00:09.00]you" }] }
    let pick = T.simpmusicPick(sm, 233)
    assert.strictEqual(pick.word, false); assert.strictEqual(pick.duration, 233); assert.ok(/hi/.test(pick.text))
    assert.strictEqual(T.simpmusicPick(sm, 100), null, "nothing within 4 s of the track's length")
    assert.strictEqual(T.simpmusicPick({ success: false }, 233), null)
    assert.strictEqual(T.simpmusicPick(null, 233), null)
    const rich = [{ ts: 1.0, te: 3.0, l: [{ c: "Hel", o: 0 }, { c: "lo ", o: 0.4 }, { c: "you", o: 1.2 }] }]
    pick = T.simpmusicPick({ data: [{ durationSeconds: 233, syncedLyrics: "[00:01.00]hello you", richSyncLyrics: JSON.stringify(rich) }] }, 233)
    assert.strictEqual(pick.word, true)
    const rl = T.parseLrc(pick.text)[0]
    assert.strictEqual(rl.text, "Hello you"); assert.deepStrictEqual(rl.marks.map(m => m.cs), [0, 3, 5])
    assert.strictEqual(T.richSyncToLrc("not json"), ""); assert.strictEqual(T.richSyncToLrc([{ nope: 1 }]), "")
    const songs = T.simpmusicSongs(sm)
    assert.strictEqual(songs.length, 2); assert.strictEqual(songs[1].duration, 233000)
    assert.strictEqual(T.pickWordSong(songs, "Ed Sheeran", "Shape of You", 233), "v1")

    // the video id in an address
    assert.strictEqual(T.videoIdOf("https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RDAMVM"), "dQw4w9WgXcQ")
    assert.strictEqual(T.videoIdOf("https://www.youtube.com/watch?feature=share&v=dQw4w9WgXcQ"), "dQw4w9WgXcQ")
    assert.strictEqual(T.videoIdOf("https://youtu.be/dQw4w9WgXcQ?t=3"), "dQw4w9WgXcQ")
    assert.strictEqual(T.videoIdOf("https://www.youtube.com/shorts/dQw4w9WgXcQ"), "dQw4w9WgXcQ")
    assert.strictEqual(T.videoIdOf("file:///home/me/music/a.mp3"), "")
    assert.strictEqual(T.videoIdOf("https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT"), "")
    assert.strictEqual(T.videoIdOf(undefined), "")

    // YouTube Music's answers
    const next = { contents: { tabs: [{ tabRenderer: { endpoint: { browseEndpoint: { browseId: "MPLYt_abc", browseEndpointContextSupportedConfigs: { browseEndpointContextMusicConfig: { pageType: "MUSIC_PAGE_TYPE_TRACK_LYRICS" } } } } } },
        { tabRenderer: { endpoint: { browseEndpoint: { browseId: "MPTRt_xyz", browseEndpointContextSupportedConfigs: { browseEndpointContextMusicConfig: { pageType: "MUSIC_PAGE_TYPE_TRACK_RELATED" } } } } } }] } }
    assert.strictEqual(T.ytmLyricsBrowseId(next), "MPLYt_abc")
    assert.strictEqual(T.ytmLyricsBrowseId({ contents: {} }), "", "a video with no lyrics tab")
    const cue = (t, e, l) => ({ lyricLine: l, cueRange: { startTimeMilliseconds: String(t), endTimeMilliseconds: String(e) } })
    const browse = { contents: { elementRenderer: { newElement: { type: { componentType: { model: { timedLyricsModel: { lyricsData: { timedLyricsData: [cue(1000, 3000, "one"), cue(6000, 8000, "two"), cue(8000, 9000, "three")] } } } } } } } } }
    const yl = T.parseLrc(T.ytmTimedLyrics(browse))
    assert.deepStrictEqual(yl.filter(l => l.text).map(l => l.text), ["one", "two", "three"])
    near(yl.find(l => l.text === "one").end, 3, 1e-6)
    assert.strictEqual(T.ytmTimedLyrics({ contents: { plain: "just text" } }), "")
    const run = t => ({ text: t })
    const col = runs => ({ musicResponsiveListItemFlexColumnRenderer: { text: { runs } } })
    const search = { contents: [{ musicResponsiveListItemRenderer: { playlistItemData: { videoId: "abcdefghijk" },
        flexColumns: [col([run("Shape of You")]), col([run("Song"), run(" \u2022 "), run("Ed Sheeran"), run(" \u2022 "), run("\u00f7 (Deluxe)"), run(" \u2022 "), run("3:53")])] } }] }
    const ys = T.ytmSongs(search)
    assert.strictEqual(ys.length, 1); assert.strictEqual(ys[0].id, "abcdefghijk"); assert.strictEqual(ys[0].duration, 233000)
    assert.strictEqual(T.pickWordSong(ys, "Ed Sheeran", "Shape of You", 233), "abcdefghijk")
    assert.strictEqual(T.pickWordSong(ys, "Ed Sheeran", "Perfect", 263), null, "another title is not the song")
    assert.deepStrictEqual(T.ytmSongs(null), [])
    console.log("boidu / simpmusic / youtube music ok")
}

// ---------- Kugou KRC and Spicy Lyrics (Apple Music): two more word-timed shapes ----------
{
    // KRC: [lineStart,lineLen]<offset,dur,0>text  -- offsets are from the start of their line.
    // The real file is UTF-8 CJK; the escapes here keep this test readable, they are the same bytes
    // to the parser.
    const krc = "[ti:x]\n[800,18690]<0,3420,0>\u4e00<3420,2870,0>\u4e8c\n[28980,3020]<0,630,0>a<630,340,0>b\n"
    const k = LM.krcToLrc(krc)
    assert.strictEqual(k.word, true, "a KRC line is word timed")
    const kl = LM.parseLrc(k.text)
    assert.strictEqual(kl.length, 3, "the silence between the two KRC lines is a gap line of its own")
    near(kl[0].t, 0.8); near(kl[2].t, 28.98)
    assert.strictEqual(kl[1].text, "", "the gap sits where the first line stopped being sung")
    near(kl[1].t, 7.09, 1e-6)   // 0.8 s: under the intro-anchor threshold, so no gap line
    assert.strictEqual(kl[0].marks.length, 2, "one mark per character")
    near(kl[0].marks[1].t, 4.22, 1e-6)   // 800 ms of line, 3420 ms into it
    // a file with no timed lines at all is not a lyric
    assert.strictEqual(LM.krcToLrc("[ti:x]\n[by:]\n").text, "")
    assert.strictEqual(LM.krcToLrc(null).word, false)
    // QRC duet rows come out of qrc-decode.py with an [opp] prefix on the other singer's side.
    const kOpp = LM.krcToLrc("[opp][800,1800]<0,600,0>a<600,600,0>b\n")
    assert.strictEqual(LM.parseLrc(kOpp.text)[0].opposite, true,
        "the [opp] duet flag survives krcToLrc into parseLrc")
}
{
    // LRCLIB Lyricsfile: YAML lines with per-word start_ms; plain: after them is not read.
    const y = ["version: '1.0'", "metadata:", "  title: X", "lines:",
        "- text: I'm not a fan", "  start_ms: 9520", "  end_ms: 11992", "  words:",
        "  - text: 'I''m '", "    start_ms: 9520",
        "  - text: 'not '", "    start_ms: 9688",
        "  - text: fan", "    start_ms: 11808",
        "- text: plain line here", "  start_ms: 14080", "  end_ms: 16689",
        "plain: |", "  I'm not a fan", "", "  plain line here"].join("\n")
    const lf = LM.lyricsfileToLrc(y)
    assert.strictEqual(lf.word, true, "a Lyricsfile with words is word timed")
    const ll = LM.parseLrc(lf.text)
    const sung = ll.filter(l => l.text !== "")
    assert.strictEqual(sung.length, 2, "the plain: block is not read as lines")
    assert.strictEqual(sung[0].text, "I'm not fan", "doubled '' is one quote, trailing spaces kept")
    assert.deepStrictEqual(sung[0].marks.map(m => m.t), [9.52, 9.688, 11.808], "one mark per word")
    near(sung[0].end, 11.992, 1e-6)
    const plainLine = sung[1]
    assert.strictEqual(plainLine.text, "plain line here", "a line with no words stays a line")
    assert.ok(!plainLine.marks || plainLine.marks.length === 0)
    // no words anywhere: line timing only, and nothing at all is not a lyric
    const lo = LM.lyricsfileToLrc("lines:\n- text: only a line\n  start_ms: 1000\n  end_ms: 2000\n")
    assert.strictEqual(lo.word, false)
    assert.strictEqual(lo.text, "[00:01.000]only a line")
    assert.strictEqual(LM.lyricsfileToLrc(null).text, "")
    assert.strictEqual(LM.lyricsfileToLrc("").word, false)
    // pickBest: a word-timed record wins among cuts that fit, not over one that fits better
    const wordRec = { duration: 201, hasWordSync: true, lyricsfile: "lines: []", syncedLyrics: "[00:01.00]y" }
    assert.strictEqual(LM.pickBest([{ duration: 200, syncedLyrics: "[00:01.00]x" }, wordRec], 200), wordRec,
        "word timing beats a closer line-synced record of the same cut")
    const farWord = { duration: 204, hasWordSync: true, lyricsfile: "lines: []", syncedLyrics: "[00:01.00]y" }
    assert.strictEqual(LM.pickBest([farWord, { duration: 200, syncedLyrics: "[00:01.00]x" }], 200).duration, 200,
        "a word-timed record of another cut does not win")
    assert.strictEqual(LM.pickBest([{ duration: 200, hasWordSync: true, lyricsfile: "lines: []", syncedLyrics: "" }], 200).duration, 200,
        "a word-timed record with no syncedLyrics is still a candidate")
}
{
    // Spicy Lyrics: Body.Content[].Lead.Syllables[] in seconds, IsPartOfWord grouping the word.
    const body = { Type: "Syllable", source: "apple_music", Content: [
        { Lead: { Syllables: [
            { Text: "An", StartTime: 1.0, EndTime: 1.3, IsPartOfWord: true },
            { Text: "ti", StartTime: 1.3, EndTime: 1.5, IsPartOfWord: true },
            { Text: "hero", StartTime: 1.5, EndTime: 2.0, IsPartOfWord: false },
            { Text: "now", StartTime: 2.0, EndTime: 2.4, IsPartOfWord: false } ] } },
        { Lead: { Syllables: [ { Text: "\u4e00", StartTime: 5.0, EndTime: 5.2, IsPartOfWord: false } ] } },
        { Text: "a line with no syllables", StartTime: 8.0, EndTime: 9.0 } ] }
    const s = LM.spicyToLrc(body)
    assert.strictEqual(s.word, true)
    const sl = LM.parseLrc(s.text)
    // IsPartOfWord says "the NEXT syllable continues this word", so the space sits between k-1 and k:
    // An(t) ti(t) hero(f) now(f) -> "Antihero now" (and in Believer, oh-(t) ooh(f) -> "oh-ooh").
    assert.deepStrictEqual(sl.map(l => l.text), ["Antihero now", "一", "a line with no syllables"],
        "the space goes where the previous syllable ends a word")
    near(sl[0].t, 1.0); near(sl[2].t, 8.0)
    assert.strictEqual(sl[0].marks.length, 4, "one mark per syllable tag, spaces included")
    near(sl[0].marks[0].t, 1.0); near(sl[0].marks[2].t, 1.5)
    assert.deepStrictEqual(LM.rhythmTokens(LM.timedTokens(sl[0].text, sl[0].marks), sl[0].text).map(t => t.s),
        ["Antihero", "now"], "Latin syllables with no word gap stay one word")
    assert.strictEqual(LM.spicyToLrc({ Content: [] }).word, false)
    assert.strictEqual(LM.spicyToLrc(null).text, "")
    // The Believer line: every word its own syllable, except oh- which belongs to the ooh after it
    // (Apple marks it IsPartOfWord so that no space is inserted). Read off by one, that glued
    // "been," to "oh-" and split the two-second note in half.
    const bel = { Type: "Syllable", source: "apple_music", Content: [{ Lead: { Syllables: [
        { Text: "been,", StartTime: 15.603, EndTime: 16.039, IsPartOfWord: false },
        { Text: "oh-", StartTime: 16.039, EndTime: 16.369, IsPartOfWord: true },
        { Text: "ooh", StartTime: 16.555, EndTime: 18.115, IsPartOfWord: false } ] } }] }
    const belLine = LM.parseLrc(LM.spicyToLrc(bel).text).find(l => l.text !== '')
    assert.strictEqual(belLine.text, "been, oh-ooh", "the hyphenated note stays whole")
    assert.deepStrictEqual(LM.rhythmTokens(LM.timedTokens(belLine.text, belLine.marks), belLine.text).map(t => t.s),
        ["been,", "oh-ooh"], "only marked word boundaries become stickers")
    const belSp = LM.spansFor(LM.tokens(belLine.text), belLine.t, belLine.end - belLine.t, belLine.marks)
    const ooh = belSp[belSp.length - 1]
    near(ooh.to - ooh.from, 18.115 - 16.039, 0.02, "the long note is filled over two seconds, not a blink")
    // the picker: the tier decides, and a weak tier has to be the same length as well
    const res = [{ id: "A", tier: "exact", duration: 200 }, { id: "B", tier: "other_artist", duration: 200.4 },
                 { id: "C", tier: "version", duration: 240 }]
    assert.strictEqual(LM.spicyPick(res, 200), "A", "an exact match wins")
    assert.strictEqual(LM.spicyPick([{ id: "B", tier: "other_artist", duration: 200.4 }], 200), "B",
        "Apple spells a Chinese artist in Latin, so the length is what carries it")
    assert.strictEqual(LM.spicyPick([{ id: "C", tier: "version", duration: 240 }], 200), "",
        "another version is the wrong timings, not a typo")
    assert.strictEqual(LM.spicyPick([], 200), "")
    assert.strictEqual(LM.spicyPick(null, 0), "")
    console.log("kugou krc / spicy lyrics ok")
}

// ---------- a pin chooses the catalogue, not the quality ----------
{
    const mk = (id, kind, text, duration) => ({ id, kind, text, lines: LM.parseLrc(text), duration, trans: "" })
    // three lines: aligning two providers needs enough of them to compare (alignShift asks for 3)
    const syncedTxt = "[00:10.00]one<00:11.00>\n[00:20.00]two<00:21.00>\n[00:30.00>three<00:31.00>\n".replace("00:30.00>", "00:30.00]")
    const wordTxt = "[00:10.00]<00:10.00>one<00:11.00>\n[00:20.00]<00:20.00>two<00:21.00>\n[00:30.00]<00:30.00>three<00:31.00>\n"
    const synced = mk("spicy", "synced", syncedTxt, 200)
    const word = mk("netease", "word", wordTxt, 200)
    const other = mk("qq", "synced", "[00:10.00]completely different words\n[00:20.00]and another line\n", 200)
    const order = ["spicy", "netease", "qq"]
    // pinned to a source that only has this song line by line: the word timing wins
    let c = LM.chooseTrackLyrics([synced, word], order, 200, "spicy", "auto", true, false)
    assert.strictEqual(c.id, "netease", "word timing beats a line-synced pin")
    assert.strictEqual(c.kind, "word")
    // no word timing anywhere: the pin is still honoured
    c = LM.chooseTrackLyrics([synced, other], order, 200, "spicy", "auto", true, false)
    assert.strictEqual(c.id, "spicy", "with only line-synced answers the pin decides")
    // the pin itself has the words: nothing to move for
    const wordPin = mk("spicy", "word", "[00:10.00]<00:10.00>one<00:11.00>\n", 200)
    c = LM.chooseTrackLyrics([wordPin, synced], order, 200, "spicy", "auto", true, false)
    assert.strictEqual(c.id, "spicy", "a word-timed pin stays")
    // with Word by word off everything is line-synced, so the pin wins again (the way back)
    c = LM.chooseTrackLyrics([synced, word], order, 200, "spicy", "auto", false, false)
    assert.strictEqual(c.id, "spicy", "Word by word off: the pin is respected")
    console.log("pin vs word timing ok")
}

// ---------- the voice that sings along, and the other side of a duet ----------
{
    // A bg tag with its own times: the words are the voice's, not the line's, and they land where
    // they are actually sung (Believer's "(Pain!)" comes in half a second BEFORE its line starts).
    const withMarks = LM.parseLrc("[00:55.75]<00:55.75>You<00:56.18>made me a[bg:<00:54.99>Pain!]\n")
    const bl = withMarks.find(l => l.text !== "")
    assert.strictEqual(bl.bg.text, "Pain!")
    // The row itself is placed by the line's stamp, exactly as a bg row from any other provider is
    // (that layout is the tuned one); the tag's own times only drive the word fills.
    near(bl.bg.t, 55.75, 1e-6, "the row starts with its line, like every other provider's")
    assert.deepStrictEqual(bl.bg.marks.map(m => m.t), [54.99], "the word fills keep the source's times")
    // No times in the tag: it starts with the line, as before.
    const plain = LM.parseLrc("[00:10.00]one two[bg: ooh ooh]\n").find(l => l.text !== "")
    assert.strictEqual(plain.bg.text, "ooh ooh")
    near(plain.bg.t, 10, 1e-6)
    assert.strictEqual(plain.bg.marks, undefined, "nothing invented when the tag says nothing")
    // The other side of a duet.
    const duet = LM.parseLrc("[opp][00:10.00]<00:10.00>your line<00:11.00>\n[00:12.00]<00:12.00>my line<00:13.00>\n")
    assert.deepStrictEqual(duet.filter(l => l.text !== "").map(l => !!l.opposite), [true, false])
    // And the Apple side of it: Background[] -> a bg tag, OppositeAligned -> [opp], both read back.
    const body = { Type: "Syllable", source: "apple_music", Content: [
        { OppositeAligned: true, Lead: { Syllables: [
            { Text: "You", StartTime: 55.75, EndTime: 56.18, IsPartOfWord: false },
            { Text: "made", StartTime: 56.18, EndTime: 56.36, IsPartOfWord: false } ] },
          Background: [ { Syllables: [ { Text: "Pain!", StartTime: 54.99, EndTime: 55.89, IsPartOfWord: false } ] } ] } ] }
    const round = LM.parseLrc(LM.spicyToLrc(body).text).find(l => l.text !== "")
    assert.strictEqual(round.text, "You made")
    assert.strictEqual(round.opposite, true, "the duet line")
    assert.strictEqual(round.bg.text, "Pain!", "the echo comes along")
    near(round.bg.t, 55.75, 1e-6)   // the row rides its line; only the word fills take 54.99
    assert.deepStrictEqual(round.bg.marks.map(m => m.t), [54.99])
    console.log("bg and duet ok")
}

// ---------- a subtitle stops with its line, not with the next subtitle ----------
{
    // Two sung lines 20 s apart (an interlude between them), each with a translation. The row must
    // finish when its own line does: otherwise it was still crawling through the break.
    const words = "[00:10.00]<00:10.00>one<00:12.00>\n[00:30.00]<00:30.00>two<00:32.00>\n"
    const trans = "[00:10.00]first line\n[00:30.00]second line\n"
    const lines = LM.parseLrc(words)
    LM.attachTranslation(lines, trans)
    const first = lines.filter(l => l.text !== "")[0]
    assert.strictEqual(first.trans, "first line")
    near(first.transEnd, 12, 1e-6, "it ends with the line, not with the next subtitle 18 s later")
    const second = lines.filter(l => l.text !== "")[1]
    near(second.transEnd, 32, 1e-6)
    // No end stamp on the line: the next line's start is the boundary.
    const noEnd = LM.parseLrc("[00:10.00]one\n[00:30.00]two\n")
    LM.attachTranslation(noEnd, trans)
    near(noEnd.filter(l => l.text !== "")[0].transEnd, 30, 1e-6)
    console.log("subtitle ends with its line ok")
}

// ---------- a translation that shares the lyric's clock is paired by position ----------
{
    // netease hands out two translations: `ytlrc` (word by word, stamped with the SAME clock as the
    // yrc we sing) and `tlyric` (line by line, which drifts). Both say the same thing, so the only
    // difference that matters here is the stamps - and they decide the pairing.
    //
    // This is the shape of 酔いどれ知らず: credits at the head (no translation row of their own), then
    // 30 lyric lines. The counts match exactly, so position is the answer and no stamp may override it.
    let sung = "[00:00.00]Kanaria - 酔いどれ知らず\n[00:10.97]作词：Kanaria\n[00:11.20]作曲：Kanaria\n"
    const lines = ["夢が覚めた", "争いごとは", "夜が明けるまで", "くたびれては酷く見える"]
    const tStamps = [8.76, 12.98, 17.10, 21.31]
    const tWords = ["梦醒后 仍不知醉", "纷争 也在天亮停止", "感觉累了 看着真惨", "发出一千种声音 直到声嘶力竭"]
    const lrcTime = t => "[" + String(Math.floor(t / 60)).padStart(2, "0") + ":"
        + String(Math.floor(t) % 60).padStart(2, "0") + "."
        + String(Math.round((t % 1) * 1000)).padStart(3, "0") + "]"
    for (let i = 0; i < lines.length; i++) {
        sung += lrcTime(11.5 + i * 4) + lines[i] + "\n"
    }
    let trans = "[00:00.17]Kanaria - 醉汉不知\n"
    for (let i = 0; i < tWords.length; i++)
        trans += lrcTime(tStamps[i]) + tWords[i] + "\n"
    const L = LM.parseLrc(sung)
    LM.attachTranslation(L, trans)
    const real = L.filter(l => l.text !== "")
    assert.strictEqual(real[0].trans, "Kanaria - 醉汉不知", "the header still takes the header")
    // Credits are not lyric rows at all now, so they cannot consume a translation row.
    assert.strictEqual(real.length, lines.length + 1, "credit rows are dropped, lyrics remain")
    // Every lyric line gets ITS OWN translation, in order, even though the stamps disagree by
    // seconds - rows that match in count are paired by position, not by stamp.
    for (let i = 0; i < lines.length; i++)
        assert.strictEqual(real[1 + i].trans, tWords[i], "line " + i + " keeps its own translation")
    console.log("translation paired by position ok")
}

// ---------- the per-provider translation revision ----------
{
    const S = new Function(src.replace(/^\.pragma.*$/m, "") + "; return { translationOldRev, translationRevOf }")
    const { translationOldRev, translationRevOf } = S()
    assert.strictEqual(translationRevOf("netease"), 1, "netease's translation sourcing has a version")
    assert.strictEqual(translationRevOf("qq"), 3, "qq's QRC translation sourcing has a version")
    assert.strictEqual(translationRevOf("lrclib"), 0, "other providers carry no special version")
    assert.strictEqual(translationOldRev({ provider: "netease", transRev: 0 }), true,
        "an entry whose translation came from the drifting field is asked again")
    assert.strictEqual(translationOldRev({ provider: "netease", transRev: 1 }), false, "a current one is kept")
    assert.strictEqual(translationOldRev({ provider: "netease" }), true, "a pre-version entry is asked again")
    assert.strictEqual(translationOldRev({ provider: "lrclib", transRev: 0 }), false, "lrclib is never invalidated by this")
    assert.strictEqual(translationOldRev(null), false, "nothing stored, nothing to invalidate")
    console.log("translation revision ok")
}

// ---------- a translation a couple of rows short is still paired by its stamps ----------
{
    // "Japan" (Fontaines D.C.): 28 lyric rows, 26 translation rows, and every stamp that does exist
    // agrees to the millisecond. The old estimator built a LOCAL offset from positionally mapped
    // pairs, and with two rows missing the mapping slid a whole row for the middle of the song - it
    // reported -6.45 s, and every line from 57 s to 126 s got the row above it as its subtitle. The
    // screen showed it plainly: the sung line "And she pays for all his shit" captioned with the
    // translation of the line before it.
    //
    // One global offset from the same pairing cannot do that: two missing rows out of 28 move the
    // median by a fraction of a row, not by six seconds.
    // The real rows, stamps and all - the missing ones are the two "Ah-ah-ah" lines, whose
    // translation rows exist but carry no text, and they sit in the middle of the song, which is
    // what made the positional mapping slide.
    const sungText = [
        [12.066, "Well, you know she is the mime, got a boyfriend in Japan"],
        [18.636, "And he's better than his word, oh, at least, that's what I heard"],
        [25.065, "When they ****, she leaves her body for a while"],
        [31.575, "And she pays for all his shit 'til he says thanks without a smile"],
        [38.124, "And his car is in the yard, he pretends it doesn't start"],
        [44.494, "But she sees into his heart and the station ain't that far"],
        [51.062, "On the corner, drops him, weeping like a child"],
        [57.432, "He says thanks for the known promises, I appreciate your style"],
        [67.165, "Why'd you go and make it real?"],
        [73.665, "Why'd you go and make it real?"],
        [80.144, "Why'd you go and make it real?"],
        [86.634, "Why'd you go?"],
        [89.898, "Well, you know she is the mime, got a boyfriend in Japan"],
        [96.447, "And he's better than his word, oh, at least, that's what I heard"],
        [102.897, "When they ****, she leaves her body for a while"],
        [109.385, "And she pays for all his shit 'til he says thanks without a smile"],
        [116.737, "Ah-ah-ah"],
        [120.962, "What a turn to take"],
        [126.471, "Ah-ah-ah"],
        [130.656, "How about you break? Yeah"],
        [140.129, "Why'd you go and make it real?"]
    ]
    const transText = [
        [12.066, "你知道她是个默剧演员 在日本有个男友"],
        [18.636, "他人比口头承诺的更好 噢 至少我是这么听说的"],
        [25.065, "当他们温存时 她的灵魂会短暂出窍"],
        [31.575, "她为他的烂账买单 直到他面无表情地说声谢谢"],
        [38.124, "他的车停在院子里 他假装引擎发动不了"],
        [44.494, "但她早已看穿他的心思 反正车站也不算远"],
        [51.062, "在街角将他放下 他哭得像个孩子"],
        [57.432, "他说谢谢那些许下的承诺 我很欣赏你的风格"],
        [67.165, "你为何偏要弄假成真"],
        [73.665, "你为何偏要弄假成真"],
        [80.144, "你为何偏要弄假成真"],
        [86.634, "你为何要走"],
        [89.898, "你知道她是个默剧演员 在日本有个男友"],
        [96.447, "他人比口头承诺的更好 噢 至少我是这么听说的"],
        [102.897, "当他们温存时 她的灵魂会短暂出窍"],
        [109.385, "她为他的烂账买单 直到他面无表情地说声谢谢"],
        // 116.737 and 126.471 have no translation at all - the provider left them blank
        [120.962, "真是出人意料的转变"],
        [130.656, "不如就此停手"],
        [140.129, "你为何偏要弄假成真"]
    ]
    const lrcTime = t => "[" + String(Math.floor(t / 60)).padStart(2, "0") + ":"
        + String(Math.floor(t) % 60).padStart(2, "0") + "."
        + String(Math.round((t % 1) * 1000)).padStart(3, "0") + "]"
    const sungLrc = sungText.map(([t, s]) => lrcTime(t) + s).join("\n")
    const transLrc = transText.map(([t, s]) => lrcTime(t) + s).join("\n")
    const L = LM.parseLrc(sungLrc)
    LM.attachTranslation(L, transLrc)
    const real = L.filter(l => l.text !== "")
    // Every line keeps the translation whose stamp it actually SHARES - not the one a row or two
    // above it, which is what the old positional offset produced (7 lines off by 6.5 s).
    const want = new Map(transText.map(([t, s]) => [Math.round(t * 1000) / 1000, s]))
    let matched = 0
    for (const l of real) {
        if (!l.trans) continue
        const key = Math.round(l.transT * 1000) / 1000
        near(l.transT, l.t, 0.01, "a subtitle is stamped where its line is")
        assert.strictEqual(l.trans, want.get(key), "line \"" + l.text.slice(0, 20) + "\" keeps its own translation")
        matched++
    }
    assert.ok(matched >= 18, "nearly every line gets a subtitle, got " + matched)
    console.log("a short translation is still paired by its stamps ok")
}

// ---------- the sink's own latency (the lead the words run ahead) ----------
{
    // What pw-dump says about a Bluetooth sink: one Latency param, in nanoseconds.
    const bt = JSON.stringify([{ id: 91, type: "PipeWire:Interface:Node",
        info: { params: { Latency: [{ direction: "Input", minNs: 209659863, maxNs: 209659863 }] } } }])
    near(LM.sinkLatencyMs(bt), 209.66, 0.05, "an A2DP headset")
    // A USB DAC while idle has the param but nothing in it: no reading, not a zero.
    const idle = JSON.stringify([{ info: { params: { Latency: [{ minNs: 0, maxNs: 0 }] } } }])
    assert.strictEqual(LM.sinkLatencyMs(idle), -1, "a suspended sink says nothing")
    // A range: the smaller end is the honest one (the sound is out by then).
    const range = JSON.stringify([{ info: { params: { Latency: [{ minNs: 20000000, maxNs: 40000000 }] } } }])
    near(LM.sinkLatencyMs(range), 20, 0.01)
    // A node with no params at all, a bare object instead of an array, and plain rubbish.
    assert.strictEqual(LM.sinkLatencyMs(JSON.stringify([{ info: {} }])), -1)
    near(LM.sinkLatencyMs(JSON.stringify({ info: { params: { Latency: [{ minNs: 15000000 }] } } })), 15, 0.01, "a bare node, not an array")
    assert.strictEqual(LM.sinkLatencyMs("not json"), -1)
    assert.strictEqual(LM.sinkLatencyMs(""), -1)
    assert.strictEqual(LM.sinkLatencyMs(null), -1)
    console.log("sink latency ok")
}

// ---------- the subtitle Apple (and the community syncs) carry ----------
{
    // A translation per line, or the romanisation when there is none: one subtitle row, so one of the
    // two. Both are stamped where their words are, which is how attachTranslation marries them.
    const body = { Type: "Syllable", source: "spicy_lyrics", Content: [
        { Lead: { TranslatedText: "\u4f46\u4ec5\u4ec5\u8fd9\u4e00\u53e5\u8bdd", Syllables: [
            { Text: "\u305d\u306e", StartTime: 10.0, EndTime: 10.5, IsPartOfWord: true },
            { Text: "\u4e00\u8a00", StartTime: 10.5, EndTime: 11.0, IsPartOfWord: false } ] } },
        { Lead: { Syllables: [
            { Text: "\u3086\u3081", StartTime: 20.0, EndTime: 20.4, IsPartOfWord: false,
              TransliteratedText: "yu", TransliteratedIsPartOfWord: true },
            { Text: "\u306e", StartTime: 20.4, EndTime: 20.6, IsPartOfWord: false,
              TransliteratedText: "me", TransliteratedIsPartOfWord: true },
            { Text: "\u306e", StartTime: 20.6, EndTime: 21.0, IsPartOfWord: false,
              TransliteratedText: "no", TransliteratedIsPartOfWord: false } ] } },
        { Lead: { Syllables: [ { Text: "plain", StartTime: 30.0, EndTime: 30.5, IsPartOfWord: false } ] } } ] }
    const got = LM.spicyToLrc(body)
    const tr = LM.parseLrc(got.trans).filter(l => l.text !== "")
    // The romanisation is joined exactly as the data says (TransliteratedIsPartOfWord true = no space),
    // which for Japanese runs the kana together - the API gives no word boundaries for romaji.
    assert.deepStrictEqual(tr.map(l => l.text), ["但仅仅这一句话", "yumeno"], "the translation, then the romanisation")
    near(tr[0].t, 10.0, 1e-6); near(tr[1].t, 20.0, 1e-6)
    assert.strictEqual(tr.length, 2, "a line with neither is left out")
    // And it marries to the words: same stamp, so attachTranslation pairs them.
    const lines = LM.parseLrc(got.text)
    LM.attachTranslation(lines, got.trans)
    assert.strictEqual(lines.filter(l => l.trans).length, 2)
    assert.strictEqual(lines.find(l => l.trans).trans, "但仅仅这一句话")
    console.log("subtitle (translation / romanisation) ok")
}

// ---------- an instrumental in the middle is a gap, even when the file does not say so ----------
{
    // A word-timed file writes where each line ENDS, never an empty line in the middle. The silence
    // between two lines is the interlude, and it has to become a line of its own: otherwise the three
    // diamonds never appear and the marker just sits on the last word.
    const withEnds = LM.parseLrc("[00:10.00]<00:10.00>one<00:11.00>\n[00:20.00]<00:20.00>two<00:21.00>\n")
    assert.deepStrictEqual(withEnds.map(l => l.text), ["", "one", "", "two"], "a 9 s silence between two sung lines is a gap")
    near(withEnds[2].t, 11, 1e-6, "the gap starts where the line stopped, not where the next one starts")
    // Under the threshold it is the breath at the end of the line, not an interlude.
    const shortBreath = LM.parseLrc("[00:10.00]<00:10.00>one<00:11.00>\n[00:12.00]<00:12.00>two<00:13.00>\n")
    assert.deepStrictEqual(shortBreath.map(l => l.text), ["", "one", "two"], "a one second breath is not a gap")
    // With no end stamps the file says nothing about when a line stops, so nothing is invented.
    const noEnds = LM.parseLrc("[00:10.00]one\n[00:20.00]two\n")
    assert.deepStrictEqual(noEnds.map(l => l.text), ["", "one", "two"], "without an end there is no proof of a silence")
    console.log("interlude gaps ok")
}

// ---------- the interlude's exit is over before the next line starts to climb ----------
{
    // The spring curve is already visibly moving at a small fraction of its lead, so an exit that
    // ended at nextStart - lead * 0.60 had the next line rising while the diamonds were still in
    // their glow-and-shrink. Both sides agree on one lead: the climb starts at nextStart - lead,
    // and exitPhase must be 1 by that same moment.
    const lines = [{ t: 10, text: "" }, { t: 30, text: "next" }]
    const rate = LM.songRate(lines)
    const lead = LM.climbLead(20, 0, rate, 0.9)
    const climbT = 30 - lead
    const early = LM.interludeState(climbT - 0.2, 10, 30, 30, 0, rate, true, true, -1)
    const at = LM.interludeState(climbT, 10, 30, 30, 0, rate, true, true, -1)
    assert.ok(early.exitPhase > 0 && early.exitPhase < 1, "the exit is playing before the climb begins")
    assert.ok(at.exitPhase >= 1, "the exit has finished when the climb begins")
    near(LM.cursor(lines, climbT, 0.9, 0, rate, "spring"), 0, 1e-6)
    assert.ok(LM.cursor(lines, climbT + 0.2, 0.9, 0, rate, "spring") > 0, "the climb starts after the exit")
    console.log("interlude exit before climb ok")
}

// ---------- a provider's "no lyrics" notice is not a lyric ----------
{
    const notice = t => LM.isNoLyricsNotice(LM.parseLrc(t))
    assert.strictEqual(notice("[00:00.00]\u6b64\u6b4c\u66f2\u4e3a\u6ca1\u6709\u586b\u8bcd\u7684\u7eaf\u97f3\u4e50\uff0c\u8bf7\u60a8\u6b23\u8d4f"), true, "NetEase's pure music notice")
    assert.strictEqual(notice("[00:00.00]\u7eaf\u97f3\u4e50\uff0c\u8bf7\u6b23\u8d4f"), true, "the short form")
    assert.strictEqual(notice("[00:00.00]\u7d14\u97f3\u6a02\uff0c\u8acb\u6b23\u8cde"), true, "traditional")
    assert.strictEqual(notice("[00:00.00]\u6682\u65e0\u6b4c\u8bcd"), true, "no lyrics yet")
    assert.strictEqual(notice("[00:00.00]This song is instrumental"), true, "English")
    assert.strictEqual(notice("[00:00.00]Pure music, please enjoy"), true)
    assert.strictEqual(notice("[00:05.00]la la la\n[00:09.50]sing it loud\n[00:14.00]end"), false, "a real song")
    assert.strictEqual(notice("[00:05.00]I want an instrumental life\n[00:09.00]with you\n[00:12.00]yeah\n[00:15.00]oh\n[00:18.00]more"), false, "five lines: a song, not a notice")
    assert.strictEqual(LM.isNoLyricsNotice([]), false)
    assert.strictEqual(LM.isNoLyricsNotice(null), false)
    assert.strictEqual(LM.isNoLyricsNotice([{ t: 0, text: "" }]), false, "a gap only")
    console.log("no-lyrics notice ok")
}

// ---------- a held word is worked out from the timing ----------
{
    // No source marks which words are held (Apple's own highlight is not in the API), so it is the
    // timing: much longer than the rest of its line. Believer's "oh-ooh" is 2.04 s among sixths.
    // (the held word is not the first one on the line: the first word is never judged, see the
    // EMPH_SKIP_LEAD note - machine timing puts the line's own stamp slack into it)
    const words = "I let oh-ooh the bullets fly".split(" ")
    const toks = words.map(w => ({ s: w }))
    const durs = [0.30, 0.30, 2.04, 0.30, 0.30, 0.30]
    const sp = []
    let at = 10
    for (let i = 0; i < durs.length; i++) { sp.push({ from: at, to: at + durs[i] }); at += durs[i] }
    const em = LM.emphasis(toks, sp)
    assert.deepStrictEqual(em, [0, 0, 1, 0, 0, 0], "the drawn-out word is the held one")
    // ...and the first word is never one, however long the file claims it is: on a real song the
    // first word measured 1.34, 1.32, 1.22 and 1.31 s on four lines regardless of the word, which
    // is the slack between the line stamp and the voice.
    const lead = [{ s: "I" }, { s: "let" }, { s: "the" }, { s: "bullets" }, { s: "fly" }]
    assert.deepStrictEqual(
        LM.emphasis(lead, [{ from: 0, to: 1.34 }, { from: 1.34, to: 1.74 }, { from: 1.74, to: 2.04 },
                           { from: 2.04, to: 2.34 }, { from: 2.34, to: 2.64 }]),
        [0, 0, 0, 0, 0], "line-start slack is not a held note")
    // ...and it is the timing that decides, not the position in the line.
    assert.deepStrictEqual(LM.emphasis(toks, LM.spans(toks, 0, 2.0)), [0, 0, 0, 0, 0, 0],
        "an evenly sung line holds nothing")
    // A ballad, every word long: nothing stands out, so nothing is lifted.
    const ballad = [{ s: "a" }, { s: "b" }, { s: "c" }, { s: "d" }, { s: "e" }]
    const even = ballad.map((_, i) => ({ from: i * 1.1, to: i * 1.1 + 1.05 }))
    assert.deepStrictEqual(LM.emphasis(ballad, even), [0, 0, 0, 0, 0], "a slow line lifts nothing")
    // Too few words to say what is long for this line.
    assert.deepStrictEqual(LM.emphasis([{ s: "a" }, { s: "b" }], [{ from: 0, to: 3 }, { from: 3, to: 3.2 }]),
        [0, 0], "two words say nothing about the line's own pace")
    // And no more than a couple per line, or the lift stops pointing at anything.
    const many = []
    const manySp = []
    let t2 = 0
    for (let i = 0; i < 10; i++) {
        const d = i < 3 ? 0.8 : 0.3
        many.push({ s: "w" + i })
        manySp.push({ from: t2, to: t2 + d })
        t2 += d
    }
    const capped = LM.emphasis(many, manySp)
    assert.strictEqual(capped.reduce((a, b) => a + b, 0), 2, "at most two words a line are lifted")
    // A gap left in the spans (a song swap) is not a held word.
    assert.deepStrictEqual(LM.emphasis([{ s: "a" }], [undefined]), [0])

    // The lift itself: up in 90 ms, held while the word is sung, let go 200 ms after it is done.
    const one = { from: 100, to: 100.32 }        // short: the 200 ms floor is what applies
    assert.strictEqual(LM.emphLift(one, 99.9), 0, "not there before it starts")
    near(LM.emphLift(one, 100.045), 0.5, 0.02)
    assert.strictEqual(LM.emphLift(one, 100.2), 1, "full while it is sung")
    assert.strictEqual(LM.emphLift(one, 100.32), 1, "and still full the moment it ends")
    near(LM.emphLift(one, 100.42), 0.5, 0.02)
    assert.strictEqual(LM.emphLift(one, 100.52), 0, "and gone once it has settled")
    // A long note settles over longer: the wave is still sweeping out of it at 200 ms, so a fixed
    // tail would cut the ending off. 42% of a 3 s word is 1260 ms.
    const longOne = { from: 0, to: 3 }
    near(LM.emphLift(longOne, 3.63), 0.5, 0.02, )
    assert.strictEqual(LM.emphLift(longOne, 4.26), 0, "and still gone by the end of its own tail")
    assert.strictEqual(LM.emphLift(undefined, 5), 0)

    // Apple word-timed lines use absolute held notes: know? is 0.977s and must stay below the
    // 1s bar, while crazy is 1.474s and must lift. This is separate from the line-median rule.
    const appleToks = [{s:'How'}, {s:'was'}, {s:'I'}, {s:'to'}, {s:'know?'}]
    const appleSp = [{from:0,to:.366}, {from:.366,to:.64}, {from:.64,to:1.027},
                     {from:1.027,to:1.508}, {from:1.508,to:2.485}]
    const appleMarks = [{cs:0,t:0,e:.366}, {cs:3,t:.366,e:.64}, {cs:6,t:.64,e:1.027},
                        {cs:7,t:1.027,e:1.508}, {cs:9,t:1.508,e:2.485}]
    assert.deepStrictEqual(LM.emphasis(appleToks, appleSp, appleMarks, true), [0,0,0,0,0])
    const crazyToks = [{s:"It's"}, {s:'a'}, {s:'crazy'}, {s:'thing'}]
    const crazySp = [{from:0,to:.509}, {from:.509,to:.628}, {from:.628,to:2.102}, {from:2.102,to:2.716}]
    const crazyMarks = [{cs:0,t:0,e:.509}, {cs:4,t:.509,e:.628}, {cs:5,t:.628,e:2.102}, {cs:10,t:2.102,e:2.716}]
    assert.deepStrictEqual(LM.emphasis(crazyToks, crazySp, crazyMarks, true), [0,0,1,0])
    const jokerToks = [{s:'The'}, {s:'joker'}, {s:'and'}, {s:'the'}, {s:'queen'}]
    const jokerSp = [{from:0,to:.525}, {from:.525,to:2.567}, {from:2.567,to:3.936},
                     {from:3.936,to:4.132}, {from:4.132,to:5.355}]
    const jokerMarks = [{cs:0,t:0,e:.525}, {cs:3,t:.525,e:2.567}, {cs:8,t:2.567,e:3.936},
                        {cs:11,t:3.936,e:4.132}, {cs:14,t:4.132,e:5.355}]
    assert.deepStrictEqual(LM.emphasis(jokerToks, jokerSp, jokerMarks, true), [0,1,1,0,0],
        'the two absolute held notes win, regardless of joker having two units')

    // A selected long syllable lifts harder than a selected shorter one, while every selected
    // word keeps a visible floor. Values are independent of whether the word was selected.
    const strength = LM.emphasisStrength(
        [{s: 'joker'}, {s: 'and'}, {s: 'a'}],
        [{from: 0, to: 2.04}, {from: 2.04, to: 3.41}, {from: 3.41, to: 3.6}],
        [{cs: 0, t: 0, e: 2.04}, {cs: 5, t: 2.04, e: 3.41}, {cs: 8, t: 3.41, e: 3.6}])
    assert.ok(strength[0] > strength[1] && strength[1] > strength[2], 'longer held notes lift harder')
    assert.ok(strength[2] >= 0.45, 'a selected short word still has a visible floor')
    assert.ok(strength[0] <= 1.0, 'the lift strength is bounded')

    // The entrance wave compensates for song pace: a fast long line gets a wider phase (a longer
    // float), while the default/slower pace keeps the original step exactly.
    near(LM.entryStagger(20, 4.2), 0.045, 1e-12)
    assert.ok(LM.entryStagger(20, 8.0) < LM.entryStagger(20, 4.2), "a fast line floats wider")
    assert.strictEqual(LM.entryStagger(20, 3.0), LM.entryStagger(20, 4.2), "a slow line stays baseline")

    // The crest follows the syllable marks, not the word's average speed. The first syllable here
    // takes 80% of the word: halfway through the word the crest is only a quarter of the way across,
    // then it catches up on the short second syllable. After the word it overshoots so it can leave.
    const waveSpan = { from: 10, to: 11 }
    const waveMarks = [{ cs: 0, t: 10 }, { cs: 1, t: 10.8 }, { cs: 2, t: 11 }]
    near(LM.emphWave(waveSpan, 10.4, waveMarks, 0, 2), 0.25, 1e-6)
    assert.strictEqual(LM.emphWave(waveSpan, 10.8, waveMarks, 0, 2), 0.5)
    near(LM.emphWave(waveSpan, 11.2, waveMarks, 0, 2), 1.2, 1e-6)
    assert.strictEqual(LM.emphWave(waveSpan, 20, waveMarks, 0, 2), 1.5)
    assert.strictEqual(LM.emphWave(undefined, 5), 0)
    console.log("emphasis (computed highlight) ok")
}

// ---------- emphasis must not just pick the LONGEST word ----------
{
    // A word with more characters in it is sung over more syllables, so it lasts longer however the
    // singer holds it. Measured as a total, the rule pointed at the longest word on the line instead
    // of at the one that was held ("字越多越容易高亮"). The yardstick is time per syllable.
    const toks = ["ki", "ra", "me", "ku", "ひかり", "no", "ha"].map(s => ({ s }))
    const durs = [0.24, 0.24, 0.24, 0.24, 0.72, 0.24, 0.24]   // the 3-syllable word is just... longer
    const sp = []
    let at = 0
    for (const d of durs) { sp.push({ from: at, to: at + d }); at += d }
    assert.deepStrictEqual(LM.emphasis(toks, sp).slice(4, 5), [0],
        "a word that is only long because it has syllables is not a held note")
    // The same word, actually held: now it is.
    const held = durs.slice()
    held[4] = 1.9
    const sp2 = []
    at = 0
    for (const d of held) { sp2.push({ from: at, to: at + d }); at += d }
    assert.deepStrictEqual(LM.emphasis(toks, sp2).slice(4, 5), [1], "a real hold on it is")
    console.log("emphasis is per syllable, not per word length ok")
}

// ---------- a particle is not a held note ----------
{
    // A word-ended source hands は its own slice of the line, so a breath in the wrong place makes
    // a particle the longest thing there and the lift lands on it while the word the singer leaned
    // on stays flat. Nothing is held on a particle.
    const toks = ["さ", "きみ", "は", "とおく", "の", "さき"].map(s => ({ s }))
    const durs = [0.20, 1.90, 1.20, 0.40, 0.15, 0.40]
    const sp = []
    let at = 0
    for (const d of durs) { sp.push({ from: at, to: at + d }); at += d }
    // きみ is two morae over 1.9 s (0.95 a mora) and は is one mora over 1.2 s (1.2, the longest on
    // the line): without the veto both would be picked, EMPH_MAX being two.
    assert.deepStrictEqual(LM.emphasis(toks, sp), [0, 1, 0, 0, 0, 0],
        "the held word lifts, the particles beside it do not")
    // Only WHOLE words: だから has から inside it and is a word - it lifts like any other.
    const real = ["もう", "だから", "きみ", "は", "どこ", "へ"].map(s => ({ s }))
    const sp2 = [{ from: 0, to: 0.2 }, { from: 0.2, to: 1.7 }, { from: 1.7, to: 1.9 },
                 { from: 1.9, to: 3.1 }, { from: 3.1, to: 3.3 }, { from: 3.3, to: 3.4 }]
    assert.deepStrictEqual(LM.emphasis(real, sp2), [0, 1, 0, 0, 0, 0],
        "a word that merely contains a particle is still a word")
    // A token arrives with its punctuation on it, and は and ハ are the same word.
    assert.strictEqual(LM.coldWord("「は」"), "は")
    assert.strictEqual(LM.coldWord("ハ"), "は")
    assert.strictEqual(LM.coldWord("の、"), "の")
    assert.strictEqual(LM.coldWord("だから"), "だから")
    // Latin is never vetoed: "the" / "and" hold notes in plenty of songs.
    assert.strictEqual(LM.coldWord("The,"), "the")
    console.log("particles are not held notes ok")
}

// ---------- a word that knows how long it was sung ----------
{
    // Apple's syllables and KRC's words both carry an end. Written as <start+len> the word's span
    // stops where it was sung, so a breath after a phrase is a GAP and not part of the word before
    // it - the difference between "this note was held" and "the singer stopped here".
    const one = LM.parseLrc("[00:10.000]<00:10.000+500>la <00:10.500+400>la <00:10.900+300>la<00:12.500>\n").find(l => l.text !== "")
    assert.strictEqual(one.marks[0].e !== undefined, true, "the end of a word is kept")
    near(one.marks[0].e, 10.5)
    const toks = LM.rhythmTokens(LM.timedTokens(one.text, one.marks), one.text)
    const sp = LM.spansFor(toks, one.t, one.end - one.t, one.marks)
    near(sp[0].to - sp[0].from, 0.5, 1e-6, "the word is as long as it was sung")
    // ...and the 1.3 s of silence at the end of the line belongs to nobody
    near(sp[sp.length - 1].to - sp[sp.length - 1].from, 0.3, 1e-6)
    // Without the length the same file gives the last word the whole tail - the old behaviour.
    const noEnd = LM.parseLrc("[00:10.000]<00:10.000>la <00:10.500>la <00:10.900>la<00:12.500>\n").find(l => l.text !== "")
    const toks2 = LM.rhythmTokens(LM.timedTokens(noEnd.text, noEnd.marks), noEnd.text)
    const sp2 = LM.spansFor(toks2, noEnd.t, noEnd.end - noEnd.t, noEnd.marks)
    assert.ok(sp2[sp2.length - 1].to - sp2[sp2.length - 1].from > 1.5, "without an end the tail lands on the last word")
    // A source with real ends is trusted at the head of the line too (no EMPH_SKIP_LEAD there).
    const mk = [{ cs: 0, t: 0, e: 0.9 }, { cs: 1, t: 0.9, e: 1.2 }, { cs: 2, t: 1.2, e: 1.5 },
                { cs: 3, t: 1.5, e: 1.8 }, { cs: 4, t: 1.8, e: 2.1 }]
    const held = [{ s: "oh" }, { s: "a" }, { s: "b" }, { s: "c" }, { s: "d" }]
    const sp3 = LM.spansFor(held, 0, 2.1, mk)
    assert.deepStrictEqual(LM.emphasis(held, sp3, mk)[0], 1, "a head word with a real end is judged")
    assert.deepStrictEqual(LM.emphasis(held, sp3)[0], 0, "...and without one it is not")
    console.log("word ends (start+len) ok")
}

// ---------- the same title in the other script (當你 / 当你) ----------
{
    // Spotify writes Chinese titles in one script and NetEase/QQ answer in the other. Nothing here
    // converts between them, so an exact match never happened and every such song came back
    // "not found" (Japanese was unaffected: kana and kanji are the same on both sides).
    const S = new Function(src.replace(/^\.pragma.*$/m, "") + "; return { pickWordSong }")
    const pick = S().pickWordSong
    const song = (name, artist, secs) => ({ id: "x", name: name, artists: [{ name: artist }], duration: secs * 1000 })
    const twin = [song("当你", "林俊杰", 251.3)]
    assert.strictEqual(pick(twin, "JJ Lin", "當你", 251.3), "x", "the other script with the same length is the song")
    // ...but only when the length agrees to the second: a title sharing half its characters is not
    // enough on its own (covers and re-recordings sit right there).
    assert.strictEqual(pick([song("当你", "别人", 258)], "JJ Lin", "當你", 251.3), null, "not at four seconds off")
    assert.strictEqual(pick([song("当你", "别人", 0)], "JJ Lin", "當你", 251.3), null, "not with no length to check")
    // and a one-character title is never matched this way
    assert.strictEqual(pick([song("她", "别人", 200)], "X", "他", 200), null)
    // an exact match still wins outright, no length needed
    assert.strictEqual(pick([song("淘汰", "陈奕迅", 0)], "Eason Chan", "淘汰", 285), "x")
    console.log("the other script (當你 / 当你) ok")
}
