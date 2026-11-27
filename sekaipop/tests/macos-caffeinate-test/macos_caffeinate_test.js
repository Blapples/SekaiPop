const fs = require("fs")
const path = require("path")
const assert = require("assert")
const { execFileSync } = require("child_process")

const root = path.join(__dirname, "../..")
const read = f => fs.readFileSync(path.join(root, f), "utf8")

// 1. Verify QuickSource.qml wires caffeinate on macOS
const qs = read("services/QuickSource.qml")
assert.ok(/command: root\.isMac\s*\?\s*\["caffeinate",\s*"-di"/.test(qs), "QuickSource uses caffeinate on macOS")
assert.ok(/\["systemd-inhibit",\s*"--what=idle"/.test(qs), "QuickSource uses systemd-inhibit on Linux")
assert.ok(/readonly property bool keepAwakeOn: inhibitor\.running/.test(qs), "QuickSource tracks keepAwakeOn via inhibitor.running")

// 2. Verify keep-awake-state.sh script logic
const kas = read("scripts/state/keep-awake-state.sh")
assert.ok(/pkill -f 'sekaipop-keep-awak\[e\]'/.test(kas), "keep-awake-state.sh kills leftover inhibitor")
assert.ok(/\[ "\$2" = "off" \][\s\S]*pkill -f 'sekaipop-keep-awak\[e\]'/.test(kas), "keep-awake-state.sh cleans up on save off")

// 3. Test script execution on macOS
if (process.platform === "darwin") {
    const os = require("os")
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "macos-caffeinate-test-"))
    const env = {
        ...process.env,
        XDG_RUNTIME_DIR: path.join(tmpDir, "runtime"),
        XDG_STATE_HOME: path.join(tmpDir, "state"),
    }
    try {
        const script = path.join(root, "scripts/state/keep-awake-state.sh")
        assert.ok(fs.existsSync(script), "keep-awake-state.sh exists")

        execFileSync("sh", [script, "save", "session"], { encoding: "utf8", env })
        const restoredSession = execFileSync("sh", [script, "restore"], { encoding: "utf8", env }).trim()
        assert.strictEqual(restoredSession, "session", "restores saved session state")

        execFileSync("sh", [script, "save", "off"], { encoding: "utf8", env })
        const restoredOff = execFileSync("sh", [script, "restore"], { encoding: "utf8", env }).trim()
        assert.strictEqual(restoredOff, "off", "restores saved off state")
    } finally {
        fs.rmSync(tmpDir, { recursive: true, force: true })
    }
}

console.log("macos caffeinate: all passed")
