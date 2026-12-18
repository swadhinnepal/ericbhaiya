# GenSpot pre-build audit

Written before the project's first compile. Five agents wrote parts of this app in parallel and
none of it has been through a compiler since the last merges.

Scope: all 29 Swift files under `ios/GenSpot/`, plus the Xcode project and `ios/GenSpotTests/`.
I own `Model/*.swift`, `Services/*.swift`, `App/AppState.swift` and fixed things there directly.
Everything in `Views/`, `App/Theme.swift`, `App/RootView.swift`, `App/GenSpotApp.swift` is reported
rather than edited, because another agent was rewriting those files while I worked. Their versions
change under me, so every line number for a `Views/` file is from the version with the mtime noted
next to it, and should be checked before a patch is pasted in.

Versions audited (mtime, local): `Theme.swift` 10:27, `IntroView.swift` 10:27, `PlaceGeneratorView`
10:25, `RoomEditorView`/`SafetyView`/`Airflow3DView` 10:24, `OpeningLabelView` 10:23, `ScanView`
10:19, `ResultsView` 10:15, `HomeView` 10:16, `RootView` 10:14, `ARPlaceView` 10:02,
`HouseScene3D` 09:59, `HouseSceneBuilder` 09:57, `HousePlanView` 09:52, `AirflowField` 09:39.

## Summary

| | count |
|---|---|
| Build-breakers found | 0 |
| Crash risks found | 5 (4 fixed here, 1 needs a patch in `Views/`) |
| Behaviour-rule violations | 2 (both fixed here) |
| Smells / things to watch | 9 |

No cross-file symbol mismatch was found. Checks that back that up are listed at the end.

---

## Crash risks

### 1. `Int(.infinity)` traps on three screens — FIXED (in my file)

**Severity: crash risk (certain crash, not a maybe).** `HouseModel.nearestOpeningDistance(from:)`
used to return `.infinity` when no opening is marked as leading outside, and three screens turn
that straight into an `Int`:

- `Views/ResultsView.swift:148` `let feet = Int((p.nearestOpeningMeters / 0.3048).rounded())`
- `Views/PlaceGeneratorView.swift:241` `let ft = Int((d / 0.3048).rounded())`
- `Views/ARPlaceView.swift:463` (same conversion for the AR distance tag)

`Int(Double.infinity)` is a runtime trap in Swift. A fresh install with a scan whose openings have
not been labelled yet would have crashed on the Results screen.

Fixed centrally so no `Views/` file had to be touched — `Model/HouseModel.swift:249,255-260`:

```swift
static let noOpeningDistance = 1_000.0
```

`nearestOpeningDistance` now filters non-finite distances and falls back to that sentinel. 1000 m is
past any yard, so every "is it at least 20 ft away?" test still answers the way infinity would.

**Follow-up (cosmetic, needs a `Views/` change): see item 10 below** — the screens now print
"3281 FT TO NEAREST OPENING" instead of crashing, which is wrong but harmless.

### 2. NaN wind direction into CoreGraphics — FIXED (in my file)

**Severity: crash risk.** `AirflowInputs.blowVector` fed `windFromDegrees` straight into `sin`/`cos`.
A NaN or infinite value from the weather service (a bad JSON field, a divide in a derived value)
produces a NaN `CGVector`, and NaN coordinates passed to SwiftUI `Canvas`/CoreGraphics abort with
`CGPathAddLineToPoint: no current point` style failures or an assertion in release.

`Model/Inputs.swift:16-26,37`: added `safeWindFromDegrees` (non-finite → 0, normalised to 0..<360),
used by `blowVector` and by the compass-letter lookup, whose `Int(...)` conversion also could not
have trapped on a NaN before.

### 3. `Int(peakPPM)` could trap — FIXED (in my file)

**Severity: crash risk.** `Views/ResultsView.swift:163,173` print `Int(worst.peakPPM)`. Both
predictors multiplied model output by factors; a NaN or a huge value traps the same way as item 1.

`Services/COPredictor.swift:34-38` adds `SafetyRules.displayPPM(_:)` (NaN → 0, clamped to
1 000 000), applied at `COPredictor.swift:87` and `CoreMLPredictor.swift:143`.

### 4. Unbounded zone grid on the main thread — FIXED (in my file)

**Severity: crash risk (watchdog kill) / hang.** Both predictors walked the yard in fixed 1.5 m
steps over `house.buildingBounds` inset by a margin. One stray far-away wall (a scan artefact 500 m
out is normal for LiDAR) makes that millions of cells, each running a plume evaluation, on the main
thread from `runPrediction()`. iOS kills an app that blocks the main thread at launch/transition.

`Services/COPredictor.swift:40-50` adds `SafetyRules.maxZoneCells = 4_000` and
`SafetyRules.zoneStep(for:wanted:)`, which grows the cell size until the grid fits the cap. Used at
`COPredictor.swift:167` and `CoreMLPredictor.swift:262`, each with a
`guard step.isFinite, step > 0 else { return [] }`.

### 5. `MainActor.assumeIsolated` inside a RealityKit scene subscription — NEEDS A PATCH

**File: `Views/ARPlaceView.swift:396-404` (version of 10:02). Severity: crash risk.**

```swift
updateSubscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
    MainActor.assumeIsolated {
```

`assumeIsolated` is not a request — it traps with "Incorrect actor executor assumption" if the
closure ever runs off the main thread. RealityKit's `SceneEvents.Update` is delivered on the render
loop, which is the main thread in practice today, but that is a bet, and the instruction for this
audit was to leave no bets in the code. The safe form behaves identically when the assumption holds:

```swift
updateSubscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
    let tick = { @MainActor in
        guard let self else { return }
        self.timeSinceLastCheck += event.deltaTime
        if self.timeSinceLastCheck >= 0.1 {
            self.timeSinceLastCheck = 0
            self.updateAim()
        }
    }
    if Thread.isMainThread { MainActor.assumeIsolated(tick) } else { Task { @MainActor in tick() } }
}
```

The minimal version, if the closure body should not be restructured, is to replace the single line
`MainActor.assumeIsolated {` with `Task { @MainActor in` — that is always safe, at the cost of one
run-loop hop per tick (the tick is throttled to 10 Hz anyway, so this is not a performance concern).

---

## Behaviour rules

### 6. "Lower" was possible with no known way for air to get in — FIXED (in my file)

**Severity: wrong answer on a safety screen.** If a scan had no opening marked as leading outside,
`nearestOpeningDistance` returned infinity, every room passed the 20 ft test, and the app showed
"LOWER PREDICTED CO" for a house it knew nothing about. That is exactly the failure mode the "never
says safe" rule exists to prevent.

Both predictors now gate on `let airWayIn = !house.outsideOpenings.isEmpty`
(`COPredictor.swift:84`, `CoreMLPredictor.swift:195`); with no such opening every room is
`.cantTell`, the overall level is `.cantTell`, and the headline says so:

> "Can't tell: no window, door or vent is marked as leading outside. Check the openings on the Scan screen."

`overall` was also rewritten from a ternary chain over a trailing closure
(`rooms.contains { … } ? .higher : …`) into an explicit `if`/`else`
(`COPredictor.swift:97-103`, `CoreMLPredictor.swift:210-216`). The ternary parses, but
trailing-closure-then-`?` is the kind of thing that only a compiler settles, and this has never
been compiled.

### 7. The yard map painted a "clean" green area from nothing — FIXED (in my file)

`zoneGrid` now returns `[]` unless there is at least one outside opening and at least one room
(`COPredictor.swift:159`, `CoreMLPredictor.swift:256`). Before, with no openings the plume had
nothing to flow toward and the whole yard came back low, i.e. green.

Rules re-checked and holding: the word "safe" appears nowhere user-facing (only in three code
comments); nothing inside 6.1 m of an outside opening can be `.lower` (`SafetyRules.level` hard-caps
it, and `SafetyRules.cpscFloorMeters` is the only place 6.1 is written); `nearestOpeningDistance`
counts `outsideOpenings` only; `CoreMLPredictor.predict` catches and falls back to
`PlaceholderPredictor`, and `AppState.predictor` is the placeholder today in any case.

---

## Smells and things to watch

### 8. Saved scan was never restored at launch — FIXED (in my file)

Not a crash: `ScanStore.loadHouse()` existed and was called by nobody, so the app forgot the user's
house on every launch and the "SAVED ON THIS PHONE" badge never appeared.
`App/AppState.swift:65-80` now restores it in `init()` and places the generator 25 ft off the south
side of the restored building. `runPrediction()` is deliberately **not** called in `init()`, so the
intro animation still gets a cheap launch.

### 9. `UnlitMaterial.blending` — VERIFY ON FIRST BUILD

**`Views/ARPlaceView.swift:642`.** `m.blending = .transparent(opacity: .init(floatLiteral: opacity))`
is the only API call in the app I could not fully confirm for iOS 17. If the compiler rejects it,
the fix is `m.blending = .transparent(opacity: .init(scale: opacity))`; if `PhysicallyBasedMaterial`
is required instead, the whole helper can be replaced with
`UnlitMaterial(color: color.withAlphaComponent(CGFloat(opacity)))`, which loses the additive look
but compiles everywhere.

### 10. "3281 FT TO NEAREST OPENING" — NEEDS A PATCH (cosmetic)

Follow-up to item 1. With the sentinel in place the screens no longer crash, but they print a silly
number. Patch for `Views/ResultsView.swift` (10:15 version), line 148 and the two tags at 180-181:

```swift
// replace line 148
let hasOpening = p.nearestOpeningMeters < HouseModel.noOpeningDistance
let feet = Int((p.nearestOpeningMeters / 0.3048).rounded())
// replace the first Tag at 180-181
Tag(text: hasOpening ? "\(feet) FT TO NEAREST OPENING" : "NO OPENING MARKED AS LEADING OUTSIDE",
    color: !hasOpening ? Theme.amber
        : (p.nearestOpeningMeters < SafetyRules.cpscFloorMeters ? Theme.danger : Theme.ice))
```

The accessibility label at line 189 needs the same branch. The matching spot in
`Views/PlaceGeneratorView.swift:239-247` is `distanceTag`; the same `d < HouseModel.noOpeningDistance`
test applies there, and `Views/ARPlaceView.swift:463` as well.

### 11. Ground CO picture is painted pixel by pixel on the main thread

**`Views/Components/HouseSceneBuilder.swift:129-156`.** The field is `fieldPixels` squared
(`HouseSceneBuilder.swift:66-72`: 96 for `.full`, 64 for `.light`), and each pixel is one
`ctx.fill(CGRect(x: col, y: row, width: 1, height: 1))` CoreGraphics call — 9216 CG fills per scene
rebuild, synchronously. The maths per pixel is cheap (`AirflowField.swift:106-128` is closed-form),
the CG call overhead is not. Expect a visible hitch when Results builds its scene. If it is bad,
write into a pixel buffer and make one `CGImage` at the end, or drop `.full` to 64.

### 12. `CoreMLPredictor.zoneGrid` rebuilds the feature scene per cell per room

`Services/CoreMLPredictor.swift:256-300` calls `featureBuilder.features(...)` once for every
(cell × room) pair. With the cell cap from item 4 that is up to 4000 × rooms full `FeatureScene`
constructions. It is dead code today (see item 13), but it must not go live as written.

### 13. Core ML is unreachable dead code

Nothing in the app conforms to `RoomFeatureBuilding`, and `GenSpotCO.mlmodelc` is not in the bundle,
so `CoreMLPredictor` cannot be constructed and `AppState.predictor` is hard-coded to
`PlaceholderPredictor()`. I left it that way on purpose: wiring it up with no model present adds
risk and changes nothing a user sees. The "falls back to the placeholder" rule holds trivially.
`ios/parity/CoreMLPredictor.model-thread-draft.swift.txt` sits outside the compiled group, so it
cannot break the build.

### 14. The test target is not in the Xcode project

`project.pbxproj` has exactly one `PBXNativeTarget` (GenSpot). `GenSpotTests/FeatureParityTests.swift`
will not compile or run tomorrow, so the parity suite proves nothing until a test target is added.
The silver lining is that its `import XCTest` cannot break the app build either. I verified the
parity numbers another way instead — see the checks section.

### 15. Reference type in `@State`

**`Views/Components/HousePlanView.swift:25`** `@State private var sim = FlowSimulation()`.
`FlowSimulation` is a class, so `@State` holds the reference and SwiftUI will not see mutations;
it also gets re-created in ways `@StateObject` would not. It happens to work here because the
simulation is read inside a `TimelineView`/`Canvas` that redraws on its own clock. Prefer
`@StateObject` (and `ObservableObject` on `FlowSimulation`) or make it a struct.

### 16. `FileManager … [0]` force index

**`Views/ScanView.swift:605-607`** `FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]`.
Always non-empty on iOS, so this will not fire; `.first!` or a `guard` would read better.
Listed only so nobody thinks it was missed.

### 17. `Task.detached` capturing a `CapturedRoom`

**`Views/ScanView.swift:486`.** Under Swift 5 language mode (the project is `SWIFT_VERSION = 5.0`,
with no `SWIFT_STRICT_CONCURRENCY` setting, i.e. minimal) the non-`Sendable` capture is a warning,
not an error. It becomes an error if anyone flips the project to Swift 6. Same for the
`await MainActor.run { … }` captures of views elsewhere.

### 18. `DispatchQueue.main.asyncAfter` calling `@MainActor` work

`Views/IntroView.swift:61` and `Views/ResultsView.swift:77`. Correct at runtime (the work really is
on the main queue), warning-prone under stricter concurrency. `Task { @MainActor in … }` is the
modern spelling. `IntroView.finish()` is idempotent (`IntroView.swift:75-79` guards on `done`), so
the belt-and-braces timer firing after the tap gesture is harmless — that one was checked, not
assumed.

---

## Checks that were run (and what they proved)

1. **Symbol index, declarations vs uses.** A script walked every `.swift` file, collected type and
   member declarations, and compared them with every `Type.member` reference. The only unmatched
   references are `.self` and `CaseIterable`-synthesized `.allCases`. Specifically confirmed present
   and used consistently: `HouseModel.ScanMode`/`scanMode`, `OpeningKind.archway`/`.hallway`,
   `Opening.leadsOutside`/`isLabeled`/`isOpen`/`openArea`, `Wall.facesOutside`/`isExterior`,
   `Room.floorZ`/`ceilingHeight`, `HouseModel.garageRects`/`buildingBounds`/`outsideOpenings`/
   `unlabeledOpenings`, `ScanConverter.convert(_:mode:)`/`houseModel(from:mode:)`, `HouseScene3D`/
   `HouseSceneOptions`/`HouseSceneBuilder`/`HouseSceneQuality`, `AppState.airflowInputs` (declared in
   an `extension AppState` at the bottom of `Views/Components/HouseScene3D.swift:434-449`, which is
   easy to miss), `refreshWeather`/`hourly`/`weatherSource`, `COPredictor` + `PlaceholderPredictor` +
   `CoreMLPredictor`, `RoomFeatures`, `PlumeModel`, `WeatherService`.
2. **Every `state.` member against `AppState`'s declarations, plus `SafetyRules.`, `ScanStore.`,
   `HouseModel.`, `Prediction.`, `RoomPrediction.`, `WeatherService.`** — no misses.
3. **Every `Theme.*`, `Theme.Space.*`, `Theme.Corner.*` and `.gsXxx` font token** against the
   10:27 `Theme.swift` — all present. Every call site of `GlowButton`, `Tag`, `RiskBadge`,
   `SectionLabel`, `GlowCard`, `SkeletonBox`, `EmptyStateCard`, `ProgressLine`, `PressableStyle`
   passes its labels in declaration order, which the memberwise initialiser requires.
4. **Every leading-dot enum case** (`case .x`, `== .x`) against declared cases; the remainder are
   SDK enums (`ScenePhase`, `CLAuthorizationStatus`, `UIGestureRecognizer.State`,
   `CapturedRoom.Section.Label`).
5. **Duplicate declarations.** Only `CodingKeys` ×4 (distinct nested scopes in `HouseModel.swift`),
   `Haptics` ×2 (`#if canImport(UIKit)` / `#else` in `Theme.swift`), `Properties` ×2 (nested in two
   different private structs in `WeatherService.swift`). All legal.
6. **Brace, paren and bracket balance for all 29 files** (strings and comments stripped), run after
   every edit — nothing was left half-saved while files were being rewritten in parallel.
7. **Codable.** `HouseModel`, `Wall`, `Opening`, `Room` each declare `CodingKeys` covering exactly
   their stored properties (`rect` is computed), so the synthesized `encode(to:)` stays symmetric
   with each hand-written `init(from:)`. Every field added today decodes with `decodeIfPresent` and
   a default (`garageRects → []`, `scanMode → .indoor`, `facesOutside → isExterior`, `isOpen →
   false`, `openArea → 0`, `leadsOutside → !kind.isInteriorByDefault`, `isLabeled → false`,
   `floorZ → 0`, `ceilingHeight → 2.44`, `isBedroom → false`, `id → UUID()`), so an old
   `house_plan.json` still decodes and unknown keys are ignored. `CGPoint`/`CGSize`/`CGRect`/
   `CGVector` are all `Codable` on Apple platforms. The one thing that can throw is an unknown
   `kind` raw value, and `loadHouse()` returns nil on a throw, which falls back to the demo house.
8. **Numerical parity with the Python reference.** I transcribed the Swift `PlumeModel.coAtOpenings`,
   `FeatureScene`, and `RoomFeatures.scene(for:)`/`modelRect`/`buildingRect`/`extWallPieces`/
   `effectiveOpenArea`/`openingCentreZ`/`compassDegrees`/`modelGenerator` into Python and ran them
   against `ios/parity/parity_cases.json`: **4107 numbers checked, 0 mismatches** at 1e-6. This
   covers the new `floorZ`/`ceilingHeight`/`garageRects`/`leadsOutside` code paths. Worth knowing:
   the fixtures only use `window`/`door`/`vent` openings, so the new `.archway`/`.hallway` handling
   in `effectiveOpenArea`/`openingCentreZ` is a superset of what Python does and is untested by
   parity — consistent, but not proven.
9. **Loop termination.** Walked `splitByFloor`'s run-merging `while runs.count > 1` (one run leaves
   per iteration; the `k == 0` and `k == count-1` boundaries check out), `Grid.spread`'s BFS,
   `Grid.draw` (`steps = min(200_000, …)`), `trimmedSpan`, `streamlines`'
   `while air.count < … && tries < …`, `IntroView.drawStreamlines`' `while x < headX` (monotonic and
   NaN-safe), and both `zoneGrid` loops. No unbounded loop exists; the generator-placement walk is
   the `Grid`/`streamlines` pair and both are capped.
10. **Framework API truth-check for iOS 17**, symbol by symbol, across RoomPlan (`floors`,
    `sections`, `Section.label`/`.center`/`.story`, `polygonCorners`, both delegate protocols,
    `RoomCaptureSession.isSupported`, `export(to:)`), SceneKit (`SCNGeometryElement(indices:
    primitiveType:)` with `.line`/`.triangles`, `SCNGeometrySource(textureCoordinates:)`,
    `unprojectPoint`, `SCNText.font`, `SCNBillboardConstraint`, `enumerateHierarchy`), CoreML
    (`MLModel(contentsOf:configuration:)`, `MLDictionaryFeatureProvider`, `MLArrayBatchProvider`,
    `metadata[.creatorDefinedKey]`), CoreLocation (instance `authorizationStatus`) and RealityKit
    (`raycast(from:allowing:alignment:)`, `MeshResource.generateText`, `AnchorEntity`). All present
    on iOS 17. The single remaining doubt is item 9.
11. **Simulator build.** Every UIKit symbol in `ARPlaceView.swift` (which has no `import UIKit` of
    its own — it gets UIKit through `import ARKit`) sits inside `#if !targetEnvironment(simulator)`,
    and `ARPlaceView` itself is declared outside the conditional with both branches inside it, so a
    simulator build still has the type. `RoomPlan` is behind `#if canImport(RoomPlan)` in both
    `ScanConverter.swift` and `ScanView.swift`. A simulator build should compile.
12. **Project settings.** `PBXFileSystemSynchronizedRootGroup path = GenSpot`, so new files such as
    `IntroView.swift` are compiled automatically with no pbxproj edit. `IPHONEOS_DEPLOYMENT_TARGET =
    17.0`, `SWIFT_VERSION = 5.0`, camera and when-in-use location usage strings present (so
    `OneShotLocator`'s Info.plist guard passes), `UIRequiredDeviceCapabilities = arkit`. No stray
    draft or `.swift.txt` file sits inside the synchronized group.
