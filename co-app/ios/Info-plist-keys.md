# Info.plist keys for GenSpot

Xcode 16 projects have no Info.plist file by default. Add these in the target's **Info** tab
(or as `INFOPLIST_KEY_...` build settings).

| Key | Type | Value |
|---|---|---|
| `NSCameraUsageDescription` (Privacy - Camera Usage Description) | String | Heme uses the camera and LiDAR to scan your house and place the generator. The scan stays on your phone. |
| `NSLocationWhenInUseUsageDescription` (Privacy - Location When In Use Usage Description) | String | Heme uses your location only to get the local wind forecast from the National Weather Service and to correct the compass to true north. Your location is not stored. |
| `CFBundleDisplayName` (Bundle display name) | String | Heme |
| `UIRequiredDeviceCapabilities` (Required device capabilities) | Array | `arkit` |
| `UISupportedInterfaceOrientations` | Array | `UIInterfaceOrientationPortrait` |
| `UIUserInterfaceStyle` (Appearance) | String | `Dark` |
| `UIApplicationSceneManifest_Generation` | Boolean | YES |
| `UILaunchScreen_Generation` | Boolean | YES |

These are exactly the `INFOPLIST_KEY_*` lines in the included `GenSpot.xcodeproj/project.pbxproj` (that project uses synchronized folders and already has them). eric's Mac project at `~/Documents/GenSpot` keeps its own project file: add any missing key there by hand, and never overwrite it with the included one.

Notes
- Without `NSCameraUsageDescription` the app crashes the moment the RoomPlan scan starts.
- The location key is needed: green only shows with the live National Weather Service forecast, and getting the forecast needs the phone's location (it also corrects the compass to true north). Without the key the app crashes when it asks for location.
- RoomPlan needs a LiDAR iPhone/iPad. The app already checks `RoomCaptureSession.isSupported` and falls back
  to the demo house, so do not add `lidar` as a required capability (that would hide the app from non-LiDAR
  phones and the Simulator still runs the demo). `arkit` is enough.
- No photo library or network keys are needed: nothing is uploaded and the scan is saved only in
  the app's own Documents folder. (If you later want the saved scan visible in the Files app, add
  `UIFileSharingEnabled` = YES and `LSSupportsOpeningDocumentsInPlace` = YES.)
- Deployment target: iOS 17.0. Interface: SwiftUI. Swift language mode: 5.
