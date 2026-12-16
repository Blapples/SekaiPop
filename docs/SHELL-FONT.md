# Shell font: the font of the shell's own texts

The font the shell itself is drawn in (the bar, the dock, the panels, the Settings, the
lockscreen, the desktop widgets, the popups), picked in Settings and kept. Issue
[#162](https://github.com/Blapples/SekaiPop/issues/162). The font of your apps is a
different setting: [APP-FONTS.md](APP-FONTS.md).

## Using it

- **Settings > Desktop > Shell font** (just above App fonts):
  - *Font*: type part of a name and pick it from the matches under the field, or type the
    whole name and press Enter. The matches are the same list of installed fonts App fonts
    searches.
  - Empty the field (its clear key), or press *Use the shell's own*, to go back to the
    shell's own font, Google Sans Flex.
- Every text changes at once; nothing restarts.
- From a script:

      qs -c sekaipop ipc call options set appearance.shellFont "Inter"
      qs -c sekaipop ipc call options set appearance.shellFont ""      (the shell's own)
      qs -c sekaipop ipc call options get appearance.shellFont

- Empty (the default) is the shell's own font, so nothing changes until a font is picked.

## No size

There is a family and no size. Every text in the shell has its own pixel size, chosen for
the place it sits in (the bar's pills are 7 to 12 px in fixed-height plates), so a
font-size knob would have to scale about 800 sizes and the pills around them. That already
exists: the shell scale per monitor (`~/.config/sekaipop/scale.json`,
`ipc call scale set focused 1.2`; `services/ShellScale.qml`) scales the texts *and* the
shapes around them together. A font that runs wider or taller than Google Sans Flex at the
same pixel size can still be clipped or elided in the narrowest pills; that is the font's
measure, not a bug, and a narrower font or a bigger scale is the answer.

## How it works

- `appearance.shellFont` in `services/SettingsService.qml`: the family's name, `""` for the
  shell's own.
- `modules/common/functions/ShellFont.js` (no QML, tested under node): `resolve()` gives the
  family to use: the chosen one when it is installed (matched in any case, spelled as
  installed), else `DEFAULT_FAMILY`, Google Sans Flex.
- `modules/common/ThemeSet.qml`: `fontFamily` is
  `SF.resolve(SettingsService.get("appearance.shellFont"), Qt.fontFamilies(), defaultFontFamily)`.
  Every text in the shell reads it, as `font.family: mt.fontFamily` (the monitor's theme) or
  `Theme.fontFamily`, so this one property is the whole switch. A monitor with its own theme
  (`theme.perMonitor`) has its own ThemeSet, which reads the same setting: one font on every
  monitor.
- `fontStyleBold`, the style name bold texts ask for beside `font.weight: Font.ExtraBold`, is
  `ExtraBold` for Google Sans Flex (a variable font, where Qt doesn't always pick the instance
  from the weight alone) and `""` for any other font, which may have no style of that name: its
  weight then picks the face.
- The Settings section is in `modules/sekai/settings/SettingsPageDesktop.qml`. It reuses App
  fonts' pieces: `AppFontService.families` (from `fc-list`), `matches()` and `exact()`, and the
  same `SettingText` plus a `SettingChoice` of matches.

## When the font isn't there

A family that Qt can't find falls back to Google Sans Flex, not to Qt's own fallback font,
so a preset or a settings file from another machine never leaves the shell in a font nobody
chose. The setting keeps the name, so the font is used again once it is installed. The
Settings section says when this happens: "Not available to the shell, so it uses Google Sans
Flex".

`Qt.fontFamilies()` is what Qt can draw, and Qt reads the installed fonts once, when the
shell starts. A font installed while the shell runs is in the Settings' matches (they come
from `fc-list`) but falls back until the shell restarts (`qs -c sekaipop kill`, then start it,
or log out and in).

If Google Sans Flex itself is missing, the default is drawn in Qt's fallback, as before.

## What follows it, and what keeps its own font

Everything that is words follows the shell font: the bar in every style, the dock, the Quick
Panel, the Settings, Edit Desktop, the Apps screen and its cards, the lockscreen (both
looks), the clock and the other desktop widgets, notifications, OSDs, menus, the welcome
tour, the reload popup, the equalizer pad's canvas labels, and plugins (they read
`host.theme.fontFamily`; docs/PLUGINS.md). When this was written, 769 of the shell's 798 `font.family`
lines already read the theme's `fontFamily` (`mt.fontFamily`, `Theme.fontFamily` and the
like); of the other 29, four read the welcome tour's `WelcomeLetter.family`, which is
`Theme.fontFamily` too, and 25 are the deliberate ones below: the shell had a central property from the
start, and the work here was making it a setting. One text named no font at all (the
equalizer pad's "!" badge) and now reads it too.

These keep a font of their own, on purpose:

| What | Font | Why |
|---|---|---|
| Icons (`MaterialIcon.qml`'s glyph fallback, the welcome tour's big glyphs) | `iconFont`, Material Symbols Rounded | The icons are glyphs of that font; any other font has no such glyphs. |
| Code and machine text, 25 lines in 17 files: the reload popup's QML errors, commit hashes (About, plugin updates), plugin ids, keys, folders and repositories, plugin load errors, secrets, the Hyprland and keybind config lines to paste, `hyprpm` output, the clipboard preview, the colour card's values, the matugen controls' hex fields | `Theme.fontMono` (`"monospace"` on Linux; `"Menlo"` by default on macOS) | Columns and look-alike characters (`0`/`O`, `l`/`1`) matter in them, and code is expected in monospace. |
| ◀ ▶ ⚙ on the equalizer pad, the emoji in the emoji card | none named (Qt's fallback) | Symbols and emoji are drawn by whichever installed font has them; naming the shell font would only add a lookup. |

## macOS

On macOS, CoreText handles font resolution (`Theme.fontMono` defaults to `"Menlo"` instead of `fontconfig`'s `"monospace"`). Font rasterizer / CoreText antialiasing options can be toggled on the **Aqua** settings page.

The welcome tour's sticker letters ask Google Sans Flex's variation axes (`ROND`, `wdth`) by
name; another font without those axes ignores them, so its letters are the plain face.

## Presets

A desktop preset is a look, and the font is part of the look, so the shell font travels with
presets: `appearance.shellFont` is a plain Settings Panel key, not in
`DesktopPresetService`'s `keepExact` / `keepPrefix`. Saving a preset with a font picked keeps
the font; wearing it puts it back.

That has one consequence worth knowing: like every Settings Panel key, a preset that doesn't
hold the key wears its default. A preset saved with the shell's own font, or saved before this
setting existed, puts the shell's own font back when worn. That is the same rule as any other
look setting added after a preset was saved (docs: the header of `DesktopPresetService.qml`),
and it keeps the preset tick honest: a preset shows as worn only when the font is the one it
would put on. The other way (its own preset part that an older preset leaves alone, as the
lockscreen style does) would make the font differ between two wears of the same preset
depending on what was on before, and would double the preset's "is this the one I'm wearing"
digests (`liveDigests`, one per mix of optional parts) for one key.

App fonts are not in presets (`appFonts.` is in `keepPrefix`): they change your apps, not the
shell's look.

## Keeping it working

`tests/shell-font-test/shell_font_test.js` holds `ShellFont.js`'s rules, the wiring above, and
two guards that fail when a text stops following the shell font:

- **A family written out by hand.** Any `family:` / `font.family:` with a string other than
  `"monospace"`, a canvas `ctx.font` that doesn't take `fontFamily` or `iconFont` from the
  theme, `Qt.font(...)`, a `property string ...font...` / `...family...` holding a name, or the
  string `"Google Sans Flex"` anywhere but `ShellFont.js`. Read across the shell and
  `examples/plugins/`.
- **A text that names no family.** A `Text`, `TextInput`, `TextField`, `TextEdit`,
  `TextArea`, `TextMetrics` or `FontMetrics` without a `font.family` of its own is drawn in
  Qt's default font. Allowed, by file: the equalizer pad's three symbols, the emoji card's two
  emoji, and `SettingsMarquee.qml` (its font is an alias every user sets).

A new deliberate exception goes in the test's list *and* in the table above, with its reason.
