// Compact layout and action wiring, without opening the user's desktop.
const fs = require("fs"), assert = require("assert")
const base = __dirname + "/../../"
const read = path => fs.readFileSync(base + path, "utf8")
const editor = read("modules/sekai/settings/FilesPlaceEditor.qml")
const page = read("modules/sekai/settings/SettingsPageDesktop.qml")
const key = read("modules/sekai/settings/KeyRoundButton.qml")
const actions = editor.match(/Row \{\n            id: actions\n([\s\S]*?)\n        \}/)
assert.ok(actions)
const buttonCount = [...actions[1].matchAll(/KeyRoundButton \{/g)].length
const buttonWidth = Number(key.match(/^    width: (\d+)/m)[1])
const buttonHeight = Number(key.match(/^    height: (\d+)/m)[1])
const spacing = Number(actions[1].match(/spacing: (\d+)/)[1])
const actionsWidth = buttonCount * buttonWidth + (buttonCount - 1) * spacing
assert.equal(buttonCount, 6)

// Evaluate the actual layout expressions across wide and narrow settings areas.
const narrow = editor.match(/readonly property bool narrowRow: (.*)/)[1]
const height = editor.match(/id: summary\n\s*width: parent.width\n\s*height: (.*)/)[1]
const actionsY = actions[1].match(/y: (.*)/)[1]
const labelWidth = editor.match(/width: (Math\.max\(0, summary\.width[^\n]+)/)[1]
for (const width of [320, 400, 539, 540, 600, 900, 1200]) {
    const root = { width }
    root.narrowRow = new Function("root", "return " + narrow)(root)
    const rowHeight = new Function("root", "return " + height)(root)
    const y = new Function("root", "return " + actionsY)(root)
    const textWidth = new Function("summary", "root", "actions", "x", "return " + labelWidth)
        ({ width }, root, { width: actionsWidth }, 56)
    assert.ok(textWidth >= 100, "readable title/path at width " + width)
    assert.ok(actionsWidth <= width, "actions fit at width " + width)
    assert.ok(y + buttonHeight <= rowHeight, "actions stay inside the row at width " + width)
    if (!root.narrowRow) assert.equal(rowHeight, 60, "normal rows stay compact")
}
assert.ok(editor.includes("active: root.editingFolder"), "text fields are built only when editing")
assert.ok(editor.includes("active: root.choosingIcon"), "icon choices are built only on request")
assert.ok(editor.indexOf("SettingText {") > editor.indexOf("active: root.editingFolder"))
assert.ok(!editor.includes("SettingAction {"), "large per-folder action tiles are gone")
assert.ok(/text: root\.place\.path\s+textFormat: Text\.PlainText/.test(editor))
assert.ok(editor.includes("elide: Text.ElideMiddle"), "long mount paths do not expand every row")
for (const action of ["Change icon", "Edit name and path", "Change folder", "Use as starting folder", "Move up", "Move down"])
    assert.ok(editor.includes('tip: "' + action + '"'), action + " remains available")
assert.ok(editor.includes("FilesStackService.removeFolder(root.place.key)"))

const section = page.slice(page.indexOf('title: "Stack folders"'), page.indexOf('title: "Dock layouts"'))
const filesSection = page.slice(page.indexOf('title: "Files stack"'), page.indexOf('title: "Stack folders"'))
assert.ok(!filesSection.includes('"dock.files.folder"'), "Files stack has no duplicate starting-folder field")
assert.ok(!filesSection.includes('pickFolder("root")'), "Files stack has no duplicate starting-folder chooser")
assert.ok(!filesSection.includes('"dock.files.readMode"'), "Files stack has no Auto / Safe / Live selector")
assert.ok(filesSection.includes('label: "Folder read timeout"'), "the folder timeout is retained")
assert.ok(filesSection.includes('label: "Safe reader entry limit"'), "the safe reader limit is retained")
assert.ok(editor.includes('tip: "Use as starting folder"'), "starting folder is still chosen from its folder row")
assert.ok(editor.includes('SettingsService.set("dock.files.folder", FilesStackService.placePath(root.place.key))'))
assert.ok(!section.includes("SettingAction {") && !section.includes("SettingStepper {"), "section controls use compact chips/buttons")
assert.ok(section.includes("active: page.showFilesFolderPath"), "manual path tools start collapsed")
assert.ok(section.includes("FilesStackService.placeSlots > 1") && section.includes("FilesStackService.placeSlots < 10"))
for (const call of ['pickFolder("add")', 'pickFolder("replace")', "restoreDefaultFolders()", "clearFolders()",
    "addFolder(page.newFilesFolder)", "replaceFolders(page.newFilesFolder)"])
    assert.ok(section.includes("FilesStackService." + call), call + " remains available")
console.log("compact folders: 60px rows, narrow layouts, lazy editors and all actions passed")
