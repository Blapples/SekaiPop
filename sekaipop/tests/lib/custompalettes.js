// Loads modules/common/functions/CustomPalettes.js (a QML `.pragma library` file) into
// node, so the tests run the same code the shell does. Also a stand-in ThemeService with
// no custom palettes, for tests that cut DesktopPresetService's digest functions out of
// the .qml (they compare custom palettes by colour; docs/CUSTOM-PALETTES.md).
const fs = require("fs")
const src = fs.readFileSync(require("./locate")("modules/common/functions/CustomPalettes.js"), "utf8").replace(".pragma library", "")
const names = ["colors", "isId", "empty", "load", "serialize", "find", "findByColors", "findByName", "add", "rename", "recolor", "remove",
    "presetPart", "adopt", "mapId", "remapScreens", "usedIds", "signature", "forDigest", "nextName"]
const CP = new Function(src + ";return {" + names.map(n => n + ":" + n).join(",") + "}")()
module.exports = { CP, ThemeService: { customStore: CP.empty() } }
