# Settings: a change made while the shell starts

Every option the Settings Panel owns lives in `~/.config/sekaipop/settings.json`, which keeps
only what differs from the defaults (`services/SettingsService.qml`, saved through
`scripts/state/settings-state.sh`). The shell reads that file when it starts, by running the
script, so there is a moment, usually a few milliseconds, when the options are still at their
defaults. Anything can change an option in that moment: an `exec-once` running
`qs -c sekaipop ipc call bar hide`, a keybind pressed while the shell comes up, a desktop preset
worn at startup.

## What went wrong

Such a change used to set `touched`, and the load skipped the file when `touched` was set, so
that a load arriving late couldn't undo something the user had just done. But the change was
also saved at once, on top of the defaults, so the save wrote a file holding that one option and
nothing else. Every other option was back at its default from then on, with nothing to show why:
a `settings.json` reading `{"bar.visible":false}` is what it left.

A second, smaller way in: `loaded` was also set from the load's `onExited`, which can come
before the file's text has been handed to `onStreamFinished`. A change in that gap was saved
over a file that had not been read yet.

## What it does now

- **Before the file is read** (`fileRead` false), a change (`set`, `toggle`, `applyPreset`,
  `reset`) shows at once, as before, but is not saved. The call itself is kept in `early`.
- **When the file has been read** (`finishLoad`, from `onStreamFinished` only, which comes for an
  empty or missing file too), `values` starts again from the defaults, takes the file's values,
  and every kept call is made again, in order, on top of them. Those calls save, so the file
  ends up with everything it had plus the early changes.
- A kept `toggle` is made again as a toggle: it flips what the file says, not the default it
  flipped the first time. A kept `set` to an option's default still wins over the file.
- `loaded` turns true only after that, so a service that waits for it (wallpaper, idle, app
  fonts, the icon cursor, pinned apps) reads the final values, not the file's without the early
  changes.

## The safety net

`settings-state.sh save` keeps the file it replaces as `settings.json.bak`. One generation only:
it is there so a save that went wrong can be undone right after, with

```sh
mv ~/.config/sekaipop/settings.json.bak ~/.config/sekaipop/settings.json
```

and then a shell restart. A file that could not be read (not JSON) is replaced by the next save
too; its contents are in the `.bak` until the save after that.

## Tests

`tests/settings-test/early_changes_unit.js` runs the real functions against a fake service: the
case above, a toggle, a reset and a preset before the load, no file, an unreadable file, and the
wiring (the load finishes from `streamFinished` only). `tests/config-dir-test/config_dir_test.js`
checks the `.bak`.
