import QtQuick

// Air quality from Open-Meteo (free, no key; same provider as the weather).
// Same shape as WeatherSource: loading / failed / updatedText / refresh() /
// refreshIfStale(), so Bar.qml can treat both alike.
//
//   AqiSource { id: aqi; latitude: weather.latitude; longitude: weather.longitude }
Item {
    id: root

    // New York by default: bind these to the same place the weather uses.
    property real latitude:40.71
    property real longitude:74.01
    property int refreshMinutes: 30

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
          advice: "Air quality is satisfactory. Enjoy outdoor activities." },
        { max: 100,  status: "Moderate",       color: "#ffd60a",
          advice: "Acceptable for most people. Unusually sensitive people should consider limiting long outdoor exertion." },
        { max: 150,  status: "Sensitive",      color: "#ff9f0a",
          advice: "Children, older adults and people with asthma or heart/lung conditions should cut back on prolonged outdoor exertion." },
        { max: 200,  status: "Unhealthy",      color: "#ff453a",
          advice: "Everyone may start to feel effects. Limit outdoor exercise; sensitive groups should stay indoors." },
        { max: 300,  status: "Very Unhealthy", color: "#bf5af2",
          advice: "Avoid outdoor activity. Keep windows closed and run an air purifier if you have one." },
        { max: 99999, status: "Hazardous",     color: "#c2185b",
          advice: "Health emergency. Stay indoors; wear an N95/FFP2 mask if you must go out." }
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

    function refresh() {
        if (root.loading)
            return
        root.loading = true
        const q = root.keys.concat(root.keys.map(k => "us_aqi_" + k)).concat(["us_aqi"]).join(",")
        const url = "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=" + root.latitude
                  + "&longitude=" + root.longitude + "&current=" + q + "&timezone=auto"
        const xhr = new XMLHttpRequest()
        xhr.timeout = 15000
        xhr.ontimeout = function () { root.loading = false; root.error = "Timed out" }
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return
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
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    onLatitudeChanged: if (root.ready) root.refresh()
    onLongitudeChanged: if (root.ready) root.refresh()
}
