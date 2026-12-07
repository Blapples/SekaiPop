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
// A `var` property holding an array reads back in QML as a list with indexes and a
// length but not every array method (flatMap is missing; the queue stopped on it). The
// mock keeps only those, so any array method called on `queue` itself fails here.
function qmlList(arr) { const o = { length: arr.length }; arr.forEach((v, i) => { o[i] = v }); return o }
const rootData = { pendingJob: null, on: true, message: "", pending: null, queue: [], inCallback: false, busy: false, refreshes: 0, refresh() { this.refreshes++ } }
const root = new Proxy(rootData, { set(t, k, v) { t[k] = k === "queue" ? qmlList(Array.from(v)) : v; return true } })
root.queue = []
const proxy = new Proxy(runner, { set(t, k, v) { if (k === "running" && v) started.push(t.command.join(" ")); t[k] = v; return true } })
Object.assign(root, new Function("root", "runner", "return {\n" + ["run", "next", "finished", "retarget", "jobs"].map(grab).join(",\n") + "\n}")(root, proxy))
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

// a save running when the handler is switched to SekaiPop: the apply its `then` queues
// (behind the switch) is dropped once hyprmon is no longer the handler
started.length = 0
root.run(["save", "Desk"], ok => root.run(["apply", "Desk"], null, true), true)
root.run(["use", "sekaipop"], () => { root.on = false })
end(true)                                  // the save ends: apply queued behind the switch
eq(started, ["save Desk", "use sekaipop"], "the switch runs next")
end(true)                                  // the switch ends: hyprmon is off
eq([started, root.busy], [["save Desk", "use sekaipop"], false], "the waiting apply is dropped, not run")
eq(root.message, "SekaiPop keeps your screens now: 1 waiting hyprmon change dropped", "and it says so")
// what is not about hyprmon still runs after the switch
root.run(["save-sekaipop-layout"], null)
eq(started.slice(-1), ["save-sekaipop-layout"], "a SekaiPop command is not dropped")
end(true)
root.on = true

// a Keep (save into Desk, then apply it) waiting while Desk is renamed to Work: it saves
// and applies Work, and says Work
started.length = 0
const said = []
root.run(["rename", "Desk", "Work"], () => root.retarget("Desk", "Work"), true)
root.run(["sh", "-c", "save-cmd", "sh", "{json}", "hyprmon.sh", "Desk"],
         (ok, out, job) => said.push(job.target.name), true, { name: "Desk", at: 6, existing: true })
root.run(["sh", "hyprmon.sh", "apply", "Desk"], (ok, out, job) => said.push(job.target.name), true, { name: "Desk", at: 3, existing: true })
end(true)                                      // the rename succeeds
end(true); end(true)
eq(started, ["rename Desk Work", "sh -c save-cmd sh {json} hyprmon.sh Work", "sh hyprmon.sh apply Work"], "the waiting save and apply follow the rename")
eq(said, ["Work", "Work"], "and report the new name")
// a Keep waiting while its profile is deleted: dropped, not made again
started.length = 0
root.run(["delete", "Work"], () => root.retarget("Work", ""), true)
root.run(["save", "Work"], null, true, { name: "Work", at: 1, existing: true })
// a save-as of a new profile of that name, asked for after the delete, is left alone
root.run(["save", "Work"], null, true, { name: "Work", at: 1, existing: false })
end(true)
eq(started, ["delete Work", "save Work"], "the old Keep is dropped, the new save-as runs")
eq(root.message, "Deleted Work: its waiting change was dropped", "and it says so")
end(true)

// a `then` that throws: the next command still starts
started.length = 0
global.console.warn = () => {}
root.run(["boom"], () => { throw new Error("x") })
root.run(["after"], null)
end(true)
eq(started, ["boom", "after"], "a throwing then() does not stall the queue")
end(true)

if (fails) { console.log(fails + " failed"); process.exit(1) }
console.log("hyprmon_queue_sim: all passed")
