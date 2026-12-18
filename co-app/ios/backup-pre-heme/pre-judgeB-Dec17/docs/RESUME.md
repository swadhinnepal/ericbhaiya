# GenSpot app: resume note (updated Dec 15, 9:36 AM CT)

## Latest (10:40 AM CT Dec 15): model 3.0 (v4) integrated in the cloud copy, NOT on the Mac yet
- The Mac disconnected at ~10:40 (asleep?). FIRST STEP: device_stage_files then device_commit_files for
  Services/CoreMLPredictor.swift, Model/Inputs.swift, Views/PlaceGeneratorView.swift, Views/SafetyView.swift
  and Resources/GenSpotCO.mlmodel (model 3.0, md5 12270168...). Then Run + Replace in Xcode.
- CoreMLPredictor: parses range_policy_json + range_tolerance_fraction; lowerBlockers()/allowsLower()
  replace isInTrainingRange; out of range blocks only Lower on the policy's side; Can't tell names the
  first blocking feature (lowerBlockedReason). Indoor-temp check removed from spotLevel (policy covers it);
  Weather.indoorTempIsOutsideTraining now = inside colder than outside. Wind clamp removed (v4 trains on 0).
  Python mirror of the policy matched all 12 rangePolicyCases in model/parity_cases.json.
- parity/make_parity_cases.py: archway/hallway now door-like (DOOR_LIKE), same as RoomFeatures.swift.
- Open (from model thread): wall pieces ignore floors (upstairs room can claim the outside wall below;
  needs a floor on HouseModel.Wall + retrain); single "Scanned space" of a multi-storey house should get
  floorZ = lowest floor and ceilingHeight = full height (ScanConverter clamps to 5 m today); >15 rooms
  blocks Lower, so check room counts on real scans. iOS GenSpotTests still use ios/parity/parity_cases.json
  (26 cases); model/parity_cases.json now has 64 with modelOutputs.

## Earlier (9:36 AM CT Dec 15)
- 9:24 AM: all 33 files + the v3 Core ML model BUILT CLEAN on the first try and ran in the
  iPhone 18 Pro simulator. Results come from Core ML (no PLACEHOLDER MODEL tag).
- 9:31 AM build (running): airflow tag now "AIRFLOW LINES ARE ILLUSTRATIVE"; under 0.9 m is
  Higher by rule (eric agreed: "anything on the wall is bad"); Safety screen text updated.
- Copied to Mac but NOT built yet: CoreMLPredictor.swift with (a) worst x m70 >= 70 -> Higher even
  out of training range, (b) Can't tell headline names the real reason (outOfRangeReason).
- Found: f_house_n_rooms trained on 7..15, demo house has 5 -> every demo spot is Can't tell
  (never Lower). Also volume < 155 m3, ext wall < 32 m, wind < 0.1 m/s, > 3 open windows are out
  of range. Asked the model thread (Train GenSpot CO prediction model) what the app should do.
- Model thread is building v4 (room-merge augmentation, smaller houses, wind from 0, 0-6 open
  windows, per-feature range policy). Interim: wind clamped to 0.1 m/s for features only
  (FeatureBuilder.minTrainedWind), copied to Mac. Don't loosen other range checks until v4.
- iPhone: Xcode lists "Eric's iPhone (2)" only under Recent = not connected. Needs cable + unlock.
- eric uses the Mac while I drive it: if he moves the mouse or Terminal is in front, stop and ask.
- Simulator (Device Hub) can be driven in the background with app_* tools even off-Space;
  Xcode cannot (stale frames off-Space). Xcode Run needs full-screen control, then "Replace".


Work windows: eric sets them. Last window was 6:00 to 7:20 AM CT (stop at 50% usage).
All subagents use Opus 5.5 (claude-opus-5-5) at high effort. Quality over quantity.

## State
- The cloud copy co-app/ios/GenSpot (33 Swift files) is the master. NOTHING since 6 AM has been compiled.
  eric's Mac went to sleep at about 6:27 AM CT (screen locked, then the device disconnected).
- Last successful build: 4:39 AM CT on the iPhone 18 Pro simulator, with the 29-file version.
- The Mac copy has the 33 files from 6:26 AM. The later edits to CoreMLPredictor, PlumeModel,
  RoomFeatures, Inputs, COPredictor and PlaceGeneratorView have NOT reached the Mac
  (a commit at 6:35 timed out).
  => FIRST STEP next time: device_commit_files for ALL 33 Swift files (list them with
  find GenSpot -name "*.swift") PLUS GenSpot/Resources/GenSpotCO.mlmodel (the v3 model, 4.3 MB;
  the synced folder picks it up and Xcode compiles it), then click Run in Xcode (click-only;
  Device Hub = the simulator). Check the Results screen no longer says PLACEHOLDER MODEL.
- Never overwrite the Mac pbxproj (it has DEVELOPMENT_TEAM). It already has the location
  ("...and to correct the compass to true north") and Dark keys.

## Done since 6 AM (uncompiled)
- B2 true north (agent): HouseNorth.swift, NorthCompass.swift (compass + ARKit yaw during the scan),
  NorthSafety.swift (unknown north = worst of 8 winds, never "Lower"), NorthSetterView.swift
  (NorthCard/NorthDial/NorthSheet), NorthNudge on the Place screen, planNorthDeg in HouseModel.
  Checks: parity/check_north.py passes.
- Place screen: the scene gets 45% of the height (min 250 pt), and the settings scroll under it.
- CO ground field: byte-buffer image plus linear filtering, so it's no longer blocky.
- Home: the title sits on a dark fade under the 3D house. Scan: the small links are now capsule buttons.
- B1 plumbing: RoomFeatureBuilding.builder(for:yearBuilt:) and struct FeatureBuilder. A model error
  now gives a visible Can't tell, with no placeholder fallback. AppState still uses PlaceholderPredictor.
- B3 (part): CoreML uses the spot margin only, and the margin moves only the 70 ppm line.
- v3 physics port (agent): PlumeModel Fix A/B, jet_shift, Briggs, new constants;
  f_temp_diff_c = indoor - outdoor, with the training default. Weather.indoorTempC, plus an indoor
  slider with an Auto button in "Adjust manually". Out-of-training indoor/outdoor gives Can't tell.
  Checks: parity/check_plume_port.py shows 0 error on 318k values, and parity_cases.json was regenerated.

## Next
1. Sync all 33 files, then build. Fix compile errors (the riskiest files are the new North* files,
   ScanView's RoomCaptureController, and CoreMLPredictor).
2. Look at the Place, Results and Home screens in the simulator and check the fixes.
3. Run on "Eric's iPhone (2)" (it must be unlocked, on the same Wi-Fi, or on a cable). Do one real scan
   and check the north arrow in Rooms & openings.
4. DONE 6:46 AM (uncompiled): v3 model in GenSpot/Resources/. AppState uses CoreMLPredictor, and
   falls back to the placeholder only if the model can't load. The B3 rule follows
   model/validation/round2_v3/APP_DECISION_RULE_swift.md exactly: spot rule with m70/m9 from
   decision_json; Can't tell first if outline < 0.9 m, wind > 10, indoor out of range, or any feature
   outside feature_ranges_json; Lower only if outline >= 6.1 m AND worst*m9 < 9. Rooms are never
   Lower on their own. HouseModel.distanceToOutline is in CoreMLPredictor.swift.
   Still to do: watch prediction speed on the phone (yard grid = about 700 cells x rooms rows; with
   north unknown it's 8 sweeps on a coarser grid). Show the model version on Results. The distance
   tags still say "FT TO NEAREST OPENING"; the rule now uses distance to the house outline, so
   consider "FT TO HOUSE". Generators farther than 20 m (65 ft) from the house are outside the
   training range, so they show Can't tell (headline explains). Tell eric.
5. Results 3D room labels are too small (cosmetic).

## Latest (Dec 16, ~11:20 AM CT): Heme v2 design ported, copied to the Mac, NOT built yet
- eric approved the Heme v2 board (https://claude.ai/artifact/G3dFRCWzRAARMTSAsuQyaX); board files + PORT_BRIEF.md in co-app/design/heme-board/.
- New: App/Theme.swift (Heme v2 palette, Outfit fonts via HemeFonts.register() in GenSpotApp.init, GlowButton = glowing text, QuietLink, ScreenTitle, MonoCaption, HemeLogo, TopGlow), Resources/Fonts/Outfit-*.ttf, Resources/HemeLogo.png, Views/Components/HemeTowerScene.swift (Home's fixed 3D tower, Canvas + TimelineView).
- Every screen restyled (Launch, Home, StepBar, Scan flow, Rooms, North, Place, AR, Results, Safety) and 3D scenes (white air, orange exhaust, amber 20 ft rings, risk colours kept). Logic unchanged. Pre-port copies: ios/backup-pre-heme/.
- Display name and usage strings are "Heme" (cloud + Mac pbxproj, edited in place). Type names / bundle id unchanged.
- Model 3.0 (md5 12270168...) is now on the Mac too. All 41 files copied to /Users/erichuang/Documents/GenSpot/GenSpot; Mac backup of the old folder: Documents/GenSpot/_backup_pre_heme_Dec16 and project.pbxproj.pre-heme.bak.
- eric said skip the Xcode build for now. Two review passes found no compile errors (only added `import CoreText`), but it has never been compiled. Next: build in Xcode, fix errors, check Home tower perf/glow and small-phone layout, the Results legend (violet archway line no longer explained).

## Latest (Dec 16, ~2:50 PM CT): 3-tab bar + History screen (cloud done, Mac copy unconfirmed)
- eric asked for a bottom bar with 3 tabs: Scan (scan + place flow), Results ("test score"), History ("test score history", styled like his screenshot: room picker, Day/Week/Month, big ppm, glowing white area chart).
- New: Model/PredictionHistory.swift (PredictionRecord + PredictionHistory, Documents/prediction_history.json, phone only), Views/HistoryView.swift (Swift Charts). AppState: Step.history, `history`, `recordPrediction()` (called by Place's "Predict CO"). RootView: 3-tab StepBar, hidden on Home. Results: "How Heme stays cautious" link opens Safety as a sheet.
- History is labelled as PREDICTIONS, not sensor readings (Heme has no CO sensor).
- Launch: the original sweep-and-gather animation is back with white lines (#F6F6FE -> #8C8C94, >= 0.6), ending on the ring logo + "heme". The board-style launch is saved in backup-pre-heme/Views/IntroView_heme_board_v1.swift.
- The Mac went offline in the middle of copying these 6 files: App/AppState.swift, App/RootView.swift, Views/ResultsView.swift, Views/PlaceGeneratorView.swift, Model/PredictionHistory.swift, Views/HistoryView.swift. Check md5s against the cloud and recopy, then Run. IntroView.swift was copied earlier. Nothing has been compiled yet.

## Latest (Dec 16, ~3:20 PM CT): hourly History checks (cloud done + reviewed, NOT on the Mac yet)
- eric: "check every hour and mark it" (wind changes). Contract: co-app/design/heme-board/HOURLY_CONTRACT.md.
- Watched spot = where Predict CO was last tapped (Documents/watched_spot.json, includes a copy of the house plan). runHourlyCheck: past hours from NWS station observations, current/future 24 h from the NWS hourly forecast; one hourly record per clock hour; backfills missed hours (from start of yesterday) on app open; hourly timer while the app is open. No background task, no stored location.
- Rooms-only prediction for hourly checks (COPredictor.predictRooms, CoreMLPredictor.computesZone) to skip the yard map.
- History chart: solid line = checked hours, dashed = forecast, bright dots = the user's own taps; status line + "Check now".
- Files to copy to the Mac: Model/PredictionHistory.swift, Services/WeatherService.swift, Services/HourlyCheck.swift (new), App/AppState.swift, App/GenSpotApp.swift, Services/COPredictor.swift, Services/CoreMLPredictor.swift, Views/HistoryView.swift. The Mac was offline at 3:20 PM CT. The 2:50 PM build (tabs + History v1) compiled clean on eric's iPhone.
- Untested: the live NWS observations call (stationIdentifier field, start/end without limit).
- Dec 16, 6:04 PM CT: the 8 hourly-check files were copied to the Mac; the build compiled clean and Heme runs in the iPhone 18 Pro simulator (Xcode's destination was switched to the simulator). The live NWS observations call is still untested on a device.

## Dec 17 01:10Z: usage saver
- Graphify code map in graphify-out/ (code only, free, local). Rules in CLAUDE.md: query the map before grepping or reading files; run `graphify update .` after Swift edits.

## Dec 17 01:25Z: openings screen is now one tap-to-fix plan (eric picked "Smart guess, tap to fix")
- Views/OpeningLabelView.swift rewritten: one plan, amber = leads outside, grey = inside, tap an opening to flip it (nearest bar within 30 pt), "Not real? Remove" for the last tapped one, "Looks right" marks all checked, "Later" closes. The flip turns an archway/hallway into a door when outside and a door into a hallway when inside (the model sizes doors by kind). The old quiz is in backup-pre-heme/Views/OpeningLabelView_quiz_v2.swift.
- RoomEditorView/ScanView: button wording and hints only.
- Copied to the Mac (md5 matched). NOT compiled: eric said skip the build for now.
- Pending: eric's pick for the generator placement card (recommended: no MOVE/LOOK chips, tap the ground or drag the generator, drag elsewhere to look, exhaust auto-points away).

## Dec 17 01:45Z: drag-in generator tray + Results "Where to put it instead" map (eric's picks)
- AppState.generatorPlaced (false until the user places it; didSet on generator position flips it; new scan/restore resets it). runPrediction leaves prediction nil until placed, so Results shows "PLACE THE GENERATOR FIRST".
- Place: tray capsule at the bottom of the 3D scene (GeneratorGlyph, DRAG ONTO THE YARD / DRAG TO MOVE IT). Drag uses the "placeScene" coordinate space; drop calls HouseSceneHandle.dropGenerator(at:) -> Coordinator ground hit-test. Generator/plume/CO field/distance hidden until placed (HouseSceneOptions.showGenerator). Predict CO disabled until placed. VoiceOver action "Place it at the starting spot".
- Results: Views/Components/SpotMapView.swift: smooth red -> yellow -> green map of the zone grid (bilinear, 120 px image). SAFETY: clamped to yellow within 20 ft (+1 px) of the outline. Tap a spot to try it (exhaust pointed away from the house, as the map assumes); not saved to History. The 3D ZONE dots now default off.
- Backups: backup-pre-heme/pre-tray-Dec17/. All 8 files copied to the Mac (md5 matched). NOT compiled yet. Spots to check first if Xcode complains: PlaceGeneratorView DragGesture(coordinateSpace: .named(...)) ~L292; SpotMapView CGImage init ~L305.

## Dec 17 02:00Z: Place lag + all-red map fixed (eric's phone screenshots)
- eric's phone build had the tray (so it compiled and ran). Place now shows no flow, CO field or wind arrow, and is a still scene (HouseSceneOptions.animates = false: rendersContinuously off, no looping actions, no HDR/bloom, 2x MSAA). isPlaying stays on.
- Map was solid red because m70 ~97 (1 kg/h) makes almost every spot Higher. ZoneCell.worstPPM (central model ppm, NorthSafety takes max over 8 directions) now drives SpotHeat.scores: a ranking across the yard (log ppm, p10..p90 of spots >= 20 ft), .lower always green, never green inside 20 ft. A "LEAST CO" pin plus "Try the least-CO spot" link. Legend: MORE CO / LESS CO, "COMPARED ACROSS YOUR YARD · NOT SAFE · NEVER GREEN INSIDE 20 FT". The official answer logic is unchanged.
- 9 files copied to the Mac (md5 matched); not compiled by me. Backups: backup-pre-heme/pre-mapfix-Dec17/.

## Dec 17 2026 (~2:30am UTC): three-level answer by real CO numbers
- eric: "lean safe" green, "warning" yellow, red "high risk". RED "High risk" = worst room's middle estimate >= 9 ppm (EPA 8 h) or < 3 ft; GREEN "Lower risk" = the unchanged validated m9 rule (>= 20 ft); YELLOW "Warning" = rest. m70 no longer used.
- RiskLevel keeps its raw values (History storage keys); people see RiskLevel.label. Theme.warning (1, .85, .35) is the yellow. PredictionRecord.ruleVersion (nil = old record, re-read by threeLevel()).
- Results map (SpotMapView/SpotHeat.score(for:)) now colours squares by the same tiers (yellow shaded 0.30-0.50 by ppm between 9 and 0.1). Legend: HIGH RISK / WARNING / LOWER RISK.
- Test numbers: model/validation/round3_v4/three_level_rule.md. Preview: co-app/design/previews/where-to-put-it-demo-house-3-levels.png.
- Backups: backup-pre-heme/pre-3tier-Dec17/. 14 files copied to the Mac (md5 verified). NOT compiled yet (Xcode is full screen in its own Space; the computer-use tool can't reach its toolbar).

## Dec 17 2026 (~2:45am UTC): yard size, feet rulers, best spot on the Results map
- eric: most yards are smaller; wants feet dimensions on the side and bottom and the best/safest spot shown.
- YardExtent (Model/Inputs.swift): metres past house.buildingBounds per plan side, 5-60 ft, default 30 ft. AppState.yard saved in UserDefaults "heme.yard.v1"; changing it never re-runs the prediction.
- Zone grid now reaches buildingBounds + 60 ft + 0.75 m (CoreMLPredictor.zoneGrid and the placeholder).
- SpotMapView: shows only the yard (+10 ft room to drag), draggable edge pills (whole feet, frozen layout during a drag), left/bottom feet rulers with house size, BEST SPOT pin (SpotHeat.bestSpot: green > yellow > red, then >= 20 ft, then least ppm, then nearer) with a dashed feet line from the house. leastCOSpot removed.
- ResultsView: caption "TONIGHT'S WIND · DRAG THE EDGES TO FIT YOUR YARD", honest best-spot line, "Try the best spot" (hidden when the best is red).
- Preview: co-app/design/previews/where-to-put-it-yard-30ft.png. Backups: backup-pre-heme/pre-yard-Dec17/. 6 files copied to the Mac (md5 verified). NOT compiled (Xcode full screen; can't reach its toolbar).
- Watch on device: drag handles vs the ScrollView; onYardChange is called from DragGesture.updating (move to onChanged if Xcode warns).

## Dec 17 2026 (~2:50am UTC): home-screen app icon
- GenSpot/Assets.xcassets/AppIcon.appiconset: one 1024 px icon (any, dark, tinted) made from Resources/HemeLogo.png on near-black with a soft glow. Opaque RGB. Preview: co-app/design/previews/app-icon-preview.png.
- Mac pbxproj edited in place: ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon in the target's Debug and Release (backup: Documents/GenSpot/project.pbxproj.pre-icon.bak). Same line added to the cloud copy.

## Dec 17 2026 (~11:50am UTC): stronger Warning wording (text only)
- After the harsh review (about 3 % of truly >= 70 ppm test spots are yellow), every yellow headline now starts with SafetyRules.warningLead "Warning: CO could still reach dangerous levels here." and ends with SafetyRules.warningAdvice "Move it farther away if you can, and keep a CO alarm on." (CoreMLPredictor, placeholder, NorthSafety). The Safety screen's Warning row and the Results best-spot lines say the same. No colour or threshold changes. Backups: backup-pre-heme/pre-warning-Dec17/. 5 files copied to the Mac (md5 verified).

## Dec 17 2026 (~12:15pm UTC): ask for location when the app opens
- eric: ask for location at app start so the direction (north) is found. New LocationAsker (Services/NorthCompass.swift) asks "While Using" once, right after the launch animation (RootView.endIntro). On a new yes it calls state.refreshWeather(). The scan's ScanNorthRecorder already records the compass during RoomPlan; with location allowed it gets TRUE north, otherwise magnetic. Set north by hand stays as the fallback. Info.plist text was already set in the Mac pbxproj (both configs).
- Backups: backup-pre-heme/pre-locask-Dec17/. 2 files copied to the Mac (md5 verified). Not compiled yet.

## Dec 17 2026 (~6:40 am CT): outside judge audit fixes (NOT compiled yet)
eric pasted a Codex judge audit (40/90, Safety FAIL). Verified each finding against the code; fixed by 3 workers (Opus 5.5 high for logic, Sonnet 5.5 for Results and Place). Backups: backup-pre-heme/pre-audit-Dec17/. All 16 changed files copied to the Mac, md5 verified.
- Model fails to load: no placeholder fallback any more. `AppState.predictor` is optional, `isModelAvailable`; Results/Place show SafetyRules.modelUnavailable and no colours. PlaceholderPredictor (unused) now measures to the outline and never says Lower.
- 3 ft = 0.9144 m (SafetyRules.minDistanceMeters).
- GeneratorType gained `.unknown` ("Not sure", 1 kg/h, now the default); `.lowCO` = UL 2201 listed only (PGMA G300 is shutoff only). Raw values unchanged (storage keys). Old CO-reducing records read "UL 2201 or PGMA G300"; old watched spots of that type run as Not sure. PredictionRecord.currentRule = 3.
- Stale answers: year/type pickers re-run; each prediction is stamped with its inputs; `refreshPredictionIfStale()` on Results appear and before recordPrediction.
- Green needs confirmed openings (`house.unlabeledOpenings.isEmpty`) for the spot and every yard square.
- Forecast weather: runPrediction tries each of the next 8 hours (predictRooms) and keeps the worst for this spot (red>yellow>green, then ppm). `WeatherBasis` example/byHand/forecast + `weatherLabel` captions replace "TONIGHT".
- Results: BEST SPOT pin/button/VoiceOver only for a green spot; else SafetyRules.noLowerSpot. AlarmReminder (new component) at the top of Results and History, on Place and in AR. "not safe" wording gone; 70 ppm = UL 2034 "if CO stays at 70 ppm for 1 to 4 hours"; 9 ppm = Heme's cautious line set from EPA's 8-hour outdoor standard. SafetyView: false "worst error stays under 9 ppm" claim removed; alarm-sounds -> get outside, call 911.
- Green discs (AR, plan, 3D) shrink so no green reaches inside 20 ft of the outline.
- Not changed: 9 ppm, m9, validation re-run (model thread). Amber 20 ft rings are still drawn around openings, not the outline.

## Dec 17 2026 (~7:50 am CT): judge re-test fixes + judge loop (NOT compiled)
Codex re-test (eric, ~7:08 am CT): app-only 76/100. Fixed: forecast BEST SPOT loop (yard map = worst over every forecast hour, ForecastZoneCache; tries use HouseModel.awayExhaustAngle), firmer Warning advice under 20 ft (SafetyRules.adviceForWarning), AlarmReminder on all remaining screens, model decision_json describes the shipping 3-level rule (co-app/model/update_rule_metadata.py; re-run it after any ship.py/export; model md5 now 92a3846f...).
Judge loop (fresh Opus 5.5 high judge each round, read-only, brief /home/user/audit/judge.md, scratch): R1 80/100 (core SI+U&V+Safety 41/50) -> fixes -> R2 71/100 (core 40/50; stricter on docs) -> fixes -> R3 77/100 (core 39/50). Plateau, stopped.
- R1 fixes: green ONLY with a fresh live NWS forecast (AppState.canShowLowerRisk; example/hand-set/stale -> Warning + "Get the live forecast" on Results); re-check when the forecast ages; green headline names the forecast hours; alarm reminder adds "If one sounds, get everyone outside and call 911"; location rounded to 2 decimals; wind floor 0.3 removed before the model (training used raw 0-10 m/s; plume floors internally); map taps snap to the nearest square; Safety shows the 7/19,625 misses; wind chart marks the hour used; docs (HOW_IT_WORKS, JUDGE_QA, TRAINING_WALKTHROUGH, RESULTS, three_level_rule + scripts/three_level_eval.py, AI_TOOLS_LOG) updated.
- R2 fixes: demo house never green (SafetyRules.demoHouseReason); "N FT FROM HOUSE" cue measured to the outline (HouseDistanceCue) on Place and AR; "PREDICTED PEAK PPM · ESTIMATE"; map paint green only where the nearest square is green; NWS wind ranges use the lower number; no raw error text; NaN distance and +inf ppm are red; GenSpotTests/DecisionRuleTests.swift (33 tests) + XCODE_SETUP.md test-target steps; sourced CPSC numbers and prior-art table in docs.
- R3 fixes: AR green discs keep 1 m extra from the 20 ft line; History never shows green for demo-house or pre-rule-3 records; Safety green row lists every gate.
- NOT ON THE MAC YET (Mac went offline ~7:45 am CT): AppState, COPredictor, CoreMLPredictor, WeatherService, PredictionHistory, PlaceGeneratorView, ARPlaceView, ResultsView, SafetyView, Components/SpotMapView (cloud copies are master; Mac copies equal backup-pre-heme/pre-judge2-Dec17/ versions, except PredictionHistory = pre-judge3). Also GenSpotTests/DecisionRuleTests.swift (check where the Mac keeps GenSpotTests first: tests must NOT go into the app target's synced folder).
- Left for eric (can't be done in code here): add the GenSpotTests target in Xcode and run Cmd-U; run model/coreml_parity_check.py on the Mac; generator-size assumption (1 kg/h) shown or an option; real-world/user testing; frozen AH-* test houses; PDF/video; confirm [eric: confirm] rows in AI_TOOLS_LOG.
- 8:30 am CT Dec 17: the 10 pending app files above are now copied to the Mac (combined md5 matches the cloud). GenSpotTests/DecisionRuleTests.swift is NOT on the Mac yet (no GenSpotTests folder there; add it when eric sets up the test target).

## Dec 17 2026 (~9:00 am CT): generator size + Core ML parity tests (cloud only, NOT on the Mac, NOT compiled)
- The Mac went offline before the sync. FIRST STEP when it is back: copy these 11 app files to
  ~/Documents/GenSpot/GenSpot/ with md5 + mtime checks: App/AppState.swift, Services/COPredictor.swift,
  Services/CoreMLPredictor.swift, Services/HourlyCheck.swift, Model/Inputs.swift, Model/PredictionHistory.swift,
  Views/HistoryView.swift, Views/PlaceGeneratorView.swift, Views/ResultsView.swift, Views/SafetyView.swift,
  Views/Components/HouseScene3D.swift. Backup of the pre-size files: backup-pre-heme/pre-size-Dec17/.
- Size: GeneratorSize (Not sure / Small <4,000 W / Medium 4,000-7,500 W / Large >7,500 W) on the Place
  screen. Emission.coKgPerHour(type:size:) = type rate x scale (small 1, medium 1, large 2, Not sure 2).
  No scale below 1, so a size can only make answers more cautious. CONTAM is linear, so no retraining.
  2 kg/h is not in the m9 table, so it uses the largest m9 (132.271): green ~4x stricter at the default.
  Results caption "ASSUMES ~2 KG/H CO · SIZE NOT SURE". Records/WatchedSpot keep an optional size
  (old ones read as Not sure). The 3D airflow drawing uses the same rate (assumedKgPerHour).
- Tests: GenSpotTests/CoreMLParityTests.swift (64 house cases + 12 range-policy cases vs XGBoost, 1e-4 log10)
  + model_parity_cases.json; DecisionRuleTests has 6 size tests. There is NO test target on the Mac yet:
  eric adds it (File > New > Target > Unit Testing Bundle "GenSpotTests", target GenSpot), then copy the
  4 .swift + 2 .json files into the folder Xcode makes, then Cmd-U. CoreMLParityTests replaces the
  Python parity run (device_bash is Linux, it can't run Core ML).

## Dec 17 2026 (~9:20 am CT): "Your generator" lookup + size + all app files SYNCED to the Mac (not compiled)
- Synced 14 files (combined md5 f494c413...): the 11 size files + Model/GeneratorCatalog.swift,
  Views/GeneratorLookupView.swift, Resources/GeneratorCatalog.json (77 sourced models, 16 brands).
- Tests still cloud-only (no test target on the Mac): GenSpotTests/ now also has GeneratorCatalogTests.swift
  (17 tests). Copy all 5 .swift + 2 .json into the folder Xcode makes once eric adds the target.
- eric picked CPSC rates (Dec 17 ~9:25 am CT): emissionScale small 1.0, medium 1.5, large 3.0, Not sure 3.0.
  Inputs.swift + SafetyView.swift synced to the Mac (md5 match); DecisionRuleTests updated (cloud only).
