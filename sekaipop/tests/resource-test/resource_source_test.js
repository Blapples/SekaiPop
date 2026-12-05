// node tests/resource-test/resource_source_test.js
//
// Tests ResourceMath.js (CPU/RAM math, Linux /proc parsers, and macOS
// SystemStats multi-monitor demand refcounting) and static platform guards
// in services/ResourceSource.qml.
"use strict";

const assert = require("assert");
const fs = require("fs");
const locate = require("../lib/locate");

const mathSrc = fs.readFileSync(locate("modules/common/functions/ResourceMath.js"), "utf8")
    .replace(".pragma library", "");
const RM = new Function(mathSrc + "\nreturn {"
    + " MAC_INTERVAL_MS, gbLabel, gbLabelBytes, clampPercent,"
    + " calcMemFromBytes, calcCpuPercent, parseProcMeminfo, parseProcStat,"
    + " resetMacWatchState, markMacFresh, watchMac"
    + " }")();

// ---------- 1. Memory formatting & math ----------
assert.strictEqual(RM.gbLabel(16 * 1024 * 1024), "16.0", "16 GiB in kB");
assert.strictEqual(RM.gbLabelBytes(34359738368), "32.0", "32 GiB in bytes (hw.memsize)");
assert.strictEqual(RM.gbLabelBytes(17179869184), "16.0", "16 GiB in bytes");

const m1 = RM.calcMemFromBytes(16 * 1024 ** 3, Math.round(6.1 * 1024 ** 3));
assert.deepStrictEqual(m1, { percent: 38, usedLabel: "6.1", totalLabel: "16.0" }, "normal byte memory reading");

const mClampHigh = RM.calcMemFromBytes(1000, 1500);
assert.strictEqual(mClampHigh.percent, 100, "memPercent clamps at 100");
assert.strictEqual(mClampHigh.usedLabel, mClampHigh.totalLabel, "used bytes clamped to total");

const mClampLow = RM.calcMemFromBytes(1000, -50);
assert.strictEqual(mClampLow.percent, 0, "negative used bytes clamp to 0");

assert.strictEqual(RM.calcMemFromBytes(0, 100), null, "zero memTotal returns null");
assert.strictEqual(RM.calcMemFromBytes(NaN, 100), null, "NaN memTotal returns null");

// ---------- 2. CPU tick delta math ----------
const c0 = RM.calcCpuPercent(null, 1000, 800);
assert.strictEqual(c0.percent, null, "first sample only primes baseline");
assert.deepStrictEqual(c0.next, { total: 1000, idle: 800 });

const c1 = RM.calcCpuPercent(c0.next, 2000, 1500);
assert.strictEqual(c1.percent, 30, "1000 total diff, 700 idle diff -> 30%");
assert.deepStrictEqual(c1.next, { total: 2000, idle: 1500 });

const cFull = RM.calcCpuPercent(c1.next, 2500, 1500);
assert.strictEqual(cFull.percent, 100, "zero idle diff -> 100%");

const cIdle = RM.calcCpuPercent(cFull.next, 3000, 2000);
assert.strictEqual(cIdle.percent, 0, "all idle diff -> 0%");

const cZeroDiff = RM.calcCpuPercent(cIdle.next, 3000, 2000);
assert.strictEqual(cZeroDiff.percent, null, "zero totalDiff skips percent update");

const cNegIdle = RM.calcCpuPercent(cIdle.next, 3500, 1900);
assert.strictEqual(cNegIdle.percent, null, "negative idleDiff skips percent update");

const cInvalid = RM.calcCpuPercent(cIdle.next, 0, 0);
assert.strictEqual(cInvalid.percent, null, "zero totalTicks ignored");
assert.deepStrictEqual(cInvalid.next, cIdle.next, "invalid tick sample keeps previous baseline");

// ---------- 3. Linux /proc parsers ----------
const sampleMeminfo = [
    "MemTotal:       16777216 kB",
    "MemFree:         2000000 kB",
    "MemAvailable:   10485760 kB"
].join("\n");
assert.deepStrictEqual(
    RM.parseProcMeminfo(sampleMeminfo),
    { percent: 38, usedLabel: "6.0", totalLabel: "16.0" },
    "parseProcMeminfo matches /proc/meminfo math"
);
assert.strictEqual(RM.parseProcMeminfo("no match"), null, "missing MemTotal returns null");

const sampleStat = [
    "cpu  100 10 40 800 20 10 20 0 0 0",
    "cpu0 50 5 20 400 10 5 10 0 0 0"
].join("\n");
assert.deepStrictEqual(
    RM.parseProcStat(sampleStat),
    { total: 1000, idle: 800 },
    "parseProcStat extracts total and idle ticks"
);
assert.strictEqual(RM.parseProcStat("intr 0\n"), null, "missing cpu line returns null");

// ---------- 4. macOS multi-bar SystemStats demand refcounting ----------
RM.resetMacWatchState();
const fakeStats = { interval: 3000 };

// Initial 0 -> 1: SystemStats constructor already sampled synchronously, so not stale.
let r = RM.watchMac(fakeStats, 1, 5000);
assert.strictEqual(r.watchers, 1);
assert.strictEqual(r.staleBeforeSample, false);
assert.strictEqual(fakeStats.interval, 5000);

// Second bar joins while active.
r = RM.watchMac(fakeStats, 1, 5000);
assert.strictEqual(r.watchers, 2);
assert.strictEqual(r.staleBeforeSample, false);

// First bar stops wanting; second stays active so interval remains 5000.
r = RM.watchMac(fakeStats, -1, 5000);
assert.strictEqual(r.watchers, 1);
assert.strictEqual(fakeStats.interval, 5000);

// Second bar stops wanting; interval stops at 0.
r = RM.watchMac(fakeStats, -1, 5000);
assert.strictEqual(r.watchers, 0);
assert.strictEqual(fakeStats.interval, 0);

// Resume from pause: staleBeforeSample stays true until markMacFresh().
r = RM.watchMac(fakeStats, 1, 5000);
assert.strictEqual(r.watchers, 1);
assert.strictEqual(r.staleBeforeSample, true);
assert.strictEqual(fakeStats.interval, 5000);

// Another bar joining before the first fresh sample arrives also sees staleBeforeSample.
r = RM.watchMac(fakeStats, 1, 5000);
assert.strictEqual(r.watchers, 2);
assert.strictEqual(r.staleBeforeSample, true);

RM.markMacFresh();
r = RM.watchMac(fakeStats, 1, 5000);
assert.strictEqual(r.watchers, 3);
assert.strictEqual(r.staleBeforeSample, false);

// Randomized multi-bar lifecycle fuzz test.
let seed = 424242;
const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;

class BarSim {
    constructor(stats) { this.stats = stats; this.wanted = false; this.counted = false; }
    sync() {
        if (this.wanted === this.counted) return;
        this.counted = this.wanted;
        RM.watchMac(this.stats, this.wanted ? 1 : -1, 5000);
    }
    setWanted(v) { this.wanted = v; this.sync(); }
    completed() { this.sync(); }
    destroy() {
        if (this.counted) {
            this.counted = false;
            RM.watchMac(this.stats, -1, 5000);
        }
    }
}

for (let trial = 0; trial < 500; trial++) {
    RM.resetMacWatchState();
    const st = { interval: 3000 };
    const bars = [];
    for (let step = 0; step < 50; step++) {
        const p = rnd();
        if (p < 0.25 || bars.length === 0) {
            const b = new BarSim(st);
            bars.push(b);
            if (rnd() < 0.5) { b.setWanted(rnd() < 0.6); b.completed(); }
            else { b.completed(); b.setWanted(rnd() < 0.6); }
        } else if (p < 0.7) {
            bars[Math.floor(rnd() * bars.length)].setWanted(rnd() < 0.5);
        } else if (p < 0.85) {
            const idx = Math.floor(rnd() * bars.length);
            bars[idx].destroy();
            bars.splice(idx, 1);
        } else {
            RM.markMacFresh();
        }
        const expected = bars.filter(b => b.wanted).length;
        const probe = RM.watchMac(st, 0, 5000);
        assert.strictEqual(probe.watchers, expected, "watchers count matches wanted bars");
        if (expected > 0)
            assert.strictEqual(st.interval, 5000, "interval active while >=1 bar wants it");
        else if (bars.some(b => true) && st.interval !== 3000)
            assert.strictEqual(st.interval, 0, "interval stopped once watchers reach 0");
    }
    bars.forEach(b => b.destroy());
    assert.strictEqual(RM.watchMac(st, 0, 5000).watchers, 0, "all destroyed -> 0 watchers");
    if (st.interval !== 3000)
        assert.strictEqual(st.interval, 0, "all destroyed -> interval 0");
}

// ---------- 5. Static checks on services/ResourceSource.qml ----------
const qml = fs.readFileSync(locate("services/ResourceSource.qml"), "utf8");
assert.ok(!/^\s*import\s+Quickshell\.Cocoa\b/m.test(qml), "no top-level Quickshell.Cocoa import (keeps Linux working)");
assert.ok(/readonly property bool isMac:\s*Qt\.platform\.os === "osx"/.test(qml), "detects macOS via Qt.platform.os");
assert.ok(/Qt\.createQmlObject\([\s\S]*Quickshell\.Cocoa[\s\S]*Cocoa\.SystemStats/.test(qml), "dynamically binds Cocoa.SystemStats");
assert.ok(/path:\s*root\.isMac\s*\?\s*""\s*:\s*"\/proc\/meminfo"/.test(qml), "gates /proc/meminfo on !isMac");
assert.ok(/path:\s*root\.isMac\s*\?\s*""\s*:\s*"\/proc\/stat"/.test(qml), "gates /proc/stat on !isMac");
assert.ok(/running:\s*!root\.isMac && root\.wanted/.test(qml), "gates Linux timer on !isMac && wanted");
for (const prop of ["cpuPercent", "memPercent", "memUsedLabel", "memTotalLabel", "previousCpuStats", "wanted"])
    assert.ok(new RegExp(`property\\s+(?:real|string|var|bool)\\s+${prop}\\b`).test(qml), `keeps public property ${prop}`);

const strip = qml
    .replace(/"(?:[^"\\\n]|\\.)*"/g, '""')
    .replace(/'(?:[^'\\\n]|\\.)*'/g, "''")
    .replace(/\/\/[^\n]*/g, "");
for (const [a, b] of [["{", "}"], ["(", ")"], ["[", "]"]])
    assert.strictEqual(strip.split(a).length, strip.split(b).length, `ResourceSource.qml ${a}${b} balance`);

console.log("resource_source_test: all passed");
