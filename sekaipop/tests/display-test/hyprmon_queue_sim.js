// node tests/display-test/hyprmon_queue_sim.js   (run from the sekaipop folder)
// The command queue of services/HyprmonService.qml (run / next / finished), run for real
// against a fake Process: commands asked for while one runs wait their turn, in order.
const fs = require("fs")
const locate = require("../lib/locate.js")
const qml = fs.readFileSync(locate("services/HyprmonService.qml"), "utf8")
function grab(name) {
    const i = qml.indexOf("    function " + name + "(")
    if (i < 0) throw new Error("no function " + name)
    let depth = 0, j = qml.indexOf("{", i)
    const start = j
    for (; j < qml.length; j++) {
        if (qml[j] === "{") depth++
        else if (qml[j] === "}" && --depth === 0) break
    }
    return qml.slice(i, start).replace("function ", "").trim() + " " + qml.slice(start, j + 1)
}
const started = []
const runner = { running: false, command: null }
// starting a command = setting running true (as Quickshell's Process does)
const root = { pending: null, queue: [], inCallback: false, busy: false, refreshes: 0, refresh() { this.refreshes++ } }
const proxy = new Proxy(runner, { set(t, k, v) { if (k === "running" && v) started.push(t.command.join(" ")); t[k] = v; return true } })
Object.assign(root, new Function("root", "runner", "return {\n" + ["run", "next", "finished"].map(grab).join(",\n") + "\n}")(root, proxy))
const end = (ok) => { proxy.running = false; root.finished(ok, "") }

let fails = 0
const eq = (a, b, m) => { const x = JSON.stringify(a), y = JSON.stringify(b); if (x !== y) { fails++; console.log("FAIL " + m + "\n   got  " + x + "\n   want " + y) } }

const done = []
root.run(["rename", "A", "B"], ok => done.push("rename " + ok))
eq([started, root.busy], [["rename A B"], true], "first command starts at once, busy")
eq(root.run(["save", "Desk"], ok => done.push("save " + ok)), true, "a command asked for meanwhile is taken, not refused")
root.run(["apply", "Work"], ok => done.push("apply " + ok))
eq(started, ["rename A B"], "...and waits")
end(true)
eq([started, done], [["rename A B", "save Desk"], ["rename true"]], "the next one starts when the first ends")
end(false)
eq([started.slice(-1)[0], done.slice(-1)[0]], ["apply Work", "save false"], "in the order asked, a failure too")
end(true)
eq([root.busy, root.refreshes, done], [false, 1, ["rename true", "save false", "apply true"]], "idle again, profiles read once at the end")

// a command asked for from a finished command's `then` waits its turn, never runs twice
started.length = 0
root.run(["save", "X"], ok => root.run(["apply", "X"], null))
end(true)
eq([started, root.busy, runner.running], [["save X", "apply X"], true, true], "a follow-up from then() starts once, busy stays on")
end(true)
eq([root.busy, runner.running], [false, false], "then idle")

if (fails) { console.log(fails + " failed"); process.exit(1) }
console.log("hyprmon_queue_sim: all passed")
