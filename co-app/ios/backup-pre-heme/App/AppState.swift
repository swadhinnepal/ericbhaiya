import SwiftUI

/// The steps of the app, in order. The bottom bar and the "Next" buttons move through these.
enum Step: Int, CaseIterable, Identifiable {
    case home, scan, place, results, safety
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .scan: return "Scan"
        case .place: return "Place"
        case .results: return "Results"
        case .safety: return "Safety"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .scan: return "viewfinder"
        case .place: return "mappin.and.ellipse"
        case .results: return "wind"
        case .safety: return "exclamationmark.shield"
        }
    }
}

/// Everything the screens share. Nothing here leaves the phone, except one thing: when you tap
/// "Use live weather", your location (rounded) is sent to weather.gov to get the forecast. It is not saved.
@MainActor
final class AppState: ObservableObject {
    @Published var step: Step = .home

    /// The house plan: from the LiDAR scan, or the built-in demo house until you scan.
    @Published var house: HouseModel = .demo
    @Published var usingDemoHouse = true

    /// Where the generator is, in the house plan's coordinates (metres, top-down).
    @Published var generator = GeneratorPlacement(position: CGPoint(x: 0, y: 9), exhaustAngle: .pi / 2)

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

    @Published var yearBuilt: YearBuilt = .y1980to2000
    @Published var generatorType: GeneratorType = .conventional

    /// The current answer, from the trained Core ML model (or the placeholder if it is missing).
    @Published private(set) var prediction: Prediction?

    /// The trained model (GenSpotCO.mlmodel, compiled into the app by Xcode). If it can't be loaded the
    /// app uses the placeholder formula, and the Results screen says PLACEHOLDER on every answer.
    let predictor: any COPredictor = AppState.makePredictor()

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
    }

    func useScannedHouse(_ model: HouseModel) {
        house = model
        usingDemoHouse = false
        // start the generator 25 ft out from the house's south side
        let b = model.bounds
        generator.position = CGPoint(x: b.midX, y: b.maxY + 7.6)
        step = .place
    }

    func runPrediction() {
        prediction = predictor.predict(house: house, generator: generator, weather: weather,
                                       yearBuilt: yearBuilt, generatorType: generatorType)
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
