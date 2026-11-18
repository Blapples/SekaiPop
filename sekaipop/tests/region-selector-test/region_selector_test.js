const fs = require("fs")
const path = require("path")
const assert = require("assert")

const root = path.join(__dirname, "../..")
const read = f => fs.readFileSync(path.join(root, f), "utf8")

const selector = read("modules/sekai/regionSelector/RegionSelector.qml")
const preview = read("modules/sekai/regionSelector/RegionPreview.qml")

// 1. RegionWindow must remain invisible until screenshot is ready
assert.ok(/visible:\s*win\.shotReady/.test(selector), "RegionWindow visibility is gated on win.shotReady")

// 2. RegionWindow disables popin animation on macOS
assert.ok(/"animate"\s*in\s*win[\s\S]*win\.animate\s*=\s*false/.test(selector), "RegionWindow disables popin animation on macOS")

// 3. Settling timer ensures bar button press and tooltips clear before capture
assert.ok(/id:\s*captureTimer[\s\S]*Qt\.platform\.os\s*===\s*"osx"\s*\?\s*180\s*:\s*0/.test(selector), "captureTimer has a settling delay on macOS")
assert.ok(/captureTimer\.restart\(\)/.test(selector), "captureTimer is triggered on component completion")

// 4. Dimming overlay and hint bar are gated on win.shotReady
assert.ok(/Item\s*\{[^}]*anchors\.fill:\s*parent[^}]*visible:\s*win\.shotReady/.test(selector), "Dimming overlay is gated on win.shotReady")
assert.ok(/visible:\s*win\.shotReady\s*&&\s*!win\.hasSel\s*&&\s*!win\.dragging[\s\S]*text:\s*"Drag a region or click a window/.test(selector), "Hint bar is gated on win.shotReady")

// 5. RegionPreview disables popin animation on macOS
assert.ok(/"animate"\s*in\s*win[\s\S]*win\.animate\s*=\s*false/.test(preview), "RegionPreview disables popin animation on macOS")

// 6. region-action.sh uses Preview.app on macOS for annotation
const script = read("scripts/system/region-action.sh")
assert.ok(/Darwin[\s\S]*open -a Preview/.test(script), "region-action.sh opens Preview.app on macOS")

console.log("region-selector-test: all passed")
