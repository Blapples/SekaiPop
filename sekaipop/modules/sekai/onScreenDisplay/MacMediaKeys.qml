import QtQuick
import Quickshell.Cocoa as Cocoa
import qs.services

Item {
    id: root

    Connections {
        target: Cocoa.MediaKeys

        function onVolumeUp(): void {
            OSDSource.volumeUp()
        }

        function onVolumeDown(): void {
            OSDSource.volumeDown()
        }

        function onMute(): void {
            OSDSource.toggleMute()
        }

        function onBrightnessUp(): void {
            OSDSource.brightnessUp()
        }

        function onBrightnessDown(): void {
            OSDSource.brightnessDown()
        }
    }
}
