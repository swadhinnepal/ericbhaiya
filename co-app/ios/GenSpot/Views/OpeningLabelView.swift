import SwiftUI

/// Step 1b: which openings lead outside? One picture, the app's own guess, tap any that's wrong.
///
/// Apple's RoomPlan finds the windows, doors and open doorways, but it cannot tell us what is on the
/// other side of them. ScanConverter already makes a careful guess: a hole in a wall with scanned
/// floor on both sides is inside the house, everything else leads outside. Most of the time that
/// guess is right, so instead of a quiz (one opening at a time, six choices and a switch, which
/// people found confusing), this screen shows the whole plan once:
///   - amber, glowing: leads outside (the CO model uses it)
///   - grey: inside the house (an archway or a door into a hall)
/// One tap on an opening switches it. "Looks right" marks them all as checked. "Not real? Remove"
/// asks first, and a small "Undo" puts back the last switch or remove (OpeningEdits, below).
///
/// The old one-at-a-time version is kept in backup-pre-heme/Views/OpeningLabelView_quiz_v2.swift.
@MainActor
struct OpeningLabelView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    /// Open with this opening picked (used by RoomEditorView's "See it on the plan").
    var startID: UUID?

    /// The opening tapped last, shown with a ring and named under the plan.
    @State private var selectedID: UUID?
    /// The last switch or remove, so "Undo" can put that opening back (one step).
    @State private var lastUndo: OpeningEdits.Undo?
    /// The opening "Not real? Remove" is asking about (the confirm dialog shows while set).
    @State private var askRemoveID: UUID?
    /// Big text (Dynamic Type): the legend and the line under the plan stack at the
    /// accessibility sizes instead of squeezing side by side.
    @Environment(\.dynamicTypeSize) private var textSize

    init(startID: UUID? = nil) {
        self.startID = startID
    }

    // MARK: layout

    var body: some View {
        NavigationStack {
            Group {
                if state.house.openings.isEmpty {
                    emptyScreen
                } else {
                    content
                }
            }
            .alarmInset()
            .background(Theme.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Later") { dismiss() }
                        .accessibilityHint(Text("Closes this screen without marking the openings as checked"))
                }
            }
        }
        .tint(Theme.ice)
        .preferredColorScheme(.dark)
        .onAppear {
            if selectedID == nil { selectedID = startID }
        }
        .onDisappear(perform: finish)
    }

    /// The plan takes what is left after the rows under it (about 470 pt), never less than 160 pt.
    /// On a small phone the screen scrolls, so the home questions and "Looks right" stay reachable.
    private var content: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.md) {
                    ScreenTitle(title: "Which ones lead outside?", caption: "HEME'S GUESS · TAP ANY THAT'S WRONG")
                    legend
                    plan
                        .frame(height: max(160, geo.size.height - 470))
                    selectedLine
                    HomeQuestionsGroup()
                    GlowButton(title: "Looks right",
                               hint: "Marks every opening as checked and works the prediction out again") {
                        confirmAll()
                    }
                    MonoCaption("Found by Apple RoomPlan on this phone")
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, Theme.Space.xl)
                .padding(.bottom, Theme.Space.sm)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    // MARK: legend

    private var legend: some View {
        let outside = state.house.outsideOpenings.count
        let total = state.house.openings.count
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.xs))
            : AnyLayout(HStackLayout(spacing: Theme.Space.lg))
        return layout {
            legendItem(color: Theme.amber, glow: true, text: "OUTSIDE")
            legendItem(color: Theme.airGrey, glow: false, text: "INSIDE")
            Spacer(minLength: Theme.Space.sm)
            MonoCaption("\(outside) OF \(total) LEAD OUTSIDE")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Amber leads outside, grey is inside the house. \(outside) of \(total) openings lead outside."))
    }

    private func legendItem(color: Color, glow: Bool, text: String) -> some View {
        HStack(spacing: 6) {
            Capsule()
                .fill(color)
                .frame(width: 16, height: 3)
                .shadow(color: glow ? color.opacity(0.9) : Color.clear, radius: 4)
            MonoCaption(text, color: Theme.text)
        }
    }

    // MARK: the plan

    private var plan: some View {
        let house = state.house          // copied, so the drawing below is plain geometry
        let selected = selectedID
        let labelScale = textSize.planLabelScale
        return GeometryReader { geo in
            let map = OpeningPlanMap(bounds: house.buildingBounds, size: geo.size)
            Canvas { context, size in
                Self.draw(house: house, selected: selected,
                          map: OpeningPlanMap(bounds: house.buildingBounds, size: size),
                          labelScale: labelScale,
                          in: context)
            }
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture()
                    .onEnded { value in
                        tap(at: value.location, map: map)
                    }
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Plan of the scanned house"))
            .accessibilityChildren {
                ForEach(house.openings) { o in
                    Rectangle()
                        .accessibilityLabel(Text(spokenName(o)))
                        .accessibilityValue(Text(o.leadsOutside ? "Leads outside" : "Inside the house"))
                        .accessibilityHint(Text("Double tap to switch"))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { flip(o.id) }
                }
            }
        }
    }

    nonisolated static func draw(house: HouseModel, selected: UUID?, map: OpeningPlanMap,
                                 labelScale: CGFloat = 1,
                                 in context: GraphicsContext) {
        guard map.isValid else { return }

        // 1. the rooms, as pale boxes
        for room in house.rooms {
            let r = room.rect
            let box = CGRect(origin: map.onScreen(CGPoint(x: r.minX, y: r.minY)),
                             size: CGSize(width: r.width * map.scale, height: r.height * map.scale))
            let path = Path(roundedRect: box, cornerRadius: 3)
            context.fill(path, with: .color(Theme.ice.opacity(0.05)))
            context.stroke(path, with: .color(Theme.ice.opacity(0.16)), lineWidth: 0.5)
        }

        // 2. the walls: brighter where the wall faces the outdoors; dashed dim grey where it is
        //    shared with a neighbor
        for wall in house.walls {
            var path = Path()
            path.move(to: map.onScreen(wall.start))
            path.addLine(to: map.onScreen(wall.end))
            if wall.isExterior && wall.isShared {
                context.stroke(path, with: .color(Theme.airGrey.opacity(0.75)),
                               style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                continue
            }
            let outside = wall.facesOutside
            context.stroke(path,
                           with: .color(outside ? Theme.ice.opacity(0.5) : Color.white.opacity(0.18)),
                           lineWidth: outside ? 1.5 : 1)
        }

        // 3. the room names, small and quiet
        for room in house.rooms {
            var text = context.resolve(Text(room.name).font(.system(size: 10 * labelScale, design: .rounded)))
            text.shading = .color(Theme.caption)
            context.draw(text, at: map.onScreen(room.center), anchor: .center)
        }

        // 4. openings inside the house: plain grey bars
        for o in house.openings where !o.leadsOutside {
            let bar = barPath(for: o, map: map)
            context.stroke(bar, with: .color(Theme.airGrey),
                           style: StrokeStyle(lineWidth: 4, lineCap: .round))
        }

        // 5. openings that lead outside: glowing amber bars, drawn on top
        for o in house.openings where o.leadsOutside {
            let bar = barPath(for: o, map: map)
            context.stroke(bar, with: .color(Theme.amber.opacity(0.3)),
                           style: StrokeStyle(lineWidth: 12, lineCap: .round))
            context.stroke(bar, with: .color(Theme.amber),
                           style: StrokeStyle(lineWidth: 4, lineCap: .round))
        }

        // 6. a white ring round the one tapped last
        if let id = selected, let o = house.openings.first(where: { $0.id == id }) {
            let c = map.onScreen(o.position)
            let ring = Path(ellipseIn: CGRect(x: c.x - 17, y: c.y - 17, width: 34, height: 34))
            context.stroke(ring, with: .color(Color.white.opacity(0.35)), lineWidth: 5)
            context.stroke(ring, with: .color(Color.white), lineWidth: 1.5)
        }
    }

    /// The two ends of an opening's bar, in plan metres: its width, along its wall.
    nonisolated static func barEnds(for opening: HouseModel.Opening) -> (CGPoint, CGPoint) {
        let n = unitNormal(opening.outwardNormal)
        let along = CGVector(dx: -n.dy, dy: n.dx)          // turned 90 degrees: along the wall
        let half = CGFloat(max(0.2, opening.width) / 2)
        let a = CGPoint(x: opening.position.x + along.dx * half, y: opening.position.y + along.dy * half)
        let b = CGPoint(x: opening.position.x - along.dx * half, y: opening.position.y - along.dy * half)
        return (a, b)
    }

    nonisolated static func barPath(for opening: HouseModel.Opening, map: OpeningPlanMap) -> Path {
        let (a, b) = barEnds(for: opening)
        var path = Path()
        path.move(to: map.onScreen(a))
        path.addLine(to: map.onScreen(b))
        return path
    }

    /// The "points out of the house" arrow, made exactly one unit long (it may be 0 in an old plan).
    nonisolated static func unitNormal(_ v: CGVector) -> CGVector {
        let length = hypot(v.dx, v.dy)
        guard length > 0.0001, length.isFinite else { return CGVector(dx: 0, dy: -1) }
        return CGVector(dx: v.dx / length, dy: v.dy / length)
    }

    /// Distance on screen from a tap to a bar (to its nearest point, not just its middle).
    nonisolated static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let vx = b.x - a.x
        let vy = b.y - a.y
        let len2 = vx * vx + vy * vy
        var t: CGFloat = 0
        if len2 > 0.0001 {
            t = max(0, min(1, ((p.x - a.x) * vx + (p.y - a.y) * vy) / len2))
        }
        return hypot(p.x - (a.x + t * vx), p.y - (a.y + t * vy))
    }

    // MARK: under the plan

    /// The one tapped last, in words, with a way to take it out if the scan made it up.
    /// Always the same height, so the plan does not jump when it appears.
    private var selectedLine: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.xs))
            : AnyLayout(HStackLayout(spacing: Theme.Space.sm))
        return layout {
            if let id = selectedID, let o = state.house.openings.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(spokenName(o))
                        .font(.custom(HemeFonts.regular, size: 16, relativeTo: .body))
                        .foregroundStyle(Theme.text)
                        .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                        .minimumScaleFactor(0.8)
                    MonoCaption(o.leadsOutside ? "LEADS OUTSIDE" : "INSIDE THE HOUSE",
                                color: o.leadsOutside ? Theme.amber : Theme.caption)
                }
                Spacer(minLength: Theme.Space.sm)
                if lastUndo != nil { undoLink }
                QuietLink(title: "Not real? Remove", color: Theme.danger,
                          hint: "Asks first, then takes this opening out of the plan, for a hole the scan made up") {
                    askRemoveID = id
                }
            } else {
                MonoCaption("TAP A WINDOW OR DOOR ON THE PLAN TO SWITCH IT")
                Spacer(minLength: 0)
                if lastUndo != nil { undoLink }
            }
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .contain)
        .confirmationDialog("Remove this opening?",
                            isPresented: Binding(get: { askRemoveID != nil },
                                                 set: { if !$0 { askRemoveID = nil } }),
                            titleVisibility: .visible,
                            presenting: askRemoveID) { id in
            Button("Remove", role: .destructive) { remove(id) }
            Button("Cancel", role: .cancel) {}
        } message: { id in
            Text(removeMessage(for: id))
        }
    }

    /// "Undo": puts back the last switch or remove, exactly as it was.
    private var undoLink: some View {
        QuietLink(title: "Undo", hint: "Puts back the last change to an opening") {
            undoLast()
        }
    }

    /// Under "Remove this opening?": an outside one counts in the prediction, so say so.
    private func removeMessage(for id: UUID) -> String {
        let outside = state.house.openings.first(where: { $0.id == id })?.leadsOutside ?? false
        return outside ? "It leads outside, so it counts in the CO prediction."
                       : "Only for a hole the scan made up."
    }

    private var emptyScreen: some View {
        VStack(spacing: Theme.Space.md) {
            Spacer()
            VStack(spacing: Theme.Space.sm + 2) {
                Image(systemName: "questionmark.circle")
                    .font(.system(size: 44, weight: .ultraLight))
                    .foregroundStyle(Theme.amber)
                    .shadow(color: Theme.amber.opacity(0.6), radius: 8)
                    .accessibilityHidden(true)
                Text("No windows or doorways found")
                    .font(.custom(HemeFonts.light, size: 28, relativeTo: .title))
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                MonoCaption("Scan again · point at every window and door")
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            Spacer().frame(height: Theme.Space.xxl)
            GlowButton(title: "Back to the scan") {
                dismiss()
            }
            Spacer()
        }
        .padding(Theme.Space.xl)
    }

    /// "Kitchen window", "Living room door".
    private func spokenName(_ o: HouseModel.Opening) -> String {
        let room = state.house.room(for: o)?.name ?? "Scanned space"
        return "\(room) \(o.kind.label.lowercased())"
    }

    // MARK: changes

    /// A tap on the plan: switch the nearest opening, only when the tap is clearly on that one
    /// (OpeningEdits.pick: within 22 pt, and at least 10 pt nearer than any other). A tap between
    /// two openings, or on bare plan, changes nothing.
    private func tap(at point: CGPoint, map: OpeningPlanMap) {
        guard map.isValid else { return }
        let distances = state.house.openings.map { o -> (id: UUID, distance: CGFloat) in
            let (a, b) = Self.barEnds(for: o)
            return (id: o.id, distance: Self.distance(from: point, toSegment: map.onScreen(a), map.onScreen(b)))
        }
        if let id = OpeningEdits.pick(distances) {
            flip(id)
        }
    }

    /// Outside <-> inside (the rules are in OpeningEdits.flip). Keeps an undo step.
    private func flip(_ id: UUID) {
        var house = state.house
        guard let undo = OpeningEdits.flip(id, in: &house) else { return }
        state.house = house
        lastUndo = undo
        selectedID = id
        Haptics.selection()
    }

    /// The scan saw a hole that isn't there. Take it out of the plan (after the confirm dialog).
    /// Keeps an undo step.
    private func remove(_ id: UUID) {
        var house = state.house
        guard let undo = OpeningEdits.remove(id, in: &house) else { return }
        Haptics.warning()
        state.house = house
        lastUndo = undo
        selectedID = nil
    }

    /// "Undo": the last switched or removed opening goes back exactly as it was, with any wall
    /// the switch stopped sharing shared again.
    private func undoLast() {
        guard let step = lastUndo else { return }
        var house = state.house
        OpeningEdits.undo(step, in: &house)
        state.house = house
        lastUndo = nil
        selectedID = step.opening.id
        Haptics.selection()
    }

    /// "Looks right": every opening counts as checked, as it is now.
    private func confirmAll() {
        var house = state.house
        for i in house.openings.indices { house.openings[i].isLabeled = true }
        state.house = house
        Haptics.success()
        dismiss()
    }

    /// Run the prediction again with the corrected openings, and save a scanned house on the phone.
    private func finish() {
        state.runPrediction()
        if !state.usingDemoHouse { ScanStore.saveHouse(state.house) }
    }
}

/// "Attached garage?" with Yes / No: one short row, asked with the openings (and on the Place
/// screen while it has no answer), the first row of HomeQuestionsGroup. Exhaust into an attached
/// garage is the biggest blind spot, so
/// Heme shows no Lower risk until it is answered, or while the answer is Yes and the garage isn't
/// in the plan (GreenGates.garageBlock). A garage already drawn in the plan answers it.
@MainActor
struct GarageQuestionRow: View {
    @EnvironmentObject var state: AppState
    /// At the accessibility text sizes the question goes above a full-width picker.
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let unanswered = state.house.attachedGarage == nil && state.house.garageRects.isEmpty
        let big = textSize.isAccessibilitySize
        let layout = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.xs))
                         : AnyLayout(HStackLayout(spacing: Theme.Space.sm))
        layout {
            Label("Attached garage?", systemImage: "car")
                .font(.gsBody)
                .foregroundStyle(unanswered ? Theme.amber : Theme.text)
                .lineLimit(big ? nil : 1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: Theme.Space.sm)
            Picker("Attached garage?", selection: answer) {
                Text("Yes").tag(Bool?.some(true))
                Text("No").tag(Bool?.some(false))
            }
            .pickerStyle(.segmented)
            .frame(width: big ? nil : 128)
            .frame(maxWidth: big ? .infinity : nil)
            // On the picker itself, where VoiceOver reads it (a hint on the row is not read).
            .accessibilityHint(Text("Heme shows no Lower risk until this is answered. A garage must also be added in Rooms & openings."))
        }
        .padding(.vertical, big ? Theme.Space.xs : 0)
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
    }

    /// The answer, read from the plan (a garage drawn in the plan counts as Yes).
    private var answer: Binding<Bool?> {
        Binding(
            get: { state.house.garageRects.isEmpty ? state.house.attachedGarage : true },
            set: { newValue in
                Haptics.selection()
                state.setAttachedGarage(newValue)
            })
    }
}

/// "Before Lower risk": the four home questions as short rows split by hairlines (Heme v2, no
/// boxes). Each answer is needed before Heme shows Lower risk (GreenGates.houseBlock):
///   - Attached garage? (GarageQuestionRow)
///   - Whole home in the plan? Yes / No / Not sure: every floor and every room where someone sleeps
///   - Basement? Yes / No
///   - Windows & doors as marked? Yes / No: which ones are open while it runs
/// Shown on Check the openings, and on the Place screen while one is still open.
@MainActor
struct HomeQuestionsGroup: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MonoCaption("Before Lower risk")
                .padding(.bottom, Theme.Space.xs)
                .accessibilityAddTraits(.isHeader)
            Hairline()
            GarageQuestionRow()
            Hairline()
            HomeQuestionRow(title: "Whole home in the plan?", icon: "house",
                            caption: "Every floor and bedroom",
                            options: [("Yes", HouseModel.WholeHomeAnswer.yes), ("No", HouseModel.WholeHomeAnswer.no),
                                      ("Not sure", HouseModel.WholeHomeAnswer.notSure)],
                            selection: wholeHome, pickerWidth: 176,
                            hint: "Heme shows no Lower risk unless every floor and every room where someone sleeps is in the plan.")
            Hairline()
            HomeQuestionRow(title: "Basement?", icon: "stairs", caption: "A floor below ground level",
                            options: [("Yes", true), ("No", false)],
                            selection: basement, pickerWidth: 128,
                            hint: "Heme's tests had no Lower-risk answers for homes with a basement, so Yes shows Warning.")
            Hairline()
            HomeQuestionRow(title: "Windows & doors as marked?", icon: "window.vertical.open",
                            caption: openCaption,
                            options: [("Yes", true), ("No", false)],
                            selection: openings, pickerWidth: 128,
                            hint: "Confirms which windows and doors will be open while it runs. Change them in Rooms & openings.")
        }
        .accessibilityElement(children: .contain)
    }

    /// "None marked open", "1 marked open", "3 marked open": the outside windows and doors marked
    /// open (the ones the CO model treats as open).
    private var openCaption: String {
        let n = state.house.markedOpenOutsideIDs.count
        return n == 0 ? "None marked open · change in Rooms & openings" : "\(n) marked open · change in Rooms & openings"
    }

    private var wholeHome: Binding<HouseModel.WholeHomeAnswer?> {
        Binding(
            get: { state.house.wholeHomeInPlan },
            set: { newValue in
                Haptics.selection()
                state.setWholeHomeInPlan(newValue)
            })
    }

    private var basement: Binding<Bool?> {
        Binding(
            get: { state.house.hasBasement },
            set: { newValue in
                Haptics.selection()
                state.setHasBasement(newValue)
            })
    }

    /// Yes shows only while the marks are still the ones confirmed; after a change nothing is
    /// picked, so the question is asked again.
    private var openings: Binding<Bool?> {
        Binding(
            get: {
                if state.house.openingsMarksConfirmed { return true }
                return state.house.openingsAsMarked == false ? false : nil
            },
            set: { newValue in
                Haptics.selection()
                state.setOpeningsAsMarked(newValue)
            })
    }
}

/// One home question: a short label (amber while unanswered), an optional mono caption, and a
/// segmented picker. Nothing is picked while it has no answer.
@MainActor
struct HomeQuestionRow<Value: Hashable>: View {
    let title: String
    let icon: String
    let caption: String?
    let options: [(String, Value)]
    let selection: Binding<Value?>
    let pickerWidth: CGFloat
    let hint: String
    /// At the accessibility text sizes the question goes above a full-width picker.
    @Environment(\.dynamicTypeSize) private var textSize

    /// Written out by hand: the private Environment property above would otherwise make Swift's
    /// own initialiser private, and HomeQuestionsGroup (and other files) could not build this row.
    init(title: String, icon: String, caption: String?, options: [(String, Value)],
         selection: Binding<Value?>, pickerWidth: CGFloat, hint: String) {
        self.title = title
        self.icon = icon
        self.caption = caption
        self.options = options
        self.selection = selection
        self.pickerWidth = pickerWidth
        self.hint = hint
    }

    var body: some View {
        let unanswered = selection.wrappedValue == nil
        let big = textSize.isAccessibilitySize
        let layout = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.xs))
                         : AnyLayout(HStackLayout(spacing: Theme.Space.sm))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Label(title, systemImage: icon)
                    .font(.gsBody)
                    .foregroundStyle(unanswered ? Theme.amber : Theme.text)
                    .lineLimit(big ? nil : 2)
                    .minimumScaleFactor(0.8)
                if let caption = caption {
                    MonoCaption(caption)
                }
            }
            Spacer(minLength: Theme.Space.sm)
            Picker(title, selection: selection) {
                ForEach(options.indices, id: \.self) { i in
                    Text(options[i].0).tag(Value?.some(options[i].1))
                }
            }
            .pickerStyle(.segmented)
            .frame(width: big ? nil : pickerWidth)
            .frame(maxWidth: big ? .infinity : nil)
            // On the picker itself, where VoiceOver reads it (a hint on the row is not read).
            .accessibilityHint(Text(hint))
        }
        .padding(.vertical, Theme.Space.xs)
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
    }
}

/// Plan metres -> points on the screen, fitted to the drawing area with a little room around.
struct OpeningPlanMap {
    let scale: CGFloat
    let dx: CGFloat
    let dy: CGFloat
    let isValid: Bool

    init(bounds: CGRect, size: CGSize, margin: CGFloat = 0.8) {
        let b = bounds.insetBy(dx: -margin, dy: -margin)
        if b.width > 0.01, b.height > 0.01, size.width > 1, size.height > 1,
           b.width.isFinite, b.height.isFinite {
            let s = min(size.width / b.width, size.height / b.height)
            scale = s
            dx = (size.width - b.width * s) / 2 - b.minX * s
            dy = (size.height - b.height * s) / 2 - b.minY * s
            isValid = true
        } else {
            scale = 1
            dx = 0
            dy = 0
            isValid = false
        }
    }

    func onScreen(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * scale + dx, y: p.y * scale + dy)
    }
}

/// The changes the openings plan makes, kept free of SwiftUI so they can be tested
/// (GenSpotTests/OpeningUndoTests.swift).
///
/// Switching an outside opening to inside, or removing one, can lower the predicted CO, so a slip
/// of the finger must be easy to take back. Each change returns an `Undo` that puts that one
/// opening back exactly as it was (kind, open area, checked or not, its place in the list) and
/// shares again any wall the change stopped sharing with a neighbor. One step is kept.
enum OpeningEdits {
    /// A tap counts only this close to a bar, in points: half of Apple's 44 pt smallest tap
    /// target, so each bar has a 44 pt wide band you can hit (the old reach was 30 pt).
    static let tapReach: CGFloat = 22
    /// The nearest bar must be at least this many points nearer than the next one, or the tap is
    /// a toss-up between two openings and picks neither. About the width of the amber glow
    /// (12 pt) and well inside the 34 pt ring drawn round the picked one.
    static let tapClearWin: CGFloat = 10

    /// What one switch or remove changed, to put it back.
    struct Undo: Equatable {
        /// The opening exactly as it was before the change.
        let opening: HouseModel.Opening
        /// Where it sat in the list (a removed opening goes back to the same place).
        let index: Int
        /// Walls whose "shared with a neighbor" flag the change turned off.
        let unsharedWallIDs: [UUID]
        /// True for a remove, false for a switch.
        let wasRemoved: Bool
    }

    /// The opening a tap means, from its distance (points) to each bar: the nearest, if it is
    /// within tapReach and clearly nearer than any other. Otherwise nil (nothing changes).
    static func pick(_ distances: [(id: UUID, distance: CGFloat)]) -> UUID? {
        var bestID: UUID?
        var best = CGFloat.infinity
        var second = CGFloat.infinity
        for (id, d) in distances where d.isFinite && d >= 0 {
            if d < best {
                second = best
                best = d
                bestID = id
            } else if d < second {
                second = d
            }
        }
        guard let id = bestID, best < tapReach, second - best >= tapClearWin else { return nil }
        return id
    }

    /// Outside <-> inside, marked as checked. A door that turns out to be inside becomes a hallway
    /// door, and an archway or hallway that turns out to lead outside becomes a door, so the model
    /// sizes it as a doorway. Windows and vents keep their kind. Nil if there is no such opening.
    static func flip(_ id: UUID, in house: inout HouseModel) -> Undo? {
        guard let i = house.openings.firstIndex(where: { $0.id == id }) else { return nil }
        let before = house.openings[i]
        let sharedBefore = Set(house.walls.filter { $0.isShared }.map { $0.id })
        var o = before
        let toOutside = !o.leadsOutside
        o.leadsOutside = toOutside
        o.isLabeled = true
        switch o.kind {
        case .archway, .hallway, .opening:
            if toOutside { o.kind = .door }
        case .door:
            if !toOutside { o.kind = .hallway }
        case .window, .vent:
            break
        }
        if !toOutside {
            // Nothing comes in from outdoors here, so it is not an open window for the model.
            o.isOpen = false
            o.openArea = 0
        }
        house.openings[i] = o
        // A window or door that leads outside can't sit on a wall shared with a neighbor: that
        // wall stops being shared (the cautious way: an outside opening adds CO in the model).
        if toOutside { house.unshareWallsUnderOutsideOpenings() }
        let unshared = house.walls.filter { sharedBefore.contains($0.id) && !$0.isShared }.map { $0.id }
        return Undo(opening: before, index: i, unsharedWallIDs: unshared, wasRemoved: false)
    }

    /// Takes the opening out of the plan. Nil if there is no such opening.
    static func remove(_ id: UUID, in house: inout HouseModel) -> Undo? {
        guard let i = house.openings.firstIndex(where: { $0.id == id }) else { return nil }
        let before = house.openings.remove(at: i)
        return Undo(opening: before, index: i, unsharedWallIDs: [], wasRemoved: true)
    }

    /// Puts the opening back as it was (in its old place if it was removed) and shares again the
    /// walls the change unshared. Anything else changed since (home questions, other openings)
    /// stays as it is now.
    static func undo(_ step: Undo, in house: inout HouseModel) {
        if let i = house.openings.firstIndex(where: { $0.id == step.opening.id }) {
            house.openings[i] = step.opening
        } else {
            house.openings.insert(step.opening, at: min(max(0, step.index), house.openings.count))
        }
        for i in house.walls.indices where step.unsharedWallIDs.contains(house.walls[i].id) {
            house.walls[i].isShared = true
        }
        // Never leave an outside opening on a shared wall (a no-op when the old plan was sound).
        house.unshareWallsUnderOutsideOpenings()
    }
}
