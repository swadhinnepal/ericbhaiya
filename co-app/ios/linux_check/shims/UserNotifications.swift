// LINUX SHIM (not app code): UserNotifications surface used by RedAlertNotifier.swift.
import Foundation

public enum UNAuthorizationStatus: Int, Sendable { case notDetermined, denied, authorized, provisional, ephemeral }
public struct UNAuthorizationOptions: OptionSet, Sendable {
    public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let badge = Self(rawValue: 1), sound = Self(rawValue: 2), alert = Self(rawValue: 4)
}
public struct UNNotificationPresentationOptions: OptionSet, Sendable {
    public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let badge = Self(rawValue: 1), sound = Self(rawValue: 2), alert = Self(rawValue: 4),
                       list = Self(rawValue: 8), banner = Self(rawValue: 16)
}
open class UNNotificationSettings: NSObject { public var authorizationStatus: UNAuthorizationStatus = .notDetermined }
open class UNNotificationSound: NSObject { public static let `default` = UNNotificationSound() }
open class UNNotificationContent: NSObject {
    public var title = "", subtitle = "", body = "", threadIdentifier = ""
    public var sound: UNNotificationSound?
    public var userInfo: [AnyHashable: Any] = [:]
}
open class UNMutableNotificationContent: UNNotificationContent {}
open class UNNotificationTrigger: NSObject { public var repeats: Bool = false }
open class UNTimeIntervalNotificationTrigger: UNNotificationTrigger {
    public let timeInterval: TimeInterval
    public init(timeInterval: TimeInterval, repeats: Bool) { self.timeInterval = timeInterval; super.init(); self.repeats = repeats }
    public func nextTriggerDate() -> Date? { Date(timeIntervalSinceNow: timeInterval) }
}
open class UNCalendarNotificationTrigger: UNNotificationTrigger {
    public let dateComponents: DateComponents
    public init(dateMatching: DateComponents, repeats: Bool) { dateComponents = dateMatching; super.init(); self.repeats = repeats }
    public func nextTriggerDate() -> Date? { nil }
}
open class UNNotificationRequest: NSObject {
    public let identifier: String; public let content: UNNotificationContent; public let trigger: UNNotificationTrigger?
    public init(identifier: String, content: UNNotificationContent, trigger: UNNotificationTrigger?) {
        self.identifier = identifier; self.content = content; self.trigger = trigger
    }
}
open class UNNotification: NSObject { public var request: UNNotificationRequest? }
public protocol UNUserNotificationCenterDelegate: AnyObject {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void)
}
public extension UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {}
}
open class UNUserNotificationCenter: NSObject {
    nonisolated(unsafe) static let shared = UNUserNotificationCenter()
    public class func current() -> UNUserNotificationCenter { shared }
    public weak var delegate: UNUserNotificationCenterDelegate?
    public func notificationSettings() async -> UNNotificationSettings { UNNotificationSettings() }
    public func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool { false }
    public func add(_ request: UNNotificationRequest) async throws {}
    public func removePendingNotificationRequests(withIdentifiers ids: [String]) {}
    public func removeAllPendingNotificationRequests() {}
    public func pendingNotificationRequests() async -> [UNNotificationRequest] { [] }
    public func deliveredNotifications() async -> [UNNotification] { [] }
    public func removeAllDeliveredNotifications() {}
    public func removeDeliveredNotifications(withIdentifiers ids: [String]) {}
}
