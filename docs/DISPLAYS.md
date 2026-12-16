# Displays

Settings > Hyprland > Displays turns screens on and off, and sets their mode, scale and
place. Issue [#109](https://github.com/Blapples/SekaiPop/issues/109) is why this page exists.

## How it works

- `services/DisplayService.qml` reads the screens with `hyprctl -j monitors all` (a screen
  that is off is listed too, with `disabled: true`), keeps a draft of your changes, and on
  **Apply** hands them to `scripts/hyprland/displays.sh apply`. A 15 s countdown follows:
  **Keep** writes them with `displays.sh save` into `~/.config/hypr/monitors.lua`, and no
  answer (a black screen, say) re-applies the screens as they were (`revert()`).
- `displays.sh apply` runs one `hyprctl eval "hl.monitor({ ... })"` per screen, the ones
  coming on first and the ones going off after, so there is never no screen on. A screen
  going off is parked past the right edge of the others.
- `displays.sh save` writes `monitors.lua` in the shape nwg-displays uses, keeping the lines
  of an existing block it doesn't own (transform, vrr, ...), with the old file as
  `monitors.lua.bak`.

## The one rule that matters

**A rule that turns a screen on says `disabled = false`.** Hyprland (seen on 0.56.2, Lua
config) keeps a screen's earlier `disabled = true` when a later `hl.monitor` for it leaves
the field out: the mode, place and scale change, the screen stays dark. Before this, a
screen turned off from the card could not be turned back on in the same session, and the
countdown's revert could not bring it back either. Changing the scale of a screen that is
on, any number of times, was never affected.

Checked on two real monitors (DP-3 and DP-2): with the field, off and on again twice in a
row; without it, off and never back.

Tests: `tests/display-test/displays_script_test.js` (the script against a fake `hyprctl`),
`display_unit.js` and `service_sim.js` (the maths and the service).

## hyprmon as the display handler

Settings > Hyprland > Displays > **Display handler** picks who keeps the monitor setup:
**SekaiPop** (the card writes `monitors.lua`, as above) or **hyprmon**
([erans/hyprmon](https://github.com/erans/hyprmon), PR
[#167](https://github.com/Blapples/SekaiPop/pull/167)). The choice shows only when hyprmon
is installed. With hyprmon, the card lists hyprmon's profiles (`~/.config/hyprmon/profiles`)
and applies, saves, renames, deletes and reorders them; Keep saves the screens into the
profile picked under **Keep saves to** (or nowhere, for this session only), and hyprmon
writes the profile in use to `~/.config/hypr/hyprmon.lua`. **Switch by itself** puts on the
best profile when screens are plugged in or out, and whatever happens the shell never
leaves every screen off: if a switch or a failed apply leaves no screen lit, it turns the
laptop's own panel (or the first screen) back on and says so. The card shows one screen's
settings at a time (pick it under Screen, or click it in the layout). `services/HyprmonService.qml`, `scripts/hyprland/hyprmon.sh` and
`modules/common/functions/HyprmonMath.js` do the work.

### Which file wins

`hyprland.lua` loads `monitors.lua`, and hyprmon adds `require("hyprmon")` at its end the
first time it applies a profile, so `hyprmon.lua` loads later and wins screen by screen.
Both would apply on every reload, so the handler that is not chosen has its file set aside
by `scripts/hyprland/display-handler.sh`:

| Handler  | Loaded                                            | Set aside                                  |
| -------- | ------------------------------------------------- | ------------------------------------------ |
| SekaiPop | `monitors.lua`; `hyprmon.lua` is a stand-in that sets nothing | hyprmon's rules in `hyprmon.lua.sekaipop-off` |
| hyprmon  | `hyprmon.lua`                                     | SekaiPop's layout in `monitors.lua.hyprmon-off` |

Switching to SekaiPop with no `monitors.lua` saved yet writes one from the screens as they
are now; one from another desk is kept, and the card offers to save the screens as they
are. Switching back brings each set-aside file back. Running hyprmon by hand while
SekaiPop is the handler writes a new `hyprmon.lua`, and that wins as it always did.

### Changing the handler

Change it from the card. The files also follow the setting wherever else it changes (since
the follow-ups to #167): `ipc call options set display.handler hyprmon`, Settings >
General's reset (back to SekaiPop), or anything else that writes the setting runs
`display-handler.sh` for the new handler, so `hyprmon.lua` is never left loaded while the
shell thinks SekaiPop keeps the screens. Desktop presets never carry `display.*`: wearing one
leaves the handler and Switch by itself as they are. At login the files are taken as they
are, so a `hyprmon.lua` written by hand is not set aside.

If the setting says hyprmon but hyprmon is not found (uninstalled, or installed with
`go install` into a folder the shell's PATH lacks; `~/go/bin`, `$GOBIN` and `$GOPATH/bin`
are looked in too), the card keeps the handler choice with a note, so you can switch back to
SekaiPop, and Keep saves nothing: a `monitors.lua` written then would be overridden by
`hyprmon.lua`.

### Profile names

hyprmon takes any name, so a profile made in its own app may be "Laptop (solo)", "Büro" or
"Desk+TV". The card and the scripts take the same: only an empty name, a `/`, a leading `.`
and control characters are refused (names go to the scripts as arguments, never through a
shell). A refused apply says why, and still runs the no-screen check. A new profile goes
last in the order, after profiles that `.profile_order` does not name.

### Re-running install.sh

`install.sh` builds a fresh `~/.config/hypr` and keeps your `monitors.lua`. It also carries
over `hyprmon.lua`, `hyprmon.lua.sekaipop-off` and `monitors.lua.hyprmon-off`
(`display-handler.sh carry`), and puts hyprmon's `require("hyprmon")` line back at the end
of the new `hyprland.lua` when the old one had it or `hyprmon.lua` holds hyprmon's rules.
With hyprmon as the handler, no fresh `monitors.lua` is made (SekaiPop's is set aside as
`monitors.lua.hyprmon-off`). Before this, a re-run with hyprmon as the handler dropped
hyprmon's line and made a new `monitors.lua`, so the screens came back with the
installer's layout and not the profile.

Tests: `display_handler_test.sh` (the file moves and `carry`), `hyprmon_script_test.sh`
(`hyprmon.sh` against a throwaway folder and a fake `hyprmon`), `hyprmon_unit.js`
(matching, names, Keep's target), `hyprmon_queue_sim.js` (the command queue),
`hyprmon_handler_sim.js` (the files following the setting, presets, apply), and
`hyprmon_card_test.js` (the card's wiring, read from the source).

## macOS

Display layout, scaling, and refresh-rate arrangement are managed by **System Settings > Displays** on macOS (the `hyprmon` card is hidden on macOS). Display **ColorSync** profiles and reference presets are exposed on the **Aqua** settings page via `Quickshell.Cocoa.ColorProfile`.
