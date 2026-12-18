# Linux compile and test check for Heme (GenSpot)

**Dec 18 2026 status:** the latest Linux harness run ran 470 tests with 0 failures and 1 skipped (`testMissingModelThrows`, Linux only; log `/home/user/lc_w4_full2.log`). Separately, the app compiled and ran in Xcode on eric's Mac at about 10:45 pm CT on Dec 17, and the XCTest target ran there. That Xcode run came before the shared-wall, accessibility and robustness changes, which are not built in Xcode yet; the Linux harness does not compile the UI files, so those need an Xcode build. New since Dec 17: `SharedWallTests` (shared walls; model 3.0 inputs unchanged).

**Run on Dec 17 2026, ~22:15 UTC): build 0 errors, 0 warnings; 240 tests, 0 failures** (Swift 6.1.3, Swift 5 mode, 21 non-UI app files; log `/home/user/linuxcheck_run7.log`). The 3 test compile errors and the out-of-date test described below were fixed in the real files on Dec 17 ~21:00 UTC. The rest of this report is the first run, kept for the record.

First run on Dec 17 2026, about 20:50 UTC, against the live sources in `co-app/ios/GenSpot` and `GenSpotTests` while other workers were still editing them. Nothing under GenSpot/ or GenSpotTests/ was changed. All copies, shims and builds live in `/home/user/linuxcheck/`.

## Summary

- **Toolchain: working.** Two compilers were used: Swift 6.1.3 (the Xcode 16.3/16.4 compiler) and Swift 6.2.4 (the Xcode 26 compiler), both in Swift 5 language mode to match `SWIFT_VERSION = 5.0`.
- **App code: 0 compile errors** with both compilers, in every file that can be built on Linux: 19 app files plus pure blocks copied from 9 UI files (lists below).
- **Test code: 3 compile errors** in 2 test files. Xcode will stop on these when you press Cmd-U. Fixes are below.
- **Tests: 186 run, 185 pass, 1 fails** (`DecisionRuleTests.swift:825`). The CoreML parity and green-gate tests ran against the real `GenSpotCO.mlmodel` trees, not a stub.

## 1. Toolchain and how to install it again

- `apt install swiftlang` doesn't work: Ubuntu 24.04 (noble) has no such package.
- `docker` is installed but its daemon isn't running, so `docker pull` doesn't work.
- **What works:** download the official `swift:<tag>-noble` image layers straight from registry-1.docker.io (the proxy allows it) and unpack them. The toolchain then runs natively in this container, which is also Ubuntu 24.04. This is what `linux_check/pull_swift.sh <tag> <dest>` does:
  - `bash pull_swift.sh 6.1-noble /opt/swift61`: about 1 GB download, 3.2 GB unpacked.
  - `bash pull_swift.sh 6.2-noble /opt/swift62`: optional, 3.6 GB.
- `run.sh` calls it by itself if `/opt/swift61` is missing.
- The CoreML shim also needs `coremltools` from PyPI. `run.sh` installs it into `/home/user/linuxcheck/venv` on the first run.

## 2. How to re-run (after other workers finish)

```
bash /mnt/project-files/co-app/ios/linux_check/run.sh             # Swift 6.1.3: build + all tests (~2 min tests)
bash /mnt/project-files/co-app/ios/linux_check/run.sh --no-test   # build only
SWIFT_DIR=/opt/swift62/usr/bin bash .../linux_check/run.sh        # same with Swift 6.2.4
```

Use `bash run.sh`, not `./run.sh`: the mount doesn't allow the execute bit.

Each run re-copies the current sources, so new files and changed tests are picked up automatically. It prints every compile error as `GenSpot/ File.swift:line:col: error: ...` or `GenSpotTests/ ...`, then a test summary.

Logs go to `/home/user/linuxcheck/logs/`:
- `files.txt`: which app files were compiled and which were skipped.
- `diagnostics-<ver>.txt`
- `build-<ver>.log`
- `test-<ver>.log`

### What the harness does

Everything below happens in scratch copies only.

1. **Copies app files.** It copies, unmodified, every app file whose imports are all available on Linux or provided by a shim. An `import` inside `#if canImport(X)` doesn't count. It also copies `App/AppState.swift` and `App/AppState+HouseAnswers.swift`: they say `import SwiftUI` but use no views.
2. **Copies pure blocks out of UI files**, verbatim, that the tests need:
   - `enum ScanStore` (ScanView)
   - `enum SpotHeat` (SpotMapView)
   - `enum HouseDistanceCue` (PlaceGeneratorView)
   - `extension HouseModel { twentyFootOutlineBox / twentyFootRing }` (HouseSceneBuilder)
   - every static member that the tests call on a `...View` or `...SceneBuilder` type: `ResultsView.isFirstAnswerPending / modelCaption / modelSentence`, `SafetyView.privacyLine`, `HouseSceneBuilder.dashSegments / nearestOutlinePoint`
   - any other top-level `enum` that the tests use and that sits in a UI file: `HistoryChartRules` (HistoryView) and `KeepScreenOn` (GenSpotApp)

   The copying is done by `extract.py`.
3. **Shims**, in `linux_check/shims/`, clearly marked as not app code:
   - `CoreGraphics`: CGVector, with Apple's conformances (Equatable and Codable, **not** Hashable), plus a stub CGImage.
   - `Combine`: ObservableObject, @Published, `sink`.
   - `CoreML`: a real tree-ensemble evaluator over a JSON dump of `GenSpotCO.mlmodel`, made by `mlmodel_to_json.py`.
   - `CoreLocation` and `UserNotifications`: just the APIs the app calls.
   - `simd`: empty.
   - `SwiftUI`: re-exports Foundation and Combine only, for AppState.
   - `UIStubs`: `Color`, `Theme.*` colours, `ScenePhase`, `UIApplication.isIdleTimerDisabled`.

   The app target is compiled with implicit imports of CoreGraphics, Combine and FoundationNetworking. That copies Apple's behaviour, where `import Foundation` also brings those in.
4. **`test_tweaks.sh`** patches the scratch copies of the tests for the 3 compile errors in section 3, so that the rest of the tests can run. Each patch does nothing once the real file is fixed.
5. **Linux-only setup:** it creates `~/Documents`, which iOS always has, and puts `GeneratorCatalog.json` and `GenSpotCO.mlmodelc/linux_trees.json` where `Bundle.main` finds them on Linux.

## 3. Compile errors found in the real files (not fixed: read-only)

These are all in test files and fail on both Swift 6.1.3 and 6.2.4. The app target itself compiles clean.

| # | File:line | Error | Suggested fix |
|---|---|---|---|
| 1 | `GenSpotTests/GeneratorCatalogTests.swift:79` | `call can throw but is not marked with 'try'` (`fixture()` throws) in `for e in bundled.models + fixture().models {` | `for e in try bundled.models + fixture().models {` or hoist `let fixtureModels = try fixture().models` first |
| 2 | `GenSpotTests/GeneratorCatalogTests.swift:97` | same line, same error | same fix |
| 3 | `GenSpotTests/GreenGateTests.swift:729` (the error is reported on the next line, 731) | `for t in [band.first ?? 0, band.last ?? 0] {` makes the compiler infer `[Any]`. It warns `left side of nil coalescing operator '??' has non-optional type 'Any'`, then errors `cannot convert value of type 'Any' to expected argument type 'Double'` at `windy.windFromDegrees + t`. Reproduced in a 9-line standalone file with no Foundation, on both compilers, so it isn't a Linux quirk. | `for t in [band.first ?? 0, band.last ?? 0] as [Double] {` or `let edges: [Double] = [band.first ?? 0, band.last ?? 0]` |

GreenGateTests was growing during the run: the same loop was at line 391, then 691, then 729.

Errors seen earlier in the run that were gone by the end. Each was caught while another worker was in the middle of an edit:
- `CoreMLPredictor.swift:415` `extra argument 'didNotRun' in call`: Inputs.swift and CoreMLPredictor.swift were copied a few minutes apart. It's fine now.
- `PredictionWorkerTests.swift:319` was a test failure (the zone stand-in), and it now passes.

## 4. Test results (Swift 6.1.3, debug build)

| Suite | Tests | Result |
|---|---|---|
| CoreMLParityTests | 4 | pass. Real model trees: 565 rooms, worst \|log10 diff\| vs XGBoost = 2.5e-6 |
| DecisionRuleTests | 65 | **1 failure** |
| FeatureParityTests | 5 | pass |
| GeneratorCatalogTests | 18 | pass, after tweak #1–2 |
| GreenGateTests | 29 | pass, after tweak #3. Takes ~114 s in a debug build. |
| HistoryForecastTests | 15 | pass |
| NorthTests | 5 | pass |
| PredictionWorkerTests | 27 | pass. Includes the AppState tests, with AppState compiled for real. |
| RedAlertTests | 18 | pass |
| **Total** | **186** | **185 pass, 1 fail** |

### The failure

`DecisionRuleTests.swift:825`, in `testResultsWaitsForTheFirstAnswerOnlyWhileWorking`:

```
XCTAssertTrue(working.rooms.allSatisfy { !SafetyRules.showsRoomPPM(room: $0.level, overall: working.overall) })
```

- **Why it fails:** the test builds `shown` with `overall: .higher` and a `.higher` room. `PredictionWorkflow.working(from:)` (`PredictionWorker.swift:304`) now keeps a red answer red on purpose: `keepRed` keeps the room `.higher`, the overall `.higher` and the headline `workingHeadlineHigh`, as its doc comment says. So that room still shows its ppm, and the assertion "stand-in shows no number" fails.
- **The code is the intended behaviour; the test is stale.** PredictionWorkerTests already tests keep-red.
- **Suggested fix:** change only this test:
  - either give `shown` a non-red answer (for example `overall: .lower` with a `.lower` room), so the no-number assertion still holds;
  - or assert `working.rooms.allSatisfy { $0.level == .higher || !SafetyRules.showsRoomPPM(room: $0.level, overall: working.overall) }`.

## 5. Files type-checked

**App files compiled unmodified (19):**
- App: `AppState.swift`, `AppState+HouseAnswers.swift`
- Model: `GeneratorCatalog.swift`, `HouseModel.swift`, `HouseNorth.swift`, `Inputs.swift`, `PredictionHistory.swift`
- Services: `COPredictor.swift`, `CoreMLPredictor.swift`, `GreenGates.swift`, `HourlyCheck.swift`, `NorthCompass.swift` (except its `#if canImport(ARKit)` block), `NorthSafety.swift`, `PlumeModel.swift`, `PredictionWorker.swift`, `RedAlertNotifier.swift`, `RoomFeatures.swift`, `ScanConverter.swift` (except its `#if canImport(RoomPlan)` block), `WeatherService.swift`

**Blocks copied from UI files (compiled):** listed in section 2, step 2.

**Not compiled (26 files, all UI):**
- App: `GenSpotApp`, `RootView`, `Theme`
- All of `Views/` and `Views/Components/`. Only the pure blocks listed above were checked.

## 6. What could not be checked on Linux, and caveats

- **UI files:** SwiftUI, UIKit, SceneKit, RealityKit, ARKit, RoomPlan, Charts and CoreText code is not compiled at all. That covers every view, `Theme`, `GenSpotApp`, `RootView`, the ARKit part of `NorthCompass` (`ScanNorthRecorder`) and the RoomPlan part of `ScanConverter`. Compile errors there can only be found in Xcode.
- **Shims are hand-written** from the APIs the app calls. They can't catch a wrong signature that happens to match the shim. For example, CoreLocation and UserNotifications delegate methods are optional on Apple and have default implementations here, so a misspelt delegate method compiles in both places but is never called.
- **`ObservableObject`/`@Published` with only `import Foundation`** (`PredictionHistory.swift`) is assumed to work in Xcode. On Linux it's provided by an implicit import. The Dec 16 History v1 build compiled clean with the same pattern (backup `pre-3tier-Dec17/Model/PredictionHistory.swift`).
- **Linux Foundation is not Apple Foundation.** Small API or conformance differences could hide or cause errors. None were seen except two Linux-only test failures that the harness now works around:
  - FoundationNetworking: URLSession is in a separate module on Linux.
  - A missing `~/Documents` made `HistoryForecastTests` fail before `run.sh` created it.
- **CoreML is not exercised.** The shim evaluates the same trees in Double, so it matches XGBoost to 2.5e-6, but it doesn't test the real Core ML runtime, `.mlmodelc` compilation or bundle membership. `CoreMLParityTests` in Xcode is still the real check.
- **Concurrency:** Swift 5 mode with the default (minimal) checking, the same as the Xcode project. `@MainActor` and `Task` code compiled, but there is no main run loop like the iOS app's.
- **Not run:** the app itself, layout, performance, location and notification permission flows, and live NWS weather calls.
