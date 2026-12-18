# GenSpot: set up the Xcode project (about 10 minutes)

1. Download GenSpot-ios.zip from the project and unzip it. You get a folder `GenSpot` with App, Model, Services, Views.
2. Xcode > File > New > Project > iOS > App. Product Name: **GenSpot**. Interface: SwiftUI. Language: Swift. Storage: None. Uncheck tests. Save it anywhere (e.g. Documents).
3. In the left sidebar, delete the files Xcode made: `GenSpotApp.swift` and `ContentView.swift` (Move to Trash).
4. Drag the four folders (App, Model, Services, Views) from Finder into the yellow GenSpot group in the sidebar. Check "Copy items if needed" and "Create groups", target GenSpot ticked.
5. Click the blue GenSpot project > target GenSpot > **Info** tab > add a row:
   - `Privacy - Camera Usage Description` = `GenSpot uses the camera and LiDAR to scan your house and place the generator. The scan stays on your phone.`
6. **General** tab: Minimum Deployments iOS 17.0. **Build Settings**: Swift Language Version = Swift 5.
7. **Signing & Capabilities**: tick Automatically manage signing, Team = your Apple ID (Add Account if needed). If the bundle ID is taken, change it to something like `com.yourname.genspot`.
8. Plug in the iPhone, unlock it, trust the Mac. On the iPhone: Settings > Privacy & Security > Developer Mode > On (restarts the phone).
9. Pick the iPhone at the top of Xcode and press Run (the play button). First time: on the iPhone, Settings > General > VPN & Device Management > trust your developer certificate.

If the build shows errors, screenshot the red list and send it in the thread.

## Run the unit tests (GenSpotTests, about 5 minutes, one time)

The `GenSpotTests` folder has the tests: `DecisionRuleTests.swift` (the High risk / Warning / Lower risk rule, BEST SPOT, History, generator types), `FeatureParityTests.swift`, `NorthTests.swift` and the data file `parity_cases.json`. None of them needs the Core ML model.

1. In Xcode: **File > New > Target... > iOS > Unit Testing Bundle** > Next. Product Name: **GenSpotTests**. Target to be Tested: **GenSpot**. Finish. (If Xcode makes its own template test file, you can delete it.)
2. Drag the `GenSpotTests` folder's four files (the three `.swift` files and `parity_cases.json`) from Finder into the new yellow GenSpotTests group. Check "Copy items if needed" only if they are not already in the project folder, choose "Create groups", and tick **only** the GenSpotTests target (not GenSpot).
3. Check: select each file > File inspector (right panel) > Target Membership: GenSpotTests ticked. `parity_cases.json` should also show under GenSpotTests target > Build Phases > Copy Bundle Resources.
4. Pick an iPhone simulator at the top of Xcode and press **Product > Test** (Cmd-U). The Test navigator (diamond icon, left) shows a green tick for each test that passes and a red cross for each one that fails.

If a test fails or the tests don't build, screenshot the red list and send it in the thread.
