// node tests/calendar-test/google_calendar_test.js
//
// The plain parts of Google Calendar (modules/sekai/bar/CalendarMath.js): the gcalcli command,
// reading what it printed (parseAgenda, agendaResult), and the shapes the popup and the desktop
// card want (googleEntries, mergeLocal, mergeDays).
const assert = require("assert")
const fs = require("fs")
const locate = require("../lib/locate")

// A QML library (.pragma library): run it as plain JS and take its functions.
const src = fs.readFileSync(locate("modules/sekai/bar/CalendarMath.js"), "utf8").replace(/^\.pragma.*$/m, "")
const CM = new Function(src + "\nreturn { splitCalendars, googleRange, gcalcliCommand, syncStamp, agendaResult, "
    + "parseAgenda, googleEntries, mergeLocal, mergeDays, GCAL_FAILED, GCAL_MISSING, GCAL_TIMEOUT, syncLabel, gcalError }")()

const tsv = lines => lines.join("\n") + "\n"
const H = "start_date\tstart_time\tend_date\tend_time\ttitle"

// ---- the calendar names ----
assert.deepStrictEqual(CM.splitCalendars(""), [], "nothing typed: every calendar")
assert.deepStrictEqual(CM.splitCalendars(undefined), [])
assert.deepStrictEqual(CM.splitCalendars("Work"), ["Work"])
assert.deepStrictEqual(CM.splitCalendars(" Work ,Family,, Work , Birthdays "), ["Work", "Family", "Birthdays"], "trimmed, no empty, no repeats")
assert.deepStrictEqual(CM.splitCalendars("Work\nFamily"), ["Work", "Family"], "a new line also separates")
assert.deepStrictEqual(CM.splitCalendars("Team calendar"), ["Team calendar"], "a space is part of a name")

// ---- the range: last month to 14 months ahead ----
assert.deepStrictEqual(CM.googleRange(new Date(2026, 11, 13)), { from: "2026-11-01", to: "2028-02-01" })
assert.deepStrictEqual(CM.googleRange(new Date(2026, 0, 31)), { from: "2025-12-01", to: "2027-03-01" }, "from the 31st no month is skipped")

// ---- the command ----
assert.deepStrictEqual(CM.gcalcliCommand("/s/state.sh", "gcalcli", [], "2026-11-01", "2028-02-01"),
    ["sh", "/s/state.sh", "fetch", "gcalcli", "--nocolor", "agenda", "--tsv", "2026-11-01", "2028-02-01"])
assert.deepStrictEqual(CM.gcalcliCommand("/s/state.sh", "/home/me/.local/bin/gcalcli", ["Work", "Team calendar"], "a", "b"),
    ["sh", "/s/state.sh", "fetch", "/home/me/.local/bin/gcalcli", "--calendar=Work", "--calendar=Team calendar",
     "--nocolor", "agenda", "--tsv", "a", "b"], "one --calendar=NAME per name, each its own argument (no quoting)")
assert.deepStrictEqual(CM.gcalcliCommand("/s", "gcalcli", ["-x"], "a", "b")[4], "--calendar=-x",
    "a name starting with - stays a name, not an option")

// ---- what the script printed ----
assert.strictEqual(CM.syncStamp("# synced 09:05\n" + H), "09:05")
assert.strictEqual(CM.syncStamp("nothing"), "")
assert.strictEqual(CM.syncStamp("# synced 9:5"), "", "not a time")
assert.strictEqual(CM.syncStamp("# synced 2026-12-14 09:05\n" + H), "2026-12-14 09:05", "the stamp carries the date")

// ---- "Synced ..." says the day unless it was today ----
assert.strictEqual(CM.syncLabel("2026-12-16 14:05", new Date(2026, 11, 16, 20)), "14:05", "today: the time alone")
assert.strictEqual(CM.syncLabel("2026-12-14 09:05", new Date(2026, 11, 16)), "Dec 14, 09:05", "days ago: the day too")
assert.strictEqual(CM.syncLabel("2025-12-31 23:59", new Date(2026, 0, 2)), "Dec 31 2025, 23:59", "another year: the year too")
assert.strictEqual(CM.syncLabel("09:05", new Date(2026, 11, 16)), "09:05", "a copy kept before the date was written")
assert.strictEqual(CM.syncLabel("", new Date()), "")

let r = CM.agendaResult(CM.GCAL_MISSING + "\n")
assert.ok(!r.ok && r.error === "gcalcli not found", "gcalcli is not installed: said plainly, not as 'sh: line 1: gcalcli: command not found'")
assert.deepStrictEqual(r.agenda, {})

r = CM.agendaResult("Something odd happened\n" + CM.GCAL_FAILED + "\n")
assert.ok(!r.ok)
assert.strictEqual(r.error, "Something odd happened", "gcalcli's own line when it is a plain one")
r = CM.agendaResult(CM.GCAL_FAILED + "\n")
assert.strictEqual(r.error, "gcalcli failed", "failed with nothing to say")
r = CM.agendaResult("x".repeat(300) + "\n" + CM.GCAL_FAILED)
assert.ok(r.error.length <= 140 && r.error.endsWith("..."), "a long message is cut")
r = CM.agendaResult(CM.GCAL_TIMEOUT + "\n")
assert.ok(!r.ok && /in time/.test(r.error), "a timeout is said as one")

// ---- gcalcli fails with a Python traceback: never show its first line ----
const tb = (last) => ["Traceback (most recent call last):",
    '  File "/usr/bin/gcalcli", line 8, in <module>',
    "    sys.exit(main())",
    "             ^^^^^^",
    '  File "/usr/lib/python3.13/site-packages/gcalcli/cli.py", line 120, in main',
    "    gcal = GoogleCalendarInterface(...)", last].join("\n") + "\n" + CM.GCAL_FAILED + "\n"
r = CM.agendaResult(tb("google.auth.exceptions.RefreshError: ('invalid_grant: Token has been expired or revoked.', {'error': 'invalid_grant'})"))
assert.ok(!/Traceback/.test(r.error), "not 'Traceback (most recent call last):'")
assert.strictEqual(r.error, "Sign-in expired: run gcalcli init", "an expired sign-in says to sign in again")
r = CM.agendaResult(tb("gcalcli.exceptions.ReadonlyError: Not yet authenticated. Run `gcalcli init`"))
assert.strictEqual(r.error, "Not signed in: run gcalcli init", "never signed in: says to run gcalcli init")
r = CM.agendaResult(tb("httplib2.error.ServerNotFoundError: Unable to find the server at oauth2.googleapis.com"))
assert.strictEqual(r.error, "Offline: couldn't reach Google", "offline is said plainly")
r = CM.agendaResult(tb("gcalcli.exceptions.GcalcliError: Calendar \"Wrok\" not found"))
assert.strictEqual(r.error, 'GcalcliError: Calendar "Wrok" not found', "anything else: the exception line, without its module path")
r = CM.agendaResult(CM.GCAL_MISSING + "\n")
assert.strictEqual(r.error, "gcalcli not found")

r = CM.agendaResult("")
assert.ok(!r.ok && r.error === "No answer from gcalcli", "no answer at all is an error, not an empty calendar")
r = CM.agendaResult("some warning, but no stamp\n")
assert.ok(!r.ok)

r = CM.agendaResult("# synced 12:30\n")
assert.ok(r.ok && r.error === "" && r.syncedAt === "12:30", "a calendar with nothing in it is fine")
assert.deepStrictEqual(r.agenda, {})

r = CM.agendaResult(tsv(["# synced 08:15", H, "2026-11-12\t09:30\t2026-11-12\t10:00\tStandup"]))
assert.ok(r.ok && r.syncedAt === "08:15")
assert.deepStrictEqual(r.agenda["2026-11-12"], [{ title: "Standup", time: "09:30", end: "10:00", allDay: false }])

// ---- reading the tsv ----
let a = CM.parseAgenda(tsv([
    H,
    "2026-11-12\t14:00\t2026-11-12\t15:00\tDentist",
    "2026-11-12\t\t2026-11-13\t\tBirthday",             // all day: the end is the day after
    "2026-11-12\t09:00\t2026-11-12\t09:30\tStandup",
]))
assert.deepStrictEqual(Object.keys(a), ["2026-11-12"], "an all-day event ends the day BEFORE its end date")
assert.deepStrictEqual(a["2026-11-12"].map(e => e.title), ["Birthday", "Standup", "Dentist"], "all-day first, then by time")
assert.strictEqual(a["2026-11-12"][0].allDay, true)
assert.strictEqual(a["2026-11-12"][1].allDay, false)

a = CM.parseAgenda(tsv(["2026-11-12\t\t2026-11-15\t\tTrip"]))
assert.deepStrictEqual(Object.keys(a).sort(), ["2026-11-12", "2026-11-13", "2026-11-14"], "a three-day all-day event touches three days")

a = CM.parseAgenda(tsv(["2026-11-12\t22:00\t2026-11-13\t00:00\tLate film"]))
assert.deepStrictEqual(Object.keys(a), ["2026-11-12"], "a timed event ending at midnight does not touch the next day")
a = CM.parseAgenda(tsv(["2026-11-12\t22:00\t2026-11-13\t01:00\tNight shift"]))
assert.deepStrictEqual(Object.keys(a).sort(), ["2026-11-12", "2026-11-13"], "but one that ends after it does")

a = CM.parseAgenda(tsv(["2026-02-27\t\t2026-03-02\t\tAcross the month end"]))
assert.deepStrictEqual(Object.keys(a).sort(), ["2026-02-27", "2026-02-28", "2026-03-01"], "across a month end")

a = CM.parseAgenda(tsv(["2026-01-01\t\t2027-01-01\t\tAll year"]))
assert.strictEqual(Object.keys(a).length, 61, "one event spreads over at most 61 days")

a = CM.parseAgenda("2026-11-12\t09:00\t2026-11-12\t10:00\tWindows\r\n")
assert.strictEqual(a["2026-11-12"][0].end, "10:00", "CRLF line ends")
a = CM.parseAgenda(tsv(["2026-11-12\t09:00\t2026-11-12\t10:00\t"]))
assert.strictEqual(a["2026-11-12"][0].title, "(no title)")
a = CM.parseAgenda(tsv(["2026-11-12\t09:00\t2026-11-12\t10:00\tTitle\textra\tcolumns"]))
assert.strictEqual(a["2026-11-12"][0].title, "Title", "more columns are ignored")

assert.deepStrictEqual(CM.parseAgenda(tsv([H, "# synced 12:00", "WARNING: something", "", "2026-13-99 not a line", "a\tb\tc"])), {}, "header, comments, warnings and junk are skipped")
assert.deepStrictEqual(CM.parseAgenda(""), {})
assert.deepStrictEqual(CM.parseAgenda(null), {})

// ---- Google's entries in the desktop card's shape ----
const agenda = {
    "2026-11-12": [
        { title: "Birthday", time: "", end: "", allDay: true },
        { title: "Standup", time: "09:00", end: "09:30", allDay: false }
    ],
    "2026-11-13": [{ title: "Trip", time: "", end: "", allDay: true }]
}
let g = CM.googleEntries(agenda, 2)
assert.strictEqual(g.length, 3)
assert.deepStrictEqual(g[1], {
    id: "g:2026-11-12:1", title: "Standup", date: "2026-11-12", time: "09:00", note: "until 09:30",
    color: 2, kind: "event", done: false, google: true
})
assert.strictEqual(g[0].time, "", "all day: no time")
assert.strictEqual(g[0].note, "", "and no 'until'")
assert.strictEqual(new Set(g.map(e => e.id)).size, 3, "ids are unique")
assert.deepStrictEqual(CM.googleEntries(null, 0), [])
assert.deepStrictEqual(CM.googleEntries({}, 0), [])

// ---- the popup: Google's map plus the card's own entries ----
const before = JSON.stringify(agenda)
const own = [
    { title: "Pay rent", date: "2026-11-12", time: "08:00", done: false },
    { title: "Call mum", date: "2026-11-14", time: "", done: false },
    { title: "Done thing", date: "2026-11-12", time: "07:00", done: true },
    { title: "From Google", date: "2026-11-12", time: "06:00", done: false, google: true },
    { title: "Bad date", date: "soon", time: "", done: false },
    null
]
let m = CM.mergeLocal(agenda, own)
assert.deepStrictEqual(m["2026-11-12"].map(e => e.title), ["Birthday", "Pay rent", "Standup"], "all-day first, then by time; done, Google's own and bad ones left out")
assert.deepStrictEqual(m["2026-11-14"], [{ title: "Call mum", time: "", end: "", allDay: true }], "an entry with no time is all day")
assert.deepStrictEqual(m["2026-11-13"], agenda["2026-11-13"])
assert.strictEqual(JSON.stringify(agenda), before, "the input is not changed")
assert.deepStrictEqual(CM.mergeLocal(null, null), {})
assert.deepStrictEqual(CM.mergeLocal({}, [{ title: "", date: "2026-01-01", time: "10:00" }])["2026-01-01"][0].title, "(no title)")

// ---- the desktop card: its day map plus Google's entries ----
const local = { "2026-11-12": [{ id: "a", title: "Pay rent", date: "2026-11-12", time: "08:00" }] }
const gl = CM.googleEntries(agenda, 0)
let d = CM.mergeDays(local, gl)
assert.deepStrictEqual(d["2026-11-12"].map(e => e.title), ["Birthday", "Pay rent", "Standup"], "no time sorts first, then by time")
assert.deepStrictEqual(d["2026-11-13"].map(e => e.title), ["Trip"])
assert.strictEqual(local["2026-11-12"].length, 1, "the card's own map is not changed")
assert.deepStrictEqual(CM.mergeDays(local, []), local, "nothing from Google: the same days")
assert.deepStrictEqual(CM.mergeDays(null, null), {})

console.log("google_calendar_test: ok")
