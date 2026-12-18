import XCTest
import Foundation
import CoreML
@testable import GenSpot

// CoreMLParityTests.swift
//
// Proof that the Core ML model INSIDE THE APP gives the same numbers as the Python XGBoost model it was
// exported from, and that the app's decision code turns those numbers into the same answers.
//
// Reference data: model_parity_cases.json, a byte-for-byte copy of co-app/model/parity_cases.json.
//   houseCases (64): expected.features = one row of the 30 model features per room (Python reference
//     feature code), modelOutputs = what Python XGBoost gave for those rows (co-app/model/fill_parity.py):
//     logPeakPPM (log10(ppm per 1 kg/h + 0.05), one per room), peakPPMPer1kg, distanceToOutlineM,
//     windSpeedMS, rangePolicyBlocksLowerBy, and answers for "1" (conventional) and "0.15" (CO-reducing) kg/h.
//   rangePolicyCases (12): one real "Lower" case with ONE feature changed (open windows, house size, wind,
//     leak factor...), with Python's logPeakPPM, the range-policy blockers and the answers.
//
// Tolerance: 1e-4 in log10 units (about 0.023 % in ppm), the same PASS line that co-app/model/
// coreml_parity_check.py uses for Apple's Core ML vs XGBoost. XGBoost adds its trees in 32-bit floats, so
// differences around 1e-5 are rounding, not a bug. The file's numbers are rounded to 7 decimals (5e-8).
//
// The answers in the file were written with the earlier red rule (worst x m70 >= 70 ppm, under 0.9 m).
// The GREEN test is unchanged in the shipping rule, so "Lower" carries over as is. Red is re-derived from the
// file's own Python numbers with the shipping red rule (under 0.9144 m, or worst >= 9 ppm); everything else
// is yellow. See shippingLevel(...) below.
//
// SET-UP IN XCODE: add this file and model_parity_cases.json to the GenSpotTests target (File inspector >
// Target Membership), with GenSpot as the host app, then Cmd-U.

final class CoreMLParityTests: XCTestCase {

    // MARK: - JSON layout (only the fields this test reads)

    struct ModelParityFile: Decodable {
        let featureNames: [String]
        let houseCases: [HouseCase]
        let rangePolicyCases: [RangeCase]
    }

    struct HouseCase: Decodable {
        let name: String
        let expected: Expected
        let modelOutputs: Outputs
    }

    struct Expected: Decodable {
        let features: [[Double]]          // one row per room, in featureNames order
    }

    struct Outputs: Decodable {
        let centralModelSha256_16: String
        let logPeakPPM: [Double]
        let peakPPMPer1kg: [Double]
        let distanceToOutlineM: Double
        let windSpeedMS: Double
        let rangePolicyBlocksLowerBy: [String]
        let answers: [String: Answer]     // keys "1" and "0.15" (kg/h)
    }

    struct Answer: Decodable {
        let worstPPM: Double
        let m9: Double
        let answer: String                // "Lower", "Can't tell" or "Higher"
    }

    struct RangeCase: Decodable {
        let name: String
        let why: String
        let features: [[Double]]
        let distanceToOutlineM: Double
        let logPeakPPM: [Double]
        let worstPPMPer1kg: Double
        let rangePolicyBlocksLowerBy: [String]
        let answers: [String: String]     // keys "1" and "0.15"
    }

    // MARK: - Constants (from the spec, not read from the app, so the test checks the app)

    /// coreml_parity_check.py's PASS line, in log10 units.
    static let logTolerance = 1e-4
    static let redPPM = 3.0               // shipping red line: 9 ppm / k, k = 3 (SafetyRules.redLinePPM)
    static let redDistance = 0.9144       // 3 ft (SafetyRules.minDistanceMeters)
    static let sizes: [(key: String, kgPerHour: Double)] = [("1", 1.0), ("0.15", 0.15)]
    static let shippedM9: [String: Double] = ["1": 67.774, "0.15": 132.271]

    // MARK: - Loading (cached: the JSON is 2 MB and the model takes a moment)

    static let cases: Result<ModelParityFile, Error> = Result { try loadCases() }
    static let predictor: Result<(CoreMLPredictor, String), Error> = Result { try loadPredictor() }

    static func loadCases() throws -> ModelParityFile {
        var places: [URL] = []
        if let u = Bundle(for: CoreMLParityTests.self).url(forResource: "model_parity_cases", withExtension: "json") {
            places.append(u)
        }
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        places.append(here.appendingPathComponent("model_parity_cases.json"))
        places.append(here.deletingLastPathComponent().deletingLastPathComponent()
                          .appendingPathComponent("model").appendingPathComponent("parity_cases.json"))
        for u in places where FileManager.default.fileExists(atPath: u.path) {
            return try JSONDecoder().decode(ModelParityFile.self, from: Data(contentsOf: u))
        }
        throw NSError(domain: "CoreMLParityTests", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "model_parity_cases.json not found: add it to the GenSpotTests target"])
    }

    /// The app's own path first (AppState: CoreMLPredictor(featureBuilder: FeatureBuilder()), main bundle =
    /// the host app). Then the bundle that holds the app's classes. Last resort (no host app): compile the
    /// app's GenSpotCO.mlmodel from the source folder, the same file Xcode compiles into the app.
    static func loadPredictor() throws -> (CoreMLPredictor, String) {
        if let p = try? CoreMLPredictor(featureBuilder: FeatureBuilder()) {
            return (p, "app main bundle")
        }
        let appBundle = Bundle(for: GenSpotCOModel.self)
        if let p = try? CoreMLPredictor(featureBuilder: FeatureBuilder(), bundle: appBundle) {
            return (p, "Bundle(for: GenSpotCOModel.self)")
        }
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("GenSpot").appendingPathComponent("Resources")
            .appendingPathComponent("GenSpotCO.mlmodel")
        guard FileManager.default.fileExists(atPath: source.path) else { throw GenSpotModelError.notInBundle }
        let compiled = try MLModel.compileModel(at: source)
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("HemeParity-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: compiled, to: dir.appendingPathComponent("GenSpotCO.mlmodelc"))
        guard let bundle = Bundle(url: dir) else { throw GenSpotModelError.notInBundle }
        let p = try CoreMLPredictor(featureBuilder: FeatureBuilder(), bundle: bundle)
        return (p, "compiled from GenSpot/Resources/GenSpotCO.mlmodel")
    }

    func data() throws -> ModelParityFile { try Self.cases.get() }
    func model() throws -> GenSpotCOModel { try Self.predictor.get().0.coModel }

    // MARK: - Helpers

    /// The file's feature rows as the app's row dictionaries (keys = the file's feature names).
    func rows(_ matrix: [[Double]], names: [String]) -> [[String: Double]] {
        matrix.map { Dictionary(uniqueKeysWithValues: zip(names, $0)) }
    }

    /// The shipping answer from the FILE's Python numbers. Red: under 3 ft or worst >= 9 ppm. Otherwise green
    /// exactly when Python said "Lower" (the green test did not change), else yellow.
    static func shippingLevel(fileAnswer: String, worstPPM: Double, distance: Double) -> RiskLevel {
        if distance < redDistance || worstPPM >= redPPM { return .higher }
        return fileAnswer == "Lower" ? .lower : .cantTell
    }

    /// Python's range-policy list, e.g. ["f_leak_factor above max"], from the app's lowerBlockers.
    func swiftBlockers(_ m: GenSpotCOModel, _ rs: [[String: Double]]) -> Set<String> {
        var out = Set<String>()
        for r in rs {
            for b in m.lowerBlockers(r) { out.insert(b.feature + (b.tooHigh ? " above max" : " below min")) }
        }
        return out
    }

    /// The app's decision path for one spot (as CoreMLPredictor.predictOrThrow, minus the opening gates,
    /// which the reference cases don't model): Core ML -> ppm x kg/h -> worst room -> spotLevel.
    func appLevel(_ m: GenSpotCOModel, logs: [Double], rows rs: [[String: Double]], kgPerHour q: Double,
                  distance: Double, wind: Double) -> (RiskLevel, Double) {
        let worst = logs.map { m.ppm(fromLog: $0, kgPerHour: q) }.max() ?? 0
        let level = CoreMLPredictor.spotLevel(
            worstPPM: worst, distanceToOutline: distance,
            weather: Weather(windSpeed: wind, windFromDegrees: 0, outdoorTempC: 0),
            m9: m.multiplier(m.m9, kgPerHour: q),
            featuresInRange: rs.allSatisfy { m.allowsLower($0) })
        return (level, worst)
    }

    // MARK: - 4. Decision metadata the app reads from the model file

    func testModelLoadsAndCarriesTheDecisionRule() throws {
        let (p, from) = try Self.predictor.get()
        let m = p.coModel
        let d = try data()
        print("CoreMLParityTests: model \(m.version) loaded from \(from)")
        XCTAssertTrue(m.hasDecisionRule, "the model file has no decision rule")
        XCTAssertEqual(m.featureOrder.count, 30)
        XCTAssertEqual(d.featureNames.count, 30)
        XCTAssertEqual(m.featureOrder, d.featureNames, "Core ML input order differs from Python's feature order")
        XCTAssertEqual(Set(m.m9.keys), Set(Self.shippedM9.keys), "m9 sizes: \(m.m9)")
        for (k, v) in Self.shippedM9 {
            XCTAssertEqual(m.m9[k] ?? .nan, v, accuracy: 1e-9, "m9[\(k)]")
        }
        XCTAssertEqual(m.multiplier(m.m9, kgPerHour: GeneratorType.conventional.coKgPerHour), 67.774, accuracy: 1e-9)
        XCTAssertEqual(m.multiplier(m.m9, kgPerHour: GeneratorType.lowCO.coKgPerHour), 132.271, accuracy: 1e-9)
        XCTAssertEqual(m.ppmFloor, 0.05, accuracy: 1e-12)
        XCTAssertTrue(m.logBase10)
        XCTAssertEqual(m.rangeTolerance, 1e-4, accuracy: 1e-12)
        XCTAssertEqual(Set(m.featureRanges.keys), Set(d.featureNames), "every feature needs a training range")
        XCTAssertEqual(Set(m.rangePolicy.keys), Set(d.featureNames), "every feature needs a range policy")
        // The app's thresholds are the ones the reference answers assume.
        XCTAssertEqual(SafetyRules.highRiskPPM, 9.0)
        XCTAssertEqual(SafetyRules.redLinePPM, Self.redPPM, accuracy: 1e-12)
        XCTAssertEqual(SafetyRules.minDistanceMeters, Self.redDistance)
        XCTAssertEqual(SafetyRules.lowerPPM, 9.0)
        XCTAssertEqual(SafetyRules.cpscFloorMeters, 6.1)
        XCTAssertEqual(SafetyRules.maxWind, 10.0)
        // The reference numbers were made with this exact model (export_coreml.py stores the XGBoost hash).
        let extra = m.model.modelDescription.metadata[.creatorDefinedKey] as? [String: String] ?? [:]
        let sha = extra["source_model_sha256_16"]
        XCTAssertNotNil(sha, "model file has no source_model_sha256_16")
        for c in d.houseCases {
            XCTAssertEqual(c.modelOutputs.centralModelSha256_16, sha, "\(c.name): reference made with another model")
            for (k, v) in Self.shippedM9 {
                XCTAssertEqual(c.modelOutputs.answers[k]?.m9 ?? .nan, v, accuracy: 1e-9, "\(c.name) m9[\(k)]")
            }
        }
    }

    // MARK: - 2. Core ML vs Python XGBoost on every room of every house case

    func testCoreMLMatchesXGBoostOnHouseCases() throws {
        let m = try model()
        let d = try data()
        XCTAssertEqual(d.houseCases.count, 64)
        var nRooms = 0, nBad = 0
        var worstDiff = 0.0, worstWhere = "none"
        var worstPPMDiff = 0.0, worstPPMWhere = "none"
        for c in d.houseCases {
            let want = c.modelOutputs.logPeakPPM
            XCTAssertEqual(c.expected.features.count, want.count, "\(c.name): rows vs outputs")
            XCTAssertTrue(c.expected.features.allSatisfy { $0.count == d.featureNames.count }, "\(c.name): row width")
            let got = try m.logPeak(rows: rows(c.expected.features, names: d.featureNames))
            XCTAssertEqual(got.count, want.count, "\(c.name): Core ML returned \(got.count) values")
            for i in 0..<min(got.count, want.count) {
                nRooms += 1
                let diff = abs(got[i] - want[i])
                if !(diff <= Self.logTolerance) { nBad += 1 }
                if diff > worstDiff || diff.isNaN {
                    worstDiff = diff
                    worstWhere = "\(c.name) room \(i): Core ML \(got[i]) vs XGBoost \(want[i])"
                }
                // ppm per 1 kg/h: the same check after undoing the log (tolerance follows from 1e-4 in log10).
                let ppm = m.ppm(fromLog: got[i], kgPerHour: 1)
                let wantPPM = c.modelOutputs.peakPPMPer1kg[i]
                let allowed = (wantPPM + 0.05) * (pow(10, Self.logTolerance) - 1) + 1e-6
                let pd = abs(ppm - wantPPM)
                if pd > allowed || pd.isNaN { nBad += 1 }
                if pd / allowed > worstPPMDiff || pd.isNaN {
                    worstPPMDiff = pd / allowed
                    worstPPMWhere = "\(c.name) room \(i): Core ML \(ppm) ppm vs XGBoost \(wantPPM) ppm"
                }
            }
        }
        print("CoreMLParityTests: \(nRooms) rooms, worst |log10 diff| = \(worstDiff) at \(worstWhere)")
        XCTAssertGreaterThan(nRooms, 400)
        XCTAssertEqual(nBad, 0, "values outside tolerance")
        XCTAssertLessThanOrEqual(worstDiff, Self.logTolerance,
                                 "worst |log10 diff| \(worstDiff) > \(Self.logTolerance) at \(worstWhere)")
        XCTAssertLessThanOrEqual(worstPPMDiff, 1, "worst ppm difference (as a share of the allowed one) at \(worstPPMWhere)")
    }

    // MARK: - 2b. The whole app decision on the house cases (green parity, red/yellow by the shipping rule)

    func testAppAnswersMatchPythonOnHouseCases() throws {
        let m = try model()
        let d = try data()
        var seen: [RiskLevel: Int] = [:]
        for c in d.houseCases {
            let o = c.modelOutputs
            let rs = rows(c.expected.features, names: d.featureNames)
            // Range policy: the Swift blockers must be exactly Python's list.
            XCTAssertEqual(swiftBlockers(m, rs), Set(o.rangePolicyBlocksLowerBy), "\(c.name): range policy")
            let logs = try m.logPeak(rows: rs)
            for s in Self.sizes {
                guard let a = o.answers[s.key] else { XCTFail("\(c.name): no answer for \(s.key) kg/h"); continue }
                let (level, worst) = appLevel(m, logs: logs, rows: rs, kgPerHour: s.kgPerHour,
                                              distance: o.distanceToOutlineM, wind: o.windSpeedMS)
                XCTAssertEqual(worst, a.worstPPM, accuracy: (a.worstPPM + 0.05 * s.kgPerHour) * 3e-4 + 1e-6,
                               "\(c.name) @\(s.key) kg/h: worst room ppm")
                // Skip the colour check only if Core ML rounding could flip a line (none in this file).
                let lines = [Self.redPPM, 9.0 / max(1, a.m9)]
                if lines.contains(where: { abs(a.worstPPM - $0) <= $0 * 1e-3 }) { continue }
                let want = Self.shippingLevel(fileAnswer: a.answer, worstPPM: a.worstPPM, distance: o.distanceToOutlineM)
                XCTAssertEqual(level, want, "\(c.name) @\(s.key) kg/h: app says \(level.label), Python says "
                               + "\(a.answer) (worst \(a.worstPPM) ppm, \(o.distanceToOutlineM) m)")
                // Green parity both ways, straight from Python's own answer.
                XCTAssertEqual(level == .lower, a.answer == "Lower", "\(c.name) @\(s.key) kg/h: green differs")
                // Never green within 20 ft.
                if level == .lower { XCTAssertGreaterThanOrEqual(o.distanceToOutlineM, 6.096, c.name) }
                seen[level, default: 0] += 1
            }
        }
        // The file must exercise all three levels, so this test cannot pass by having nothing to check.
        XCTAssertGreaterThan(seen[.lower] ?? 0, 0, "no green case checked")
        XCTAssertGreaterThan(seen[.higher] ?? 0, 0, "no red case checked")
        XCTAssertGreaterThan(seen[.cantTell] ?? 0, 0, "no yellow case checked")
    }

    // MARK: - 3. Range-policy and wind cases

    func testRangePolicyCases() throws {
        let m = try model()
        let d = try data()
        XCTAssertEqual(d.rangePolicyCases.count, 12)
        var worstDiff = 0.0, worstWhere = "none"
        for c in d.rangePolicyCases {
            let rs = rows(c.features, names: d.featureNames)
            // allowsLower per row vs Python's list of blockers.
            let allowed = rs.allSatisfy { m.allowsLower($0) }
            XCTAssertEqual(allowed, c.rangePolicyBlocksLowerBy.isEmpty,
                           "\(c.name) (\(c.why)): allowsLower \(allowed), Python blockers \(c.rangePolicyBlocksLowerBy)")
            XCTAssertEqual(swiftBlockers(m, rs), Set(c.rangePolicyBlocksLowerBy), "\(c.name): blockers")
            // Core ML vs Python log peak.
            let logs = try m.logPeak(rows: rs)
            XCTAssertEqual(logs.count, c.logPeakPPM.count, c.name)
            for i in 0..<min(logs.count, c.logPeakPPM.count) {
                let diff = abs(logs[i] - c.logPeakPPM[i])
                if diff > worstDiff || diff.isNaN {
                    worstDiff = diff
                    worstWhere = "\(c.name) room \(i): Core ML \(logs[i]) vs XGBoost \(c.logPeakPPM[i])"
                }
            }
            // The app's answer. Wind as Python takes it: the highest f_wind_speed_ms of the rows.
            let windIndex = d.featureNames.firstIndex(of: "f_wind_speed_ms") ?? 15
            let wind = c.features.map { $0[windIndex] }.max() ?? 0
            for s in Self.sizes {
                guard let ans = c.answers[s.key] else { XCTFail("\(c.name): no answer for \(s.key)"); continue }
                let (level, worst) = appLevel(m, logs: logs, rows: rs, kgPerHour: s.kgPerHour,
                                              distance: c.distanceToOutlineM, wind: wind)
                let pyWorst = c.worstPPMPer1kg * s.kgPerHour
                XCTAssertEqual(worst, pyWorst, accuracy: (pyWorst + 0.05 * s.kgPerHour) * 3e-4 + 1e-5,
                               "\(c.name) @\(s.key): worst ppm")
                let want = Self.shippingLevel(fileAnswer: ans, worstPPM: pyWorst, distance: c.distanceToOutlineM)
                XCTAssertEqual(level, want, "\(c.name) @\(s.key) kg/h (\(c.why)): app says \(level.label), Python says \(ans)")
            }
        }
        XCTAssertLessThanOrEqual(worstDiff, Self.logTolerance,
                                 "range cases: worst |log10 diff| \(worstDiff) at \(worstWhere)")
    }
}
