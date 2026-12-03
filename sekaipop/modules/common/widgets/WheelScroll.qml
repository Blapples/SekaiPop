import QtQuick
import Quickshell
import qs.modules.common

// One mouse-wheel feel for every scrolling list in the shell (the phone's
// notifications, Settings, the launcher's clipboard, the Quick Panel dialogs...).
// Put it next to the Flickable / ListView / GridView (same parent) and point
// `scroller` at it:
//
//   WheelScroll { scroller: list }
//   ListView { id: list ... }
//
// A mouse notch moves `Theme.wheelStep` px (a bit more than Qt's own, which is
// small and differs from one list to the next); a touchpad moves 1:1 with the
// fingers (both through Theme.wheelPx). It only takes wheel events, so clicks and
// drags go through to the list as before. `orientation: Qt.Horizontal` is for a
// row that scrolls sideways. It is hidden / disabled whenever the list is, so a
// list that is faded out or switched off does not keep eating the wheel.
//
// `smooth: true` makes each mouse notch glide to its target instead of jumping.
// Off by default, so other lists are unchanged.
//
// `touchpadFlick: true` adds momentum after a touchpad swipe. The release
// velocity is an exponential moving average over the swipe, and the glide's
// distance and duration both scale with it (slow swipe = short, quick glide;
// fast swipe = long glide). Off by default.
Item {
    id: root

 
    property Flickable scroller: null
    property int step: Theme.wheelStep
    property real pixelFactor: 1
    property int orientation: Qt.Vertical

    // Mouse notches glide to their target instead of jumping.
    property bool smooth: false
    property int smoothDuration: 220

    // Touchpad momentum.
    property bool touchpadFlick: false
    // Longest / shortest momentum glide, in ms.
    property int flickDuration: 420
    property int flickMinDuration: 200
    // Glide distance = release velocity (px/ms) * flickReach, capped at flickMaxDistance.
    property real flickReach: 380
    property real flickMaxDistance: 1200
    // Below this release velocity (px/ms) there is no momentum.
    property real flickMinVelocity: 0.2
    // 0..1; higher follows the newest events more closely, lower is steadier.
    property real velocitySmoothing: 0.35
    // Silence (ms) after which the next pixel event starts a new gesture.
    property int gestureGap: 100

    // True while any glide is running (lists can use it, e.g. to pause hover effects).
    readonly property bool gliding: glide.running || flickAnim.running

    property real lastPixelTime: 0
    property real pixelVelocity: 0

    // Stops any glide in progress (for code that moves the list itself).
    function cancel() {
        glide.stop()
        flickAnim.stop()
        touchpadIdle.stop()
        resetVelocity()
    }

    function resetVelocity() {
        lastPixelTime = 0
        pixelVelocity = 0
    }

    function clamp(v, lo, hi) {
        return Math.max(lo, Math.min(hi, v))
    }

    // Scroll range of the list along the active axis.
    function bounds() {
        const f = scroller
        if (root.orientation === Qt.Horizontal) {
            const lo = f.originX - f.leftMargin
            return {
                lo: lo,
                hi: Math.max(lo, f.originX + f.contentWidth - f.width + f.rightMargin)
            }
        }
        const lo = f.originY - f.topMargin
        return {
            lo: lo,
            hi: Math.max(lo, f.originY + f.contentHeight - f.height + f.bottomMargin)
        }
    }

    anchors.fill: scroller
    z: 50
    visible: root.scroller ? root.scroller.visible : true
    enabled: root.scroller ? root.scroller.enabled : true

    // Mouse notch glide.
    NumberAnimation {
        id: glide

        target: root.scroller
        property: root.orientation === Qt.Horizontal ? "contentX" : "contentY"
        duration: root.smoothDuration
        easing.type: Easing.OutCubic
    }

    // Touchpad momentum glide. Duration is set per flick from its distance.
    NumberAnimation {
        id: flickAnim

        target: root.scroller
        property: root.orientation === Qt.Horizontal ? "contentX" : "contentY"
        easing.type: Easing.OutQuart
    }

    // Fires once the touchpad stops sending pixel events: start the momentum.
    Timer {
        id: touchpadIdle

        interval: 75
        repeat: false

        onTriggered: {
            const f = root.scroller
            const v = root.pixelVelocity
            root.resetVelocity()

            if (!f || !root.touchpadFlick)
                return
                if (Math.abs(v) < root.flickMinVelocity)
                    return

                    const sideways = root.orientation === Qt.Horizontal
                    const b = root.bounds()
                    const cur = sideways ? f.contentX : f.contentY

                    const distance = root.clamp(v * root.flickReach,
                                                -root.flickMaxDistance, root.flickMaxDistance)
                    const target = root.clamp(cur - distance, b.lo, b.hi)
                    const travelled = Math.abs(target - cur)
                    if (travelled < 2)
                        return

                        // Longer glides last longer, shorter ones settle quickly.
                        const t = Math.min(1, travelled / root.flickMaxDistance)
                        flickAnim.duration = Math.round(root.flickMinDuration
                        + (root.flickDuration - root.flickMinDuration) * t)
                        flickAnim.from = cur
                        flickAnim.to = target
                        flickAnim.start()
        }
    }

    // Grabbing or flicking the list takes over from any glide.
    Connections {
        target: root.scroller

        function onMovementStarted() {
            root.cancel()
        }
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

        onWheel: event => {
            const f = root.scroller
            if (!f)
                return

                const sideways = root.orientation === Qt.Horizontal
                const px = event.pixelDelta.y !== 0
                || (sideways && event.pixelDelta.x !== 0)

                const d = Theme.wheelPx(event, sideways)
                * (px ? root.pixelFactor : root.step / Theme.wheelStep)
                if (d === 0)
                    return

                    const b = root.bounds()
                    if (b.hi <= b.lo)
                        return

                        const cur = sideways ? f.contentX : f.contentY

                        f.cancelFlick()

                        // Touchpad: follow the fingers 1:1, track velocity, glide on release.
                        if (px && root.touchpadFlick) {
                            glide.stop()
                            flickAnim.stop()

                            const now = Date.now()
                            const gap = root.lastPixelTime > 0 ? now - root.lastPixelTime : -1

                            if (gap < 0 || gap > root.gestureGap) {
                                // First event of a new gesture: nothing to measure yet.
                                root.pixelVelocity = 0
                            } else {
                                const sample = d / Math.max(1, gap)
                                const a = root.velocitySmoothing
                                root.pixelVelocity = root.pixelVelocity * (1 - a) + sample * a
                            }
                            root.lastPixelTime = now

                            const v = root.clamp(cur - d, b.lo, b.hi)
                            if (sideways)
                                f.contentX = v
                                else
                                    f.contentY = v

                                    touchpadIdle.restart()
                                    return
                        }

                        // Mouse notches (and touchpad when momentum is off).
                        touchpadIdle.stop()
                        flickAnim.stop()
                        root.resetVelocity()

                        if (root.smooth && !px) {
                            // Stack onto a running glide so fast notches accumulate.
                            const base = glide.running ? glide.to : cur

                            glide.stop()
                            glide.from = cur
                            glide.to = root.clamp(base - d, b.lo, b.hi)
                            glide.start()
                        } else {
                            glide.stop()

                            const v = root.clamp(cur - d, b.lo, b.hi)
                            if (sideways)
                                f.contentX = v
                                else
                                    f.contentY = v
                        }
        }
    }
}
