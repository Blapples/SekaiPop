import QtQuick

// "Somebody is showing air quality": while `active` is true this counts itself in
// AqiService (which only polls while the count is above zero). Counting is safe in any
// order of signals: the first evaluation, a change, or the owner being destroyed.
//
//   AqiDemand { active: root.open && root.airTab }
QtObject {
    id: root

    property bool active: false
    property bool counted: false

    onActiveChanged: root.sync()

    function sync() {
        if (root.active === root.counted)
            return
        root.counted = root.active
        AqiService.watch(root.active ? 1 : -1)
    }

    Component.onCompleted: root.sync()
    Component.onDestruction: {
        if (root.counted) {
            root.counted = false
            AqiService.watch(-1)
        }
    }
}
