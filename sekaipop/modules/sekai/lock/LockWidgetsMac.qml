import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Native macOS Lock Screen Widget Overlay.
// Rendered on top of macOS loginwindow (at CGShieldingWindowLevel + 1 with
// canBecomeVisibleWithoutLogin: true).
// The center of the screen is completely transparent and click-through,
// allowing Apple's native user avatar, password box, and Touch ID prompt
// to operate natively without obstruction, while SekaiPop renders custom
// widgets (live clock, locked-since time, lyrics, battery) on top of the
// native lock screen.
Item {
    id: root

    property real uiScale: 1
    property string screenName: ""

    readonly property real u: Math.max(0.65, root.height / 1080) * root.uiScale
    function px(n) {
        return Math.round(n * root.u)
    }

    readonly property bool use24h: SettingsService.get("clock.format") === "24h"
    readonly property bool showDate: SettingsService.flag("clock.showDate")

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    BatterySource {
        id: battery
    }

    MediaSource {
        id: mediaSrc
    }

    // ===== Top Left: Clock & Date & Locked Since =====
    Column {
        id: clockColumn
        x: root.px(64)
        y: root.px(48)
        spacing: root.px(8)

        Row {
            spacing: root.px(12)

            Text {
                id: bigTime
                text: Qt.formatDateTime(clock.date, root.use24h ? "HH:mm" : "h:mm")
                color: "white"
                font.family: Theme.fontFamily
                font.pixelSize: root.px(82)
                font.weight: Font.ExtraBold
                font.styleName: Theme.fontStyleBold

                // Soft shadow for legibility over any macOS lockscreen wallpaper
                Rectangle {
                    z: -1
                    anchors.fill: parent
                    anchors.margins: -root.px(8)
                    radius: root.px(16)
                    color: Qt.rgba(0, 0, 0, 0.25)
                }
            }

            Rectangle {
                visible: !root.use24h
                anchors.verticalCenter: bigTime.verticalCenter
                width: ampmText.implicitWidth + root.px(24)
                height: root.px(40)
                radius: root.px(10)
                color: LockPalette.mint

                Text {
                    id: ampmText
                    anchors.centerIn: parent
                    text: Qt.formatDateTime(clock.date, "AP")
                    color: LockPalette.cBorder
                    font.family: Theme.fontFamily
                    font.pixelSize: root.px(22)
                    font.weight: Font.ExtraBold
                    font.styleName: Theme.fontStyleBold
                }
            }
        }

        Text {
            text: Qt.formatDateTime(clock.date, "dddd, MMMM d")
            color: "white"
            font.family: Theme.fontFamily
            font.pixelSize: root.px(26)
            font.weight: Font.Bold
            font.styleName: Theme.fontStyleBold
            opacity: 0.9

            Rectangle {
                z: -1
                anchors.fill: parent
                anchors.margins: -root.px(6)
                radius: root.px(10)
                color: Qt.rgba(0, 0, 0, 0.20)
            }
        }

        // Locked since timestamp capsule
        Rectangle {
            height: root.px(46)
            width: lockedRow.implicitWidth + root.px(36)
            radius: height / 2
            color: Qt.rgba(0, 0, 0, 0.45)

            Row {
                id: lockedRow
                anchors.centerIn: parent
                spacing: root.px(8)

                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "lock"
                    size: root.px(20)
                    fill: 1
                    color: LockPalette.mint
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Locked since " + Qt.formatDateTime(LockState.lockedAt, root.use24h ? "HH:mm" : "h:mm AP")
                    color: "white"
                    font.family: Theme.fontFamily
                    font.pixelSize: root.px(18)
                    font.weight: Font.Bold
                }
            }
        }
    }

    // ===== Top Right: Battery Capsule =====
    Rectangle {
        id: batteryCap
        visible: battery.available
        anchors.right: parent.right
        anchors.rightMargin: root.px(64)
        y: root.px(48)
        height: root.px(50)
        width: batteryRow.implicitWidth + root.px(36)
        radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.45)

        readonly property string glyph: {
            if (battery.isCharging) return "battery_android_frame_bolt"
            if (battery.percentage >= 100) return "battery_android_frame_full"
            const bucket = Math.ceil(battery.percentage / (100 / 6))
            return "battery_android_frame_" + Math.max(1, Math.min(6, bucket))
        }

        Row {
            id: batteryRow
            anchors.centerIn: parent
            spacing: root.px(8)

            MaterialIcon {
                anchors.verticalCenter: parent.verticalCenter
                name: batteryCap.glyph
                size: root.px(24)
                color: battery.isLow ? "#ff8a8d" : "white"
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: battery.percentage + "%"
                color: "white"
                font.family: Theme.fontFamily
                font.pixelSize: root.px(20)
                font.weight: Font.Bold
            }
        }
    }

    // ===== Bottom Left: Synced Music Lyrics =====
    LockLyrics {
        anchors.left: parent.left
        anchors.leftMargin: root.px(64)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.px(48)
        media: mediaSrc
        px: root.px
        maxWidth: root.px(700)
    }
}
