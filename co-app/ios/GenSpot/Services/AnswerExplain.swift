import Foundation
import CoreGraphics

/// Plain words for "what is this estimate based on?": the main INPUT facts behind a room's answer
/// and behind the spot's worst room (eric, Dec 18: "explain predictions"). Pure arithmetic and
/// strings, no UI, so it is unit tested (GenSpotTests/AnswerExplainTests.swift).
///
/// Honesty rules:
/// - The Core ML model (XGBoost trees) gives no per-feature attributions, so nothing here says the
///   model "chose", "decided" or did anything "because of" a fact. Each fact is an input the
///   estimate was worked out from: a distance, an opening, the wind, the generator's size. The
///   line starts "Based on:".
/// - Facts are listed in the order they usually matter in this physics (CONTAM runs and the plume
///   model behind the features): the room's nearest way in for outside air and its distance to the
///   generator, then whether the wind carries the exhaust from the generator toward that room,
///   then the generator's distance to the house outline, then its size, then an attached garage.
///   That order is fixed (a rule of thumb), not measured for this answer.
/// - The wind fact uses the same geometry as the features (RoomFeatures, read only): the room is
///   downwind of the generator (f_gen_downwind_room above 0.5, i.e. within 60 degrees of the wind)
///   AND one of its outside walls faces into the wind (f_room_wind_into_wall above 0).
/// - A number that is not real (NaN, infinity) or an empty house gives no fact at all, never a
///   made-up one. No text here contains the word "safe".
enum AnswerExplain {

    /// What a fact is about. The raw value is its usual order of importance (lowest first).
    enum Kind: Int, Comparable {
        case opening = 0          // the room's nearest open window/door (or closed one, or outside wall)
        case wind = 1             // the wind blows from the generator toward the room
        case generatorDistance = 2
        case generatorSize = 3
        case garage = 4

        static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
    }

    /// One input fact. `phrase` starts in lower case (unless it starts with a room's name) so
    /// facts join into one line; `text` is the same with a capital first letter, for a list.
    struct Fact: Equatable {
        let kind: Kind
        let phrase: String
        var text: String { phrase.prefix(1).uppercased() + phrase.dropFirst() }
    }

    /// Every line starts with this.
    static let lead = "Based on:"
    /// A tapped room shows at most this many facts.
    static let maxRoomFacts = 2
    /// The spot's "Based on" line shows at most this many.
    static let maxSpotFacts = 3
    /// The room counts as downwind of the generator when the wind is within 60 degrees of the line
    /// from the generator to the room's centre (the old room reasons used the same 0.5).
    static let downwindCos = 0.5

    // MARK: Lines

    /// "Based on: open window 12 ft from the generator; wind from the generator toward this room."
    /// nil when there are no facts.
    static func line(_ facts: [Fact]) -> String? {
        let phrases = facts.map(\.phrase).filter { !$0.isEmpty }
        guard !phrases.isEmpty else { return nil }
        return "\(lead) " + phrases.joined(separator: "; ") + "."
    }

    /// A room's reason (RoomResult.reason): its 1-2 main input facts, or "" when there are none
    /// (Results then shows no reason for that row).
    static func roomReason(for room: HouseModel.Room, house: HouseModel, generator: GeneratorPlacement,
                           weather: Weather) -> String {
        let facts = roomFacts(for: room, house: house, generator: generator, weather: weather)
        return line(Array(facts.prefix(maxRoomFacts))) ?? ""
    }

    /// The spot's one short line: the main input facts behind its worst room (prediction.rooms.first,
    /// the rooms are sorted worst first), plus the generator's size. nil when there is nothing
    /// honest to say: the model didn't run, no rooms, or inputs that are not real numbers.
    /// `weather` is the weather the answer was worked out with (AppState.weather: the spot's worst
    /// forecast hour). When the answer is the worst of several wind directions
    /// (prediction.sweptWind), the wind fact uses the direction that gave it and says so; when north
    /// is not set or the hour had no direction and nothing was swept, no wind fact is given.
    static func basedOnLine(for prediction: Prediction, house: HouseModel, generator: GeneratorPlacement,
                            weather: Weather, generatorType: GeneratorType,
                            generatorSize: GeneratorSize) -> String? {
        let facts = spotFacts(for: prediction, house: house, generator: generator, weather: weather,
                              generatorType: generatorType, generatorSize: generatorSize)
        return line(Array(facts.prefix(maxSpotFacts)))
    }

    // MARK: Facts

    /// The spot's facts, most important first (see basedOnLine).
    static func spotFacts(for prediction: Prediction, house: HouseModel, generator: GeneratorPlacement,
                          weather: Weather, generatorType: GeneratorType,
                          generatorSize: GeneratorSize) -> [Fact] {
        guard !prediction.didNotRun, let worst = prediction.rooms.first,
              let room = house.rooms.first(where: { $0.id == worst.id }) else { return [] }
        var w = weather
        var windNote = ""
        var windUsable = house.isNorthKnown && !weather.windDirectionMissing
        if let swept = prediction.sweptWind {
            // The answer came from this direction (NorthSafety / example weather), on the plan
            // exactly as the run that gave it.
            w.windFromDegrees = swept.fromDegrees
            w.windDirectionMissing = false
            windNote = " (worst direction tried)"
            windUsable = true
        }
        var facts = roomFacts(for: room, house: house, generator: generator, weather: w,
                              roomName: worst.name, windUsable: windUsable)
        if windNote != "", let i = facts.firstIndex(where: { $0.kind == .wind }) {
            facts[i] = Fact(kind: .wind, phrase: facts[i].phrase + windNote)
        }
        guard !facts.isEmpty else { return [] }
        if let size = sizeFact(type: generatorType, size: generatorSize) { facts.append(size) }
        return sorted(facts, house: house, generator: generator)
    }

    /// A room's facts, most important first. `roomName` nil words them for the room's own row
    /// ("this room"); with a name they work in the spot's line. `windUsable` false leaves the wind
    /// fact out (a direction that can't be put on the plan).
    static func roomFacts(for room: HouseModel.Room, house: HouseModel, generator: GeneratorPlacement,
                          weather: Weather, roomName: String? = nil, windUsable: Bool = true) -> [Fact] {
        let gp = generator.position
        guard gp.x.isFinite, gp.y.isFinite, HouseModel.isUsable(room),
              house.rooms.contains(where: { $0.id == room.id }) else { return [] }
        var facts: [Fact] = []
        if let f = openingFact(room: room, house: house, from: gp, roomName: roomName) { facts.append(f) }
        if windUsable, let f = windFact(room: room, house: house, generator: generator, weather: weather,
                                        roomName: roomName) {
            facts.append(f)
        }
        if let f = distanceFact(house: house, from: gp) { facts.append(f) }
        if house.attachedGarage == true { facts.append(Fact(kind: .garage, phrase: "attached garage")) }
        return sorted(facts, house: house, generator: generator)
    }

    /// Fixed order by Kind, except that a generator under 3 ft from the outline (the red rule:
    /// SafetyRules.minDistanceMeters) puts that fact first: it is what the High risk answer rests on.
    private static func sorted(_ facts: [Fact], house: HouseModel, generator: GeneratorPlacement) -> [Fact] {
        let d = house.distanceToOutline(from: generator.position)
        let againstHouse = d.isFinite && d < SafetyRules.minDistanceMeters
        return facts.enumerated().sorted { x, y in
            let ax = againstHouse && x.element.kind == .generatorDistance
            let ay = againstHouse && y.element.kind == .generatorDistance
            if ax != ay { return ax }
            if x.element.kind != y.element.kind { return x.element.kind < y.element.kind }
            return x.offset < y.offset
        }.map(\.element)
    }

    /// The room's nearest open window/door/vent that leads outside (the ones the model treats as
    /// open: RoomFeatures.scene uses isOpen && leadsOutside). If none is open: its nearest closed
    /// one. If it has none: its nearest outside wall (f_gen_dist_room_m). With no outside wall at
    /// all, outside air reaches it through the rest of the house.
    private static func openingFact(room: HouseModel.Room, house: HouseModel, from gp: CGPoint,
                                    roomName: String?) -> Fact? {
        func dist(_ o: HouseModel.Opening) -> Double {
            Double(hypot(o.position.x - gp.x, o.position.y - gp.y))
        }
        let mine = house.outsideOpenings.filter {
            HouseModel.isUsable($0) && house.room(for: $0)?.id == room.id && dist($0).isFinite
        }
        let open = mine.filter(\.isOpen)
        if let o = (open.isEmpty ? mine : open).min(by: { dist($0) < dist($1) }) {
            let feet = SafetyRules.wholeFeet(dist(o))
            let kind = o.kind.label.lowercased()
            // A vent has no open/closed mark worth saying.
            let what = o.kind == .vent ? kind : (o.isOpen ? "open \(kind)" : "closed \(kind)")
            if let name = roomName {
                return Fact(kind: .opening, phrase: "\(what) in \(name), \(feet) ft from the generator")
            }
            return Fact(kind: .opening, phrase: "\(what) \(feet) ft from the generator")
        }
        // No window, door or vent: the nearest outside wall, measured as the features do.
        let fr = RoomFeatures.featureRoom(room, walls: house.walls.filter { HouseModel.isUsable($0) })
        let gx = Double(gp.x), gy = -Double(gp.y)          // the model's map: y points north
        var best = Double.infinity
        for w in fr.extWalls {
            best = min(best, RoomFeatures.segDist(gx, gy, w.x0, w.y0, w.x1, w.y1))
        }
        if best.isFinite {
            let feet = SafetyRules.wholeFeet(best)
            if let name = roomName {
                return Fact(kind: .opening, phrase: "outside wall of \(name), \(feet) ft from the generator")
            }
            return Fact(kind: .opening, phrase: "outside wall \(feet) ft from the generator")
        }
        if fr.extWalls.isEmpty {
            if let name = roomName {
                return Fact(kind: .opening, phrase: "\(name) has no outside wall: air comes from other rooms")
            }
            return Fact(kind: .opening, phrase: "no outside wall: air comes from other rooms")
        }
        return nil
    }

    /// True when the wind blows from the generator toward this room AND into one of its outside
    /// walls, with the features' own geometry (RoomFeatures.features: f_gen_downwind_room and
    /// f_room_wind_into_wall, in the model's map with the wind put on the plan by the house's north).
    static func windBlowsTowardRoom(_ room: HouseModel.Room, house: HouseModel, generator: GeneratorPlacement,
                                    weather: Weather) -> Bool {
        let speed = weather.windSpeed
        guard speed.isFinite, speed > 0, weather.windFromDegrees.isFinite, !weather.windDirectionMissing,
              generator.position.x.isFinite, generator.position.y.isFinite, HouseModel.isUsable(room) else {
            return false
        }
        let from = house.planWindFromDegrees(trueFrom: weather.windFromDegrees)
        let to = PlumeModel.radians(from + 180.0)
        let wx = sin(to), wy = cos(to)                      // where the wind blows TOWARD (x east, y north)
        let fr = RoomFeatures.featureRoom(room, walls: house.walls.filter { HouseModel.isUsable($0) })
        var windIn = RoomFeatures.outFace
        for w in fr.extWalls {
            let a = PlumeModel.radians(w.azm)
            windIn = max(windIn, -(sin(a) * wx + cos(a) * wy))
        }
        guard windIn > 0 else { return false }
        let gx = Double(generator.position.x), gy = -Double(generator.position.y)
        let vx = (fr.rect.x0 + fr.rect.x1) / 2 - gx, vy = (fr.rect.y0 + fr.rect.y1) / 2 - gy
        let vd = hypot(vx, vy)
        guard vd.isFinite, vd > 1e-6 else { return false }
        return (vx * wx + vy * wy) / vd > downwindCos
    }

    private static func windFact(room: HouseModel.Room, house: HouseModel, generator: GeneratorPlacement,
                                 weather: Weather, roomName: String?) -> Fact? {
        guard windBlowsTowardRoom(room, house: house, generator: generator, weather: weather) else { return nil }
        return Fact(kind: .wind, phrase: "wind from the generator toward \(roomName ?? "this room")")
    }

    /// The generator's distance to the house outline (HouseModel.distanceToOutline: the same box
    /// the model and the 20 ft rule use).
    private static func distanceFact(house: HouseModel, from gp: CGPoint) -> Fact? {
        guard !house.rooms.isEmpty else { return nil }
        let d = house.distanceToOutline(from: gp)
        guard d.isFinite else { return nil }
        if d < SafetyRules.minDistanceMeters {
            return Fact(kind: .generatorDistance, phrase: "generator right against the house")
        }
        return Fact(kind: .generatorDistance, phrase: "generator \(SafetyRules.wholeFeet(d)) ft from the house")
    }

    /// The generator's size (and CO-reducing type), which scales the CO rate (Emission.coKgPerHour).
    static func sizeFact(type: GeneratorType, size: GeneratorSize) -> Fact? {
        let kind = type == .lowCO ? "CO-reducing generator" : "generator"
        switch size {
        case .unknown:
            return Fact(kind: .generatorSize, phrase: "\(kind) size not set, so counted as large")
        case .small, .medium, .large:
            return Fact(kind: .generatorSize, phrase: "\(size.shortLabel.lowercased()) \(kind)")
        }
    }
}
