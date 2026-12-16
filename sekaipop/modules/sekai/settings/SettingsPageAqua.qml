import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Cocoa as Cocoa
import qs.services
import qs.modules.common
import qs.modules.sekai.quickPanel

// Aqua: macOS desktop options, font rasterization, and yabai window management.
SettingsPage {
    id: page

    readonly property string appIconStyle: SettingsService.get("appearance.appIconStyle") || "system"
    readonly property string appIconAppearance: SettingsService.get("appearance.appIconAppearance") || "auto"
    readonly property string appIconTintSource: SettingsService.get("appearance.appIconTintSource") || "theme"
    readonly property string appIconTintColor: SettingsService.get("appearance.appIconTintColor") || ""
    readonly property string appIconPreviewApp: Cocoa.AppIcons.exists("Safari") ? "Safari" : "Finder"
    readonly property bool appIconToneRelevant: page.appIconStyle === "clear"
        || page.appIconStyle === "tinted"
        || (page.appIconStyle === "system" && (Cocoa.AppIcons.systemMode === "clear" || Cocoa.AppIcons.systemMode === "tinted"))
    readonly property string appIconPreviewTone: page.appIconAppearance === "auto"
        ? (ThemeService.dark ? "dark" : "light")
        : page.appIconAppearance
    readonly property color appIconResolvedTint: {
        if (page.appIconTintSource === "system")
            return Cocoa.AppIcons.systemTintColor
        if (page.appIconTintSource === "matugen")
            return ThemeService.matugenPalette ? Qt.color(ThemeService.matugenPalette.A) : Theme.accentCyan
        if (page.appIconTintSource === "custom" && /^#[0-9a-fA-F]{6}$/.test(page.appIconTintColor))
            return Qt.color(page.appIconTintColor)
        return Theme.accentCyan
    }

    property string yabaiStatus: "checking"

    Process {
        id: yabaiProbe
        command: ["sh", "-c", "command -v yabai >/dev/null 2>&1 || { echo missing; exit 0; }; pgrep -x yabai >/dev/null 2>&1 && echo running || echo stopped"]
        stdout: StdioCollector {
            onStreamFinished: page.yabaiStatus = text.trim() || "stopped"
        }
    }

    onVisibleChanged: if (visible && !yabaiProbe.running) yabaiProbe.running = true

    Process {
        id: iconTintPicker
        command: ["sh", Directories.script("macos/run-swift.sh"), Directories.script("macos/colorpicker.swift")]
        stdout: StdioCollector {
            onStreamFinished: {
                const hex = text.trim()
                if (/^#[0-9a-fA-F]{6}$/.test(hex)) {
                    SettingsService.set("appearance.appIconTintSource", "custom")
                    SettingsService.set("appearance.appIconTintColor", hex)
                }
            }
        }
    }

    SectionCard {
        title: "Typography & fonts"

        Text {
            width: page.fullWidth
            text: "macOS CoreText renders native subpixel glyphs tuned for Retina displays. Qt Quick's distance-field renderer provides GPU vector scaling. Switching rasterizers takes effect upon restarting the shell."
            color: Theme.pInkSub
            font.family: Theme.fontFamily
            font.pixelSize: 15
            wrapMode: Text.WordWrap
        }

        SettingChoice {
            label: "Text rasterizer"
            sublabel: "CoreText native rasterization vs Qt distance fields"
            current: SettingsService.get("appearance.nativeTextRendering") ? "native" : "qt"
            options: [
                { id: "native", label: "Native (CoreText)", icon: "palette" },
                { id: "qt", label: "Qt Quick (Distance Field)", icon: "speed" }
            ]
            onPicked: id => {
                SettingsService.set("appearance.nativeTextRendering", id === "native")
            }
        }

        SettingChoice {
            label: "macOS font smoothing"
            sublabel: "AppleFontSmoothing intensity for CoreText outlines"
            current: String(SettingsService.get("aqua.smoothing"))
            options: [
                { id: "0", label: "Disabled (thin)", icon: "format_color_reset" },
                { id: "1", label: "Light", icon: "contrast" },
                { id: "2", label: "Medium (macOS default)", icon: "palette" },
                { id: "3", label: "Strong", icon: "brush" }
            ]
            onPicked: id => {
                const val = parseInt(id)
                SettingsService.set("aqua.smoothing", val)
                Quickshell.execDetached(["defaults", "write", "-g", "AppleFontSmoothing", "-int", id])
            }
        }

        SettingAction {
            icon: "refresh"
            label: "Restart shell"
            detail: "Restart Quickshell to apply rasterizer changes"
            onActivated: Quickshell.execDetached(["sh", Directories.script("system/restart-shell.sh"), Quickshell.shellDir])
        }
    }

    SectionCard {
        title: "Display & color profiles"

        Text {
            width: page.fullWidth
            text: "macOS uses ColorSync display profiles to accurately map wide color gamuts (P3, Adobe RGB) and SDR/HDR curves to your displays. Switching profiles applies immediately to your screen."
            color: Theme.pInkSub
            font.family: Theme.fontFamily
            font.pixelSize: 15
            wrapMode: Text.WordWrap
        }

        SettingChoice {
            label: "Display profile / Reference mode"
            sublabel: Cocoa.ColorProfile.supported
                ? "Active: " + (Cocoa.ColorProfile.activeProfile !== "" ? Cocoa.ColorProfile.activeProfile : "Default") + (Cocoa.ColorProfile.isWideGamut ? " (Wide Gamut)" : "")
                : "ColorSync not available"
            current: {
                const cur = Cocoa.ColorProfile.activeProfile
                if (!cur || cur === "") return "default"
                if (cur.includes("sRGB") || cur.includes("Internet")) return "srgb"
                if (cur.includes("D50") || cur.includes("Print") || cur.includes("Adobe")) return "print"
                if (cur.includes("Photography")) return "photography"
                if (cur.includes("Cinema") || cur.includes("DCI")) return "cinema"
                if (cur.includes("BT.709") || cur.includes("709")) return "bt709"
                if (cur.includes("Apple XDR") || cur.includes("Color LCD") || cur.includes("500 nits")) return "default"
                return "default"
            }
            options: [
                { id: "default", label: "Default (Apple XDR / Native P3)", icon: "auto_awesome" },
                { id: "srgb", label: "Internet & Web (sRGB Standard)", icon: "crop_original" },
                { id: "photography", label: "Photography (P3-D65)", icon: "palette" },
                { id: "print", label: "Design & Print (P3-D50 / Warm)", icon: "brush" },
                { id: "cinema", label: "Digital Cinema (P3-DCI)", icon: "movie" },
                { id: "bt709", label: "HDTV Video (BT.709)", icon: "tv" }
            ]
            onPicked: id => {
                if (!Cocoa.ColorProfile.supported) return
                if (id === "default") {
                    Cocoa.ColorProfile.resetProfile()
                    SettingsService.set("aqua.colorProfile", "")
                } else {
                    Cocoa.ColorProfile.setProfile(id)
                    SettingsService.set("aqua.colorProfile", id)
                }
            }
        }

        SettingAction {
            icon: "restart_alt"
            label: "Reset to factory profile"
            detail: "Restore default factory color profile for this display"
            onActivated: {
                if (Cocoa.ColorProfile.supported) {
                    Cocoa.ColorProfile.resetProfile()
                    SettingsService.set("aqua.colorProfile", "")
                }
            }
        }

        SettingAction {
            icon: "display_settings"
            label: "macOS Display settings"
            detail: "Open system Displays & Color Profiles settings"
            onActivated: Quickshell.execDetached(["open", "x-apple.systempreferences:com.apple.Displays-Settings.extension"])
        }
    }

    SectionCard {
        title: "App icons"

        Text {
            width: page.fullWidth
            text: Cocoa.AppIcons.supported
                ? "Render Dock, Launcher, Overview, and notification app icons in macOS 26+ Default, Dark, Clear glass, or Tinted styles (synced with macOS, your shell theme, or Matugen wallpaper colours)."
                : "Custom app icon appearance styles (Default, Dark, Clear, Tinted) require macOS 26 or later."
            color: Theme.pInkSub
            font.family: Theme.fontFamily
            font.pixelSize: 15
            wrapMode: Text.WordWrap
        }

        Row {
            visible: Cocoa.AppIcons.supported
            width: page.fullWidth
            spacing: 12

            Repeater {
                model: [
                    { id: "default", label: "Default" },
                    { id: "dark", label: "Dark" },
                    { id: "clear", label: "Clear" },
                    { id: "tinted", label: "Tinted" }
                ]

                delegate: Item {
                    id: previewTile
                    required property var modelData
                    readonly property bool selected: page.appIconStyle === modelData.id
                        || (page.appIconStyle === "system" && Cocoa.AppIcons.effectiveMode === modelData.id)

                    width: Math.floor((page.fullWidth - 36) / 4)
                    height: 92

                    Rectangle {
                        anchors.fill: parent
                        radius: 16
                        color: previewTile.selected
                            ? Qt.rgba(Theme.accentCyan.r, Theme.accentCyan.g, Theme.accentCyan.b, 0.22)
                            : (previewArea.containsMouse ? Theme.pSurfaceHover : Theme.pSurface)
                        border.width: previewTile.selected ? 2.5 : 1.5
                        border.color: previewTile.selected ? Theme.accentCyan : Theme.pLine
                        antialiasing: true
                    }

                    Image {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 10
                        width: 48
                        height: 48
                        asynchronous: true
                        smooth: true
                        mipmap: true
                        fillMode: Image.PreserveAspectFit
                        sourceSize: Qt.size(96, 96)
                        source: Cocoa.AppIcons.supported
                            ? Cocoa.AppIcons.urlFor(
                                page.appIconPreviewApp,
                                previewTile.modelData.id,
                                previewTile.modelData.id === "dark" ? "dark"
                                    : (previewTile.modelData.id === "default" ? "light" : page.appIconPreviewTone),
                                page.appIconResolvedTint
                            )
                            : ""
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 64
                        text: previewTile.modelData.label
                        color: Theme.pInk
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: previewTile.selected ? Font.ExtraBold : Font.DemiBold
                    }

                    MouseArea {
                        id: previewArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: SettingsService.set("appearance.appIconStyle", previewTile.modelData.id)
                    }
                }
            }
        }

        SettingChoice {
            visible: Cocoa.AppIcons.supported
            label: "Icon style"
            sublabel: page.appIconStyle === "system"
                ? "Following macOS (" + Cocoa.AppIcons.systemMode + ")"
                : "Active: " + Cocoa.AppIcons.effectiveMode
            current: page.appIconStyle
            options: [
                { id: "system", label: "System", icon: "desktop_windows" },
                { id: "default", label: "Default", icon: "apps" },
                { id: "dark", label: "Dark", icon: "dark_mode" },
                { id: "clear", label: "Clear", icon: "blur_on" },
                { id: "tinted", label: "Tinted", icon: "palette" }
            ]
            onPicked: id => SettingsService.set("appearance.appIconStyle", id)
        }

        SettingChoice {
            visible: Cocoa.AppIcons.supported && page.appIconToneRelevant
            label: "Glass tone"
            sublabel: "Light or dark glass for Clear & Tinted icons"
            current: page.appIconAppearance
            options: [
                { id: "auto", label: page.appIconStyle === "system" ? "Auto (macOS)" : "Auto (Theme)", icon: "auto_awesome" },
                { id: "light", label: "Light", icon: "light_mode" },
                { id: "dark", label: "Dark", icon: "dark_mode" }
            ]
            onPicked: id => SettingsService.set("appearance.appIconAppearance", id)
        }

        SettingChoice {
            visible: Cocoa.AppIcons.supported && page.appIconStyle === "tinted"
            label: "Tint color"
            sublabel: page.appIconTintSource === "matugen"
                ? (ThemeService.matugenBusy ? "Extracting wallpaper colours…"
                    : (ThemeService.matugenPalette ? "Following wallpaper (matugen)"
                        : (ThemeService.matugenInstalled ? "Waiting for wallpaper palette" : "matugen not installed — using theme accent")))
                : "Accent color applied to Tinted icons"
            current: page.appIconTintSource
            options: [
                { id: "theme", label: "Theme", swatch: [Theme.accentCyan, Theme.accentMint] },
                {
                    id: "matugen",
                    label: "Wallpaper (matugen)",
                    swatch: [
                        ThemeService.matugenPalette ? ThemeService.matugenPalette.A : Theme.accentCyan,
                        ThemeService.matugenPalette ? ThemeService.matugenPalette.B : Theme.accentMint
                    ]
                },
                { id: "system", label: "macOS accent", swatch: [Cocoa.AppIcons.systemTintColor] },
                { id: "custom", label: "Custom", icon: "colorize" }
            ]
            onPicked: id => SettingsService.set("appearance.appIconTintSource", id)
        }

        SettingText {
            visible: Cocoa.AppIcons.supported && page.appIconStyle === "tinted" && page.appIconTintSource === "custom"
            label: "Custom tint"
            sublabel: "Hex colour (#rrggbb)"
            value: page.appIconTintColor
            placeholder: "#04feee"
            onSubmitted: text => {
                const hex = text.startsWith("#") ? text : ("#" + text)
                if (/^#[0-9a-fA-F]{6}$/.test(hex)) {
                    SettingsService.set("appearance.appIconTintColor", hex)
                } else {
                    reset()
                }
            }
            onCleared: SettingsService.set("appearance.appIconTintColor", "")
        }

        SettingAction {
            visible: Cocoa.AppIcons.supported && page.appIconStyle === "tinted" && page.appIconTintSource === "custom"
            icon: "colorize"
            label: "Pick tint from screen"
            detail: page.appIconTintColor !== "" ? "Current: " + page.appIconTintColor : "Sample any pixel on your display"
            busy: iconTintPicker.running
            onActivated: if (!iconTintPicker.running) iconTintPicker.running = true
        }
    }

    SectionCard {
        title: "Overview"

        SettingChoice {
            label: "Board position"
            sublabel: "Which side of the screen the film strip sits on"
            current: SettingsService.get("overview.position")
            options: [
                { id: "left", label: "Left", icon: "align_horizontal_left" },
                { id: "center", label: "Center", icon: "align_horizontal_center" },
                { id: "right", label: "Right", icon: "align_horizontal_right" }
            ]
            onPicked: id => SettingsService.set("overview.position", id)
        }

        SettingSlider {
            width: page.halfWidth
            icon: "grid_view"
            label: "Workspaces shown"
            from: 1
            to: 10
            step: 1
            value: SettingsService.get("overview.workspaces")
            onMoved: v => SettingsService.set("overview.workspaces", Math.round(v))
        }
    }

    SectionCard {
        title: "Tiling & yabai"

        Text {
            width: page.fullWidth
            text: page.yabaiStatus === "missing"
                ? "yabai is not installed. Install yabai for macOS window tiling, spaces, and padding."
                : page.yabaiStatus === "stopped"
                ? "yabai is installed but not running. Start the yabai service to apply tiling changes."
                : "yabai controls macOS window tiling, spaces, and padding. Changes apply instantly to your active display."
            color: Theme.pInkSub
            font.family: Theme.fontFamily
            font.pixelSize: 15
            wrapMode: Text.WordWrap
        }

        SettingChoice {
            label: "Tiling layout"
            sublabel: "How yabai arranges windows across spaces"
            current: SettingsService.get("aqua.yabaiLayout")
            options: [
                { id: "bsp", label: "Binary Tree (BSP)", icon: "splitscreen" },
                { id: "stack", label: "Stacking", icon: "layers" },
                { id: "float", label: "Floating", icon: "picture_in_picture" }
            ]
            onPicked: id => {
                SettingsService.set("aqua.yabaiLayout", id)
                Quickshell.execDetached(["yabai", "-m", "config", "layout", id])
            }
        }

        SettingSlider {
            width: page.halfWidth
            icon: "padding"
            label: "Gaps between windows"
            from: 0
            to: 40
            step: 2
            suffix: " px"
            value: SettingsService.get("aqua.windowGap")
            onMoved: v => {
                const n = Math.round(v)
                SettingsService.set("aqua.windowGap", n)
                Quickshell.execDetached(["yabai", "-m", "config", "window_gap", String(n)])
            }
        }

        SettingSlider {
            width: page.halfWidth
            icon: "crop_free"
            label: "Screen edge padding"
            from: 0
            to: 60
            step: 4
            suffix: " px"
            value: SettingsService.get("aqua.padding")
            onMoved: v => {
                const n = Math.round(v)
                SettingsService.set("aqua.padding", n)
                Quickshell.execDetached(["sh", "-c", "p=" + n + "; yabai -m config top_padding $p; yabai -m config bottom_padding $p; yabai -m config left_padding $p; yabai -m config right_padding $p"])
            }
        }

        SettingChoice {
            label: "Focus follows mouse"
            sublabel: "Change window focus as cursor moves"
            current: SettingsService.get("aqua.focusFollowsMouse")
            options: [
                { id: "disabled", label: "Click to focus", icon: "ads_click" },
                { id: "autofocus", label: "Autofocus", icon: "mouse" },
                { id: "autoraise", label: "Autoraise", icon: "pan_tool" }
            ]
            onPicked: id => {
                SettingsService.set("aqua.focusFollowsMouse", id)
                Quickshell.execDetached(["yabai", "-m", "config", "focus_follows_mouse", id])
            }
        }

        SettingChoice {
            label: "Space transition style"
            sublabel: "Animation when switching Spaces (custom yabai)"
            current: SettingsService.get("aqua.yabaiSpaceStyle")
            options: [
                { id: "slide", label: "Slide", icon: "swipe" },
                { id: "slidevert", label: "Slide vertical", icon: "swap_vert" },
                { id: "slidefadevert", label: "Slide + fade", icon: "blur_linear" },
                { id: "fade", label: "Fade", icon: "gradient" }
            ]
            onPicked: id => {
                SettingsService.set("aqua.yabaiSpaceStyle", id)
                Quickshell.execDetached(["yabai", "-m", "config", "space_transition_style", id])
            }
        }

        SettingSlider {
            width: page.halfWidth
            icon: "animation"
            label: "Window animation"
            from: 0
            to: 0.6
            step: 0.05
            suffix: " s"
            value: SettingsService.get("aqua.yabaiAnimDuration")
            onMoved: v => {
                const n = Math.round(v * 100) / 100
                SettingsService.set("aqua.yabaiAnimDuration", n)
                Quickshell.execDetached(["sh", "-c", "yabai -m config window_animation_duration " + n + "; yabai -m config window_animation_close_duration " + n])
            }
        }

        SettingSlider {
            width: page.halfWidth
            icon: "timelapse"
            label: "Space animation"
            from: 0
            to: 0.6
            step: 0.05
            suffix: " s"
            value: SettingsService.get("aqua.yabaiSpaceDuration")
            onMoved: v => {
                const n = Math.round(v * 100) / 100
                SettingsService.set("aqua.yabaiSpaceDuration", n)
                Quickshell.execDetached(["yabai", "-m", "config", "space_transition_duration", String(n)])
            }
        }

        SettingAction {
            icon: "restart_alt"
            label: "Restart yabai"
            detail: "Restart the yabai window management service"
            onActivated: Quickshell.execDetached(["yabai", "--restart-service"])
        }

        SettingAction {
            icon: "keyboard"
            label: "Keybinds"
            detail: "Open the keybinds panel (skhd / karabiner)"
            onActivated: {
                if (page.host && page.host.keybindsRequested)
                    page.host.keybindsRequested()
            }
        }
    }

    SectionCard {
        title: "macOS desktop"

        Text {
            width: page.fullWidth
            text: "Quickshell runs natively on Cocoa as an accessory overlay. Top status bars reserve screen space through yabai's external bar, and desktop widgets stay on the Bottom window level."
            color: Theme.pInkSub
            font.family: Theme.fontFamily
            font.pixelSize: 15
            wrapMode: Text.WordWrap
        }

        SettingAction {
            icon: "space_bar"
            label: "Reset bar space"
            detail: {
                const pos = BarPositionService.position || "top"
                const px = Math.round(44 * ShellScale.effectiveFor(page.host ? page.host.screenName : ""))
                return pos === "bottom" ? ("Reserve " + px + " px for bottom bar in yabai")
                    : pos === "top" ? ("Reserve " + px + " px for top bar in yabai")
                    : "Clear top/bottom bar reservation in yabai"
            }
            onActivated: {
                const pos = BarPositionService.position || "top"
                const px = Math.round(44 * ShellScale.effectiveFor(page.host ? page.host.screenName : ""))
                const spec = pos === "bottom" ? ("all:0:" + px) : pos === "top" ? ("all:" + px + ":0") : "all:0:0"
                Quickshell.execDetached(["yabai", "-m", "config", "external_bar", spec])
            }
        }
    }

    SectionCard {
        title: "Menu bar & tray"

        Text {
            width: page.fullWidth
            text: "SekaiPop discovers macOS accessory and background apps, displaying their native icons in the bar tray capsule. You can toggle native menu bar auto-hiding or open macOS Control Center settings."
            color: Theme.pInkSub
            font.family: Theme.fontFamily
            font.pixelSize: 15
            wrapMode: Text.WordWrap
        }

        SettingToggle {
            icon: "visibility"
            label: "Auto-hide menu bar"
            checked: SettingsService.get("aqua.menuBarAutoHide")
            onToggled: {
                const next = !SettingsService.get("aqua.menuBarAutoHide")
                SettingsService.set("aqua.menuBarAutoHide", next)
                Quickshell.execDetached(["sh", Directories.script("macos/run-swift.sh"), Directories.script("macos/menubar.swift"), "autohide", "set", next ? "true" : "false"])
            }
        }

        SettingAction {
            icon: "tune"
            label: "Control Center settings"
            detail: "Open macOS Control Center & Menu Bar preferences"
            onActivated: Quickshell.execDetached(["sh", Directories.script("macos/run-swift.sh"), Directories.script("macos/menubar.swift"), "settings"])
        }
    }

    SectionCard {
        title: "Screen lock & security"

        Text {
            width: page.fullWidth
            text: "SekaiPop integrates with macOS's native loginwindow and Secure Enclave. Touch ID and Apple Watch unlock your Mac directly, while SekaiPop provides custom wallpapers, live clock, lyrics, and GLSL transition shaders."
            color: Theme.pInkSub
            font.family: Theme.fontFamily
            font.pixelSize: 15
            wrapMode: Text.WordWrap
        }

        SettingAction {
            icon: "lock"
            label: "Lock screen now"
            detail: "Test lock transition into macOS secure lock"
            onActivated: LockState.lock()
        }
    }
}
