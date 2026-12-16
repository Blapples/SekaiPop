// node tests/aqi-test/aqi_math_test.js
//
// Air quality's plain logic (modules/common/functions/AqiMath.js): the request and the reading
// (fetched together with the weather by WeatherSource.qml), which US AQI level a value is,
// and which place is read: the optional override in Settings when both numbers
// are usable, else the place the weather found, else none yet.
const assert = require("assert")
const fs = require("fs")
const locate = require("../lib/locate")

// A QML library (.pragma library): run it as plain JS and take its functions.
const src = fs.readFileSync(locate("modules/common/functions/AqiMath.js"), "utf8").replace(/^\.pragma.*$/m, "")
const AM = new Function(src + "\nreturn { LEVELS, NONE, KEYS, levelIndexFor, levelFor, aqiText, parseCoord, override, coordLabel, resolve, airUrl, buildReading }")()

// ---- the levels: the top of each band belongs to that band ----
const name = v => AM.levelFor(v).status
assert.strictEqual(name(0), "Good")
assert.strictEqual(name(50), "Good")
assert.strictEqual(name(51), "Moderate")
assert.strictEqual(name(100), "Moderate")
assert.strictEqual(name(101), "Sensitive")
assert.strictEqual(name(150), "Sensitive")
assert.strictEqual(name(151), "Unhealthy")
assert.strictEqual(name(200), "Unhealthy")
assert.strictEqual(name(201), "Very Unhealthy")
assert.strictEqual(name(300), "Very Unhealthy")
assert.strictEqual(name(301), "Hazardous")
assert.strictEqual(name(500), "Hazardous")
assert.strictEqual(name(1e9), "Hazardous", "beyond the scale is still the last level")
// No reading is no level: never "Good" (Number(null) is 0, which is how it used to read).
for (const missing of [NaN, undefined, null, "", "x"]) {
    assert.strictEqual(AM.levelIndexFor(missing), -1, String(missing) + " is no level")
    assert.strictEqual(AM.levelFor(missing), AM.NONE)
    assert.strictEqual(AM.aqiText(missing), "\u2014", String(missing) + " shows a dash")
}
assert.notStrictEqual(AM.NONE.status, "Good")
assert.ok(/^#[0-9a-f]{6}$/i.test(AM.NONE.color) && AM.NONE.advice && AM.NONE.tip)
assert.strictEqual(AM.aqiText(0), "0", "zero is a reading")
assert.strictEqual(AM.aqiText(112.4), "112")
assert.strictEqual(AM.LEVELS.length, 6)
for (const l of AM.LEVELS)
    assert.ok(l.status && /^#[0-9a-f]{6}$/i.test(l.color) && l.advice && l.tip, l.status + " has its text and colour")
for (let i = 1; i < AM.LEVELS.length; i++)
    assert.ok(AM.LEVELS[i].max > AM.LEVELS[i - 1].max, "the bands go up")

// ---- a typed coordinate ----
assert.strictEqual(AM.parseCoord("19.8762", 90), 19.8762)
assert.strictEqual(AM.parseCoord(" 19,8762 ", 90), 19.8762, "a decimal comma is fine")
assert.strictEqual(AM.parseCoord("-74.01", 180), -74.01)
assert.strictEqual(AM.parseCoord("90", 90), 90)
assert.ok(isNaN(AM.parseCoord("90.5", 90)), "beyond the limit")
assert.ok(isNaN(AM.parseCoord("", 90)), "empty is not zero")
assert.ok(isNaN(AM.parseCoord("   ", 90)))
assert.ok(isNaN(AM.parseCoord("12abc", 90)), "trailing text is not a number")
assert.ok(isNaN(AM.parseCoord("north", 90)))
assert.ok(isNaN(AM.parseCoord(undefined, 90)))
assert.strictEqual(AM.parseCoord("0", 90), 0, "zero is a place")

// ---- the override: both or nothing ----
let ov = AM.override("", "")
assert.ok(!ov.used && !ov.invalid, "both empty: no override, and nothing to complain about")
ov = AM.override("40.71", "-74.01")
assert.ok(ov.used && !ov.invalid)
assert.strictEqual(ov.lat, 40.71)
assert.strictEqual(ov.lon, -74.01)
ov = AM.override("40.71", "")
assert.ok(!ov.used && ov.invalid && ov.latOk && !ov.lonOk && !ov.lonTyped, "one field alone is not used, and is flagged")
ov = AM.override("abc", "-74.01")
assert.ok(!ov.used && ov.invalid && !ov.latOk && ov.latTyped && ov.lonOk)
ov = AM.override("95", "10")
assert.ok(!ov.used && ov.invalid, "latitude beyond 90")
ov = AM.override("10", "190")
assert.ok(!ov.used && ov.invalid, "longitude beyond 180")

// ---- the place: override, else the weather's, else none ----
const weather = { lat: 19.8762, lon: 75.3433, label: "Aurangabad, India" }
let p = AM.resolve(AM.override("", ""), weather)
assert.strictEqual(p.from, "weather", "nothing typed: the weather's place, so it works with no setup")
assert.strictEqual(p.lat, 19.8762)
assert.strictEqual(p.lon, 75.3433)
assert.strictEqual(p.label, "Aurangabad, India")

p = AM.resolve(AM.override("40.71", "-74.01"), weather)
assert.strictEqual(p.from, "override")
assert.strictEqual(p.lat, 40.71)
assert.strictEqual(p.lon, -74.01)
assert.strictEqual(p.label, "40.71\u00b0N, 74.01\u00b0W")

p = AM.resolve(AM.override("40.71", "oops"), weather)
assert.strictEqual(p.from, "weather", "an unusable override falls back to the weather's place, not to a fixed city")

assert.strictEqual(AM.resolve(AM.override("", ""), null), null, "the weather has not found a place yet: none")
assert.strictEqual(AM.resolve(AM.override("", ""), undefined), null)
assert.strictEqual(AM.resolve(AM.override("", ""), { lat: "x", lon: 1 }), null, "a place that is not numbers is none")
assert.strictEqual(AM.resolve(AM.override("", ""), { lat: 120, lon: 1 }), null, "nor one off the globe")
assert.strictEqual(AM.resolve(AM.override("1", "2"), null).from, "override", "an override needs no weather")

p = AM.resolve(AM.override("", ""), { lat: -33.87, lon: 151.21 })
assert.strictEqual(p.label, "33.87\u00b0S, 151.21\u00b0E", "no name from the weather: the coordinates")

// The old default was Kyrgyzstan (74.01 E) instead of New York (74.01 W): west is negative.
assert.ok(AM.coordLabel(40.71, -74.01).endsWith("74.01\u00b0W"))

// ---- the request ----
const url = AM.airUrl(19.8762, 75.3433)
assert.ok(url.startsWith("https://air-quality-api.open-meteo.com/v1/air-quality?"))
assert.ok(url.indexOf("latitude=19.8762&longitude=75.3433") > 0)
assert.ok(url.endsWith("&timezone=auto"))
const asked = decodeURIComponent(url.split("current=")[1].split("&")[0]).split(",")
assert.strictEqual(asked.length, 13, "6 pollutants, their 6 sub-indexes and the overall AQI")
assert.ok(asked.includes("us_aqi") && asked.includes("pm2_5") && asked.includes("us_aqi_ozone"))
assert.ok(AM.airUrl(40.71, -74.01).indexOf("longitude=-74.01") > 0, "west goes out as a minus")

// ---- the reading ----
const answer = {
    current: {
        pm2_5: 41.2, pm10: 80, ozone: 60, nitrogen_dioxide: 12, sulphur_dioxide: 3, carbon_monoxide: 300,
        us_aqi_pm2_5: 112, us_aqi_pm10: 70, us_aqi_ozone: 40, us_aqi_nitrogen_dioxide: 12,
        us_aqi_sulphur_dioxide: 4, us_aqi_carbon_monoxide: 3, us_aqi: 112.4
    },
    current_units: { pm2_5: "\u00b5g/m\u00b3", pm10: "\u00b5g/m\u00b3", ozone: "\u00b5g/m\u00b3" }
}
let r = AM.buildReading(answer)
assert.strictEqual(r.aqi, 112, "the overall AQI, rounded")
assert.strictEqual(r.dominant, "pm2_5", "the pollutant with the highest sub-index")
assert.strictEqual(r.pollutants.length, 6)
assert.deepStrictEqual(r.pollutants.map(p => p.key), AM.KEYS, "in the order of the panel's rows")
assert.strictEqual(r.pollutants[0].label, "PM2.5")
assert.strictEqual(r.pollutants[0].value, 41.2)
assert.strictEqual(r.pollutants[0].sub, 112)
assert.strictEqual(r.pollutants[0].unit, "\u00b5g/m\u00b3")
assert.strictEqual(r.pollutants[5].unit, "", "no unit given: empty")
assert.strictEqual(AM.levelFor(r.aqi).status, "Sensitive")

const noOverall = JSON.parse(JSON.stringify(answer))
delete noOverall.current.us_aqi
assert.strictEqual(AM.buildReading(noOverall).aqi, 112, "no overall AQI: the highest sub-index")

assert.strictEqual(r.pollutants[0].valueText, "41.2 \u00b5g/m\u00b3")
assert.strictEqual(r.pollutants[0].subText, "112")
assert.strictEqual(r.pollutants[5].valueText, "300.0", "no unit: just the number")

const sparse = AM.buildReading({ current: { us_aqi: 30, pm10: null } })
assert.strictEqual(sparse.aqi, 30)
assert.strictEqual(sparse.pollutants.length, 6, "the rows stay")
assert.strictEqual(sparse.pollutants[1].value, null, "a missing value is missing, not 0")
assert.strictEqual(sparse.pollutants[1].sub, null)
assert.strictEqual(sparse.pollutants[1].valueText, "\u2014")
assert.strictEqual(sparse.pollutants[1].subText, "\u2014")
assert.strictEqual(sparse.dominant, "", "no sub-index at all: no main pollutant")

// Nothing at all: no index and no category, not "AQI 0, Good".
const empty = AM.buildReading({ current: {} })
assert.strictEqual(empty.aqi, null)
assert.strictEqual(empty.dominant, "")
assert.strictEqual(AM.levelFor(empty.aqi), AM.NONE)
assert.ok(empty.pollutants.every(p => p.value === null && p.sub === null && p.valueText === "\u2014"))

// Sub-indexes but no overall: the highest of them, and a zero sub-index still counts.
const subsOnly = AM.buildReading({ current: { us_aqi_ozone: 0, us_aqi_pm10: null } })
assert.strictEqual(subsOnly.aqi, 0)
assert.strictEqual(subsOnly.dominant, "ozone")

assert.throws(() => AM.buildReading({ error: true, reason: "Too many requests" }), "an error answer is not a reading")
assert.throws(() => AM.buildReading(null))
assert.throws(() => AM.buildReading({ current: "x" }))

console.log("aqi_math_test: ok")
