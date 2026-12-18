import SwiftUI
import UIKit

/// Step 2: put the generator where you'd run it, in a real 3D view of your house and yard.
///
/// Two ways to touch the scene, chosen with the picker above it:
///   - MOVE GENERATOR: one finger anywhere on the ground puts the generator there; two
///     fingers turning point the exhaust; two fingers pinching zoom in and out.
///   - LOOK AROUND: one finger turns the camera, two fingers zoom and pan (SceneKit's own
///     camera control). The generator stays where it is.
/// Keeping them apart means a drag never has to guess whether you meant to move the
/// generator or to look at it from another side.
///
/// Tonight's weather is here too: live from the National Weather Service, or set by hand.
struct PlaceGeneratorView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.scenePhase) private var scenePhase

    @State private var showAR = false
    @State private var showRoomEditor = false
    @State private var showManualWeather = false   // "Adjust manually" starts folded up
    @State private var tool: HouseSceneTool = .moveGenerator
    @State private var flatPlan = false            // the old top-down plan, as an option
    @State private var isDraggingGenerator = false // a finger is moving the generator
    @State private var liveEdit = false            // a slider is being dragged
    @State private var onScreen = true

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: Theme.Space.md) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Place the generator").font(.gsTitle)
                        Text(subtitle)
                            .font(.gsTag)
                            .foregroundStyle(Theme.dim)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: Theme.Space.sm)
                    distanceTag
                }
                .padding(.horizontal, Theme.Space.xl)

                viewControls
                    .padding(.horizontal, Theme.Space.xl)

                // The 3D scene is the point of this screen, so it gets a fixed, generous share
                // of the height. Everything else scrolls underneath it, so a long weather card
                // or a labelling nudge can never squeeze the scene down to a strip.
                sceneBlock
                    .frame(height: sceneHeight(for: geo.size.height))
                    .padding(.horizontal, Theme.Space.sm)

                ScrollView {
                    VStack(spacing: Theme.Space.md) {
                        if labellingNote != nil {
                            labellingButton
                        }
                        NorthNudge()
                        weatherCard
                        controls
                        linksRow
                    }
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.bottom, Theme.Space.sm)
                }
                .scrollIndicatorsFlash(onAppear: true)
                .scrollBounceBehavior(.basedOnSize)

                GlowButton(title: "Predict CO", systemImage: "wind",
                           hint: "Works out where the CO would go, and opens the Results screen") {
                    lightTap()
                    state.runPrediction()
                    state.step = .results
                }
                .padding(.horizontal, Theme.Space.xl)
            }
            .padding(.top, Theme.Space.md)
        }
        .onAppear {
            onScreen = true
            state.runPrediction()
        }
        .onDisappear { onScreen = false }
        // the finger lifted after moving the generator: tick, then work the airflow out again
        .onChange(of: isDraggingGenerator) {
            if !isDraggingGenerator {
                lightTap()
                state.runPrediction()
            }
        }
        .fullScreenCover(isPresented: $showAR) {
            ARPlaceView().environmentObject(state)
        }
        .sheet(isPresented: $showRoomEditor) {
            RoomEditorView().environmentObject(state)
        }
    }

    /// About 45% of the screen for the scene, never less than 250 pt.
    private func sceneHeight(for total: CGFloat) -> CGFloat {
        max(250, total * 0.45)
    }

    /// Rooms & windows on the left, AR on the right.
    private var linksRow: some View {
        HStack {
            Button {
                showRoomEditor = true
            } label: {
                Label("Rooms & windows", systemImage: "square.grid.2x2")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(Theme.ice)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint(Text("Rename rooms, mark bedrooms, set north, and say what each opening is"))
            Spacer()
            Button {
                showAR = true
            } label: {
                Label("Place in AR", systemImage: "arkit")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(Theme.amber)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint(Text("Stand at a house corner and place the generator through the camera"))
        }
    }

    // MARK: the 3D scene

    @ViewBuilder
    private var sceneBlock: some View {
        if flatPlan {
            HousePlanView(showFlow: true, showZone: false, editable: true)
        } else {
            HouseScene3D(inputs: state.airflowInputs,
                         options: sceneOptions,
                         generator: $state.generator,
                         isDragging: $isDraggingGenerator)
                .background(Theme.background)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Corner.card))
                .overlay(RoundedRectangle(cornerRadius: Theme.Corner.card).stroke(Theme.hairline, lineWidth: 0.5))
                .overlay(alignment: .bottomLeading) {
                    Text(hint)
                        .font(.gsTag)
                        .foregroundStyle(Theme.dim)
                        .padding(Theme.Space.sm)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                // VoiceOver cannot see inside a 3D scene, so describe it and say what to do.
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("3D view of your house and yard with the generator in it"))
                .accessibilityHint(Text(hint))
        }
    }

    private var sceneOptions: HouseSceneOptions {
        var o = HouseSceneOptions()
        o.quality = .light                  // rebuilt every time the generator is dropped
        o.showCOField = true
        o.showZone = false
        o.editableGenerator = true
        o.tool = tool
        o.camera = .orbit
        o.isActive = onScreen && scenePhase == .active
        o.liveEdit = liveEdit
        return o
    }

    private var hint: String {
        tool == .moveGenerator
            ? "drag on the ground to move it · two fingers to turn the exhaust or zoom"
            : "drag to orbit · pinch to zoom"
    }

    private var subtitle: String {
        if state.usingDemoHouse { return "DEMO HOUSE · scan yours on the Scan tab" }
        return state.house.scanMode == .indoor ? "YOUR HOUSE · INDOOR SCAN" : "YOUR HOUSE · OUTDOOR SCAN"
    }

    /// The picker that says what a drag does, and the flat-plan switch.
    private var viewControls: some View {
        HStack(spacing: Theme.Space.sm) {
            Picker("Touch", selection: $tool) {
                Text("Move generator").tag(HouseSceneTool.moveGenerator)
                Text("Look around").tag(HouseSceneTool.lookAround)
            }
            .pickerStyle(.segmented)
            .disabled(flatPlan)
            .accessibilityLabel(Text("What a drag does"))
            .accessibilityHint(Text("Move generator puts it where you drag. Look around turns the camera instead."))

            Button {
                withAnimation(.easeInOut(duration: 0.2)) { flatPlan.toggle() }
            } label: {
                Label(flatPlan ? "3D" : "Flat plan", systemImage: flatPlan ? "cube" : "map")
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.ice)
                    .lineLimit(1)
                    .padding(.horizontal, Theme.Space.md)
                    .frame(minHeight: 44)
                    .overlay(Capsule().stroke(Theme.ice.opacity(0.6), lineWidth: 0.8))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(Text(flatPlan ? "Switch to the 3D view" : "Switch to the flat plan"))
        }
    }

    /// Nudge to go and say what each opening is, when the scan left some unlabelled.
    private var labellingNote: String? {
        let unlabelled = state.house.unlabeledOpenings.count
        guard unlabelled > 0 else { return nil }
        let word = unlabelled == 1 ? "opening is" : "openings are"
        return "\(unlabelled) \(word) not labelled yet. Air only comes in through the ones that lead outside."
    }

    /// The nudge, as a button that actually takes you there.
    @ViewBuilder private var labellingButton: some View {
        if let note = labellingNote {
            Button {
                showRoomEditor = true
            } label: {
                HStack(spacing: Theme.Space.sm) {
                    Image(systemName: "questionmark.circle.fill")
                    Text(note)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                }
                .font(.gsCaption)
                .foregroundStyle(Theme.amber)
                .padding(.vertical, Theme.Space.sm)
                .padding(.horizontal, Theme.Space.md)
                .frame(minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Corner.control)
                        .fill(Theme.amber.opacity(0.12))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Corner.control)
                            .stroke(Theme.amber.opacity(0.5), lineWidth: 0.5))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint(Text("Opens rooms and openings, so you can say what each one is"))
        }
    }

    private var distanceTag: some View {
        let d = state.house.nearestOpeningDistance(from: state.generator.position)
        let hasOpening = d < HouseModel.noOpeningDistance
        let ft = Int((min(d, HouseModel.noOpeningDistance) / 0.3048).rounded())
        let tooClose = hasOpening && d < SafetyRules.cpscFloorMeters
        // Under 20 ft it says so in words, not just in red: colour is never the only signal.
        return VStack(alignment: .trailing, spacing: 2) {
            Tag(text: hasOpening ? "\(ft) FT TO NEAREST OPENING" : "NO OPENING MARKED AS LEADING OUTSIDE",
                color: !hasOpening ? Theme.amber : (tooClose ? Theme.danger : Theme.ice))
            if tooClose {
                Tag(text: "UNDER THE 20 FT MINIMUM", color: Theme.danger)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(!hasOpening
            ? "No opening is marked as leading outside, so GenSpot can't tell yet."
            : (tooClose
                ? "\(ft) feet to the nearest opening that leads outside. That is under the 20 foot CPSC minimum."
                : "\(ft) feet to the nearest opening that leads outside.")))
    }

    // MARK: Haptics

    /// A small "tick" you can feel.
    @MainActor
    private func lightTap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: Tonight's weather

    private var weatherCard: some View {
        GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                HStack {
                    SectionLabel("TONIGHT'S WEATHER")
                    Spacer(minLength: Theme.Space.sm)
                    liveWeatherButton
                }

                HStack(alignment: .center, spacing: Theme.Space.sm) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(windLine)
                            .font(.system(.callout, design: .monospaced).weight(.semibold))
                            .foregroundStyle(Theme.ice)
                            .shadow(color: Theme.ice.opacity(0.6), radius: 5)
                        Text(detailLine)
                            .font(.gsTag)
                            .foregroundStyle(Theme.dim)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: Theme.Space.xs)
                    if state.hourly.count > 1 {
                        sparklineBlock
                    }
                }

                HStack(alignment: .firstTextBaseline) {
                    Text(sourceLine)
                        .font(.gsTag)
                        .foregroundStyle(Theme.dim)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: Theme.Space.sm)
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showManualWeather.toggle() }
                    } label: {
                        HStack(spacing: Theme.Space.xs) {
                            Image(systemName: "chevron.right")
                                .rotationEffect(.degrees(showManualWeather ? 90 : 0))
                            Text("Adjust manually")
                        }
                        .font(.gsCaption)
                        .foregroundStyle(Theme.amber)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(Text("Adjust the weather by hand"))
                    .accessibilityHint(Text(showManualWeather ? "Hides the sliders" : "Shows the wind and temperature sliders"))
                }

                if let message = state.weatherMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.gsCaption)
                        .foregroundStyle(Theme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if showManualWeather {
                    manualWeatherSliders
                }
            }
        }
    }

    private var liveWeatherButton: some View {
        Button {
            state.refreshWeather()
        } label: {
            HStack(spacing: 5) {
                if state.isLoadingWeather {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Theme.ice)
                } else {
                    Image(systemName: "location.fill")
                }
                Text("Use live weather")
            }
            .font(.system(.caption, design: .rounded).weight(.semibold))
            .foregroundStyle(Theme.ice)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, Theme.Space.md)
            .frame(minHeight: 44)               // big enough to tap
            .overlay(Capsule().stroke(Theme.ice.opacity(0.6), lineWidth: 0.8))
            .shadow(color: Theme.ice.opacity(0.5), radius: 6)
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .disabled(state.isLoadingWeather)
        .accessibilityLabel(Text("Use live weather"))
        .accessibilityHint(Text("Sends your rounded location to the National Weather Service once, and uses the worst of the next 8 hours"))
    }

    /// e.g. "Wind 1.8 m/s from SW"
    private var windLine: String {
        let w = state.weather
        return "Wind \(String(format: "%.1f", w.windSpeed)) m/s from \(w.windFromCompass)"
    }

    /// e.g. "4 mph · 2°C / 36°F · worst of next 8 h"
    private var detailLine: String {
        let w = state.weather
        let mph = Int((w.windSpeed / 0.44704).rounded())
        let c = Int(w.outdoorTempC.rounded())
        let f = Int((w.outdoorTempC * 9 / 5 + 32).rounded())
        let base = "\(mph) mph · \(c)°C / \(f)°F"
        return state.weatherSource == nil ? base + " · set by hand" : base + " · worst of next 8 h"
    }

    /// Where the numbers came from.
    private var sourceLine: String {
        if state.isLoadingWeather { return "Getting your location and the forecast…" }
        if let source = state.weatherSource { return source }
        if !state.hourly.isEmpty { return "Set by hand · chart shows the forecast" }
        return "Sends your location to weather.gov once. Not saved."
    }

    /// The tiny glowing wind chart, with the first and last hour under it.
    private var sparklineBlock: some View {
        let speeds = state.hourly.map(\.windSpeed)
        let lightest = speeds.min() ?? 0
        return VStack(spacing: 2) {
            WindSparkline(speeds: speeds)
                .frame(width: 104, height: 26)
            HStack {
                Text(hourLabel(state.hourly.first?.start))
                Spacer()
                Text(hourLabel(state.hourly.last?.start))
            }
            .font(.system(size: 9, design: .monospaced))
            .foregroundStyle(Theme.dim)
        }
        .frame(width: 104)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wind for the next \(speeds.count) hours. Lightest: \(String(format: "%.1f", lightest)) meters per second.")
    }

    private func hourLabel(_ date: Date?) -> String {
        guard let date else { return "" }
        return date.formatted(.dateTime.hour())     // e.g. "9 PM"
    }

    /// The hand sliders, shown when "Adjust manually" is open.
    private var manualWeatherSliders: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            // The label sits above its slider, so the slider gets the full width of the card.
            // That makes it much easier to drag, and it still fits with big text turned on.
            sliderRow(title: "Wind \(String(format: "%.1f", state.weather.windSpeed)) m/s",
                      label: "Wind speed",
                      value: String(format: "%.1f meters per second", state.weather.windSpeed),
                      binding: $state.weather.windSpeed, range: 0.3...10)
            sliderRow(title: "Wind from \(Int(state.weather.windFromDegrees))° \(state.weather.windFromCompass)",
                      label: "Wind direction",
                      value: "from \(state.weather.windFromCompass), \(Int(state.weather.windFromDegrees)) degrees",
                      binding: $state.weather.windFromDegrees, range: 0...359)
            sliderRow(title: "Outside \(Int(state.weather.outdoorTempC.rounded()))°C",
                      label: "Outdoor temperature",
                      value: "\(Int(state.weather.outdoorTempC.rounded())) degrees Celsius",
                      binding: $state.weather.outdoorTempC, range: -30...40)
            indoorRow
        }
        .padding(.top, Theme.Space.xs)
    }

    /// Indoor temperature. With no power there is no heating or air conditioning, so by default the
    /// app uses the middle of what the model was trained on for that outdoor temperature.
    private var indoorRow: some View {
        let w = state.weather
        let inside = Int(w.effectiveIndoorTempC.rounded())
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(w.indoorTempC == nil ? "Inside \(inside)°C · typical in an outage" : "Inside \(inside)°C · set by hand")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                Spacer(minLength: Theme.Space.sm)
                if w.indoorTempC != nil {
                    Button {
                        state.weather.indoorTempC = nil
                        state.runPrediction()
                    } label: {
                        Text("Auto")
                            .font(.gsCaption.weight(.semibold))
                            .foregroundStyle(Theme.amber)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(Text("Use the typical indoor temperature"))
                }
            }
            Slider(value: Binding(get: { state.weather.effectiveIndoorTempC },
                                  set: { state.weather.indoorTempC = $0 }),
                   in: -10...40) { editing in weatherSliderMoved(editing) }
                .tint(Theme.ice)
                .accessibilityLabel(Text("Indoor temperature"))
                .accessibilityValue(Text("\(inside) degrees Celsius"))
            if w.indoorTempIsOutsideTraining {
                Label("Inside is colder than outside. The model never learned that, so it can't say Lower.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// One labelled slider. `label` and `value` are what VoiceOver reads out.
    private func sliderRow(title: String, label: String, value: String,
                           binding: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.gsCaption)
                .foregroundStyle(Theme.dim)
            Slider(value: binding, in: range) { editing in weatherSliderMoved(editing) }
                .tint(Theme.ice)
                .accessibilityLabel(Text(label))
                .accessibilityValue(Text(value))
        }
    }

    /// Slider touched: keep the scene cheap while the finger is down, then rebuild it on the
    /// way up. Letting go also means the weather now counts as "set by hand".
    private func weatherSliderMoved(_ editing: Bool) {
        liveEdit = editing
        if editing {
            state.runPrediction()
        } else {
            state.weatherSetByHand()
        }
    }

    // MARK: Generator settings

    private var controls: some View {
        GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Exhaust points \(exhaustCompass)")
                        .font(.gsCaption)
                        .foregroundStyle(Theme.dim)
                    Slider(value: $state.generator.exhaustAngle, in: -Double.pi...Double.pi) { editing in
                        liveEdit = editing
                        if !editing {
                            lightTap()
                            state.runPrediction()
                        }
                    }
                    .tint(Theme.ember)
                    .accessibilityLabel(Text("Exhaust direction"))
                    .accessibilityValue(Text("pointing \(exhaustCompass)"))
                }
                HStack {
                    Picker("Built", selection: $state.yearBuilt) {
                        ForEach(YearBuilt.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .accessibilityHint(Text("How leaky the house is: older houses let more air through"))
                    Spacer(minLength: Theme.Space.sm)
                    Picker("Generator", selection: $state.generatorType) {
                        ForEach(GeneratorType.allCases) { Text($0 == .conventional ? "Conventional" : "CO-reducing").tag($0) }
                    }
                    .accessibilityHint(Text("CO-reducing generators meet UL 2201 and put out much less carbon monoxide"))
                }
                .font(.gsCaption)
            }
        }
    }

    /// Which way the exhaust is pointing: a compass point ("NE") when the plan's north is known,
    /// otherwise the side of the plan ("to the top-right of the plan"), because the top of a scanned
    /// plan is not north.
    private var exhaustCompass: String {
        // The exhaust angle is measured on the plan: 0 = +x (right), pi/2 = down the screen.
        let a = state.generator.exhaustAngle
        let dir = CGVector(dx: cos(a.isFinite ? a : 0), dy: sin(a.isFinite ? a : 0))
        guard state.house.isNorthKnown, let bearing = state.house.trueBearing(ofPlanDirection: dir) else {
            return "to the \(HouseModel.planSideWord(dir)) of the plan"
        }
        let i = Int((bearing / 22.5).rounded())
        return Weather.compassPoints[((i % 16) + 16) % 16]
    }
}

/// Amber nudge when the plan's north isn't known: the wind forecast is a true compass direction, so
/// without north it can't be put on the house. Same look as the "openings not labelled" nudge. It
/// draws nothing when north is known. Tapping it opens the "Set north" sheet (NorthSheet).
private struct NorthNudge: View {
    @EnvironmentObject var state: AppState
    @State private var showSheet = false

    var body: some View {
        // Stays on screen while its sheet is open, so saving north there doesn't pull the sheet away.
        if !state.house.isNorthKnown || showSheet {
            Button {
                showSheet = true
            } label: {
                HStack(spacing: Theme.Space.sm) {
                    Image(systemName: "location.north.line")
                    Text("North not set: wind direction may be wrong. Set north")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                }
                .font(.gsCaption)
                .foregroundStyle(Theme.amber)
                .padding(.vertical, Theme.Space.sm)
                .padding(.horizontal, Theme.Space.md)
                .frame(minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Corner.control)
                        .fill(Theme.amber.opacity(0.12))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Corner.control)
                            .stroke(Theme.amber.opacity(0.5), lineWidth: 0.5))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint(Text("Opens Set north. Until north is set, the prediction assumes the worst wind direction."))
            .sheet(isPresented: $showSheet) {
                NorthSheet().environmentObject(state)
            }
        }
    }
}

/// A tiny glowing line of the wind speed for each forecast hour.
/// The lightest-wind hour (the one the prediction uses) gets an ember dot.
private struct WindSparkline: View {
    let speeds: [Double]   // m/s, one per hour

    var body: some View {
        Canvas { context, size in
            guard speeds.count > 1 else { return }
            let inset: CGFloat = 3                         // room for the dot at the ends
            let top = max(speeds.max() ?? 1, 1)            // chart is at least 1 m/s tall
            let width = size.width - 2 * inset
            let height = size.height - 2 * inset
            let stepX = width / CGFloat(speeds.count - 1)

            func point(_ i: Int) -> CGPoint {
                let y = inset + height - CGFloat(speeds[i] / top) * height
                return CGPoint(x: inset + CGFloat(i) * stepX, y: y)
            }

            // faint floor line (0 m/s)
            var zeroLine = Path()
            zeroLine.move(to: CGPoint(x: inset, y: inset + height))
            zeroLine.addLine(to: CGPoint(x: inset + width, y: inset + height))
            context.stroke(zeroLine, with: .color(Theme.hairline), lineWidth: 0.5)

            // the wind line
            var line = Path()
            line.move(to: point(0))
            for i in 1..<speeds.count { line.addLine(to: point(i)) }
            context.stroke(line, with: .color(Theme.ice),
                           style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))

            // the lightest-wind hour
            if let lightest = speeds.min(), let i = speeds.firstIndex(of: lightest) {
                let p = point(i)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)),
                             with: .color(Theme.ember))
            }
        }
        .shadow(color: Theme.ice.opacity(0.7), radius: 4)
    }
}
