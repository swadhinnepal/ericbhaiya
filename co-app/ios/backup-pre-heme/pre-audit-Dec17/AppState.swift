import SwiftUI

/// The screens of the app. The bottom bar has three tabs: Scan (the scan and place screens),
/// Results and History. Home is the landing screen (no bar); Safety opens from Results.
enum Step: Int, CaseIterable, Identifiable {
    case home, scan, place, results, history, safety
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .scan: return "Scan"
        case .place: return "Place"
        case .results: return "Results"
        case .history: return "History"
        case .safety: return "Safety"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .scan: return "viewfinder"
        case .place: return "mappin.and.ellipse"
        case .results: return "wind"
        case .history: return "chart.xyaxis.line"
        case .safety: return "exclamationmark.shield"
        }
    }
}

/// Everything the screens share. Nothing here leaves the phone, except one thing: when you tap
/// "Use live weather", and once per hourly check, your location (rounded) is sent to weather.gov to
/// get the weather. It is not saved.
@MainActor
final class AppState: ObservableObject {
    @Published var step: Step = .home

    /// The house plan: from the LiDAR scan, or the built-in demo house until you scan.
    @Published var house: HouseModel = .demo
    @Published var usingDemoHouse = true

    /// Where the generator is, in the house plan's coordinates (metres, top-down).
    /// Any move (dragged in from the tray, moved in the scene or on the plan, placed in AR) marks it as
    /// placed. The starting spot set for a new house does not: that resets generatorPlaced afterwards.
    @Published var generator = GeneratorPlacement(position: CGPoint(x: 0, y: 9), exhaustAngle: .pi / 2) {
        didSet {
            if generator.position != oldValue.position, !generatorPlaced { generatorPlaced = true }
        }
    }

    /// False until the user puts the generator on the yard (drags it in from the tray on the Place
    /// screen, moves it, or places it in AR). Until then the generator, its exhaust and the CO
    /// colours are hidden, and there is no prediction, so Results has nothing to show.
    @Published var generatorPlaced = false

    /// Tonight's weather: set by hand with the sliders, or the worst case from the
    /// National Weather Service forecast (see refreshWeather below).
    @Published var weather = Weather(windSpeed: 2.0, windFromDegrees: 200, outdoorTempC: 2)

    /// True while we're getting the location and the forecast.
    @Published private(set) var isLoadingWeather = false
    /// "National Weather Service, 9:41 PM" after a download. nil means the weather was set by hand.
    @Published var weatherSource: String?
    /// When the forecast was downloaded (nil = never).
    @Published var weatherFetchedAt: Date?
    /// The next 8 forecast hours, for the little wind chart. Empty until the first download.
    @Published var hourly: [WeatherHour] = []
    /// A short note when live weather didn't work. The hand-set values are kept.
    @Published var weatherMessage: String?

    /// How far the yard reaches past the house on each side, set by dragging the Results map's
    /// edges (30 ft each side until then). Saved on this phone. It only changes the map and where
    /// it looks for the best spot, so changing it never runs the prediction again.
    @Published var yard: YardExtent = AppState.loadYard() {
        didSet {
            guard yard != oldValue, let data = try? JSONEncoder().encode(yard.clamped()) else { return }
            UserDefaults.standard.set(data, forKey: AppState.yardKey)
        }
    }

    private static let yardKey = "heme.yard.v1"

    /// The saved yard, or 30 ft on every side when there is none (or it can't be read).
    private static func loadYard() -> YardExtent {
        guard let data = UserDefaults.standard.data(forKey: yardKey),
              let saved = try? JSONDecoder().decode(YardExtent.self, from: data)
        else { return .default }
        return saved.clamped()
    }

    @Published var yearBuilt: YearBuilt = .y1980to2000
    @Published var generatorType: GeneratorType = .conventional

    /// The current answer, from the trained Core ML model (or the placeholder if it is missing).
    @Published private(set) var prediction: Prediction?

    /// Every prediction the user asked for ("Predict CO"), saved on this phone for the History tab.
    /// These are predictions, not sensor readings: Heme has no CO sensor.
    let history = PredictionHistory()

    /// The trained model (GenSpotCO.mlmodel, compiled into the app by Xcode). If it can't be loaded the
    /// app uses the placeholder formula, and the Results screen says PLACEHOLDER on every answer.
    let predictor: any COPredictor = AppState.makePredictor()

    // MARK: Hourly History checks (see Services/HourlyCheck.swift)

    /// Where the generator was at the last "Predict CO" (saved on this phone). nil until then.
    @Published private(set) var watchedSpot: WatchedSpot?
    /// True while an hourly check is getting the weather and working out the hours.
    @Published private(set) var isCheckingHourly = false
    /// When the last hourly check finished (saved on this phone). nil = never.
    @Published private(set) var lastHourlyCheck: Date?
    /// nil when hourly checks are fine; otherwise one short sentence for the History screen.
    @Published private(set) var hourlyMessage: String?

    /// False until the first "Predict CO".
    var hasWatchedSpot: Bool { watchedSpot != nil }

    /// The loop that runs the check at the top of each hour while the app is open.
    private var hourlyTimerTask: Task<Void, Never>?
    /// A forced check asked for while one was running: runs right after it.
    /// The value says whether that check may ask for location permission.
    private var queuedHourlyCheck: Bool?

    private static func makePredictor() -> any COPredictor {
        do {
            return try CoreMLPredictor(featureBuilder: FeatureBuilder())
        } catch {
            print("GenSpotCO model not loaded (\(error)). Using the placeholder.")
            return PlaceholderPredictor()
        }
    }

    init() {
        restoreSavedHouse()
        watchedSpot = WatchedSpotStore.load()
        lastHourlyCheck = UserDefaults.standard.object(forKey: HourlyCheck.lastCheckKey) as? Date
    }

    /// Opens the plan from the last scan, if this phone has one (ScanStore keeps it in the app's
    /// own Documents folder). Without this the app forgot your house every time it started, and
    /// the Scan screen said "demo house" even after a scan. An old file that no longer fits the
    /// current plan format just fails to decode, and we quietly stay on the demo house.
    private func restoreSavedHouse() {
        guard let saved = ScanStore.loadHouse(), !saved.rooms.isEmpty else { return }
        house = saved
        usingDemoHouse = false
        let b = saved.bounds
        if b.midX.isFinite, b.maxY.isFinite {
            generator.position = CGPoint(x: b.midX, y: b.maxY + 7.6)   // 25 ft off the south side
        }
        generatorPlaced = false     // the starting spot is not a placement
    }

    func useScannedHouse(_ model: HouseModel) {
        house = model
        usingDemoHouse = false
        // start the generator 25 ft out from the house's south side
        let b = model.bounds
        generator.position = CGPoint(x: b.midX, y: b.maxY + 7.6)
        generatorPlaced = false     // the starting spot is not a placement: drag it in from the tray
        step = .place
    }

    /// Works out the CO answer for the current spot. Before the generator is placed there is no answer.
    func runPrediction() {
        guard generatorPlaced else { prediction = nil; return }
        prediction = predictor.predict(house: house, generator: generator, weather: weather,
                                       yearBuilt: yearBuilt, generatorType: generatorType)
    }

    /// Saves the current answer to History. Called when the user taps "Predict CO", so History
    /// holds the answers they asked for, not every recalculation while dragging.
    /// This spot also becomes the watched spot for the hourly checks.
    func recordPrediction() {
        guard let p = prediction, !p.rooms.isEmpty else { return }
        history.add(PredictionRecord(prediction: p, weather: weather, generatorType: generatorType,
                                     usingDemoHouse: usingDemoHouse, source: .tap,
                                     weatherBasis: weatherSource == nil ? "Set by hand" : "NWS forecast",
                                     generatorX: Double(generator.position.x),
                                     generatorY: Double(generator.position.y)))
        watchCurrentSpot()
    }

    /// Saves the current spot as the watched spot. If it moved, the forecast hours worked out for the
    /// old spot are removed. Then the hourly check runs at once.
    private func watchCurrentSpot() {
        let spot = WatchedSpot(generator: generator, generatorType: generatorType, yearBuilt: yearBuilt,
                               usingDemoHouse: usingDemoHouse, house: house)
        let moved = !(watchedSpot?.isSameSpot(as: spot) ?? false)
        watchedSpot = spot
        WatchedSpotStore.save(spot)
        if moved {
            history.removeHourlyForecasts()
        }
        runHourlyCheck(force: true)
    }

    /// Re-runs the prediction for the watched spot once per clock hour, with that hour's wind,
    /// direction and outdoor temperature, and saves one hourly record per hour in History: hours
    /// already over from weather-station observations (from the start of yesterday at most), this
    /// hour and the next 24 from the forecast. Safe to call any time: does nothing before the first
    /// "Predict CO" or while a check is running, and (unless `force`) if the last check finished
    /// less than 50 minutes ago. The on-screen prediction and weather are not touched.
    func runHourlyCheck(force: Bool = false) {
        startHourlyCheck(force: force, mayAskPermission: force)
    }

    private func startHourlyCheck(force: Bool, mayAskPermission: Bool) {
        guard let spot = watchedSpot else { return }
        if isCheckingHourly {
            if force { queuedHourlyCheck = mayAskPermission || (queuedHourlyCheck ?? false) }
            return
        }
        let now = Date()
        if !force, let last = lastHourlyCheck {
            let since = now.timeIntervalSince(last)
            if since >= 0 && since < HourlyCheck.minimumGap { return }
        }
        guard let house = spot.resolvedHouse(), let generator = spot.generator,
              let type = spot.type, let year = spot.year else {
            hourlyMessage = "Tap Predict CO again to start hourly checks."
            return
        }

        isCheckingHourly = true
        let window = HourlyCheck.window(now: now, records: history.records)
        let fallbackFrom = weather.safeWindFromDegrees
        Task {
            var message: String?
            do {
                let timeline = try await WeatherService.fetchHourlyTimeline(
                    from: window.start, to: window.end,
                    mayAskPermission: mayAskPermission, fallbackWindFrom: fallbackFrom)
                // If the spot moved while the weather was downloading, these hours belong to the old
                // spot: drop them (the queued check works out the new spot).
                if self.watchedSpot == spot {
                    let fresh = await self.hourlyRecords(for: timeline, spot: spot, house: house,
                                                         generator: generator, type: type, year: year)
                    if self.watchedSpot == spot {
                        self.history.upsertHourly(contentsOf: fresh)
                        let finished = Date()
                        self.lastHourlyCheck = finished
                        UserDefaults.standard.set(finished, forKey: HourlyCheck.lastCheckKey)
                    }
                }
            } catch let problem as WeatherError {
                message = HourlyCheck.message(for: problem)
            } catch {
                message = "Couldn't reach the weather service. Heme will try again next hour."
            }
            self.hourlyMessage = message
            self.isCheckingHourly = false
            if let mayAsk = self.queuedHourlyCheck {
                self.queuedHourlyCheck = nil
                self.startHourlyCheck(force: true, mayAskPermission: mayAsk)
            }
        }
    }

    /// One prediction per hour that needs one (see HourlyCheck.shouldCompute). Runs on the main
    /// actor like every other prediction, with a short pause between hours.
    /// An hour whose prediction didn't work is skipped.
    private func hourlyRecords(for timeline: [HourlyWeather], spot: WatchedSpot, house: HouseModel,
                               generator: GeneratorPlacement, type: GeneratorType,
                               year: YearBuilt) async -> [PredictionRecord] {
        let now = Date()
        let existing = HourlyCheck.hourlyRecordsByHour(history.records)
        var records: [PredictionRecord] = []
        for hour in timeline {
            guard HourlyCheck.shouldCompute(hour, existing: existing[hour.date], now: now) else { continue }
            let hourWeather = hour.weather
            let p = predictor.predictRooms(house: house, generator: generator, weather: hourWeather,
                                           yearBuilt: year, generatorType: type)
            if !p.rooms.isEmpty {
                let record = PredictionRecord(prediction: p, weather: hourWeather, generatorType: type,
                                              usingDemoHouse: spot.usingDemoHouse, date: hour.date,
                                              source: .hourly, isForecast: hour.isForecast,
                                              weatherBasis: hour.basis,
                                              generatorX: spot.generatorX, generatorY: spot.generatorY)
                if HourlyCheck.isSavable(record) {
                    records.append(record)
                }
            }
            // A short pause between hours so the screen keeps drawing while a day is worked out.
            try? await Task.sleep(nanoseconds: 15_000_000)
        }
        return records
    }

    /// Runs the hourly check at the next top of the hour (+30 s) and every hour after, while the
    /// app is in the foreground. GenSpotApp starts it when the app becomes active.
    func startHourlyTimer() {
        hourlyTimerTask?.cancel()
        hourlyTimerTask = Task { [weak self] in
            while !Task.isCancelled {
                let wait = HourlyCheck.secondsUntilNextRun(after: Date())
                do {
                    try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                } catch {
                    return      // cancelled: the app went to the background
                }
                guard let state = self else { return }
                // Forced (the 50-minute rule would skip it), but it never pops up a location question.
                state.startHourlyCheck(force: true, mayAskPermission: false)
            }
        }
    }

    /// Stops the hourly timer (GenSpotApp calls this when the app goes to the background).
    func stopHourlyTimer() {
        hourlyTimerTask?.cancel()
        hourlyTimerTask = nil
    }

    /// Gets the National Weather Service forecast for the next 8 hours and uses the worst case
    /// for CO (lightest wind, coldest temperature). If anything fails, the current values stay.
    func refreshWeather() {
        guard !isLoadingWeather else { return }       // already working on it
        isLoadingWeather = true
        weatherMessage = nil
        Task {
            do {
                let live = try await WeatherService.fetchNextHours(fallbackWindFrom: self.weather.windFromDegrees)
                self.weather = live.worstCase
                self.hourly = live.hours
                self.weatherSource = live.source
                self.weatherFetchedAt = live.fetchedAt
                self.runPrediction()
            } catch let problem as WeatherError {
                self.weatherMessage = problem.message
            } catch {
                self.weatherMessage = "Couldn't get live weather. Keeping the current values."
            }
            self.isLoadingWeather = false
        }
    }

    /// Call when someone moves a weather slider: the numbers are now theirs, not the forecast's.
    func weatherSetByHand() {
        weatherSource = nil
        weatherMessage = nil
        runPrediction()
    }
}
