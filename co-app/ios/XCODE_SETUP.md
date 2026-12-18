# GenSpot: set up the Xcode project (about 10 minutes)

**Easiest: open the included project.** `co-app/ios/GenSpot.xcodeproj` already has the app target, the **GenSpotTests** unit-test target (Host Application = GenSpot), the Info keys and the Core ML model set up. It uses **synchronized folders** (the `GenSpot` and `GenSpotTests` folders are synchronized groups), so files you add or remove inside `GenSpot/` are picked up by Xcode without editing the project file. **Do not copy this project over eric's Mac project** at `~/Documents/GenSpot`: its project file must not be overwritten. For that project, copy only the source folders (steps 1 to 4 below) and keep its own settings. The manual steps below are for building a new project by hand.

1. Download `co-app/ios/GenSpot-ios.zip` from the project and unzip it (rebuilt 18 Dec 2026: it holds exactly the repo's `GenSpot/`, `GenSpotTests/` and `GenSpot.xcodeproj/` folders, with the current model; the older Dec 15 zip is kept only as a backup in `backup-pre-heme/`). You get a folder `GenSpot` with App, Model, Services, Views and **Resources** (the Core ML model `GenSpotCO.mlmodel`, `GeneratorCatalog.json`, the fonts and the logo).
2. Xcode > File > New > Project > iOS > App. Product Name: **GenSpot**. Interface: SwiftUI. Language: Swift. Storage: None. Uncheck tests. Save it anywhere (e.g. Documents).
3. In the left sidebar, delete the files Xcode made: `GenSpotApp.swift` and `ContentView.swift` (Move to Trash).
4. Drag all **five** folders (App, Model, Services, Views, **Resources**) from Finder into the yellow GenSpot group in the sidebar. Check "Copy items if needed" and "Create groups", target GenSpot ticked.
   **Resources is required:** without it the app has no Core ML model, so it can't give any answer (no verdicts at all). Check that `GenSpotCO.mlmodel` shows under target GenSpot > Build Phases > Compile Sources, and `GeneratorCatalog.json`, the fonts and `HemeLogo.png` under Copy Bundle Resources.
5. Click the blue GenSpot project > target GenSpot > **Info** tab > add these rows (the same as the included project's `INFOPLIST_KEY_*` settings; full list in `Info-plist-keys.md`):
   - `Privacy - Camera Usage Description` (NSCameraUsageDescription) = `Heme uses the camera and LiDAR to scan your house and place the generator. The scan stays on your phone.`
   - `Privacy - Location When In Use Usage Description` (NSLocationWhenInUseUsageDescription) = `Heme uses your location only to get the local wind forecast from the National Weather Service and to correct the compass to true north. Your location is not stored.` (Green needs the live forecast, so this key is required.)
   - `Bundle display name` (CFBundleDisplayName) = `Heme`
   - `Required device capabilities` (UIRequiredDeviceCapabilities) = `arkit`
   - `Supported interface orientations` = Portrait only (UIInterfaceOrientationPortrait); `Appearance` (UIUserInterfaceStyle) = Dark; generate the scene manifest and the launch screen (UIApplicationSceneManifest_Generation = YES, UILaunchScreen_Generation = YES).
6. **General** tab: Minimum Deployments iOS 17.0. **Build Settings**: Swift Language Version = Swift 5.
7. **Signing & Capabilities**: tick Automatically manage signing, Team = your Apple ID (Add Account if needed). If the bundle ID is taken, change it to something like `com.yourname.genspot`.
8. Plug in the iPhone, unlock it, trust the Mac. On the iPhone: Settings > Privacy & Security > Developer Mode > On (restarts the phone).
9. Pick the iPhone at the top of Xcode and press Run (the play button). First time: on the iPhone, Settings > General > VPN & Device Management > trust your developer certificate.

If the build shows errors, screenshot the red list and send it in the thread.

## Run the tests

- **In Xcode (included project):** open `GenSpot.xcodeproj`, pick an iPhone simulator, then **Product > Test** (**Cmd-U**). This runs the **GenSpotTests** target (iOS 17.0, Swift 5), which is already in the project with Host Application = GenSpot. Nothing to set up.
- **On Linux (no Xcode):** from `co-app/ios/`, run `W=/home/user/lc_x bash linux_check/run.sh`. It builds the non-UI app files and runs the same XCTest files. Last run on Linux: **771 tests, 0 failures, 1 skipped**.

## Add the unit tests to a hand-built project (GenSpotTests, about 10 minutes, one time)

Only needed if you built the project by hand (steps above) or for eric's Mac project if it lacks the test target; the included project already has it.

The `GenSpotTests` folder (`co-app/ios/GenSpotTests/`, checked 18 Dec 2026) has **46 test files (`.swift`) and 2 data files (`.json`)**. The table below covers the first 12 files (test counts as of 17 Dec 2026); run `ls GenSpotTests/` to see the full current list.

| File | Tests | Needs from the host app (GenSpot) |
|---|---|---|
| `DecisionRuleTests.swift` | 68: High risk / Warning / Lower risk rule, BEST SPOT, History, generator types and sizes | nothing (plain logic) |
| `GreenGateTests.swift` | 29: broken scan, whole home, basement / more than 13 rooms, garage, windows and doors, wind-direction band, missing direction | the last few use the Core ML model (they are **skipped**, not failed, if it can't load); the rest are plain logic |
| `PredictionWorkerTests.swift` | 27: predictions run off the main thread, one at a time, stale answers dropped | nothing (a stand-in predictor) |
| `RedAlertTests.swift` | 18: phone alerts for red forecast hours | nothing |
| `GeneratorCatalogTests.swift` | 24: "Your generator" lookup | **`GeneratorCatalog.json`** from the app bundle (Resources) |
| `HistoryForecastTests.swift` | 15: History chart rules and forecast hours | nothing |
| `ScanMergeTests.swift` | 12: joining several scanned rooms and floors | nothing |
| `CoreMLParityTests.swift` | 4: the phone's Core ML model vs XGBoost (64 houses + 12 range-policy cases) | **`GenSpotCO.mlmodel`** from the app bundle (falls back to compiling `GenSpot/Resources/GenSpotCO.mlmodel` from the source folder) + `model_parity_cases.json` |
| `FeatureParityTests.swift` | 5: the phone's 30 features vs the Python pipeline | `parity_cases.json` |
| `CornerFinderTests.swift` | 4: finding the house corners | nothing |
| `NorthTests.swift` | 5: true north and the compass | nothing |
| `PPMTextTests.swift` | 4: ppm text ("under 1 ppm", never "0 ppm") | nothing |
| `model_parity_cases.json` (2 MB) | data for CoreMLParityTests | |
| `parity_cases.json` | data for FeatureParityTests | |

The included `GenSpot.xcodeproj` uses synchronized folders, so new test files in `GenSpotTests/` are picked up there too (check Host Application and target membership as below).

The model and the catalog come from the app, so the test target **must have Host Application = GenSpot** (Xcode sets this when "Target to be Tested" is GenSpot). Do not add `GenSpotCO.mlmodel` or `GeneratorCatalog.json` to the test target; they stay in the GenSpot target only.

1. In Xcode: **File > New > Target... > iOS > Unit Testing Bundle** > Next. Product Name: **GenSpotTests**. Target to be Tested: **GenSpot**. Finish. (If Xcode makes its own template test file, delete it.)
2. Check: blue GenSpot project > target **GenSpotTests** > **General** > Testing > **Host Application = GenSpot**.
3. Copy all 48 files in `GenSpotTests/` (46 `.swift` + 2 `.json`) from Finder into the new yellow GenSpotTests group (the folder Xcode just made, **not** the app's GenSpot folder). Check "Copy items if needed" only if they are not already in that folder, choose "Create groups", and tick **only** the GenSpotTests target (not GenSpot).
4. Check: select each file > File inspector (right panel) > Target Membership: GenSpotTests ticked, GenSpot not ticked. Both `.json` files should show under target GenSpotTests > **Build Phases > Copy Bundle Resources**.
5. Check two **Build Settings** on the **GenSpot** app target (search box at the top right of Build Settings):
   - **Default Actor Isolation** must **not** be `MainActor` (set it to `nonisolated`). New Xcode projects can default to MainActor; the background prediction worker (`PredictionWorker.swift`) needs code that is not tied to the main thread. Set the GenSpotTests target the same way.
   - **Swift Language Version = Swift 5** (also on GenSpotTests).
6. Pick an iPhone simulator at the top of Xcode and press **Product > Test** (**Cmd-U**). The Test navigator (diamond icon, left) shows a green tick for each test that passes, a red cross for each failure, and a grey arrow for a skipped test.

If a test fails or the tests don't build, screenshot the red list and send it in the thread.
