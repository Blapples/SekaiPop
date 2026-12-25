# Lyrics

The desktop lyrics widget draws the words of the playing track as stickers, with word-by-word timing where a source has it. This document covers the sources, the Apple Music key, translations, and the motion settings.

## Sources

Auto asks every source and picks the best answer for the song: word by word first, then whole-line synced, using the song's length and the source's own match confidence. A source can be pinned for one song from the source picker; the global preference is in Settings > Desktop > Lyrics source.

- **Apple Music** (Spicy Lyrics developer API): word by word where available. Requires a Spicy Lyrics key; see below.
- **NetEase Cloud Music**: word by word where it has it, otherwise line synced; translation and romanisation when the source has them.
- **QQ Music**: QRC word timing, translation and duet role labels where the source has them; otherwise line synced.
- **Kuwo Music**: line synced.
- **Boidu** (Better Lyrics): word by word, Apple Music timing.
- **LyricsPlus**: word by word where it has it.
- **LRCLIB**: line synced, open database.
- **YouTube Music**: line synced, as YouTube Music shows it.
- **SimpMusic**: community lyrics, found by YouTube video.
- **Kugou Music**: KRC word timing, translation and duet role labels where the source has them.

The picker shows what each source actually found for the current song (word by word, synced, not found, not provided, unreachable, rate limited), groups sources that have nothing for the song, and lets you retry or search by hand with a title and optional artist. Misses are remembered per source for ten minutes; unreachable and rate-limited sources are asked again when the song is retried.

## Apple Music key (Spicy Lyrics)

Apple Music lyrics come from the [Spicy Lyrics developer API](https://developers.spicylyrics.org/dashboard). It needs a key:

1. Open the [Spicy Lyrics developer dashboard](https://developers.spicylyrics.org/dashboard) and sign in.
2. Create an application and copy its secret key.
3. Open the lyrics source picker (click the song title under the lyrics). The Apple Music row says **Needs key** until a key is set. Open the key panel in the picker (or Settings > Desktop > Spicy Lyrics key), paste the key, and save.

The key is stored only in `lyrics.spicyKey` in `~/.config/sekaipop/settings.json`. It is never written into the repository or the shell's QML. If the key is refused, the picker says **Key not accepted** and opens the same panel so it can be replaced or cleared. With no key, the Apple Music source is skipped and the other sources continue.

Responses from the Spicy Lyrics API are cached for at most 30 days, as required by its terms. The provider is named under the lyrics; community-sync uploader/maker credit is read from the response when present.

## Translations and romanisation

Source-provided translations and romanisation win over machine translation. When no source has a translation, the Google fallback translates the lines. Its target language is set in Settings > Desktop > Machine translation (default English; English, Simplified Chinese and Traditional Chinese are offered). Domestic sources such as NetEase, QQ and Kugou usually provide Chinese translations for the songs they cover; those are shown as the source provides them, not translated again.

Translations have their own row under the sung line and their own clock, so a translation does not wait for the word-by-word fill. Duet lines use the second accent colour, and backing-vocal rows are drawn separately from the main line.

## Motion

The picker's Settings > Motion section previews each option on its own title:

- **Character float**: each character floats up according to how long it is sung; a word settles after the next word starts.
- **Diamond line jump**: the diamond jumps from the previous line to the new line's first word instead of fading out and growing in.
- **Diamond stands on words**: the diamond stands on the word being sung and hops as the next word arrives; off keeps the older bouncing-ball motion.
- **Line motion**: the line stack climbs with the damped spring or the cubic ease.

Pausing coasts to a stop and resuming slews back into place instead of jumping. A seek to another line scrolls the stack there; a far seek blurs briefly while the rows are built over a few frames. Per-character float, the diamond jump and the word-standing motion can each be turned off independently.

## Cache and state

Lyrics and translations are cached under the shell's state directory. Per-song source choices, manual searches, translation choices and the layout position are saved in the lyrics state file. `ipc call lyrics sources` prints every provider's state, the active translation origin and whether machine translation is busy or refused.

The lyrics tests live in `sekaipop/tests/lyrics-test/`:

```sh
cd sekaipop
node tests/lyrics-test/lyrics_unit.js
node tests/lyrics-test/quality_regression.js
node tests/lyrics-test/lyrics_source_test.js
```
