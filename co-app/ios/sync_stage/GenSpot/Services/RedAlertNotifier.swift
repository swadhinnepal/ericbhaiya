import Foundation
import UserNotifications

// MARK: - Phone alert when an hourly check turns red
//
// After each hourly check (AppState.startHourlyCheck), Heme looks at the hours it just worked out
// for the watched spot. Two kinds of alert, both only for High risk (RiskLevel.higher), never for
// Warning or Lower risk, never for the demo house or placeholder records:
//
//  1. Right away: if this hour, or an hour that hasn't happened yet, is predicted High risk, ONE local
//     notification naming the first red hour. Each spot + hour alerts at most once (UserDefaults).
//  2. Scheduled: for each coming forecast hour within 8 hours that is High risk, one notification
//     timed for the START of that hour (id = "heme.redAlert.scheduled." + dedupe key, so scheduling it
//     again just replaces it). iOS delivers these even if Heme is closed. They say "Earlier forecast",
//     because they come from the check that scheduled them and are not updated until Heme checks again.
//     Every new check removes this spot's scheduled alerts for hours that are no longer High risk (that
//     is NOT an "all clear": no message is sent, the stale alert just goes away), and any scheduled
//     alert for a different spot. GenSpotApp also removes them when the watched spot changes or is cleared.
//
// Where it runs (be honest about this on screen, see `limitsText`): the hourly CHECK only runs while
// Heme is open on the screen (GenSpotApp starts it when the app becomes active and stops it when it
// goes to the background or the screen locks). There is no BGTaskScheduler and no background mode, so
// nothing new is checked while Heme is closed; only the alerts already scheduled from the last check
// can go off.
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
    /// Scheduled alerts go only this far ahead: the same 8 forecast hours the main screen trusts.
    static let scheduleAhead: TimeInterval = 8 * 3600
    /// Every Heme notification id starts with this.
    static let idPrefix = "heme.redAlert."
    /// Scheduled (timed) alerts' ids start with this, then the dedupe key.
    static let scheduledPrefix = "heme.redAlert.scheduled."

    static let title = "High risk predicted"
    /// The title of a scheduled alert (it goes off later, from an earlier forecast).
    static let scheduledTitle = "High risk forecast"

    /// For the Safety screen: what these alerts can and can't do. Matches how the hourly check
    /// really runs today (only while Heme is open on the screen) and what scheduled alerts do.
    static let limitsText = "Heme checks your generator spot only while Heme is open on your screen: when you open it and at the top of each hour after that. When Heme is closed, in the background or your phone is locked, it doesn't check. High risk hours found in the last check, up to 8 hours ahead, are set as alerts that still go off if Heme is closed, but they come from that earlier forecast and aren't updated until Heme checks again. Alerts need notifications turned on for Heme in Settings. Alerts are predictions, and Heme is not a CO alarm: keep a working CO alarm on every floor."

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
            guard r.isHourly, !r.isPlaceholder, !r.usingDemoHouse, r.displayLevel(now: now) == .higher else { continue }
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

    // MARK: Scheduled alerts: pure rules (tested in RedAlertTests)

    /// The id of the scheduled alert for one spot and hour.
    static func scheduledID(spotKey: String, hourStart: Date) -> String {
        scheduledPrefix + dedupeKey(spotKey: spotKey, hourStart: hourStart)
    }

    /// The spot key and hour start inside a scheduled alert's id; nil for any other id.
    static func parseScheduledID(_ id: String) -> (spotKey: String, hourStart: Date)? {
        guard id.hasPrefix(scheduledPrefix) else { return nil }
        let rest = id.dropFirst(scheduledPrefix.count)
        guard let at = rest.lastIndex(of: "@"),
              let seconds = Double(rest[rest.index(after: at)...]) else { return nil }
        return (spotKey: String(rest[..<at]), hourStart: Date(timeIntervalSince1970: seconds))
    }

    /// The start of each hour to schedule an alert for, earliest first: an hourly FORECAST record,
    /// not the placeholder formula, not the demo house, predicted High risk, whose hour starts after
    /// `now` (at least 1 s later; this hour is the right-away alert's job) and at most 8 hours later.
    static func hoursToSchedule(records: [PredictionRecord], now: Date) -> [Date] {
        let horizon = now.addingTimeInterval(scheduleAhead)
        var hours = Set<Date>()
        for r in records {
            guard r.isHourly, r.isForecastHour, !r.isPlaceholder, !r.usingDemoHouse,
                  r.displayLevel(now: now) == .higher else { continue }
            let start = PredictionHistory.clockHour(r.date)
            guard start.timeIntervalSince(now) >= 1, start <= horizon else { continue }
            hours.insert(start)
        }
        return hours.sorted()
    }

    /// Pending scheduled alerts to remove after a check of the spot `spotKey`: every one for another
    /// spot, and this spot's ones whose hour the fresh check worked out again and found NOT High
    /// risk (or no longer schedulable). Hours the fresh check didn't work out are kept: they still
    /// say "Earlier forecast". Ids that aren't scheduled alerts are never touched.
    static func staleScheduledIDs(pending: [String], fresh: [PredictionRecord],
                                  spotKey: String, now: Date) -> [String] {
        let stillRed = Set(hoursToSchedule(records: fresh, now: now))
        let checked = Set(fresh.filter { $0.isHourly }.map { PredictionHistory.clockHour($0.date) })
        return pending.filter { id in
            guard let parsed = parseScheduledID(id) else { return false }
            if parsed.spotKey != spotKey { return true }
            return checked.contains(parsed.hourStart) && !stillRed.contains(parsed.hourStart)
        }
    }

    /// Pending scheduled alerts that aren't for the spot `keepSpotKey` (nil = remove them all).
    static func scheduledIDs(in pending: [String], notFor keepSpotKey: String?) -> [String] {
        pending.filter { id in
            guard let parsed = parseScheduledID(id) else { return false }
            return parsed.spotKey != keepSpotKey
        }
    }

    /// A scheduled alert's text, e.g. "Earlier forecast: high CO from your generator spot around
    /// 3 PM. ...". Says it is from an earlier forecast; never says "safe".
    static func scheduledBody(hourStart: Date) -> String {
        let hour = hourStart.formatted(.dateTime.hour())
        return "Earlier forecast: high CO from your generator spot around \(hour). Move it farther from the house or don't run it. If a CO alarm sounds, get everyone outside and call 911."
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
    /// now if a new red hour is coming (see redHoursToAlert), then brings the scheduled alerts up to
    /// date (see updateScheduled). Sends nothing if notifications are off. `fresh` is
    /// HourlyCheck.HourResults.forAlerts: the saved records plus red ones that couldn't be saved,
    /// so a red hour alerts even when a room's estimate is unknown (NaN).
    static func alertIfNeeded(fresh: [PredictionRecord], spot: WatchedSpot, now: Date = Date()) async {
        guard !spot.usingDemoHouse else {
            await removeScheduled(except: nil)        // the demo house never alerts
            return
        }
        await sendNowIfNeeded(fresh: fresh, spot: spot, now: now)
        await updateScheduled(fresh: fresh, spot: spot, now: now)
    }

    /// The right-away alert. Hours are marked as alerted only once iOS has taken the notification.
    private static func sendNowIfNeeded(fresh: [PredictionRecord], spot: WatchedSpot, now: Date) async {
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
        let request = UNNotificationRequest(identifier: idPrefix + dedupeKey(spotKey: key, hourStart: first),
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

    /// The scheduled alerts: removes stale ones (staleScheduledIDs), then schedules one at the start
    /// of each red forecast hour within 8 hours (hoursToSchedule). Scheduling an hour again replaces
    /// its pending alert (same id), so an hour never has two.
    private static func updateScheduled(fresh: [PredictionRecord], spot: WatchedSpot, now: Date) async {
        let center = UNUserNotificationCenter.current()
        let key = spotKey(for: spot)
        let pending = await center.pendingNotificationRequests().map { $0.identifier }
        let stale = staleScheduledIDs(pending: pending, fresh: fresh, spotKey: key, now: now)
        if !stale.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }

        let hours = hoursToSchedule(records: fresh, now: now)
        guard !hours.isEmpty else { return }
        let settings = await center.notificationSettings()
        guard isAllowed(settings.authorizationStatus) else { return }

        for hour in hours {
            let wait = hour.timeIntervalSince(Date())    // measured now, just before handing it to iOS
            guard wait.isFinite, wait >= 1 else { continue }
            let content = UNMutableNotificationContent()
            content.title = scheduledTitle
            content.body = scheduledBody(hourStart: hour)
            content.sound = .default
            content.threadIdentifier = "heme.redAlert"
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)
            let request = UNNotificationRequest(identifier: scheduledID(spotKey: key, hourStart: hour),
                                                content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    /// Removes the pending scheduled alerts that aren't for `spot` (all of them when `spot` is nil
    /// or the demo house). GenSpotApp calls it when the watched spot changes or is cleared.
    static func removeScheduled(except spot: WatchedSpot?) async {
        let keep: String? = spot.flatMap { $0.usingDemoHouse ? nil : RedAlertNotifier.spotKey(for: $0) }
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map { $0.identifier }
        let gone = scheduledIDs(in: pending, notFor: keep)
        if !gone.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: gone)
        }
    }

    /// For "Delete all my data": removes every pending (scheduled) and delivered Heme alert and
    /// forgets which hours were alerted. Heme sends no other notifications, so this clears them all.
    /// The "already asked for permission" flag stays (iOS keeps the user's answer anyway).
    static func removeAllScheduledAndSent() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        UserDefaults.standard.removeObject(forKey: sentKey)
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
