# Calendar card: the disc size

The desktop calendar card has three sizes: **full**, **2 x 2** (the footprint the clock, user card
and weather card share) and **disc**, a small round plate with just today's weekday and date.

A small round key in the card's top-left corner steps through them, one click each:

full -> 2 x 2 -> disc -> full

It rests faded and turns solid when the pointer is over it. The disc has no housing around it, so
it is 84 x 84 design pixels (scaled like the rest of the shell). The size is saved with the card's
other state (`CalendarCardService.tiny`), so a reload keeps it. In Edit Desktop the size key on the
selected card still flips full and 2 x 2 as before.

## For developers

- `CalendarCardWidget.qml`: `cycleSize()` is the corner key's step; `card.tiny` sets the geometry
  (no inset, no housing), and `tinyFace` is the disc itself.
- `tests/calendar-card-test/disc_size_test.js` checks the cycle and what shows on the disc.
