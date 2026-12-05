const fs = require("fs")
const path = require("path")
const assert = require("assert")

const root = path.join(__dirname, "../..")
const read = f => fs.readFileSync(path.join(root, f), "utf8")

// 1. SettingsService defaults for macOS 26+ app icon rendering
const ss = read("services/SettingsService.qml")
assert.ok(/"appearance\.appIconStyle":\s*"system"/.test(ss), "SettingsService defines appearance.appIconStyle")
assert.ok(/"appearance\.appIconAppearance":\s*"auto"/.test(ss), "SettingsService defines appearance.appIconAppearance")
assert.ok(/"appearance\.appIconTintSource":\s*"theme"/.test(ss), "SettingsService defines appearance.appIconTintSource")
assert.ok(/"appearance\.appIconTintColor":\s*""/.test(ss), "SettingsService defines appearance.appIconTintColor")

// 2. ThemeService exposes iconMatugen for Matugen wallpaper tinting
const ts = read("services/ThemeService.qml")
assert.ok(/property bool iconMatugen:\s*false/.test(ts), "ThemeService declares iconMatugen")
assert.ok(/!root\.iconMatugen/.test(ts), "ThemeService.regenerate checks iconMatugen")

// 3. MacAppIcons.qml exists and bridges Cocoa.AppIcons + Matugen + IPC
const maiPath = path.join(root, "modules/sekai/settings/MacAppIcons.qml")
assert.ok(fs.existsSync(maiPath), "MacAppIcons.qml exists")
const mai = read("modules/sekai/settings/MacAppIcons.qml")
assert.ok(/IpcHandler\s*\{[\s\S]*target:\s*"appicons"/.test(mai), "MacAppIcons has IpcHandler for appicons")
assert.ok(/Cocoa\.AppIcons\.mode/.test(mai), "MacAppIcons syncs Cocoa.AppIcons.mode")
assert.ok(/Cocoa\.AppIcons\.appearance/.test(mai), "MacAppIcons syncs Cocoa.AppIcons.appearance")
assert.ok(/Cocoa\.AppIcons\.tintColor/.test(mai), "MacAppIcons syncs Cocoa.AppIcons.tintColor")
assert.ok(/ThemeService\.iconMatugen\s*=\s*root\.wantMatugen/.test(mai), "MacAppIcons drives ThemeService.iconMatugen")
assert.ok(/IconCursorService\.macAppIcons\s*=\s*root/.test(mai), "MacAppIcons registers onto IconCursorService")
assert.ok(/IconCursorService\.bumpRevision\(\)/.test(mai), "MacAppIcons notifies IconCursorService on config change")

// 4. shell.qml conditionally loads MacAppIcons.qml only on macOS
const shell = read("shell.qml")
assert.ok(/modules\/sekai\/settings\/MacAppIcons\.qml/.test(shell), "shell.qml loads MacAppIcons.qml")

// 5. IconCursorService delegates app icons to macAppIcons when present and skips Linux XDG script on macOS
const ics = read("services/IconCursorService.qml")
assert.ok(/property var macAppIcons:\s*null/.test(ics), "IconCursorService exposes macAppIcons hook")
assert.ok(/macAppIcons\.urlFor\(name\)/.test(ics), "IconCursorService resolves macOS app icon URLs via macAppIcons")
assert.ok(/if \(root\.isMac\)\s*\n\s*return/.test(ics), "IconCursorService skips XDG icon-cursor.sh on macOS")

// 6. SettingsPageAqua.qml exposes App icons section with Default/Dark/Clear/Tinted + Matugen + color picker
const aqua = read("modules/sekai/settings/SettingsPageAqua.qml")
assert.ok(/title:\s*"App icons"/.test(aqua), "SettingsPageAqua has App icons section")
assert.ok(/id:\s*"default"[\s\S]*id:\s*"dark"[\s\S]*id:\s*"clear"[\s\S]*id:\s*"tinted"/.test(aqua), "SettingsPageAqua offers Default|Dark|Clear|Tinted")
assert.ok(/id:\s*"matugen"/.test(aqua), "SettingsPageAqua offers Matugen tint source")
assert.ok(/colorpicker\.swift/.test(aqua), "SettingsPageAqua integrates colorpicker.swift for custom tint")

// 7. SectionCard maps "app icons" and SettingsPageDesktop hides Linux XDG controls on macOS
const sc = read("modules/sekai/settings/SectionCard.qml")
assert.ok(/"app icons":/.test(sc), "SectionCard maps app icons glyph")

const desk = read("modules/sekai/settings/SettingsPageDesktop.qml")
assert.ok(/label:\s*"Icon theme"[\s\S]*?visible:\s*Qt\.platform\.os !== "osx"|visible:\s*Qt\.platform\.os !== "osx"[\s\S]*?label:\s*"Icon theme"/.test(desk), "SettingsPageDesktop hides XDG Icon theme on macOS")

// 8. Clear Liquid Glass backdrop blur + shader in LauncherFace and shaders/
assert.ok(fs.existsSync(path.join(root, "shaders/clear_glass.frag")), "clear_glass.frag exists")
assert.ok(fs.existsSync(path.join(root, "shaders/clear_glass.frag.qsb")), "clear_glass.frag.qsb compiled")
assert.ok(/clearMaskFor/.test(mai) && /maskUrlFor/.test(mai), "MacAppIcons exposes clearMaskFor")
assert.ok(/clearMaskFor/.test(ics) && /clearActive/.test(ics), "IconCursorService exposes clearMaskFor and clearActive")
const lf = read("modules/sekai/launcher/LauncherFace.qml")
assert.ok(/lcdBlurSource/.test(lf) && /clear_glass\.frag\.qsb/.test(lf), "LauncherFace blurs lcdLayer and runs clear_glass shader")

console.log("macos-appicons-test: all checks passed")
