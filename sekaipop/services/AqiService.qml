pragma Singleton

import QtQuick
import Quickshell

// Air quality from Open-Meteo (free, no key; same provider as the weather), shared by
// the bar's weather popup (AqiPanel.qml) and the desktop weather card, so there is ONE
// reading and ONE request however many bars and cards are showing it.
//
// It only polls while somebody is looking: a view that shows air quality holds an
// AqiDemand { active: ... } (AqiDemand.qml), which counts it in (watch(1)) and out
// (watch(-1)). With nobody watching the timer is off.
//
//   AqiService.aqi / .level.status / .level.color / .dominantInfo / .pollutants ...
//   AqiService.refresh()   AqiService.refreshIfStale()
//
// The place: Settings -> General -> Weather -> Air quality location (latitude / longitude,
// keys aqi.latitude / aqi.longitude in SettingsService). A value that is empty, not a
// number or out of range falls back to Aurangabad and `placeInvalid` turns true so the
// settings page can say so.
//
// This is the ONLY air-quality implementation: the bar popup (WeatherPopup.qml ->
// AqiPanel.qml) and the desktop weather card (WeatherCardWidget.qml) both read it.
Singleton {
    id: root

    // ---- the place (Settings) ----
    readonly property real fallbackLatitude: 19.8762     // Aurangabad
    readonly property real fallbackLongitude: 75.3433

    // Typed in Settings as text (so a text field can hold it), parsed here.
    readonly property real rawLatitude: parseFloat(String(SettingsService.get("aqi.latitude")).trim().replace(",", "."))
    readonly property real rawLongitude: parseFloat(String(SettingsService.get("aqi.longitude")).trim().replace(",", "."))
    readonly property bool latitudeValid: isFinite(root.rawLatitude) && root.rawLatitude >= -90 && root.rawLatitude <= 90
    readonly property bool longitudeValid: isFinite(root.rawLongitude) && root.rawLongitude >= -180 && root.rawLongitude <= 180
    readonly property bool placeInvalid: !root.latitudeValid || !root.longitudeValid

    readonly property real latitude: root.latitudeValid ? root.rawLatitude : root.fallbackLatitude
    readonly property real longitude: root.longitudeValid ? root.rawLongitude : root.fallbackLongitude

    // "19.88°N, 75.34°E": what AqiPanel shows under the numeral.
    readonly property string placeLabel: Math.abs(root.latitude).toFixed(2) + "\u00b0" + (root.latitude >= 0 ? "N" : "S")
                                         + ", " + Math.abs(root.longitude).toFixed(2) + "\u00b0" + (root.longitude >= 0 ? "E" : "W")

    property int refreshMinutes: 30
    // How many views are showing air quality right now (see AqiDemand.qml).
    property int watchers: 0
    function watch(delta) {
        const was = root.watchers
        root.watchers = Math.max(0, root.watchers + delta)
        if (was === 0 && root.watchers > 0)
            root.refreshIfStale()
    }

    property bool loading: false
    property bool ready: false
    property string error: ""
    readonly property bool failed: root.error !== ""
    readonly property string problemText: "Air quality unavailable"
    property string updatedText: ""
    property double lastFetch: 0

    property int aqi: 0
    property string dominant: ""          // pollutant key, e.g. "pm2_5"
    property var pollutants: []           // [{key, label, name, value, unit, sub}]

    // ---- US AQI categories ----
    readonly property var levels: [
        { max: 50,   status: "Good",           color: "#4cd964",
          advice: "Air quality is satisfactory. Enjoy outdoor activities.",
          tip: "Air is clean. A great time to be outdoors." },
        { max: 100,  status: "Moderate",       color: "#ffd60a",
          advice: "Acceptable for most people. Unusually sensitive people should consider limiting long outdoor exertion.",
          tip: "Fine for most. Very sensitive people should limit long outdoor effort." },
        { max: 150,  status: "Sensitive",      color: "#ff9f0a",
          advice: "Children, older adults and people with asthma or heart/lung conditions should cut back on prolonged outdoor exertion.",
          tip: "Kids, elders and asthma or heart patients: cut back on long outdoor effort." },
        { max: 200,  status: "Unhealthy",      color: "#ff453a",
          advice: "Everyone may start to feel effects. Limit outdoor exercise; sensitive groups should stay indoors.",
          tip: "Limit outdoor exercise. Sensitive groups should stay indoors." },
        { max: 300,  status: "Very Unhealthy", color: "#bf5af2",
          advice: "Avoid outdoor activity. Keep windows closed and run an air purifier if you have one.",
          tip: "Avoid outdoor activity. Keep windows shut; use a purifier if you have one." },
        { max: 99999, status: "Hazardous",     color: "#c2185b",
          advice: "Health emergency. Stay indoors; wear an N95/FFP2 mask if you must go out.",
          tip: "Stay indoors. Wear an N95 mask if you must go out." }
    ]

    function levelIndexFor(v) {
        for (let i = 0; i < root.levels.length; i++)
            if (v <= root.levels[i].max)
                return i
        return root.levels.length - 1
    }
    function levelFor(v) { return root.levels[root.levelIndexFor(v)] }

    readonly property int levelIndex: root.levelIndexFor(root.aqi)
    readonly property var level: root.levels[root.levelIndex]

    readonly property var keys: ["pm2_5", "pm10", "ozone", "nitrogen_dioxide", "sulphur_dioxide", "carbon_monoxide"]
    readonly property var labels: ({
        "pm2_5": "PM2.5", "pm10": "PM10", "ozone": "O₃",
        "nitrogen_dioxide": "NO₂", "sulphur_dioxide": "SO₂", "carbon_monoxide": "CO"
    })
    readonly property var names: ({
        "pm2_5": "Fine particles (PM2.5)", "pm10": "Coarse dust (PM10)", "ozone": "Ozone (O₃)",
        "nitrogen_dioxide": "Nitrogen dioxide (NO₂)", "sulphur_dioxide": "Sulphur dioxide (SO₂)",
        "carbon_monoxide": "Carbon monoxide (CO)"
    })

    // The main pollutant's row (or null).
    readonly property var dominantInfo: {
        for (let i = 0; i < root.pollutants.length; i++)
            if (root.pollutants[i].key === root.dominant)
                return root.pollutants[i]
        return null
    }

    // Each request carries a number; only the newest one may write the result, so a
    // change of place while a request is in flight is never answered by the old place.
    property int seq: 0
    property var inflight: null

    function refresh(force) {
        if (root.loading && force !== true)
            return
        if (root.inflight) {
            const old = root.inflight
            root.inflight = null
            root.seq++
            old.abort()
        }
        root.loading = true
        const id = ++root.seq
        const q = root.keys.concat(root.keys.map(k => "us_aqi_" + k)).concat(["us_aqi"]).join(",")
        const url = "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=" + root.latitude
                  + "&longitude=" + root.longitude + "&current=" + q + "&timezone=auto"
        const xhr = new XMLHttpRequest()
        xhr.timeout = 15000
        root.inflight = xhr
        xhr.ontimeout = function () {
            if (id !== root.seq)
                return
            root.inflight = null
            root.loading = false
            root.error = "Timed out"
        }
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE || id !== root.seq)
                return
            root.inflight = null
            root.loading = false
            if (xhr.status !== 200) {
                if (xhr.status !== 0 || root.error === "")
                    root.error = xhr.status === 0 ? "No connection" : "HTTP " + xhr.status
                return
            }
            try {
                const j = JSON.parse(xhr.responseText)
                const c = j.current
                const u = j.current_units
                const list = []
                let best = -1
                let bestKey = ""
                for (const k of root.keys) {
                    const sub = c["us_aqi_" + k] ?? 0
                    list.push({ key: k, label: root.labels[k], name: root.names[k],
                                value: c[k] ?? 0, unit: u[k] ?? "", sub: sub })
                    if (sub > best) { best = sub; bestKey = k }
                }
                root.pollutants = list
                root.dominant = bestKey
                root.aqi = Math.round(c.us_aqi ?? best)
                root.error = ""
                root.ready = true
                root.lastFetch = Date.now()
                root.updatedText = "Updated " + Qt.formatTime(new Date(), "hh:mm")
            } catch (e) {
                root.error = "Bad response"
            }
        }
        xhr.open("GET", url)
        xhr.send()
    }

    // Opening the popup asks for a fresh reading when the last is a few minutes old.
    function refreshIfStale() {
        if (root.lastFetch === 0 || Date.now() - root.lastFetch > 5 * 60000)
            root.refresh()
    }

    Timer {
        interval: root.refreshMinutes * 60000
        running: root.watchers > 0
        repeat: true
        onTriggered: root.refresh()
    }

    // A new place: forget the old reading (it is for somewhere else) and look again.
    // Latitude and longitude usually change one after the other, so look once, a moment
    // later, with both.
    function placeChanged() {
        root.ready = false
        root.aqi = 0
        root.dominant = ""
        root.pollutants = []
        root.lastFetch = 0
        root.error = ""
        if (root.watchers > 0)
            placeDebounce.restart()
    }

    Timer {
        id: placeDebounce
        interval: 400
        onTriggered: root.refresh(true)
    }

    onLatitudeChanged: root.placeChanged()
    onLongitudeChanged: root.placeChanged()
}
