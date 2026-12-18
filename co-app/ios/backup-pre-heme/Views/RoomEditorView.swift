import SwiftUI

/// Check and fix what the scan found, before predicting:
///   - Rooms: name, bedroom or not, and which floor it is on.
///   - Openings: what each one is (window, door, archway, hallway, vent), whether it leads outside,
///     and which ones will be open tonight and how far. OpeningLabelView does the same thing one at
///     a time with a picture; this screen is the whole list at once.
///   - An attached garage: not a room, but part of the building the wind flows around.
///   - Where north is (NorthCard): the wind forecast is a true compass direction, and a scanned plan
///     is turned however the phone faced, so north has to be checked or set here.
/// Changes go straight into the house plan. The prediction runs again when you close this sheet.
/// Walls, windows, doors and room types come from Apple RoomPlan; this screen lets you correct them.
struct RoomEditorView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var garageOn = false
    @State private var garageSide: GarageSide = .south
    @State private var garageSize: GarageSize = .twoCars
    @State private var garageSlide = 0.5
    @State private var roomToRemove: UUID?
    /// The guided one-at-a-time review of the openings. nil = closed; a UUID = start on that one.
    @State private var labelFrom: UUID?
    @State private var showLabeler = false

    // MARK: choices

    /// Which floor a room is on. The CO model needs each room's floor height (FEATURE_SPEC: floor_z).
    enum FloorLevel: String, CaseIterable, Identifiable {
        case basement = "Basement", ground = "Ground", upstairs = "Upstairs"
        var id: String { rawValue }

        /// Floor height above the ground, in metres.
        var height: Double {
            switch self {
            case .basement: return -2.4
            case .ground: return 0
            case .upstairs: return 2.7
            }
        }

        static func from(height z: Double) -> FloorLevel {
            if z < -1.0 { return .basement }
            if z > 1.3 { return .upstairs }
            return .ground
        }
    }

    /// Which side of the PLAN the garage is on: north = the top of the plan, east = its right side,
    /// and so on. For a scanned plan the top is not really north, so the picker shows each side's
    /// real compass direction (or top / right / bottom / left while north isn't set).
    enum GarageSide: String, CaseIterable, Identifiable {
        case north = "North", east = "East", south = "South", west = "West"
        var id: String { rawValue }
        var runsUpDown: Bool { self == .east || self == .west }

        /// Pointing out of the house on this side, on the plan (x right, y down).
        var planOutward: CGVector {
            switch self {
            case .north: return CGVector(dx: 0, dy: -1)
            case .east: return CGVector(dx: 1, dy: 0)
            case .south: return CGVector(dx: 0, dy: 1)
            case .west: return CGVector(dx: -1, dy: 0)
            }
        }

        /// What the picker shows: "NE" etc. when north is known, else the side of the plan.
        func label(in house: HouseModel) -> String {
            if house.isNorthKnown, let b = house.trueBearing(ofPlanDirection: planOutward) {
                let i = Int((b / 22.5).rounded())
                return Weather.compassPoints[((i % 16) + 16) % 16]
            }
            switch self {
            case .north: return "Top"
            case .east: return "Right"
            case .south: return "Bottom"
            case .west: return "Left"
            }
        }
    }

    enum GarageSize: String, CaseIterable, Identifiable {
        case oneCar = "1 car", twoCars = "2 cars", threeCars = "3 cars"
        var id: String { rawValue }

        /// Width along the house wall, in metres (about 12, 20 and 30 ft).
        var width: Double {
            switch self {
            case .oneCar: return 3.7
            case .twoCars: return 6.1
            case .threeCars: return 9.1
            }
        }

        /// How far a garage sticks out from the house (about 20 ft).
        static let depth = 6.1
    }

    // MARK: layout

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.md) {
                    HousePlanView(showFlow: false, showZone: false, editable: false, margin: 3)
                        .frame(height: 230)
                        .clipped()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("A top-down plan of the scanned house"))
                    summary

                    VStack(alignment: .leading, spacing: Theme.Space.md) {
                        sectionTitle("NORTH")
                        NorthCard()
                    }

                    VStack(alignment: .leading, spacing: Theme.Space.md) {
                        sectionTitle("ROOMS")
                        ForEach(state.house.rooms) { room in
                            roomCard(room.id)
                        }
                    }

                    VStack(alignment: .leading, spacing: Theme.Space.md) {
                        sectionTitle("OPENINGS")
                        Text("Say what each one is and whether it leads outside. Only the ones that lead outside let outdoor air in, so an archway into the hallway should be turned off. Then mark the ones that will be open tonight, for example a window opened a crack for an extension cord.")
                            .font(.gsCaption)
                            .foregroundStyle(Theme.dim)
                            .fixedSize(horizontal: false, vertical: true)
                        if state.house.openings.isEmpty {
                            EmptyStateCard(systemImage: "rectangle.on.rectangle",
                                           title: "No openings found",
                                           message: "The scan found no windows, doors or doorways. Scan again and point the phone at every window and outside door.",
                                           tint: Theme.amber)
                        } else {
                            GlowButton(title: state.house.unlabeledOpenings.isEmpty
                                       ? "Go through them one at a time"
                                       : "Check \(state.house.unlabeledOpenings.count) openings one at a time",
                                       systemImage: "rectangle.on.rectangle",
                                       color: state.house.unlabeledOpenings.isEmpty ? Theme.ice : Theme.amber) {
                                labelFrom = nil
                                showLabeler = true
                            }
                        }
                        ForEach(openingItems) { item in
                            openingCard(item)
                        }
                    }

                    VStack(alignment: .leading, spacing: Theme.Space.md) {
                        sectionTitle("GARAGE")
                        garageCard
                    }

                    Text("Walls, windows, doors, doorways, floors and room types were found by Apple RoomPlan, on this phone. RoomPlan cannot see what is on the other side of a wall, so you say which openings lead outside. Fix anything else it got wrong here.")
                        .font(.gsFootnote)
                        .foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Theme.Space.xs)
                }
                .padding(Theme.Space.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Rooms & openings")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showLabeler) {
                OpeningLabelView(startID: labelFrom).environmentObject(state)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Remove this room from the plan?", isPresented: removeDialogShown, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    if let id = roomToRemove { removeRoom(id) }
                    roomToRemove = nil
                }
                Button("Keep it", role: .cancel) { roomToRemove = nil }
            } message: {
                Text("Use this for a closet or a space that isn't really a room. Its windows and doors join the nearest room.")
            }
        }
        .tint(Theme.ember)
        .preferredColorScheme(.dark)
        .onAppear(perform: loadGarage)
        .onChange(of: garageOn) { applyGarage() }
        .onChange(of: garageSide) { applyGarage() }
        .onChange(of: garageSize) { applyGarage() }
        .onChange(of: garageSlide) { applyGarage() }
        .onDisappear(perform: finish)
    }

    private func sectionTitle(_ text: String) -> some View {
        SectionLabel(text)
            .padding(.top, Theme.Space.xs)
    }

    private var summary: some View {
        let house = state.house
        let open = house.openings.filter { $0.isOpen }
        let openArea = open.reduce(0.0) { $0 + $1.openArea }
        let bedrooms = house.rooms.filter { $0.isBedroom }.count
        let unchecked = house.unlabeledOpenings.count
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Space.xs) {
                Tag(text: "\(house.rooms.count) ROOMS", color: Theme.ice)
                Tag(text: "\(bedrooms) BEDROOMS", color: bedrooms == 0 ? Theme.amber : Theme.ice)
                Tag(text: "\(house.outsideOpenings.count) LEAD OUTSIDE", color: Theme.ice)
                if unchecked > 0 { Tag(text: "\(unchecked) TO CHECK", color: Theme.amber) }
                Tag(text: open.isEmpty ? "ALL CLOSED" : "\(open.count) OPEN · " + String(format: "%.2f m²", openArea),
                    color: open.isEmpty ? Theme.dim : Theme.amber)
                Tag(text: house.scanMode.label.uppercased(), color: Theme.dim)
                Tag(text: house.isNorthKnown ? "NORTH SET" : "NORTH NOT SET",
                    color: house.isNorthKnown ? Theme.dim : Theme.amber)
                if !house.garageRects.isEmpty { Tag(text: "GARAGE", color: Theme.dim) }
            }
        }
    }

    // MARK: rooms

    private func roomCard(_ id: UUID) -> some View {
        let room = roomBinding(id)
        let value = room.wrappedValue
        let count = state.house.openings.filter { state.house.room(for: $0)?.id == id }.count
        return GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                HStack(spacing: Theme.Space.sm) {
                    TextField("Room name", text: room.name)
                        .font(.gsHeadline)
                        .textInputAutocapitalization(.words)
                        .accessibilityLabel(Text("Room name"))
                    Tag(text: String(format: "%.1f × %.1f m", Double(value.size.width), Double(value.size.height)))
                }
                Toggle(isOn: room.isBedroom) {
                    Label("Bedroom: someone sleeps here", systemImage: "bed.double")
                        .font(.gsBody)
                }
                .tint(Theme.ice)
                .accessibilityHint(Text("Bedrooms are the rooms GenSpot warns about first"))
                Picker("Floor", selection: floorChoice(room)) {
                    ForEach(FloorLevel.allCases) { level in
                        Text(level.rawValue).tag(level)
                    }
                }
                .pickerStyle(.segmented)
                HStack {
                    Text(count == 1 ? "1 window or door" : "\(count) windows and doors")
                        .font(.gsCaption)
                        .foregroundStyle(Theme.dim)
                    Spacer()
                    if state.house.rooms.count > 1 {
                        Button(role: .destructive) {
                            roomToRemove = id
                        } label: {
                            Label("Not a room", systemImage: "trash").font(.caption)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: Theme.Corner.card)
            .stroke(Theme.ice.opacity(value.isBedroom ? 0.45 : 0), lineWidth: 1))
    }

    /// Reads and writes one room by its id (still works after a room is removed).
    private func roomBinding(_ id: UUID) -> Binding<HouseModel.Room> {
        Binding(
            get: {
                state.house.rooms.first { $0.id == id }
                    ?? HouseModel.Room(name: "", center: .zero, size: .zero, isBedroom: false)
            },
            set: { new in
                if let i = state.house.rooms.firstIndex(where: { $0.id == id }) { state.house.rooms[i] = new }
            })
    }

    private func floorChoice(_ room: Binding<HouseModel.Room>) -> Binding<FloorLevel> {
        Binding(
            get: { FloorLevel.from(height: room.wrappedValue.floorZ) },
            set: { room.wrappedValue.floorZ = $0.height })
    }

    private var removeDialogShown: Binding<Bool> {
        Binding(
            get: { roomToRemove != nil },
            set: { if !$0 { roomToRemove = nil } })
    }

    private func removeRoom(_ id: UUID) {
        var house = state.house
        guard house.rooms.count > 1 else { return }
        house.rooms.removeAll { $0.id == id }
        for i in house.openings.indices where house.openings[i].roomID == id {
            house.openings[i].roomID = nil      // HouseModel.room(for:) then picks the nearest room
        }
        state.house = house
    }

    // MARK: windows and doors

    private struct OpeningItem: Identifiable {
        let id: UUID
        let title: String
        let roomOrder: Int
        let kindOrder: Int
        let number: Int
    }

    /// Every opening, numbered by kind ("Window 3"), listed room by room.
    private var openingItems: [OpeningItem] {
        let house = state.house
        var counts: [HouseModel.OpeningKind: Int] = [:]
        var items: [OpeningItem] = []
        for o in house.openings {
            // Old plans call an archway an "opening", so both are numbered as archways.
            let kind: HouseModel.OpeningKind = o.kind == .opening ? .archway : o.kind
            let n = (counts[kind] ?? 0) + 1
            counts[kind] = n
            let roomID = house.room(for: o)?.id
            let roomOrder = house.rooms.firstIndex { $0.id == roomID } ?? Int.max
            let kindOrder = HouseModel.OpeningKind.allCases.firstIndex(of: kind) ?? 0
            items.append(OpeningItem(id: o.id, title: "\(kind.label) \(n)", roomOrder: roomOrder,
                                     kindOrder: kindOrder, number: n))
        }
        return items.sorted { a, b in
            if a.roomOrder != b.roomOrder { return a.roomOrder < b.roomOrder }
            if a.kindOrder != b.kindOrder { return a.kindOrder < b.kindOrder }
            return a.number < b.number
        }
    }

    private func openingCard(_ item: OpeningItem) -> some View {
        let opening = openingBinding(item.id)
        let value = opening.wrappedValue
        return GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                HStack(spacing: Theme.Space.sm) {
                    Image(systemName: icon(for: value))
                        .foregroundStyle(value.isOpen ? Theme.amber : Theme.ice)
                    Text(item.title).font(.gsHeadline)
                    if !value.isLabeled { Tag(text: "NEEDS CHECKING", color: Theme.amber) }
                    Spacer(minLength: Theme.Space.xs)
                    Picker("Room", selection: roomChoice(opening)) {
                        ForEach(state.house.rooms) { r in
                            Text(r.name).tag(Optional(r.id))
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
                Text(details(value))
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)

                // What it is. Picking a kind also sets "leads outside" and counts as checked.
                Picker("What it is", selection: kindChoice(opening)) {
                    ForEach(Self.kindChoices, id: \.self) { kind in
                        Text(kind.label).tag(kind)
                    }
                }
                .pickerStyle(.menu)

                Toggle(isOn: outsideToggle(opening)) {
                    Label("Leads outside", systemImage: "arrow.up.forward.square").font(.gsBody)
                }
                .tint(Theme.amber)
                .accessibilityHint(Text("On means outdoor air can come in here, so the model counts it"))

                if value.leadsOutside {
                    Toggle("Open tonight", isOn: openToggle(opening))
                        .tint(Theme.amber)
                    if value.isOpen {
                        openAmount(opening)
                    }
                } else {
                    Text("This one joins two parts of the inside of the house, so no outdoor air comes in through it and the model leaves it out.")
                        .font(.gsCaption)
                        .foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button {
                    labelFrom = item.id
                    showLabeler = true
                } label: {
                    Label("See it on the plan", systemImage: "map")
                        .font(.gsCaption)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityHint(Text("Opens the picture of this opening, one at a time"))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: Theme.Corner.card)
            .stroke(Theme.amber.opacity(value.isOpen ? 0.55 : 0), lineWidth: 1))
        .shadow(color: Theme.amber.opacity(value.isOpen ? 0.3 : 0), radius: 12)
    }

    /// The kinds offered in the menu, in the order they make sense to a person. The old `.opening`
    /// name for an archway is not offered: it shows up as "Archway" instead.
    static let kindChoices: [HouseModel.OpeningKind] = [.window, .door, .archway, .hallway, .vent]

    /// Reads and writes the kind. Changing it sets "leads outside" from the new kind, the same way
    /// OpeningLabelView does, and marks the opening as checked.
    private func kindChoice(_ opening: Binding<HouseModel.Opening>) -> Binding<HouseModel.OpeningKind> {
        Binding(
            get: {
                let kind = opening.wrappedValue.kind
                return kind == .opening ? .archway : kind      // old plans say "opening"
            },
            set: { kind in
                var v = opening.wrappedValue
                v.kind = kind
                v.leadsOutside = !kind.isInteriorByDefault
                v.isLabeled = true
                if kind != .window && kind != .vent { v.sillHeight = 0 }
                if !v.leadsOutside {
                    v.isOpen = false
                    v.openArea = 0
                }
                opening.wrappedValue = v
            })
    }

    /// Reads and writes "leads outside". Turning it off also closes the opening, because nothing
    /// comes in from outdoors through it.
    private func outsideToggle(_ opening: Binding<HouseModel.Opening>) -> Binding<Bool> {
        Binding(
            get: { opening.wrappedValue.leadsOutside },
            set: { leads in
                var v = opening.wrappedValue
                v.leadsOutside = leads
                v.isLabeled = true
                if !leads {
                    v.isOpen = false
                    v.openArea = 0
                }
                opening.wrappedValue = v
            })
    }

    /// Reads and writes one window or door by its id.
    private func openingBinding(_ id: UUID) -> Binding<HouseModel.Opening> {
        Binding(
            get: {
                state.house.openings.first { $0.id == id }
                    ?? HouseModel.Opening(kind: .window, position: .zero, outwardNormal: CGVector(dx: 0, dy: -1),
                                          width: 1, sillHeight: 0)
            },
            set: { new in
                if let i = state.house.openings.firstIndex(where: { $0.id == id }) { state.house.openings[i] = new }
            })
    }

    /// Which room a window or door belongs to.
    private func roomChoice(_ opening: Binding<HouseModel.Opening>) -> Binding<UUID?> {
        Binding(
            get: { state.house.room(for: opening.wrappedValue)?.id },
            set: { opening.wrappedValue.roomID = $0 })
    }

    /// Opening sets a starting amount; closing sets the open area back to 0.
    private func openToggle(_ opening: Binding<HouseModel.Opening>) -> Binding<Bool> {
        Binding(
            get: { opening.wrappedValue.isOpen },
            set: { isOpen in
                var v = opening.wrappedValue
                v.isOpen = isOpen
                v.openArea = isOpen ? Self.startingArea(v) : 0
                opening.wrappedValue = v
            })
    }

    /// How far it is open. FEATURE_SPEC: a window's open area = width × how far it is pushed open;
    /// a door's = width × 2.0 m × the fraction it is open.
    @ViewBuilder private func openAmount(_ opening: Binding<HouseModel.Opening>) -> some View {
        let v = opening.wrappedValue
        let width = max(0.1, v.width)
        if Self.measuredByGap(v.kind) {
            let gap = v.openArea / width
            Text("Pushed open about \(Int((gap / 0.0254).rounded())) in (\(Int((gap * 100).rounded())) cm)")
                .font(.gsCaption)
            Slider(value: Binding(get: { min(1.0, max(0.02, opening.wrappedValue.openArea / width)) },
                                  set: { opening.wrappedValue.openArea = width * $0 }),
                   in: 0.02...1.0, step: 0.01)
                .tint(Theme.amber)
        } else {
            let fraction = v.openArea / (width * 2.0)
            Text(verbatim: "Open \(Int((fraction * 100).rounded()))% of the way")
                .font(.gsCaption)
            Slider(value: Binding(get: { min(1.0, max(0.05, opening.wrappedValue.openArea / (width * 2.0))) },
                                  set: { opening.wrappedValue.openArea = width * 2.0 * $0 }),
                   in: 0.05...1.0, step: 0.05)
                .tint(Theme.amber)
        }
        let range = Self.trainedRange(v.kind)
        Text(String(format: "Open area %.2f m²", v.openArea))
            .font(.gsTag)
            .foregroundStyle(Theme.amber)
        if v.openArea < range.lowerBound || v.openArea > range.upperBound {
            Text(String(format: "The model was trained on %.2f to %.2f m² for this kind of opening, so treat the result with extra care.",
                        range.lowerBound, range.upperBound))
                .font(.gsFootnote)
                .foregroundStyle(Theme.amber)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Windows and vents are measured by the gap; doors and doorways by the fraction open.
    private static func measuredByGap(_ kind: HouseModel.OpeningKind) -> Bool {
        kind == .window || kind == .vent
    }

    /// Window or vent: opened 10 cm (4 in). Door: a quarter open. Doorway with no door (an archway
    /// or a hallway): fully open, because there is nothing there to close.
    private static func startingArea(_ o: HouseModel.Opening) -> Double {
        let width = max(0.1, o.width)
        switch o.kind {
        case .window, .vent: return width * 0.10
        case .door: return width * 2.0 * 0.25
        case .opening, .archway, .hallway: return width * 2.0
        }
    }

    /// Open areas the CO model saw in training (FEATURE_SPEC: windows 0.04-0.72 m², doors 0.36-1.8 m²).
    private static func trainedRange(_ kind: HouseModel.OpeningKind) -> ClosedRange<Double> {
        measuredByGap(kind) ? 0.04...0.72 : 0.36...1.8
    }

    private func details(_ o: HouseModel.Opening) -> String {
        var parts = [String(format: "%.1f m wide", o.width), "faces " + state.house.directionWords(forPlanDirection: o.outwardNormal)]
        if o.kind == .window { parts.append(String(format: "sill %.1f m", o.sillHeight)) }
        parts.append(o.leadsOutside ? "leads outside" : "inside the house")
        return parts.joined(separator: " · ")
    }

    private func icon(for o: HouseModel.Opening) -> String {
        switch o.kind {
        case .window: return "window.casement"
        case .door: return o.isOpen ? "door.left.hand.open" : "door.left.hand.closed"
        case .opening, .archway: return "arrow.up.and.down.square"
        case .hallway: return "arrow.left.and.right.square"
        case .vent: return "wind"
        }
    }

    // MARK: garage

    private var garageCard: some View {
        GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                Toggle(isOn: $garageOn) {
                    Label("Attached garage", systemImage: "car")
                }
                .tint(Theme.ice)
                Text("A garage is not a room, so it gets no prediction. But it makes the building bigger, and that changes how the wind carries exhaust around the house.")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                if garageOn {
                    Text(state.house.isNorthKnown ? "Side of the house" : "Side of the plan (north isn't set)")
                        .font(.gsCaption)
                        .foregroundStyle(Theme.dim)
                    Picker("Side", selection: $garageSide) {
                        ForEach(GarageSide.allCases) { side in
                            Text(side.label(in: state.house)).tag(side)
                        }
                    }
                    .pickerStyle(.segmented)
                    Picker("Size", selection: $garageSize) {
                        ForEach(GarageSize.allCases) { size in
                            Text(size.rawValue).tag(size)
                        }
                    }
                    .pickerStyle(.segmented)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Slide along the wall")
                            .font(.gsCaption)
                            .foregroundStyle(Theme.dim)
                        Slider(value: $garageSlide, in: 0...1)
                            .tint(Theme.ice)
                            .accessibilityLabel(Text("Garage position along the wall"))
                    }
                }
            }
        }
    }

    /// Sets the garage controls from the garage already in the plan, if there is one.
    private func loadGarage() {
        guard let g = state.house.garageRects.first else {
            garageOn = false
            return
        }
        let b = state.house.bounds
        let side: GarageSide
        if g.minX >= b.maxX - 0.05 {
            side = .east
        } else if g.maxX <= b.minX + 0.05 {
            side = .west
        } else if g.maxY <= b.minY + 0.05 {
            side = .north
        } else {
            side = .south
        }
        let along = Double(side.runsUpDown ? g.height : g.width)
        let size = GarageSize.allCases.min { abs($0.width - along) < abs($1.width - along) } ?? .twoCars
        let room = Double(side.runsUpDown ? b.height : b.width) - size.width     // how far it can slide
        let start = Double(side.runsUpDown ? g.minY - b.minY : g.minX - b.minX)
        garageSlide = abs(room) > 0.01 ? min(1, max(0, start / room)) : 0.5
        garageSide = side
        garageSize = size
        garageOn = true
    }

    /// Puts the garage rectangle into the plan (or takes it out).
    private func applyGarage() {
        var house = state.house
        if garageOn {
            let g = Self.garageRect(side: garageSide, size: garageSize, slide: garageSlide, house: house.bounds)
            house.garageRects = [g]
            // Never leave the generator inside the garage: move it just outside.
            let p = state.generator.position
            if g.insetBy(dx: -0.4, dy: -0.4).contains(p) {
                state.generator.position = Self.pushOut(p, from: g, side: garageSide)
            }
        } else {
            house.garageRects = []
        }
        if house != state.house { state.house = house }
    }

    /// The garage rectangle, against the chosen side of the house's outline.
    /// `slide` 0...1 moves it from one end of that side to the other.
    static func garageRect(side: GarageSide, size: GarageSize, slide: Double, house b: CGRect) -> CGRect {
        let w = size.width, d = GarageSize.depth
        let minX = Double(b.minX), maxX = Double(b.maxX), minY = Double(b.minY), maxY = Double(b.maxY)
        let x = minX + slide * (maxX - minX - w)        // left edge, for a garage on the north or south side
        let y = minY + slide * (maxY - minY - w)        // top edge, for a garage on the east or west side
        switch side {
        case .north: return CGRect(x: x, y: minY - d, width: w, height: d)
        case .south: return CGRect(x: x, y: maxY, width: w, height: d)
        case .east: return CGRect(x: maxX, y: y, width: d, height: w)
        case .west: return CGRect(x: minX - d, y: y, width: d, height: w)
        }
    }

    private static func pushOut(_ p: CGPoint, from g: CGRect, side: GarageSide) -> CGPoint {
        switch side {
        case .north: return CGPoint(x: Double(p.x), y: Double(g.minY) - 1.4)
        case .south: return CGPoint(x: Double(p.x), y: Double(g.maxY) + 1.4)
        case .east: return CGPoint(x: Double(g.maxX) + 1.4, y: Double(p.y))
        case .west: return CGPoint(x: Double(g.minX) - 1.4, y: Double(p.y))
        }
    }

    // MARK: closing

    /// Runs the prediction again with the changes, and saves a scanned house on the phone.
    private func finish() {
        state.runPrediction()
        if !state.usingDemoHouse { ScanStore.saveHouse(state.house) }
    }
}
