import Foundation
import UserNotifications

// MARK: - Phone alert when an hourly check turns red
//
// After each hourly check (AppState.startHourlyCheck), Heme looks at the hours it just worked out
// for the watched spot. If this hour, or an hour that hasn't happened yet, is predicted High risk
// (RiskLevel.higher), it sends ONE local notification naming the first red hour. Each spot + hour
// alerts at most once (UserDefaults). No alert for the demo house or placeholder records, and none
// for Warning or Lower risk. An hour that later turns non-red never sends an "all clear".
//
// Where it runs (be honest about this on screen, see `limitsText`): the hourly check only runs while
// Heme is open on the screen (GenSpotApp starts it when the app becomes active and stops it when it
// goes to the background or the screen locks). There is no BGTaskScheduler and no background mode,
// so nothing is checked, and no alert is sent, while Heme is closed or in the background.
//
// Local notifications need no Info.plist key. Uses the default interruption level: `.timeSensitive`
// would need the Time Sensitive Notifications capability (an entitlement), which Heme doesn't have.

enum RedAlertNotifier {
    /// UserDefaults: true once Heme has asked for notification permission (asked once, never again).
    static let askedPermissionKey = "heme.redAlert.askedPermission"
    /// UserDefaults: [dedupe key: hour start (seconds since 1970)] of hours already alerted.
    static let sentKey = "heme.redAlert.sent"
    /// Alerted hours older than this are forgotten (they're over; the list stays small).
    static let keepSentFor: TimeInterval = 48 * 3600
    /// The hourly check works out hours up to 24 h ahead (HourlyCheck.window). One extra hour of
    /// slack for the partly-gone current hour.
    static let forecastWindow: TimeInterval = 25 * 3600

    static let title = "High risk predicted"

    /// For the Safety screen: what these alerts can and can't do. Matches how the hourly check
    /// really runs today (only while Heme is open on the screen).
    static let limitsText = "Heme checks your generator spot only while Heme is open on your screen: when you open it and at the top of each hour after that. When Heme is closed, in the background or your phone is locked, it doesn't check and can't alert you. Alerts need notifications turned on for Heme in Settings. Alerts are predictions, and Heme is not a CO alarm: keep a working CO alarm on every floor."

    // MARK: Pure rules (tested in RedAlertTests)

    /// A short, stable name for the spot: generator position (cm), exhaust direction, type, size,
    /// year built, demo flag and the number of rooms in the saved plan. The save time doesn't count,
    /// so tapping Predict CO again at the same spot doesn't alert again for the same hour.
    static func spotKey(for spot: WatchedSpot) -> String {
        let rooms = spot.house?.rooms.count ?? -1
        return "\(whole(spot.generatorX * 100)),\(whole(spot.generatorY * 100)),"
            + "\(whole(spot.exhaustAngle * 1000))|\(spot.generatorType)|\(spot.generatorSize ?? "")|"
            + "\(spot.yearBuilt)|\(spot.usingDemoHouse ? 1 : 0)|\(rooms)"
    }

    /// The key that says "this spot already alerted for the hour starting at `hourStart`".
    static func dedupeKey(spotKey: String, hourStart: Date) -> String {
        "\(spotKey)@\(whole(hourStart.timeIntervalSince1970))"
    }

    /// The start of each hour that should be in a new alert, earliest first. An hour counts when it
    /// is an hourly record, not from the placeholder formula, not the demo house, predicted High risk,
    /// not over yet (this hour or later), inside the forecast window, and not already alerted.
    static func redHoursToAlert(records: [PredictionRecord], now: Date,
                                alreadyAlerted: Set<String>, spotKey: String) -> [Date] {
        let horizon = now.addingTimeInterval(forecastWindow)
        var hours = Set<Date>()
        for r in records {
            guard r.isHourly, !r.isPlaceholder, !r.usingDemoHouse, r.overallLevel == .higher else { continue }
            let start = PredictionHistory.clockHour(r.date)
            guard start.addingTimeInterval(3600) > now, start <= horizon else { continue }
            guard !alreadyAlerted.contains(dedupeKey(spotKey: spotKey, hourStart: start)) else { continue }
            hours.insert(start)
        }
        return hours.sorted()
    }

    /// The alert's text. Never says "safe" (Heme never calls anything safe).
    static func body(firstRedHour: Date, redHourCount: Int, now: Date) -> String {
        let when: String
        if firstRedHour <= now {
            when = "this hour"
        } else {
            let hour = firstRedHour.formatted(.dateTime.hour())
            when = redHourCount > 1 ? "from around \(hour)" : "around \(hour)"
        }
        return "Heme predicts high CO from your generator spot \(when). Move it farther from the house or don't run it. If a CO alarm sounds, get everyone outside and call 911."
    }

    /// Already-alerted hours, without the ones older than `keepSentFor`.
    static func pruned(_ sent: [String: Double], now: Date) -> [String: Double] {
        let oldest = now.addingTimeInterval(-keepSentFor).timeIntervalSince1970
        return sent.filter { $0.value >= oldest }
    }

    // MARK: Talking to iOS

    /// Asks for notification permission once (after the first check of the user's own spot, never
    /// at launch and never for the demo house). If the user already answered, or Heme already asked,
    /// it does nothing.
    static func requestPermissionIfNeeded() async {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: askedPermissionKey) else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        // Mark it first, so two calls close together can't both ask.
        defaults.set(true, forKey: askedPermissionKey)
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// Called at the end of each hourly check with the records it just worked out. Sends one alert
    /// if a new red hour is coming (see redHoursToAlert). Does nothing if notifications are off.
    /// Hours are marked as alerted only once iOS has taken the notification.
    static func alertIfNeeded(fresh: [PredictionRecord], spot: WatchedSpot, now: Date = Date()) async {
        guard !spot.usingDemoHouse else { return }
        let defaults = UserDefaults.standard
        var sent = pruned(defaults.dictionary(forKey: sentKey) as? [String: Double] ?? [:], now: now)
        let key = spotKey(for: spot)
        let hours = redHoursToAlert(records: fresh, now: now, alreadyAlerted: Set(sent.keys), spotKey: key)
        guard let first = hours.first else {
            defaults.set(sent, forKey: sentKey)        // keep the pruned list
            return
        }

        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard isAllowed(settings.authorizationStatus) else { return }   // denied or never asked: nothing

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body(firstRedHour: first, redHourCount: hours.count, now: now)
        content.sound = .default
        content.threadIdentifier = "heme.redAlert"
        let request = UNNotificationRequest(identifier: "heme.redAlert." + dedupeKey(spotKey: key, hourStart: first),
                                            content: content, trigger: nil)   // nil trigger: deliver now
        do {
            try await center.add(request)
        } catch {
            return
        }
        for hour in hours {
            sent[dedupeKey(spotKey: key, hourStart: hour)] = hour.timeIntervalSince1970
        }
        defaults.set(sent, forKey: sentKey)
    }

    private static func isAllowed(_ status: UNAuthorizationStatus) -> Bool {
        switch status {
        case .authorized, .provisional, .ephemeral: return true
        case .denied, .notDetermined: return false
        @unknown default: return false
        }
    }

    /// A whole number for a key; 0 for a value that isn't a real number (never traps).
    private static func whole(_ value: Double) -> Int {
        guard value.isFinite, abs(value) < 1e15 else { return 0 }
        return Int(value.rounded())
    }
}

/// Shows Heme's alerts as a banner even while Heme is open (iOS hides them otherwise).
/// GenSpotApp sets it as the notification center's delegate at launch.
final class RedAlertPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = RedAlertPresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }
}
