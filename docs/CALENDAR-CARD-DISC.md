# Calendar card: the disc size

The desktop calendar card has three sizes: **full**, **2 x 2** (the footprint the clock, user card
and weather card share) and **disc**, a small round plate with just today's weekday and date.

Pick one in any of three places:

- **Settings > Desktop > Calendar card size**: Full, 2 x 2 or Disc.
- **Edit Desktop**: select the card and press its size key (top-right corner). Each press steps
  full -> 2 x 2 -> disc -> full, and the chip names the size it became.
- **ipc**: `qs -c sekaipop ipc call calendarcard size full|2x2|disc`, or `toggleSize` for one step.

There is no size key on the normal desktop: like every card's, it only shows in Edit Desktop
(`editMode/SizeKey.qml`). The disc has no housing around it, so it is 84 x 84 design pixels
(scaled like the rest of the shell). It shows nothing else and has nothing to click; drag, lock,
scale, monitors and Focus Mode work as for the other sizes.

## Saved how

The disc is saved as a flag beside the size, not as a third size: `size: "2x2"` plus `tiny: true`
in the card's state (`~/.local/state/sekaipop/calendarcard.json`). A shell from before the disc reads
that as 2 x 2, rather than as an unknown size it would turn into full. A desktop preset carries
both, and a preset saved before the disc existed is not a disc (`before: { tiny: false }` in
`services/PresetWidgets.qml`).

## For developers

- `services/CalendarCardService.qml`: `setSize("full" | "2x2" | "disc")` sets `size` and `tiny`
  together (asking for 2x2 on a disc leaves the disc; it used to return early because the size was
  already 2x2). `toggleSize()` is the three-step cycle. `face` ("full" | "2x2" | "disc") is the one
  name Settings and the size key read.
- `modules/sekai/desktopWidgets/CalendarCardWidget.qml`: `card.tiny` sets the geometry (no inset,
  no housing) and `tinyFace` is the disc itself.
- `sekaipop/tests/calendar-test/disc_size_test.js` runs `setSize` / `toggleSize` cut out of the
  service and checks the card, Settings, the ipc and the preset entry.
