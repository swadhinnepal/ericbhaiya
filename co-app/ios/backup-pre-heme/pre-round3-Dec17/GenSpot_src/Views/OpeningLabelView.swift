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
/// One tap on an opening switches it. "Looks right" marks them all as checked.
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
            .safeAreaInset(edge: .bottom) {
                AlarmReminder()
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.vertical, Theme.Space.sm)
            }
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
                    ScreenTitle(title: "Which ones lead outside?", caption: "OUR GUESS · TAP ANY THAT'S WRONG")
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
        return HStack(spacing: Theme.Space.lg) {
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
        return GeometryReader { geo in
            let map = OpeningPlanMap(bounds: house.buildingBounds, size: geo.size)
            Canvas { context, size in
                Self.draw(house: house, selected: selected,
                          map: OpeningPlanMap(bounds: house.buildingBounds, size: size),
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

        // 2. the walls: brighter where the wall faces the outdoors
        for wall in house.walls {
            var path = Path()
            path.move(to: map.onScreen(wall.start))
            path.addLine(to: map.onScreen(wall.end))
            let outside = wall.facesOutside
            context.stroke(path,
                           with: .color(outside ? Theme.ice.opacity(0.5) : Color.white.opacity(0.18)),
                           lineWidth: outside ? 1.5 : 1)
        }

        // 3. the room names, small and quiet
        for room in house.rooms {
            var text = context.resolve(Text(room.name).font(.system(size: 10, design: .rounded)))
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
        HStack(spacing: Theme.Space.sm) {
            if let id = selectedID, let o = state.house.openings.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(spokenName(o))
                        .font(.custom(HemeFonts.regular, size: 16, relativeTo: .body))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    MonoCaption(o.leadsOutside ? "LEADS OUTSIDE" : "INSIDE THE HOUSE",
                                color: o.leadsOutside ? Theme.amber : Theme.caption)
                }
                Spacer(minLength: Theme.Space.sm)
                QuietLink(title: "Not real? Remove", color: Theme.danger,
                          hint: "Takes this opening out of the plan, for a hole the scan made up") {
                    remove(id)
                }
            } else {
                MonoCaption("TAP A WINDOW OR DOOR ON THE PLAN TO SWITCH IT")
                Spacer(minLength: 0)
            }
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .contain)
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

    /// A tap on the plan: switch the nearest opening, if the tap was close enough to one.
    private func tap(at point: CGPoint, map: OpeningPlanMap) {
        guard map.isValid else { return }
        var bestID: UUID?
        var bestDistance: CGFloat = 30                    // points: about a fingertip
        for o in state.house.openings {
            let (a, b) = Self.barEnds(for: o)
            let d = Self.distance(from: point, toSegment: map.onScreen(a), map.onScreen(b))
            if d.isFinite, d < bestDistance {
                bestDistance = d
                bestID = o.id
            }
        }
        if let id = bestID {
            flip(id)
        }
    }

    /// Outside <-> inside. A door that turns out to be inside becomes a hallway door, and an
    /// archway or hallway that turns out to lead outside becomes a door, so the model sizes it as
    /// a doorway. Windows and vents keep their kind.
    private func flip(_ id: UUID) {
        guard let i = state.house.openings.firstIndex(where: { $0.id == id }) else { return }
        var o = state.house.openings[i]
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
        state.house.openings[i] = o
        selectedID = id
        Haptics.selection()
    }

    /// The scan saw a hole that isn't there. Take it out of the plan.
    private func remove(_ id: UUID) {
        Haptics.warning()
        state.house.openings.removeAll { $0.id == id }
        selectedID = nil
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

    var body: some View {
        let unanswered = state.house.attachedGarage == nil && state.house.garageRects.isEmpty
        HStack(spacing: Theme.Space.sm) {
            Label("Attached garage?", systemImage: "car")
                .font(.gsBody)
                .foregroundStyle(unanswered ? Theme.amber : Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: Theme.Space.sm)
            Picker("Attached garage?", selection: answer) {
                Text("Yes").tag(Bool?.some(true))
                Text("No").tag(Bool?.some(false))
            }
            .pickerStyle(.segmented)
            .frame(width: 128)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
        .accessibilityHint(Text("Heme shows no Lower risk until this is answered. A garage must also be added in Rooms."))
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
            HomeQuestionRow(title: "Basement?", icon: "stairs", caption: nil,
                            options: [("Yes", true), ("No", false)],
                            selection: basement, pickerWidth: 128,
                            hint: "Heme's tests had no Lower-risk answers for homes with a basement, so Yes shows Warning.")
            Hairline()
            HomeQuestionRow(title: "Windows & doors as marked?", icon: "window.vertical.open",
                            caption: openCaption,
                            options: [("Yes", true), ("No", false)],
                            selection: openings, pickerWidth: 128,
                            hint: "Confirms which windows and doors will be open while it runs. Change them in Rooms.")
        }
        .accessibilityElement(children: .contain)
    }

    /// "None marked open", "1 marked open", "3 marked open": the outside windows and doors marked
    /// open (the ones the CO model treats as open).
    private var openCaption: String {
        let n = state.house.markedOpenOutsideIDs.count
        return n == 0 ? "None marked open · change in Rooms" : "\(n) marked open · change in Rooms"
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

    var body: some View {
        let unanswered = selection.wrappedValue == nil
        HStack(spacing: Theme.Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Label(title, systemImage: icon)
                    .font(.gsBody)
                    .foregroundStyle(unanswered ? Theme.amber : Theme.text)
                    .lineLimit(2)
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
            .frame(width: pickerWidth)
        }
        .padding(.vertical, Theme.Space.xs)
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
        .accessibilityHint(Text(hint))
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
