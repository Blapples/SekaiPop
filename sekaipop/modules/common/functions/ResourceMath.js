.pragma library

// Shared CPU/RAM formatting, delta math, /proc parsing, and macOS SystemStats
// demand refcounting for services/ResourceSource.qml. No QML imports here so
// tests/resource-test can load and verify it directly under node.
var MAC_INTERVAL_MS = 5000;

var macWatchers = 0;
var macPaused = false;
var macStaleUntilSample = false;

function gbLabel(kb) {
    return (kb / (1024 * 1024)).toFixed(1);
}

function gbLabelBytes(bytes) {
    return (bytes / (1024 * 1024 * 1024)).toFixed(1);
}

function clampPercent(pct) {
    if (!isFinite(pct))
        return 0;
    return Math.max(0, Math.min(100, Math.round(pct)));
}

// Converts byte totals (Quickshell.Cocoa.SystemStats) into percentage + "X.Y" GB labels.
function calcMemFromBytes(totalBytes, usedBytes) {
    if (!(totalBytes > 0) || !isFinite(totalBytes))
        return null;
    var used = isFinite(usedBytes) ? Math.min(totalBytes, Math.max(0, usedBytes)) : 0;
    return {
        percent: clampPercent(100 * used / totalBytes),
        usedLabel: gbLabelBytes(used),
        totalLabel: gbLabelBytes(totalBytes)
    };
}

// Computes CPU usage from consecutive cumulative tick snapshots.
// Returns { percent, next }, where percent is null on the priming sample or invalid diff.
function calcCpuPercent(prev, totalTicks, idleTicks) {
    if (!isFinite(totalTicks) || !isFinite(idleTicks) || !(totalTicks > 0) || idleTicks < 0)
        return { percent: null, next: prev || null };
    var next = { total: totalTicks, idle: idleTicks };
    if (!prev || !(prev.total > 0))
        return { percent: null, next: next };
    var totalDiff = totalTicks - prev.total;
    var idleDiff = idleTicks - prev.idle;
    if (!(totalDiff > 0) || idleDiff < 0)
        return { percent: null, next: next };
    return {
        percent: clampPercent(100 * (1 - idleDiff / totalDiff)),
        next: next
    };
}

function parseProcMeminfo(text) {
    var total = Number((text.match(/MemTotal:\s*(\d+)/) || [])[1] || 0);
    var avail = Number((text.match(/MemAvailable:\s*(\d+)/) || [])[1] || 0);
    if (!(total > 0))
        return null;
    var usedKb = Math.min(total, Math.max(0, total - avail));
    return {
        percent: clampPercent(100 * usedKb / total),
        usedLabel: gbLabel(usedKb),
        totalLabel: gbLabel(total)
    };
}

function parseProcStat(text) {
    var cpuLine = text.match(/^cpu\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)/);
    if (!cpuLine)
        return null;
    var totalTicks = 0;
    for (var i = 1; i < cpuLine.length; i++)
        totalTicks += Number(cpuLine[i]);
    return {
        total: totalTicks,
        idle: Number(cpuLine[4])
    };
}

function resetMacWatchState() {
    macWatchers = 0;
    macPaused = false;
    macStaleUntilSample = false;
}

function markMacFresh() {
    macStaleUntilSample = false;
}

// Coordinates SystemStats.interval across per-monitor ResourceSource instances.
// When watchers return 0 -> 1 after a pause (macPaused), SystemStats::setInterval
// does not synchronously sample, so callers wait for the next sampled() signal.
function watchMac(stats, delta, intervalMs) {
    var step = intervalMs > 0 ? intervalMs : MAC_INTERVAL_MS;
    var prev = macWatchers;
    macWatchers = Math.max(0, macWatchers + delta);

    if (prev === 0 && macWatchers > 0) {
        if (macPaused)
            macStaleUntilSample = true;
        macPaused = false;
        if (stats)
            stats.interval = step;
    } else if (prev > 0 && macWatchers === 0) {
        macPaused = true;
        macStaleUntilSample = false;
        if (stats)
            stats.interval = 0;
    }

    return {
        watchers: macWatchers,
        staleBeforeSample: macStaleUntilSample
    };
}
