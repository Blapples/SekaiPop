# Air quality

The weather popup has a second tab, **Air quality**. It shows the US AQI as a big number with
its level (Good to Hazardous), a scale with a marker, what to do at that level, the main
pollutant, and a row for each pollutant (point at one for the details).

## Switching it off

Settings > General > Weather > **Air quality** (`weather.air`, on by default). Off, no air request
is made at all, the popup has no tabs (it is the weather card it was before), the desktop card
has no air key, and the latitude / longitude fields below are hidden. Switching it on reads the
air at once instead of waiting for the next refresh. Desktop presets leave it alone, like the
weather's place.

## When Open-Meteo has no reading

Open-Meteo does not have every pollutant everywhere, and now and then has no index for a place
at all. A missing value is shown as a dash ("—"), never as 0: a missing index used to read as
"AQI 0, Good, air is clean". With no index at all the level is **No reading** (grey), no step of
the scale is lit and the marker is hidden. With some sub-indexes but no overall index, the
highest sub-index is the index, as the US AQI defines it.

## The levels

The six US AQI levels: Good, Moderate, Sensitive, Unhealthy, Very Unhealthy, Hazardous.
**Sensitive** is the EPA's "Unhealthy for Sensitive Groups" (101 to 150), shortened because the
whole name does not fit the plate or the card's readout. The advice under it names the groups:
children, older adults, and people with asthma or heart and lung conditions.

## One reading with the weather

Air quality is not a separate service: `WeatherSource` fetches it together with the weather.
The place is found once and used for both, and one refresh, one 15-minute timer and one
"loading" cover both (so the refresh key on either tab refreshes both, and the desktop weather
card, which has its own `WeatherSource`, gets the air with no extra request path).

Open-Meteo has the forecast and the air quality as two APIs, so it is two requests started
together. The air is kept apart (`source.air`): if one fails, the other still shows.

## On the desktop weather card

The classic desktop weather card has an air key on its plate, to the left of the Hourly / Days
key. It swaps the plate, gauges and forecast for the air quality (index, status, main pollutant,
a scale, and what to do); press it again to go back. The minimal look stays weather only, and the
choice is not remembered between restarts. The card reads `wx.air` from its own `WeatherSource`,
so it needs nothing extra, and its refresh key refreshes both.

## Where it is read

For the place the weather already found, so it works with no setup. If the weather cannot find
a place (for example "Type a city in Settings"), the air quality tab says the same.

To read air quality for somewhere else, fill in **both** fields in Settings > General > Weather:

| Setting | Meaning |
|---|---|
| `aqi.latitude` | degrees, -90 to 90, north is positive |
| `aqi.longitude` | degrees, -180 to 180, east is positive (New York is -74.01) |

They count only as a pair. If one is empty or not a number in range, the settings page says so
and the weather's place is used. Clear both fields to go back to it.

## Where it comes from

[Open-Meteo](https://open-meteo.com/en/docs/air-quality-api): free, no key, the same provider as
the weather.

## For developers

- `services/WeatherSource.qml` owns the air: `source.air` has `aqi` (a number, or null with no
  index), `aqiText` (the number, or "—"), `level` (`AqiMath.NONE` with no index), `levelIndex`
  (-1 with none), `levels`, `pollutants` (each with `value` and `sub`, null when missing, and
  `valueText` / `subText` ready to show), `dominantInfo`, `enabled`, `ready`, `loading`,
  `failed`, `problemText`, `updatedText`, `placeLabel` and `refresh()`. `source.airEnabled` is
  the switch. `bar/AqiPanel.qml` shows it and is given `source.air`. Show the `…Text` fields,
  never `String(aqi)` or `value.toFixed()`, which print "null" or throw on a missing reading.
- The place override is read through two **string** properties (`airLatitudeText`,
  `airLongitudeText`), not straight from `SettingsService.get` into an object: every save of any
  option replaces SettingsService's whole `values`, so an object built from it would change at
  every save and refetch the air each time (a dragged theme slider was a request per pause).
- The plain logic (the request, reading the answer, the levels, which place to read) is in
  `modules/common/functions/AqiMath.js` and is tested by `tests/aqi-test/aqi_math_test.js`;
  `tests/aqi-test/aqi_wiring_test.js` checks the wiring above (strings, the switch, no
  `String(aqi)`) as text.
