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

/// Where the weather in AppState.weather came from.
enum WeatherBasis: Equatable {
    /// The built-in example values the app starts with: not tonight's weather.
    case example
    /// Set with the sliders.
    case byHand
    /// From the National Weather Service hourly forecast (AppState.refreshWeather).
    case forecast
}

/// Everything the screens share. Nothing here leaves the phone, except one thing: when you tap
/// "Use live weather", and once per hourly check, your location (rounded to 2 decimal places, about
/// 1 km) is sent to weather.gov to get the weather. It is not saved.
@MainActor
final class AppState: ObservableObject {
    @Published var step: Step = .home

    /// True while a RoomPlan capture is running (ScanView sets it, and clears it when the capture
    /// stops, finishes or is cancelled). RootView hides the bottom tab bar meanwhile, so a tap on
    /// Results or History can't throw the rooms away mid-scan.
    @Published var isScanningRoom = false

    /// Opens the "Stays cautious" page (Step.safety, shown by RootView) from any screen.
    /// History's "How Heme stays cautious" link does the same; Results opens it as a sheet.
    func openSafety() {
        step = .safety
    }

    /// The house plan: from the LiDAR scan, or the built-in demo house until you scan.
    @Published var house: HouseModel = .demo {
        didSet {
            // Extra cover (a scan, a Rooms & openings edit, any screen): a wall, room, opening or
            // garage box with no real position or far too big never stays in the plan in use
            // (HouseModel.withoutBadItems; the plan is then marked droppedBadItems, so it is never
            // Lower risk). It only ever removes items or sets that flag, so a normal plan is left
            // exactly as it was (and isn't assigned again). Setting it here doesn't run didSet again.
            let clean = house.withoutBadItems()
            if AppState.droppedSomething(from: house, to: clean) { house = clean }
            // A window or door that leads outside can't sit on a wall shared with a neighbor: such a
            // wall stops being shared, whichever screen changed the opening (SharedWalls.swift).
            if house.hasSharedWall { house.unshareWallsUnderOutsideOpenings() }
            queuePlanCheck()
        }
    }
    @Published var usingDemoHouse = true {
        didSet { queuePlanCheck() }
    }

    /// Where the generator is, in the house plan's coordinates (metres, top-down).
    /// Any move (dragged in from the tray, moved in the scene or on the plan, placed in AR) marks it as
    /// placed. The starting spot set for a new house does not: that resets generatorPlaced afterwards.
    /// A spot placed in AR (placeGeneratorFromAR) carries the AR drift as positionUncertaintyMeters,
    /// so Lower risk needs SafetyRules.greenFloorMeters for it (7.4 m); any other move of the
    /// position (on the plan, in the 3D scene, "Try the suggested spot") sets it back to 0.
    @Published var generator = GeneratorPlacement(position: CGPoint(x: 0, y: 9), exhaustAngle: .pi / 2) {
        didSet {
            // Past a wall shared with a neighbor is the neighbor's side: the model was never tested
            // with a generator there (SharedWalls). The move is refused and the last spot kept,
            // whichever screen moved it (tray, 3D scene, flat plan). Never for a detached house.
            if generator.position != oldValue.position, SharedWalls.isBlocked(generator.position, house: house) {
                generator = oldValue
                noteNeighborSideRefused()
                return
            }
            if generator.position != oldValue.position, neighborSideRefused { neighborSideRefused = false }
            if generator.position != oldValue.position, !generatorPlaced { generatorPlaced = true }
            if generator.position != oldValue.position, !placingFromAR, generator.positionUncertaintyMeters != 0 {
                generator.positionUncertaintyMeters = 0      // placed on the plan: the plan is exact
            }
        }
    }

    /// True only while placeGeneratorFromAR sets `generator`.
    private var placingFromAR = false

    /// True after a move was refused because the spot is past a shared wall (the Place screen then
    /// shows SharedWalls.neighborSideMessage), until the next move that is kept.
    @Published private(set) var neighborSideRefused = false
    /// How many moves were refused that way (a dropped generator checks whether its drop was).
    private(set) var neighborSideRefusals = 0

    /// A move past a wall shared with a neighbor was refused: counted, and the Place screen shows
    /// SharedWalls.neighborSideMessage until the next move that is kept. Also called by the 3D
    /// scene when a drag ends stopped at a shared wall's line (it never sets a blocked spot).
    func noteNeighborSideRefused() {
        neighborSideRefusals += 1
        if !neighborSideRefused { neighborSideRefused = true }
    }

    /// Would a generator at p be past a wall shared with a neighbor? (SharedWalls.isBlocked)
    func isNeighborSide(_ p: CGPoint) -> Bool {
        SharedWalls.isBlocked(p, house: house)
    }

    /// Puts the generator where AR placed it (plan coordinates), with the AR drift
    /// (SafetyRules.arDriftMeters) as its position uncertainty. Marks it as placed.
    func placeGeneratorFromAR(at p: CGPoint, exhaustAngle: Double) {
        guard !isNeighborSide(p) else {          // the neighbor's side: refused (ARPlaceView says so)
            noteNeighborSideRefused()
            return
        }
        placingFromAR = true
        generator = GeneratorPlacement(position: p, exhaustAngle: exhaustAngle,
                                       positionUncertaintyMeters: SafetyRules.arDriftMeters)
        placingFromAR = false
        generatorPlaced = true        // even if it landed on the very same spot
    }

    /// False until the user puts the generator on the yard (drags it in from the tray on the Place
    /// screen, moves it, or places it in AR). Until then the generator, its exhaust and the CO
    /// colours are hidden, and there is no prediction, so Results has nothing to show.
    @Published var generatorPlaced = false

    /// The weather the prediction uses. It starts as example values (not tonight's weather), then is
    /// set by hand with the sliders, or comes from the National Weather Service forecast: then
    /// runPrediction() tries each forecast hour for the current spot and keeps the worst hour.
    @Published var weather = AppState.exampleWeather
    /// Where `weather` came from (see weatherLabel).
    @Published private(set) var weatherBasis: WeatherBasis = .example
    /// With forecast weather: the start of the forecast hour that was worst for the current spot
    /// (nil until a spot has been worked out with the forecast).
    @Published private(set) var forecastHourUsed: Date?
    /// The wind direction used for forecast hours that give none.
    private var forecastFallbackWindFrom: Double = 200

    /// True while we're getting the location and the forecast.
    @Published private(set) var isLoadingWeather = false
    /// "National Weather Service, 9:41 PM" after a download. nil = not from the forecast (example
    /// values or set by hand). weatherBasis and weatherLabel say which.
    @Published var weatherSource: String?
    /// When the forecast was downloaded (nil = never, or the last refresh failed: forecastFailed).
    /// Set only through applyForecast, forecastFailed and deleteAllData.
    @Published private(set) var weatherFetchedAt: Date?
    /// The next 8 forecast hours, for the little wind chart. Empty until the first download.
    @Published private(set) var hourly: [WeatherHour] = []
    /// The upper end of each forecast hour whose wind came as a range, by the hour's start
    /// (LiveWeather.windSpeedHigh). Green for that hour needs green at both ends (forecastHours).
    @Published var hourlyWindHigh: [Date: Double] = [:]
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

    /// nonisolated: HemeLocalData (not on the main actor) lists it for "Delete all my data".
    nonisolated static let yardKey = "heme.yard.v1"

    /// The saved yard, or 30 ft on every side when there is none (or it can't be read).
    private static func loadYard() -> YardExtent {
        guard let data = UserDefaults.standard.data(forKey: yardKey),
              let saved = try? JSONDecoder().decode(YardExtent.self, from: data)
        else { return .default }
        return saved.clamped()
    }

    /// Changing either picker works the answer out again at once, so an answer for the old
    /// setting never stays on screen.
    @Published var yearBuilt: YearBuilt = .unknown {   // "Not sure": the leakiest setting
        didSet { if yearBuilt != oldValue { runPrediction() } }
    }
    /// "Not sure" until the user picks: treated like a conventional generator (the cautious choice).
    /// Saved on this phone with the rest of the generator choice (SavedGenerator, "heme.generator.v1").
    /// Rule 4 (Mac merge, Dec 18): set only through selectGeneratorType (the Type picker, which can't
    /// pick CO-reducing), applyGenerator (a verified UL 2201 catalog model is the only way to
    /// CO-reducing), applyManualGenerator and clearGenerator.
    @Published private(set) var generatorType: GeneratorType = SavedGenerator.load().generatorType

    /// The Type picker. CO-reducing can't be picked by hand (only a verified UL 2201 catalog model
    /// gives it, applyGenerator). Any hand-picked type unlinks the catalog model; the name, size
    /// and typed watts stay.
    func selectGeneratorType(_ type: GeneratorType) {
        guard type != .lowCO, type != generatorType else { return }
        setGenerator(type: type, size: generatorSize, modelID: nil, modelName: nil,
                     manualWatts: generatorManualWatts)
    }

    /// "Not sure" until the user picks: the largest emission scale (the cautious choice).
    /// Scales the CO rate for every prediction (Emission.coKgPerHour(type:size:)). Saved like the type.
    @Published var generatorSize: GeneratorSize = SavedGenerator.load().generatorSize {
        didSet {
            guard generatorSize != oldValue else { return }
            if !isApplyingGenerator {
                unlinkGeneratorModelIfChanged()
                generatorManualWatts = nil      // a hand-picked size replaces the typed watts
                runPrediction()
                saveGenerator()
            }
        }
    }
    /// kg/h of CO Heme assumes for the chosen type and size (for captions).
    var assumedKgPerHour: Double { Emission.coKgPerHour(type: generatorType, size: generatorSize) }

    // MARK: Your generator (Views/GeneratorLookupView.swift, Model/GeneratorCatalog.swift)
    // The model and the name are labels only: changing them never runs the prediction again
    // (only generatorType and generatorSize change the answer).

    /// The catalog id of the picked model. nil = none.
    @Published private(set) var generatorModelID: String? = SavedGenerator.load().modelID
    /// "Brand Model" of the picked model (kept with the id, so it reads right if the catalog changes).
    @Published private(set) var generatorModelName: String? = SavedGenerator.load().modelName
    /// The user's own name for it ("Dad's generator"), up to GeneratorSetup.maxNameLength. "" = none.
    @Published var generatorName: String = SavedGenerator.load().name ?? "" {
        didSet {
            if generatorName.count > GeneratorSetup.maxNameLength {
                generatorName = String(generatorName.prefix(GeneratorSetup.maxNameLength))
            }
            if generatorName != oldValue { saveGenerator() }
        }
    }
    /// Running watts typed under "Not in the list?". nil = none.
    @Published private(set) var generatorManualWatts: Double? = SavedGenerator.load().manualWatts

    /// True while applyGenerator sets type and size together (one prediction, one save).
    private var isApplyingGenerator = false

    /// What to call the generator in captions and History: the typed name, else "Brand Model".
    /// nil when neither is set.
    var generatorDisplayName: String? {
        GeneratorSetup.cleanName(generatorName) ?? GeneratorSetup.cleanName(generatorModelName)
    }

    /// Uses a catalog model: its size from the running watts, and CO-reducing only for a verified
    /// UL 2201 model (GeneratorSetup.setting(for:)). The name is kept. The entry must be exactly the
    /// one in the bundled catalog (rule 4): anything else sets Not sure / Not sure, no model.
    func applyGenerator(_ selection: GeneratorCatalogEntry) {
        guard let entry = GeneratorCatalog.shared.entry(id: selection.id), entry == selection else {
            setGenerator(type: .unknown, size: .unknown, modelID: nil, modelName: nil, manualWatts: nil)
            return
        }
        let s = GeneratorSetup.setting(for: entry)
        setGenerator(type: s.type, size: s.size, modelID: entry.id, modelName: entry.displayName,
                     manualWatts: nil)
    }

    /// "Not in the list?": typed running watts (nil = none) set the size only, never CO-reducing
    /// (GeneratorSetup.manualSetting, rule 4). Unlinks any catalog model. The name is kept.
    func applyManualGenerator(watts: Double?) {
        let s = GeneratorSetup.manualSetting(watts: watts)
        let usable = watts.flatMap { GeneratorSetup.wattsRange.contains($0) ? $0 : nil }
        setGenerator(type: s.type, size: s.size, modelID: nil, modelName: nil, manualWatts: usable)
    }

    /// "Clear": Not sure / Not sure, no model, no name, no typed watts.
    func clearGenerator() {
        generatorName = ""
        setGenerator(type: .unknown, size: .unknown, modelID: nil, modelName: nil, manualWatts: nil)
    }

    private func setGenerator(type: GeneratorType, size: GeneratorSize, modelID: String?,
                              modelName: String?, manualWatts: Double?) {
        let changed = type != generatorType || size != generatorSize
        isApplyingGenerator = true
        generatorType = type
        generatorSize = size
        isApplyingGenerator = false
        generatorModelID = modelID
        generatorModelName = modelName
        generatorManualWatts = manualWatts
        saveGenerator()
        if changed { runPrediction() }
    }

    /// The Size picker was changed by hand: if it no longer matches the picked model, the model is
    /// unlinked (the name stays), so History and Results never name a model whose size or type isn't
    /// the one used. Without its catalog model CO-reducing can't stay (rule 4): it becomes Conventional.
    private func unlinkGeneratorModelIfChanged() {
        guard let id = generatorModelID else { return }
        if let entry = GeneratorCatalog.shared.entry(id: id),
           GeneratorSetup.setting(for: entry) == GeneratorSetting(type: generatorType, size: generatorSize) {
            return
        }
        generatorModelID = nil
        generatorModelName = nil
        if generatorType == .lowCO { generatorType = .conventional }
    }

    private func saveGenerator() {
        SavedGenerator(type: generatorType.rawValue, size: generatorSize.rawValue,
                       modelID: generatorModelID, modelName: generatorModelName,
                       name: GeneratorSetup.cleanName(generatorName),
                       manualWatts: generatorManualWatts).save()
    }

    /// The current answer, from the trained Core ML model. Always nil when the model didn't load.
    /// The model runs off the main thread (PredictionWorker), so for a moment after the inputs
    /// change this is PredictionWorkflow.working(...): no verdict (Warning, "Working out this
    /// spot…", nothing green), never the answer for the old inputs. isPredicting is true then.
    @Published private(set) var prediction: Prediction?

    /// True while an answer for the inputs on screen is being worked out (off the main thread).
    /// Screens can show a quiet "Working…"; `prediction` holds no verdict meanwhile unless it was
    /// already worked out for exactly these inputs.
    @Published private(set) var isPredicting = false

    /// Everything a prediction depends on. Each answer is stamped with the inputs it was worked out
    /// from, so refreshPredictionIfStale() can tell when anything changed since (north lives in house).
    private struct PredictionInputs: Equatable {
        var house: HouseModel
        /// The demo house never gets Lower risk, so switching between it and a scan must redo the answer
        /// even in the unlikely case the two plans compare equal.
        var usingDemoHouse: Bool
        var generator: GeneratorPlacement
        var generatorPlaced: Bool
        var weather: Weather
        var weatherBasis: WeatherBasis
        var hourly: [WeatherHour]
        var hourlyWindHigh: [Date: Double]
        var yearBuilt: YearBuilt
        var generatorType: GeneratorType
        var generatorSize: GeneratorSize
        /// canShowLowerRisk when the answer was made: it turns false when the forecast gets 3 hours
        /// old, so a green answer can't stay on screen after that.
        var lowerAllowed: Bool
        /// The starts of the forecast hours the answer used (empty without forecast weather): they
        /// change when an hour ends, so the answer is worked out again for the hours still to come.
        var forecastHourStarts: [Date]

        /// True when a yard map worked out for `self` is exactly the map for `other`: everything
        /// but the generator (and whether it is placed) is the same, and north is set. The map
        /// never depends on where the generator is (CoreMLPredictor.forecastZone: the set of
        /// hours, the house, year built, CO rate; the caps use usingDemoHouse and lowerAllowed).
        /// With north unknown the map is the sweep of the spot's own worst hour, so it may not be.
        func sameYardMap(as other: PredictionInputs) -> Bool {
            var mine = self
            mine.generator = other.generator
            mine.generatorPlaced = other.generatorPlaced
            return mine == other && other.house.isNorthKnown
        }
    }
    /// The inputs the current `prediction` was worked out from (nil = no prediction, or the
    /// "working" stand-in while a new answer is worked out).
    private var predictedInputs: PredictionInputs?
    /// The inputs the yard map in `prediction` belongs to. nil when there is no map, or when the
    /// working stand-in's map was made all Warning (then it shows no verdict for any inputs).
    private var zoneInputs: PredictionInputs?
    /// The inputs of the answer being worked out now, and its worker ticket (nil = none).
    private var pendingInputs: PredictionInputs?
    private var pendingTicket: Int?
    /// "Predict CO" was tapped while the answer for these inputs was still being worked out:
    /// that answer is saved to History when it arrives (and only that answer).
    private var recordRequest: PredictionInputs?

    private var currentInputs: PredictionInputs { inputs(at: Date()) }

    /// Bumped by deleteAllData(). Any weather, forecast or prediction result that started under an
    /// older number is dropped when it lands (SafetyRules.resultIsStale), so a download or an answer
    /// already in flight can't put the deleted forecast or an answer back on screen.
    private var dataGeneration = 0

    private func inputs(at now: Date) -> PredictionInputs {
        PredictionInputs(house: house, usingDemoHouse: usingDemoHouse,
                         generator: generator, generatorPlaced: generatorPlaced,
                         weather: weather, weatherBasis: weatherBasis, hourly: hourly,
                         hourlyWindHigh: hourlyWindHigh,
                         yearBuilt: yearBuilt, generatorType: generatorType,
                         generatorSize: generatorSize,
                         lowerAllowed: lowerRiskAllowed(at: now),
                         forecastHourStarts: weatherBasis == .forecast
                             ? forecastHours(at: now).hours.map { $0.start } : [])
    }

    /// The oldest a forecast may be for Heme to show Lower risk.
    static let forecastMaxAge: TimeInterval = 3 * 3600

    /// True only with the live NWS forecast (not the example weather, not weather set by hand),
    /// downloaded no more than 3 hours ago, complete (LiveWeather.isComplete: 8 whole hours, no gap,
    /// a direction for every hour with wind; Mac merge, Dec 18), with at least one forecast hour that
    /// isn't over yet.
    /// Otherwise every Lower risk (the spot, the rooms, every yard square) is shown as Warning,
    /// with SafetyRules.needsForecastReason, and the map offers no SUGGESTED SPOT. The hourly History
    /// checks use each real forecast hour and are not limited by this.
    var canShowLowerRisk: Bool { lowerRiskAllowed(at: Date()) }

    private func lowerRiskAllowed(at now: Date) -> Bool {
        guard weatherBasis == .forecast, let fetched = weatherFetchedAt else { return false }
        let age = now.timeIntervalSince(fetched)
        // A download time more than 5 minutes in the future (the clock was changed) is not trusted.
        guard age.isFinite, age >= -300, age <= AppState.forecastMaxAge else { return false }
        guard LiveWeather.isComplete(hourly, fetchedAt: fetched) else { return false }
        return forecastHours(at: now).upcoming
    }

    /// Every prediction the user asked for ("Predict CO"), saved on this phone for the History tab.
    /// These are predictions, not sensor readings: Heme has no CO sensor.
    let history = PredictionHistory()

    /// Runs the trained model (GenSpotCO.mlmodel, compiled into the app by Xcode) off the main
    /// thread, one prediction at a time: the on-screen answer and the hourly History checks. It
    /// owns the only predictor, so nothing else calls the model. nil if the model can't be loaded:
    /// then Heme gives no answers at all (no placeholder formula), see isModelAvailable.
    private let worker: PredictionWorker?

    /// False when the Core ML model failed to load. Heme then gives NO verdicts at all:
    /// `prediction` stays nil, and no History records are made.
    var isModelAvailable: Bool { worker != nil }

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
    /// True after the user's own spot (not the demo house) is watched: when that check finishes, Heme
    /// asks once for permission to send High risk alerts (Services/RedAlertNotifier.swift).
    private var askAlertPermissionAfterCheck = false

    /// The Core ML predictor, or nil if the model can't be loaded or has no decision rule in it.
    /// There is deliberately no fallback formula: a rough formula could call a spot lower that the
    /// validated rule would not.
    private static func makePredictor() -> (any COPredictor)? {
        do {
            let model = try CoreMLPredictor(featureBuilder: FeatureBuilder())
            guard model.coModel.hasDecisionRule else {
                print("GenSpotCO model has no decision rule. Heme gives no answers.")
                return nil
            }
            return model
        } catch {
            print("GenSpotCO model not loaded (\(error)). Heme gives no answers.")
            return nil
        }
    }

    convenience init() {
        self.init(predictor: AppState.makePredictor())
    }

    /// The loaded model's version (GenSpotCOModel.version, from the model file), for the small
    /// caption at the bottom of Results. nil without the Core ML model (or a stand-in in tests).
    let modelVersion: String?

    /// `predictor`: the model to use (nil = it didn't load). The app passes the Core ML predictor;
    /// tests can pass a stand-in.
    init(predictor: (any COPredictor)?) {
        worker = predictor.map { PredictionWorker(predictor: $0) }
        modelVersion = (predictor as? CoreMLPredictor)?.coModel.version
        HemeLocalData.protectFiles()
        restoreSavedHouse()
        watchedSpot = WatchedSpotStore.load()
        lastHourlyCheck = UserDefaults.standard.object(forKey: HourlyCheck.lastCheckKey) as? Date
        stopWatchingIfPlanChanged()     // the scan may have changed since the spot was saved
    }

    /// True while a plan check is waiting to run (see queuePlanCheck).
    private var planCheckQueued = false

    /// After the house or the demo-house switch changes, checks the watched spot once the current
    /// change is finished (a scan sets the house and then usingDemoHouse; the check sees both).
    private func queuePlanCheck() {
        guard watchedSpot != nil, !planCheckQueued else { return }
        planCheckQueued = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.planCheckQueued = false
            self.stopWatchingIfPlanChanged()
        }
    }

    /// Stops watching the spot when the plan in use is no longer the one it was saved with
    /// (HourlyCheck.planChanged): hourly checks and High risk alerts must not keep using an old plan.
    /// The spot and its saved file go, its scheduled alerts are removed (GenSpotApp also does this
    /// when watchedSpot changes), the forecast hours worked out for it leave History (observed hours
    /// stay, as when the spot moves), and History says to Predict CO again.
    private func stopWatchingIfPlanChanged() {
        guard let spot = watchedSpot,
              HourlyCheck.planChanged(spot, house: house, usingDemoHouse: usingDemoHouse) else { return }
        watchedSpot = nil
        WatchedSpotStore.clear()
        queuedHourlyCheck = nil
        askAlertPermissionAfterCheck = false
        history.removeHourlyForecasts()
        hourlyMessage = HourlyCheck.planChangedMessage
        Task { await RedAlertNotifier.removeScheduled(except: nil) }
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
            // 25 ft off the south side (another side if that one is shared with a neighbor)
            generator.position = SharedWalls.startingSpot(for: saved)
        }
        generatorPlaced = false     // the starting spot is not a placement
    }

    /// The answer to "Attached garage?" (OpeningLabelView and the Place screen). nil = not answered.
    /// Saved with a scanned house, and the answer is worked out again if it depends on it
    /// (GreenGates.garageBlock: no Lower risk until it is answered, or with Yes and no garage in
    /// the plan).
    func setAttachedGarage(_ answer: Bool?) {
        guard house.attachedGarage != answer else { return }
        house.attachedGarage = answer
        if !usingDemoHouse {
            ScanStore.saveHouse(house)
            HemeLocalData.protectFiles()
        }
        refreshPredictionIfStale()
    }

    func useScannedHouse(_ model: HouseModel) {
        // Bad items (no real position, far too big) are left out before the plan is used
        // (HouseModel.withoutBadItems; a normal scan comes back unchanged). house's didSet checks
        // again, as cover for every other way the plan changes.
        let clean = model.withoutBadItems()
        house = clean
        usingDemoHouse = false
        // start the generator 25 ft out from the house's south side (another side if that one is
        // shared with a neighbor)
        generator.position = SharedWalls.startingSpot(for: clean)
        generatorPlaced = false     // the starting spot is not a placement: drag it in from the tray
        step = .place
    }

    /// Works out the CO answer for the current spot. Before the generator is placed, or when the
    /// model didn't load, there is no answer.
    /// With forecast weather, each forecast hour is tried first (rooms only) and the worst hour for
    /// this spot becomes `weather`; then the full answer is worked out once with it. The yard map
    /// is the worst of ALL those hours (COPredictor.predict(...mapHours:...)): a square is green
    /// only if it is green in every hour. So when "Try the suggested spot" moves the generator onto a
    /// green square, that spot's own worst hour is one of the hours the square already passed,
    /// and the answer there is Lower risk too: the map can't send you back and forth.
    /// Lower risk is kept only when canShowLowerRisk (a fresh live forecast with hours still to
    /// come); otherwise every Lower risk in the answer becomes Warning, so the map has no SUGGESTED SPOT.
    /// On the built-in demo house (usingDemoHouse) every Lower risk becomes Warning too, whatever the
    /// weather (SafetyRules.demoHouseHeadline): it is an example, not the user's home.
    ///
    /// The model work runs off the main thread (PredictionWorker, PredictionWorkflow.compute), so
    /// the screen never freezes. Until the answer comes back, `prediction` holds no verdict for
    /// other inputs: if the answer on screen wasn't worked out for exactly these inputs, it is
    /// replaced at once by PredictionWorkflow.working(...) (Warning, "Working out this spot…",
    /// nothing green). The newest request wins: an older one still waiting is skipped, and an
    /// answer is only shown if everything it was worked out from is still what's on screen.
    func runPrediction() {
        guard generatorPlaced, let worker = self.worker else {
            clearPrediction()
            return
        }
        let now = Date()
        let stamp = inputs(at: now)
        // With forecast weather: the hours the worst-hour search and the yard map both use.
        let forecast: (hours: [(start: Date, weather: Weather)], upcoming: Bool)? =
            weatherBasis == .forecast ? forecastHours(at: now) : nil
        let jobUpcoming: Bool? = forecast?.upcoming
        // Example weather's direction is made up: the worker takes the worst of 9 directions
        // (PredictionWorkflow.computeExampleWeather). Live forecast and hand-set runs are unchanged.
        let job = PredictionJob(house: house, generator: generator, weather: weather,
                                forecastHours: forecast?.hours, yearBuilt: yearBuilt,
                                generatorType: generatorType, generatorSize: generatorSize,
                                weatherIsExample: weatherBasis == .example)

        // Never leave an answer for other inputs on screen while this one is worked out.
        if predictedInputs != stamp {
            // The yard map stays only if it is exactly the map these inputs give (only the
            // generator moved, north set); otherwise every square becomes Warning until then.
            let keepZone = zoneInputs.map { $0.sameYardMap(as: stamp) } ?? true
            if !keepZone { zoneInputs = nil }
            prediction = PredictionWorkflow.working(
                from: prediction, keepZone: keepZone,
                nearestOpeningMeters: house.nearestOpeningDistance(from: generator.position))
            predictedInputs = nil
        }
        if recordRequest != stamp { recordRequest = nil }   // a save asked for other inputs: dropped

        let ticket = worker.newTicket()
        let generation = dataGeneration
        pendingTicket = ticket
        pendingInputs = stamp
        if !isPredicting { isPredicting = true }
        Task { [weak self] in
            let outcome: PredictionOutcome? = await worker.run(ticket: ticket) { model, isCurrent in
                PredictionWorkflow.compute(job, with: model, isCurrent: isCurrent)
            }
            self?.finishPrediction(outcome, ticket: ticket, stamp: stamp, now: now,
                                   forecastUpcoming: jobUpcoming, generation: generation)
        }
    }

    /// Back on the main thread with the worker's answer. It is shown only if it is the newest
    /// request and nothing it was worked out from has changed since; then the caps (demo house,
    /// live forecast) are applied exactly as before, and a "Predict CO" tap waiting for it is saved.
    private func finishPrediction(_ outcome: PredictionOutcome?, ticket: Int, stamp: PredictionInputs,
                                  now: Date, forecastUpcoming: Bool?, generation: Int) {
        // Started before "Delete all my data": drop it (deleteAllData also invalidates the ticket).
        guard !SafetyRules.resultIsStale(startedGeneration: generation, currentGeneration: dataGeneration) else { return }
        guard pendingTicket == ticket else { return }   // a newer request was made since: it wins
        pendingTicket = nil
        pendingInputs = nil
        guard let outcome = outcome, inputs(at: now) == stamp else {
            // Something it depends on changed without asking for a new answer: work it out again
            // for what is on screen now (or clear it, if the generator is no longer placed).
            runPrediction()
            return
        }
        if isPredicting { isPredicting = false }
        if let start = outcome.worstHourStart {
            weather = outcome.weather
            forecastHourUsed = start
        }
        if let upcoming = forecastUpcoming { mapHoursAreUpcoming = upcoming }
        // A spot that only a GreenGates rule kept from Lower risk (untested house, garage, missing
        // wind direction, wind shift) still counts as "would be lower" here, so the older reasons
        // (demo house, then the live forecast) are named first, as before the gates existed.
        // The built-in example house is not the user's home: never Lower risk on it (checked
        // first). Green otherwise means green in every forecast hour still to come, and needs a
        // fresh live forecast; example weather, set by hand, or a stale / used-up forecast: never.
        prediction = PredictionWorkflow.finalAnswer(
            outcome.answer, usingDemoHouse: usingDemoHouse, lowerAllowed: lowerRiskAllowed(at: now),
            distanceToOutline: house.distanceToOutline(from: generator.position),
            forecastHourCount: outcome.hourCount,
            // A spot past a wall shared with a neighbor (marked shared after it was placed) is never
            // green, and neither is any yard square past one (PredictionWorkflow.sharedWallCaps).
            house: house, spot: generator.position)
        predictedInputs = inputs(at: now)
        zoneInputs = predictedInputs
        scheduleFreshnessRecheck(now: now)
        if let wanted = recordRequest, wanted == stamp {
            recordRequest = nil
            saveCurrentPrediction()
        }
    }

    /// No answer: before the generator is placed, or without the model. Anything being worked out
    /// is dropped.
    private func clearPrediction() {
        if pendingTicket != nil {
            worker?.invalidateTickets()
            pendingTicket = nil
            pendingInputs = nil
        }
        if isPredicting { isPredicting = false }
        if prediction != nil { prediction = nil }
        predictedInputs = nil
        zoneInputs = nil
        recordRequest = nil
    }

    /// Wakes up when the answer may change with the clock alone (the next forecast hour ends, or the
    /// forecast turns 3 hours old) and works it out again if so. Only with forecast weather.
    private var freshnessTask: Task<Void, Never>?

    private func scheduleFreshnessRecheck(now: Date) {
        freshnessTask?.cancel()
        freshnessTask = nil
        guard weatherBasis == .forecast, generatorPlaced else { return }
        var moments: [Date] = []
        if let fetched = weatherFetchedAt {
            moments.append(fetched.addingTimeInterval(AppState.forecastMaxAge + 1))
        }
        if let nextEnd = hourly.map({ $0.start.addingTimeInterval(3600) }).filter({ $0 > now }).min() {
            moments.append(nextEnd.addingTimeInterval(1))
        }
        guard let next = moments.filter({ $0 > now }).min() else { return }
        let wait = min(next.timeIntervalSince(now), 4 * 3600)
        guard wait.isFinite, wait > 0 else { return }
        freshnessTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled, let state = self else { return }
            state.refreshPredictionIfStale()
        }
    }

    /// Works the answer out again if anything it depends on (house, north, generator spot, weather,
    /// year built, generator type, the forecast's age and which of its hours are still to come)
    /// changed since it was made. Cheap when nothing changed.
    /// Screens call it from onAppear; recordPrediction() calls it first.
    /// An answer already being worked out for exactly the current inputs is left to finish.
    func refreshPredictionIfStale() {
        guard generatorPlaced, isModelAvailable else {
            clearPrediction()
            return
        }
        let current = currentInputs
        if let pending = pendingInputs {
            if pending != current { runPrediction() }   // asked for before something changed
            return
        }
        if prediction == nil || predictedInputs != current {
            runPrediction()
        }
    }

    // MARK: Back from the background (judge A, bug 1)

    /// RootView calls this every time the app comes to the front, whether or not location is
    /// allowed. The freshness timer above is a Task.sleep, which may not count the time the phone
    /// was asleep, so a green answer could outlive its forecast. Each answer is stamped with
    /// canShowLowerRisk (PredictionInputs.lowerAllowed), so once the forecast is past forecastMaxAge
    /// the stamp no longer matches and refreshPredictionIfStale() replaces the answer at once with the
    /// working stand-in (never green) until a fresh one arrives. If nothing changed, the clock-only
    /// recheck is started again from the wall clock.
    func appBecameActive() {
        refreshPredictionIfStale()
        if pendingInputs == nil, predictedInputs != nil {
            scheduleFreshnessRecheck(now: Date())
        }
    }

    /// canShowLowerRisk at a given moment (by the wall clock, never by a timer). For tests.
    func canShowLowerRisk(at now: Date) -> Bool { lowerRiskAllowed(at: now) }

    /// True when the answer on screen was worked out for exactly what `now` gives (the forecast's
    /// age and hours included). False with no answer, or while a new one is being worked out.
    func answerIsCurrent(at now: Date) -> Bool {
        guard let made = predictedInputs else { return false }
        return made == inputs(at: now)
    }

    /// The answer as Results shows it: `prediction`, except that once Lower risk can no longer be
    /// shown (canShowLowerRisk false: the forecast is over 3 hours old, incomplete or used up), every
    /// Lower risk still in it (the spot, each room, each yard square) is shown as Warning until the
    /// fresh answer arrives. Only ever adds caution.
    var shownPrediction: Prediction? {
        AppState.shown(prediction, lowerAllowed: canShowLowerRisk,
                       distanceToOutline: house.distanceToOutline(from: generator.position))
    }

    /// Pure rule behind shownPrediction (tested in ResumeTests).
    nonisolated static func shown(_ p: Prediction?, lowerAllowed: Bool, distanceToOutline d: Double) -> Prediction? {
        guard let p = p, !lowerAllowed else { return p }
        let anyLower = p.overall == .lower || p.rooms.contains { $0.level == .lower }
            || p.zone.contains { $0.level == .lower }
        guard anyLower else { return p }
        return p.cappedAtWarning(lowerBecomes: SafetyRules.needsForecastHeadline(distanceToOutline: d))
    }

    // MARK: "Try the suggested spot" (judge B, bug 1)

    /// Results' "Try the suggested spot": moves the generator there (exhaust away from the house, as a tap
    /// on the map does), then does exactly what "Predict CO" does (runPrediction, then
    /// recordPrediction): the answer is saved to History when it arrives, and this spot becomes the
    /// watched spot, so alerts and History follow the spot the family moves to. If the move is
    /// refused (past a wall shared with a neighbor), nothing is saved or watched.
    func tryBestSpot(_ spot: CGPoint) {
        generator = AppState.placement(movedTo: spot, from: generator, house: house)
        guard generator.position == spot else { return }
        runPrediction()
        recordPrediction()
    }

    /// The generator moved to `spot` with its exhaust pointed away from the house
    /// (HouseModel.awayExhaustAngle, the formula every yard square was worked out with). Pure.
    nonisolated static func placement(movedTo spot: CGPoint, from g: GeneratorPlacement,
                                      house: HouseModel) -> GeneratorPlacement {
        var moved = g
        moved.position = spot
        moved.exhaustAngle = house.awayExhaustAngle(at: spot)
        return moved
    }

    /// True when the hours the yard map covers are all still to come (see mapLabel).
    private var mapHoursAreUpcoming = true

    /// The forecast hours a prediction uses, as Weather: each hour's own wind (as forecast: the
    /// model was trained on winds down to exactly 0 m/s), direction (or the fallback) and
    /// temperature. Hours already over are skipped unless no other hour is left (then `upcoming`
    /// is false, and canShowLowerRisk is false too). Empty when there are no usable hours.
    /// The worst-hour search for the spot and the yard map both use exactly this list.
    /// An hour whose wind was forecast as a range ("5 to 10 mph") is in it twice, with the same
    /// start: at the lower end, then at the upper end (GreenGates.forecastHourWeathers). The worst
    /// hour, the yard map and the wind-shift gate all take the worst over every entry, so green
    /// needs green at both ends. PredictionWorkflow counts hours by their starts, not entries.
    private func forecastHours(at now: Date) -> (hours: [(start: Date, weather: Weather)], upcoming: Bool) {
        let usable = hourly.filter { $0.windSpeed.isFinite && $0.tempC.isFinite }
        let upcoming = usable.filter { $0.start.addingTimeInterval(3600) > now }
        let chosen = upcoming.isEmpty ? usable : upcoming
        let hours = chosen.flatMap { hour -> [(start: Date, weather: Weather)] in
            // An hour with wind but no direction keeps a stand-in direction for the drawings, and is
            // marked: it can never support Lower risk (GreenGates, gate 3: the predictor takes the
            // worst of 8 directions for it). A calm hour (0 m/s) with no direction is not marked.
            GreenGates.forecastHourWeathers(windSpeed: hour.windSpeed,
                                            windSpeedHigh: hourlyWindHigh[hour.start],
                                            windFromDegrees: hour.windFromDegrees,
                                            fallbackFrom: forecastFallbackWindFrom,
                                            outdoorTempC: hour.tempC,
                                            indoorTempC: weather.indoorTempC)
                .map { (start: hour.start, weather: $0) }
        }
        return (hours: hours, upcoming: !upcoming.isEmpty)
    }

    // The worst forecast hour for the spot is found by PredictionWorkflow.worstForecastHour
    // (Services/PredictionWorker.swift), on the worker, with exactly the rule that was here.

    /// The caption over the Results yard map. With forecast weather the map is the worst of every
    /// forecast hour (Prediction.zoneHours), so it says so: "WORST OF THE NEXT 8 H". Otherwise
    /// (example weather, set by hand, north not set, or only one hour) it is weatherLabel, which
    /// names the weather the map was worked out with.
    var mapLabel: String {
        // A forecast that can't give Lower risk (old, incomplete, refresh failed): say that instead.
        if weatherBasis == .forecast && !canShowLowerRisk { return weatherLabel }
        guard weatherBasis == .forecast, let p = prediction, p.zoneHours > 1 else { return weatherLabel }
        let span = mapHoursAreUpcoming ? "WORST OF THE NEXT \(p.zoneHours) H" : "WORST OF \(p.zoneHours) FORECAST HOURS"
        if let fetched = weatherFetchedAt {
            let age = Date().timeIntervalSince(fetched)
            if age.isFinite, age > 3 * 3600 {
                return "\(span) · FORECAST IS \(Int(age / 3600)) H OLD, REFRESH IT"
            }
        }
        return span
    }

    /// A short UPPERCASE caption saying where the weather came from.
    var weatherLabel: String {
        switch weatherBasis {
        case .example:
            return "EXAMPLE WEATHER, NOT TONIGHT'S"
        case .byHand:
            return "WEATHER SET BY HAND"
        case .forecast:
            if let fetched = weatherFetchedAt {
                let age = Date().timeIntervalSince(fetched)
                if age.isFinite, age > 3 * 3600 {
                    return "NWS FORECAST IS \(Int(age / 3600)) H OLD · REFRESH IT"
                }
            }
            if !canShowLowerRisk { return AppState.forecastNotCurrentLabel }
            if let hour = forecastHourUsed {
                return "NWS FORECAST · WORST HOUR \(AppState.hourWords(hour))"
            }
            return "NWS FORECAST · NEXT 8 H"
        }
    }

    /// "3 AM" for a time (uppercased).
    private static func hourWords(_ date: Date) -> String {
        date.formatted(.dateTime.hour()).uppercased()
    }

    /// Where the weather came from, for a History record.
    private var recordWeatherBasis: String {
        switch weatherBasis {
        case .example: return "Example weather"
        case .byHand: return "Set by hand"
        case .forecast:
            if !canShowLowerRisk { return "NWS forecast, incomplete or out of date" }
            if let hour = forecastHourUsed { return "NWS forecast, worst hour \(AppState.hourWords(hour))" }
            return "NWS forecast"
        }
    }

    /// Saves the current answer to History. Called when the user taps "Predict CO", so History
    /// holds the answers they asked for, not every recalculation while dragging.
    /// This spot also becomes the watched spot for the hourly checks.
    /// The answer is worked out off the main thread, so if the answer for the current inputs is
    /// still being worked out (Predict CO runs runPrediction() just before this), it is saved when
    /// it arrives, and only if the inputs are still the same then.
    func recordPrediction() {
        refreshPredictionIfStale()           // never save an answer worked out from old inputs
        let current = currentInputs
        if let pending = pendingInputs, pending == current {
            recordRequest = pending          // saved by finishPrediction when it arrives
            return
        }
        guard let made = predictedInputs, made == current else { return }
        saveCurrentPrediction()
    }

    /// Saves `prediction` (worked out for the current inputs) to History and watches this spot.
    private func saveCurrentPrediction() {
        // "Heme couldn't work out this spot" (Prediction.didNotRun) is not a rating: never saved.
        guard let p = prediction, !p.didNotRun, !p.rooms.isEmpty else { return }
        let record = PredictionRecord(prediction: p, weather: weather, generatorType: generatorType,
                                      usingDemoHouse: usingDemoHouse, source: .tap,
                                      weatherBasis: recordWeatherBasis,
                                      generatorX: Double(generator.position.x),
                                      generatorY: Double(generator.position.y),
                                      generatorSize: generatorSize,
                                      generatorModel: generatorDisplayName,
                                      distanceToOutline: house.distanceToOutline(from: generator.position),
                                      positionUncertaintyMeters: generator.positionUncertaintyMeters)
        // Same filter as the hourly records (HourlyCheck.isSavable): NaN wind, temperature or
        // opening distance, or Lower risk with an unknown room, is not a usable answer and is never
        // saved. A Warning or High risk answer with an unknown room is saved (shown as unknown).
        history.addIfSavable(record)
        watchCurrentSpot()
    }

    /// Saves the current spot as the watched spot. If it moved, the forecast hours worked out for the
    /// old spot are removed. Then the hourly check runs at once.
    private func watchCurrentSpot() {
        let spot = WatchedSpot(generator: generator, generatorType: generatorType, yearBuilt: yearBuilt,
                               usingDemoHouse: usingDemoHouse, house: house, generatorSize: generatorSize,
                               generatorModel: generatorDisplayName, generatorModelID: generatorModelID)
        let moved = !(watchedSpot?.isSameSpot(as: spot) ?? false)
        // The file refuses a spot that isn't a real point (or a house copy JSON can't hold), and then
        // still holds the OLDER spot. Keeping the new one only in memory would make memory and the
        // file disagree, and a restart would quietly go back to watching the older spot. The cautious
        // way (HourlyCheck.spotToWatch): stop watching altogether, here and on disk, and say so.
        let saved = WatchedSpotStore.save(spot)
        guard let kept = HourlyCheck.spotToWatch(spot, saved: saved) else {
            stopWatchingUnsavedSpot()
            return
        }
        watchedSpot = kept
        AppState.saveWatchedSpotDrift(generator, in: .standard)
        if hourlyMessage == HourlyCheck.planChangedMessage || hourlyMessage == HourlyCheck.spotNotSavedMessage {
            hourlyMessage = nil
        }
        if !spot.usingDemoHouse {
            askAlertPermissionAfterCheck = true    // asked once, in context; never for the demo house
        }
        if moved {
            history.removeHourlyForecasts()
        }
        runHourlyCheck(force: true)
    }

    /// The watched spot couldn't be saved (watchCurrentSpot): nothing is watched, in memory or on disk.
    /// The older spot's file and AR drift go, its forecast hours leave History (observed hours stay,
    /// as when the spot moves), its scheduled alerts are removed, and History says hourly checks are off.
    private func stopWatchingUnsavedSpot() {
        watchedSpot = nil
        WatchedSpotStore.clear()
        UserDefaults.standard.removeObject(forKey: AppState.watchedSpotDriftKey)
        queuedHourlyCheck = nil
        askAlertPermissionAfterCheck = false
        history.removeHourlyForecasts()
        hourlyMessage = HourlyCheck.spotNotSavedMessage
        Task { await RedAlertNotifier.removeScheduled(except: nil) }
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
        guard isModelAvailable else {
            hourlyMessage = "Hourly checks are off: Heme's prediction model didn't load."
            return
        }
        if isCheckingHourly {
            if force { queuedHourlyCheck = mayAskPermission || (queuedHourlyCheck ?? false) }
            return
        }
        let now = Date()
        if !force, let last = lastHourlyCheck {
            let since = now.timeIntervalSince(last)
            if since >= 0 && since < HourlyCheck.minimumGap { return }
        }
        guard let house = spot.resolvedHouse(), var generator = spot.generator,
              let type = spot.type, let year = spot.year else {
            hourlyMessage = "Tap Predict CO again to start hourly checks."
            return
        }

        // The watched spot's file has no AR drift: it is kept beside it (watchedSpotDriftKey).
        generator.positionUncertaintyMeters = AppState.watchedSpotDrift(
            stored: UserDefaults.standard.array(forKey: AppState.watchedSpotDriftKey) as? [Double], spot: spot)
        isCheckingHourly = true
        let generation = dataGeneration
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
                if self.watchedSpot == spot && !SafetyRules.resultIsStale(startedGeneration: generation, currentGeneration: self.dataGeneration) {
                    let results = await self.hourlyRecords(for: timeline, spot: spot, house: house,
                                                           generator: generator, type: type,
                                                           size: spot.size, year: year)
                    if self.watchedSpot == spot && !SafetyRules.resultIsStale(startedGeneration: generation, currentGeneration: self.dataGeneration) {
                        // Hours worked out again with no usable answer lose their earlier record
                        // (never an older, maybe green, answer standing in for a failed check).
                        self.history.upsertHourly(contentsOf: results.save, removingHours: results.clearHours)
                        let finished = Date()
                        self.lastHourlyCheck = finished
                        UserDefaults.standard.set(finished, forKey: HourlyCheck.lastCheckKey)
                        // A phone alert if this hour or a coming hour is newly High risk (once per
                        // spot and hour; never for the demo house). Awaited here so checks stay in order.
                        // A red hour alerts even if it couldn't be saved (HourResults.alertOnly).
                        if !spot.usingDemoHouse {
                            await RedAlertNotifier.alertIfNeeded(fresh: results.forAlerts, spot: spot)
                        }
                    }
                }
            } catch let problem as WeatherError {
                message = HourlyCheck.message(for: problem)
            } catch {
                message = "Couldn't reach the weather service. Heme will try again next hour."
            }
            if SafetyRules.resultIsStale(startedGeneration: generation, currentGeneration: self.dataGeneration) {
                return      // "Delete all my data" ran meanwhile: it already reset these
            }
            // A spot dropped meanwhile because the plan changed keeps its "plan changed" line.
            if self.watchedSpot != nil || self.hourlyMessage != HourlyCheck.planChangedMessage {
                self.hourlyMessage = message
            }
            self.isCheckingHourly = false
            if self.askAlertPermissionAfterCheck {
                self.askAlertPermissionAfterCheck = false
                if let current = self.watchedSpot, !current.usingDemoHouse {
                    // Not awaited: the user may take a while to answer, and checks shouldn't wait.
                    Task { await RedAlertNotifier.requestPermissionIfNeeded() }
                }
            }
            if let mayAsk = self.queuedHourlyCheck {
                self.queuedHourlyCheck = nil
                self.startHourlyCheck(force: true, mayAskPermission: mayAsk)
            }
        }
    }

    /// One prediction per hour that needs one (see HourlyCheck.shouldCompute). Each hour's model
    /// work runs on the PredictionWorker (off the main thread, one at a time with the on-screen
    /// answer, which can slip in between two hours). Each hour is sorted by HourlyCheck.sortHour:
    /// saved; or, when it didn't run, has no rooms or can't be saved, its earlier record is removed
    /// (and a red one that can't be saved still goes to the alerts).
    private func hourlyRecords(for timeline: [HourlyWeather], spot: WatchedSpot, house: HouseModel,
                               generator: GeneratorPlacement, type: GeneratorType,
                               size: GeneratorSize,
                               year: YearBuilt) async -> HourlyCheck.HourResults {
        var results = HourlyCheck.HourResults()
        guard let worker = self.worker else { return results }      // no model: nothing changes
        let now = Date()
        let existing = HourlyCheck.hourlyRecordsByHour(history.records)
        for hour in timeline {
            guard HourlyCheck.shouldCompute(hour, existing: existing[hour.date], now: now) else { continue }
            let hourWeather = hour.weather
            // A forecast wind range ("5 to 10 mph") is worked out at both ends and the hour gets the
            // worst of them (PredictionWorkflow.worstOfVariants); any other hour runs once, as before.
            let variants = hour.weathers
            let worked: Prediction? = await worker.run(ticket: nil) { model, _ in
                PredictionWorkflow.worstOfVariants(variants.map {
                    model.predictRooms(house: house, generator: generator, weather: $0,
                                       yearBuilt: year, generatorType: type, generatorSize: size)
                })
            }
            // nil only if there were no weathers; didNotRun: the model threw for this hour. Either
            // way no answer: the hour's earlier record is removed, not kept.
            guard let raw = worked, !raw.didNotRun else {
                HourlyCheck.sortHour(hour.date, record: nil, into: &results)
                continue
            }
            // The demo house: no Lower risk in History either. Past a wall shared with a neighbor:
            // never green in History either (PredictionWorkflow.hourlyAnswer).
            let p = PredictionWorkflow.hourlyAnswer(raw, usingDemoHouse: spot.usingDemoHouse,
                                                    house: house, spot: generator.position)
            if !p.rooms.isEmpty {
                let record = PredictionRecord(prediction: p, weather: hourWeather, generatorType: type,
                                              usingDemoHouse: spot.usingDemoHouse, date: hour.date,
                                              source: .hourly, isForecast: hour.isForecast,
                                              weatherBasis: hour.basis,
                                              generatorX: spot.generatorX, generatorY: spot.generatorY,
                                              generatorSize: size,
                                              generatorModel: spot.generatorModel,
                                              distanceToOutline: house.distanceToOutline(from: generator.position),
                                              positionUncertaintyMeters: generator.positionUncertaintyMeters)
                HourlyCheck.sortHour(hour.date, record: record, into: &results)
            } else {
                HourlyCheck.sortHour(hour.date, record: nil, into: &results)    // no rooms: no answer
            }
            // (No pause between hours any more: the model work no longer runs on the main thread.)
        }
        return results
    }

    /// Runs the hourly check at the next top of the hour (+30 s) and every hour after, while the
    /// app is in the foreground. GenSpotApp starts it when the app becomes active.
    func startHourlyTimer() {
        refreshPredictionIfStale()      // back in the foreground: the forecast may have gone stale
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

    /// Gets the National Weather Service forecast for the next 8 hours. runPrediction() then tries
    /// each hour for the current spot and keeps the worst one. Until a spot is worked out, `weather`
    /// starts as the calmest wind and coldest temperature of those hours (WeatherService.worstCase).
    /// If it fails, the current values stay for the estimate, but a forecast's Lower risk and BEST
    /// SPOT are taken away (forecastFailed). A download that lands after the weather was set by hand
    /// (weatherEdit) or after "Delete all my data" (dataGeneration) is dropped.
    func refreshWeather() {
        guard !isLoadingWeather else { return }       // already working on it
        isLoadingWeather = true
        weatherMessage = nil
        let generation = dataGeneration
        let edit = weatherEdit
        Task {
            let outcome: Result<LiveWeather, Error>
            do {
                let fallback = self.weather.safeWindFromDegrees
                outcome = .success(try await WeatherService.fetchNextHours(fallbackWindFrom: fallback))
            } catch {
                outcome = .failure(error)
            }
            // "Delete all my data" ran while this downloaded: the forecast must not come back.
            if SafetyRules.resultIsStale(startedGeneration: generation, currentGeneration: self.dataGeneration) {
                return
            }
            self.isLoadingWeather = false
            // The weather was set by hand meanwhile: the user's numbers win.
            guard edit == self.weatherEdit else { return }
            switch outcome {
            case .success(let live):
                self.applyForecast(live)
            case .failure(let problem as WeatherError):
                self.forecastFailed(problem.message)
            case .failure:
                self.forecastFailed("Couldn't get live weather. Keeping the current values.")
            }
        }
    }

    /// Bumped by weatherSetByHand(): a forecast download started before that is dropped.
    private var weatherEdit = 0

    /// True when Heme should get the live forecast by itself (the app opened or came back, and
    /// location is allowed: RootView): no Lower risk is possible with what is on screen, the weather
    /// wasn't set by hand, and no download is running.
    var needsAutomaticWeather: Bool {
        weatherBasis != .byHand && !isLoadingWeather && !canShowLowerRisk
    }

    /// Uses a finished download: its calmest, coldest values to start with, its hours for every
    /// prediction. A download that isn't complete (LiveWeather.isComplete) is still used for the
    /// estimate, but gives no Lower risk (canShowLowerRisk), and says so.
    func applyForecast(_ live: LiveWeather) {
        let fallback = weather.safeWindFromDegrees
        var start = live.worstCase
        start.indoorTempC = weather.indoorTempC      // keep an indoor temperature the user set
        forecastFallbackWindFrom = fallback
        weather = start
        hourly = live.hours
        hourlyWindHigh = live.windSpeedHigh
        weatherSource = live.source
        weatherFetchedAt = live.fetchedAt
        weatherBasis = .forecast
        forecastHourUsed = nil
        weatherMessage = LiveWeather.isComplete(live.hours, fetchedAt: live.fetchedAt)
            ? nil : AppState.incompleteForecastMessage
        runPrediction()
    }

    /// A refresh failed: the message is shown, and a forecast already on screen can no longer give
    /// Lower risk or SUGGESTED SPOT (its download time is dropped, so canShowLowerRisk is false). Its
    /// hours stay for the estimate and the wind chart. Example or hand-set weather is left alone.
    func forecastFailed(_ reason: String) {
        weatherMessage = reason
        guard weatherBasis == .forecast else { return }
        weatherFetchedAt = nil
        weatherSource = nil
        runPrediction()
    }

    /// Shown when a download is missing an hour or a wind direction. Never "safe".
    nonisolated static let incompleteForecastMessage = "The forecast is missing an hour or a wind direction, so Heme won't show Lower risk. Try again in a few minutes."
    /// weatherLabel for a forecast that can't give Lower risk for another reason than its age.
    nonisolated static let forecastNotCurrentLabel = "FORECAST INCOMPLETE OR UNAVAILABLE · REFRESH IT"

    /// Call when someone moves a weather slider: the numbers are now theirs, not the forecast's.
    func weatherSetByHand() {
        weatherEdit += 1                // a forecast still downloading must not replace these numbers
        // The numbers are the user's now, direction included: no longer a forecast hour's stand-in.
        if weather.windDirectionMissing { weather.windDirectionMissing = false }
        weatherSource = nil
        weatherMessage = nil
        weatherBasis = .byHand
        forecastHourUsed = nil
        runPrediction()
    }

    // MARK: Delete all my data (Safety screen)

    /// "Delete all my data": removes everything Heme keeps on this phone, then goes back to the
    /// start (the demo house, example weather, generator not placed, Not sure / Not sure, Home).
    /// - the scan (HemeLocalData.scanFileNames in ScanStore's folder);
    /// - History (every saved prediction and hourly check);
    /// - the watched spot, so hourly checks stop;
    /// - scheduled and already-sent High risk alerts;
    /// - the saved generator choice, the yard size, the last hourly check time and every other
    ///   "heme." setting (HemeLocalData.removeSettings).
    /// The live forecast on screen is dropped too (it came from your location).
    func deleteAllData() {
        dataGeneration += 1             // results already in flight are dropped when they land
        isLoadingWeather = false        // an old download's result is ignored, so allow a new one
        isCheckingHourly = false
        clearPrediction()
        freshnessTask?.cancel()
        freshnessTask = nil
        queuedHourlyCheck = nil
        askAlertPermissionAfterCheck = false
        generatorPlaced = false         // so the resets below don't start predictions

        // Back to the starting values first: their didSet handlers save, and the settings are
        // removed after them below.
        clearGenerator()
        yard = .default
        yearBuilt = .unknown
        house = .demo
        usingDemoHouse = true
        generator = GeneratorPlacement(position: CGPoint(x: 0, y: 9), exhaustAngle: .pi / 2)
        generatorPlaced = false
        weather = AppState.exampleWeather
        weatherBasis = .example
        weatherSource = nil
        weatherFetchedAt = nil
        weatherMessage = nil
        hourly = []
        hourlyWindHigh = [:]
        forecastHourUsed = nil
        forecastFallbackWindFrom = AppState.exampleWeather.safeWindFromDegrees
        mapHoursAreUpcoming = true

        // What is saved on this phone.
        HemeLocalData.deleteScanFiles()
        history.removeAll()
        watchedSpot = nil
        WatchedSpotStore.clear()
        RedAlertNotifier.removeAllScheduledAndSent()
        lastHourlyCheck = nil
        hourlyMessage = nil
        HemeLocalData.removeSettings(from: .standard)

        clearPrediction()
        step = .home
    }

    /// The weather Heme starts with: example values, not tonight's (see `weather`).
    static let exampleWeather = Weather(windSpeed: 2.0, windFromDegrees: 200, outdoorTempC: 2)

    // MARK: The watched spot's AR drift

    /// UserDefaults: [x, y, exhaust angle, positionUncertaintyMeters] of the watched spot when it
    /// was placed in AR (watched_spot.json has no field for it), so hourly checks and their History
    /// records keep the AR green floor after a restart. Removed for a spot set on the plan.
    nonisolated static let watchedSpotDriftKey = "heme.watchedSpot.positionUncertainty"

    /// True when `clean` (HouseModel.withoutBadItems of `before`) left something out or newly set
    /// droppedBadItems. withoutBadItems only removes items and sets that flag, so comparing counts
    /// and the flag is enough, and much cheaper than comparing whole plans on every change. Pure.
    nonisolated static func droppedSomething(from before: HouseModel, to clean: HouseModel) -> Bool {
        clean.walls.count != before.walls.count || clean.rooms.count != before.rooms.count
            || clean.openings.count != before.openings.count
            || clean.garageRects.count != before.garageRects.count
            || clean.droppedBadItems != before.droppedBadItems
    }

    nonisolated static func saveWatchedSpotDrift(_ g: GeneratorPlacement, in defaults: UserDefaults) {
        let u = g.positionUncertaintyMeters
        if u > 0 || !u.isFinite {
            defaults.set([Double(g.position.x), Double(g.position.y), g.exhaustAngle, u.isFinite ? u : 1_000],
                         forKey: watchedSpotDriftKey)
        } else {
            defaults.removeObject(forKey: watchedSpotDriftKey)
        }
    }

    /// The saved AR drift for `spot`: the stored value when it was saved for exactly this spot
    /// (same x, y and exhaust angle), else 0. Pure, for the tests.
    nonisolated static func watchedSpotDrift(stored: [Double]?, spot: WatchedSpot) -> Double {
        guard let s = stored, s.count == 4, s[0] == spot.generatorX, s[1] == spot.generatorY,
              s[2] == spot.exhaustAngle else { return 0 }
        return s[3].isFinite ? max(0, s[3]) : 1_000
    }
}

/// What Heme keeps on this phone, outside History and the watched spot (those have their own
/// stores): the scan files and the "heme." settings. For "Delete all my data" and file protection.
enum HemeLocalData {
    /// The scan files ScanStore writes in its folder (Views/ScanView.swift): the RoomPlan scan, its
    /// info, the house plan and the 3D model.
    static let scanFileNames = ["roomplan_scan.json", "scan_info.json", "house_plan.json", "house.usdz"]
    /// Every file Heme writes in Documents (the scan, History, the watched spot).
    static let allFileNames = scanFileNames + ["prediction_history.json", "watched_spot.json"]

    /// Every UserDefaults key Heme sets. removeSettings also removes any other key that starts
    /// with "heme.", so a setting added later is never left behind.
    static let settingsKeys: [String] = [
        SavedGenerator.key,                     // the generator choice
        AppState.yardKey,                       // the yard size
        HourlyCheck.lastCheckKey,               // the last hourly check
        RedAlertNotifier.sentKey,               // High risk alerts already sent
        "heme.history.room",                    // History's room choice (HistoryView @AppStorage)
        AppState.watchedSpotDriftKey,           // the watched spot's AR drift
    ]
    /// Kept: only says Heme already asked for alert permission (iOS keeps the answer anyway, and
    /// RedAlertNotifier asks once). Not personal data.
    static let keptKeys: Set<String> = [RedAlertNotifier.askedPermissionKey]

    /// Removes settingsKeys and every other "heme." key from `defaults` (except keptKeys).
    static func removeSettings(from defaults: UserDefaults) {
        var keys = Set(settingsKeys)
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("heme.") {
            keys.insert(key)
        }
        for key in keys where !keptKeys.contains(key) { defaults.removeObject(forKey: key) }
    }

    /// Deletes the scan files (missing ones are skipped).
    static func deleteScanFiles(in folder: URL = ScanStore.folder) {
        for name in scanFileNames {
            let url = folder.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    /// Heme's files stay locked until the phone is first unlocked after a restart
    /// (completeUntilFirstUserAuthentication: protected by the passcode). Set on the Documents
    /// folder, so files made in it later get the same, and on each file already there.
    static func protectFiles(in folder: URL = ScanStore.folder) {
        #if os(iOS)
        let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        try? FileManager.default.setAttributes(attributes, ofItemAtPath: folder.path)
        for name in allFileNames {
            let path = folder.appendingPathComponent(name).path
            if FileManager.default.fileExists(atPath: path) {
                try? FileManager.default.setAttributes(attributes, ofItemAtPath: path)
            }
        }
        #endif
    }
}
