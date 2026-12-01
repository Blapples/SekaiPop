import QtQuick
import Quickshell
import qs.services
import qs.modules.common

// One compact summary row; text fields and icon choices are built only on request.
Column {
    id: root
    property var place
    property bool choosingIcon: false
    property bool editingFolder: false
    readonly property var mt: Theme.of(QsWindow.window)
    readonly property int folderIndex: FilesStackService.folders.findIndex(folder => folder.key === root.place.key)
    readonly property bool narrowRow: root.width < 540
    width: parent ? parent.width : 600
    spacing: 8

    Item {
        id: summary
        width: parent.width
        height: root.narrowRow ? 112 : 60

        KeyRoundButton {
            y: 4
            icon: root.place.icon
            tip: "Change icon"
            lit: root.choosingIcon
            onClicked: root.choosingIcon = !root.choosingIcon
        }

        Column {
            x: 56
            y: 4
            width: Math.max(0, summary.width - x - (root.narrowRow ? 0 : actions.width + 12))
            spacing: 2

            Text {
                width: parent.width
                text: (root.folderIndex + 1) + ". " + root.place.label
                textFormat: Text.PlainText
                color: root.mt.pInk
                font.family: root.mt.fontFamily
                font.pixelSize: 18
                font.weight: Font.ExtraBold
                elide: Text.ElideRight
            }

            Text {
                width: parent.width
                text: root.place.path
                textFormat: Text.PlainText
                color: root.mt.pInkSub
                font.family: root.mt.fontFamily
                font.pixelSize: 14
                elide: Text.ElideMiddle
            }
        }

        Row {
            id: actions
            y: root.narrowRow ? 58 : 4
            anchors.right: parent.right
            spacing: 6

            KeyRoundButton {
                icon: "edit"
                tip: "Edit name and path"
                lit: root.editingFolder
                onClicked: root.editingFolder = !root.editingFolder
            }

            KeyRoundButton {
                icon: "folder_open"
                tip: "Change folder"
                lit: FilesStackService.pickingFor === root.place.key
                enabled: !FilesStackService.folderPicking
                onClicked: FilesStackService.pickFolder(root.place.key)
            }

            KeyRoundButton {
                icon: "push_pin"
                tip: "Use as starting folder"
                lit: FilesStackService.configuredRoot === root.place.path
                onClicked: SettingsService.set("dock.files.folder", FilesStackService.placePath(root.place.key))
            }

            KeyRoundButton {
                icon: "arrow_upward"
                tip: "Move up"
                enabled: root.folderIndex > 0
                opacity: enabled ? 1 : 0.35
                onClicked: FilesStackService.moveFolder(root.place.key, -1)
            }

            KeyRoundButton {
                icon: "arrow_downward"
                tip: "Move down"
                enabled: root.folderIndex >= 0 && root.folderIndex < FilesStackService.folders.length - 1
                opacity: enabled ? 1 : 0.35
                onClicked: FilesStackService.moveFolder(root.place.key, 1)
            }

            KeyRoundButton {
                icon: "remove_circle"
                tip: "Remove shortcut (keep files)"
                onClicked: FilesStackService.removeFolder(root.place.key)
            }
        }

        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Qt.rgba(root.mt.pLine.r, root.mt.pLine.g, root.mt.pLine.b, 0.16)
        }
    }

    Loader {
        width: parent.width
        active: root.editingFolder
        visible: active
        sourceComponent: Component {
            Column {
                width: root.width
                spacing: 8

                SettingText {
                    width: parent.width
                    label: "Name"
                    value: root.place.label
                    clearable: false
                    onSubmitted: text => FilesStackService.updateFolder(root.place.key, text, root.place.path)
                }

                SettingText {
                    width: parent.width
                    label: "Path"
                    value: root.place.path
                    clearable: false
                    onSubmitted: text => FilesStackService.setPlacePath(root.place.key, text)
                }
            }
        }
    }

    Loader {
        width: parent.width
        active: root.choosingIcon
        visible: active
        sourceComponent: Component {
            SettingChoice {
                width: root.width
                label: "Folder icon"
                sublabel: "Automatic follows the folder name"
                current: root.place.iconChoice || "auto"
                options: FilesStackService.folderIconChoices
                onPicked: id => {
                    const key = root.place.key
                    root.choosingIcon = false
                    FilesStackService.setFolderIcon(key, id)
                }
            }
        }
    }
}
