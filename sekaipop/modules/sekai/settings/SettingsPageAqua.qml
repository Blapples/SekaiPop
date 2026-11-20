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
        title: "Tiling & yabai"

        Text {
            width: page.fullWidth
            text: "yabai controls macOS window tiling, spaces, and padding. Changes apply instantly to your active display."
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
            detail: "Reserve 40 px for top bar in yabai"
            onActivated: Quickshell.execDetached(["yabai", "-m", "config", "external_bar", "all:40:0"])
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
                Quickshell.execDetached(["/usr/bin/swift", Directories.script("macos/menubar.swift"), "autohide", "set", next ? "true" : "false"])
            }
        }

        SettingAction {
            icon: "tune"
            label: "Control Center settings"
            detail: "Open macOS Control Center & Menu Bar preferences"
            onActivated: Quickshell.execDetached(["/usr/bin/swift", Directories.script("macos/menubar.swift"), "settings"])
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
