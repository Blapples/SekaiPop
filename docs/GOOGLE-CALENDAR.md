# Google Calendar

The calendar popup and the desktop calendar card can show your Google Calendar events next to
the entries you add on the card. Events from Google are read-only. It is **off by default**:
until you switch it on, nothing runs and nothing about Google is shown.

It reads Google through [gcalcli](https://github.com/insanum/gcalcli), a small command-line
program, so there is a one-time setup outside the shell.

## Set it up

1. **Install gcalcli** (from your distribution, or `pipx install gcalcli`). Check that
   `gcalcli --version` works in a terminal.
2. **Make your own Google OAuth client** (free, takes a few minutes). In the
   [Google Cloud console](https://console.cloud.google.com/): create a project, turn on the
   *Google Calendar API*, set up the OAuth consent screen (add yourself as a test user), then
   create an *OAuth client ID* of type *Desktop app*. Keep the client ID and the client secret.
3. **Sign in once** in a terminal:

   ```
   gcalcli --client-id=<your id>.apps.googleusercontent.com init
   ```

   It asks for the client secret and opens a browser to sign in. gcalcli remembers the login.
   `gcalcli agenda` should now list your events.
4. **Switch it on** in Settings > General > Google Calendar.

## The settings

| Setting | Meaning |
|---|---|
| Show Google Calendar | the switch (`google.enabled`), off by default |
| Calendars | names separated by commas, like `Work, Family`; empty reads all of them (`google.calendars`) |
| gcalcli path | only if gcalcli is not on the shell's PATH, for example `/home/you/.local/bin/gcalcli` (`google.gcalcliPath`) |

Changing the calendars or the path asks Google again a moment later.

## How it works

- One fetch for every calendar widget. It asks for last month up to 14 months ahead when you
  switch it on, then every 30 minutes, and when you press a refresh key (the round arrow beside
  "Events" in the popup, the sync key on the card's plate).
- The last answer is kept in its own file, `~/.local/state/sekaipop/google-agenda.tsv`, and read
  first, so your events are there at once after a restart and while offline. It is a cache: you
  can delete it. It is separate from `calendarcard.json`, which holds only the card's own entries.
- A failed refresh keeps the last good copy and says why in the popup and under the card's plate.

## Troubleshooting

**"gcalcli not found"**: gcalcli is not on the shell's PATH. Set its full path in Settings >
General > Google Calendar (`which gcalcli` in a terminal shows it).

**An authentication error**: sign in again with the `init` step above.

**Nothing shows**: check the switch is on, that `gcalcli agenda` lists events in a terminal,
and that the names under Calendars match your calendars exactly (`gcalcli list` shows them).

## For developers

- `services/GoogleCalendarService.qml` is the one implementation; `scripts/state/google-agenda-state.sh`
  runs gcalcli and keeps the copy (the answer never goes through an argument, so a large
  calendar has no size limit).
- The plain logic (the command, reading the answer, the entry shapes) is in
  `modules/sekai/bar/CalendarMath.js`, tested by `tests/calendar-test/google_calendar_test.js`;
  `tests/calendar-test/google_wiring_test.js` checks it is off by default and wired as described.
