import SwiftUI

/// Check and fix what the scan found, before predicting:
///   - Rooms: name, bedroom or not, and which floor it is on.
///   - Openings: what each one is (window, door, archway, hallway, vent), whether it leads outside,
///     and which ones will be open tonight and how far. OpeningLabelView shows the same thing as one
///     plan you tap to fix; this screen is the whole list, with every detail.
///   - An attached garage: not a room, but part of the building the wind flows around.
///   - Where north is (NorthCard, on the "Set north" page behind the North row): the wind forecast
///     is a true compass direction, and a scanned plan is turned however the phone faced, so north
///     has to be checked or set here.
/// Changes go straight into the house plan. The prediction runs again when you close this sheet.
/// Walls, windows, doors and room types come from Apple RoomPlan; this screen lets you correct them.
/// Heme v2 look: plain rows separated by hairlines (no boxed cards), mono captions, one glowing action.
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
    /// The outside wall tapped on the plan: asks whether it is shared with a neighbor.
    @State private var wallToShare: UUID?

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
                if let i = HouseModel.wholeNumberForScreen(b / 22.5) {
                    return Weather.compassPoints[((i % 16) + 16) % 16]
                }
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
                VStack(alignment: .leading, spacing: Theme.Space.lg + 2) {
                    HousePlanView(showFlow: false, showZone: false, editable: false, margin: 3,
                                  onWallTap: { id in
                                      Haptics.selection()
                                      wallToShare = id
                                  })
                        .frame(height: 200)
                        .clipped()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("A top-down plan of the scanned house"))
                        // VoiceOver can't tap a wall: each outside wall is an action that opens
                        // the same question as a tap
                        .accessibilityHint(Text("To mark a wall you share with a neighbor, pick the wall from the actions"))
                        .accessibilityActions {
                            ForEach(SharedWalls.listedWalls(state.house)) { wall in
                                Button(SharedWalls.spokenName(of: wall, in: state.house)) {
                                    wallToShare = wall.id
                                }
                            }
                        }
                        // a tapped outside wall: shared with a neighbor, or not
                        .confirmationDialog("Shared with a neighbor?", isPresented: wallDialogShown, titleVisibility: .visible) {
                            if let id = wallToShare {
                                switch wallShare(id) {
                                case .shared:
                                    Button("Not shared") { setWallShared(id, false) }
                                case .canShare:
                                    Button("Shared with a neighbor") { setWallShared(id, true) }
                                case .hasOutsideOpening:
                                    EmptyView()
                                }
                            }
                            Button(wallToShare.map { wallShare($0) } == .hasOutsideOpening ? "OK" : "Cancel",
                                   role: .cancel) { wallToShare = nil }
                        } message: {
                            Text(wallToShare.map { wallShare($0).message } ?? "")
                        }
                    MonoCaption("Tap a wall you share with a neighbor")
                        .accessibilityHidden(true)      // the plan's hint and actions say it
                    summary

                    VStack(alignment: .leading, spacing: 0) {
                        sectionTitle("ROOMS")
                        ForEach(state.house.rooms) { room in
                            roomRow(room.id)
                        }
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        sectionTitle("OPENINGS")
                        if state.house.openings.isEmpty {
                            EmptyStateCard(systemImage: "rectangle.on.rectangle",
                                           title: "No openings found",
                                           message: "Scan again and point the phone at every window and outside door.",
                                           tint: Theme.amber)
                        }
                        ForEach(openingItems) { item in
                            openingRow(item)
                        }
                    }

                    if !state.house.openings.isEmpty {
                        GlowButton(title: state.house.unlabeledOpenings.isEmpty
                                   ? "See them on the plan"
                                   : "Check \(state.house.unlabeledOpenings.count) openings",
                                   color: state.house.unlabeledOpenings.isEmpty ? Theme.text : Theme.amber,
                                   hint: "Shows every opening on one plan: amber leads outside, grey is inside. Tap any that's wrong") {
                            labelFrom = nil
                            showLabeler = true
                        }
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        garageRow
                        northRow
                    }

                    MonoCaption("Walls, windows, doors and rooms found by Apple RoomPlan on this phone · fix anything it got wrong")
                        .padding(.top, Theme.Space.xs)
                }
                .padding(.horizontal, Theme.Space.xl)
                .padding(.vertical, Theme.Space.md)
            }
            .scrollDismissesKeyboard(.interactively)
            .alarmInset()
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
        .tint(Theme.ice)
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
            .padding(.bottom, Theme.Space.sm)
    }

    /// One plain row of the list: content with a thin hairline above it (no boxed cards).
    private func hairRow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Hairline()
            content()
                .padding(.vertical, Theme.Space.sm)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        }
    }

    /// The board's one mono line: "5 ROOMS · 10 OUTSIDE · 1 OPEN TONIGHT", plus what still needs doing.
    private var summary: some View {
        let house = state.house
        let open = house.openings.filter { $0.isOpen }
        let openArea = open.reduce(0.0) { $0 + $1.openArea }
        let bedrooms = house.rooms.filter { $0.isBedroom }.count
        let unchecked = house.unlabeledOpenings.count
        var parts: [String] = ["\(house.rooms.count) rooms", "\(bedrooms) bedrooms",
                               "\(house.outsideOpenings.count) outside"]
        parts.append(open.isEmpty ? "all closed" : "\(open.count) open tonight · " + USUnits.squareFeetShown(openArea))
        parts.append(house.scanMode.label)
        if !house.garageRects.isEmpty { parts.append("garage") }
        let shared = house.walls.filter { $0.isExterior && $0.isShared }.count
        if shared > 0 { parts.append(shared == 1 ? "1 shared wall" : "\(shared) shared walls") }
        var warnings: [String] = []
        if unchecked > 0 { warnings.append("\(unchecked) to check") }
        if bedrooms == 0 { warnings.append("no bedroom marked") }
        if !house.isNorthKnown { warnings.append("north not set") }
        return VStack(alignment: .leading, spacing: Theme.Space.xs) {
            MonoCaption(parts.joined(separator: " · "))
            if !warnings.isEmpty {
                MonoCaption(warnings.joined(separator: " · "), color: Theme.amber)
            }
        }
    }

    // MARK: rooms

    private func roomRow(_ id: UUID) -> some View {
        let room = roomBinding(id)
        let value = room.wrappedValue
        let count = state.house.openings.filter { state.house.room(for: $0)?.id == id }.count
        let floorLevel = FloorLevel.from(height: value.floorZ)
        // Shown in whole feet ("10 × 13 ft"); the room's size stays in metres inside (ShownFeet).
        let sizeLine = ShownFeet.roomSize(widthMeters: Double(value.size.width),
                                          depthMeters: Double(value.size.height))
        let countLine = count == 1 ? "1 opening" : "\(count) openings"
        return hairRow {
            HStack(alignment: .center, spacing: Theme.Space.md) {
                VStack(alignment: .leading, spacing: 2) {
                    TextField("Room name", text: room.name)
                        .font(.gsBody)
                        .foregroundStyle(Theme.text)
                        .textInputAutocapitalization(.words)
                        .accessibilityLabel(Text("Room name"))
                    // Size and opening count, and a small menu for the floor and "Not a room".
                    HStack(spacing: Theme.Space.sm) {
                        MonoCaption(sizeLine + " · " + countLine)
                        Menu {
                            Picker("Floor", selection: floorChoice(room)) {
                                ForEach(FloorLevel.allCases) { level in
                                    Text(level.rawValue).tag(level)
                                }
                            }
                            if state.house.rooms.count > 1 {
                                Button(role: .destructive) {
                                    roomToRemove = id
                                } label: {
                                    Label("Not a room", systemImage: "trash")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(floorLevel.rawValue.uppercased())
                                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
                            }
                            .font(.gsTag)
                            .tracking(1.5)
                            .foregroundStyle(Theme.ice)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel(Text("Floor: \(floorLevel.rawValue)"))
                        .accessibilityHint(Text("Choose which floor this room is on, or take it out of the plan"))
                    }
                }
                Spacer(minLength: Theme.Space.xs)
                Toggle(isOn: room.isBedroom) {
                    Label("Bedroom", systemImage: "bed.double")
                        .font(.gsLink)
                        .foregroundStyle(value.isBedroom ? Theme.text : Theme.caption)
                }
                .tint(Theme.ice)
                .fixedSize()
                .accessibilityLabel(Text("Bedroom: someone sleeps here"))
                .accessibilityHint(Text("Bedrooms are the rooms Heme warns about first"))
            }
        }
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

    // MARK: walls shared with a neighbor

    /// What a tapped outside wall can be switched to.
    private enum WallShare {
        case shared, canShare, hasOutsideOpening

        var message: String {
            switch self {
            case .shared: return "Marked as shared with the home next door."
            case .canShare: return "For a townhouse or duplex wall with a home on the other side."
            case .hasOutsideOpening: return "A window or door here leads outside, so it can't be shared."
            }
        }
    }

    private func wallShare(_ id: UUID) -> WallShare {
        if state.house.walls.first(where: { $0.id == id })?.isShared == true { return .shared }
        return state.house.canShareWall(id) ? .canShare : .hasOutsideOpening
    }

    /// Marks the wall shared or not (HouseModel.setWallShared: refused when a window or door on it
    /// leads outside). This changes no CO model input; it keeps the generator off the neighbor's side.
    private func setWallShared(_ id: UUID, _ shared: Bool) {
        var house = state.house
        if house.setWallShared(id, shared) {
            state.house = house
            Haptics.selection()
        }
        wallToShare = nil
    }

    private var wallDialogShown: Binding<Bool> {
        Binding(
            get: { wallToShare != nil },
            set: { if !$0 { wallToShare = nil } })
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

    /// One opening as a plain row: its name, its room, and what it does tonight. Tap it to open
    /// the controls (what it is, which room, leads outside, open tonight and how far).
    private func openingRow(_ item: OpeningItem) -> some View {
        let opening = openingBinding(item.id)
        let value = opening.wrappedValue
        let roomName = state.house.room(for: value)?.name ?? "Scanned space"
        return hairRow {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: Theme.Space.sm) {
                    MonoCaption(details(value))

                    // What it is. Picking a kind also sets "leads outside" and counts as checked.
                    HStack(spacing: Theme.Space.md) {
                        Text("What it is").font(.gsBody).foregroundStyle(Theme.text)
                        Spacer(minLength: Theme.Space.sm)
                        Picker("What it is", selection: kindChoice(opening)) {
                            ForEach(Self.kindChoices, id: \.self) { kind in
                                Text(kind.label).tag(kind)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                    }
                    .frame(minHeight: 44)

                    HStack(spacing: Theme.Space.md) {
                        Text("Room").font(.gsBody).foregroundStyle(Theme.text)
                        Spacer(minLength: Theme.Space.sm)
                        Picker("Room", selection: roomChoice(opening)) {
                            ForEach(state.house.rooms) { r in
                                Text(r.name).tag(Optional(r.id))
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                    }
                    .frame(minHeight: 44)

                    Toggle(isOn: outsideToggle(opening)) {
                        Text("Leads outside").font(.gsBody).foregroundStyle(Theme.text)
                    }
                    .tint(Theme.amber)
                    .frame(minHeight: 44)
                    .accessibilityHint(Text("On means outdoor air can come in here, so the model counts it"))

                    if value.leadsOutside {
                        Toggle(isOn: openToggle(opening)) {
                            Text("Open tonight").font(.gsBody).foregroundStyle(Theme.text)
                        }
                        .tint(Theme.amber)
                        .frame(minHeight: 44)
                        if value.isOpen {
                            openAmount(opening)
                        }
                    }

                    QuietLink(title: "See it on the plan",
                              hint: "Opens the plan with this opening picked") {
                        labelFrom = item.id
                        showLabeler = true
                    }
                }
                .padding(.top, Theme.Space.sm)
            } label: {
                HStack(spacing: Theme.Space.md) {
                    Image(systemName: icon(for: value))
                        .font(.system(size: 17, weight: .light))
                        .foregroundStyle(value.isOpen ? Theme.amber : Theme.caption)
                        .frame(width: 22)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.gsBody)
                            .foregroundStyle(Theme.text)
                        MonoCaption(value.isLabeled ? roomName : roomName + " · needs checking",
                                    color: value.isLabeled ? Theme.caption : Theme.amber)
                    }
                    Spacer(minLength: Theme.Space.sm)
                    Text(status(value))
                        .font(.gsCaption)
                        .foregroundStyle(value.isOpen ? Theme.amber : Theme.dim)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .contentShape(Rectangle())
            }
        }
    }

    /// The short words on the right of an opening's row ("Open tonight · 10 cm").
    private func status(_ o: HouseModel.Opening) -> String {
        guard o.leadsOutside else { return "Inside the house" }
        guard o.isOpen else { return "Leads outside" }
        let width = max(0.1, o.width)
        // A damaged number (not a real number, or far too big) shows no number instead of crashing.
        if Self.measuredByGap(o.kind) {
            guard let cm = HouseModel.wholeNumberForScreen(o.openArea / width * 100) else { return "Open tonight" }
            return "Open tonight · \(cm) cm"
        }
        guard let pct = HouseModel.wholeNumberForScreen(o.openArea / (width * 2.0) * 100) else { return "Open tonight" }
        return "Open tonight · \(pct)%"
    }

    /// The kinds offered in the menu, in the order they make sense to a person. The old `.opening`
    /// name for an archway is not offered: it shows up as "Archway" instead.
    static let kindChoices: [HouseModel.OpeningKind] = [.window, .door, .archway, .hallway, .vent]

    /// Reads and writes the kind. Changing it sets "leads outside" from the new kind (a window, door
    /// or vent leads outside), and marks the opening as checked.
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
                guard let i = state.house.openings.firstIndex(where: { $0.id == id }) else { return }
                var house = state.house
                house.openings[i] = new
                // An opening that leads outside can't sit on a wall shared with a neighbor: that
                // wall stops being shared (the cautious way).
                if new.leadsOutside { house.unshareWallsUnderOutsideOpenings() }
                state.house = house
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
            if let inches = HouseModel.wholeNumberForScreen(gap / 0.0254),
               let cm = HouseModel.wholeNumberForScreen(gap * 100) {
                Text("Pushed open about \(inches) in (\(cm) cm)")
                    .font(.gsCaption)
            }
            Slider(value: Binding(get: { min(1.0, max(0.02, opening.wrappedValue.openArea / width)) },
                                  set: { opening.wrappedValue.openArea = width * $0 }),
                   in: 0.02...1.0, step: 0.01)
                .tint(Theme.amber)
        } else {
            let fraction = v.openArea / (width * 2.0)
            if let pct = HouseModel.wholeNumberForScreen(fraction * 100) {
                Text(verbatim: "Open \(pct)% of the way")
                    .font(.gsCaption)
            }
            Slider(value: Binding(get: { min(1.0, max(0.05, opening.wrappedValue.openArea / (width * 2.0))) },
                                  set: { opening.wrappedValue.openArea = width * 2.0 * $0 }),
                   in: 0.05...1.0, step: 0.05)
                .tint(Theme.amber)
        }
        let range = Self.trainedRange(v.kind)
        if v.openArea.isFinite {
            Text("Open area \(USUnits.squareFeetShown(v.openArea))")
                .font(.gsTag)
                .foregroundStyle(Theme.amber)
        }
        if v.openArea < range.lowerBound || v.openArea > range.upperBound {
            Text("Outside the model's training range (\(USUnits.squareFeetText(squareMeters: range.lowerBound)) to \(USUnits.squareFeetShown(range.upperBound))): treat the result with extra care.")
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
        // Feet and inches on screen ("3 ft 3 in wide", "sill 3 ft 3 in"); metres inside (ShownFeet).
        var parts = [ShownFeet.feetAndInches(meters: Double(o.width)) + " wide",
                     "faces " + state.house.directionWords(forPlanDirection: o.outwardNormal)]
        if o.kind == .window { parts.append("sill " + ShownFeet.feetAndInches(meters: Double(o.sillHeight))) }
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

    /// "Attached garage" with a switch. A garage is not a room (no prediction), but it makes the
    /// building bigger, which changes how the wind carries exhaust around the house.
    private var garageRow: some View {
        hairRow {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                Toggle(isOn: $garageOn) {
                    Label("Attached garage", systemImage: "car")
                        .font(.gsBody)
                        .foregroundStyle(Theme.text)
                }
                .tint(Theme.ice)
                .frame(minHeight: 44)
                .accessibilityHint(Text("Not a room, but it changes how the wind flows around the house"))
                if garageOn {
                    MonoCaption(state.house.isNorthKnown ? "Side of the house" : "Side of the plan (north isn't set)")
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
                        MonoCaption("Slide along the wall")
                        Slider(value: $garageSlide, in: 0...1)
                            .tint(Theme.ice)
                            .accessibilityLabel(Text("Garage position along the wall"))
                    }
                }
            }
        }
    }

    // MARK: north

    /// "North  Not set >": opens the Set north page (the same NorthCard as the Place screen's sheet).
    private var northRow: some View {
        let known = state.house.isNorthKnown
        return hairRow {
            NavigationLink {
                RoomEditorNorthPage()
                    .environmentObject(state)
            } label: {
                HStack(spacing: Theme.Space.md) {
                    Label("North", systemImage: "location.north.line")
                        .font(.gsBody)
                        .foregroundStyle(Theme.text)
                    Spacer(minLength: Theme.Space.sm)
                    Text(known ? "Set" : "Not set")
                        .font(.gsCaption)
                        .foregroundStyle(known ? Theme.dim : Theme.amber)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(known ? Theme.faint : Theme.amber)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(Text(known ? "North, set" : "North, not set"))
            .accessibilityHint(Text("Opens Set north"))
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
            house.attachedGarage = true          // a garage in the plan answers "Attached garage?"
            // Never leave the generator inside the garage: move it just outside.
            let p = state.generator.position
            if g.insetBy(dx: -0.4, dy: -0.4).contains(p) {
                // Moving it out of the garage is not the user placing it, so keep generatorPlaced as it was.
                let wasPlaced = state.generatorPlaced
                state.generator.position = Self.pushOut(p, from: g, side: garageSide)
                if !wasPlaced { state.generatorPlaced = false }
            }
        } else {
            // Taking a garage out of the plan asks "Attached garage?" again (GreenGates.garageBlock).
            if !house.garageRects.isEmpty { house.attachedGarage = nil }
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

/// The Set north page inside Rooms & openings. Pushed, so closing Rooms & openings still runs the
/// prediction again (RoomEditorView.finish) with the new north.
private struct RoomEditorNorthPage: View {
    var body: some View {
        ScrollView {
            NorthCard()
                .padding(.horizontal, Theme.Space.xl)
                .padding(.vertical, Theme.Space.md)
        }
        .alarmInset()
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Set north")
        .navigationBarTitleDisplayMode(.inline)
    }
}
