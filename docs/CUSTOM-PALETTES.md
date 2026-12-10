# Named custom palettes

The Palette tool's **Apply to theme** used to keep exactly one custom palette: every Apply
replaced it. Now it keeps any number of them, each under a name you choose, each a theme of
its own. Issue [#164](https://github.com/Blapples/SekaiPop/issues/164).

## Using it

- **Make one:** open the Palette tool (Settings > Quick > Colours > Palette tool, or
  `qs -c sekaipop ipc call palette toggle`), get five colours you like, press **Apply to
  theme**. A row asks for a name, with the next free **Custom 1**, **Custom 2**... ready to
  keep. **Apply as new** (or Enter) saves it under that name and wears it. Esc or **Cancel**
  leaves the theme alone.
- **Replace:** while the shell wears one of your palettes, the same row also offers
  **Replace <name>**, which gives the strip's colours to that palette instead of making a
  new one (what Apply always did before).
- **Colours you already saved:** if a saved palette has exactly the strip's colours, Apply
  just wears it; no name is asked and no copy is made.
- **The desktop widget's Apply key** asks nothing: new colours are saved as the next
  **Custom <n>**. Rename it in the tool.
- **Wear one:** they are listed after Wallpaper (matugen) in every theme picker: in Edit
  Desktop's THEME tab under a **CUSTOM** divider, and in Settings > Quick > Colours. With
  one theme per monitor on (docs/PER-MONITOR-THEME.md), a monitor can wear one too.
- **Rename and delete:** the tool's **YOUR PALETTES** row lists them (a tick on the one
  being worn). Clicking one puts its colours on the strip (nothing about the theme changes).
  On hover, the pencil turns its name into a field (Enter keeps it, Esc leaves it; a name
  another palette has, or an empty one, turns red and is not kept). The bin asks first: the
  chip turns red and says DELETE?, and only a second press on it deletes. It lapses after
  about three seconds, or when the mouse leaves.
- **ipc:**
  - `qs -c sekaipop ipc call theme palettes` lists them, one per line: `<id>\t<name>`.
  - `qs -c sekaipop ipc call theme set custom-2` wears one by id, like any theme;
    `ipc call theme set "Late night"` by its name (case ignored). An id wins over a name.
  - `ipc call theme list` and `ipc call theme cycle` include them, after Matugen.
  - Renaming and deleting are in the tool only.

## Storage

`${XDG_STATE_HOME:-~/.local/state}/sekaipop/custom-palettes.json`, written whole by
`scripts/state/theme-state.sh save-palettes <json>` (to a temp file, then moved over):

```json
{ "v": 1, "next": 3, "palettes": [
  { "id": "custom", "name": "Custom palette", "colors": ["#555473", "#6e6d94", "#04feee", "#00ffcb", "#d9fff6"] },
  { "id": "custom-2", "name": "Late night", "colors": ["#1b1a2b", "#43285f", "#c08cf2", "#e2b5ff", "#fbf4ff"] }
] }
```

It is read synchronously when `ThemeService` starts (`bootCustom()`), before the saved theme
id comes back from `theme-state.sh load`, so a saved custom id finds its row and is kept.
A file that does not parse is treated as missing (see Migration); the next change writes a
good one over it.

The rules live in `modules/common/functions/CustomPalettes.js`, pure functions that
`ThemeService.qml` calls and the tests run in node.

## Ids and names

- An **id** is the theme id saved everywhere a theme is: the theme file, the
  `theme.screens` setting, desktop presets, ipc. It never changes, so renaming a palette
  changes nothing that wears it.
- **`custom`** is the id of the one palette from before (Migration). Every palette made
  since is **`custom-<n>`**, from `next`, which only ever goes up: an id is never given to a
  different palette, even after its own was deleted, so a stale reference can't pick up
  someone else's colours.
- A **name** is what people read. One line, at most 40 characters, kept unique (case
  ignored) so two picker rows never read the same: a new palette whose name is taken gets a
  number after it ("Sunset 2"); a rename to a taken name is refused.
- The colours worn are `PaletteMath.toShell(colors)`, as before: the same function the
  tool's live preview draws with.

## Migration

Nothing an existing user had changes or vanishes:

- With no `custom-palettes.json` yet, the old `custom-palette` file (five colours, written
  by the old `save-custom`) becomes the first named palette: id **`custom`**, name
  **Custom palette**, the same colours. So a saved theme `custom`, a monitor wearing
  `custom` and a preset wearing `custom` all go on wearing the same colours.
- Nothing is written at startup. The new file appears the first time a palette is made,
  renamed or deleted, and from then on it is the only one read.
- The old `custom-palette` file is never written or deleted (`theme-state.sh load-custom`
  still prints it). Going back to an older SekaiPop reads it as before; palettes made since
  are not visible there.
- `theme-state.sh save-custom` is gone: nothing writes the old file any more.

## Deleting

- The palette goes from the file and from every picker. Its id is not reused.
- **The shell wearing it** goes back to the default theme, **Virtual Singer**. (Not "the
  previous theme": nothing remembers one reliably across restarts, and a fixed answer is
  easier to predict.)
- **A monitor wearing it** loses its own choice and follows the main monitor again (its
  `theme.screens` entry is removed; one left over would be ignored anyway, as an id that
  is not a theme).
- The Palette tool's Undo no longer offers a deleted palette.
- **Presets** that wore it keep their own copy of its colours (below), so wearing one of
  them brings the palette back.

## Desktop presets

A preset's `theme` part carries, besides `group` and `mode`, the palettes it wears, as it
carries its own copies of pictures:

```json
"theme": { "group": "custom-2", "mode": "dark",
  "palettes": { "custom-2": { "name": "Late night", "colors": ["#1b1a2b", "..."] } } }
```

- **Saving:** every custom palette worn by the main theme or by a monitor in
  `theme.screens` (counted even with one theme per monitor off, since the preset keeps
  that setting either way). A preset wearing no custom palette has no `palettes` key and
  reads exactly as before.
- **Wearing** (`DesktopPresetService.wear()`, after the settings, which hold the monitors'
  choices; `ThemeService.adoptPalettes()`): each palette the preset carries is matched here,
  in this order:
  1. a palette here with **the same colours**: that one, whatever it is called or numbered
     now (renamed since, or made on this machine under another id);
  2. else, **the preset's id is free** here (the palette was deleted, or this machine never
     had it): it comes back under that id, with the preset's name (made unique), and
     `next` moves past it;
  3. else (the id is a different palette here): a **new** palette with a new id.

  The main theme and any monitor wearing a preset id are then moved to the id it got here.
  Your own palettes are never recoloured by a preset.
- **A preset from before this change** has no `palettes`: it wears `custom` as it always
  did, which is the migrated palette (if it still exists; otherwise the theme stays as it
  is, as before when there was no custom palette).
- **"This is the preset you're wearing" (the tick):** custom palettes are compared by their
  colours, not by id or name (`CustomPalettes.forDigest`), so a preset worn on another
  machine, or after a rename, still gets its tick.
- The preset's tile on the PRESETS tab is drawn in the colours the preset carries.

## Files

- `modules/common/functions/CustomPalettes.js` (new): the store, ids, names, migration,
  presets' part, adopt, the digest form.
- `services/ThemeService.qml`: `customStore`, `customGroups` (rows of `groups` with
  `custom: true`), `applyPalette(colors, name, replaceId)`, `renameCustom`, `deleteCustom`,
  `adoptPalettes`, the ipc `palettes` and `set <name>`.
- `scripts/state/theme-state.sh`: `save-palettes` / `load-palettes`.
- `services/PaletteService.qml`: `apply(name, replaceId)`, `saved`, `matchId`, `wornId`,
  `nextName`, `renameSaved`, `deleteSaved`.
- `modules/sekai/palette/PaletteTool.qml`: the name row and YOUR PALETTES;
  `PaletteSaved.qml` (new): one saved palette, with rename and delete.
- `modules/sekai/editMode/EditThemeBoard.qml`: the CUSTOM divider.
- `services/DesktopPresetService.qml`, `modules/sekai/editMode/EditPresetBoard.qml`: presets.

## Tests

- `tests/custom-palettes-test/custom_palettes_unit.js`: `CustomPalettes.js` in node:
  colours parse like `PaletteMath.parse`, ids, names, migration, a messy file cleaned,
  add / rename / recolor / remove, ids never reused, presets' part, adopt's three cases,
  the digest form.
- `tests/custom-palettes-test/theme_palettes_test.js`: `theme-state.sh save-palettes` /
  `load-palettes` for real in a temp folder; `ThemeService`'s palette functions cut out of
  the `.qml` and run against fakes (migration at startup, Apply, Replace, rename, delete
  with its fallbacks); a preset saved on one machine and worn on another; and the wiring.
- `tests/palette-test/palette_source_test.js`: the tool's rule (looking never changes the
  theme) with the new Apply flow.
- The three preset tests that cut `digestOf` out of the service load the library through
  `tests/lib/custompalettes.js`.

Not tried on a live Quickshell: see docs/DEVLOG.md.
