const fs = require("fs")
const path = require("path")
const assert = require("assert")
const { execFileSync } = require("child_process")

const root = path.join(__dirname, "../..")
const read = f => fs.readFileSync(path.join(root, f), "utf8")

// 1. Verify QuickSource.qml wires macOS network metrics
const qs = read("services/QuickSource.qml")
assert.ok(/command:\s*\["\/usr\/sbin\/netstat",\s*"-b",\s*"-i",\s*"-n"\]/.test(qs), "QuickSource declares macNetProc with /usr/sbin/netstat -b -i -n")
assert.ok(/id:\s*macNetProc/.test(qs), "QuickSource defines macNetProc")
assert.ok(/if\s*\(root\.isMac\)\s*\{[\s\S]*?macStatus\.readNetBytes\(\)[\s\S]*?if\s*\(!macNetProc\.running\)\s*\{?\s*macNetProc\.running = true/.test(qs), "QuickSource prefers native readNetBytes and falls back to macNetProc on macOS")
assert.ok(/function applyNetMac\(text\)/.test(qs), "QuickSource defines applyNetMac")
assert.ok(/function recordNetSample\(rx,\s*tx\)/.test(qs), "QuickSource shares recordNetSample for rate calculations")

// 2. Unit test: parse logic for netstat -b -i -n
function parseNetstat(text) {
    let rx = 0
    let tx = 0
    const seen = {}
    for (const line of text.split("\n")) {
        if (!line.includes("<Link#"))
            continue
        const f = line.trim().split(/\s+/)
        if (f.length < 7)
            continue
        const name = f[0].replace(/\*$/, "")
        if (seen[name])
            continue
        seen[name] = true
        if (!/^en\d+/.test(name))
            continue
        rx += Number(f[f.length - 5]) || 0
        tx += Number(f[f.length - 2]) || 0
    }
    return { rx, tx }
}

const mockNetstatOutput = `
Name       Mtu   Network       Address            Ipkts Ierrs     Ibytes    Opkts Oerrs     Obytes  Coll
lo0        16384 <Link#1>                       4708490     0 8597843916  4708490     0 8597843916     0
lo0        16384 127           127.0.0.1        4708490     - 8597843916  4708490     - 8597843916     -
gif0*      1280  <Link#2>                             0     0          0        0     0          0     0
stf0*      1280  <Link#3>                             0     0          0        0     0          0     0
anpi1      1500  <Link#4>    02:00:00:00:00:00        0     0          0        0     0          0     0
en4        1500  <Link#7>    02:00:00:00:00:00        0     0          0        0     0          0     0
en1        1500  <Link#10>   02:00:00:00:00:00      100     0      12345       50     0       6789     0
utun0      1280  <Link#13>                     13516994     0 11151604894  5333501     0 5299562377     0
ap1*       1500  <Link#14>   02:00:00:00:00:00        0     0          0        0     0          0     0
en0        1500  <Link#15>   02:00:00:00:00:00 34122607     0 39648877817 18456138     0 7729308212     0
en0        1500  fe80::40e:b fe80:f::40e:bc68: 34122607     - 39648877817 18456138     - 7729308212     -
en0        1500  192.168.1     192.168.1.17    34122607     - 39648877817 18456138     - 7729308212     -
bridge0    1500  <Link#16>   02:00:00:00:00:00        0     0          0        0     0          0     0
awdl0      1500  <Link#17>   02:00:00:00:00:00        2     0        200      265     0      29506     0
llw0       1500  <Link#18>   02:00:00:00:00:00        0     0          0        0     0          0     0
utun4      1500  <Link#22>                            0     0          0        1     0        100     0
en2*       1500  <Link#23>   02:00:00:00:00:00       10     0       1000        5     0        500     0
`

const parsed = parseNetstat(mockNetstatOutput)
// Should include en0 (39648877817 rx, 7729308212 tx), en1 (12345 rx, 6789 tx), and en2* (1000 rx, 500 tx)
// Should ignore lo0, utun0, awdl0, llw0, bridge0, anpi1, etc.
// Should not duplicate en0 IP rows.
const expectedRx = 39648877817 + 12345 + 1000
const expectedTx = 7729308212 + 6789 + 500
assert.strictEqual(parsed.rx, expectedRx, "rx byte count sums en interfaces and ignores virtuals/duplicates")
assert.strictEqual(parsed.tx, expectedTx, "tx byte count sums en interfaces and ignores virtuals/duplicates")

// 3. Test rate calculation simulation
let netLastRx = -1
let netLastTx = -1
let netLastMs = 0
let downloadBps = 0
let uploadBps = 0

function recordSample(rx, tx, now) {
    if (netLastRx >= 0 && now > netLastMs) {
        const dt = (now - netLastMs) / 1000
        downloadBps = Math.max(0, rx - netLastRx) / dt
        uploadBps = Math.max(0, tx - netLastTx) / dt
    }
    netLastRx = rx
    netLastTx = tx
    netLastMs = now
}

// First sample primes the counters
recordSample(1000000, 500000, 1000)
assert.strictEqual(downloadBps, 0, "first sample does not trigger artificial delta")
assert.strictEqual(uploadBps, 0, "first sample does not trigger artificial delta")
assert.strictEqual(netLastRx, 1000000)
assert.strictEqual(netLastTx, 500000)

// Second sample 1s later (+100 KB rx, +50 KB tx)
recordSample(1102400, 551200, 2000)
assert.strictEqual(downloadBps, 102400, "102400 B/s download rate calculated")
assert.strictEqual(uploadBps, 51200, "51200 B/s upload rate calculated")

// 4. Test live execution on macOS
if (process.platform === "darwin") {
    assert.ok(fs.existsSync("/usr/sbin/netstat"), "/usr/sbin/netstat exists on Darwin")
    const liveOut = execFileSync("/usr/sbin/netstat", ["-b", "-i", "-n"], { encoding: "utf8" })
    assert.ok(liveOut.includes("<Link#"), "netstat output contains link layer records")

    const liveParsed = parseNetstat(liveOut)
    assert.ok(!isNaN(liveParsed.rx) && liveParsed.rx >= 0, "live rx bytes parsed successfully")
    assert.ok(!isNaN(liveParsed.tx) && liveParsed.tx >= 0, "live tx bytes parsed successfully")
    assert.ok(liveParsed.rx > 0, "active network interface has received bytes")
}

console.log("macos_netmetrics_test: all passed")
