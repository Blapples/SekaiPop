.pragma library

// The plain logic of air quality (WeatherSource.qml fetches it with the weather, AqiPanel.qml
// shows it): the request, the reading, the US AQI categories and which place to read.
// No QML in here, so tests/aqi-test can run it.

// US AQI categories: `max` is the top of the band.
var LEVELS = [
    { max: 50,    status: "Good",           color: "#4cd964",
      advice: "Air quality is satisfactory. Enjoy outdoor activities.",
      tip: "Air is clean. A great time to be outdoors." },
    { max: 100,   status: "Moderate",       color: "#ffd60a",
      advice: "Acceptable for most people. Unusually sensitive people should consider limiting long outdoor exertion.",
      tip: "Fine for most. Very sensitive people should limit long outdoor effort." },
    // "Unhealthy for Sensitive Groups" in the EPA's words: too long for the plate and the
    // card's readout, so the short name, with the groups named in the advice below.
    { max: 150,   status: "Sensitive",      color: "#ff9f0a",
      advice: "Children, older adults and people with asthma or heart/lung conditions should cut back on prolonged outdoor exertion.",
      tip: "Kids, elders and asthma or heart patients: cut back on long outdoor effort." },
    { max: 200,   status: "Unhealthy",      color: "#ff453a",
      advice: "Everyone may start to feel effects. Limit outdoor exercise; sensitive groups should stay indoors.",
      tip: "Limit outdoor exercise. Sensitive groups should stay indoors." },
    { max: 300,   status: "Very Unhealthy", color: "#bf5af2",
      advice: "Avoid outdoor activity. Keep windows closed and run an air purifier if you have one.",
      tip: "Avoid outdoor activity. Keep windows shut; use a purifier if you have one." },
    { max: 99999, status: "Hazardous",      color: "#c2185b",
      advice: "Health emergency. Stay indoors; wear an N95/FFP2 mask if you must go out.",
      tip: "Stay indoors. Wear an N95 mask if you must go out." }
]

// What shows when there is no index to place: Open-Meteo sometimes has no reading for a
// place (or for one pollutant). Missing is not "Good", so it gets its own grey level, and
// index -1, which lights no step of the scale.
var NONE = { max: -1, status: "No reading", color: "#8e8e93",
    advice: "Open-Meteo has no air quality index for this place right now.",
    tip: "No air quality index for this place right now." }

// A reading's number, or null when it is missing (null, undefined, "", not a number).
// Number(null) is 0, which is how a missing reading used to show as "Good".
function num(v) {
    if (v === undefined || v === null || v === "")
        return null
    const n = Number(v)
    return isFinite(n) ? n : null
}

// The index in LEVELS of an AQI value, or -1 when there is none (see NONE).
function levelIndexFor(v) {
    const n = num(v)
    if (n === null)
        return -1
    for (let i = 0; i < LEVELS.length; i++) {
        if (n <= LEVELS[i].max)
            return i
    }
    return LEVELS.length - 1
}

function levelFor(v) {
    const i = levelIndexFor(v)
    return i < 0 ? NONE : LEVELS[i]
}

// "42", or an em dash when there is no index.
function aqiText(v) {
    const n = num(v)
    return n === null ? "\u2014" : String(Math.round(n))
}

// A typed coordinate ("19.8762", "19,8762") as a number, or NaN when it is empty, not a
// number (parseFloat would take "12abc" for 12) or beyond +-limit.
function parseCoord(text, limit) {
    const s = String(text === undefined || text === null ? "" : text).trim().replace(",", ".")
    if (s === "")
        return NaN
    const n = Number(s)
    return isFinite(n) && Math.abs(n) <= limit ? n : NaN
}

// The two optional Settings fields (aqi.latitude, aqi.longitude). They count only as a pair:
// both valid -> `used`. Something typed but not usable -> `invalid`, so Settings can say so.
// Both empty is not an error: the weather's place is used.
function override(latText, lonText) {
    const la = parseCoord(latText, 90)
    const lo = parseCoord(lonText, 180)
    const latTyped = String(latText === undefined || latText === null ? "" : latText).trim() !== ""
    const lonTyped = String(lonText === undefined || lonText === null ? "" : lonText).trim() !== ""
    const used = isFinite(la) && isFinite(lo)
    return {
        lat: la, lon: lo,
        latOk: isFinite(la), lonOk: isFinite(lo),
        latTyped: latTyped, lonTyped: lonTyped,
        used: used,
        invalid: (latTyped || lonTyped) && !used
    }
}

// "19.88°N, 75.34°E"
function coordLabel(lat, lon) {
    return Math.abs(lat).toFixed(2) + "\u00b0" + (lat >= 0 ? "N" : "S")
         + ", " + Math.abs(lon).toFixed(2) + "\u00b0" + (lon >= 0 ? "E" : "W")
}

// The place to read: the override when it is usable, else the place the weather found
// (WeatherSource.place: { lat, lon, label }), else null (the weather has not found one yet).
// -> { lat, lon, label, from: "override" | "weather" } | null
function resolve(ov, weatherPlace) {
    if (ov && ov.used)
        return { lat: ov.lat, lon: ov.lon, label: coordLabel(ov.lat, ov.lon), from: "override" }
    if (weatherPlace) {
        const la = Number(weatherPlace.lat)
        const lo = Number(weatherPlace.lon)
        if (isFinite(la) && isFinite(lo) && Math.abs(la) <= 90 && Math.abs(lo) <= 180) {
            const label = weatherPlace.label ? String(weatherPlace.label) : coordLabel(la, lo)
            return { lat: la, lon: lo, label: label, from: "weather" }
        }
    }
    return null
}

// ---- the request and the reading (Open-Meteo's air-quality API) ----
var KEYS = ["pm2_5", "pm10", "ozone", "nitrogen_dioxide", "sulphur_dioxide", "carbon_monoxide"]
var LABELS = {
    "pm2_5": "PM2.5", "pm10": "PM10", "ozone": "O\u2083",
    "nitrogen_dioxide": "NO\u2082", "sulphur_dioxide": "SO\u2082", "carbon_monoxide": "CO"
}
var NAMES = {
    "pm2_5": "Fine particles (PM2.5)", "pm10": "Coarse dust (PM10)", "ozone": "Ozone (O\u2083)",
    "nitrogen_dioxide": "Nitrogen dioxide (NO\u2082)", "sulphur_dioxide": "Sulphur dioxide (SO\u2082)",
    "carbon_monoxide": "Carbon monoxide (CO)"
}

function airUrl(lat, lon) {
    const q = KEYS.concat(KEYS.map(function (k) { return "us_aqi_" + k })).concat(["us_aqi"]).join(",")
    return "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=" + lat
         + "&longitude=" + lon + "&current=" + q + "&timezone=auto"
}

// The parsed answer -> { aqi, dominant, pollutants: [{ key, label, name, value, unit, sub,
// valueText, subText }] }. `dominant` is the pollutant with the highest sub-index; `aqi` is the
// overall US AQI, or that highest sub-index when the answer has none. A value or sub-index the
// answer lacks is null (its text an em dash), and with no index at all `aqi` is null and
// `dominant` "": never 0, which reads as "Good". Throws when the answer is not a reading
// (Open-Meteo answers { error: true, reason } when it refuses).
function buildReading(data) {
    const c = data && data.current
    if (!c || typeof c !== "object")
        throw new Error("no current reading")
    const u = data.current_units || {}
    const list = []
    let best = -1
    let bestKey = ""
    for (let i = 0; i < KEYS.length; i++) {
        const k = KEYS[i]
        const sub = num(c["us_aqi_" + k])
        const val = num(c[k])
        const unit = u[k] || ""
        list.push({
            key: k, label: LABELS[k], name: NAMES[k], value: val, unit: unit, sub: sub,
            valueText: val === null ? "\u2014" : val.toFixed(1) + (unit ? " " + unit : ""),
            subText: aqiText(sub)
        })
        if (sub !== null && sub > best) {
            best = sub
            bestKey = k
        }
    }
    const given = num(c.us_aqi)
    const overall = given !== null ? given : (best >= 0 ? best : null)
    return { aqi: overall === null ? null : Math.round(overall), dominant: bestKey, pollutants: list }
}
