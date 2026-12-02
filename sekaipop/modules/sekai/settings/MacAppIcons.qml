import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Cocoa as Cocoa
import qs.services
import qs.modules.common

// macOS 26+ custom app icon rendering bridge (Default | Dark | Clear | Tinted + system sync).
// Loaded conditionally on macOS from shell.qml so Linux shells never import Quickshell.Cocoa.
Item {
    id: root

    readonly property bool supported: Cocoa.AppIcons.supported
    readonly property string style: SettingsService.get("appearance.appIconStyle") || "system"
    readonly property string appearanceMode: SettingsService.get("appearance.appIconAppearance") || "auto"
    readonly property string tintSource: SettingsService.get("appearance.appIconTintSource") || "theme"
    readonly property string customTint: SettingsService.get("appearance.appIconTintColor") || ""

    readonly property bool wantMatugen: root.style === "tinted" && root.tintSource === "matugen"

    readonly property color resolvedTint: {
        if (root.tintSource === "system")
            return Cocoa.AppIcons.systemTintColor
        if (root.tintSource === "matugen")
            return ThemeService.matugenPalette ? Qt.color(ThemeService.matugenPalette.A) : Theme.accentCyan
        if (root.tintSource === "custom" && /^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/.test(root.customTint))
            return Qt.color(root.customTint)
        return Theme.accentCyan
    }

    function sync() {
        ThemeService.iconMatugen = root.wantMatugen
        if (!root.supported)
            return
        Cocoa.AppIcons.mode = root.style
        Cocoa.AppIcons.appearance = root.appearanceMode
        Cocoa.AppIcons.autoDark = ThemeService.dark
        Cocoa.AppIcons.tintColor = root.resolvedTint
    }

    readonly property bool clearActive: root.supported && Cocoa.AppIcons.effectiveMode === "clear"
    readonly property bool clearDark: Cocoa.AppIcons.effectiveDark

    function exists(name) {
        return Cocoa.AppIcons.exists(name)
    }

    function urlFor(name) {
        return Cocoa.AppIcons.urlFor(name)
    }

    function clearMaskFor(name) {
        return (root.clearActive && name && Cocoa.AppIcons.exists(name))
            ? Cocoa.AppIcons.maskUrlFor(name)
            : ""
    }

    onStyleChanged: root.sync()
    onAppearanceModeChanged: root.sync()
    onTintSourceChanged: root.sync()
    onResolvedTintChanged: root.sync()
    onWantMatugenChanged: root.sync()

    Connections {
        target: ThemeService
        function onDarkChanged() { root.sync() }
        function onMatugenPaletteChanged() { root.sync() }
    }

    Connections {
        target: SettingsService
        function onLoadedChanged() { root.sync() }
    }

    Connections {
        target: Cocoa.AppIcons
        function onConfigChanged() {
            IconCursorService.bumpRevision()
        }
    }

    Component.onCompleted: {
        root.sync()
        IconCursorService.macAppIcons = root
        IconCursorService.bumpRevision()
    }

    Component.onDestruction: {
        ThemeService.iconMatugen = false
        if (IconCursorService.macAppIcons === root) {
            IconCursorService.macAppIcons = null
            IconCursorService.bumpRevision()
        }
    }

    IpcHandler {
        target: "appicons"

        function check(): string {
            return root.supported ? "ok" : "unsupported"
        }

        function get(): string {
            return root.style
        }

        function set(style: string): string {
            const s = (style || "").trim().toLowerCase()
            if (s !== "system" && s !== "default" && s !== "dark" && s !== "clear" && s !== "tinted")
                return "invalid"
            SettingsService.set("appearance.appIconStyle", s)
            return "ok"
        }

        function setAppearance(mode: string): string {
            const a = (mode || "").trim().toLowerCase()
            if (a !== "auto" && a !== "light" && a !== "dark")
                return "invalid"
            SettingsService.set("appearance.appIconAppearance", a)
            return "ok"
        }

        function setTintSource(src: string): string {
            const t = (src || "").trim().toLowerCase()
            if (t !== "theme" && t !== "matugen" && t !== "system" && t !== "custom")
                return "invalid"
            SettingsService.set("appearance.appIconTintSource", t)
            return "ok"
        }

        function setTintColor(hex: string): string {
            const h = (hex || "").trim()
            if (h !== "" && !/^#[0-9a-fA-F]{6}$/.test(h))
                return "invalid"
            SettingsService.set("appearance.appIconTintColor", h)
            if (h !== "")
                SettingsService.set("appearance.appIconTintSource", "custom")
            return "ok"
        }

        function status(): string {
            return JSON.stringify({
                supported: root.supported,
                style: root.style,
                appearance: root.appearanceMode,
                tintSource: root.tintSource,
                customTint: root.customTint,
                effectiveMode: Cocoa.AppIcons.effectiveMode,
                effectiveDark: Cocoa.AppIcons.effectiveDark,
                effectiveTint: String(Cocoa.AppIcons.effectiveTintColor),
                systemMode: Cocoa.AppIcons.systemMode,
                cacheKey: Cocoa.AppIcons.cacheKey
            })
        }
    }
}
