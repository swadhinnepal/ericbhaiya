# Hourly History checks: shared contract (two workers build against this at the same time)

eric's ask: "for the history i want u to check every hour and mark it, because sometimes there is wind
changes in a certain location so update every hour".

## What it does
- The "watched spot" is where the generator was the last time the user tapped Predict CO (house plan,
  generator position + exhaust angle, generator type, year built). It is saved on the phone.
- An hourly check re-runs the prediction for the watched spot once per clock hour with that hour's wind,
  direction and outdoor temperature, and saves ONE hourly record per clock hour in History.
- Past hours (already over) use the NWS station OBSERVATIONS for that hour when available
  (api.weather.gov/points/{lat},{lon} -> properties.observationStations -> first station ->
  /stations/{id}/observations?start=..&end=..). Current and future hours use the NWS HOURLY FORECAST.
- Backfill: when the app opens (or comes back to the foreground) every missed hour is filled in, from the
  start of yesterday at most (48 h back), plus forecast hours through the next 24 h. So even if the
  phone wasn't open, every hour gets a mark. While the app stays open, a timer runs the check at the top
  of each hour. No background task (iOS doesn't guarantee hourly background runs, and it would need a
  stored location; the app promises "Your location is not stored").
- Location is only used at check time, rounded as today, never stored. If location is off or there's no
  network, the check is skipped and a short message is shown.
- Records are PREDICTIONS (Heme has no CO sensor). Never "safe".

## Data (Model/PredictionHistory.swift) — owned by the data worker
PredictionRecord gets new OPTIONAL fields (optional so old saved files still decode):
```swift
enum RecordSource: String, Codable { case tap, hourly }
var source: RecordSource?        // nil = old record = tap
var isForecast: Bool?            // true = this hour hadn't happened yet; wind from the forecast
var weatherBasis: String?        // e.g. "NWS forecast", "NWS observation KAUS", "Set by hand"
var generatorX: Double?          // watched spot, plan metres
var generatorY: Double?
// convenience (computed):
var isHourly: Bool { source == .hourly }
var isForecastHour: Bool { isForecast ?? false }
```
PredictionHistory gets:
```swift
/// Adds or replaces the hourly record for record.date's clock hour (one hourly record per hour).
func upsertHourly(_ record: PredictionRecord)
/// Removes hourly FORECAST records (hours not yet passed), e.g. when the watched spot moves.
func removeHourlyForecasts()
```
`records` stays sorted oldest first. maxRecords goes up to 5000.

## App state (App/AppState.swift) — owned by the data worker
```swift
@Published private(set) var isCheckingHourly: Bool
@Published private(set) var lastHourlyCheck: Date?      // persisted (UserDefaults)
@Published private(set) var hourlyMessage: String?     // nil when fine; else one short sentence
var hasWatchedSpot: Bool { get }                       // false until the first Predict CO
func runHourlyCheck(force: Bool = false)               // safe to call any time; skips if run < 50 min ago unless force
```
recordPrediction() (already called by Place's "Predict CO") also saves the watched spot, removes hourly
forecast records for the old spot, and starts runHourlyCheck(force: true).

## History screen (Views/HistoryView.swift) — owned by the UI worker
Uses only the API above plus what already exists.
