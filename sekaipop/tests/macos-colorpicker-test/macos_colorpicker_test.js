const fs = require("fs")
const path = require("path")
const assert = require("assert")

const root = path.join(__dirname, "../..")
const read = f => fs.readFileSync(path.join(root, f), "utf8")

// 1. Check colorpicker.swift exists and uses NSColorSampler
const cpPath = path.join(root, "scripts/macos/colorpicker.swift")
assert.ok(fs.existsSync(cpPath), "colorpicker.swift exists")
const cpContent = read("scripts/macos/colorpicker.swift")
assert.ok(/NSColorSampler/.test(cpContent), "colorpicker.swift uses NSColorSampler")
assert.ok(/NSPasteboard\.general/.test(cpContent), "colorpicker.swift copies to pasteboard with -a")

// 2. Check UtilButtons.qml uses colorpicker.swift on macOS
const ub = read("modules/sekai/bar/UtilButtons.qml")
assert.ok(/Qt\.platform\.os\s*===\s*"osx"[\s\S]*colorpicker\.swift/.test(ub), "UtilButtons uses colorpicker.swift on macOS")

// 3. Check QuickSource.qml uses colorpicker.swift on macOS
const qs = read("services/QuickSource.qml")
assert.ok(/colorPickerScript:\s*Directories\.script\("macos\/colorpicker\.swift"\)/.test(qs), "QuickSource declares colorPickerScript")
assert.ok(/root\.isMac[\s\S]*colorPickerScript/.test(qs), "QuickSource invokes colorPickerScript on macOS")

// 4. Check ExtrasSource.qml wires colorpicker.swift on macOS
const es = read("services/ExtrasSource.qml")
assert.ok(/Qt\.platform\.os\s*===\s*"osx"[\s\S]*colorPickerScript/.test(es), "ExtrasSource wires colorpicker.swift on macOS")

// 5. Check EditMatugenControls.qml wires colorpicker.swift on macOS
const emc = read("modules/sekai/editMode/EditMatugenControls.qml")
assert.ok(/Qt\.platform\.os\s*===\s*"osx"[\s\S]*colorpicker\.swift/.test(emc), "EditMatugenControls wires colorpicker.swift on macOS")

console.log("macos-colorpicker-test: all passed")
