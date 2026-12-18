import Foundation
import CoreLocation

// MARK: - Live weather from the U.S. National Weather Service (api.weather.gov)
//
// What happens when you tap "Use live weather" (Place screen) or "Get the live forecast" (Results):
//   1. Ask iOS for the phone's location ONE time (only while the app is open).
//   2. Round it to 2 decimal places (about 1 km; an NWS forecast grid square is 2.5 km, so the
//      forecast is the same) and ask https://api.weather.gov/points/{lat},{lon}
//      "which forecast covers this spot?". The answer contains a link called forecastHourly.
//   3. Download that hourly forecast and keep the next 8 hours.
//   4. Hand the hours to AppState. Once the generator is placed, AppState.runPrediction() tries
//      EACH hour with its own wind, direction and temperature and keeps the worst hour for that
//      spot (a calm hour from one side can be lower risk while a windier hour from another side is
//      not, so no single "worst weather" works for every spot). Until then the starting value is
//      worstCase below: the lightest wind and coldest temperature, which may come from different hours.
//
// The hourly History checks (fetchHourlyTimeline, below) use the same steps once per check, and
// also read what the nearest NWS weather station measured for the hours that are already over.
//
// The location is never saved. It is only sent to weather.gov, and this file makes no other
// network calls. The NWS only covers the U.S., so anywhere else we say so and keep the
// values that were set by hand.

/// What can go wrong, each with a short message for the screen.
enum WeatherError: Error {
    case missingPermissionText
    case locationDenied
    /// iOS hasn't asked about location yet, and this check may not ask (an automatic hourly check).
    case locationNotAskedYet
    case noLocation
    case outsideUS
    case offline
    case serviceProblem(Int)
    case unreadable

    var message: String {
        switch self {
        case .missingPermissionText:
            return "Location isn't set up in this build yet. Keeping the current values."
        case .locationDenied:
            return "Location is off for Heme. Turn it on in Settings, or set the weather by hand."
        case .locationNotAskedYet:
            return "Heme hasn't asked to use your location yet. Tap the button again to allow it."
        case .noLocation:
            return "Couldn't find your location. Keeping the current values."
        case .outsideUS:
            return "Live weather only covers the U.S. (National Weather Service). Set the weather by hand."
        case .offline:
            return "Couldn't reach weather.gov. Check the connection, or set the weather by hand."
        case .serviceProblem(let code):
            return "weather.gov didn't answer (error \(code)). Try again in a minute."
        case .unreadable:
            return "The forecast came back in a form Heme can't read. Keeping the current values."
        }
    }
}

/// A finished download: the next hours, plus a starting value (worstCase) for before any spot is worked out.
struct LiveWeather {
    let worstCase: Weather
    let hours: [WeatherHour]
    let fetchedAt: Date
    /// The upper end of each hour whose wind was forecast as a range ("5 to 10 mph" -> 10 mph in
    /// m/s), by the hour's start. Hours with one number are not in it. Each hour's windSpeed keeps
    /// the lower end; the green check also needs green at this upper end (GreenGates.forecastHourWeathers).
    var windSpeedHigh: [Date: Double] = [:]

    /// True only for a whole download (Mac merge, Dec 18): exactly WeatherService.hoursToCheck hours,
    /// one per clock hour with no gap or repeat, the first one covering the download time, and every
    /// number real (wind speed 0 or more, a temperature inside Weather.physicalTempRangeC, about
    /// -90 to +60 C, the WMO records; direction 0 up to 360 when given). An hour with
    /// wind but no direction is incomplete; a calm (0 m/s) hour may have none (direction doesn't
    /// matter in calm air, the same rule as GreenGates gate 3). AppState shows Lower risk only with
    /// a complete download (canShowLowerRisk). As time passes the remaining hours of it are used.
    static func isComplete(_ hours: [WeatherHour], fetchedAt: Date) -> Bool {
        guard hours.count == WeatherService.hoursToCheck, let first = hours.first,
              first.start <= fetchedAt, fetchedAt.timeIntervalSince(first.start) < 3600 else { return false }
        return hours.enumerated().allSatisfy { index, hour in
            guard hour.windSpeed.isFinite, hour.windSpeed >= 0,
                  Weather.isPhysicalTemp(hour.tempC) else { return false }
            if let direction = hour.windFromDegrees {
                guard (0..<360).contains(direction) else { return false }
            } else if hour.windSpeed > 0 {
                return false
            }
            return hour.start.timeIntervalSince(first.start) == Double(index * 3600)
        }
    }

    /// e.g. "National Weather Service, 9:41 PM"
    var source: String {
        "National Weather Service, " + fetchedAt.formatted(date: .omitted, time: .shortened)
    }
}

enum WeatherService {
    /// How many forecast hours we look at (about one night).
    static let hoursToCheck = 8

    /// A latitude or longitude as it is sent to weather.gov: rounded to 2 decimal places (about
    /// 1 km). The NWS forecast grid squares are 2.5 km, so this gives the same forecast while not
    /// sending where exactly the house is. Every request with a location goes through here.
    static func sentCoordinate(_ degrees: Double) -> String {
        String(format: "%.2f", degrees)
    }

    /// Does everything: location -> weather.gov -> the next 8 hours (and a starting value).
    /// `fallbackWindFrom` is used only if the calmest hour has no wind direction.
    @MainActor
    static func fetchNextHours(fallbackWindFrom: Double) async throws -> LiveWeather {
        // 1. Where are we?
        let locator = OneShotLocator(accuracy: kCLLocationAccuracyKilometer)
        let spot = try await locator.currentCoordinate()

        // 2. Which forecast covers this spot? Only the rounded location is sent (sentCoordinate).
        let lat = sentCoordinate(spot.latitude)
        let lon = sentCoordinate(spot.longitude)
        guard let pointsURL = URL(string: "https://api.weather.gov/points/\(lat),\(lon)") else {
            throw WeatherError.noLocation
        }
        let pointsData = try await download(pointsURL, ifNotFound: .outsideUS)
        guard let points = try? JSONDecoder().decode(PointsAnswer.self, from: pointsData) else {
            throw WeatherError.unreadable
        }
        // Only follow the link if it points back to weather.gov (we never call anywhere else).
        guard let link = points.properties.forecastHourly,
              link.hasPrefix("https://api.weather.gov/"),
              let hourlyURL = URL(string: link) else {
            throw WeatherError.outsideUS
        }

        // 3. The hourly forecast.
        let hourlyData = try await download(hourlyURL, ifNotFound: .outsideUS)
        guard let forecast = try? JSONDecoder().decode(HourlyAnswer.self, from: hourlyData) else {
            throw WeatherError.unreadable
        }
        let (hours, highs) = nextHours(from: forecast.properties.periods, after: Date())

        // 4. The starting value (AppState then evaluates each hour for the placed spot).
        guard let worst = worstCase(of: hours, fallbackWindFrom: fallbackWindFrom) else {
            throw WeatherError.unreadable
        }
        return LiveWeather(worstCase: worst, hours: hours, fetchedAt: Date(), windSpeedHigh: highs)
    }

    /// Only the STARTING weather, used before any generator spot has been worked out with the
    /// forecast: the calmest wind (with that hour's direction) and the coldest temperature, which may
    /// come from different hours. It is not always the worst hour for a given spot: once the generator
    /// is placed, AppState.runPrediction() evaluates each hour on its own and keeps the worst one.
    /// Returns nil if there are no hours.
    static func worstCase(of hours: [WeatherHour], fallbackWindFrom: Double) -> Weather? {
        guard let calmest = hours.min(by: { $0.windSpeed < $1.windSpeed }),
              let coldest = hours.map({ $0.tempC }).min() else { return nil }
        // Calm goes in as it is: the model was trained on winds down to exactly 0 m/s, and the
        // plume part of it already treats any wind under 0.5 m/s as 0.3 m/s near the ground.
        // An hour with wind but no direction is marked windDirectionMissing (GreenGates, gate 3),
        // so the stand-in direction is never shown or used as if it were real.
        return GreenGates.forecastHourWeather(windSpeed: calmest.windSpeed,
                                              windFromDegrees: calmest.windFromDegrees,
                                              fallbackFrom: fallbackWindFrom,
                                              outdoorTempC: coldest, indoorTempC: nil)
    }

    /// Turns the forecast's periods into WeatherHours: skips hours that are already over, keeps 8.
    /// Also the upper end of each hour forecast as a range, by its start (see LiveWeather.windSpeedHigh).
    private static func nextHours(from periods: [ForecastPeriod],
                                  after now: Date) -> (hours: [WeatherHour], highs: [Date: Double]) {
        let readTime = ISO8601DateFormatter()      // reads times like "2026-12-15T21:00:00-05:00"
        var hours: [WeatherHour] = []
        var highs: [Date: Double] = [:]
        for p in periods {
            // isFinite: a damaged answer (e.g. 1e308 F, which is infinite in C) is skipped, as in
            // forecastHours below; the screens print these numbers with Int(...), which traps.
            // A temperature no weather has (outside Weather.physicalTempRangeC) is skipped too, so
            // the download has a gap and is never complete (LiveWeather.isComplete): no green.
            guard let start = readTime.date(from: p.startTime),
                  let wind = p.windMetersPerSecond,
                  let temp = p.tempC,
                  wind.isFinite, Weather.isPhysicalTemp(temp) else { continue }
            if start.addingTimeInterval(3600) <= now { continue }   // this hour has already ended
            let from = p.windDirection.flatMap { NWSUnits.degrees(fromCompass: $0) }
            hours.append(WeatherHour(start: start, windSpeed: wind, windFromDegrees: from, tempC: temp))
            if let high = NWSUnits.upperEnd(low: wind, high: p.windHighMetersPerSecond) { highs[start] = high }
            if hours.count == hoursToCheck { break }
        }
        return (hours, highs)
    }

    /// One GET request to weather.gov. Turns problems into WeatherErrors.
    private static func download(_ url: URL, ifNotFound: WeatherError) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        // weather.gov asks every app to say who it is, and we want its GeoJSON format.
        request.setValue("Heme (student science project)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/geo+json", forHTTPHeaderField: "Accept")

        let answer: (Data, URLResponse)
        do {
            answer = try await URLSession.shared.data(for: request)
        } catch {
            throw WeatherError.offline
        }
        let status = (answer.1 as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { throw ifNotFound }      // 404 = "no forecast for this spot" (outside the U.S.)
        guard status == 200 else { throw WeatherError.serviceProblem(status) }
        return answer.0
    }
}

// MARK: - Hour by hour, for the hourly History checks
//
// The hourly check needs one weather value per clock hour:
//   - hours that are already over: what the nearest NWS weather station actually measured
//     (points -> observationStations -> the first, nearest station -> its observations),
//   - this hour and the next ones: the NWS hourly forecast (the same one "Use live weather" and
//     "Get the live forecast" read).
// The location is read once per check, rounded the same way, sent only to weather.gov, never saved.

/// One clock hour's weather for the hourly check.
struct HourlyWeather: Equatable {
    /// The start of the clock hour (e.g. 9:00 PM).
    var date: Date
    /// m/s at 10 m height. 0 = calm.
    var windSpeed: Double
    /// Where the wind comes FROM, a true compass bearing. An hour with no direction keeps the hour
    /// before's direction here, but only as a stand-in for drawings: see directionMissing.
    var windFromDegrees: Double
    var outdoorTempC: Double
    /// true = the hour isn't over yet, so these numbers come from the forecast.
    var isForecast: Bool
    /// "NWS forecast" or "NWS observation KAUS".
    var basis: String
    /// True when weather.gov gave this hour no wind direction (none, or "variable"), so
    /// windFromDegrees above is only the hour before's (or a fallback). With wind above 0 m/s such
    /// an hour is never Lower risk and is worked out as the worst of 8 directions (GreenGates, gate 3).
    var directionMissing: Bool = false
    /// The upper end when the forecast gave the wind as a range ("5 to 10 mph": windSpeed is 5 mph,
    /// this is 10 mph, both in m/s). nil for one number, an observed hour, or a range whose upper
    /// end isn't above the lower one. Green for the hour needs green at both ends (weathers).
    var windSpeedHigh: Double? = nil

    /// The direction weather.gov really gave, nil when it gave none.
    var reportedWindFromDegrees: Double? {
        directionMissing ? nil : windFromDegrees
    }

    /// The Weather a prediction uses. Calm goes in as it is (the model was trained on winds down
    /// to exactly 0 m/s), the same as the live weather. The indoor temperature is left to the default.
    /// An hour with wind but no direction is marked Weather.windDirectionMissing (through
    /// GreenGates.forecastHourWeather, the same rule as the live forecast), so the predictor takes the
    /// worst of 8 directions and never says Lower risk. A calm hour with no direction is not marked.
    var weather: Weather {
        predictionWeather(indoorTempC: nil)
    }

    /// The same, with an indoor temperature (nil = the training default).
    func predictionWeather(indoorTempC: Double?) -> Weather {
        GreenGates.forecastHourWeather(windSpeed: windSpeed, windFromDegrees: reportedWindFromDegrees,
                                       fallbackFrom: windFromDegrees, outdoorTempC: outdoorTempC,
                                       indoorTempC: indoorTempC)
    }

    /// Every Weather this hour must be worked out with: `weather` (the lower end) first, plus the
    /// upper end of a ranged forecast wind. The hour's level is the worst of them
    /// (PredictionWorkflow.worstOfVariants). An hour with one number gives just [weather].
    var weathers: [Weather] {
        GreenGates.forecastHourWeathers(windSpeed: windSpeed, windSpeedHigh: windSpeedHigh,
                                        windFromDegrees: reportedWindFromDegrees,
                                        fallbackFrom: windFromDegrees, outdoorTempC: outdoorTempC,
                                        indoorTempC: nil)
    }

    /// False when a number isn't a real number, or the temperature is one no weather has
    /// (outside Weather.physicalTempRangeC). Such an hour is skipped.
    var isUsable: Bool {
        windSpeed.isFinite && windFromDegrees.isFinite && Weather.isPhysicalTemp(outdoorTempC)
    }
}

extension WeatherService {
    /// How far an observation may be from the start of an hour and still stand for that hour.
    static let observationMatchWindow: TimeInterval = 40 * 60

    /// One HourlyWeather per clock hour from the hour `start` falls in through `end`.
    /// Hours already over come from station observations (an hour with no observation within
    /// 40 minutes of its start is left out). This hour and later ones come from the hourly forecast.
    /// `mayAskPermission`: false for automatic checks, so iOS never pops up a location question
    /// out of nowhere; the check then fails with .locationNotAskedYet instead.
    /// `fallbackWindFrom` is used only when no direction is known at all.
    @MainActor
    static func fetchHourlyTimeline(from start: Date, to end: Date, mayAskPermission: Bool = true,
                                    fallbackWindFrom: Double = 200) async throws -> [HourlyWeather] {
        let now = Date()
        let thisHour = startOfHour(now)
        let firstHour = startOfHour(start)
        guard end >= firstHour else { return [] }

        // 1. Where are we? Read once, rounded to 2 decimal places (about 1 km), never saved.
        if !mayAskPermission && CLLocationManager().authorizationStatus == .notDetermined {
            throw WeatherError.locationNotAskedYet
        }
        let locator = OneShotLocator(accuracy: kCLLocationAccuracyKilometer)
        let spot = try await locator.currentCoordinate()
        let lat = sentCoordinate(spot.latitude)
        let lon = sentCoordinate(spot.longitude)
        guard let pointsURL = URL(string: "https://api.weather.gov/points/\(lat),\(lon)") else {
            throw WeatherError.noLocation
        }
        let pointsData = try await download(pointsURL, ifNotFound: .outsideUS)
        guard let points = try? JSONDecoder().decode(PointsAnswer.self, from: pointsData) else {
            throw WeatherError.unreadable
        }

        // If one half fails, the other half is still worth keeping. Only when nothing came back
        // is the first problem passed on.
        var firstProblem: Error?

        // 2. This hour and later: the hourly forecast.
        var forecast: [HourlyWeather] = []
        if end >= thisHour {
            do {
                forecast = try await forecastHours(link: points.properties.forecastHourly, from: thisHour,
                                                   to: end, fallbackWindFrom: fallbackWindFrom)
            } catch {
                firstProblem = error
            }
        }

        // 3. Hours already over: the nearest station's observations.
        var observed: [HourlyWeather] = []
        if firstHour < thisHour {
            let startFrom = forecast.first?.windFromDegrees ?? fallbackWindFrom
            do {
                observed = try await observedHours(link: points.properties.observationStations,
                                                   from: firstHour, before: thisHour, now: now,
                                                   startWindFrom: startFrom)
            } catch {
                if firstProblem == nil { firstProblem = error }
            }
        }

        let all = (observed + forecast).filter { $0.isUsable }.sorted { $0.date < $1.date }
        if all.isEmpty, let problem = firstProblem { throw problem }
        return all
    }

    /// The hourly forecast, one value per clock hour from `thisHour` through `end`.
    @MainActor
    private static func forecastHours(link: String?, from thisHour: Date, to end: Date,
                                      fallbackWindFrom: Double) async throws -> [HourlyWeather] {
        // Only follow the link if it points back to weather.gov (we never call anywhere else).
        guard let link, link.hasPrefix("https://api.weather.gov/"), let url = URL(string: link) else {
            throw WeatherError.outsideUS
        }
        let data = try await download(url, ifNotFound: .outsideUS)
        guard let answer = try? JSONDecoder().decode(HourlyAnswer.self, from: data) else {
            throw WeatherError.unreadable
        }
        let readTime = ISO8601DateFormatter()      // reads times like "2026-12-15T21:00:00-05:00"
        var hours: [HourlyWeather] = []
        var seen = Set<Date>()
        var lastFrom = fallbackWindFrom
        for p in answer.properties.periods {
            // A temperature no weather has (outside Weather.physicalTempRangeC) is skipped.
            guard let startTime = readTime.date(from: p.startTime),
                  let wind = p.windMetersPerSecond,
                  let temp = p.tempC,
                  wind.isFinite, Weather.isPhysicalTemp(temp) else { continue }
            let hour = startOfHour(startTime)
            if hour > end { break }
            if hour < thisHour || seen.contains(hour) { continue }
            seen.insert(hour)
            // No direction (often a calm hour): keep the hour before's for the drawings, and say so
            // (directionMissing), so an hour with wind is never Lower risk on a made-up direction.
            var missing = true
            if let compass = p.windDirection, let degrees = NWSUnits.degrees(fromCompass: compass) {
                lastFrom = degrees
                missing = false
            }
            hours.append(HourlyWeather(date: hour, windSpeed: max(0, wind), windFromDegrees: lastFrom,
                                       outdoorTempC: temp, isForecast: true, basis: "NWS forecast",
                                       directionMissing: missing,
                                       windSpeedHigh: NWSUnits.upperEnd(low: max(0, wind),
                                                                        high: p.windHighMetersPerSecond)))
        }
        return hours
    }

    /// What the nearest weather station measured, one value per clock hour from `firstHour` up to
    /// (not including) `thisHour`: the observation nearest each hour's start, within 40 minutes.
    @MainActor
    private static func observedHours(link: String?, from firstHour: Date, before thisHour: Date, now: Date,
                                      startWindFrom: Double) async throws -> [HourlyWeather] {
        guard let link, link.hasPrefix("https://api.weather.gov/"), let stationsURL = URL(string: link) else {
            throw WeatherError.unreadable
        }
        let stationsData = try await download(stationsURL, ifNotFound: .unreadable)
        guard let stations = try? JSONDecoder().decode(StationsAnswer.self, from: stationsData),
              let station = stations.firstStationID else {
            throw WeatherError.unreadable
        }

        // https://api.weather.gov/stations/{id}/observations?start=...&end=... (times in UTC, "Z")
        let writeTime = ISO8601DateFormatter()
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "api.weather.gov"
        parts.path = "/stations/\(station)/observations"
        parts.queryItems = [
            URLQueryItem(name: "start", value: writeTime.string(from: firstHour.addingTimeInterval(-observationMatchWindow))),
            URLQueryItem(name: "end", value: writeTime.string(from: now)),
        ]
        guard let observationsURL = parts.url else { throw WeatherError.unreadable }
        let observationsData = try await download(observationsURL, ifNotFound: .unreadable)
        guard let answer = try? JSONDecoder().decode(ObservationsAnswer.self, from: observationsData) else {
            throw WeatherError.unreadable
        }
        let readings = answer.readings()

        let calendar = Calendar.current
        var hours: [HourlyWeather] = []
        var lastFrom = startWindFrom
        var hour = firstHour
        var steps = 0
        while hour < thisHour && steps < 24 * 8 {      // 8 days at most, so this can never run away
            steps += 1
            var best: ObservationReading?
            var bestGap = observationMatchWindow + 1
            for r in readings {
                let gap = abs(r.date.timeIntervalSince(hour))
                if gap <= observationMatchWindow && gap < bestGap {
                    best = r
                    bestGap = gap
                }
            }
            if let best {
                // Calm (no speed): wind 0, and keep the hour before's direction.
                // Wind but no direction ("variable"): the real speed, the hour before's direction only
                // as a stand-in, and directionMissing, so the hour is never Lower risk on a made-up
                // direction (it used to be counted as calm).
                var speed = best.windSpeed.isFinite ? max(0, best.windSpeed) : 0
                var missing = false
                if let from = best.windFrom, from.isFinite {
                    if speed > 0 { lastFrom = from }
                } else if speed > 0 {
                    missing = true
                } else {
                    speed = 0
                }
                hours.append(HourlyWeather(date: hour, windSpeed: speed, windFromDegrees: lastFrom,
                                           outdoorTempC: best.tempC, isForecast: false,
                                           basis: "NWS observation " + station,
                                           directionMissing: missing))
            }
            guard let next = calendar.date(byAdding: .hour, value: 1, to: hour) else { break }
            hour = next
        }
        return hours
    }

    /// The start of the clock hour that `date` falls in.
    private static func startOfHour(_ date: Date) -> Date {
        Calendar.current.dateInterval(of: .hour, for: date)?.start ?? date
    }
}

// MARK: - Unit conversions for weather.gov's text

enum NWSUnits {
    static func celsius(fromFahrenheit f: Double) -> Double {
        (f - 32) * 5 / 9
    }

    /// "5 mph" -> 2.2 m/s. "5 to 10 mph" -> the LOWER number, 5 mph -> 2.2 m/s: the hour's main
    /// wind. Light wind is usually the cautious choice for CO (calm lets the exhaust collect against
    /// the house), but that is not proven for every spot, so the upper end is kept too
    /// (windRangeMetersPerSecond) and green needs green at both ends.
    static func metersPerSecond(fromText text: String) -> Double? {
        windRangeMetersPerSecond(fromText: text)?.low
    }

    /// "5 to 10 mph" -> (low 2.2, high 4.5) m/s. One number, or "calm": high is nil.
    static func windRangeMetersPerSecond(fromText text: String) -> (low: Double, high: Double?)? {
        let lower = text.lowercased()
        if lower.contains("calm") && !lower.contains(where: { $0.isNumber }) { return (0, nil) }
        // Keep only the numbers: "5 to 10 mph" -> [5, 10]
        let numbers = lower
            .split(whereSeparator: { !($0.isNumber || $0 == ".") })
            .compactMap { Double(String($0)) }
            .filter { $0.isFinite && $0 >= 0 }
        guard let lightest = numbers.min(), let strongest = numbers.max() else {
            return lower.contains("calm") ? (0, nil) : nil
        }
        func toMS(_ v: Double) -> Double {
            if lower.contains("km/h") { return v / 3.6 }
            if lower.contains("kt") || lower.contains("knot") { return v * 0.514444 }
            if lower.contains("m/s") { return v }
            return v * 0.44704                      // mph, the normal case (1 mph = 0.44704 m/s)
        }
        // "calm to 5 mph": the lower end is calm.
        let low = lower.contains("calm") ? 0 : toMS(lightest)
        return (low, upperEnd(low: low, high: toMS(strongest)))
    }

    /// The upper end of a range, only when it is a real number above the lower end; otherwise nil
    /// (then the hour is checked at one wind speed, exactly as before).
    static func upperEnd(low: Double, high: Double?) -> Double? {
        guard let high, high.isFinite, low.isFinite, high > max(0, low) else { return nil }
        return high
    }

    /// For the newer number-with-unit style, e.g. unitCode "wmoUnit:km_h-1".
    static func metersPerSecond(_ value: Double, unitCode: String) -> Double {
        if unitCode.contains("km_h") { return value / 3.6 }
        if unitCode.contains("m_s") { return value }
        if unitCode.contains("mi_h") { return value * 0.44704 }
        if unitCode.contains("kn") || unitCode.contains("kt") { return value * 0.514444 }
        return value / 3.6                           // weather.gov's default unit is km/h
    }

    /// "SW" -> 225. The NWS gives the direction the wind comes FROM, which is what the app uses.
    static func degrees(fromCompass text: String) -> Double? {
        let word = text.trimmingCharacters(in: .whitespaces).uppercased()
        guard let i = Weather.compassPoints.firstIndex(of: word) else { return nil }
        return Double(i) * 22.5
    }
}

// MARK: - The parts of weather.gov's answers we read

/// From https://api.weather.gov/points/{lat},{lon}
private struct PointsAnswer: Decodable {
    struct Properties: Decodable {
        let forecastHourly: String?
        /// Link to the list of weather stations near this spot, nearest first.
        let observationStations: String?
    }
    let properties: Properties
}

/// From the forecastHourly link.
private struct HourlyAnswer: Decodable {
    struct Properties: Decodable {
        let periods: [ForecastPeriod]
    }
    let properties: Properties
}

/// One hour of the forecast. weather.gov normally sends
///     "temperature": 34, "temperatureUnit": "F", "windSpeed": "5 to 10 mph", "windDirection": "SW"
/// A newer style sends {"value": 1.1, "unitCode": "wmoUnit:degC"} instead, so we read both.
struct ForecastPeriod: Decodable {
    let startTime: String
    let tempC: Double?
    let windMetersPerSecond: Double?
    /// The upper end of a ranged wind ("5 to 10 mph" -> 10 mph in m/s); nil for one number.
    let windHighMetersPerSecond: Double?
    let windDirection: String?

    private enum Keys: String, CodingKey {
        case startTime, temperature, temperatureUnit, windSpeed, windDirection
    }

    /// A number with a unit (the newer style).
    private struct Quantity: Decodable {
        let value: Double?
        let minValue: Double?
        let maxValue: Double?
        let unitCode: String?
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        startTime = try c.decode(String.self, forKey: .startTime)
        windDirection = try? c.decode(String.self, forKey: .windDirection)

        // Temperature: a plain number + "F" or "C", or the newer number-with-unit.
        if let t = try? c.decode(Double.self, forKey: .temperature) {
            let unit = (try? c.decode(String.self, forKey: .temperatureUnit)) ?? "F"
            tempC = unit.uppercased() == "C" ? t : NWSUnits.celsius(fromFahrenheit: t)
        } else if let q = try? c.decode(Quantity.self, forKey: .temperature), let v = q.value {
            tempC = (q.unitCode ?? "").contains("degF") ? NWSUnits.celsius(fromFahrenheit: v) : v
        } else {
            tempC = nil
        }

        // Wind speed: text like "5 to 10 mph", or the newer number-with-unit. For a range, the
        // lower end is the hour's wind and the upper end is kept too (green needs both; see NWSUnits).
        if let text = try? c.decode(String.self, forKey: .windSpeed),
           let range = NWSUnits.windRangeMetersPerSecond(fromText: text) {
            windMetersPerSecond = range.low
            windHighMetersPerSecond = range.high
        } else if let q = try? c.decode(Quantity.self, forKey: .windSpeed), let v = q.minValue ?? q.value ?? q.maxValue {
            let unit = q.unitCode ?? ""
            let low = NWSUnits.metersPerSecond(v, unitCode: unit)
            windMetersPerSecond = low
            windHighMetersPerSecond = NWSUnits.upperEnd(low: low,
                                                        high: q.maxValue.map { NWSUnits.metersPerSecond($0, unitCode: unit) })
        } else {
            windMetersPerSecond = nil
            windHighMetersPerSecond = nil
        }
    }
}

/// From the observationStations link: the stations near this spot, nearest first.
struct StationsAnswer: Decodable {
    struct Feature: Decodable {
        struct Properties: Decodable {
            let stationIdentifier: String?
        }
        let properties: Properties?
    }
    let features: [Feature]?
    let observationStations: [String]?

    /// The nearest station's ID, e.g. "KAUS". Only plain letters and digits are accepted, because it
    /// goes into the next web address.
    var firstStationID: String? {
        var candidates: [String] = []
        if let id = features?.first?.properties?.stationIdentifier {
            candidates.append(id)
        }
        if let link = observationStations?.first, let last = link.split(separator: "/").last {
            candidates.append(String(last))
        }
        return candidates.first(where: { StationsAnswer.isPlainID($0) })
    }

    static func isPlainID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 12 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
}

/// A number with a unit in a station observation, e.g. {"value": 11.2, "unitCode": "wmoUnit:km_h-1"}.
/// value is null when the station didn't measure it.
struct ObservationQuantity: Decodable {
    let value: Double?
    let unitCode: String?
}

/// The parts of one station observation we read.
struct ObservationProperties: Decodable {
    let timestamp: String?
    let temperature: ObservationQuantity?
    let windSpeed: ObservationQuantity?
    let windDirection: ObservationQuantity?
}

/// One usable observation, in the app's units.
struct ObservationReading {
    let date: Date
    /// m/s
    let windSpeed: Double
    /// Where the wind comes FROM (true bearing); nil when calm or variable.
    let windFrom: Double?
    let tempC: Double
}

/// From /stations/{id}/observations.
struct ObservationsAnswer: Decodable {
    struct Feature: Decodable {
        let properties: ObservationProperties?

        private enum Keys: String, CodingKey {
            case properties
        }

        /// One odd observation must not spoil all the others, so a bad one just becomes nil.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            properties = try? c.decode(ObservationProperties.self, forKey: .properties)
        }
    }
    let features: [Feature]?

    /// Every observation with a time, a wind speed and a temperature.
    func readings() -> [ObservationReading] {
        let plain = ISO8601DateFormatter()            // "2026-12-15T04:53:00+00:00"
        let fractional = ISO8601DateFormatter()       // "2026-12-15T04:53:00.000+00:00", just in case
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var out: [ObservationReading] = []
        for f in features ?? [] {
            guard let p = f.properties,
                  let stamp = p.timestamp,
                  let date = plain.date(from: stamp) ?? fractional.date(from: stamp),
                  let speedValue = p.windSpeed?.value, speedValue.isFinite, speedValue >= 0,
                  let tempValue = p.temperature?.value, tempValue.isFinite else { continue }
            let speed = NWSUnits.metersPerSecond(speedValue, unitCode: p.windSpeed?.unitCode ?? "")
            let tempUnit = p.temperature?.unitCode ?? ""
            let temp = tempUnit.contains("degF") ? NWSUnits.celsius(fromFahrenheit: tempValue) : tempValue
            // A temperature no weather has (outside Weather.physicalTempRangeC) is a broken reading.
            guard Weather.isPhysicalTemp(temp) else { continue }
            var from: Double?
            // A bearing outside 0...360 is not a real direction: left out (directionMissing with wind).
            if let degrees = p.windDirection?.value, (0...360).contains(degrees) {
                from = degrees == 360 ? 0 : degrees
            }
            out.append(ObservationReading(date: date, windSpeed: speed, windFrom: from, tempC: temp))
        }
        return out
    }
}

// MARK: - One location reading

/// Gets the phone's location one time, asking permission first if needed.
/// iOS calls the delegate methods on the main thread; we hop onto the main actor to be sure.
@MainActor
final class OneShotLocator: NSObject, CLLocationManagerDelegate {
    private let manager: CLLocationManager
    private var waiting: CheckedContinuation<CLLocationCoordinate2D, Error>?
    private var askedPermission = false
    private var askedLocation = false

    /// The longest wait for the one reading once it is asked for (30 s). requestLocation() normally
    /// answers within seconds, but if Core Location never calls back, the check (and the hourly
    /// check behind it) would wait forever; this turns that into "Couldn't find your location".
    static let readingTimeoutNanoseconds: UInt64 = 30_000_000_000

    /// accuracy: about 1 km is plenty, because one forecast square is 2.5 km wide.
    init(accuracy: CLLocationAccuracy) {
        manager = CLLocationManager()
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = accuracy
    }

    func currentCoordinate() async throws -> CLLocationCoordinate2D {
        // Without this sentence in Info.plist, iOS ignores the permission request and we'd wait forever.
        guard Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") != nil else {
            throw WeatherError.missingPermissionText
        }
        guard waiting == nil else { throw WeatherError.noLocation }   // already busy
        return try await withCheckedThrowingContinuation { continuation in
            self.waiting = continuation
            self.nextStep(self.manager.authorizationStatus)
        }
    }

    /// Decides what to do for each permission state.
    private func nextStep(_ status: CLAuthorizationStatus) {
        guard waiting != nil else { return }   // nobody is waiting (iOS also calls this once by itself)
        switch status {
        case .notDetermined:
            if !askedPermission {
                askedPermission = true
                manager.requestWhenInUseAuthorization()   // iOS shows "Allow Heme to use your location?"
            }
        case .authorizedWhenInUse, .authorizedAlways:
            if !askedLocation {
                askedLocation = true
                manager.requestLocation()                 // one reading, then Core Location stops by itself
                // weak: once the reading is in, the locator may go away; fail() does nothing then.
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: OneShotLocator.readingTimeoutNanoseconds)
                    self?.fail(.noLocation)
                }
            }
        case .denied, .restricted:
            fail(.locationDenied)
        @unknown default:
            fail(.noLocation)
        }
    }

    private func finish(_ spot: CLLocationCoordinate2D) {
        waiting?.resume(returning: spot)
        waiting = nil
    }

    private func fail(_ error: WeatherError) {
        waiting?.resume(throwing: error)
        waiting = nil
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.nextStep(status) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // An empty list or a coordinate that isn't real would otherwise leave the caller waiting.
        guard let spot = locations.last?.coordinate, spot.latitude.isFinite, spot.longitude.isFinite,
              abs(spot.latitude) <= 90, abs(spot.longitude) <= 180 else {
            Task { @MainActor in self.fail(.noLocation) }
            return
        }
        Task { @MainActor in self.finish(spot) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let denied = (error as? CLError)?.code == .denied
        Task { @MainActor in self.fail(denied ? .locationDenied : .noLocation) }
    }
}
