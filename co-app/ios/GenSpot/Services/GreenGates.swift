import Foundation
import CoreGraphics

/// Caution-only gates on "Lower risk" (green). Each one can only turn an answer that would have
/// been green (the spot, its rooms, or a yard-map square) into "Warning" (yellow), with a short
/// reason. None of them touches "High risk" (red), the 9 ppm line, m9, the model or the gates that
/// were there before (range policy, openings, live forecast, demo house).
///
/// Why: an outside review found places where Heme could show green although no test supports it.
///   1. Houses unlike the tested ones: the held-out test gave no green at all on the test house
///      with a basement (a floor at -2.9 m) or on the one with 15 rooms, so green is untested
///      there, even though the model's feature ranges accept them. The other tested houses had
///      at most 13 rooms.
///   2. Wind direction: north is only trusted to some degrees either way, and the National
///      Weather Service gives directions in 22.5 degree steps (so +-11.25 degrees), while the test
///      used exact directions. A spot (or square) is green only if it stays green with the wind
///      turned through that whole band.
///   3. A forecast hour with wind but no direction: that hour can't support green at all; it is
///      treated like unknown north (the worst of 8 directions, never green).
///   4. Attached garage: exhaust into a garage is the biggest blind spot, and the 20 ft outline
///      must include the garage, so the user has to answer the question, and a "Yes" needs the
///      garage in the plan.
///   5. The home questions and the scan itself (judge review, Dec 17): a scan that looks broken,
///      a plan that may be missing a floor or a bedroom (rooms and floors are added one by one
///      with Add a room), a basement the
///      scan can't show (its lowest floor is always put at 0 m), and windows and doors that start
///      closed unless the user marks them open. Each needs a clear answer before green.
///   6. Indoor temperature (judge round 4): with none entered, the model gets the middle of the
///      range training drew it from, so a green answer must also be green at both ends of that
///      range (an end at 9 ppm or more makes it High risk). Only green candidates are re-run.
/// houseBlock names the first reason, in this order: broken scan, whole home, basement (the
/// question, then a room marked Basement), garage, windows and doors, then the tested-house gate
/// (more than 13 rooms). Then 3 and 2 (the weather). They come after the older gates (openings and
/// range policy in CoreMLPredictor, then the demo house and the live forecast in AppState).
enum GreenGates {

    // MARK: 5a. A scan that looks broken

    /// Less floor than this (all rooms together, m2) is not a whole home: a scan that stopped early,
    /// or the one-room placeholder ScanConverter makes when nothing usable was found (16 m2).
    /// The smallest test house had 33.7 m2; the demo house has 144 m2.
    static let minTotalFloorM2 = 20.0
    /// More floor than this (m2) is not a house: a scan gone wrong. The biggest test house had 467 m2.
    static let maxTotalFloorM2 = 1_000.0
    /// A room smaller than this (m2) is a scan error. ScanConverter keeps no room under 1 m2; the
    /// smallest test-house room was 2.2 m2.
    static let minRoomM2 = 0.5
    /// A room bigger than this (m2) is a scan error. The biggest test-house room was 194 m2.
    static let maxRoomM2 = 250.0
    /// Ceiling heights outside this range (m) are scan errors. ScanConverter keeps 2 to 5 m; test
    /// houses were 2.2 to 2.9 m (4.8 m for two floors taken as one room).
    static let minCeilingM = 1.8
    static let maxCeilingM = 5.0
    /// Two rooms on the same floor (floor heights less than 1 m apart) that share at least this
    /// much of the bigger one's area are the same room scanned twice.
    static let duplicateOverlapShare = 0.8

    static let brokenNoRooms = "no rooms"
    static let brokenRoomSize = "a room with a size that can't be right"
    static let brokenCeiling = "a ceiling height that can't be right"
    static let brokenTooLittleFloor = "less than about 215 sq ft of floor"
    static let brokenTooMuchFloor = "more than about 10,800 sq ft of floor"
    static let brokenNoOutsideWall = "no outside wall"
    static let brokenNoOutsideOpening = "no window or door that leads outside"
    static let brokenDuplicateRooms = "two rooms on top of each other"
    /// A wall, room, opening or garage with numbers no house has (HouseModel.isUsablePlan), or a
    /// plan that had such items taken out when it was read or scanned (HouseModel.droppedBadItems).
    static let brokenBadPlan = "a size or place that can't be right"
    /// Every detail brokenScanDetail can give, for the tests.
    static let brokenScanDetails: [String] = [
        brokenNoRooms, brokenRoomSize, brokenCeiling, brokenTooLittleFloor, brokenTooMuchFloor,
        brokenNoOutsideWall, brokenNoOutsideOpening, brokenDuplicateRooms, brokenBadPlan,
    ]

    static func brokenScanReason(_ detail: String) -> String {
        "The scan looks incomplete or odd (\(detail)). Rescan or fix it in Rooms & openings to get Lower risk."
    }

    /// What looks broken about this plan, or nil. Plain checks on the plan alone, set so the demo
    /// house and the test houses pass (see the numbers above).
    static func brokenScanDetail(house: HouseModel) -> String? {
        // Items with impossible numbers were left out of this plan: it is not the house any more.
        if house.droppedBadItems { return brokenBadPlan }
        let rooms = house.rooms
        guard !rooms.isEmpty else { return brokenNoRooms }
        var total = 0.0
        var areas: [Double] = []
        for r in rooms {
            let w = Double(r.size.width)
            let h = Double(r.size.height)
            let area = w * h
            guard w.isFinite, h.isFinite, w > 0, h > 0,
                  Double(r.center.x).isFinite, Double(r.center.y).isFinite,
                  area >= minRoomM2, area <= maxRoomM2 else { return brokenRoomSize }
            guard r.ceilingHeight.isFinite, r.ceilingHeight >= minCeilingM,
                  r.ceilingHeight <= maxCeilingM else { return brokenCeiling }
            total += area
            areas.append(area)
        }
        if total < minTotalFloorM2 { return brokenTooLittleFloor }
        if total > maxTotalFloorM2 { return brokenTooMuchFloor }
        if !house.walls.contains(where: { $0.facesOutside }) { return brokenNoOutsideWall }
        if house.outsideOpenings.isEmpty { return brokenNoOutsideOpening }
        for i in rooms.indices {
            for j in rooms.indices where j > i {
                let a = rooms[i]
                let b = rooms[j]
                // Rooms on different floors may sit on top of each other; a bad floor height is
                // the basement gate's business, not this one's.
                guard a.floorZ.isFinite, b.floorZ.isFinite, abs(a.floorZ - b.floorZ) < 1.0 else { continue }
                let overlap = a.rect.intersection(b.rect)
                guard !overlap.isNull, !overlap.isEmpty else { continue }
                let shared = Double(overlap.width * overlap.height)
                if shared >= duplicateOverlapShare * max(areas[i], areas[j]) { return brokenDuplicateRooms }
            }
        }
        // Last, so the plainer details above win: any wall, opening or garage with numbers no
        // house has, or a plan spread wider than HouseModel.maxPlanSpanM.
        if !house.isUsablePlan { return brokenBadPlan }
        return nil
    }

    /// The broken-scan reason for this plan, or nil.
    static func brokenScanBlock(house: HouseModel) -> String? {
        brokenScanDetail(house: house).map { GreenGates.brokenScanReason($0) }
    }

    // MARK: 5b. Whole home in the plan

    static let wholeHomeUnansweredReason = "Answer \"Whole home in the plan?\" (Place screen or Check the openings) to get Lower risk."
    static let wholeHomeNoReason = "Part of your home isn't in the plan, so Heme can't rate every room. Scan again and tap Add a room for each missing room and floor to get Lower risk."
    static let wholeHomeNotSureReason = "Check Rooms & openings: if every floor and every room where someone sleeps is there, answer Yes to get Lower risk. If not, scan again and tap Add a room."

    /// nil only for Yes (every floor and every room where someone sleeps is in the plan).
    static func wholeHomeBlock(house: HouseModel) -> String? {
        switch house.wholeHomeInPlan {
        case .none: return wholeHomeUnansweredReason
        case .some(.yes): return nil
        case .some(.no): return wholeHomeNoReason
        case .some(.notSure): return wholeHomeNotSureReason
        }
    }

    // MARK: 5c. Basement

    static let basementUnansweredReason = "Answer the basement question to get Lower risk."

    /// nil only for No with no room marked Basement in Rooms. Yes, or a room below the ground
    /// (gate 1's floor check), is basementReason.
    static func basementBlock(house: HouseModel) -> String? {
        switch house.hasBasement {
        case .none: return basementUnansweredReason
        case .some(true): return basementReason
        case .some(false): break
        }
        if house.rooms.contains(where: { !$0.floorZ.isFinite || $0.floorZ < basementFloorZ }) {
            return basementReason
        }
        return nil
    }

    // MARK: 5d. Windows and doors as marked

    static let openingsUnansweredReason = "Confirm which windows and doors will be open while it runs to get Lower risk."
    static let openingsNoReason = "Mark which windows and doors will be open in Rooms & openings, then confirm them to get Lower risk."
    static let openingsChangedReason = "The open windows and doors changed. Confirm them again to get Lower risk."

    /// nil only when the user confirmed the open and closed windows and doors as marked, and the
    /// ones marked open are still the ones they confirmed (HouseModel.openingsMarksConfirmed).
    static func openingsBlock(house: HouseModel) -> String? {
        switch house.openingsAsMarked {
        case .none: return openingsUnansweredReason
        case .some(false): return openingsNoReason
        case .some(true): return house.openingsMarksConfirmed ? nil : openingsChangedReason
        }
    }

    /// True while a home question (garage, whole home, basement) has no answer yet, or the windows
    /// and doors marked open aren't the ones confirmed. The Place screen shows the questions then
    /// (HomeQuestionsGroup). Answers that block (No, Not sure, Yes to a basement) are named in the
    /// Warning reason instead.
    static func homeQuestionsOpen(house: HouseModel) -> Bool {
        (house.attachedGarage == nil && house.garageRects.isEmpty)
            || house.wholeHomeInPlan == nil
            || house.hasBasement == nil
            || !house.openingsMarksConfirmed
    }

    // MARK: 1. Houses outside the tested ones

    /// A room whose floor is lower than this (metres from the ground) counts as a basement.
    static let basementFloorZ = -0.5
    /// The most rooms (house.rooms.count, the model's f_house_n_rooms) of any tested house that got
    /// Lower-risk answers. The one 15-room house (DH-B_(2)) got none when it was held out.
    static let maxTestedRooms = 13

    static let basementReason = "Heme's tests had no Lower-risk answers for homes with a basement, so it shows Warning here."
    static let manyRoomsReason = "Heme's tests had no Lower-risk answers for homes with more than 13 rooms, so it shows Warning here."

    /// The reason green is untested for this house, or nil. The room count is the one the model
    /// gets (f_house_n_rooms = house.rooms.count in RoomFeatures), and the floor is the one it gets
    /// (f_room_floor_z_m = room.floorZ). A floor that isn't a real number counts as a basement.
    static func blocksForUntestedHouse(house: HouseModel) -> String? {
        if house.rooms.contains(where: { !$0.floorZ.isFinite || $0.floorZ < basementFloorZ }) {
            return basementReason
        }
        if house.rooms.count > maxTestedRooms { return manyRoomsReason }
        return nil
    }

    /// The reason this home can never get Lower risk whatever the user does: a basement (answer Yes,
    /// or a room floor below basementFloorZ or not a real number) or more than maxTestedRooms rooms.
    /// nil otherwise. Unanswered questions, a broken scan, the garage, unconfirmed openings and
    /// shared walls are not in here: the user can fix those. Pure, no model.
    static func structuralNoGreenReason(house: HouseModel) -> String? {
        if house.hasBasement == true || blocksForUntestedHouse(house: house) == basementReason {
            return basementReason
        }
        if house.rooms.count > maxTestedRooms { return manyRoomsReason }
        return nil
    }

    /// The Warning headline for a home that can never get Lower risk: warningLead, the structural
    /// reason, then what Heme can still do (SafetyRules.adviceForNoGreenHome). Only the headline
    /// changes: levels, rooms, zone, ppm and greenGateReason stay exactly as they were, and High
    /// risk answers are untouched. Left alone: a stand-in or "didn't run" answer, and a headline that
    /// tells the user to mark or confirm windows and doors (they change the High risk estimate too,
    /// so that step still matters), or that is about a spot past a shared wall. Any shared-wall note
    /// already on the headline is kept. Called last in PredictionWorkflow.finalAnswer/hourlyAnswer.
    static func withNoGreenHomeEnding(_ p: Prediction, house: HouseModel?,
                                      distanceToOutline d: Double) -> Prediction {
        guard let house = house, let reason = structuralNoGreenReason(house: house),
              p.overall == .cantTell, !p.didNotRun, !p.isPlaceholder else { return p }
        // Only the dead-end ending is replaced; a Warning that says something else is kept.
        guard p.headline.contains(SafetyRules.noLowerSpotStep) else { return p }
        let keepsAsIs = [SafetyRules.confirmOpeningsReason, openingsUnansweredReason, openingsNoReason,
                         openingsChangedReason, sharedWallSpotReason, "marked as leading outside"]
        if keepsAsIs.contains(where: { p.headline.contains($0) }) { return p }
        var headline = "\(SafetyRules.warningLead) \(reason) \(SafetyRules.adviceForNoGreenHome(distanceToOutline: d))"
        if p.headline.contains(sharedWallNote) { headline += " " + sharedWallNote }
        return p.withHeadline(headline)
    }

    // MARK: 4. Attached garage

    static let garageUnansweredReason = "Answer the attached-garage question (Place screen or Check the openings) to get Lower risk."
    static let garageNotInPlanReason = "You said there is an attached garage, but it isn't in the plan. Add it in Rooms & openings (the 20 ft distance must include it) to get Lower risk."

    /// nil when the garage question doesn't stop green: a garage drawn in the plan (that answers
    /// the question too), or the answer No. Otherwise the reason: not answered yet, or Yes with no
    /// garage in the plan.
    static func garageBlock(house: HouseModel) -> String? {
        if !house.garageRects.isEmpty { return nil }
        switch house.attachedGarage {
        case .none: return garageUnansweredReason
        case .some(true): return garageNotInPlanReason
        case .some(false): return nil
        }
    }

    /// Everything about the house alone (no weather, no model), first reason first: broken scan,
    /// whole home, basement, garage, windows and doors, then the tested-house gate (1). nil = no block.
    static func houseBlock(house: HouseModel) -> String? {
        brokenScanBlock(house: house)
            ?? wholeHomeBlock(house: house)
            ?? basementBlock(house: house)
            ?? garageBlock(house: house)
            ?? openingsBlock(house: house)
            ?? blocksForUntestedHouse(house: house)
    }

    // MARK: 3. Forecast hour with no wind direction

    static let missingDirectionReason = "The forecast gives no wind direction for an hour with wind, so Heme takes the worst of 8 directions and won't show Lower risk."
    /// Added to each room's reason when the spot's own hour had no direction. Neutral on purpose:
    /// the hour may be an observed (past) hour in History, not a forecast one.
    static let missingDirectionNote = "No wind direction was given for this hour, so this is the worst of 8 wind directions."

    /// One forecast hour as the Weather the predictor gets. With wind (above 0 m/s) but no
    /// direction, it keeps `fallbackFrom` (the previous hour's or an example direction) only for
    /// the drawings and is marked windDirectionMissing, so it can never support green. A calm hour
    /// with no direction is not marked.
    static func forecastHourWeather(windSpeed: Double, windFromDegrees: Double?, fallbackFrom: Double,
                                    outdoorTempC: Double, indoorTempC: Double?) -> Weather {
        let speed = windSpeed.isNaN ? windSpeed : max(0, windSpeed)   // NaN stays NaN so it fails the range check
        return Weather(windSpeed: speed,
                       windFromDegrees: windFromDegrees ?? fallbackFrom,
                       outdoorTempC: outdoorTempC,
                       indoorTempC: indoorTempC,
                       windDirectionMissing: windFromDegrees == nil && speed > 0)
    }

    /// Every Weather one forecast hour must be checked with. The lower end of the forecast wind
    /// (`windSpeed`) always comes first, exactly as forecastHourWeather gives it. When the forecast
    /// gave a range ("5 to 10 mph") and its upper end is a real number above the lower one, the same
    /// hour at the upper end is added. The hour's answer is the worst over these (red > Warning >
    /// green), so a range can only take green away, never add it. Every other hour gives one Weather,
    /// so it costs nothing extra. Light wind is not proven to be the worst case for every spot.
    static func forecastHourWeathers(windSpeed: Double, windSpeedHigh: Double?, windFromDegrees: Double?,
                                     fallbackFrom: Double, outdoorTempC: Double,
                                     indoorTempC: Double?) -> [Weather] {
        let low = forecastHourWeather(windSpeed: windSpeed, windFromDegrees: windFromDegrees,
                                      fallbackFrom: fallbackFrom, outdoorTempC: outdoorTempC,
                                      indoorTempC: indoorTempC)
        guard let high = windSpeedHigh, high.isFinite, high > low.windSpeed else { return [low] }
        // With wind but no direction the upper end is marked windDirectionMissing too (gate 3).
        let upper = forecastHourWeather(windSpeed: high, windFromDegrees: windFromDegrees,
                                        fallbackFrom: fallbackFrom, outdoorTempC: outdoorTempC,
                                        indoorTempC: indoorTempC)
        return upper == low ? [low] : [low, upper]
    }

    /// True when this weather can't support green because its direction was made up: a forecast
    /// hour with wind but no direction (AppState.forecastHours sets the flag only then), or a
    /// direction that isn't a real number (NaN or infinite: Weather.safeWindFromDegrees would turn
    /// it into 0, north, a made-up direction). Such an hour is never green, calm or not.
    static func directionIsMissing(_ w: Weather) -> Bool {
        w.windDirectionMissing || !w.windFromDegrees.isFinite
    }

    /// True when any of these hours has no direction (then nothing may be green).
    static func anyDirectionMissing(_ hours: [Weather]) -> Bool {
        hours.contains { directionIsMissing($0) }
    }

    /// The level a spot or square may show for an hour: never green when its direction is missing
    /// or a temperature can't be real (temperatureIsImpossible). High risk and Warning are kept.
    static func level(_ level: RiskLevel, for w: Weather) -> RiskLevel {
        (level == .lower && (directionIsMissing(w) || temperatureIsImpossible(w))) ? .cantTell : level
    }

    // MARK: 3b. A temperature no weather has

    static let impossibleTempReason = "The temperature in the weather data can't be right, so Heme won't show Lower risk."

    /// True when the outdoor temperature, or the indoor one the features use, is not a real number
    /// or is outside Weather.physicalTempRangeC (colder or hotter than any air temperature the WMO
    /// has recorded): a data error, so never green. High risk is still allowed.
    static func temperatureIsImpossible(_ w: Weather) -> Bool {
        !w.temperaturesArePhysical
    }

    /// Each hour as the yard map works it out: an hour with no direction becomes the 8 directions
    /// of NorthSafety (flag cleared, since each now has a real direction); every other hour stays.
    /// Duplicates are dropped, first one kept.
    static func expandingMissingDirections(_ hours: [Weather]) -> [Weather] {
        var out: [Weather] = []
        for h in hours {
            let ws = directionIsMissing(h) ? NorthSafety.sweepWeathers(h) : [h]
            for w in ws where !out.contains(w) { out.append(w) }
        }
        return out
    }

    // MARK: 2. Wind-direction uncertainty

    /// Half of the 22.5 degree steps the National Weather Service gives directions in.
    static let forecastDirectionSlackDeg = 11.25
    /// The band is checked in steps of at most this many degrees.
    static let directionStepDeg = 10.0

    static let windShiftReason = "Lower risk needs the spot to stay low if the wind shifts a little; it doesn't here."

    /// How far off north may be for this house, degrees either way: the measured accuracy (plus the
    /// declination allowance for a magnetic-only reading). North set by hand has no measured
    /// accuracy, so it counts as the most Heme trusts (HouseModel.maxNorthErrorDeg, 30). Never more
    /// than that, and a value that isn't a real number counts as that too.
    static func northErrorDeg(house: HouseModel) -> Double {
        let most = HouseModel.maxNorthErrorDeg
        let measured: Double? = house.northAccuracyDeg.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let error: Double
        switch house.northSource {
        case .trueNorth: error = measured ?? most
        case .magnetic: error = (measured ?? most) + HouseModel.magneticDeclinationAllowanceDeg
        case .manual, .unknown: error = measured ?? most
        }
        return min(max(error, 0), most)
    }

    /// The wind turns (degrees, added to the forecast direction) a green answer must survive:
    /// from -(north accuracy + 11.25) to +(north accuracy + 11.25), in equal steps of at most 10
    /// degrees, with 0 (the forecast direction itself) included. Sorted from the most negative.
    /// A bad accuracy (not a real number, or below 0) counts as the most Heme trusts (30).
    static func directionBand(northAccuracyDeg acc: Double) -> [Double] {
        let a = (acc.isFinite && acc >= 0) ? min(acc, HouseModel.maxNorthErrorDeg) : HouseModel.maxNorthErrorDeg
        let half = a + forecastDirectionSlackDeg
        let n = max(1, Int((half / directionStepDeg).rounded(.up)))
        return (-n...n).map { Double($0) * half / Double(n) }
    }

    /// The turned weathers to check for these hours: every hour with every NON-zero turn of the
    /// band (the turn 0 is each hour itself, which the normal pass already checked). Hours with a
    /// missing direction are left out (they can't be green anyway). The biggest turns come first,
    /// so a square that fails tends to fail early and is not checked again. Duplicates, and
    /// weathers that are one of `hours` already, are dropped.
    static func shiftedWeathers(_ hours: [Weather], northAccuracyDeg acc: Double) -> [Weather] {
        let turns = directionBand(northAccuracyDeg: acc)
            .filter { $0 != 0 }
            .sorted { abs($0) != abs($1) ? abs($0) > abs($1) : $0 < $1 }
        var out: [Weather] = []
        for t in turns {
            for h in hours where !directionIsMissing(h) {
                var w = h
                w.windFromDegrees = HouseModel.normalizedDegrees(h.safeWindFromDegrees + t)
                if !hours.contains(w) && !out.contains(w) { out.append(w) }
            }
        }
        return out
    }

    // MARK: 6. Indoor temperature not entered (judge round 4, gap 9)

    static let indoorTempReason = "Lower risk needs the spot to stay low whether the house is cool or warm inside; it doesn't here. You can set the inside temperature on the Place screen."

    /// The indoor-temperature ends a green answer must also pass for weather `w`: when the user did
    /// not enter an indoor temperature (indoorTempC nil), the features use the middle of
    /// RoomFeatures.indoorTempRange (training drew it evenly from that range), so the same weather
    /// with the indoor temperature at the low end and at the high end. [] when the user entered one
    /// (that one is used, nothing else), when the outdoor temperature isn't a real number (no green
    /// then anyway), or for an hour with no wind direction (never green anyway).
    static func indoorTempEnds(_ w: Weather) -> [Weather] {
        guard w.indoorTempC == nil, w.outdoorTempC.isFinite, !directionIsMissing(w) else { return [] }
        let r = RoomFeatures.indoorTempRange(outdoorC: w.outdoorTempC)
        var out: [Weather] = []
        for t in [r.lo, r.hi] {
            var e = w
            e.indoorTempC = t
            if !out.contains(e) { out.append(e) }
        }
        return out
    }

    /// indoorTempEnds for every hour in `hours`, duplicates dropped (first kept). Like the wind
    /// range's upper end (forecastHourWeathers) this can only take green away, never add it; but
    /// unlike it, only answers that would otherwise be green are worked out again (2 runs per hour).
    static func indoorTempEnds(of hours: [Weather]) -> [Weather] {
        var out: [Weather] = []
        for h in hours {
            for e in indoorTempEnds(h) where !out.contains(e) { out.append(e) }
        }
        return out
    }

    /// What an answer that is green at the middle indoor temperature becomes, given its level at
    /// each end (`ends`): green only if every end is green too; High risk if any end is High risk
    /// (that end predicts 9 ppm or more, so the worst is taken, as with a wind range); otherwise
    /// Warning. Never red from the ends alone unless an end itself is red.
    static func levelAfterIndoorTempEnds(_ ends: [RiskLevel]) -> RiskLevel {
        guard !ends.isEmpty else { return .cantTell }   // no end checked: not green
        if ends.contains(.higher) { return .higher }
        return ends.allSatisfy { $0 == .lower } ? .lower : .cantTell
    }

    // MARK: 7. A spot past a wall shared with a neighbor (townhouses, duplexes)

    /// FEATURE_SPEC.md "Changes in v5", section 5: the neighbor's unit is past a shared wall, and
    /// model 3.0 was never trained or tested with a generator there. Such a spot can't be placed
    /// (AppState refuses it), but one saved or placed before the wall was marked shared can still
    /// be on screen: it is never green.
    static let sharedWallSpotReason = "This spot is on your neighbor's side of a shared wall, where Heme wasn't tested. Put it in front of or behind your home."

    /// The reason a spot can't be green because it is past a shared wall (SharedWalls.isBlocked),
    /// or nil. Always nil for a house with no shared wall.
    static func sharedWallSpotBlock(house: HouseModel, spot: CGPoint) -> String? {
        SharedWalls.isBlocked(spot, house: house) ? sharedWallSpotReason : nil
    }

    /// The answer with the shared-wall gate applied. Caution only, like every gate here:
    ///   - each yard-map square past a shared wall that was green becomes Warning (the maps leave
    ///     those squares out altogether, SpotHeat);
    ///   - a spot past a shared wall is never green: a Lower risk answer becomes Warning, and any
    ///     other Warning names this reason (it is the one that matters: the spot isn't the user's
    ///     side). High risk stays High risk, with its own headline; ppm numbers stay as they were.
    /// A house with no shared wall, or an answer that didn't run, comes back unchanged.
    static func cappedForSharedWalls(_ p: Prediction, house: HouseModel, spot: CGPoint) -> Prediction {
        let barriers = SharedWalls.barriers(house)
        guard !barriers.isEmpty, !p.didNotRun else { return p }
        var zone = p.zone
        if zone.contains(where: { $0.level == .lower && SharedWalls.isBlocked($0.center, barriers: barriers) }) {
            zone = zone.map { c in
                guard c.level == .lower, SharedWalls.isBlocked(c.center, barriers: barriers) else { return c }
                return ZoneCell(center: c.center, level: .cantTell, worstPPM: c.worstPPM)
            }
        }
        let spotBlocked = SharedWalls.isBlocked(spot, barriers: barriers)
        guard spotBlocked, p.overall != .higher else {
            return Prediction(rooms: p.rooms, overall: p.overall, headline: p.headline,
                              nearestOpeningMeters: p.nearestOpeningMeters, isPlaceholder: p.isPlaceholder,
                              openingIntensity: p.openingIntensity, zone: zone, zoneHours: p.zoneHours,
                              greenGateReason: p.greenGateReason, didNotRun: p.didNotRun,
                              sweptWind: p.sweptWind)
        }
        let rooms: [RoomResult] = p.rooms.map { r in
            guard r.level == .lower else { return r }
            return RoomResult(id: r.id, name: r.name, isBedroom: r.isBedroom, peakPPM: r.peakPPM,
                              level: .cantTell, reason: r.reason)
        }
        let headline = GreenGates.headline(reason: sharedWallSpotReason,
                                           distanceToOutline: house.distanceToOutline(from: spot))
        return Prediction(rooms: rooms, overall: .cantTell, headline: headline,
                          nearestOpeningMeters: p.nearestOpeningMeters, isPlaceholder: p.isPlaceholder,
                          openingIntensity: p.openingIntensity, zone: zone, zoneHours: p.zoneHours,
                          greenGateReason: sharedWallSpotReason, didNotRun: p.didNotRun,
                          sweptWind: p.sweptWind)
    }

    /// One short calm line added to the answer for a home with a wall shared with a neighbor: the
    /// flag changes no model input, but model 3.0 saw few attached homes, so say the answer is less
    /// certain there. Not a gate: it never changes a level.
    static let sharedWallNote = "Results for homes with shared walls are less certain."

    /// The answer with sharedWallNote added to its headline, for a house with a shared wall. Left
    /// as it is when: the house has no shared wall; the answer is High risk (its headline stays as
    /// urgent as it is) or didn't run; the spot is already refused by the shared-wall gate (its
    /// reason already names the shared wall); or the note is already there.
    static func withSharedWallNote(_ p: Prediction, house: HouseModel) -> Prediction {
        guard house.hasSharedWall, !p.didNotRun, p.overall != .higher,
              p.greenGateReason != sharedWallSpotReason,
              !p.headline.contains(sharedWallNote) else { return p }
        return p.withHeadline(p.headline.isEmpty ? sharedWallNote : p.headline + " " + sharedWallNote)
    }

    // MARK: Words

    /// Every reason above, for the "never says safe" test.
    static let allReasons: [String] = [
        basementReason, manyRoomsReason, garageUnansweredReason, garageNotInPlanReason,
        missingDirectionReason, missingDirectionNote, windShiftReason, impossibleTempReason,
        indoorTempReason, SafetyRules.arDriftReason,
        wholeHomeUnansweredReason, wholeHomeNoReason, wholeHomeNotSureReason,
        basementUnansweredReason,
        openingsUnansweredReason, openingsNoReason, openingsChangedReason,
        sharedWallSpotReason, SharedWalls.neighborSideMessage,
        // The wind-shadow check lives in its own file (Services/WindShadowGate.swift) but its
        // reason is shown in the same Warning headline, so the "never says safe" tests cover it.
        WindShadowGate.reason,
    ] + GreenGates.brokenScanDetails.map { GreenGates.brokenScanReason($0) }

    /// The Warning headline for a spot that only a gate here kept from Lower risk.
    static func headline(reason: String, distanceToOutline d: Double) -> String {
        "\(SafetyRules.warningLead) \(reason) \(SafetyRules.adviceForWarning(distanceToOutline: d))"
    }
}
