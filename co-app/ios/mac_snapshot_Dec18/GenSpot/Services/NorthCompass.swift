import Foundation
import CoreLocation
#if canImport(ARKit)
import ARKit
#endif

// NorthCompass.swift
//
// The phone's compass, used two ways:
//   - ScanNorthRecorder: during the RoomPlan scan, pairs compass readings with ARKit's camera pose,
//     to find which compass bearing ARKit's world axes point to (see ScanNorth in HouseNorth.swift).
//     ScanConverter.planNorthDeg then carries that onto the plan.
//   - LiveCompass: on the "Set north" card, shows where the phone's top edge points right now.
//
// True north needs the location: Core Location only fills in trueHeading while location updates
// are running, and only if the app may use the location (LocationAsker asks once, when the app opens). The
// location itself is ignored here: it is never stored or sent anywhere. Without it we fall back to
// the magnetic heading and say so.
//
// Core Location calls its delegate on the thread that made the manager (here the main thread),
// but the methods are not marked as main-actor methods, so each one copies the numbers it needs
// and hops to the main actor with Task { @MainActor in ... }.

/// Asks for location updates only when the app may already use the location, so trueHeading
/// gets filled in. Never shows a permission prompt (LocationAsker asks as the app opens; LiveCompass.askForTrueNorth on request).
private func startLocationIfAllowed(_ manager: CLLocationManager) -> Bool {
    switch manager.authorizationStatus {
    case .authorizedWhenInUse, .authorizedAlways:
        manager.desiredAccuracy = kCLLocationAccuracyKilometer    // enough for magnetic declination
        manager.startUpdatingLocation()
        return true
    default:
        return false
    }
}

// MARK: - Asking once, when the app opens

/// Asks for "While Using the App" location once, right after the launch animation, so the scan's
/// compass can find TRUE north by itself (Core Location needs the location to correct magnetic
/// north) and the forecast is local. The location is never stored, and only the National Weather
/// Service sees it (rounded). If the answer is no, Heme still works: the scan falls back to
/// magnetic north, or the person sets north by hand on the "Set north" card.
@MainActor
final class LocationAsker: NSObject, CLLocationManagerDelegate {
    static let shared = LocationAsker()

    private let manager = CLLocationManager()
    private var onNewlyGranted: (@MainActor () -> Void)?

    private override init() {
        super.init()
        manager.delegate = self
    }

    static func authorized(_ status: CLAuthorizationStatus) -> Bool {
        status == .authorizedAlways || status == .authorizedWhenInUse
    }

    var isAuthorized: Bool { Self.authorized(manager.authorizationStatus) }

    /// Refresh immediately on an authorized launch. Otherwise ask once, if appropriate.
    func askIfNeeded(onAuthorized: @escaping @MainActor () -> Void) {
        guard Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") != nil else { return }
        if isAuthorized { onAuthorized(); return }
        guard manager.authorizationStatus == .notDetermined else { return }
        self.onNewlyGranted = onAuthorized
        manager.requestWhenInUseAuthorization()   // "Allow Heme to use your location?"
    }

    private func authorizationChanged(_ status: CLAuthorizationStatus) {
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            let granted = onNewlyGranted
            onNewlyGranted = nil
            granted?()
        case .denied, .restricted:
            onNewlyGranted = nil
        default:
            break       // still not answered (iOS also calls this once when the manager is made)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.authorizationChanged(status) }
    }
}

// MARK: - During the scan

#if canImport(ARKit)
/// Records where north is while RoomPlan scans. Start it once RoomPlan's AR session runs, stop it
/// when the scan ends, then read `reading`.
@MainActor
final class ScanNorthRecorder: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private weak var session: ARSession?
    private var running = false
    private var lastSample = Date.distantPast
    private var trueNorth = CircularAverage()
    private var magnetic = CircularAverage()

    /// At most this many readings a second are kept (they come much faster while turning).
    private static let samplesPerSecond = 5.0

    /// Starts listening to the compass. `session` is RoomPlan's own AR session
    /// (RoomCaptureSession.arSession), whose camera pose goes with each compass reading.
    func start(session: ARSession) {
        guard !running, CLLocationManager.headingAvailable() else { return }
        self.session = session
        manager.delegate = self
        manager.headingOrientation = .portrait      // the app only runs in portrait
        manager.headingFilter = 1                   // degrees
        _ = startLocationIfAllowed(manager)
        manager.startUpdatingHeading()
        running = true
    }

    func stop() {
        guard running else { return }
        running = false
        manager.stopUpdatingHeading()
        manager.stopUpdatingLocation()
    }

    /// The average of the readings: true north if there are enough of those, else magnetic.
    /// nil if the compass never gave enough usable readings (then the user sets north by hand).
    var reading: ScanNorthReading? {
        trueNorth.reading(source: .trueNorth) ?? magnetic.reading(source: .magnetic)
    }

    private func add(trueHeading: Double, magneticHeading: Double, accuracy: Double) {
        guard running, accuracy.isFinite, accuracy >= 0 else { return }   // accuracy < 0 = no reading
        let now = Date()
        guard now.timeIntervalSince(lastSample) >= 1 / Self.samplesPerSecond else { return }
        guard let frame = session?.currentFrame else { return }
        guard case .normal = frame.camera.trackingState else { return }
        // The camera's pose in ARKit's world: column 2 = camera +z (backward, out of the screen),
        // column 0 = camera +x (along the long side, toward the Home-button end). So the camera
        // looks along -column 2 and the phone's top edge is -column 0.
        let t = frame.camera.transform
        let useTrue = trueHeading >= 0
        let heading = useTrue ? trueHeading : magneticHeading
        guard let bearing = ScanNorth.worldMinusZBearing(
            headingDeg: heading,
            forwardX: -Double(t.columns.2.x), forwardZ: -Double(t.columns.2.z),
            topX: -Double(t.columns.0.x), topY: -Double(t.columns.0.y), topZ: -Double(t.columns.0.z)) else { return }
        lastSample = now
        if useTrue {
            trueNorth.add(bearing, accuracy: accuracy)
        } else {
            magnetic.add(bearing, accuracy: accuracy)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let t = newHeading.trueHeading, m = newHeading.magneticHeading, a = newHeading.headingAccuracy
        Task { @MainActor in
            self.add(trueHeading: t, magneticHeading: m, accuracy: a)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Only running so Core Location can correct the heading to true north. Not used, not kept.
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // No location or no compass: north stays unknown or magnetic, and the app asks the user.
    }

    /// Never cover RoomPlan's camera with the figure-eight calibration screen.
    nonisolated func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool {
        false
    }
}
#endif

/// Average of compass bearings (degrees), done with unit vectors so 359 and 1 average to 0.
private struct CircularAverage {
    var sinSum = 0.0
    var cosSum = 0.0
    var accuracySum = 0.0
    var count = 0

    /// Fewer usable readings than this and we don't trust the average.
    static let minSamples = 10

    mutating func add(_ degrees: Double, accuracy: Double) {
        let r = degrees * Double.pi / 180
        sinSum += sin(r)
        cosSum += cos(r)
        accuracySum += accuracy
        count += 1
    }

    /// The average bearing, with accuracy = the worse of the compass's own average headingAccuracy
    /// and the spread of the readings (circular standard deviation). A wide spread means the compass
    /// was disturbed (metal, wiring) or the readings disagreed, so it counts against the answer.
    func reading(source: NorthSource) -> ScanNorthReading? {
        guard count >= Self.minSamples else { return nil }
        let n = Double(count)
        let resultant = (sinSum * sinSum + cosSum * cosSum).squareRoot() / n
        guard resultant.isFinite, resultant > 0.01 else { return nil }
        let mean = atan2(sinSum, cosSum) * 180 / Double.pi
        let spread = (-2 * log(min(1, resultant))).squareRoot() * 180 / Double.pi
        let accuracy = max(accuracySum / n, spread)
        guard mean.isFinite, accuracy.isFinite else { return nil }
        return ScanNorthReading(worldMinusZBearingDeg: HouseModel.normalizedDegrees(mean),
                                accuracyDeg: accuracy, source: source, samples: count)
    }
}

// MARK: - The live compass on the "Set north" card

/// Where the top edge of the phone points right now, for the "Set north" card.
@MainActor
final class LiveCompass: NSObject, ObservableObject, CLLocationManagerDelegate {
    /// Compass bearing of the phone's top edge (hold the phone flat), degrees. nil = no reading yet.
    @Published private(set) var headingDeg: Double?
    /// Degrees either way, from Core Location.
    @Published private(set) var accuracyDeg: Double?
    /// true = corrected to true north; false = magnetic only (no location permission).
    @Published private(set) var isTrueNorth = false
    /// The app has not asked for the location yet, so we could ask (for true north).
    @Published private(set) var canAskForLocation = false

    let isAvailable = CLLocationManager.headingAvailable()
    private let manager = CLLocationManager()
    private var running = false

    func start() {
        guard isAvailable, !running else { return }
        running = true
        manager.delegate = self
        manager.headingOrientation = .portrait
        manager.headingFilter = 1
        _ = startLocationIfAllowed(manager)
        manager.startUpdatingHeading()
        canAskForLocation = manager.authorizationStatus == .notDetermined
    }

    func stop() {
        guard running else { return }
        running = false
        manager.stopUpdatingHeading()
        manager.stopUpdatingLocation()
    }

    /// Shows the system's location prompt (only if it has never been shown). With the location,
    /// the compass can give true north instead of magnetic north.
    func askForTrueNorth() {
        guard manager.authorizationStatus == .notDetermined else { return }
        manager.requestWhenInUseAuthorization()
    }

    private func update(trueHeading: Double, magneticHeading: Double, accuracy: Double) {
        guard running, accuracy.isFinite, accuracy >= 0 else { return }
        if trueHeading >= 0 {
            headingDeg = trueHeading
            isTrueNorth = true
        } else if magneticHeading >= 0 {
            headingDeg = magneticHeading
            isTrueNorth = false
        } else {
            return
        }
        accuracyDeg = accuracy
    }

    private func authorizationChanged() {
        canAskForLocation = manager.authorizationStatus == .notDetermined
        if running { _ = startLocationIfAllowed(manager) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let t = newHeading.trueHeading, m = newHeading.magneticHeading, a = newHeading.headingAccuracy
        Task { @MainActor in
            self.update(trueHeading: t, magneticHeading: m, accuracy: a)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            self.authorizationChanged()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Only running so Core Location can correct the heading to true north. Not used, not kept.
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Keep whatever heading we have; the card says when there is none.
    }
}
