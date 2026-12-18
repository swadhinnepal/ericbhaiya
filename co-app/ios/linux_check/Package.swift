// swift-tools-version:5.9
// LINUX CHECK HARNESS for Heme (GenSpot). Not part of the app. Swift 5 language mode (matches SWIFT_VERSION = 5.0).
import PackageDescription

// On Apple platforms `import Foundation` also brings CoreGraphics (CGVector) and Combine
// (ObservableObject/@Published). Mimic that with implicit imports of the shim modules.
let implicit: [SwiftSetting] = [.unsafeFlags(["-Xfrontend", "-import-module", "-Xfrontend", "CoreGraphics",
                                               "-Xfrontend", "-import-module", "-Xfrontend", "Combine",
                                               "-Xfrontend", "-import-module", "-Xfrontend", "FoundationNetworking"])]
let package = Package(
  name: "HemeLinuxCheck",
  targets: [
    .target(name: "CoreGraphics", path: "Sources/CoreGraphics"),
    .target(name: "Combine", path: "Sources/Combine"),
    .target(name: "CoreML", path: "Sources/CoreML"),
    .target(name: "CoreLocation", path: "Sources/CoreLocation"),
    .target(name: "UserNotifications", path: "Sources/UserNotifications"),
    .target(name: "simd", path: "Sources/simd"),
    .target(name: "SwiftUI", dependencies: ["CoreGraphics", "Combine"], path: "Sources/SwiftUI"),
    .target(name: "GenSpot",
            dependencies: ["CoreGraphics", "Combine", "CoreML", "CoreLocation", "UserNotifications", "simd", "SwiftUI"],
            path: "Sources/GenSpot", swiftSettings: implicit),
    .testTarget(name: "GenSpotTests", dependencies: ["GenSpot", "CoreGraphics", "Combine"],
                path: "Tests/GenSpotTests", swiftSettings: implicit),
  ]
)
