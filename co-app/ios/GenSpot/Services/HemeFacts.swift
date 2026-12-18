import Foundation

/// Every sentence and number on the "How Heme's AI works" page (HowItWorksView) and the test line,
/// Warning row and "Lower risk is rare" line on the caution page (SafetyView), in one place. The
/// views only lay these out.
///
/// Rules (pinned by HemeFactsTests): no word "safe" in any form, no line over 40 words, no claim of
/// a real-world measurement (every test below is a computer simulation), and every figure appears
/// here exactly as its source file gives it. Source files are under `co-app/` (docs/ and
/// model/validation/) unless said otherwise. Feet are the metric values converted for display:
/// 7.8 m = 25.6 ft, 8.6 m = 28.2 ft.
///
/// Wind-shadow check audit (F1-I, Dec 18): Services/WindShadowGate.swift turns some Lower risk into
/// Warning and changes nothing else (model/validation/wind_shadow/RESULTS.md, results.json). So
/// every High risk share and every "none at 70 ppm or more got Lower risk" below is unchanged
/// with the check; each line says which. The one green-rate comparison (testsFormula) is a
/// plain-rule figure and says so on screen ("Before the check below").
enum HemeFacts {

    // MARK: header

    static let title = "How Heme's AI works"
    /// ScreenTitle caption.
    static let caption = "TRAINED ON SIMULATIONS · NOT A CO SENSOR"

    // MARK: WHY

    /// docs/HOW_IT_WORKS.md line 15: CPSC counted 742 carbon monoxide deaths associated with
    /// portable generators from 2012 to 2022 (749 for all generators), July 2023 report, Table 1.
    /// The doc's other figure ("about 100 a year", CPSC's 2026 winter-storm release, no years given)
    /// is left out because it carries no years. The same file line 15: CPSC advises 20 ft for every
    /// house ("the 20 ft advice is one number for every house").
    static let why = "CPSC counted 742 U.S. generator CO deaths from 2012 to 2022. The usual advice is one distance for every house: 20 ft."

    // MARK: FOUR STEPS

    struct Step: Equatable {
        let title: String
        let line: String
        /// SF Symbol name (iOS 15 or older symbols only).
        let symbol: String
    }

    /// Sources: model/feature_order.json: n_cases 50000, 6 houses (list of 6), n_estimators 377,
    /// 30 features (list of 30). Rooms and openings from Apple RoomPlan (docs/HOW_IT_WORKS.md).
    /// The final step: fixed rules (SafetyRules / DecisionRule), not the AI, pick the level
    /// (docs/HOW_IT_WORKS.md, "three levels").
    static let steps: [Step] = [
        Step(title: "Scan",
             line: "LiDAR maps your rooms, windows and doors (Apple RoomPlan).",
             symbol: "viewfinder"),
        Step(title: "Physics, ahead of time",
             line: "NIST's CONTAM simulator ran 50,000 cases on 6 house plans: different generator spots, winds and temperatures.",
             symbol: "wind"),
        Step(title: "The AI",
             line: "A small model (377 decision trees, XGBoost) learned to copy them from 30 numbers per room.",
             symbol: "cpu"),
        Step(title: "Your answer",
             line: "It estimates each room's CO for every forecast hour. Fixed rules, not the AI, pick High risk, Warning or Lower risk.",
             symbol: "slider.horizontal.3")
    ]

    // MARK: WHAT THE TESTS SHOWED

    /// model/validation/frozen_house/RESULTS.md, "What was tested": 60,000 cases, 6 attached
    /// houses (townhouse units) never used in training, tuning or margins.
    static let testsSeen = "Tested on 6 NIST townhouse plans Heme never saw: 60,000 simulated spots."

    /// model/validation/red_sooner/k_table.md, row "never-seen townhouses | 3 | 3 (3.0 ppm)":
    /// 0.8% of 14,812 spots at 70 ppm or more shown yellow (G 0 = no green), so 99.2% red, shown
    /// as 99%. 3 kg/h is the app's default size ("Not sure", docs/HOW_IT_WORKS.md line 164).
    /// Still true with the wind-shadow check: it never changes red (wind_shadow/RESULTS.md "RED is
    /// never changed"), and results.json "q3|merge0|rule+check" has >=70 ppm GREEN 0.
    static let testsRedShare = "At the default size, 99% of spots at 70 ppm or more were High risk, the rest Warning, none Lower risk."

    /// Same row of k_table.md, column "<9 shown red": 37.8%, shown as 38%. Unchanged with the
    /// wind-shadow check (it only turns green into Warning; red is untouched).
    static let testsPrice = "The price is caution: 38% of spots truly under 9 ppm were also High risk."

    /// model/validation/frozen_house/RESULTS.md section 3 (1 kg/h, merge 0): 20 ft rule called
    /// 268 (3.1 %) of the 8,573 spots at 70 ppm or more OK; app GREEN 0. "Heme passed none" stays
    /// true with the wind-shadow check (results.json "q1|merge0|rule+check": >=70 ppm GREEN 0).
    static let testsTwentyFeet = "With a small generator, the 20 ft rule alone passed 268 of 8,573 spots at 70 ppm or more. Heme passed none."

    /// model/validation/round3_v4/ai_vs_plume/results.md, Verdict 1 and 2: the AI wins on the room
    /// number, the ranking and RED; a plume formula with the same margin did as well or slightly
    /// better for GREEN (20.2-21.9 % vs 17.2 % of truly low spots at 1 kg/h). That GREEN comparison
    /// is a plain-rule figure (no wind-shadow check on either side; nobody ran the formula with the
    /// check), so the line says "Before the check below".
    static let testsFormula = "Before the check below, a simple formula found Lower-risk spots about as well. The AI's edge: room estimates and the High risk warning."

    static let testLines: [String] = [testsSeen, testsRedShare, testsPrice, testsTwentyFeet, testsFormula]

    // MARK: WHERE IT WAS WRONG

    /// model/validation/frozen_house/RESULTS.md section 2 and Verdict: 2 of 20,736 spots at 9 ppm or
    /// more were called GREEN at 1 kg/h (the rule alone, before the app's extra checks). A
    /// plain-rule figure: with the wind-shadow check it is 0 (wrongFixed). "In the 60,000-spot test"
    /// (frozen_house/results.json n_spots_merge0 60000) because a later, different test found a third
    /// miss (wrongLater).
    static let wrongCount = "In the 60,000-spot test, twice in 20,736 never-seen spots at 9 ppm or more, Heme said Lower risk."

    /// Same section: truth 10.1 and 22.2 ppm; model worst room 0.11 and 0.10 ppm.
    static let wrongNumbers = "The simulation gave 10 and 22 ppm. Heme estimated 0.1 ppm."

    /// Same section: AH-A_(1) 7.8 m (25.6 ft) and AH-C_(2) 8.6 m (28.2 ft), generator downwind of
    /// the house, 30 and 32 C outdoors ("hot day"), 3 and 4 openings open. Shown as 26 to 28 ft.
    /// No placement advice comes from this: it rests on 2 simulated cases. wind_shadow/RESULTS.md,
    /// "The dangerous greens of the plain rule": largest f_gen_downwind_room -0.92 to -0.99 (the
    /// generator downwind of every room), 3 and 4 open, wind 2.56 and 3.36 m/s.
    static let wrongWhere = "Both were 26 to 28 ft out on a hot day, the generator downwind of the house, a window or door open."

    /// frozen_house/RESULTS.md section 2 ("Both are far below 70 ppm") and RESULTS_rates.md
    /// section 3 ("At the app's default 3 kg/h ...: 0 GREEN with truth >= 9 ppm").
    static let wrongLimit = "Neither reached 70 ppm. At the default size there were none."

    /// The wind-shadow check (Services/WindShadowGate.swift). wind_shadow/RESULTS.md, "Rule + check
    /// alone" and results.json "q*|merge0|rule+check" and "q*|all_merges|rule+check":
    /// green_truth_ge9 = 0 at every tested size (3, 1.5, 1, 0.45, 0.225, 0.15 kg/h), rooms as
    /// CONTAM has them and every merged room list.
    static let wrongFixed = "Heme now shows Warning in that case. With this check, no never-seen spot at 9 ppm or more got Lower risk."

    /// wind_shadow/RESULTS.md "Read this first" (post-hoc, simulation only) and "The cost in plain
    /// numbers" (3 kg/h, every check on: Lower risk 248 to 70 of 60,000 spots). No number shown.
    static let wrongCaveat = "It was added after these misses were found, is tested only in simulations, and makes Lower risk rarer."

    /// The third never-seen miss (R8 judge, Dec 18), from a different test: the paired-spot test,
    /// model/validation/paired_spots/RESULTS.md (3,000 same-distance front/back pairs on the same 6
    /// never-seen townhouse plans; results.json n_pairs_complete 3000) and posthoc_green_misses.json
    /// "q1": pair 1329, AH-B_(2), 1 kg/h (small), 7.56 m = 24.8 ft ("about 25 ft"), wind 9.33 m/s
    /// (near the top of the tested 0 to 10 m/s: "strong wind"), simulated worst room 9.43 ppm
    /// (shown 9.4), Heme's estimate 0.124 ppm, answered Lower risk by the plain rule.
    static let wrongLater = "A later test of 3,000 same-distance pairs found one more: 9.4 ppm, about 25 ft out, small generator, strong wind."

    /// Why "set before that test ran": the check was fixed in model/validation/wind_shadow/
    /// PREREGISTRATION.md (written 09:22 UTC, Dec 18); the paired-spot test was pre-registered at
    /// 09:25 and run 09:25 to 09:27 (paired_spots/PREREGISTRATION.md; wind_shadow_paired/README.md).
    /// It catches it: the case's own feature rows (paired_spots/data/rooms_f1g_main_c*.parquet,
    /// case 2659, merge 0) have wind 9.33 m/s >= 0.5, the largest f_gen_downwind_room -0.81 <= 0
    /// and 3 openings open >= 1, so WindShadowGate.blocks is true. The house also has a floor at
    /// -2.9 m (the stair), below GreenGates.basementFloorZ (-0.5 m), so the basement rule blocks it
    /// too. Recomputed by model/validation/app_claims/paired_miss_check.py (paired_miss_check.json).
    /// Post-hoc and simulation only; 1 of 1 such miss, so no rate is claimed.
    static let wrongLaterCaught = "The check, set before that test ran, turns it into Warning. So does the basement rule (that house has one)."

    static let wrongLines: [String] = [wrongCount, wrongNumbers, wrongWhere, wrongLimit, wrongFixed, wrongCaveat,
                                       wrongLater, wrongLaterCaught]

    // MARK: closing line

    static let simulationNote = "Every test here is a computer simulation, not a measurement."

    // MARK: the caution page's one test line (SafetyView rule "Tested on simulated houses")

    /// Same sources as testsSeen and frozen_house/RESULTS.md section 1 (>= 70 ppm: 0 GREEN at 1 and
    /// 0.15 kg/h) and red_sooner/k_table.md (G 0 in every row). Still true with the wind-shadow
    /// check (results.json: >=70 ppm GREEN 0 in every "rule+check" table).
    static let cautionPageTestsRule = "60,000 simulated spots on 6 house plans Heme never saw. None of the spots at 70 ppm or more got Lower risk. Simulations, not measurements."

    // MARK: the caution page's Warning and Lower risk rows (SafetyView answer rows)

    /// The Warning row (R8 / F2 follow-up, Dec 18): about 30 words instead of 55, same meaning, the
    /// warning first. Its "don't run it" sentence is SafetyRules.noLowerSpotStep itself, so it follows
    /// whatever eric decides for that sentence (F2-F) without another edit here. 20 ft = CPSC's floor
    /// (SafetyRules.cpscFloorMeters). The "under 3 ppm, no number" detail stays in the High risk row
    /// (red starts at 3 ppm) and on the Results screen.
    static let cautionWarningRow = "CO could still reach dangerous levels. Move it farther out, at least 20 ft, exhaust pointed away. \(SafetyRules.noLowerSpotStep) Keep a CO alarm on."

    /// How rare Lower risk is (R8 judge, Dec 18; denominator fixed by F3-B, Dec 18). Two sources:
    /// - the 70: model/validation/wind_shadow/results.json, table
    ///   "q3|merge0|rule+check+house_blocks+band_north30" (3 kg/h = the default size, every check on,
    ///   the 60,000 never-seen spots): GREEN 70, all truly under 9 ppm; per_house_green_3kgh_merge0 puts
    ///   all 70 on AH-A_(2). The same 70 is in wind_shadow_paired/results.json
    ///   step3_by_answer_frozen["q3|merge0|app_checks_k3"] (High risk 39,181, Warning 20,749, Lower 70).
    /// - the 22,455: model/validation/frozen_house/data/rooms_frozen_ah.parquet, merge_id 0, one row per
    ///   house and case, f_gen_dist_house_m >= 6.1 m. 6.1 m is the rule's 20 ft floor
    ///   (SafetyRules.cpscFloorMeters); a spot closer than that can never be Lower risk, so the other
    ///   37,545 spots were never in play. Recomputed by app_claims/check_claims.py (claim C45).
    /// The old line said Warning was the usual answer and counted all 60,000 spots, but High risk was
    /// the common answer in that table, and 60,000 counted spots that could never be green. A test
    /// count, not a rate for any one home. Simulation only.
    static let cautionLowerRare = "Lower risk is rare: in simulated tests at the default size, 70 of 22,455 spots at 20 ft or more got it, all on one house plan."

    /// The caution-page strings kept here (for the tests).
    static var cautionPageStrings: [String] { [cautionPageTestsRule, cautionWarningRow, cautionLowerRare] }

    // MARK: SOURCES

    struct Source: Equatable {
        let name: String
        /// What Heme uses it for, in a few words.
        let use: String
        /// A tappable link only when this exact URL is already written in docs/HOW_IT_WORKS.md
        /// line 15, docs/JUDGE_QA.md lines 56-73 or model/validation/frozen_house/SOURCES.md.
        let url: String?
    }

    static let sources: [Source] = [
        // docs/JUDGE_QA.md line 65 (same report as docs/HOW_IT_WORKS.md line 15, without the VersionId).
        Source(name: "CPSC deaths report", use: "the need",
               url: "https://www.cpsc.gov/s3fs-public/Generators-and-OEDT-CO-Poisoning-Fatalities-Report-2023-final.pdf"),
        // docs/HOW_IT_WORKS.md line 15 and docs/JUDGE_QA.md line 60.
        Source(name: "CPSC generator advice", use: "20 ft advice",
               url: "https://www.cpsc.gov/Newsroom/News-Releases/2026/As-Winter-Storms-Threaten-Millions-in-the-US-CPSC-Issues-Safety-Tips-to-Help-Families-Prevent-Carbon-Monoxide-Poisoning-and-Fires"),
        // No URL for CONTAM itself is written in the docs.
        Source(name: "NIST CONTAM", use: "simulator", url: nil),
        // model/validation/frozen_house/SOURCES.md line 2-3 (NIST TN 2329, Lima, Persily & Emmerich).
        Source(name: "NIST TN 2329", use: "house plans",
               url: "https://doi.org/10.6028/NIST.TN.2329"),
        // docs/JUDGE_QA.md line 61 and docs/HOW_IT_WORKS.md line 83.
        Source(name: "NIST TN 1637", use: "outdoor CO",
               url: "https://tsapps.nist.gov/publication/get_pdf.cfm?pub_id=902935"),
        // docs/JUDGE_QA.md line 62 and docs/HOW_IT_WORKS.md line 84.
        Source(name: "NIST TN 1666", use: "outdoor CO",
               url: "https://www.nist.gov/publications/modeling-effects-outdoor-gasoline-powered-generator-use-indoor-carbon-monoxide-0"),
        // docs/HOW_IT_WORKS.md line 180: 9 ppm set from EPA's 8-hour outdoor air standard.
        Source(name: "EPA outdoor CO standard", use: "the 9 ppm line", url: nil),
        // docs/HOW_IT_WORKS.md line 180: UL 2034 home CO alarms must sound at 70 ppm.
        Source(name: "UL 2034", use: "70 ppm level", url: nil),
        // docs/HOW_IT_WORKS.md: UL 2201 CO-reducing generators lower the CO rate.
        Source(name: "UL 2201", use: "CO-reducing", url: nil),
        Source(name: "National Weather Service", use: "forecast", url: nil),
        Source(name: "Apple RoomPlan", use: "room scan", url: nil),
        Source(name: "XGBoost", use: "the AI", url: nil)
    ]

    // MARK: all shown text (for the tests)

    /// Every line, step, source and note that the pages show, as plain strings.
    static var allShownStrings: [String] {
        var all = [title, caption, why, simulationNote, cautionPageTestsRule]
        all += steps.flatMap { [$0.title, $0.line] }
        all += testLines
        all += wrongLines
        all += sources.flatMap { [$0.name, $0.use] }
        return all
    }
}
