const fs = require("fs"), assert = require("assert");
const locate = require("../lib/locate");
const read = f => fs.readFileSync(locate(f), "utf8");

// 1. Check PrivacyService.qml
const privService = read("services/PrivacyService.qml");
assert.ok(/readonly property var cameraApps:/.test(privService), "cameraApps exposed in PrivacyService");
assert.ok(/readonly property bool cameraLive:/.test(privService), "cameraLive exposed in PrivacyService");
assert.ok(/readonly property bool active: micLive \|\| audioLive \|\| screenLive \|\| cameraLive/.test(privService), "active includes camera");

// 2. Check Bar.qml and Status_Bar.qml
const bar = read("modules/sekai/bar/Bar.qml");
assert.ok(/privacyCamera: PrivacyService\.cameraLive/.test(bar), "privacyCamera wired in Bar.qml");
assert.ok(/Camera in use by: /.test(bar), "hover detail text includes camera in Bar.qml");

const statusBar = read("modules/sekai/bar/Status_Bar.qml");
assert.ok(/property bool privacyCamera: false/.test(statusBar), "privacyCamera declared in Status_Bar.qml");
assert.ok(/cameraLive: status_Bar\.privacyCamera/.test(statusBar), "cameraLive passed to PrivacyIndicator");

// 3. Check PrivacyIndicator.qml
const indicator = read("modules/sekai/bar/PrivacyIndicator.qml");
assert.ok(/property bool cameraLive: false/.test(indicator), "cameraLive property in PrivacyIndicator");
assert.ok(/property bool cameraShown: false/.test(indicator), "cameraShown property in PrivacyIndicator");
assert.ok(/name: "videocam"/.test(indicator), "videocam icon used for camera");
assert.ok(/camColor: "#30d158"/.test(indicator), "green camera dot colour defined");

// 4. Check PrivacyDotOverlay.qml
const overlay = read("modules/sekai/bar/PrivacyDotOverlay.qml");
assert.ok(/PanelWindow \{/.test(overlay), "PrivacyDotOverlay is a PanelWindow");
assert.ok(/#30d158/.test(overlay), "camera green dot in overlay");
assert.ok(/#ff9f0a/.test(overlay), "microphone orange dot in overlay");
assert.ok(/#af52de/.test(overlay), "screen sharing purple dot in overlay");

// 5. Check Settings
const settingsService = read("services/SettingsService.qml");
assert.ok(/"privacy\.provider": "sekaipop"/.test(settingsService), "privacy.provider default setting exists");
assert.ok(/"privacy\.dotsOverlay": true/.test(settingsService), "privacy.dotsOverlay default setting exists");

const settingsPage = read("modules/sekai/settings/SettingsPageBar.qml");
assert.ok(/SekaiPop privacy dots/.test(settingsPage), "privacy dots setting toggle in SettingsPageBar");
assert.ok(/privacy\.provider/.test(settingsPage), "privacy.provider choice exists in SettingsPageBar");

// 6. Check PrivacyPopup.qml
const popup = read("modules/sekai/bar/PrivacyPopup.qml");
assert.ok(/SekaiPopup \{/.test(popup), "PrivacyPopup is a SekaiPopup");
assert.ok(/PrivacyService\.micApps/.test(popup), "PrivacyPopup lists micApps");
assert.ok(/PrivacyService\.cameraApps/.test(popup), "PrivacyPopup lists cameraApps");

console.log("privacy_macos_unit: all checks passed");
