import Quickshell
import Quickshell.Io
import QtQuick
import "../modules/common/functions/ResourceMath.js" as RM

// The system side of the resource indicator (with MediaSource.qml,
// TraySource.qml, NotificationSource.qml, QuickSource.qml — one of the
// files that talk to the system).
//
//   Linux   polls /proc directly via FileView
//   macOS   reads in-process Quickshell.Cocoa.SystemStats (Mach host_statistics64
//           + hw.memsize), loaded dynamically so Linux shells never import Quickshell.Cocoa
//
//   cpuPercent   0-100, from the delta between two tick samples
//                (a single read can't tell you usage, only totals since
//                boot — you need two samples and the difference)
//   memPercent   0-100, used vs total (MemTotal vs MemAvailable on Linux;
//                active + wired + compressor on macOS)
//   memUsedLabel / memTotalLabel   e.g. "6.1", "16.0" (GB, one decimal)
//
// Every Bar.qml instantiates its own copy (like MediaSource). On macOS,
// SystemStats is a process-wide singleton, so ResourceMath.watchMac()
// refcounts active bars and pauses SystemStats.interval when none want it.
Scope {
    id: root

    property real cpuPercent: 0
    property real memPercent: 0
    property string memUsedLabel: "--"
    property string memTotalLabel: "--"

    property var previousCpuStats: null

    // False stops polling (Bar.qml turns it off while the CPU & RAM module
    // is not on this bar and its popup is closed). Starting it again reads
    // at once; the CPU figure is a difference, so it is re-primed and is
    // right from the second read on, the same as right after the shell starts.
    property bool wanted: true

    readonly property bool isMac: Qt.platform.os === "osx"
    property var macBox: null
    property var macStats: null
    property bool macFailed: false
    property bool macCounted: false

    function gbLabel(kb) {
        return RM.gbLabel(kb)
    }

    function ensureMacStats() {
        if (!root.isMac || root.macFailed)
            return false
        if (root.macStats)
            return true
        try {
            const box = Qt.createQmlObject(
                'import QtQuick; import Quickshell.Cocoa as Cocoa; QtObject { readonly property var stats: Cocoa.SystemStats }',
                root,
                "ResourceMacStats"
            )
            if (box && box.stats) {
                root.macBox = box
                root.macStats = box.stats
                return true
            }
            root.macFailed = true
        } catch (e) {
            root.macFailed = true
            console.warn("ResourceSource: native SystemStats unavailable: " + e)
        }
        return false
    }

    function sampleMac() {
        if (!root.macStats || !root.wanted)
            return
        const mem = RM.calcMemFromBytes(root.macStats.memTotal, root.macStats.memUsed)
        if (mem) {
            root.memPercent = mem.percent
            root.memUsedLabel = mem.usedLabel
            root.memTotalLabel = mem.totalLabel
        }
        const cpu = RM.calcCpuPercent(root.previousCpuStats, root.macStats.cpuTotal, root.macStats.cpuIdle)
        if (cpu.percent !== null)
            root.cpuPercent = cpu.percent
        root.previousCpuStats = cpu.next
    }

    function syncMacDemand() {
        if (!root.isMac)
            return
        const want = root.wanted
        if (want === root.macCounted)
            return
        if (want) {
            if (!root.ensureMacStats())
                return
            root.macCounted = true
            const res = RM.watchMac(root.macStats, 1, RM.MAC_INTERVAL_MS)
            if (!res.staleBeforeSample)
                root.sampleMac()
        } else {
            root.macCounted = false
            RM.watchMac(root.macStats, -1, RM.MAC_INTERVAL_MS)
        }
    }

    onWantedChanged: {
        if (!wanted)
            previousCpuStats = null
        root.syncMacDemand()
    }

    Component.onCompleted: root.syncMacDemand()

    Component.onDestruction: {
        if (root.isMac && root.macCounted) {
            root.macCounted = false
            RM.watchMac(root.macStats, -1, RM.MAC_INTERVAL_MS)
        }
    }

    Connections {
        target: root.isMac && root.wanted ? root.macStats : null
        function onSampled() {
            RM.markMacFresh()
            root.sampleMac()
        }
    }

    FileView { id: meminfo; path: root.isMac ? "" : "/proc/meminfo" }
    FileView { id: stat; path: root.isMac ? "" : "/proc/stat" }

    Timer {
        interval: 5000
        running: !root.isMac && root.wanted
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            meminfo.reload()
            stat.reload()

            const mem = RM.parseProcMeminfo(meminfo.text())
            if (mem) {
                root.memPercent = mem.percent
                root.memUsedLabel = mem.usedLabel
                root.memTotalLabel = mem.totalLabel
            }

            const ticks = RM.parseProcStat(stat.text())
            if (ticks) {
                const cpu = RM.calcCpuPercent(root.previousCpuStats, ticks.total, ticks.idle)
                if (cpu.percent !== null)
                    root.cpuPercent = cpu.percent
                root.previousCpuStats = cpu.next
            }
        }
    }
}
