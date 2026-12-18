import SwiftUI

/// Step 1b: check every hole the scan found, one at a time.
///
/// Apple's RoomPlan finds the windows, doors and open doorways, but it cannot tell us what is on the
/// other side of them. Most people scan only the part of the house near the generator, so the space
/// behind an archway is usually just the hallway or a room nobody scanned - not the outdoors. If the
/// app guessed wrong, outside air (and the generator's exhaust) would seem to blow in through the
/// middle of the house, which is exactly what we don't want.
///
/// So this screen walks through the openings one by one: pick what each one is, then say whether it
/// leads outside. Only the ones that lead outside feed the CO model.
@MainActor
struct OpeningLabelView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    /// Open the review on this opening instead of the first unchecked one (used by RoomEditorView).
    var startID: UUID?

    /// The openings to go through, by id. Taken once, so deleting one doesn't shuffle the list.
    @State private var queue: [UUID] = []
    @State private var index = 0
    @State private var loaded = false

    /// `OpeningLabelView()` starts at the first opening nobody has checked yet.
    init(startID: UUID? = nil) {
        self.startID = startID
    }

    // MARK: layout

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Space.md) {
                if let opening = currentOpening {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.Space.md) {
                            progressRow
                            sketchCard(opening)
                            factsCard(opening)
                            kindCard(opening)
                            outsideCard(opening)
                            creditLine
                        }
                        .padding(Theme.Space.xl)
                    }
                    bottomBar
                        .padding(.horizontal, Theme.Space.xl)
                        .padding(.bottom, Theme.Space.sm)
                } else {
                    finishedScreen
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Check the openings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.ember)
        .preferredColorScheme(.dark)
        .onAppear(perform: load)
        .onDisappear(perform: finish)
    }

    // MARK: progress

    private var progressRow: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            HStack {
                Tag(text: "\(min(index + 1, max(1, queue.count))) OF \(queue.count)", color: Theme.ice)
                Spacer(minLength: Theme.Space.sm)
                Tag(text: state.house.scanMode.label.uppercased(), color: Theme.dim)
            }
            ProgressLine(fraction: Double(fraction))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Opening \(min(index + 1, max(1, queue.count))) of \(queue.count)"))
    }

    private var fraction: CGFloat {
        guard queue.count > 0 else { return 0 }
        return CGFloat(min(index, queue.count)) / CGFloat(queue.count)
    }

    // MARK: the little plan sketch

    /// A small top-down drawing of the scanned space, with this opening glowing on it.
    /// Drawn here with Canvas so it stays simple: rooms as boxes, walls as lines, this opening as a
    /// bright bar with an arrow showing which way it faces.
    private func sketchCard(_ opening: HouseModel.Opening) -> some View {
        let house = state.house          // copied here, so the drawing below is plain geometry
        return GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                Text("Where it is").font(.gsHeadline)
                Canvas { context, size in
                    Self.draw(opening: opening, house: house, in: context, size: size)
                }
                .frame(height: 190)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: Theme.Corner.control).fill(Theme.background.opacity(0.7)))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("A small top-down drawing of the scanned space, with this opening glowing on it"))
                HStack(spacing: Theme.Space.sm) {
                    legendDot(Theme.amber, "this one")
                    legendDot(Theme.ice, "leads outside")
                    legendDot(Color.white.opacity(0.35), "inside the house")
                }
                .font(.gsTag)
                .foregroundStyle(Theme.dim)
            }
        }
    }

    private func legendDot(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
        }
    }

    nonisolated static func draw(opening: HouseModel.Opening, house: HouseModel,
                                 in context: GraphicsContext, size: CGSize) {
        // The part of the plan we draw, with a bit of room around it.
        let b = house.buildingBounds.insetBy(dx: -1.0, dy: -1.0)
        guard b.width > 0.01, b.height > 0.01, size.width > 1, size.height > 1 else { return }
        let scale = min(size.width / b.width, size.height / b.height)
        let dx = (size.width - b.width * scale) / 2 - b.minX * scale
        let dy = (size.height - b.height * scale) / 2 - b.minY * scale
        func onScreen(_ p: CGPoint) -> CGPoint {
            CGPoint(x: p.x * scale + dx, y: p.y * scale + dy)
        }

        // 1. the rooms, as pale boxes
        for room in house.rooms {
            let r = room.rect
            let box = CGRect(origin: onScreen(CGPoint(x: r.minX, y: r.minY)),
                             size: CGSize(width: r.width * scale, height: r.height * scale))
            let path = Path(roundedRect: box, cornerRadius: 3)
            context.fill(path, with: .color(Theme.ice.opacity(0.07)))
            context.stroke(path, with: .color(Theme.ice.opacity(0.22)), lineWidth: 1)
        }

        // 2. the walls: brighter where the scan says the wall faces the outdoors
        for wall in house.walls {
            var path = Path()
            path.move(to: onScreen(wall.start))
            path.addLine(to: onScreen(wall.end))
            let outside = wall.facesOutside
            context.stroke(path,
                           with: .color(outside ? Theme.ice.opacity(0.55) : Color.white.opacity(0.22)),
                           lineWidth: outside ? 2 : 1)
        }

        // 3. the other openings, as short bars
        for other in house.openings where other.id != opening.id {
            let bar = barPath(for: other, scale: scale, onScreen: onScreen)
            let color = other.leadsOutside ? Theme.ice.opacity(0.75) : Color.white.opacity(0.35)
            context.stroke(bar, with: .color(color), lineWidth: 3)
        }

        // 4. this one, glowing, with an arrow for the way it faces
        let bar = barPath(for: opening, scale: scale, onScreen: onScreen)
        context.stroke(bar, with: .color(Theme.amber.opacity(0.35)), lineWidth: 10)
        context.stroke(bar, with: .color(Theme.amber), lineWidth: 4)

        let centre = onScreen(opening.position)
        let n = unitNormal(opening.outwardNormal)
        var arrow = Path()
        arrow.move(to: centre)
        arrow.addLine(to: CGPoint(x: centre.x + n.dx * 22, y: centre.y + n.dy * 22))
        context.stroke(arrow, with: .color(Theme.amber.opacity(0.8)), lineWidth: 2)
        let head = CGRect(x: centre.x + n.dx * 22 - 3, y: centre.y + n.dy * 22 - 3, width: 6, height: 6)
        context.fill(Path(ellipseIn: head), with: .color(Theme.amber))

        // 5. the name of the room this opening belongs to
        if let room = house.room(for: opening) {
            var text = context.resolve(Text(room.name).font(.system(size: 10, design: .rounded)))
            text.shading = .color(Theme.text)
            context.draw(text, at: onScreen(room.center), anchor: .center)
        }
    }

    /// The opening drawn as a bar lying along its wall: its width, across the way it faces.
    nonisolated static func barPath(for opening: HouseModel.Opening, scale: CGFloat,
                                    onScreen: (CGPoint) -> CGPoint) -> Path {
        let n = unitNormal(opening.outwardNormal)
        let along = CGVector(dx: -n.dy, dy: n.dx)          // turned 90 degrees: along the wall
        let half = CGFloat(max(0.2, opening.width) / 2)
        let a = CGPoint(x: opening.position.x + along.dx * half, y: opening.position.y + along.dy * half)
        let c = CGPoint(x: opening.position.x - along.dx * half, y: opening.position.y - along.dy * half)
        var path = Path()
        path.move(to: onScreen(a))
        path.addLine(to: onScreen(c))
        return path
    }

    /// The "points out of the house" arrow, made exactly one unit long (it may be 0 in an old plan).
    nonisolated static func unitNormal(_ v: CGVector) -> CGVector {
        let length = hypot(v.dx, v.dy)
        guard length > 0.0001, length.isFinite else { return CGVector(dx: 0, dy: -1) }
        return CGVector(dx: v.dx / length, dy: v.dy / length)
    }

    // MARK: what the scan knows about this one

    private func factsCard(_ opening: HouseModel.Opening) -> some View {
        let room = state.house.room(for: opening)
        let feet = opening.width * 3.28084
        return GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                HStack {
                    Text(room?.name ?? "Scanned space")
                        .font(.gsHeadline)
                    Spacer(minLength: Theme.Space.sm)
                    if !opening.isLabeled {
                        Tag(text: "NEEDS CHECKING", color: Theme.amber)
                    } else {
                        Tag(text: "CHECKED", color: Theme.ice)
                    }
                }
                Text(String(format: "%.1f ft wide (%.2f m)", feet, opening.width)
                     + " · " + wallPhrase(opening.outwardNormal))
                    .font(.gsBody)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if opening.kind == .window || opening.kind == .vent {
                    Text(String(format: "Sits %.1f m above the floor.", opening.sillHeight))
                        .font(.gsCaption)
                        .foregroundStyle(Theme.dim)
                }
                Text("RoomPlan's guess: \(opening.kind.label.lowercased()).")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
            }
        }
    }

    // MARK: pick what it is

    private func kindCard(_ opening: HouseModel.Opening) -> some View {
        GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                Text("What is it?").font(.gsHeadline)
                Text("RoomPlan found the hole; only you know what is on the other side.")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Theme.Space.sm) {
                    kindButton(.window, "Window", "window.casement", opening)
                    kindButton(.door, "Door", "door.left.hand.closed", opening)
                }
                HStack(spacing: Theme.Space.sm) {
                    kindButton(.archway, "Archway", "arrow.up.and.down.square", opening,
                               note: "opening to another room")
                    kindButton(.hallway, "Hallway", "arrow.left.and.right.square", opening,
                               note: "doorway to a hall or a room")
                }
                HStack(spacing: Theme.Space.sm) {
                    kindButton(.vent, "Vent", "wind", opening)
                    notRealButton(opening)
                }
            }
        }
    }

    private func kindButton(_ kind: HouseModel.OpeningKind, _ title: String, _ icon: String,
                            _ opening: HouseModel.Opening, note: String? = nil) -> some View {
        // Older plans call an archway an "opening", so that counts as the archway button.
        let chosen = opening.kind == kind || (kind == .archway && opening.kind == .opening)
        return Button {
            Haptics.selection()
            choose(kind, for: opening.id)
        } label: {
            VStack(spacing: Theme.Space.xs) {
                Image(systemName: icon).font(.title3)
                Text(title)
                    .font(.system(.callout, design: .rounded).weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let note = note {
                    Text(note)
                        .font(.gsFootnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // A tick, so the chosen one is not only a different colour.
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.caption2)
                    .foregroundStyle(chosen ? Theme.ice : Theme.faint)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 74)
            .padding(.vertical, Theme.Space.sm)
            .foregroundStyle(chosen ? Theme.ice : Theme.text)
            .background(
                RoundedRectangle(cornerRadius: Theme.Corner.control)
                    .fill(chosen ? Theme.ice.opacity(0.16) : Theme.background.opacity(0.6))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Corner.control)
                        .stroke(chosen ? Theme.ice : Theme.hairline, lineWidth: chosen ? 1.5 : 0.5))
            )
            .shadow(color: Theme.ice.opacity(chosen ? 0.35 : 0), radius: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(note == nil ? title : "\(title), \(note ?? "")"))
        .accessibilityHint(Text("Says what this opening is"))
        .accessibilityAddTraits(chosen ? [.isSelected, .isButton] : [.isButton])
    }

    private func notRealButton(_ opening: HouseModel.Opening) -> some View {
        Button {
            Haptics.warning()
            notReal(opening.id)
        } label: {
            VStack(spacing: Theme.Space.xs) {
                Image(systemName: "trash").font(.title3)
                Text("Not real")
                    .font(.system(.callout, design: .rounded).weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("the scan made it up")
                    .font(.gsFootnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 74)
            .padding(.vertical, Theme.Space.sm)
            .foregroundStyle(Theme.danger)
            .background(
                RoundedRectangle(cornerRadius: Theme.Corner.control)
                    .fill(Theme.background.opacity(0.6))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Corner.control)
                        .stroke(Theme.danger.opacity(0.4), lineWidth: 0.5))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text("Not real, the scan made it up"))
        .accessibilityHint(Text("Takes this opening out of the plan"))
    }

    // MARK: does it lead outside?

    private func outsideCard(_ opening: HouseModel.Opening) -> some View {
        GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                Toggle(isOn: Binding(
                    get: { opening.leadsOutside },
                    set: { setLeadsOutside($0, for: opening.id) })) {
                        Label("Leads outside", systemImage: "arrow.up.forward.square")
                            .font(.gsHeadline)
                    }
                    .tint(Theme.amber)
                    .accessibilityHint(Text("On means outdoor air can come in here, so the model counts it"))
                Text(opening.leadsOutside
                     ? "On: outdoor air comes in here, so the model counts it. Turn it off if the other side is another room."
                     : "Off: it joins two parts of the inside of the house, so no outdoor air comes in here.")
                    .font(.gsCaption)
                    .foregroundStyle(opening.leadsOutside ? Theme.amber : Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Set for you from your choice above. Flip it if you know better - for example an archway straight onto a porch.")
                    .font(.gsFootnote)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: Theme.Corner.card)
            .stroke(Theme.amber.opacity(opening.leadsOutside ? 0.5 : 0), lineWidth: 1))
    }

    private var creditLine: some View {
        Text("The walls, windows, doors and doorways were found by Apple RoomPlan on this phone. It cannot see what is on the other side of a wall, so you tell it here.")
            .font(.gsFootnote)
            .foregroundStyle(Theme.dim)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: bottom buttons

    private var bottomBar: some View {
        VStack(spacing: Theme.Space.sm) {
            GlowButton(title: index + 1 >= queue.count ? "Done" : "Next opening",
                       systemImage: index + 1 >= queue.count ? "checkmark" : "arrow.right",
                       color: Theme.ice,
                       hint: index + 1 >= queue.count
                           ? "Closes this screen and works the prediction out again"
                           : "Moves on to the next opening") {
                next()
            }
            HStack(spacing: Theme.Space.xxl) {
                if index > 0 {
                    quietButton("Back") { index -= 1 }
                }
                quietButton("Skip all") { dismiss() }
            }
        }
    }

    /// The quiet text buttons at the bottom. 44pt tall, so they are easy to hit.
    private func quietButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.gsCaption)
                .foregroundStyle(Theme.dim)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }

    private var finishedScreen: some View {
        VStack(spacing: Theme.Space.md) {
            Spacer()
            GlowCard {
                VStack(alignment: .leading, spacing: Theme.Space.sm) {
                    Label(queue.isEmpty ? "No windows or doorways found" : "All openings checked",
                          systemImage: queue.isEmpty ? "questionmark.circle.fill" : "checkmark.circle.fill")
                        .font(.gsHeadline)
                        .foregroundStyle(queue.isEmpty ? Theme.amber : Theme.ice)
                    Text(queue.isEmpty
                         ? "The scan found no windows, doors or doorways. Scan again and point the phone at every window and door, or check the list under Rooms & openings."
                         : "\(state.house.outsideOpenings.count) of \(state.house.openings.count) lead outside. Only those feed the model.")
                        .font(.gsBody)
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            GlowButton(title: "Back to the scan", systemImage: "checkmark", color: Theme.ice) {
                dismiss()
            }
            if !queue.isEmpty {
                quietButton("Go through them again") { index = 0 }
            }
            Spacer()
        }
        .padding(Theme.Space.xl)
    }

    // MARK: the opening we're on

    private var currentOpening: HouseModel.Opening? {
        guard loaded, index >= 0, index < queue.count else { return nil }
        let id = queue[index]
        return state.house.openings.first { $0.id == id }
    }

    private func load() {
        guard !loaded else { return }
        queue = state.house.openings.map(\.id)
        if let startID = startID, let at = queue.firstIndex(of: startID) {
            index = at
        } else {
            // Start at the first one nobody has checked yet, so coming back here carries on.
            index = queue.firstIndex { id in
                state.house.openings.first { $0.id == id }?.isLabeled == false
            } ?? 0
        }
        loaded = true
    }

    // MARK: changes

    /// The user says what this opening is. "Leads outside" follows from the choice: a window, door
    /// or vent leads outdoors, an archway or hallway joins two rooms inside.
    private func choose(_ kind: HouseModel.OpeningKind, for id: UUID) {
        guard let i = state.house.openings.firstIndex(where: { $0.id == id }) else { return }
        var o = state.house.openings[i]
        o.kind = kind
        o.leadsOutside = !kind.isInteriorByDefault
        o.isLabeled = true
        if kind != .window && kind != .vent { o.sillHeight = 0 }     // these start at the floor
        if !o.leadsOutside {
            // Nothing comes in from outdoors here, so it is not an open window for the model.
            o.isOpen = false
            o.openArea = 0
        }
        state.house.openings[i] = o
    }

    private func setLeadsOutside(_ value: Bool, for id: UUID) {
        guard let i = state.house.openings.firstIndex(where: { $0.id == id }) else { return }
        var o = state.house.openings[i]
        o.leadsOutside = value
        o.isLabeled = true
        if !value {
            o.isOpen = false
            o.openArea = 0
        }
        state.house.openings[i] = o
    }

    /// The scan saw a hole that isn't there. Take it out of the plan.
    private func notReal(_ id: UUID) {
        state.house.openings.removeAll { $0.id == id }
        if let at = queue.firstIndex(of: id) { queue.remove(at: at) }
        if index > queue.count { index = queue.count }
    }

    private func next() {
        if index + 1 >= queue.count {
            dismiss()
        } else {
            index += 1
        }
    }

    /// Run the prediction again with the corrected openings, and save a scanned house on the phone.
    private func finish() {
        state.runPrediction()
        if !state.usingDemoHouse { ScanStore.saveHouse(state.house) }
    }

    /// Which wall an opening is on, in words. A compass word only when the plan's north is known
    /// ("on the north-east wall"); otherwise the side of the plan, because the top of a scanned plan
    /// is not north ("on the top-right side of the plan").
    private func wallPhrase(_ outward: CGVector) -> String {
        if let word = state.house.compassWord(forPlanDirection: outward) { return "on the \(word) wall" }
        return "on the \(HouseModel.planSideWord(outward)) side of the plan"
    }
}
