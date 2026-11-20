import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Cocoa as Cocoa
import qs.services

Item {
    id: root

    Component.onCompleted: {
        const saved = SettingsService.get("aqua.colorProfile")
        if (saved && saved !== "" && Cocoa.ColorProfile.supported) {
            Cocoa.ColorProfile.setProfile(saved)
        }
    }

    IpcHandler {
        target: "colorprofile"

        function check(): string {
            if (!Cocoa.ColorProfile.supported) return "unsupported"
            return "ok"
        }

        function get(): string {
            return Cocoa.ColorProfile.activeProfile
        }

        function isWideGamut(): string {
            return Cocoa.ColorProfile.isWideGamut ? "true" : "false"
        }

        function set(name: string): string {
            const ok = Cocoa.ColorProfile.setProfile(name)
            if (ok) {
                SettingsService.set("aqua.colorProfile", name === "default" || name === "factory" ? "" : name)
            }
            return ok ? "ok" : "fail"
        }

        function reset(): string {
            const ok = Cocoa.ColorProfile.resetProfile()
            if (ok) {
                SettingsService.set("aqua.colorProfile", "")
            }
            return ok ? "ok" : "fail"
        }

        function list(): string {
            const list = Cocoa.ColorProfile.availableProfiles
            return list.map(p => p.name + (p.isWideGamut ? " [Wide Gamut]" : "")).join("\n")
        }

        function displays(): string {
            const dList = Cocoa.ColorProfile.displays
            return dList.map(d => "Display " + d.id + ": " + d.name + (d.isMain ? " (Main)" : "") + " -> " + d.currentProfile + (d.isWideGamut ? " [Wide Gamut]" : "")).join("\n")
        }
    }
}
