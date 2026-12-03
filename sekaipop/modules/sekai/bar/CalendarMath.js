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
// ===== events (from `gcalcli agenda --tsv`) =====
// Each line is: start_date, start_time, end_date, end_time, title. An
// all-day event has an empty start_time and an end_date that is the day
// AFTER its last day (Google's convention).

function parseKey(s) {
    var p = s.split("-");
    return new Date(parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10));
}

// Turns the tsv text into { "2026-11-12": [ {title, time, end, allDay}, ... ] },
// one entry per day an event touches, all-day ones first, then by time.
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
        // The end day is exclusive for all-day events, and for a timed one that
        // ends exactly at midnight.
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
        out[k].sort(function (a, b) {
            if (a.allDay !== b.allDay)
                return a.allDay ? -1 : 1;
            return a.time < b.time ? -1 : (a.time > b.time ? 1 : 0);
        });
    });
    return out;
}

// ===== Google events in the desktop card's own entry shape =====
// Turns parseAgenda()'s { "2026-11-12": [ {title, time, end, allDay} ] } into a flat
// list shaped like the card's own entries ({id, title, date, time, note, color,
// kind, done}) so EventMath.js (monthSummary, upcoming, dayMarks ...) treats them
// like any other. `google: true` marks them read-only. An empty time = all day.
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

// ===== the desktop card's own entries, shown in the popup too =====
// `agenda` is parseAgenda()'s map; `entries` is CalendarCardService.events (your own
// entries: {title, date, time, done ...}). Returns a new map in the same shape
// with the entries added (done ones left out), all-day first and then by time.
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
        out[k].sort(function (a, b) {
            if (a.allDay !== b.allDay)
                return a.allDay ? -1 : 1;
            return a.time < b.time ? -1 : (a.time > b.time ? 1 : 0);
        });
    });
    return out;
}
