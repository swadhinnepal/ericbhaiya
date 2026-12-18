import SwiftUI
#if canImport(UIKit)
import UIKit      // UIAccessibility (the VoiceOver announcement of a new answer)
#endif

/// Step 3: the answer. Heme v2 layout (board frames "Results-higher / -cant-tell / -lower"):
/// the answer badge, the worst room's peak ppm as one big number, the headline in one line,
/// the 3D airflow picture edge to edge, a one-line mono legend, the "Where to put it instead"
/// map (the yard coloured red ... yellow ... green for the forecast hours; tap a spot to try it),
/// then room by room, then the CO alarm line and a small link that opens Safety as a sheet.
/// The flat top-down plan and the faint lower-CO zone dots are small chips on the picture.
///
/// This is the screen people will see in the demo video, so it is built to be read from across
/// a room: one big answer at the top, the picture next, and the small print last.
struct ResultsView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.scenePhase) private var scenePhase
    /// Big text (Dynamic Type): the big number and its caption stack instead of sitting side by
    /// side, and one-line captions may wrap.
    @Environment(\.dynamicTypeSize) private var textSize
    /// The faint zone dots on the picture. Off at first: the "Where to put it instead" map
    /// below shows the same thing much more clearly. The ZONE chip still turns them on.
    @State private var showZone = false
    @State private var visual: Visual = .airflow3D
    @State private var onScreen = true
    /// False for the first moment on screen, while the 3D scene is being built. A skeleton
    /// is shown until then, so the screen is never just a blank hole.
    @State private var sceneReady = false
    /// Rooms whose reason line is unfolded (tap a room to see why).
    @State private var openRooms: Set<UUID> = []
    /// The Safety page, opened as a sheet from the small link under the CO alarm line
    /// (Safety is no longer a tab in the bottom bar).
    @State private var showSafety = false
    /// Where "Try the suggested spot" last put the generator (nil after a tap on the map). If that spot
    /// then comes back as anything but Lower risk, the map section says so plainly (see
    /// spotSection), so a suggestion is never quietly contradicted.
    @State private var triedBestSpot: CGPoint?
    /// The "Set north" sheet (NorthSheet), opened from the link under the headline while north
    /// isn't set. On the outer view, so it stays open while the answer is worked out again.
    @State private var showNorth = false

    /// Which picture to show: the 3D airflow (the default), or the flat top-down plan.
    enum Visual: Hashable { case airflow3D, plan }

    var body: some View {
        Group {
            if !state.isModelAvailable {
                unavailableState
            } else if let p = state.shownPrediction, p.didNotRun {
                // The model threw for this spot: not a rating, so no badge (see couldNotRateState).
                couldNotRateState
            } else if let p = state.shownPrediction, !ResultsView.isFirstAnswerPending(p, isPredicting: state.isPredicting) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Space.lg) {
                        answer(p)
                            .padding(.horizontal, Theme.Space.xl)

                        // the picture, edge to edge
                        picture

                        VStack(alignment: .leading, spacing: Theme.Space.lg) {
                            if visual == .airflow3D {
                                // The 3D scene's dashed amber line (HouseSceneBuilder.outlineRing) is
                                // 20 ft from the house outline, garage included: the same line as the
                                // map's 20 FT line and the distance the answer uses.
                                MonoCaption("ORANGE EXHAUST · WHITE AIR · AMBER LINE: 20 FT FROM HOUSE")
                                    .accessibilityLabel(Text("Orange lines are the generator's exhaust. White lines are outdoor air. The dashed amber line is 20 feet from the house all the way around. Keep the generator outside it."))
                            }

                            spotSection(p)

                            VStack(spacing: 0) {
                                ForEach(p.rooms) { r in roomRow(r, overall: p.overall) }
                            }
                            // Says why a number is missing when the big answer above still shows one
                            // (a Warning room under a High risk or Lower risk answer).
                            if roomsHideAnyPPM(p) && bigNumberShown(p) {
                                Text(SafetyRules.hiddenPPMNote)
                                    .font(.gsCaption)
                                    .foregroundStyle(Theme.dim)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            QuietLink(title: "How Heme stays cautious",
                                      hint: "Opens how Heme stays cautious") {
                                showSafety = true
                            }
                            .padding(.leading, -Theme.Space.md)    // line the text up with the column

                            // Which model answered, and what it was tested on, in one quiet line.
                            modelCaptionLink
                        }
                        .padding(.horizontal, Theme.Space.xl)
                    }
                    .padding(.top, Theme.Space.xl)
                    .padding(.bottom, Theme.Space.xl)
                }
                // The CO alarm reminder pinned above the scrolling answer, so it never scrolls away.
                .alarmInset(.top)
            } else {
                emptyState
            }
        }
        .background(alignment: .top) {
            TopGlow().ignoresSafeArea()
        }
        .onAppear {
            onScreen = true
            state.refreshPredictionIfStale()
            // Give the scene a moment to build, then fade it in. Nothing cancels this timer,
            // so the skeleton can never get stuck on screen.
            if !sceneReady {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    withAnimation(.easeOut(duration: 0.3)) { sceneReady = true }
                }
            }
        }
        .onDisappear { onScreen = false }
        // VoiceOver: when a new answer has been worked out (after a tap on the map, "Try the suggested
        // spot", new weather...), say it, so the change is never only visual.
        .onChange(of: state.isPredicting) { _, nowPredicting in
            guard !nowPredicting, onScreen, let p = state.shownPrediction else { return }
            ResultsView.announce(p, basedOn: basedOnLine(p))
        }
        .sheet(isPresented: $showSafety) {
            SafetyView()
                .environmentObject(state)
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.background)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showNorth) {
            // NorthSheet predicts again when it closes (and AppState does when the house changes).
            NorthSheet().environmentObject(state)
        }
    }

    /// The model caption under the answer. A tap opens the same "Stays cautious" page as the
    /// "How Heme stays cautious" link above it.
    private var modelCaptionLink: some View {
        Button {
            showSafety = true
        } label: {
            MonoCaption(ResultsView.modelCaption(version: state.modelVersion))
                // Up to two lines at the default text size; wraps freely when text is larger.
                .lineLimit(textSize > .large ? nil : 2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(ResultsView.modelSentence(version: state.modelVersion)))
        .accessibilityHint(Text("Opens How Heme stays cautious"))
    }

    /// Only draw the 3D scene while this screen is really in front of the user.
    private var isActive: Bool {
        onScreen && scenePhase == .active
    }

    /// Tells VoiceOver the new answer ("Answer: High risk. <headline>"). Does nothing when
    /// VoiceOver is off.
    private static func announce(_ p: Prediction, basedOn: String?) {
        #if canImport(UIKit)
        guard UIAccessibility.isVoiceOverRunning else { return }
        let based = basedOn.map { " \($0)" } ?? ""
        let text = p.didNotRun ? "Couldn't work out this spot."
                               : "Answer: \(p.overall.label). \(p.headline)\(based)"
        UIAccessibility.post(notification: .announcement, argument: text)
        #endif
    }

    // MARK: nothing yet

    /// True while the very first answer for these inputs is being worked out: the stand-in
    /// (PredictionWorkflow.working) has no rooms yet, so there is nothing to show but "Working…".
    nonisolated static func isFirstAnswerPending(_ p: Prediction?, isPredicting: Bool) -> Bool {
        guard isPredicting else { return false }
        return p?.rooms.isEmpty ?? true
    }

    /// Board frame "Results-empty": a pin, "No prediction yet", one caption, one action.
    /// While the first answer is being worked out: "Working…" instead, with no action.
    @ViewBuilder private var emptyState: some View {
        if state.isPredicting {
            workingState
        } else {
            noPredictionState
        }
    }

    /// The first answer is on its way (off the main thread). No verdict yet: treat it as Warning.
    private var workingState: some View {
        VStack(spacing: Theme.Space.md) {
            AlarmReminder()
            Spacer(minLength: 0)
            VStack(spacing: Theme.Space.sm + 2) {
                ProgressView()
                    .tint(Theme.ice)
                    .accessibilityHidden(true)
                Text("Working…")
                    .font(.custom(HemeFonts.light, size: 28, relativeTo: .title))
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                MonoCaption("TREAT IT AS WARNING UNTIL THE ANSWER SHOWS")
                    .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Working out this spot. Until the answer shows, treat it as Warning."))
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, Theme.Space.xl)
    }

    private var noPredictionState: some View {
        VStack(spacing: Theme.Space.md) {
            AlarmReminder()
            Spacer(minLength: 0)
            VStack(spacing: Theme.Space.sm + 2) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(Theme.text)
                    .shadow(color: Color.white.opacity(0.5), radius: 10)
                    .accessibilityHidden(true)
                Text("No prediction yet")
                    .font(.custom(HemeFonts.light, size: 28, relativeTo: .title))
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                MonoCaption("PLACE THE GENERATOR FIRST")
                    .multilineTextAlignment(.center)
            }
            Spacer().frame(height: Theme.Space.xl)
            GlowButton(title: "Go to Place",
                       hint: "Put the generator where you would really run it") {
                state.step = .place
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, Theme.Space.xl)
    }

    // MARK: the model couldn't work out this spot

    /// The model threw while working out this spot (Prediction.didNotRun). That is not a rating:
    /// no level badge, no number, no map. Treat it as Warning, try again or move it.
    private var couldNotRateState: some View {
        VStack(spacing: Theme.Space.md) {
            AlarmReminder()
            Spacer(minLength: 0)
            VStack(spacing: Theme.Space.sm + 2) {
                Image(systemName: "questionmark.circle")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(Theme.text)
                    .accessibilityHidden(true)
                Text("Couldn't work out this spot")
                    .font(.custom(HemeFonts.light, size: 28, relativeTo: .title))
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(CoreMLPredictor.didNotRunReason)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if state.isPredicting {
                MonoCaption("WORKING…")
                    .accessibilityLabel(Text("Working out the answer"))
            } else {
                HStack(spacing: Theme.Space.sm) {
                    QuietLink(title: "Try again",
                              hint: "Works this spot out again") {
                        state.runPrediction()
                    }
                    QuietLink(title: "Move it",
                              hint: "Opens Place to move the generator") {
                        state.step = .place
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, Theme.Space.xl)
    }

    // MARK: model version

    /// "MODEL 3.0 · SIMULATION TESTS · 12 NIST PLANS · SEE HOW IT STAYS CAUTIOUS" (MonoCaption
    /// uppercases it). The page it names is titled "Stays cautious"; a tap on the caption opens it.
    /// 12 NIST plans (about 7 designs) = 6 development plans (each held out in turn) + 6 townhouse
    /// plans in a frozen test, all NIST CONTAM simulations. No version ("?" or missing in the model file): just "MODEL".
    nonisolated static func modelCaption(version: String?) -> String {
        let v = String((version ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(12))
        let model = (v.isEmpty || v == "?") ? "MODEL" : "MODEL \(v)"
        return "\(model) · SIMULATION TESTS · 12 NIST PLANS · SEE HOW IT STAYS CAUTIOUS"
    }

    /// The same for VoiceOver, in full.
    nonisolated static func modelSentence(version: String?) -> String {
        let v = String((version ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(12))
        let model = (v.isEmpty || v == "?") ? "Heme's model" : "Model version \(v)"
        return "\(model). Tested only in computer simulations of 12 NIST house plans (about 7 designs): 6 used in development, each left out in turn, and 6 never-seen townhouse plans. Not yet tested with real CO measurements. More under How Heme stays cautious."
    }

    // MARK: model did not load

    /// The Core ML model failed to load, so Heme gives no verdict, no map colours and no best spot.
    private var unavailableState: some View {
        VStack(spacing: Theme.Space.md) {
            AlarmReminder()
            Spacer(minLength: 0)
            VStack(spacing: Theme.Space.sm + 2) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(Theme.amber)
                    .accessibilityHidden(true)
                Text("Heme can't rate a spot")
                    .font(.custom(HemeFonts.light, size: 28, relativeTo: .title))
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(SafetyRules.modelUnavailable)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, Theme.Space.xl)
    }

    // MARK: the big answer

    /// "Assumes ~3 kg/h CO · size Not sure" (Not sure is the largest rate, Emission.coKgPerHour:
    /// small 1, medium 1.5, large or Not sure 3, x0.15 if UL 2201), or with a name or catalog model
    /// "Assumes ~1 kg/h CO · Honda EU2200i" (MonoCaption uppercases it). The number is always
    /// state.assumedKgPerHour, never a fixed default.
    private var assumesCaption: String {
        let kg = Emission.kgText(state.assumedKgPerHour)
        let what = state.generatorDisplayName ?? "size \(state.generatorSize.shortLabel)"
        return "Assumes ~\(kg) kg/h CO · \(what)"
    }

    /// The same for VoiceOver, always with the type and size.
    private var assumesSentence: String {
        let kg = Emission.kgText(state.assumedKgPerHour)
        let named = state.generatorDisplayName.map { "\($0), " } ?? ""
        return "Assumes about \(kg) kilograms of CO per hour, for \(named)a \(state.generatorType.label) generator, size \(state.generatorSize.shortLabel)."
    }

    /// "Based on: ..." for the shown answer, worked out with the same inputs as the answer
    /// (AnswerExplain.basedOnLine). nil when there is nothing to say.
    private func basedOnLine(_ p: Prediction) -> String? {
        AnswerExplain.basedOnLine(for: p, house: state.house, generator: state.generator,
                                  weather: state.weather, generatorType: state.generatorType,
                                  generatorSize: state.generatorSize)
    }

    /// The badge, the worst room's peak as one big number, and the headline.
    private func answer(_ p: Prediction) -> some View {
        let worst = p.rooms.first
        return VStack(alignment: .leading, spacing: Theme.Space.sm) {
            HStack(alignment: .center, spacing: Theme.Space.sm) {
                RiskBadge(level: p.overall)
                    .shadow(color: Theme.color(for: p.overall).opacity(0.6), radius: 8)
                    // The answer is the first thing read on this screen (after the alarm line),
                    // and a heading, so the rotor can jump straight to it. (A new element over
                    // the badge's own, so this label is the one read.)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Answer: \(p.overall.label)"))
                    .accessibilityAddTraits(.isHeader)
                if state.isPredicting {
                    // The answer for the inputs on screen is still being worked out (the badge is
                    // the stand-in's Warning until then).
                    MonoCaption("WORKING…")
                        .accessibilityLabel(Text("Working out the answer"))
                }
            }

            if let worst = worst {
                if bigNumberShown(p) {
                    do {
                        // Side by side normally; stacked at the accessibility text sizes, so the
                        // caption is not squeezed into a narrow column next to the huge number.
                        let numberLayout = textSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.xs))
                            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Space.sm + 2))
                        numberLayout {
                            Text(PPMText.number(worst.peakPPM))
                                .font(.gsHero)
                                .foregroundStyle(Theme.color(for: worst.level))
                                .shadow(color: Theme.color(for: worst.level).opacity(0.6), radius: 7)
                                .lineLimit(1)
                            MonoCaption("PREDICTED PEAK PPM · ESTIMATE · \(worst.name)")
                            Spacer(minLength: 0)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("Highest room: \(worst.name). \(PPMText.spokenPeak(worst.peakPPM))"))
                    }
                } else {
                    // Warning: no number. A yellow spot can still be deadly while its estimate reads
                    // "about 0" (SafetyRules.showsPPM), so the screen says why instead.
                    Text(SafetyRules.hiddenPPMNote)
                        .font(.gsCaption)
                        .foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(Text(SafetyRules.hiddenPPMSpoken))
                }
            }

            if !p.rooms.isEmpty {
                // The emission rate this answer assumes (generator type x size, Emission.coKgPerHour).
                // With a name or catalog model ("Your generator"), it names that instead of the size.
                // Wraps instead of cutting off a long generator name or large text.
                MonoCaption(assumesCaption)
                    .accessibilityLabel(Text(assumesSentence))
            }

            headlineText(p.headline)

            if let line = RuleCompare.spotLine(level: p.overall,
                                               distanceToOutline: state.house.distanceToOutline(from: state.generator.position),
                                               isWorking: state.isPredicting || p.isPlaceholder,
                                               didNotRun: p.didNotRun) {
                // High risk even though the generator is already past the 20 ft rule: where Heme
                // differs from a distance rule (RuleCompare.spotLine). Never changes the level.
                Text(line)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.color(for: .higher))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !state.isPredicting, let based = basedOnLine(p) {
                // The main inputs behind the worst room's answer (AnswerExplain.basedOnLine): inputs
                // only, never a ppm, so it shows for every answer that ran, Warning included. nil
                // when the model didn't run or there is nothing honest to say. Hidden while a new
                // answer is worked out (the inputs on screen may not be the shown answer's yet).
                Text(based)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !state.house.isNorthKnown {
                // Without north the answer (and the picture's wind) is the worst of 8 directions.
                QuietLink(title: "Set north",
                          hint: "Opens Set north. Until north is set, the answer is the worst of 8 wind directions.") {
                    showNorth = true
                }
                .padding(.leading, -Theme.Space.md)    // line the text up with the column
            }
        }
    }

    /// The headline. A Warning shows its first sentence large and the rest in body type
    /// (NextStep.headlineParts), so a long reason doesn't push the picture and the map off the first
    /// screen. High risk and Lower risk headlines stay whole and large. VoiceOver reads the whole
    /// headline as one heading.
    private func headlineText(_ headline: String) -> some View {
        let parts = NextStep.headlineParts(headline)
        return VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(parts.lead)
                .font(.gsLead)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            if let rest = parts.rest {
                Text(rest)
                    .font(.gsBody)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(headline))
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: the picture

    private var picture: some View {
        ZStack(alignment: .topTrailing) {
            pictureBody
            pictureChips
                .padding(.horizontal, Theme.Space.md)
        }
        .frame(height: visual == .airflow3D ? 440 : 360)
    }

    @ViewBuilder private var pictureBody: some View {
        ZStack {
            if sceneReady {
                Group {
                    if visual == .airflow3D {
                        Airflow3DView(showZone: showZone, isActive: isActive)
                    } else {
                        HousePlanView(showFlow: true, showZone: showZone, editable: true, tilt: 28)
                            .padding(.horizontal, Theme.Space.sm)
                    }
                }
                .transition(.opacity)
            } else {
                buildingPlaceholder
                    .transition(.opacity)
            }
        }
    }

    /// PLAN / 3D, and the lower-CO zone shading, as small chips on top of the picture.
    private var pictureChips: some View {
        HStack(spacing: Theme.Space.xs) {
            ResultsChip(title: "ZONE",
                        isOn: showZone,
                        label: "Shade the lower-CO zone",
                        hint: "Shades the parts of the yard with the lowest predicted CO") {
                showZone.toggle()
            }
            ResultsChip(title: visual == .airflow3D ? "PLAN" : "3D",
                        isOn: false,
                        label: visual == .airflow3D ? "Switch to the flat plan" : "Switch to the 3D airflow",
                        hint: "") {
                visual = (visual == .airflow3D) ? .plan : .airflow3D
            }
        }
    }

    /// The grey stand-in shown while the airflow scene is being built.
    private var buildingPlaceholder: some View {
        SkeletonBox(corner: 0)
            .overlay(
                VStack(spacing: Theme.Space.sm) {
                    ProgressView().tint(Theme.ice)
                    MonoCaption("WORKING OUT THE AIRFLOW…")
                }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Working out the airflow"))
    }

    // MARK: where to put it instead

    /// The caption over the yard map. With north unknown the map is the worst of 8 wind directions
    /// (NorthSafety), so it names that instead of the weather (it is not tonight's wind).
    private var mapCaption: String {
        if state.isPredicting { return "WORKING… · DRAG THE EDGES TO FIT YOUR YARD" }
        let lead = state.house.isNorthKnown ? state.mapLabel : NorthSafety.mapCaption
        return "\(lead) · DRAG THE EDGES TO FIT YOUR YARD"
    }

    /// The same for VoiceOver.
    private var mapCaptionSpoken: String {
        guard !state.isPredicting, !state.house.isNorthKnown else { return mapCaption }
        return NorthSafety.mapCaptionSpoken + " Drag the edges to fit your yard."
    }

    /// "Where to put it instead": your yard (drag the map's edges to its real size; feet rulers on
    /// the side and bottom) coloured for the forecast wind by the same three levels as the result, red
    /// (High risk), yellow (Warning) and green (Lower risk), with a SUGGESTED SPOT pin. Under it: the
    /// legend, one line about the suggested spot in this yard, and a link that moves the generator there.
    /// The yard only changes what is drawn and where the best spot is looked for, never the
    /// prediction. With no zone (no window or door marked as leading outside) there is nothing to
    /// colour, so it says what to do instead.
    private func spotSection(_ p: Prediction) -> some View {
        let green: [SpotHeat.BestSpot] = p.zone.isEmpty ? [] : SpotHeat.greenSpots(p.zone, house: state.house, yard: state.yard)
        let best = SpotHeat.pickBest(green)
        // The yard's squares counted once (NextStep.yard): every rated square High risk gets its own
        // line, and the line under the map names the real reason there is no green.
        let counts = NextStep.yard(zone: p.zone, house: state.house, yard: state.yard)
        let allRed = !state.isPredicting && counts.rated > 0 && counts.red == counts.rated
        // When the map is the worst of several wind directions (north not set, no wind direction,
        // or Heme's example weather), the line under it says so instead (NextStep.sweepLine).
        let sweep = NextStep.sweepLine(northKnown: state.house.isNorthKnown, cause: p.sweptWind?.cause,
                                       allRed: counts.rated > 0 && counts.red == counts.rated)
        return VStack(alignment: .leading, spacing: Theme.Space.sm) {
            // Above a Lower-risk answer the map is just other choices, not a move away.
            Text(p.overall == .lower ? "Other spots" : "Where to put it instead")
                .font(.gsLead)
                .foregroundStyle(Theme.text)
                .shadow(color: Color.white.opacity(0.2), radius: 7)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            if p.zone.isEmpty {
                MonoCaption(state.isPredicting ? "WORKING OUT THE MAP…"
                                               : "NO MAP YET · MARK A WINDOW OR DOOR THAT LEADS OUTSIDE")
            } else {
                // With forecast weather: "WORST OF THE NEXT 8 H": every square is its worst over all
                // the forecast hours, so a green square is Lower risk in every hour.
                // While a new answer is worked out the map may be the stand-in's (all Warning).
                // With north unknown the map is the worst of 8 wind directions, not tonight's wind.
                MonoCaption(mapCaption)
                    .accessibilityLabel(Text(mapCaptionSpoken))
                SpotMapView(house: state.house, zone: p.zone, generator: state.generator, yard: state.yard,
                            onTap: { spot in
                                triedBestSpot = nil
                                tryGenerator(at: spot)
                            },
                            onYardChange: { state.yard = $0.clamped() })
                    .frame(height: 330)
                    .padding(.top, Theme.Space.xs)
                spotLegend
                if !state.isPredicting,
                   let same = RuleCompare.sameDistanceLine(zone: p.zone, house: state.house, yard: state.yard,
                                                           sweptWind: p.sweptWind) {
                    // Same distance, different answer (RuleCompare.sameDistanceLine): a note on the
                    // map's colours, never a level.
                    Text(same.text)
                        .font(.gsCaption)
                        .foregroundStyle(Theme.dim)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(Text(same.spoken))
                }
                if let tried = triedBestSpot, tried == state.generator.position, p.overall != .lower,
                   !state.isPredicting {
                    // Never while the stand-in (Warning, "Working out this spot…") is on screen:
                    // only a real answer can contradict the suggestion.
                    // The map covers every forecast hour, so this only happens if something changed
                    // after the suggestion (an hour went by, new weather, the generator type, the
                    // house). Say so instead of quietly showing a different answer.
                    Text("Heme suggested this spot, but with the latest inputs it is now rated \(p.overall.label). The map below is up to date.")
                        .font(.gsCaption)
                        .foregroundStyle(Theme.color(for: p.overall))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let best {
                    Text("\(bestSpotLead(best.distanceToOutline)) \(SafetyRules.lowerRiskNote) Keep it 20 ft from neighbors' windows and doors too.")
                        .font(.gsCaption)
                        .foregroundStyle(Theme.color(for: .lower))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    bestSpotNotes(best, green: green)
                    if best.point != state.generator.position {
                        QuietLink(title: "Try the suggested spot", color: Theme.color(for: .lower),
                                  hint: "Moves the generator to the suggested lower-risk spot in your yard, works the answer out again and saves it to History, like Predict CO") {
                            triedBestSpot = best.point
                            // Same as Predict CO for that spot: saved to History and watched
                            // once the answer arrives (AppState.tryBestSpot).
                            Haptics.tap()
                            state.tryBestSpot(best.point)
                        }
                        .padding(.leading, -Theme.Space.md)    // line the text up with the column
                    }
                } else if state.usingDemoHouse {
                    // The example house never gets Lower risk: say why, not "no lower-risk spot".
                    Text(SafetyRules.demoHouseReason)
                        .font(.gsCaption)
                        .foregroundStyle(Theme.color(for: .cantTell))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let sweep {
                    // The map is the worst of several wind directions: name what would change it
                    // (set north, a forecast update, the live forecast). Replaces allRedText and
                    // noSpotLine, never shown with them.
                    Text(sweep)
                        .font(.gsCaption)
                        .foregroundStyle(Theme.color(for: .cantTell))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                } else if allRed {
                    // Every rated square in the yard is High risk (NextStep.allRedText): a dead end
                    // in this weather, said plainly, with or without the live forecast. Replaces
                    // noSpotLine, never shown with it.
                    Text(NextStep.allRedText)
                        .font(.gsCaption)
                        .foregroundStyle(Theme.color(for: .higher))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                } else if state.canShowLowerRisk {
                    // Without the live forecast there is never green, so "no lower-risk spot" would
                    // only repeat that; forecastOffer below says why instead.
                    Text(noSpotLine(counts))
                        .font(.gsCaption)
                        .foregroundStyle(Theme.color(for: .cantTell))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !state.canShowLowerRisk {
                    forecastOffer
                }
            }
        }
        .padding(.top, Theme.Space.sm)
    }

    /// Lower risk (green) needs the live forecast (AppState.canShowLowerRisk). Without it the map
    /// shows no green at all, so offer one quiet way to get it, with a one-line reason.
    @ViewBuilder private var forecastOffer: some View {
        MonoCaption("NO LOWER RISK WITHOUT THE LIVE FORECAST")
            .accessibilityLabel(Text(SafetyRules.needsForecastReason))
        if state.isLoadingWeather {
            MonoCaption("GETTING THE FORECAST…")
        } else {
            QuietLink(title: SafetyRules.liveForecastButtonTitle,
                      hint: "Asks the National Weather Service for the next 8 hours of wind and works the answer out again") {
                state.refreshWeather()
            }
            .padding(.leading, -Theme.Space.md)    // line the text up with the column
            if let message = state.weatherMessage {
                Text(message)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The line under the map when no green spot exists (NextStep.noGreenLine): a question about the
    /// house, every square High risk, green only past the yard's edges, an opening marked open, or
    /// a yard closer than SafetyRules.greenMinMeters (20 ft + 0.3 m wall margin) to the house outline.
    private func noSpotLine(_ counts: NextStep.Yard) -> String {
        let area = SpotHeat.yardRect(state.yard, house: state.house)
        let corners = [CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY),
                       CGPoint(x: area.minX, y: area.maxY), CGPoint(x: area.maxX, y: area.maxY)]
        let reaches = corners.contains { c in
            let d = state.house.distanceToOutline(from: c)
            return d.isFinite && d >= SafetyRules.greenMinMeters
        }
        return NextStep.noGreenLine(yard: counts, houseBlock: GreenGates.houseBlock(house: state.house),
                                    openCount: openOutsideCount, yardReachesGreenFloor: reaches)
    }

    /// The colour key: the result's three levels as small glowing dots (red High risk, yellow
    /// Warning, green Lower risk), and the one rule.
    private var spotLegend: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            // One row, left to right; stacked instead only if large text makes the row too wide.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Theme.Space.md) { spotLegendItems }
                VStack(alignment: .leading, spacing: Theme.Space.xs) { spotLegendItems }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Red: high risk. Yellow: warning. Green: lower risk. The same three levels as your result."))
            MonoCaption("SAME LEVELS AS YOUR RESULT · NEVER GREEN INSIDE 20 FT")
                .accessibilityLabel(Text("Green means lower predicted risk. Dangerous CO levels are still possible. Nothing within 20 feet is ever green."))
            // Every colour depends on which windows and doors are open (they start closed):
            // say so, with how many are marked open.
            Text(SafetyRules.openingsAssumptionLine(openCount: openOutsideCount))
                .font(.gsCaption)
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Windows and doors that lead outside and are marked open (the ones the model treats as
    /// open, RoomFeatures: isOpen && leadsOutside).
    private var openOutsideCount: Int {
        state.house.outsideOpenings.filter { $0.isOpen }.count
    }

    /// The three legend entries, red to green.
    @ViewBuilder private var spotLegendItems: some View {
        spotLegendItem("HIGH RISK", color: Theme.danger)
        spotLegendItem("WARNING", color: SpotMapView.canTellYellow)
        spotLegendItem("LOWER RISK", color: Theme.lowCO)
    }

    /// One legend entry: a small dot with a soft glow, and the level's word in its own colour.
    private func spotLegendItem(_ word: String, color: Color) -> some View {
        HStack(alignment: .center, spacing: Theme.Space.xs) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
                .shadow(color: color, radius: 4)
            MonoCaption(word, color: color.opacity(0.85))
                .lineLimit(1)
                .fixedSize()
        }
    }

    /// Small lines under the suggested spot: why it was picked over the other green squares (only
    /// what SpotHeat's ordering used, BestSpotExplain.reason), a line when it sits at the edge of the
    /// lower-risk area (BestSpotExplain.edgeLine), and how far and which way it is from
    /// the generator now (BestSpotExplain.move: compass words only when north is trusted).
    @ViewBuilder private func bestSpotNotes(_ best: SpotHeat.BestSpot, green: [SpotHeat.BestSpot]) -> some View {
        if let why = SpotHeat.bestSpotReason(best, green: green) {
            bestSpotNote(why)
        }
        if let edge = BestSpotExplain.edgeLine(best: SpotHeat.explainSpot(best)) {
            bestSpotNote(edge)
        }
        if let move = BestSpotExplain.move(from: state.generator.position, to: best.point, house: state.house) {
            bestSpotNote(move)
        }
    }

    /// One quiet caption line, read by VoiceOver in words.
    private func bestSpotNote(_ line: BestSpotExplain.Line) -> some View {
        Text(line.text)
            .font(.gsCaption)
            .foregroundStyle(Theme.dim)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(Text(line.spoken))
    }

    /// A tap on the map: move the generator there and work the answer out again. The exhaust is
    /// pointed away from the house too, with the very same formula every square on the map was
    /// worked out with (HouseModel.awayExhaustAngle), so the answer above matches the colour that
    /// was tapped: same position, outline distance, exhaust, forecast hours, opening checks and
    /// north handling. Not saved to History: History only keeps the answers asked for with
    /// "Predict CO".
    /// "Suggested spot: about N ft from the house." Non-finite or absurd distances
    /// show no number (an Int(...) of NaN/inf would trap).
    private func bestSpotLead(_ meters: Double) -> String {
        let ft = meters / 0.3048
        guard ft.isFinite, abs(ft) < 100_000 else { return "Suggested spot." }
        return "Suggested spot: about \(Int(ft.rounded())) ft from the house."
    }

    private func tryGenerator(at spot: CGPoint) {
        var g = state.generator
        g.position = spot
        g.exhaustAngle = state.house.awayExhaustAngle(at: spot)
        state.generator = g          // a new position also marks the generator as placed
        Haptics.tap()
        state.runPrediction()
    }

    // MARK: one room

    /// Whether the big number at the top is shown: never when the worst room or the whole answer
    /// is Warning (SafetyRules.showsRoomPPM).
    private func bigNumberShown(_ p: Prediction) -> Bool {
        guard let worst = p.rooms.first else { return false }
        return SafetyRules.showsRoomPPM(room: worst.level, overall: p.overall)
    }

    /// True when at least one room row shows the level word instead of its ppm.
    private func roomsHideAnyPPM(_ p: Prediction) -> Bool {
        p.rooms.contains { !SafetyRules.showsRoomPPM(room: $0.level, overall: p.overall) }
    }

    /// A dot, the room's name and its ppm (or, on Warning, the word "Warning" instead: see
    /// SafetyRules.showsPPM), with a hairline above. Tap to see the reason.
    private func roomRow(_ r: RoomResult, overall: RiskLevel) -> some View {
        let colour = Theme.color(for: r.level)
        let showsNumber = SafetyRules.showsRoomPPM(room: r.level, overall: overall)
        let isOpen = openRooms.contains(r.id)
        return Button {
            guard !r.reason.isEmpty else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                toggleRoom(r.id)
            }
        } label: {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                HStack(spacing: Theme.Space.md) {
                    Circle()
                        .fill(colour)
                        .frame(width: 7, height: 7)
                        .shadow(color: colour, radius: 4)
                    Text(r.name)
                        .font(.gsBody)
                        .foregroundStyle(Theme.text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Theme.Space.sm)
                    if r.isBedroom {
                        Image(systemName: "bed.double")
                            .font(.footnote)
                            .foregroundStyle(Theme.faint)
                    }
                    Text(showsNumber ? PPMText.withUnit(r.peakPPM) : SafetyRules.hiddenPPMWord)
                        .font(.gsMono)
                        .foregroundStyle(colour)
                }
                if isOpen {
                    Text(r.reason)
                        .font(.gsCaption)
                        .foregroundStyle(Theme.dim)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 7 + Theme.Space.md)
                }
            }
            .padding(.vertical, Theme.Space.sm)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .overlay(alignment: .top) { Hairline() }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        // VoiceOver reads the whole room as one sentence instead of five scraps (the reason is
        // in it already; double tap only shows or hides it on screen).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(roomSentence(r, showsNumber: showsNumber)))
        .accessibilityHint(Text(r.reason.isEmpty ? "" : (isOpen ? "Hides the reason on screen" : "Shows the reason on screen")))
    }

    /// Unfolds or folds a room's reason line.
    private func toggleRoom(_ id: UUID) {
        if openRooms.contains(id) {
            openRooms.remove(id)
        } else {
            openRooms.insert(id)
        }
    }

    /// The whole room result as one sentence, for VoiceOver.
    private func roomSentence(_ r: RoomResult, showsNumber: Bool) -> String {
        var parts = [r.name]
        if r.isBedroom { parts.append("bedroom") }
        parts.append(r.level.label)
        if showsNumber {
            parts.append(PPMText.spokenPeak(r.peakPPM))
        } else {
            parts.append("No number shown on Warning: the estimate could be far too low here")
        }
        if !r.reason.isEmpty { parts.append(r.reason) }
        return parts.joined(separator: ". ")
    }
}

/// A small chip on top of the Results picture (ZONE / PLAN / 3D). At least 44 pt tall to tap.
private struct ResultsChip: View {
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
                .frame(minWidth: 44, minHeight: 44)     // at least 44 x 44 pt ("3D" is narrow)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(label))
        .accessibilityHint(Text(hint))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
