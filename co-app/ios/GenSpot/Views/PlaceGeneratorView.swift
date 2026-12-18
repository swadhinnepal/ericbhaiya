import SwiftUI
import UIKit

/// Step 2: put the generator where you'd run it, in a real 3D view of your house and yard.
///
/// Heme v2 layout (board frame "Place"): a title and a short mono caption, the 3D scene
/// (about 430 pt), a pill with the live distance to the house outline, one mono line with
/// tonight's weather, the glowing "Predict CO" action, and small links under it.
///
/// The generator starts in a small tray at the bottom of the 3D scene. You drag it out of the tray
/// onto the yard, like moving an app icon. Until then there is no generator, no exhaust and no CO
/// colours in the scene, and "Predict CO" is greyed out. After that you can drag it from the tray
/// again, or move it in the scene:
///
/// Two ways to touch the scene, chosen with the small MOVE / LOOK chips on top of it:
///   - MOVE: one finger anywhere on the ground puts the generator there; two
///     fingers turning point the exhaust; two fingers pinching zoom in and out.
///   - LOOK: one finger turns the camera, two fingers zoom and pan (SceneKit's own
///     camera control). The generator stays where it is.
/// Keeping them apart means a drag never has to guess whether you meant to move the
/// generator or to look at it from another side.
///
/// Tonight's weather (live from the National Weather Service, or set by hand) and the generator
/// settings (exhaust, type, house age) live in small sheets, opened by the "Weather" and
/// "Generator" links, so the screen itself stays a title, a picture and one action.
struct PlaceGeneratorView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.scenePhase) private var scenePhase

    @State private var showAR = false
    @State private var showRoomEditor = false
    @State private var showOpeningCheck = false    // the "Check the openings" plan
    @State private var showManualWeather = false   // "Adjust manually" starts folded up
    @State private var showLookup = false          // the "Your generator" sheet, over the Generator sheet
    @State private var tool: HouseSceneTool = .moveGenerator
    @State private var flatPlan = false            // the old top-down plan, as an option
    @State private var isDraggingGenerator = false // a finger is moving the generator
    @State private var liveEdit = false            // a slider is being dragged
    @State private var onScreen = true
    /// Which small sheet is open: the weather or the generator settings. nil = none.
    @State private var panel: PlacePanel?
    /// Lets the tray drop the generator into the 3D scene (see HouseSceneHandle).
    @State private var sceneHandle = HouseSceneHandle()
    /// Where the finger is while dragging the generator out of the tray, in the "placeScene"
    /// coordinates (the 3D scene's own). nil when nothing is being dragged.
    @State private var trayFinger: CGPoint?

    /// The name of the 3D scene's coordinate space. The tray's drag is measured in it, so a point
    /// in it is also a point in the SCNView.
    private static let sceneSpace = "placeScene"
    /// How far above the finger the dragged generator floats, so the finger doesn't hide it.
    private static let trayLift: CGFloat = 44
    /// The strip at the bottom of the scene taken by the tray. A drop there is a cancel.
    private static let trayZone: CGFloat = 72

    /// The two small sheets this screen can open.
    private enum PlacePanel: String, Identifiable {
        case weather
        case generator
        var id: String { rawValue }
    }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: Theme.Space.md) {
                header
                    .padding(.horizontal, Theme.Space.xl)

                // The 3D scene is the point of this screen, so it gets a fixed, generous share
                // of the height, edge to edge. Everything else scrolls underneath it, so a
                // nudge can never squeeze the scene down to a strip.
                sceneBlock
                    .frame(height: sceneHeight(for: geo.size.height))

                ScrollView {
                    VStack(spacing: Theme.Space.md) {
                        if showsNeighborSide {
                            // a move past a wall shared with a neighbor was refused (or the spot
                            // is past one now): one short line
                            MonoCaption(SharedWalls.neighborSideMessage, color: Theme.amber)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .accessibilityLabel(Text(SharedWalls.neighborSideMessage))
                        }
                        distanceTag
                        weatherLine
                        if state.weather.indoorTempIsOutsideTraining {
                            indoorWarningButton
                        }
                        if labellingNote != nil {
                            labellingButton
                        }
                        garageQuestion
                        NorthNudge()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.vertical, Theme.Space.xs)
                }
                .scrollBounceBehavior(.basedOnSize)

                VStack(spacing: 0) {
                    AlarmReminder()   // pinned under the scroll area, so it can't scroll away
                        .padding(.bottom, Theme.Space.xs)
                    if !state.isModelAvailable {
                        Text(SafetyRules.modelUnavailable)
                            .font(.gsCaption)
                            .foregroundStyle(Theme.amber)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, Theme.Space.xs)
                    }
                    GlowButton(title: "Predict CO",
                               hint: state.generatorPlaced
                                   ? "Works out where the CO would go, and opens the Results screen"
                                   : "Drag the generator onto the yard first",
                               isDisabled: !state.generatorPlaced) {
                        lightTap()
                        state.runPrediction()
                        state.recordPrediction()
                        state.step = .results
                    }
                    linksRow
                }
                .padding(.horizontal, Theme.Space.xl)
            }
            .padding(.top, Theme.Space.md)
            .sheet(item: $panel) { which in
                Group {
                    switch which {
                    case .weather: weatherSheet
                    case .generator: generatorSheet
                    }
                }
                .alarmInset(background: Theme.panel)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.panel)
                .preferredColorScheme(.dark)
            }
        }
        .background(alignment: .top) {
            TopGlow().ignoresSafeArea()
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
        .sheet(isPresented: $showOpeningCheck) {
            OpeningLabelView().environmentObject(state)
        }
    }

    @Environment(\.dynamicTypeSize) private var textSize

    /// About 55% of the screen for the scene (430 pt on the board's phone), never less than 250 pt.
    /// With very large text (Mac merge, Dec 18) the scene gives way to the distance, weather, alarm
    /// reminder and buttons below it instead: never less than 170 pt then.
    private func sceneHeight(for total: CGFloat) -> CGFloat {
        if textSize >= .xxLarge { return min(430, max(170, total - 490)) }
        return max(250, min(430, total * 0.55))
    }

    // MARK: header

    private var header: some View {
        HStack(alignment: .top, spacing: Theme.Space.sm) {
            ScreenTitle(title: "Place the generator", caption: caption)
            if state.usingDemoHouse {
                Tag(text: "DEMO HOUSE", color: Theme.amber)
                    .accessibilityLabel(Text("Demo house. Scan yours on the Scan tab."))
            }
        }
    }

    /// The short mono caption: what a drag does right now.
    private var caption: String {
        if !state.generatorPlaced { return "DRAG THE GENERATOR ONTO THE YARD" }
        if flatPlan { return "DRAG IT ON THE PLAN" }
        return tool == .moveGenerator ? "DRAG IT · TWO FINGERS TO TURN" : "DRAG TO LOOK AROUND · PINCH TO ZOOM"
    }

    // MARK: small links under the action

    /// "Place in AR", "Weather", "Generator", "Rooms & openings". On a narrow phone they go on two lines.
    private var linksRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.xs) {
                arLink
                weatherLink
                generatorLink
                roomsLink
            }
            VStack(spacing: 0) {
                HStack(spacing: Theme.Space.xs) {
                    arLink
                    weatherLink
                }
                HStack(spacing: Theme.Space.xs) {
                    generatorLink
                    roomsLink
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var arLink: some View {
        QuietLink(title: "Place in AR",
                  hint: "Stand at a house corner and place the generator through the camera") {
            showAR = true
        }
    }

    private var weatherLink: some View {
        QuietLink(title: "Weather",
                  hint: "Wind and temperature: use live weather or set it by hand") {
            panel = .weather
        }
    }

    private var generatorLink: some View {
        QuietLink(title: "Generator",
                  hint: "Exhaust direction, generator type and how old the house is") {
            panel = .generator
        }
    }

    private var roomsLink: some View {
        QuietLink(title: "Rooms & openings",
                  hint: "Rename rooms, mark bedrooms, set north, and say what each opening is") {
            showRoomEditor = true
        }
    }

    // MARK: the 3D scene

    private var sceneBlock: some View {
        ZStack(alignment: .topTrailing) {
            scenePicture
            modeChips
                .padding(.horizontal, Theme.Space.md)
        }
    }

    @ViewBuilder
    private var scenePicture: some View {
        if flatPlan {
            HousePlanView(showFlow: false, showZone: false, editable: true)
                .padding(.horizontal, Theme.Space.sm)
        } else {
            // The scene fills this GeometryReader exactly (no padding), so a point in the
            // "placeScene" space is the same point in the SCNView. The tray and the dragged
            // generator sit on top of the scene.
            GeometryReader { geo in
                HouseScene3D(inputs: state.airflowInputs,
                             options: sceneOptions,
                             generator: $state.generator,
                             isDragging: $isDraggingGenerator,
                             handle: sceneHandle,
                             // a drag let go while stopped at a wall shared with a neighbor:
                             // the short line under the scene says why
                             onNeighborSide: {
                                 state.noteNeighborSideRefused()
                                 Haptics.warning()
                             })
                    .background(Theme.background)
                    // VoiceOver cannot see inside a 3D scene, so describe it and say what to do.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(state.generatorPlaced
                        ? "3D view of your house and yard with the generator in it"
                        : "3D view of your house and yard"))
                    .accessibilityHint(Text(hint))
                    .overlay(alignment: .bottom) {
                        generatorTray(sceneSize: geo.size)
                            .padding(.bottom, Theme.Space.md)
                    }
                    .overlay { trayGhost }
            }
            .coordinateSpace(name: Self.sceneSpace)
        }
    }

    /// Show "That side is your neighbor's." under the scene: the last move was refused, or the
    /// placed spot is past a wall marked shared after it was placed.
    private var showsNeighborSide: Bool {
        state.neighborSideRefused
            || (state.generatorPlaced && state.isNeighborSide(state.generator.position))
    }

    // MARK: the generator tray

    /// The small capsule at the bottom of the scene: the generator, ready to be dragged onto the
    /// yard, and one line saying so.
    private func generatorTray(sceneSize: CGSize) -> some View {
        HStack(spacing: Theme.Space.xs) {
            GeneratorGlyph(size: 30)
                .opacity(trayFinger == nil ? 1 : 0.3)       // it's "in your finger" while dragging
                .frame(width: 44, height: 44)               // at least 44 pt to grab
                .contentShape(Rectangle())
                .gesture(trayDrag(sceneSize: sceneSize))
                // VoiceOver can't drag, so it gets an action that places it at the starting spot.
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Generator"))
                .accessibilityHint(Text("Drag it onto the yard in the 3D view"))
                .accessibilityAction(named: Text("Place it at the starting spot")) {
                    state.generatorPlaced = true
                    state.runPrediction()
                }
            MonoCaption(state.generatorPlaced ? "DRAG TO MOVE IT" : "DRAG ONTO THE YARD")
                .accessibilityHidden(true)
        }
        .padding(.leading, Theme.Space.xs)
        .padding(.trailing, Theme.Space.lg)
        .background(Capsule().fill(Color.black.opacity(0.45)))
        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.5))
    }

    /// Dragging the generator out of the tray. It is dropped on the ground under the glowing dot,
    /// which floats `trayLift` above the finger. Let go over the tray or off the scene to cancel.
    private func trayDrag(sceneSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.sceneSpace))
            .onChanged { value in
                trayFinger = value.location
            }
            .onEnded { value in
                trayFinger = nil
                let drop = CGPoint(x: value.location.x, y: value.location.y - Self.trayLift)
                let inScene = drop.x >= 0 && drop.x <= sceneSize.width
                    && drop.y >= 0 && drop.y <= sceneSize.height - Self.trayZone
                let refusedBefore = state.neighborSideRefusals
                guard inScene, sceneHandle.dropGenerator(at: drop) else { return }
                // Dropped past a wall shared with a neighbor: AppState kept the last spot, so this
                // drop places nothing (the short line under the scene says why).
                if state.neighborSideRefusals != refusedBefore {
                    Haptics.warning()
                    return
                }
                state.generatorPlaced = true        // in case it landed on the very same spot
                Haptics.tap()
                state.runPrediction()
            }
    }

    /// The generator following the finger out of the tray: lifted above the finger, with a small
    /// glowing dot on the spot where it will land.
    @ViewBuilder
    private var trayGhost: some View {
        if let finger = trayFinger {
            let drop = CGPoint(x: finger.x, y: finger.y - Self.trayLift)
            ZStack {
                Circle()
                    .fill(Theme.ember)
                    .frame(width: 8, height: 8)
                    .shadow(color: Theme.ember.opacity(0.9), radius: 6)
                    .position(drop)
                GeneratorGlyph(size: 36)
                    .position(x: drop.x, y: drop.y - 26)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// MOVE / LOOK (what a drag does) and PLAN / 3D, as small chips on top of the scene.
    private var modeChips: some View {
        HStack(spacing: Theme.Space.xs) {
            if !flatPlan {
                PlaceModeChip(title: "MOVE",
                              isOn: tool == .moveGenerator,
                              label: "Move generator",
                              hint: "A drag puts the generator where you drag") {
                    tool = .moveGenerator
                }
                PlaceModeChip(title: "LOOK",
                              isOn: tool == .lookAround,
                              label: "Look around",
                              hint: "A drag turns the camera instead of moving the generator") {
                    tool = .lookAround
                }
            }
            PlaceModeChip(title: flatPlan ? "3D" : "PLAN",
                          isOn: false,
                          label: flatPlan ? "Switch to the 3D view" : "Switch to the flat plan",
                          hint: "") {
                withAnimation(.easeInOut(duration: 0.2)) { flatPlan.toggle() }
            }
        }
    }

    private var sceneOptions: HouseSceneOptions {
        var o = HouseSceneOptions()
        o.quality = .light                  // rebuilt every time the generator is dropped
        // Placement only: no moving airflow lines, no CO colours on the ground and no wind arrow.
        // They made dragging lag, and the Results screen shows all of them anyway.
        o.showFlow = false
        o.showCOField = false
        o.showWindArrow = false
        o.showZone = false
        o.animates = false                  // still scene: draws only when the generator or camera moves
        o.editableGenerator = true
        o.tool = tool
        o.camera = .orbit
        o.isActive = onScreen && scenePhase == .active
        o.liveEdit = liveEdit
        // still in the tray: no generator, no exhaust, no CO colours, no distance line
        if !state.generatorPlaced {
            o.showGenerator = false
            o.showFlow = false
            o.showCOField = false
            o.showDistance = false
        }
        return o
    }

    private var hint: String {
        tool == .moveGenerator
            ? "drag on the ground to move it · two fingers to turn the exhaust or zoom"
            : "drag to orbit · pinch to zoom"
    }

    // MARK: under the scene

    /// The pill under the scene: what to do while the generator is still in the tray, then the
    /// live distance.
    @ViewBuilder
    private var distanceTag: some View {
        if state.generatorPlaced {
            placedDistanceTag
        } else {
            Tag(text: "DRAG THE GENERATOR ONTO THE YARD", color: Theme.ice)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Drag the generator onto the yard"))
        }
    }

    /// The pill with the live distance to the house OUTLINE (the distance the rule and the
    /// verdict use, not the nearest opening: 5 ft from a blank wall is still 5 ft from the house).
    /// Under 3 ft and under 20 ft it says so in words, not just in colour.
    private var placedDistanceTag: some View {
        let d = state.house.distanceToOutline(from: state.generator.position)
        let cue = HouseDistanceCue(meters: d)
        let ft = HouseDistanceCue.feet(d)
        let hasOpening = state.house.nearestOpeningDistance(from: state.generator.position) < HouseModel.noOpeningDistance
        let text: String
        let spoken: String
        switch cue {
        case _ where HouseDistanceCue.shownFeet(d) == nil:
            // a spot that isn't a real number: no number (and never a trap)
            text = "DISTANCE TO HOUSE NOT KNOWN"
            spoken = "The distance to the house is not known."
        case .tooClose:
            text = "\(ft) FT FROM HOUSE · UNDER 3 FT"
            spoken = "\(ft) feet from the house. Under 3 feet: High risk."
        case .under20ft:
            text = "\(ft) FT FROM HOUSE · UNDER 20 FT MINIMUM"
            spoken = "\(ft) feet from the house. Under the 20 feet minimum."
        case .clear:
            text = hasOpening ? "\(ft) FT FROM HOUSE" : "\(ft) FT FROM HOUSE · NO OPENING MARKED"
            spoken = hasOpening
                ? "\(ft) feet from the house."
                : "\(ft) feet from the house. No opening is marked as leading outside, so the answer cannot be Lower risk."
        }
        let colour: Color = (cue == .clear && !hasOpening) ? Theme.amber : cue.color
        return Tag(text: text, color: colour)
            .shadow(color: colour.opacity(cue == .clear ? 0 : 0.5), radius: 6)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(spoken))
    }

    /// "TONIGHT · WIND 4 MPH FROM SSW · 36°F", built from the real values. A forecast hour with
    /// wind but no direction (Weather.windDirectionMissing, or a direction that isn't a real
    /// number) says "NO DIRECTION" instead of showing its stand-in direction as if it were real.
    @ViewBuilder private var weatherLine: some View {
        if state.weatherBasis == .forecast && !state.canShowLowerRisk && !state.isLoadingWeather {
            // Old, incomplete or failed forecast (Mac merge, Dec 18): say so in amber, without
            // showing its wind as if it were current. weatherLabel names what is wrong.
            MonoCaption(state.weatherLabel, color: Theme.amber)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(Text(state.weatherLabel.capitalized))
        } else {
            currentWeatherLine
        }
    }

    private var currentWeatherLine: some View {
        let line = PlaceWeatherCaption.line(label: state.weatherLabel, weather: state.weather,
                                            northKnown: state.house.isNorthKnown)
        return MonoCaption(state.isLoadingWeather ? "GETTING THE WEATHER…" : line.text)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(state.isLoadingWeather ? "Getting the weather" : line.spoken))
    }

    /// Inside colder than outside: the model never learned that, so it can't say Lower.
    /// Shown here too, so it is never hidden inside the folded-up weather sliders.
    private var indoorWarningButton: some View {
        Button {
            panel = .weather
        } label: {
            PlaceNudgeRow(icon: "exclamationmark.triangle.fill",
                          text: "Inside colder than outside: can't say Lower risk")
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint(Text("Opens the weather, where you can set the inside temperature"))
    }

    /// Nudge to go and say what each opening is, when the scan left some unlabelled.
    private var labellingNote: String? {
        let unlabelled = state.house.unlabeledOpenings.count
        guard unlabelled > 0 else { return nil }
        return unlabelled == 1 ? "1 opening needs a check" : "\(unlabelled) openings need a check"
    }

    /// The nudge, as a button that actually takes you there.
    @ViewBuilder private var labellingButton: some View {
        if let note = labellingNote {
            Button {
                showOpeningCheck = true
            } label: {
                PlaceNudgeRow(icon: "questionmark.circle.fill", text: note)
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint(Text("Opens the check. Until it is done, Heme shows no Lower risk."))
        }
    }

    /// "Before Lower risk" (the same rows as on Check the openings: garage, whole home, basement,
    /// windows and doors) while any of them has no answer, or the windows and doors marked open
    /// aren't confirmed. Each keeps Lower risk away until answered (GreenGates.houseBlock).
    /// A nudge to add the garage in Rooms & openings while the answer is Yes but the plan has none, and one to
    /// mark the open windows and doors there after a No. Not on the demo house, which has its answers.
    @ViewBuilder private var garageQuestion: some View {
        if !state.usingDemoHouse {
            if GreenGates.homeQuestionsOpen(house: state.house) {
                HomeQuestionsGroup()
            }
            if state.house.garageRects.isEmpty && state.house.attachedGarage == true {
                Button {
                    showRoomEditor = true
                } label: {
                    PlaceNudgeRow(icon: "car", text: "Attached garage isn't in the plan yet. Add it in Rooms & openings")
                }
                .buttonStyle(PressableStyle())
                .accessibilityHint(Text("Opens Rooms & openings. Until the garage is added, Heme shows no Lower risk."))
            }
            if state.house.openingsAsMarked == false {
                Button {
                    showRoomEditor = true
                } label: {
                    PlaceNudgeRow(icon: "window.vertical.open", text: "Mark the windows and doors that will be open in Rooms & openings")
                }
                .buttonStyle(PressableStyle())
                .accessibilityHint(Text("Opens Rooms & openings. Until you answer Yes to Windows & doors as marked, Heme shows no Lower risk."))
            }
        }
    }

    // MARK: Haptics

    /// A small "tick" you can feel.
    @MainActor
    private func lightTap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: sheets

    /// A sheet's title row: the title and caption, and a Done link.
    private func sheetHeader(title: String, caption: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.sm) {
            ScreenTitle(title: title, caption: caption)
            QuietLink(title: "Done") { panel = nil }
        }
    }

    // MARK: Tonight's weather (the Weather sheet)

    private var weatherSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                sheetHeader(title: "Weather", caption: state.weatherLabel)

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
                    if upcomingHours.count > 1 {
                        sparklineBlock
                    }
                }

                Text(sourceLine)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)

                if let message = state.weatherMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.gsCaption)
                        .foregroundStyle(Theme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if state.weather.indoorTempIsOutsideTraining {
                    Label("Inside is colder than outside. The model never learned that, so it can't say Lower risk.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.gsCaption)
                        .foregroundStyle(Theme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(alignment: .center) {
                    liveWeatherButton
                    Spacer(minLength: Theme.Space.sm)
                    adjustManuallyButton
                }

                if showManualWeather {
                    manualWeatherSliders
                }
            }
            .padding(Theme.Space.xl)
        }
    }

    private var adjustManuallyButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { showManualWeather.toggle() }
        } label: {
            HStack(spacing: Theme.Space.xs) {
                Image(systemName: "chevron.right")
                    .rotationEffect(.degrees(showManualWeather ? 90 : 0))
                Text("Adjust manually")
            }
            .font(.gsLink)
            .foregroundStyle(Theme.amber)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text("Adjust the weather by hand"))
        .accessibilityHint(Text(showManualWeather ? "Hides the sliders" : "Shows the wind and temperature sliders"))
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
            .font(.gsLink)
            .foregroundStyle(Theme.ice)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(minHeight: 44)               // big enough to tap
            .shadow(color: Theme.ice.opacity(0.5), radius: 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(state.isLoadingWeather)
        .accessibilityLabel(Text("Use live weather"))
        .accessibilityHint(Text("Sends your rounded location to the National Weather Service once, and uses the worst of the next 8 hours"))
    }

    /// e.g. "Wind 4 mph from SW", or "Wind 4 mph, no direction" for a forecast hour with
    /// wind but no direction (its stand-in direction is not shown as if it were real).
    private var windLine: String {
        if state.weatherBasis == .forecast && !state.canShowLowerRisk { return "Wind unverified" }
        let w = state.weather
        let speed = USUnits.mphShown(w.windSpeed)
        return GreenGates.directionIsMissing(w) ? "Wind \(speed), no direction" : "Wind \(speed) from \(w.windFromCompass)"
    }

    /// Upcoming forecast hours with wind but no direction (the same rule as GreenGates, gate 3).
    private var hoursWithoutDirection: [WeatherHour] {
        upcomingHours.filter { $0.windFromDegrees == nil && $0.windSpeed > 0 }
    }

    /// "9 PM: NO DIRECTION", or "3 H: NO DIRECTION" when more than one hour has none. nil when
    /// every hour with wind has a direction.
    private var noDirectionNote: String? {
        let missing = hoursWithoutDirection
        guard let first = missing.first else { return nil }
        return missing.count == 1 ? "\(hourLabel(first.start)): NO DIRECTION" : "\(missing.count) H: NO DIRECTION"
    }

    /// e.g. "4 mph · 36°F · worst of next 8 h"
    private var detailLine: String {
        let w = state.weather
        // never Int(...) on a hand-set value directly: NaN, infinity or a huge number would trap
        // (USUnits uses the same guarded whole-number rule as PlaceWeatherCaption)
        let base = "\(USUnits.mphShown(w.windSpeed)) · \(USUnits.fahrenheitShown(w.outdoorTempC))"
        switch state.weatherBasis {
        case .example: return base + " · example values"
        case .byHand: return base + " · set by hand"
        case .forecast:
            if !state.canShowLowerRisk { return base + " · forecast not current" }
            return base + (state.forecastHourUsed == nil ? " · from the forecast" : " · worst hour for this spot")
        }
    }

    /// Where the numbers came from.
    private var sourceLine: String {
        if state.isLoadingWeather { return "Getting your location and the forecast…" }
        if let source = state.weatherSource { return source }
        if state.weatherBasis == .forecast { return "Refresh failed. The chart shows the previous forecast." }
        if !state.hourly.isEmpty { return "Set by hand · chart shows the forecast" }
        return "Sends your location to weather.gov once. Not saved."
    }

    /// The forecast hours that are not over yet (an hour is over once its start is an hour past).
    private var upcomingHours: [WeatherHour] {
        let now = Date()
        return state.hourly.filter { $0.start.addingTimeInterval(3600) > now }
    }

    /// The tiny glowing wind chart, with the first and last hour under it. The dot marks the hour
    /// the prediction really used (the worst hour for this spot, state.forecastHourUsed); no dot
    /// when the prediction didn't use a forecast hour.
    private var sparklineBlock: some View {
        let hours = upcomingHours
        let speeds = hours.map(\.windSpeed)
        let usedIndex: Int? = state.forecastHourUsed.flatMap { used in
            hours.firstIndex { abs($0.start.timeIntervalSince(used)) < 60 }
        }
        var spoken = "Wind for the next \(speeds.count) hours."
        if let i = usedIndex {
            let noDirection = hours[i].windFromDegrees == nil && speeds[i] > 0
            spoken += " The dot marks \(hourLabel(hours[i].start)), the worst hour for this spot: \(USUnits.mphSpoken(speeds[i]))\(noDirection ? ", no direction in the forecast" : "")."
        }
        let missing = hoursWithoutDirection
        if missing.count == 1, let first = missing.first {
            spoken += " The forecast gives no wind direction for \(hourLabel(first.start))."
        } else if missing.count > 1 {
            spoken += " The forecast gives no wind direction for \(missing.count) hours."
        }
        return VStack(spacing: 2) {
            WindSparkline(speeds: speeds, markedIndex: usedIndex)
                .frame(width: 104, height: 26)
            HStack {
                Text(hourLabel(hours.first?.start))
                Spacer()
                Text(hourLabel(hours.last?.start))
            }
            .font(.system(size: 9, design: .monospaced))
            .foregroundStyle(Theme.dim)
            if let note = noDirectionNote {
                Text(note)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.amber)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(width: 104)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spoken))
    }

    private func hourLabel(_ date: Date?) -> String {
        guard let date else { return "" }
        return date.formatted(.dateTime.hour())     // e.g. "9 PM"
    }

    /// The hand sliders, shown when "Adjust manually" is open.
    private var manualWeatherSliders: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            // The label sits above its slider, so the slider gets the full width of the sheet.
            // That makes it much easier to drag, and it still fits with big text turned on.
            // The slider keeps its internal range (0 to 10 m/s, about 22 mph); only the words are mph.
            sliderRow(title: "Wind \(USUnits.mphShown(state.weather.windSpeed))",
                      label: "Wind speed",
                      value: USUnits.mphSpoken(state.weather.windSpeed),
                      binding: $state.weather.windSpeed, range: 0...10)   // the model was trained down to 0 m/s
            // A forecast hour with no direction: say so until the slider is moved (moving it makes
            // the direction the user's own, AppState.weatherSetByHand).
            sliderRow(title: GreenGates.directionIsMissing(state.weather)
                        ? "Wind direction: none in the forecast"
                        : "Wind from \(PlaceWeatherCaption.wholeText(state.weather.windFromDegrees, .towardZero))° \(state.weather.windFromCompass)",
                      label: "Wind direction",
                      value: GreenGates.directionIsMissing(state.weather)
                        ? "none in the forecast"
                        : "from \(state.weather.windFromCompass), \(PlaceWeatherCaption.wholeText(state.weather.windFromDegrees, .towardZero)) degrees",
                      binding: $state.weather.windFromDegrees, range: 0...359)
            // The slider keeps its internal range (-30 to 40 °C); only the words are °F.
            sliderRow(title: "Outside \(USUnits.fahrenheitShown(state.weather.outdoorTempC))",
                      label: "Outdoor temperature",
                      value: USUnits.fahrenheitSpoken(state.weather.outdoorTempC),
                      binding: $state.weather.outdoorTempC, range: -30...40)
            indoorRow
        }
        .padding(.top, Theme.Space.xs)
    }

    /// Indoor temperature. With no power there is no heating or air conditioning, so by default the
    /// app uses the middle of what the model was trained on for that outdoor temperature.
    /// (The "inside colder than outside" warning is shown above the sliders, so it is never folded away.)
    private var indoorRow: some View {
        let w = state.weather
        let inside = USUnits.fahrenheitShown(w.effectiveIndoorTempC)
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(w.indoorTempC == nil ? "Inside \(inside) · typical in an outage" : "Inside \(inside) · set by hand")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                Spacer(minLength: Theme.Space.sm)
                if w.indoorTempC != nil {
                    Button {
                        state.weather.indoorTempC = nil
                        state.runPrediction()
                    } label: {
                        Text("Auto")
                            .font(.gsLink)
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
                .accessibilityValue(Text(USUnits.fahrenheitSpoken(w.effectiveIndoorTempC)))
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

    // MARK: Generator settings (the Generator sheet)

    private var generatorSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                sheetHeader(title: "Generator", caption: "EXHAUST · TYPE · HOUSE AGE")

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

                yourGeneratorRow

                HStack {
                    MonoCaption("Generator")
                    Spacer(minLength: Theme.Space.sm)
                    // Rule 4 (Mac merge, Dec 18): CO-reducing can't be picked by hand. It is listed
                    // only while a verified UL 2201 catalog model set it (AppState.selectGeneratorType).
                    Picker("Generator", selection: Binding(get: { state.generatorType },
                                                           set: { state.selectGeneratorType($0) })) {
                        ForEach(GeneratorType.allCases.filter { $0 != .lowCO || state.generatorType == .lowCO }) {
                            Text($0.label).tag($0)
                        }
                    }
                    .tint(Theme.ice)
                    .accessibilityHint(Text(state.generatorType.hint))
                }
                .frame(minHeight: 48)
                .overlay(alignment: .top) { Hairline() }

                Text("Only a verified UL 2201 model picked with Find it gets a lower CO rate. Changing the size unlinks the model.")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    MonoCaption("Size")
                    Spacer(minLength: Theme.Space.sm)
                    Picker("Size", selection: $state.generatorSize) {
                        ForEach(GeneratorSize.allCases) { Text($0.label).tag($0) }
                    }
                    .tint(Theme.ice)
                    .accessibilityHint(Text("Heme assumes about \(Emission.kgText(state.assumedKgPerHour)) kg/h of CO for this size."))
                }
                .frame(minHeight: 48)
                .overlay(alignment: .top) { Hairline() }

                HStack {
                    MonoCaption("House built")
                    Spacer(minLength: Theme.Space.sm)
                    Picker("Built", selection: $state.yearBuilt) {
                        ForEach(YearBuilt.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .tint(Theme.ice)
                    .accessibilityHint(Text("How leaky the house is: older houses let more air through"))
                }
                .frame(minHeight: 48)
                .overlay(alignment: .top) { Hairline() }
            }
            .padding(Theme.Space.xl)
        }
        .sheet(isPresented: $showLookup) {
            GeneratorLookupView().environmentObject(state)
        }
    }

    /// "Your generator": the name or model when one is set, else "Find it". Opens GeneratorLookupView,
    /// which sets the Generator and Size pickers below from a catalog model or typed watts.
    private var yourGeneratorRow: some View {
        Button {
            lightTap()
            showLookup = true
        } label: {
            HStack(spacing: Theme.Space.sm) {
                MonoCaption("Your generator")
                Spacer(minLength: Theme.Space.sm)
                Text(state.generatorDisplayName ?? "Find it")
                    .font(.gsHeadline)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .shadow(color: Theme.text.opacity(0.35), radius: 6)
                Image(systemName: "arrow.right")
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(Theme.text)
                    .shadow(color: Theme.text.opacity(0.35), radius: 6)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .overlay(alignment: .top) { Hairline() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Your generator"))
        .accessibilityValue(Text(state.generatorDisplayName ?? "Not set"))
        .accessibilityHint(Text("Find it by brand and model, or type its watts. Sets the type and size."))
        .accessibilityAddTraits(.isButton)
    }

    /// Which way the exhaust is pointing: a compass point ("NE") when the plan's north is known,
    /// otherwise the side of the plan ("to the top-right of the plan"), because the top of a scanned
    /// plan is not north.
    private var exhaustCompass: String {
        // The exhaust angle is measured on the plan: 0 = +x (right), pi/2 = down the screen.
        let a = state.generator.exhaustAngle
        let dir = CGVector(dx: cos(a.isFinite ? a : 0), dy: sin(a.isFinite ? a : 0))
        guard state.house.isNorthKnown, let bearing = state.house.trueBearing(ofPlanDirection: dir),
              bearing.isFinite else {
            return "to the \(HouseModel.planSideWord(dir)) of the plan"
        }
        let i = Int((bearing / 22.5).rounded())
        return Weather.compassPoints[((i % 16) + 16) % 16]
    }
}

/// The generator as a small icon: a bolt in a rounded square with an orange glow (the exhaust is
/// orange everywhere in Heme). Used in the tray and while it is being dragged out of it.
private struct GeneratorGlyph: View {
    var size: CGFloat = 30

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        return shape
            .fill(Theme.ember.opacity(0.16))
            .overlay(shape.stroke(Theme.ember.opacity(0.8), lineWidth: 0.75))
            .overlay(
                Image(systemName: "bolt.fill")
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(Theme.ember)
            )
            .frame(width: size, height: size)
            .shadow(color: Theme.ember.opacity(0.55), radius: 6)
    }
}

/// A small chip on top of the scene (MOVE / LOOK / PLAN). At least 44 pt tall to tap.
private struct PlaceModeChip: View {
    let title: String
    let isOn: Bool
    let label: String
    let hint: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.gsTag)
                .tracking(1)
                .foregroundStyle(isOn ? Theme.text : Theme.caption)
                .padding(.horizontal, Theme.Space.md)
                .padding(.vertical, 6)
                .background(Capsule().fill(isOn ? Color.white.opacity(0.12) : Color.black.opacity(0.35)))
                .overlay(Capsule().stroke(Color.white.opacity(isOn ? 0.35 : 0.14), lineWidth: 0.5))
                .shadow(color: isOn ? Color.white.opacity(0.3) : Color.clear, radius: 5)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(label))
        .accessibilityHint(Text(hint))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// One amber nudge line under the scene: an icon, a short sentence and a chevron. Unboxed.
private struct PlaceNudgeRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: Theme.Space.sm) {
            Image(systemName: icon)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
            Image(systemName: "chevron.right")
                .font(.caption2)
        }
        .font(.gsCaption)
        .foregroundStyle(Theme.amber)
        .frame(minHeight: 44)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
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
                PlaceNudgeRow(icon: "location.north.line",
                              text: "North not set: wind direction may be wrong. Set north")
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
/// The hour the prediction used (the worst hour for this spot) gets an ember dot.
private struct WindSparkline: View {
    let speeds: [Double]   // m/s, one per hour
    /// Which hour gets the ember dot; nil = no dot.
    var markedIndex: Int? = nil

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

            // the hour the prediction used
            if let i = markedIndex, speeds.indices.contains(i) {
                let p = point(i)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)),
                             with: .color(Theme.ember))
            }
        }
        .shadow(color: Theme.ice.opacity(0.7), radius: 4)
    }
}


/// The live "N FT FROM HOUSE" cue, shared by the Place screen and AR placement. It measures to the
/// house OUTLINE (HouseModel.distanceToOutline), the same distance the 3 ft and 20 ft rules use.
/// `positionUncertainty`: how far the spot may really be from where it is measured (metres). The
/// Place screen's 3D scene and flat plan are exact (0, the default); AR placement passes
/// SafetyRules.arDriftMeters (1 m), so a spot there says "under 20 ft" until it is 20 ft plus the
/// drift away (7.1 m): a spot shown as 20 ft in AR could really be about 17 ft. Words and colour
/// only; green has its own, stricter floor (SafetyRules.greenFloorMeters, 7.4 m in AR).
enum HouseDistanceCue: Equatable {
    /// Under 3 ft (SafetyRules.minDistanceMeters): High risk on distance alone. Also a distance
    /// that isn't a real number (NaN or infinite), as the predictors treat it (High risk); then
    /// shownFeet is nil and no number is shown.
    case tooClose
    /// Under 20 ft (SafetyRules.cpscFloorMeters, plus the position uncertainty): never Lower risk.
    case under20ft
    case clear

    init(meters d: Double, positionUncertainty u: Double = 0) {
        if !d.isFinite || d < SafetyRules.minDistanceMeters {
            self = .tooClose
        } else if d < Self.under20ftLimit(positionUncertainty: u) {
            self = .under20ft
        } else {
            self = .clear
        }
    }

    /// Where "under 20 ft" ends: SafetyRules.cpscFloorMeters plus the position uncertainty (a
    /// negative one counts as 0; one that isn't a real number never ends it). The 3 ft rule keeps
    /// the measured distance, like the predictors.
    static func under20ftLimit(positionUncertainty u: Double) -> Double {
        guard u.isFinite else { return .infinity }
        return SafetyRules.cpscFloorMeters + max(0, u)
    }

    /// Whole feet, rounded down so the cue never overstates the distance, and never reads
    /// "20 FT" (or "3 FT") while the generator is still inside that limit (with the uncertainty,
    /// so in AR it stays at 19 until 20 ft plus the drift). nil when the distance isn't a real
    /// number: show no number then. Huge distances are capped, so this never traps.
    static func shownFeet(_ d: Double, positionUncertainty u: Double = 0) -> Int? {
        guard d.isFinite else { return nil }
        let ft = Int(min(max(d, 0) / 0.3048, 1_000_000).rounded(.down))
        switch HouseDistanceCue(meters: d, positionUncertainty: u) {
        case .tooClose: return min(ft, 2)
        case .under20ft: return min(ft, 19)
        case .clear: return ft
        }
    }

    /// shownFeet, with 0 for a distance that isn't a real number (for callers that only need a
    /// number to compare, such as the 3D scene's redraw key). Never traps.
    static func feet(_ d: Double, positionUncertainty u: Double = 0) -> Int {
        shownFeet(d, positionUncertainty: u) ?? 0
    }

    /// Red under 3 ft, Warning yellow under 20 ft, neutral beyond.
    var color: Color {
        switch self {
        case .tooClose: return Theme.danger
        case .under20ft: return Theme.warning
        case .clear: return Theme.ice
        }
    }
}
