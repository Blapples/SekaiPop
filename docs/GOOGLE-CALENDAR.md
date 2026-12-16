# Google Calendar

The calendar popup and the desktop calendar card can show your Google Calendar events next to
the entries you add on the card. Events from Google are read-only: on the card they have no
Done, Edit or Delete (change them in Google Calendar). It is **off by default**: until you switch
it on, gcalcli never runs and no Google event is shown.

The popup's **Events** section is there with Google off too, whenever the desktop card has
entries of its own: the card's entries show in the popup, with a dot under their days. That part
needs no setup and asks nothing of Google.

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
  first, so your events are there at once after a restart and while offline. It holds your
  events' titles, so only you can read it (mode 600), and switching Google Calendar off deletes
  it. It is a cache: you can delete it. It is separate from `calendarcard.json`, which holds only
  the card's own entries.
- "Synced 14:05" in the popup is today's time; a copy from another day says the day too
  ("Synced Dec 14, 09:05"), so an old copy doesn't pass for a fresh one.
- gcalcli gets 60 seconds to answer (`timeout`, when installed); a dead network otherwise keeps
  it waiting about a minute per try.
- A failed refresh keeps the last good copy and says why in the popup and under the card's plate.

## When it fails

The popup (and the card, after "Google:") says what went wrong in a few words:

**"gcalcli not found"**: gcalcli is not on the shell's PATH. Set its full path in Settings >
General > Google Calendar (`which gcalcli` in a terminal shows it).

**"Not signed in: run gcalcli init"**: gcalcli has no login yet. Do the `init` step above.

**"Sign-in expired: run gcalcli init"**: Google refused the saved login (it expired, or access
was revoked; a consent screen still in *Testing* lets a login live 7 days). Do the `init` step
again.

**"Offline: couldn't reach Google"** or **"No answer in time (offline?)"**: no network, or Google
didn't answer within 60 seconds. The last copy stays; it asks again at the next refresh.

Anything else is the last line of gcalcli's own error (the exception, not the traceback's
first line); `gcalcli agenda` in a terminal shows all of it.

**Nothing shows**: check the switch is on, that `gcalcli agenda` lists events in a terminal,
and that the names under Calendars match your calendars exactly (`gcalcli list` shows them).

## For developers

- `services/GoogleCalendarService.qml` is the one implementation; `scripts/state/google-agenda-state.sh`
  runs gcalcli and keeps the copy (the answer never goes through an argument, so a large
  calendar has no size limit).
- The plain logic (the command, reading the answer and its errors, the "Synced" label, the entry
  shapes) is in
  `modules/sekai/bar/CalendarMath.js`, tested by `tests/calendar-test/google_calendar_test.js`;
  `tests/calendar-test/google_wiring_test.js` checks it is off by default and wired as described.
- Calendar names go to gcalcli as `--calendar=NAME`, one argument each, so a name starting
  with `-` is never read as an option.
- The service watches `google.calendars` as its raw string: `SettingsService.change()` replaces
  every value on each save, so a list rebuilt from it would refetch on any setting changed.
