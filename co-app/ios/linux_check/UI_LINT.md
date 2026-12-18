# UI lint (F2-E, Dec 18 2026): symbol and label check for the SwiftUI files

The Linux check compiles 30 app files and skips 27 (Views/*, GenSpotApp, RootView, Theme).
`ui_lint.py` checks those 27 against an index of every app declaration (278 types, their stored
properties in order for memberwise inits, explicit inits, methods, static members, enum cases,
extensions) built with tree-sitter-swift. Report only: it changes nothing in the app.

```
W=/home/user/lc_x bash linux_check/run.sh --no-test          # writes $W/logs/files.txt
/home/user/.graphify-venv/bin/python -I linux_check/ui_lint.py --files $W/logs/files.txt \
    --calibrate --show-unjudged --old sync_stage/GenSpot      # paths relative to co-app/ios
```

## Result on the tree as of Dec 18 (after F1 and F2 packages)

| check | UI files (27) | compiled files (30, calibration) |
|---|---|---|
| parse errors (braces, syntax) | 0 | 0 |
| argument labels / missing arguments | 0 | 0 |
| member exists (typed receivers, bare names) | 0 | 0 |
| APIs newer than iOS 17 | 0 | - |
| `.onChange(of:)` one-parameter closure | 0 | - |
| View static members used by tests are `nonisolated` | 0 of 18 uses | - |
| `Int(...)` of a float with no `isFinite` in the same function | 7 (all checked by hand, below) | - |

**No build break found.** Calls judged in the UI files: 382 initialisers of app types, 724 method
calls and 2,153 member accesses on values whose app type the lint worked out, 441 bare calls of app
methods, 102 modifier-style calls by name (`.alarmInset(...)`), 8,782 bare names looked up.

**Sensitivity check.** 21 errors were put into a scratch copy (wrong label on ScreenTitle,
MonoCaption, QuietLink with no title, GlowButton arguments out of order, HemeLinkRow, TopGlow with
an argument, RiskBadge, `.alarmInset(edge:)`, renamed AppState members and methods, a misspelt
`@State` name, `state` used in HowItWorksView where it isn't declared, HemeFacts/Theme/Prediction/RiskLevel
members, SpotHeat static labels, a View static used by a non-@MainActor test without
`nonisolated`). The lint caught all 21.

**By hand** (every hunk changed since the sync_stage snapshot, 07:20): ARPlaceView, Airflow3DView,
HouseScene3D, HouseSceneBuilder, HousePlanView, SpotMapView, HistoryView, HomeView, HowItWorksView
(new), OpeningLabelView, PlaceGeneratorView, ResultsView, RoomEditorView, SafetyView, ScanView. All
initialiser labels match Theme.swift (ScreenTitle `title:caption:`, MonoCaption `_:color:`,
QuietLink `title:color:hint:action:`, HemeLinkRow `spacing:content:`, Hairline/TopGlow `()`,
AlarmReminder `()`), `.alarmInset()` / `.alarmInset(.top)` / `.alarmInset(background:)` match
`alarmInset(_:background:)`. GraphicsContext.ResolvedText in SpotMapView (resolve, measure(in:),
draw(_:at:anchor:), the labelled tuple filled from an unlabelled one) is valid. AppState is only
ever `@EnvironmentObject` / `.environmentObject(state)` (an ObservableObject; no `@Bindable`,
`@Observable` or `@Environment(AppState.self)` anywhere). `if let (i, j) = cell(...)` and
`nonisolated static let` in a View struct were compiled with Swift 6.1 here: both build. The
DynamicTypeSize case names in `planLabelScale` are Apple's. No iOS 17-only or iOS 18 API is used.

## Runtime notes (not build breaks): Int(...) of a Double

`Int(x)` traps when x is NaN or infinite. None of the 7 can trap with the values the app makes:

| file:line | value | why it is finite | owner |
|---|---|---|---|
| Views/Components/HouseScene3D.swift:379 | nearest outline point / 0.3 | clamps the generator position into the outline box; finite while the generator position is (low risk: a NaN position would pass through) | F1-F |
| Views/Components/HouseSceneBuilder.swift:1028 | heat * 3 | heat = `max(0, min(1, ppm/100))`, which returns 1 for NaN | F1-H / 7b-4 |
| Views/Components/SpotMapView.swift:203 | yard side / metresPerFoot | YardExtent is clamped on load and save (low risk: the in-memory value is not re-clamped) | F1-C / F2-A |
| Views/Components/SpotMapView.swift:435, 467 | building width, height / ft | SpotHeat.buildingBox falls back to a 10 m box when not finite | F1-C / F2-A |
| Views/GeneratorLookupView.swift:348 | typed watts | only values in GeneratorSetup.wattsRange are stored | - |

Suggested one-line hardening if wanted (no fix made): `guard o.x.isFinite, o.y.isFinite else { return }`
before HouseScene3D.swift:379, and `let m = yard.metres(on: edge); let feet = m.isFinite ? Int((m / SpotHeat.metresPerFoot).rounded()) : 0`
at SpotMapView.swift:203.

## What only Xcode can tell

- Types: argument types, generic constraints, result-builder content (`@ViewBuilder` bodies with
  `if`/`ForEach`), opaque `some View` return types, type-checker time-outs on long modifier chains.
- Framework calls: labels and members of SwiftUI, UIKit, SceneKit, ARKit, RoomPlan and Charts
  (2,524 method calls on values the lint cannot type: modifier chains, closure parameters,
  Optional/array values), and availability of framework APIs beyond the short iOS 18 list.
- Implicit members (`.leading`, `.gsTag`, `.safety`) need the contextual type; the lint does not judge them.
- Access control (private memberwise inits), actor isolation and Sendable diagnostics in the
  Views (with the iOS 18 SDK every View member is @MainActor), deprecation warnings.
- Asset names, SF Symbol names, fonts (`HemeFonts`) and Info.plist keys.
- Code inside `#if canImport(RoomPlan/ARKit)` in compiled files (lint calibrated on it: 0 findings).

## Owners of the files checked (for routing a future finding)

F1-A HowItWorksView, SafetyView, HomeView · F1-C / F2-A ResultsView, SpotMapView · F1-F HousePlanView,
Airflow3DView, HouseScene3D, ARPlaceView · F1-H / 7b-4 PlaceGeneratorView, HouseSceneBuilder,
HistoryView · F1-I RoomEditorView · 7b-4 ScanView, OpeningLabelView.
