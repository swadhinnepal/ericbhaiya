// LINUX SHIM (not app code): CoreLocation surface used by WeatherService.swift.
import Foundation

public typealias CLLocationDegrees = Double
public typealias CLLocationAccuracy = Double
public typealias CLLocationDirection = Double
public let kCLLocationAccuracyKilometer: CLLocationAccuracy = 1000
public let kCLLocationAccuracyBest: CLLocationAccuracy = -1
public struct CLLocationCoordinate2D: Sendable {
    public var latitude: CLLocationDegrees
    public var longitude: CLLocationDegrees
    public init() { latitude = 0; longitude = 0 }
    public init(latitude: CLLocationDegrees, longitude: CLLocationDegrees) { self.latitude = latitude; self.longitude = longitude }
}
open class CLLocation: NSObject {
    public let coordinate: CLLocationCoordinate2D
    public init(latitude: CLLocationDegrees, longitude: CLLocationDegrees) {
        coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
public enum CLDeviceOrientation: Int32, Sendable { case unknown, portrait, portraitUpsideDown, landscapeLeft, landscapeRight, faceUp, faceDown }
public enum CLAuthorizationStatus: Int32, Sendable { case notDetermined, restricted, denied, authorizedAlways, authorizedWhenInUse }
public struct CLError: Error {
    public enum Code: Int, Sendable { case locationUnknown = 0, denied = 1, network = 2, headingFailure = 3 }
    public let code: Code
    public init(_ code: Code) { self.code = code }
}
open class CLHeading: NSObject {
    public var magneticHeading: CLLocationDirection = 0
    public var trueHeading: CLLocationDirection = -1
    public var headingAccuracy: CLLocationDirection = -1
}
public protocol CLLocationManagerDelegate: AnyObject {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager)
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation])
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error)
    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading)
    func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool
}
public extension CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {}
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {}
    func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { false }
}
open class CLLocationManager: NSObject {
    public override init() {}
    public weak var delegate: CLLocationManagerDelegate?
    public var desiredAccuracy: CLLocationAccuracy = kCLLocationAccuracyBest
    public var authorizationStatus: CLAuthorizationStatus { .notDetermined }
    public var location: CLLocation? { nil }
    public var heading: CLHeading? { nil }
    public var headingFilter: CLLocationDirection = 1
    public var headingOrientation: CLDeviceOrientation = .portrait
    public class func headingAvailable() -> Bool { false }
    public func requestWhenInUseAuthorization() {}
    public func requestLocation() {}
    public func startUpdatingHeading() {}
    public func stopUpdatingHeading() {}
    public func startUpdatingLocation() {}
    public func stopUpdatingLocation() {}
}
