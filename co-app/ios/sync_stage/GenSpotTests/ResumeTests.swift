import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// ResumeTests.swift
//
// Wave 6 (judge A, bug 1; judge B, bug 1 and fixes 3, 8, 9):
//   - A green answer must not outlive its forecast when the app comes back from the background:
//     AppState.appBecameActive() (RootView, every .active) works the answer out again once the
//     forecast is past AppState.forecastMaxAge, and AppState.shown(...) (what Results shows) turns
//     any Lower risk into Warning while Lower risk can't be shown.
//   - "Try the best spot" (AppState.tryBestSpot) moves the generator as a map tap does, then runs
//     the Predict CO path (tested here only where nothing is saved: no model, so no answer).
//   - The Results model caption names the page it opens ("Stays cautious").
// Nothing here reads or writes the user's History, watched spot or settings: the AppState tests use
// the stand-in predictor, the built-in demo house, and never get to a save.

final class ResumeTests: XCTestCase {

    // MARK: helpers

    private func room(_ level: RiskLevel, ppm: Double = 1) -> RoomResult {
        RoomResult(id: UUID(), name: "Bedroom", isBedroom: true, peakPPM: ppm, level: level, reason: "")
    }

    private func answer(_ overall: RiskLevel, rooms: [RiskLevel], zone: [RiskLevel]) -> Prediction {
        Prediction(rooms: rooms.map { room($0) }, overall: overall, headline: "original",
                   nearestOpeningMeters: 8, isPlaceholder: false, openingIntensity: [:],
                   zone: zone.enumerated().map { i, level in
                       ZoneCell(center: CGPoint(x: Double(i), y: 12), level: level)
                   })
    }

    /// A complete 8-hour forecast fetched at `date` (LiveWeather.isComplete).
    private func forecast(at date: Date) -> LiveWeather {
        let hours = (0..<8).map { i in
            WeatherHour(start: date.addingTimeInterval(Double(i * 3600)), windSpeed: 2,
                        windFromDegrees: 200, tempC: 2)
        }
        return LiveWeather(worstCase: Weather(windSpeed: 2, windFromDegrees: 200, outdoorTempC: 2),
                           hours: hours, fetchedAt: date)
    }

    @MainActor
    private func settle(_ a: AppState) async {
        let end = Date().addingTimeInterval(60)
        repeat {
            try? await Task.sleep(nanoseconds: 5_000_000)
        } while a.isPredicting && Date() < end
        XCTAssertFalse(a.isPredicting, "the answer never came back")
    }

    // MARK: what Results shows

    func testLowerRiskIsShownAsWarningOnceLowerRiskCantBeShown() {
        let green = answer(.lower, rooms: [.lower, .lower], zone: [.lower, .cantTell, .higher])
        let shown = AppState.shown(green, lowerAllowed: false, distanceToOutline: 8)
        XCTAssertEqual(shown?.overall, .cantTell)
        XCTAssertFalse(shown?.rooms.contains { $0.level == .lower } ?? true, "no green room")
        XCTAssertFalse(shown?.zone.contains { $0.level == .lower } ?? true, "no green yard square")
        XCTAssertEqual(shown?.zone.map(\.level), [.cantTell, .cantTell, .higher], "red stays red")
        XCTAssertEqual(shown?.headline, SafetyRules.needsForecastHeadline(distanceToOutline: 8))
    }

    func testFreshForecastAndNonGreenAnswersAreShownUnchanged() {
        let green = answer(.lower, rooms: [.lower], zone: [.lower])
        XCTAssertEqual(AppState.shown(green, lowerAllowed: true, distanceToOutline: 8)?.overall, .lower)
        XCTAssertEqual(AppState.shown(green, lowerAllowed: true, distanceToOutline: 8)?.headline, "original")

        let red = answer(.higher, rooms: [.higher, .cantTell], zone: [.higher, .cantTell])
        let shownRed = AppState.shown(red, lowerAllowed: false, distanceToOutline: 2)
        XCTAssertEqual(shownRed?.overall, .higher, "only ever adds caution")
        XCTAssertEqual(shownRed?.headline, "original")
        XCTAssertEqual(shownRed?.rooms.map(\.level), [.higher, .cantTell])

        // A Warning spot with a green room or square in it: those are capped, the headline stays.
        let mixed = answer(.cantTell, rooms: [.lower, .cantTell], zone: [.lower])
        let shownMixed = AppState.shown(mixed, lowerAllowed: false, distanceToOutline: 8)
        XCTAssertEqual(shownMixed?.overall, .cantTell)
        XCTAssertEqual(shownMixed?.headline, "original")
        XCTAssertEqual(shownMixed?.rooms.map(\.level), [.cantTell, .cantTell])
        XCTAssertEqual(shownMixed?.zone.map(\.level), [.cantTell])

        XCTAssertNil(AppState.shown(nil, lowerAllowed: false, distanceToOutline: 8))
    }

    // MARK: the green limit runs on the wall clock

    @MainActor
    func testLowerRiskLimitIsTheForecastAgeByTheClock() {
        let state = AppState(predictor: nil)          // no answers: only the weather gate is used
        let now = Date()
        state.applyForecast(forecast(at: now))
        XCTAssertTrue(state.canShowLowerRisk(at: now))
        XCTAssertTrue(state.canShowLowerRisk(at: now.addingTimeInterval(AppState.forecastMaxAge - 60)))
        // However long the phone slept, the age is now minus the download time: no timer involved.
        XCTAssertFalse(state.canShowLowerRisk(at: now.addingTimeInterval(AppState.forecastMaxAge + 1)))
        XCTAssertFalse(state.canShowLowerRisk(at: now.addingTimeInterval(9 * 3600)))
        XCTAssertNil(state.prediction)
    }

    @MainActor
    func testAnswerStopsBeingCurrentWhenItsForecastGetsTooOld() async {
        let state = AppState(predictor: FakePredictor(delay: 0.001))
        state.generator = GeneratorPlacement(position: CGPoint(x: 0, y: 12), exhaustAngle: .pi / 2)
        state.applyForecast(forecast(at: Date()))
        await settle(state)
        XCTAssertNotNil(state.prediction)
        XCTAssertTrue(state.answerIsCurrent(at: Date()))
        XCTAssertFalse(state.answerIsCurrent(at: Date().addingTimeInterval(AppState.forecastMaxAge + 1)),
                       "the answer is stamped with the forecast's age, so resuming late redoes it")

        // Coming back with nothing changed does no work.
        state.appBecameActive()
        XCTAssertFalse(state.isPredicting)
        XCTAssertTrue(state.answerIsCurrent(at: Date()))
    }

    /// The forecast passes forecastMaxAge while the app is "asleep" (before the freshness timer,
    /// which is set 1 s after the limit, fires). Coming back replaces the answer at once.
    @MainActor
    func testComingBackAfterTheLimitReplacesTheAnswerAtOnce() async throws {
        let state = AppState(predictor: FakePredictor(delay: 0.001))
        state.generator = GeneratorPlacement(position: CGPoint(x: 0, y: 12), exhaustAngle: .pi / 2)
        let fetched = Date().addingTimeInterval(-AppState.forecastMaxAge + 1.0)
        state.applyForecast(forecast(at: fetched))
        await settle(state)
        XCTAssertTrue(state.answerIsCurrent(at: Date()))
        let left = fetched.addingTimeInterval(AppState.forecastMaxAge).timeIntervalSinceNow
        try XCTSkipIf(left <= 0, "the answer took too long to work out on this machine")
        try await Task.sleep(nanoseconds: UInt64((left + 0.3) * 1_000_000_000))
        XCTAssertFalse(state.canShowLowerRisk)

        state.appBecameActive()
        XCTAssertTrue(state.isPredicting || state.answerIsCurrent(at: Date()),
                      "worked out again (or already, by the timer)")
        XCTAssertNotEqual(state.shownPrediction?.overall, .lower)
        XCTAssertFalse(state.prediction?.zone.contains { $0.level == .lower } ?? false)
        await settle(state)
        XCTAssertTrue(state.answerIsCurrent(at: Date()))
        XCTAssertNotEqual(state.prediction?.overall, .lower)
    }

    // MARK: "Try the best spot"

    func testBestSpotPlacementPointsTheExhaustAwayLikeAMapTap() {
        let house = HouseModel.demo
        let from = GeneratorPlacement(position: CGPoint(x: 0, y: 9), exhaustAngle: 0)
        let spot = CGPoint(x: -14, y: -12)
        let moved = AppState.placement(movedTo: spot, from: from, house: house)
        XCTAssertEqual(moved.position, spot)
        XCTAssertEqual(moved.exhaustAngle, house.awayExhaustAngle(at: spot))
        XCTAssertEqual(moved.positionUncertaintyMeters, from.positionUncertaintyMeters)
    }

    /// Without the model there is no answer, so nothing is saved or watched; the generator still
    /// moves exactly as placement(...) says. (With the model, tryBestSpot runs runPrediction and
    /// recordPrediction, the same calls as Predict CO; not run here so no History is written.)
    @MainActor
    func testTryBestSpotWithoutAnAnswerMovesButSavesNothing() {
        let state = AppState(predictor: nil)
        let before = state.history.records.count
        let watched = state.watchedSpot
        let spot = CGPoint(x: -14, y: -12)
        let expected = AppState.placement(movedTo: spot, from: state.generator, house: state.house)
        state.tryBestSpot(spot)
        if SharedWalls.isBlocked(spot, house: state.house) { return }   // a saved scan with a shared wall
        XCTAssertEqual(state.generator.position, spot)
        XCTAssertEqual(state.generator.exhaustAngle, expected.exhaustAngle)
        XCTAssertEqual(state.generator.positionUncertaintyMeters, 0)
        XCTAssertTrue(state.generatorPlaced)
        XCTAssertNil(state.prediction)
        XCTAssertEqual(state.history.records.count, before)
        XCTAssertEqual(state.watchedSpot?.generatorX, watched?.generatorX)
    }

    // MARK: shared names and shown words

    @MainActor
    func testScanFlagAndSafetyPage() {
        let state = AppState(predictor: nil)
        XCTAssertFalse(state.isScanningRoom, "the tab bar shows unless a scan is running")
        state.openSafety()
        XCTAssertEqual(state.step, .safety)
    }

    func testModelCaptionNamesThePageItOpens() {
        XCTAssertEqual(ResultsView.modelCaption(version: "3.0"),
                       "MODEL 3.0 · SIMULATION TESTS · 12 NIST PLANS · SEE HOW IT STAYS CAUTIOUS")
        XCTAssertEqual(ResultsView.modelCaption(version: nil),
                       "MODEL · SIMULATION TESTS · 12 NIST PLANS · SEE HOW IT STAYS CAUTIOUS")
        XCTAssertFalse(ResultsView.modelCaption(version: "3.0").lowercased().contains("safe"))
    }
}
