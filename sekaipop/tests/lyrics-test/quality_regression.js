// Run: node tests/lyrics-test/quality_regression.js
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const {execFileSync} = require('child_process');
const base = path.resolve(__dirname, '../..');
const src = fs.readFileSync(path.join(base, 'modules/common/functions/LyricsMath.js'), 'utf8').replace('.pragma library', '');
const lm = new Function(src + ';return {timedTokens,spansFor,rhythmTokens,sungTimed,hopHeight,blurTarget,smoothToward,chooseTrackLyrics,parseLrc,foldEchoes,attachTranslation};')();
const marks = [{cs:0,t:1},{cs:1,t:1.2},{cs:3,t:1.7}];
const toks = lm.timedTokens('我爱你啊', marks);
assert.deepStrictEqual(toks.map(t=>t.s), ['我','爱你','啊']);
assert.deepStrictEqual(lm.spansFor(toks,1,1,marks), [{from:1,to:1.2},{from:1.2,to:1.7},{from:1.7,to:2}]);
assert.deepStrictEqual(lm.timedTokens('go (oh) go', [{cs:0,t:0},{cs:2,t:1},{cs:4,t:2}]), [
    {s:'go',gap:false},{s:'oh',gap:true,adlib:true},{s:'go',gap:true}
]);
const texts = ['纵容你那么多年','明知那是道深渊','君の名前を呼んでいる','hello (oh oh) world!','😀君の名前','Wait, what?!','', '初めから分かってた'];
const run = () => JSON.parse(execFileSync('python3', [path.join(base, 'scripts/lyrics/segment.py'),JSON.stringify(texts)], {encoding:'utf8'}));
const result = run();
assert.deepStrictEqual(run(), result, 'cache must preserve segmentation');
texts.forEach((text,i)=> assert.strictEqual(result[i].map(t=>t.s).join(''), text.replace(/[\s()（）]/g,'')));
assert.deepStrictEqual(result[0].map(t=>t.s), ['纵容','你','那么','多年']);
assert.ok(result[2].some(t=>t.s === '名前'), 'Japanese name word must stay intact');
// The particles are their own words now: gluing them on is what made a held syllable lift
// "名前を" or "しまうのだ" - a chunk of the sentence instead of a word. (2026-11-08)
assert.deepStrictEqual(lm.rhythmTokens(result[2], texts[2]).map(t=>t.s), ['君','の','名前','を','呼んでいる']);
assert.deepStrictEqual(lm.rhythmTokens([{s:'踊',gap:false},{s:'る',gap:false},{s:'君',gap:false},{s:'を',gap:false}], '踊る君を').map(t=>t.s), ['踊る','君','を'], 'the verb keeps its ending, the particle stands alone');
const grouped = {from:0,to:1};
const uneven = [{cs:0,t:0},{cs:1,t:0.8}];
assert.strictEqual(lm.sungTimed(grouped,0.8,uneven,0,2),0.5, 'interior timing must survive grouping');
assert.strictEqual(lm.sungTimed(grouped,1,uneven,0,2),1);
assert.strictEqual(lm.hopHeight(38,38),1, 'normal leap keeps original height');
assert.ok(lm.hopHeight(160,38) > 1 && lm.hopHeight(160,38) <= 1.3, 'wide leap height remains bounded');
assert.strictEqual(lm.blurTarget(0,1/60),0, 'stationary line has no target blur');
assert.ok(lm.blurTarget(0.1,1/60) > lm.blurTarget(0.01,1/60), 'faster motion asks for more blur');
assert.ok(lm.smoothToward(0,0.8,1/60) > 0, 'blur rises smoothly');
assert.ok(lm.smoothToward(0.8,0,1/60) < 0.8, 'blur clears smoothly');
const sourceLine = '[00:01.80]Hello world\n[00:05.80]Sing it loud\n[00:09.80]more words here\n[00:12.80]and more';
const sourceResult = (id, kind, duration = 180) => ({id,kind,text:sourceLine,duration,lines:lm.foldEchoes(lm.parseLrc(sourceLine))});
const sourceOrder = ['netease','qq','lrclib'];
// A remembered source picks the catalogue, not the quality: qq has only lines here while netease has
// the same words timed one by one, so the word timing wins (chooseTrackLyrics, 2026-11-08).
assert.strictEqual(lm.chooseTrackLyrics([sourceResult('netease','word'),sourceResult('qq','synced')],sourceOrder,180,'qq','auto',true).id,'netease');
// With nothing word-timed to be had, the pin decides as it always did.
assert.strictEqual(lm.chooseTrackLyrics([sourceResult('netease','synced'),sourceResult('qq','synced')],sourceOrder,180,'qq','auto',true).id,'qq');
assert.strictEqual(lm.chooseTrackLyrics([sourceResult('netease','word')],sourceOrder,180,'qq','auto',true).id,'netease', 'pinned source miss falls back to an available source');
assert.strictEqual(lm.chooseTrackLyrics([sourceResult('netease','word'),sourceResult('qq','synced')],sourceOrder,180,'','auto',true).id,'netease');

const rawLrc = "[00:05.00]Hello world\n[00:10.00]Sing it loud\n";
const transLrc = "[00:05.05]你好世界\n[00:10.10]大声唱出来\n";
const parsed = lm.parseLrc(rawLrc);
lm.attachTranslation(parsed, transLrc);
assert.strictEqual(parsed[1].trans, "你好世界");
assert.strictEqual(parsed[2].trans, "大声唱出来");
assert.deepStrictEqual(result[3].filter(t=>t.adlib).map(t=>t.s), ['oh','oh']);
console.log('PASS: timing boundaries, adlibs, Unicode, dictionary words and cache');
