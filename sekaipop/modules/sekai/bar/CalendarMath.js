.pragma library

// Pure date math for CalendarPopup.qml — no QML, no Quickshell, so it can
// be checked on its own. Everything leans on JavaScript's own Date, which
// already knows month lengths and leap years (new Date(2026, 1, 29) is
// simply March 1st), so there are no month-length tables to get wrong.

// Sunday-first names; weekdayLabels() rotates them to the week's start.
var DAY_NAMES = ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"];
var DAY_LONG = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];

// firstDay: 1 = the week starts on Monday, 0 = on Sunday.
function weekdayLabels(firstDay) {
    var out = [];
    for (var i = 0; i < 7; i++)
        out.push(DAY_NAMES[(firstDay + i) % 7]);
    return out;
}

function pad2(n) {
    return (n < 10 ? "0" : "") + n;
}

// "2026-10-07" (month is 0-based, like Date). The key a marked day is
// remembered under.
function dayKey(y, m, d) {
    return y + "-" + pad2(m + 1) + "-" + pad2(d);
}

// The month `shift` months away from `today` (0 = this month), always
// pinned to the 1st so a shift from the 31st can never skip a month.
function monthStart(today, shift) {
    return new Date(today.getFullYear(), today.getMonth() + shift, 1);
}

// How many months to shift from `today` to land on (year, month).
function shiftFor(today, year, month) {
    return (year - today.getFullYear()) * 12 + (month - today.getMonth());
}

// The six-week grid (42 cells) for the month containing `viewDate`.
// Days that belong to the neighbouring months fill the gaps and are
// flagged inMonth: false, so the view can dim them. A fixed six rows
// means the popup never changes height while you page through months.
function monthGrid(viewDate, today, firstDay) {
    var y = viewDate.getFullYear();
    var m = viewDate.getMonth();
    var lead = (new Date(y, m, 1).getDay() - firstDay + 7) % 7;
    var cells = [];
    for (var i = 0; i < 42; i++) {
        var d = new Date(y, m, 1 - lead + i);
        var dow = d.getDay();
        cells.push({
            y: d.getFullYear(),
            m: d.getMonth(),
            d: d.getDate(),
            dow: dow,
            row: Math.floor(i / 7),
            col: i % 7,
            key: dayKey(d.getFullYear(), d.getMonth(), d.getDate()),
            day: d.getDate(),
            inMonth: d.getMonth() === m,
            isToday: d.getFullYear() === today.getFullYear()
                && d.getMonth() === today.getMonth()
                && d.getDate() === today.getDate(),
            isWeekend: dow === 0 || dow === 6
        });
    }
    return cells;
}

var MONTHS = ["January", "February", "March", "April", "May", "June", "July",
    "August", "September", "October", "November", "December"];

function monthTitle(viewDate) {
    return MONTHS[viewDate.getMonth()] + " " + viewDate.getFullYear();
}

function monthName(month) {
    return MONTHS[((month % 12) + 12) % 12];
}

function monthShort(month) {
    return monthName(month).slice(0, 3);
}

function weekdayShort(dow) {
    return DAY_LONG[dow].slice(0, 3);
}

function weekdayLong(dow) {
    return DAY_LONG[dow];
}

function daysInMonth(y, m) {
    return new Date(y, m + 1, 0).getDate();
}

// Whole calendar days from `today` to (y, m, d): 0 = today, 1 = tomorrow,
// -1 = yesterday. Done in UTC so a daylight-saving change can't make a day
// 23 or 25 hours long.
function dayDiff(today, y, m, d) {
    var a = Date.UTC(today.getFullYear(), today.getMonth(), today.getDate());
    var b = Date.UTC(y, m, d);
    return Math.round((b - a) / 86400000);
}

// "Today", "Tomorrow", "in 16 days", "3 days ago", "in 9 weeks" ...
function relative(diff) {
    if (diff === 0) return "Today";
    if (diff === 1) return "Tomorrow";
    if (diff === -1) return "Yesterday";
    var n = Math.abs(diff);
    var text;
    if (n < 21)
        text = n + " days";
    else if (n < 120)
        text = Math.round(n / 7) + " weeks";
    else
        text = Math.round(n / 30.44) + " months";
    return diff > 0 ? "in " + text : text + " ago";
}

// ISO 8601 week number (weeks start on Monday, week 1 holds the first Thursday).
function isoWeek(y, m, d) {
    var date = new Date(Date.UTC(y, m, d));
    var dayNum = date.getUTCDay() || 7;
    date.setUTCDate(date.getUTCDate() + 4 - dayNum);
    var yearStart = new Date(Date.UTC(date.getUTCFullYear(), 0, 1));
    return Math.ceil(((date - yearStart) / 86400000 + 1) / 7);
}

// "Friday, 23 Oct"
function longDay(y, m, d) {
    var dow = new Date(y, m, d).getDay();
    return DAY_LONG[dow] + ", " + d + " " + monthShort(m);
}

// ===== marks =====

function parseMarks(text) {
    var out = {};
    if (!text)
        return out;
    var parts = String(text).split(",");
    for (var i = 0; i < parts.length; i++) {
        var m = /^(\d{4}-\d{2}-\d{2}):([1-5])$/.exec(parts[i]);
        if (m)
            out[m[1]] = parseInt(m[2], 10);
    }
    return out;
}

// Back to a string. Marks more than a year in the past are let go and the
// list is capped, so the settings file can never grow without end.
function serializeMarks(marks, today) {
    var keys = Object.keys(marks).filter(function (k) {
        if (!(marks[k] >= 1 && marks[k] <= 5))
            return false;
        var p = k.split("-");
        return dayDiff(today, parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10)) > -400;
    });
    keys.sort();
    if (keys.length > 300)
        keys = keys.slice(keys.length - 300);
    return keys.map(function (k) { return k + ":" + marks[k]; }).join(",");
}

// The "out-back" easing curve (a little overshoot), t in 0..1, so a whole
// grid of cells can pop on one shared clock instead of 42 animations.
function outBack(t, s) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    var c = (s === undefined ? 1.8 : s);
    var u = t - 1;
    return 1 + (c + 1) * u * u * u + c * u * u;
}

// ===== Google Calendar (gcalcli) =====
// The plain parts of services/GoogleCalendarService.qml: the command, the reading of what
// gcalcli printed, and the shapes the popup and the desktop card want. No QML in here.

var GCAL_FAILED = "__GCAL_FAILED__";
var GCAL_MISSING = "__GCAL_MISSING__";
var GCAL_TIMEOUT = "__GCAL_TIMEOUT__";

// The calendar names typed in Settings ("Work, Family") as a list: split on commas or
// new lines, trimmed, empty and repeated ones dropped. Empty list = every calendar.
function splitCalendars(text) {
    var out = [];
    var seen = {};
    var parts = String(text === undefined || text === null ? "" : text).split(/[,\n]/);
    for (var i = 0; i < parts.length; i++) {
        var name = parts[i].trim();
        if (name !== "" && !seen[name]) {
            seen[name] = true;
            out.push(name);
        }
    }
    return out;
}

// What is asked of Google: from the 1st of last month to the 1st of 14 months ahead.
function googleRange(today) {
    var a = monthStart(today, -1);
    var b = monthStart(today, 14);
    return {
        from: dayKey(a.getFullYear(), a.getMonth(), a.getDate()),
        to: dayKey(b.getFullYear(), b.getMonth(), b.getDate())
    };
}

// The whole command line (for Process.command). `script` is scripts/state/google-agenda-state.sh,
// which looks for gcalcli, runs it, and keeps a copy of the answer; `gcalcli` is the program
// (a name on the PATH, or a full path); `calendars` is splitCalendars()'s list.
function gcalcliCommand(script, gcalcli, calendars, from, to) {
    var cmd = ["sh", script, "fetch", gcalcli];
    // `--calendar=NAME` in one argument: a calendar named "-x" stays a name, not an option.
    for (var i = 0; i < (calendars || []).length; i++)
        cmd.push("--calendar=" + calendars[i]);
    return cmd.concat(["--nocolor", "agenda", "--tsv", from, to]);
}

// When the kept copy was made, from its first line: "2026-12-14 09:05" (the script writes the
// date since 2026-12-16), or "09:05" from a copy kept before that. "" when there is none.
function syncStamp(text) {
    var m = /^# synced ((?:\d{4}-\d{2}-\d{2} )?\d{2}:\d{2})\s*$/m.exec(String(text || ""));
    return m ? m[1] : "";
}

// syncStamp() for people: the time alone when it was today, else the day too ("Dec 14, 09:05"),
// so a copy days old (offline, or the sign-in expired) doesn't read as fresh. A stamp from
// before the date was written has only a time, and is shown as it is.
function syncLabel(stamp, now) {
    var m = /^(\d{4})-(\d{2})-(\d{2}) (\d{2}:\d{2})$/.exec(String(stamp || ""));
    if (!m)
        return String(stamp || "");
    var y = parseInt(m[1], 10), mo = parseInt(m[2], 10) - 1, d = parseInt(m[3], 10);
    if (now && y === now.getFullYear() && mo === now.getMonth() && d === now.getDate())
        return m[4];
    var day = MONTHS[mo].slice(0, 3) + " " + d;
    if (now && y !== now.getFullYear())
        day += " " + y;
    return day + ", " + m[4];
}

// gcalcli's stderr -> one line worth showing. It fails with a Python traceback, whose FIRST
// line is "Traceback (most recent call last):" and whose last is the exception, so the last
// line that isn't part of the stack is the one that says what happened. The usual causes get
// a few words that say what to do instead of an exception name (short: the popup gives the
// line about 170 px; docs/GOOGLE-CALENDAR.md, "When it fails", says the rest).
function gcalError(stderr) {
    var t = String(stderr || "");
    if (/invalid_grant|expired or revoked|RefreshError/i.test(t))
        return "Sign-in expired: run gcalcli init";
    if (/not (yet )?authenticated|no (oauth|credentials)|oauth.*(not found|missing)|client[_ ]?id|run `?gcalcli init|InvalidClient/i.test(t))
        return "Not signed in: run gcalcli init";
    if (/name resolution|Network is unreachable|ConnectionError|Max retries exceeded|ServerNotFound|getaddrinfo/i.test(t))
        return "Offline: couldn't reach Google";
    var lines = t.split("\n").map(function (s) { return s.replace(/\s+$/, ""); });
    var pick = "";
    for (var i = lines.length - 1; i >= 0; i--) {
        var l = lines[i];
        if (l.trim() === "" || l.trim() === GCAL_FAILED)
            continue;
        if (/^\s/.test(l) || /^Traceback \(most recent call last\)/.test(l) || /^\s*\^+\s*$/.test(l))
            continue;
        pick = l.trim();
        break;
    }
    if (pick === "")
        return "gcalcli failed";
    // "google.auth.exceptions.Foo: msg" -> "Foo: msg"
    pick = pick.replace(/^(?:[A-Za-z_][\w]*\.)+([A-Z]\w*(?:Error|Exception)\b)/, "$1");
    if (pick.length > 140)
        pick = pick.slice(0, 137) + "...";
    return pick;
}

// What the script printed -> { ok, error, agenda, syncedAt }. It prints the copy it kept
// ("# synced YYYY-MM-DD HH:MM" and gcalcli's tsv), or the marks above after gcalcli's own message.
function agendaResult(text) {
    var t = String(text || "");
    if (t.indexOf(GCAL_MISSING) >= 0)
        return { ok: false, error: "gcalcli not found", agenda: {}, syncedAt: "" };
    if (t.indexOf(GCAL_TIMEOUT) >= 0)
        return { ok: false, error: "No answer in time (offline?)", agenda: {}, syncedAt: "" };
    if (t.indexOf(GCAL_FAILED) >= 0)
        return { ok: false, error: gcalError(t), agenda: {}, syncedAt: "" };
    var stamp = syncStamp(t);
    if (stamp === "")
        return { ok: false, error: "No answer from gcalcli", agenda: {}, syncedAt: "" };
    return { ok: true, error: "", agenda: parseAgenda(t), syncedAt: stamp };
}

// ===== events (from `gcalcli agenda --tsv`) =====
// Each line is: start_date, start_time, end_date, end_time, title. An all-day event has an
// empty start_time and an end_date that is the day AFTER its last day (Google's convention).

function parseKey(s) {
    var p = s.split("-");
    return new Date(parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10));
}

function byTime(a, b) {
    if (a.allDay !== b.allDay)
        return a.allDay ? -1 : 1;
    return a.time < b.time ? -1 : (a.time > b.time ? 1 : 0);
}

// Turns the tsv text into { "2026-11-12": [ {title, time, end, allDay}, ... ] }, one entry per
// day an event touches (at most 61 days for one event), all-day ones first, then by time.
// Lines that are not events (gcalcli's header, "# synced ...", warnings) are skipped.
function parseAgenda(text) {
    var out = {};
    var lines = String(text || "").split("\n");
    var dateRe = /^\d{4}-\d{2}-\d{2}$/;
    for (var i = 0; i < lines.length; i++) {
        var c = lines[i].replace(/\r$/, "").split("\t");
        if (c.length < 5 || !dateRe.test(c[0]) || !dateRe.test(c[2]))
            continue;
        var start = parseKey(c[0]);
        var endD = parseKey(c[2]);
        var allDay = c[1] === "";
        var span = Math.round((Date.UTC(endD.getFullYear(), endD.getMonth(), endD.getDate())
                               - Date.UTC(start.getFullYear(), start.getMonth(), start.getDate())) / 86400000);
        // The end day is exclusive for all-day events, and for a timed one that ends
        // exactly at midnight.
        if (span > 0 && (allDay || c[3] === "00:00"))
            span -= 1;
        span = Math.max(0, Math.min(span, 60));
        for (var k = 0; k <= span; k++) {
            var d = new Date(start.getFullYear(), start.getMonth(), start.getDate() + k);
            var key = dayKey(d.getFullYear(), d.getMonth(), d.getDate());
            if (!out[key])
                out[key] = [];
            out[key].push({ title: c[4] || "(no title)", time: c[1], end: c[3], allDay: allDay });
        }
    }
    Object.keys(out).forEach(function (k) {
        out[k].sort(byTime);
    });
    return out;
}

// parseAgenda()'s map as a flat list in the desktop card's own entry shape ({id, title, date,
// time, note, color, kind, done}), so EventMath.js (monthSummary, upcoming, dayMarks ...) treats
// them like any other. `google: true` marks them read-only. An empty time = all day.
function googleEntries(agenda, color) {
    var out = [];
    var keys = Object.keys(agenda || {});
    for (var i = 0; i < keys.length; i++) {
        var list = agenda[keys[i]];
        for (var j = 0; j < list.length; j++) {
            var e = list[j];
            out.push({
                id: "g:" + keys[i] + ":" + j,
                title: e.title,
                date: keys[i],
                time: e.allDay ? "" : e.time,
                note: (!e.allDay && e.end) ? "until " + e.end : "",
                color: color,
                kind: "event",
                done: false,
                google: true
            });
        }
    }
    return out;
}

// The popup's map plus the desktop card's own entries (CalendarCardService.events: {title,
// date, time, done ...}). Returns a new map in the same shape, done entries left out, all-day
// first and then by time. Google's own entries in `entries` (google: true) are not added twice.
function mergeLocal(agenda, entries) {
    var out = {};
    var keys = Object.keys(agenda || {});
    for (var i = 0; i < keys.length; i++)
        out[keys[i]] = agenda[keys[i]].slice();
    var dateRe = /^\d{4}-\d{2}-\d{2}$/;
    var touched = {};
    for (var j = 0; j < (entries || []).length; j++) {
        var e = entries[j];
        if (!e || e.google || e.done || !dateRe.test(e.date))
            continue;
        if (!out[e.date])
            out[e.date] = [];
        out[e.date].push({ title: e.title || "(no title)", time: e.time || "", end: "", allDay: !e.time });
        touched[e.date] = true;
    }
    Object.keys(touched).forEach(function (k) {
        out[k].sort(byTime);
    });
    return out;
}

// The desktop card's day map ({ "2026-11-12": [entry, ...] }, CalendarCardService.byDay) with
// googleEntries()'s list added. Only days that got one are re-sorted (no time = all day, first).
function mergeDays(local, google) {
    var out = {};
    var keys = Object.keys(local || {});
    for (var i = 0; i < keys.length; i++)
        out[keys[i]] = local[keys[i]].slice();
    var touched = {};
    for (var j = 0; j < (google || []).length; j++) {
        var g = google[j];
        if (!out[g.date])
            out[g.date] = [];
        out[g.date].push(g);
        touched[g.date] = true;
    }
    Object.keys(touched).forEach(function (k) {
        out[k].sort(function (a, b) {
            return a.time < b.time ? -1 : (a.time > b.time ? 1 : 0);
        });
    });
    return out;
}
