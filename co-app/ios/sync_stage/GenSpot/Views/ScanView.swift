import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if canImport(RoomPlan)
import RoomPlan
#endif
#if canImport(ARKit)
import ARKit
#endif

/// Step 1: scan the house with the iPhone's LiDAR using Apple's RoomPlan.
///
/// First you pick how you are scanning: indoor (walking through the rooms) or outdoor (walking around
/// the outside of the house). That decides what the app treats as the outdoors, so it has to be
/// chosen before the camera starts. In an indoor scan, a wall with nothing scanned behind it is
/// treated as an outside wall (ScanConverter), so the screen says so.
///
/// The home is scanned room by room, as Apple recommends for RoomPlan: scan a room, tap "Finish this
/// room", then "Add a room" for the next one (also upstairs) or "Done". All rooms share one AR
/// session, so they land in the same coordinates; on Done, Apple's StructureBuilder (iOS 17) joins
/// them and ScanConverter + ScanMerge turn the result into our plan, floor by floor. One room then
/// Done works exactly as before (ScanConverter on that one room). Right afterwards OpeningLabelView
/// asks what each hole in a wall is (window, door, archway, hallway, vent) and whether it leads outside. Then you
/// can check the rooms in RoomEditorView.
///
/// Heme v2 look: a title, a short mono caption, the picture, one glowing action and small links.
///
/// The scan stays on the phone. We save it to the app's own Documents folder only.
struct ScanView: View {
    @EnvironmentObject var state: AppState

    /// ready = intro or the last scan's summary; scanning = camera on, a room is being scanned;
    /// processing = RoomPlan is building that room; between = a room is done (Add a room / Done);
    /// building = joining the rooms into the plan.
    private enum Phase { case ready, scanning, processing, between, building }

    @State private var phase: Phase = .ready
    /// What the camera should do next (finish this room, start the next, end the session).
    @State private var request = ScanRequest()
#if canImport(RoomPlan)
    /// The rooms scanned so far in this scan, in order.
    @State private var capturedRooms: [CapturedRoom] = []
#endif
    /// The compass reading so far (the AR session, and so north, is shared by all rooms).
    @State private var scanNorth: ScanNorthReading?
    /// "Room 2 · 5 walls · 1 window · 2 doors", for the room just scanned.
    @State private var roomCaption = ""
    /// Set when the room just scanned gave nothing usable.
    @State private var roomProblem: String?
    /// A RoomPlan warning from one of the rooms, shown once the plan is built.
    @State private var roomWarning: String?
    /// Something about the finished plan the user should know (rooms not joined), on the summary.
    @State private var note: String?
    @State private var liveWalls = 0
    @State private var liveWindows = 0
    @State private var liveDoors = 0
    @State private var problem: String?
    /// A RoomPlan warning (a room still came back): a small amber note on the summary, not a failure.
    @State private var scanWarning: String?
    /// "Scan again" asks indoor or outdoor first.
    @State private var askScanMode = false
    @State private var showEditor = false
    /// Checking the openings, right after a scan.
    @State private var showLabeler = false
    /// Indoor (walking through the rooms) or outdoor (walking around the house). Picked before the
    /// scan starts, because it changes what the app treats as the outdoors.
    @State private var mode: ScanMode = .indoor

    /// Reduce Motion: the decorative dot cloud stands still.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// At the accessibility text sizes the pinned parts (title, mode picker, buttons, alarm line)
    /// would fill a 6.1" screen, so everything scrolls instead (see `screen`).
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        screen
        .padding(.horizontal, Theme.Space.xl)
        .padding(.top, Theme.Space.md)
        .background(alignment: .top) {
            TopGlow().ignoresSafeArea()
        }
        .onAppear {
            // Show the mode the saved plan was scanned with.
            if !state.usingDemoHouse { mode = state.house.scanMode }
            state.isScanningRoom = phase != .ready
        }
        // The tab bar is hidden from the first room to the built plan: leaving this screen
        // mid-scan would throw the rooms away (RootView reads isScanningRoom).
        .onChange(of: phase) { _, now in
            state.isScanningRoom = now != .ready
        }
        .onDisappear {
            state.isScanningRoom = false
        }
        // "Scan again" after a scan: indoor or outdoor is chosen here, since the summary's
        // mode is fixed by the geometry already built.
        .confirmationDialog("How will you scan?", isPresented: $askScanMode, titleVisibility: .visible) {
            Button(ScanMode.indoor.label) { scanAgain(.indoor) }
            Button(ScanMode.outdoor.label) { scanAgain(.outdoor) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Indoor: walk through the rooms. Outdoor: walk around the outside.")
        }
        .sheet(isPresented: $showEditor) {
            RoomEditorView().environmentObject(state)
        }
        .sheet(isPresented: $showLabeler) {
            OpeningLabelView().environmentObject(state)
        }
    }

    /// The normal layout: the title, then the ready screen or the camera. At the accessibility
    /// text sizes the same pieces go in a scroll view (ready), or under the camera in a scroll
    /// view (scanning), so nothing is pushed off screen or clipped. The alarm line stays on both.
    @ViewBuilder private var screen: some View {
        if textSize.isAccessibilitySize {
            if phase == .ready {
                ScrollView {
                    VStack(spacing: Theme.Space.md) {
                        header
                        AlarmReminder()
                        modePicker
                        readyDetails
                        readyButtons
                    }
                    .padding(.bottom, Theme.Space.sm)
                }
            } else {
                VStack(spacing: Theme.Space.md) {
                    framedScanner
                    ScrollView {
                        VStack(spacing: Theme.Space.md) {
                            header
                            scanControls
                        }
                        .padding(.bottom, Theme.Space.sm)
                    }
                }
            }
        } else {
            VStack(spacing: Theme.Space.md) {
                header
                if phase == .ready {
                    readyScreen
                } else {
                    scanScreen
                }
            }
        }
    }

    // MARK: header

    private var header: some View {
        ScreenTitle(title: headerTitle, caption: headerCaption)
    }

    private var headerTitle: String {
        switch phase {
        case .scanning: return "Scanning"
        case .between: return "Room scanned"
        case .processing: return "Building the room"
        case .building: return "Building your plan"
        case .ready: return state.usingDemoHouse ? "Scan your house" : "Your house"
        }
    }

    private var headerCaption: String {
        switch phase {
        case .scanning, .processing, .between, .building: return "\(mode.label) · Apple RoomPlan"
        case .ready: return state.usingDemoHouse ? "LiDAR · Apple RoomPlan" : "Saved on this phone · Apple RoomPlan"
        }
    }

    // MARK: before / after a scan

    private var readyScreen: some View {
        VStack(spacing: Theme.Space.md) {
            // The indoor/outdoor choice is pinned here, above the scrolling part: it is the
            // first thing to decide, and it must never scroll out of sight.
            modePicker
            ScrollView {
                readyDetails
                    .padding(.bottom, Theme.Space.sm)
            }
            .scrollIndicatorsFlash(onAppear: true)
            AlarmReminder()
            readyButtons
        }
    }

    /// The scrolling part of the ready screen: a problem or note, then the tips (demo house) or
    /// what the last scan found.
    private var readyDetails: some View {
        VStack(spacing: Theme.Space.lg) {
            if let problem = problem { problemCard(problem) }
            if let note = note {
                amberNote(note)
            }
            if let scanWarning = scanWarning {
                amberNote(scanWarning)
            }
            if state.usingDemoHouse {
                // Decoration only: hidden from VoiceOver, and still with Reduce Motion on.
                ParticleCloud(seed: 3, color: Theme.ice, count: 900, spin: reduceMotion ? 0 : 0.15)
                    .frame(height: 200)
                    .opacity(0.95)
                    .accessibilityHidden(true)
                tipsLines
            } else {
                summaryCard
            }
        }
    }

    /// A small amber line on the summary (rooms not joined, a RoomPlan warning).
    private func amberNote(_ text: String) -> some View {
        Text(text)
            .font(.gsCaption)
            .foregroundStyle(Theme.amber)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    /// Something went wrong with the last scan. Say what, and give the way out.
    private func problemCard(_ text: String) -> some View {
        GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                Label("That scan didn't work", systemImage: "exclamationmark.triangle.fill")
                    .font(.gsHeadline)
                    .foregroundStyle(Theme.amber)
                Text(text)
                    .font(.gsBody)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if isLiDARAvailable {
                    GlowButton(title: "Try the scan again", systemImage: "arrow.clockwise",
                               color: Theme.amber) {
                        startScan()
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: indoor or outdoor scan

    /// Pick this BEFORE scanning. It decides what the app treats as the outdoors, which decides
    /// which way the air flows in the result. After a scan the plan is already built that way,
    /// so the mode is only shown (changing it would relabel the plan without converting it again):
    /// "Scan again" asks indoor or outdoor.
    @ViewBuilder private var modePicker: some View {
        if state.usingDemoHouse {
            modeChoice
        } else {
            scanModeLine
        }
    }

    /// The mode the saved plan was scanned with, read-only.
    private var scanModeLine: some View {
        let scanned = state.house.scanMode
        return VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Label(scanned.label, systemImage: scanned == .indoor ? "figure.walk" : "house")
                .font(.custom(HemeFonts.regular, size: 15, relativeTo: .subheadline))
                .foregroundStyle(Theme.text)
            if isLiDARAvailable {
                MonoCaption("Scan again to change")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var modeChoice: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            HStack(spacing: Theme.Space.sm) {
                modeButton(.indoor, title: "Indoor", icon: "figure.walk", short: "Walking through the rooms")
                modeButton(.outdoor, title: "Outdoor", icon: "house", short: "Walking around the outside")
            }
            // What the choice means, in one line, plus the rule for walls nobody scanned
            // (ScanConverter treats a side with no scanned floor as the outdoors).
            MonoCaption(mode == .indoor ? "Walking through the rooms" : "Walking around the outside · every wall is outside")
            Text("Walls you don't scan count as outside walls.")
                .font(.gsCaption)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The board's unboxed segment: an icon and a word, white and glowing with a short bar under it
    /// when chosen (so the choice is never shown by colour alone).
    private func modeButton(_ choice: ScanMode, title: String, icon: String, short: String) -> some View {
        let chosen = mode == choice
        return Button {
            Haptics.selection()
            // Only the next scan's mode: the plan gets its mode when a scan is converted.
            mode = choice
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .light))
                Text(title)
                    .font(.custom(HemeFonts.regular, size: 15, relativeTo: .subheadline))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Capsule()
                    .fill(chosen ? Theme.text : Color.clear)
                    .frame(width: 22, height: 2)
                    .shadow(color: chosen ? Color.white.opacity(0.9) : Color.clear, radius: 4)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 64)
            .foregroundStyle(chosen ? Theme.text : Theme.caption)
            .shadow(color: chosen ? Color.white.opacity(0.5) : Color.clear, radius: 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text("\(choice.label). \(short)"))
        .accessibilityHint(Text("Chooses how the app treats the walls it scans"))
        .accessibilityAddTraits(chosen ? [.isSelected, .isButton] : [.isButton])
    }

    /// The board's two short mono lines before a scan.
    private var tipsLines: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            MonoCaption("Walk slowly · one room at a time")
            MonoCaption("Point at every window and door")
            MonoCaption("The scan never leaves your phone")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What the last scan found: the plan, then rooms, outside openings and bedrooms.
    private var summaryCard: some View {
        let house = state.house
        let bedrooms = house.rooms.filter { $0.isBedroom }.count
        let openCount = house.openings.filter { $0.isOpen }.count
        let oneBigRoom = house.rooms.count == 1 && house.rooms.first?.name == "Scanned space"
        let outside = house.outsideOpenings.count
        let unchecked = house.unlabeledOpenings.count
        // Three stats across; one under another at the accessibility text sizes, so the words
        // ("BEDROOMS") are not broken in the middle.
        let statsLayout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.Space.sm))
                                                       : AnyLayout(HStackLayout(spacing: Theme.Space.sm))
        // The scan mode is on the line above the summary (scanModeLine), so not repeated here.
        var facts: [String] = []
        if openCount > 0 { facts.append("\(openCount) open tonight") }
        if !house.garageRects.isEmpty { facts.append("Attached garage") }
        return VStack(spacing: Theme.Space.lg) {
            HousePlanView(showFlow: false, showZone: false, editable: false, margin: 3)
                .frame(height: 200)
                .clipped()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("A top-down plan of the scanned house"))
            statsLayout {
                stat(house.rooms.count, "rooms")
                stat(outside, "outside")
                stat(bedrooms, "bedrooms")
            }
            if !facts.isEmpty {
                MonoCaption(facts.joined(separator: " · "))
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
            if unchecked > 0 {
                Label(unchecked == 1 ? "1 opening needs a check"
                                     : "\(unchecked) openings need a check",
                      systemImage: "questionmark.circle")
                    .font(.gsBody)
                    .foregroundStyle(Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if bedrooms == 0 {
                Text("No bedroom marked yet. Mark every room where someone sleeps.")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.amber)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if oneBigRoom {
                Text("RoomPlan saw one big room. Rename it under Rooms & openings.")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.amber)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// One big glowing number with a mono label under it (the board's 5 / ROOMS).
    private func stat(_ n: Int, _ label: String) -> some View {
        VStack(spacing: Theme.Space.xs) {
            Text("\(n)")
                .font(.custom(HemeFonts.light, size: 44, relativeTo: .largeTitle))
                .foregroundStyle(Theme.text)
                .shadow(color: Color.white.opacity(0.4), radius: 6)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            MonoCaption(label)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(n) \(label)"))
    }

    @ViewBuilder private var readyButtons: some View {
        if !state.usingDemoHouse {
            let unchecked = state.house.unlabeledOpenings.count
            if !state.house.openings.isEmpty {
                GlowButton(title: unchecked > 0 ? "Check \(unchecked) openings" : "Check the openings",
                           color: unchecked > 0 ? Theme.amber : Theme.text,
                           hint: "Shows every window and door on one plan: amber leads outside, grey is inside. Tap any that's wrong") {
                    showLabeler = true
                }
            }
            GlowButton(title: "Place the generator",
                       hint: "Goes to the next step") {
                Haptics.tap()
                state.step = .place
            }
            // No extra gap: each link already has 12 pt either side, so the three fit on one line.
            HemeLinkRow(spacing: 0) {
                if isLiDARAvailable {
                    QuietLink(title: "Scan again", hint: "Asks indoor or outdoor, then starts a new LiDAR scan") {
                        askScanMode = true
                    }
                }
                QuietLink(title: "Rooms & openings",
                          hint: "Rename rooms, mark bedrooms, set which openings are open tonight") {
                    showEditor = true
                }
                QuietLink(title: "Use the demo house") { useDemoHouse() }
            }
        } else {
            if isLiDARAvailable {
                GlowButton(title: "Start \(mode.label.lowercased())",
                           hint: "Turns on the camera and starts the LiDAR scan") {
                    startScan()
                }
                // The demo house has rooms and openings too, so these screens are reachable
                // before anyone has scanned anything.
                HemeLinkRow {
                    QuietLink(title: "Use the demo house") { useDemoHouse() }
                    QuietLink(title: "Rooms & openings") { showEditor = true }
                }
            } else {
                // No LiDAR (or the Simulator): the demo house is the way in, so it is the main action.
                Label("No LiDAR on this device (or this is the Simulator).",
                      systemImage: "exclamationmark.triangle")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                GlowButton(title: "Use the demo house",
                           hint: "Loads a sample house so you can try every step") {
                    useDemoHouse()
                }
                HStack(spacing: Theme.Space.sm) {
                    QuietLink(title: "Rooms & openings") { showEditor = true }
                }
            }
        }
    }

    // MARK: while scanning

    private var scanScreen: some View {
        VStack(spacing: Theme.Space.md) {
            framedScanner
            scanControls
        }
    }

    /// The camera, rounded, with the live counts and the "move slowly" line on top.
    private var framedScanner: some View {
        scanner
            .clipShape(RoundedRectangle(cornerRadius: Theme.Corner.bar))
            .overlay(RoundedRectangle(cornerRadius: Theme.Corner.bar).stroke(Color.white.opacity(0.14), lineWidth: 0.5))
            .shadow(color: Color.white.opacity(0.06), radius: 20)
            .overlay(alignment: .topLeading) {
                if phase == .scanning || phase == .processing { liveCounts.padding(Theme.Space.md) }
            }
            .overlay(alignment: .bottom) {
                if phase == .scanning {
                    MonoCaption("Move slowly · keep along the wall", color: Color.white.opacity(0.8))
                        .padding(.horizontal, Theme.Space.sm)
                        .padding(.vertical, Theme.Space.xs)
                        .background(Capsule().fill(Color.black.opacity(0.45)))
                        .padding(.bottom, Theme.Space.lg)
                }
            }
    }

    /// What goes under the camera: the line for this phase, its buttons and the alarm line.
    @ViewBuilder private var scanControls: some View {
        if phase == .scanning {
            MonoCaption(mode == .indoor
                        ? "One room at a time · walls you don't scan count as outside"
                        : "All the way around · back to where you started")
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            GlowButton(title: "Finish this room",
                       hint: "Stops this room. Then you can add the next room or finish") {
                finishRoom()
            }
            AlarmReminder()
        } else if phase == .between {
            betweenRooms
        } else {
            HStack(spacing: Theme.Space.sm) {
                ProgressView().tint(Theme.ice)
                Text(phase == .processing ? "Apple RoomPlan is building this room…"
                                          : "Apple RoomPlan is building your plan…")
                    .font(.gsBody)
                    .foregroundStyle(Theme.text)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .accessibilityElement(children: .combine)
            AlarmReminder()
        }
        if phase != .between {
            QuietLink(title: "Cancel scan", hint: "Stops the camera and throws this scan away") {
                cancelScan()
            }
        }
    }

    /// A room is done: a short mono line on what it found, one glowing "Add a room" and "Done".
    @ViewBuilder private var betweenRooms: some View {
        if let roomProblem = roomProblem {
            Text(roomProblem)
                .font(.gsCaption)
                .foregroundStyle(Theme.amber)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        } else {
            MonoCaption(roomCaption)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(Text(roomCaption))
        }
        AlarmReminder()
        GlowButton(title: roomCount == 0 ? "Scan the room again" : "Add a room",
                   hint: "Scans the next room, or a floor upstairs: walk there, then scan") {
            addRoom()
        }
        HemeLinkRow {
            if roomCount > 0 {
                QuietLink(title: "Done", hint: "Joins the rooms you scanned into one plan") {
                    finishHome()
                }
            }
            QuietLink(title: "Cancel scan", hint: "Stops the camera and throws this scan away") {
                cancelScan()
            }
        }
    }

    /// How many rooms this scan has so far.
    private var roomCount: Int {
#if canImport(RoomPlan)
        return capturedRooms.count
#else
        return 0
#endif
    }

    /// What RoomPlan has found so far (the board's stacked mono counts).
    private var liveCounts: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(liveWalls) WALLS")
            Text("\(liveWindows) WINDOWS")
            Text("\(liveDoors) DOORS")
        }
        .font(.gsTag)
        .tracking(1.2)
        .foregroundStyle(Color.white.opacity(0.85))
        .padding(Theme.Space.sm)
        .background(RoundedRectangle(cornerRadius: Theme.Corner.small).fill(Color.black.opacity(0.45)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(mode.label). Found so far: \(liveWalls) walls, \(liveWindows) windows, \(liveDoors) doors."))
    }

    private var isLiDARAvailable: Bool {
#if canImport(RoomPlan)
        if #available(iOS 16.0, *) { return RoomCaptureSession.isSupported }
#endif
        return false
    }

    @ViewBuilder private var scanner: some View {
#if canImport(RoomPlan)
        if #available(iOS 17.0, *) {
            RoomCaptureRepresentable(
                request: request,
                onLiveUpdate: { walls, windows, doors in
                    liveWalls = walls
                    liveWindows = windows
                    liveDoors = doors
                },
                onSessionEnded: {
                    // RoomPlan can also stop a room by itself (for example if tracking is lost).
                    // It then builds the room from what it has, so wait for it.
                    if phase == .scanning { phase = .processing }
                },
                onRoomReady: { room, error, north in
                    roomReady(room: room, error: error, north: north)
                })
        } else {
            Text("Needs iOS 17 or later.")
        }
#else
        Text("RoomPlan is not available on this platform.")
#endif
    }

    // MARK: actions

    private func startScan() {
        problem = nil
        note = nil
        scanWarning = nil
        resetLiveCounts()
#if canImport(RoomPlan)
        capturedRooms = []
#endif
        scanNorth = nil
        roomCaption = ""
        roomProblem = nil
        roomWarning = nil
        request = ScanRequest()      // a new camera view starts its first room by itself
        phase = .scanning
    }

    private func resetLiveCounts() {
        liveWalls = 0
        liveWindows = 0
        liveDoors = 0
    }

    /// "Finish this room": RoomPlan stops this room (the AR session keeps running) and builds it.
    private func finishRoom() {
        Haptics.tap()
        phase = .processing
        request.send(.finishRoom)
    }

    /// "Add a room": the next room, in the same AR session (so the same coordinates).
    private func addRoom() {
        Haptics.tap()
        resetLiveCounts()
        roomProblem = nil
        phase = .scanning
        request.send(.nextRoom)
    }

    /// "Done": stop the camera and join the rooms into the plan.
    private func finishHome() {
        Haptics.tap()
        phase = .building
        request.send(.finishHome)
#if canImport(RoomPlan)
        buildPlan(rooms: capturedRooms, north: scanNorth)
#endif
    }

    /// "Scan again" from the summary, with the mode just picked in the dialog.
    private func scanAgain(_ choice: ScanMode) {
        Haptics.selection()
        mode = choice
        startScan()
    }

    /// Leaving the scan screen stops the camera; its result is thrown away.
    private func cancelScan() {
        request = ScanRequest()
#if canImport(RoomPlan)
        capturedRooms = []
#endif
        // Back to the saved plan's own mode (the dialog may have picked the other one).
        if !state.usingDemoHouse { mode = state.house.scanMode }
        phase = .ready
    }

    private func useDemoHouse() {
        state.house = .demo
        state.usingDemoHouse = true
        state.step = .place
    }

#if canImport(RoomPlan)
    /// RoomPlan has built the room just scanned (nil: it couldn't). Keep it and offer Add a room / Done.
    /// `north` is the compass reading so far (nil = none we could trust).
    @available(iOS 17.0, *)
    private func roomReady(room: CapturedRoom?, error: Error?, north: ScanNorthReading?) {
        guard phase == .processing else { return }          // cancelled, or a late duplicate
        if let north = north { scanNorth = north }
        if let error = error { roomWarning = "RoomPlan finished with a warning: \(error.localizedDescription)" }
        if let room = room, !room.walls.isEmpty {
            capturedRooms.append(room)
            roomProblem = nil
            roomCaption = ScanMerge.roomCaption(room: capturedRooms.count, walls: room.walls.count,
                                                windows: room.windows.count, doors: room.doors.count)
            Haptics.success()
        } else {
            Haptics.warning()
            roomProblem = "RoomPlan didn't find any walls in that room. Try again with more light, moving slowly along the walls."
        }
        phase = .between
    }

    /// Done: join the rooms (Apple's StructureBuilder), convert, save on the phone, show the summary.
    /// One room: converted on its own, exactly as before. If joining fails, the rooms are converted
    /// as scanned (they share one AR session) and the summary says so; nothing is thrown away.
    @available(iOS 17.0, *)
    private func buildPlan(rooms: [CapturedRoom], north: ScanNorthReading?) {
        Task { @MainActor in
            guard !rooms.isEmpty else {
                phase = .ready
                return
            }
            let chosenMode = mode                                // read it here, on the main actor
            let structure: CapturedStructure?
            if rooms.count > 1 {
                do {
                    structure = try await StructureBuilder(options: [.beautifyObjects]).capturedStructure(from: rooms)
                } catch {
                    print("StructureBuilder couldn't join the rooms: \(error)")
                    structure = nil
                }
            } else {
                structure = nil
            }
            guard phase == .building else { return }            // cancelled while joining
            // The geometry takes a moment on a big house, so do it away from the screen updates.
            let built = await Task.detached(priority: .userInitiated) { () -> (ScanConverter.Result, Int?) in
                if let structure = structure {
                    var converted = ScanConverter.convert(structure, mode: chosenMode)
                    converted.house.setNorth(fromScan: north, planRotation: converted.planRotation)
                    ScanStore.save(structure: structure, result: converted)
                    return (converted, nil)
                }
                if rooms.count == 1 {
                    var converted = ScanConverter.convert(rooms[0], mode: chosenMode)
                    converted.house.setNorth(fromScan: north, planRotation: converted.planRotation)
                    ScanStore.save(room: rooms[0], result: converted)
                    return (converted, nil)
                }
                let fallback = ScanMerge.convertWithoutStructure(rooms.map { ScanConverter.flatScan(of: $0) },
                                                                 mode: chosenMode)
                var converted = fallback.result
                converted.house.setNorth(fromScan: north, planRotation: converted.planRotation)
                ScanStore.save(rooms: rooms, result: converted, keptRoom: fallback.keptRoom)
                return (converted, fallback.keptRoom)
            }.value
            guard phase == .building else { return }            // cancelled while converting
            let (result, keptRoom) = built
            let onThisScreen = state.step == .scan
            state.useScannedHouse(result.house)                  // also sets a starting spot for the generator
            if onThisScreen { state.step = .scan }               // stay here: show the summary and room check first
            phase = .ready
            Haptics.success()                                    // the plan is ready: you can feel it
            if rooms.count > 1 && structure == nil {
                note = keptRoom != nil
                    ? "Apple RoomPlan couldn't join the rooms, so the plan has the biggest room only. Scan again to add the rest."
                    : "Apple RoomPlan couldn't join the rooms, so they are placed as scanned. Check them in Rooms & openings."
            }
            // A RoomPlan warning came with a usable room: a small note, not "That scan didn't work".
            scanWarning = roomWarning
            // Straight on to checking the openings: RoomPlan cannot tell an archway into the hallway
            // from a doorway to the outside, so the user says which is which before anything is
            // predicted. Without this, outdoor air would seem to blow in through every opening.
            showLabeler = true
        }
    }
#endif
}

/// What the scan screen asks the camera to do next. `n` goes up with every request, so the camera
/// carries out each one once (SwiftUI may pass the same request many times).
struct ScanRequest: Equatable {
    enum Action: Equatable { case none, finishRoom, nextRoom, finishHome }
    private(set) var action: Action = .none
    private(set) var n = 0

    mutating func send(_ a: Action) {
        action = a
        n += 1
    }
}

#if canImport(RoomPlan)
@available(iOS 17.0, *)
struct RoomCaptureRepresentable: UIViewControllerRepresentable {
    var request: ScanRequest
    var onLiveUpdate: (Int, Int, Int) -> Void = { _, _, _ in }
    var onSessionEnded: () -> Void = {}
    let onRoomReady: (CapturedRoom?, Error?, ScanNorthReading?) -> Void

    func makeUIViewController(context: Context) -> RoomCaptureController {
        let vc = RoomCaptureController()
        hookUp(vc)
        return vc
    }

    func updateUIViewController(_ vc: RoomCaptureController, context: Context) {
        hookUp(vc)
        vc.handle(request)
    }

    private func hookUp(_ vc: RoomCaptureController) {
        vc.onRoomReady = onRoomReady
        vc.onLiveUpdate = onLiveUpdate
        vc.onSessionEnded = onSessionEnded
    }
}

/// Apple's RoomCaptureView inside a view controller. Same pattern as Apple's
/// "Create a 3D model of an interior room" sample, with the iOS 17 multi-room steps from Apple's
/// "Scanning the rooms of a single structure" (WWDC23 "Explore enhancements to RoomPlan"):
/// one ARSession for every room (RoomCaptureView(frame:arSession:)), each room ended with
/// stop(pauseARSession: false) so the next room is in the same coordinates, and the next room
/// started with run(configuration:) on the same capture session.
@available(iOS 17.0, *)
final class RoomCaptureController: UIViewController, RoomCaptureViewDelegate, RoomCaptureSessionDelegate {
    var onRoomReady: ((CapturedRoom?, Error?, ScanNorthReading?) -> Void)?
    var onLiveUpdate: ((Int, Int, Int) -> Void)?
    var onSessionEnded: (() -> Void)?
    /// The one AR session every room is scanned in.
    private let arSession = ARSession()
    private var captureView: RoomCaptureView!
    /// A room is being scanned right now.
    private var running = false
    private var started = false
    /// Set when the screen goes away or the scan is done: then a late result is ignored.
    private var discard = false
    /// The last ScanRequest carried out.
    private var handled = 0
    /// Each room gets a number; a room's result is passed on once.
    private var roomNumber = 0
    private var delivered = 0
    /// Reads the compass during the scan, to find where north is on the plan (all rooms share it).
    private let north = ScanNorthRecorder()
    /// If RoomCaptureView hasn't handed over a room this long after it ended (seconds), Heme builds
    /// it from RoomPlan's raw data itself (RoomBuilder), so the screen can never hang.
    private static let backupDelay: UInt64 = 20

    override func viewDidLoad() {
        super.viewDidLoad()
        captureView = RoomCaptureView(frame: view.bounds, arSession: arSession)
        captureView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        captureView.delegate = self
        captureView.captureSession.delegate = self
        view.addSubview(captureView)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        startRoom()
        north.start(session: arSession)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        endSession()
    }

    /// Carries out the scan screen's request once.
    func handle(_ request: ScanRequest) {
        guard request.n > handled else { return }
        handled = request.n
        switch request.action {
        case .none: break
        case .finishRoom: finishRoom()
        case .nextRoom: startRoom()
        case .finishHome: endSession()
        }
    }

    private func startRoom() {
        guard !running, !discard else { return }
        running = true
        roomNumber += 1
        captureView.captureSession.run(configuration: RoomCaptureSession.Configuration())
    }

    /// Ends this room but keeps the AR session running, so the next room shares its coordinates.
    private func finishRoom() {
        guard running else { return }
        running = false
        captureView.captureSession.stop(pauseARSession: false)
    }

    /// The whole scan is over (Done, Cancel, or the screen went away): stop everything.
    private func endSession() {
        discard = true
        north.stop()
        if running {
            running = false
            captureView.captureSession.stop()
        }
        arSession.pause()
    }

    /// Passes a room on once (from RoomCaptureView, or from the RoomBuilder backup).
    private func deliver(_ room: CapturedRoom?, error: Error?, number: Int) {
        guard !discard, number > delivered else { return }
        delivered = number
        onRoomReady?(room, error, north.reading)
    }

    // RoomCaptureSessionDelegate: RoomPlan's live model, many times a second while scanning.
    func captureSession(_ session: RoomCaptureSession, didUpdate room: CapturedRoom) {
        let walls = room.walls.count, windows = room.windows.count, doors = room.doors.count
        DispatchQueue.main.async { [weak self] in
            self?.onLiveUpdate?(walls, windows, doors)
        }
    }

    // RoomCaptureSessionDelegate: the camera part of a room is over (Finish this room, or RoomPlan
    // stopped by itself). RoomCaptureView now builds the room and hands it over in didPresent.
    func captureSession(_ session: RoomCaptureSession, didEndWith data: CapturedRoomData, error: Error?) {
        if let error { print("RoomPlan session ended with: \(error)") }
        Task { @MainActor in
            guard !self.discard else { return }
            self.running = false
            self.onSessionEnded?()
            // Backup, in case the view doesn't hand this room over.
            let number = self.roomNumber
            try? await Task.sleep(nanoseconds: Self.backupDelay * 1_000_000_000)
            guard !self.discard, self.delivered < number else { return }
            do {
                let room = try await RoomBuilder(options: [.beautifyObjects]).capturedRoom(from: data)
                self.deliver(room, error: error, number: number)
            } catch {
                print("RoomBuilder couldn't build the room: \(error)")
                self.deliver(nil, error: error, number: number)
            }
        }
    }

    // RoomCaptureViewDelegate
    func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool { true }

    func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
        if let error { print("RoomPlan error: \(error)") }
        // On the main actor: the compass recorder lives there.
        Task { @MainActor in
            self.deliver(processedResult, error: error, number: self.roomNumber)
        }
    }
}
#endif

/// Saves the scan in the app's private Documents folder. Nothing is uploaded.
/// Every file is written with file protection (locked until the phone is first unlocked after a
/// restart, PredictionHistory.fileProtection).
enum ScanStore {
    static var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// Extra facts about the last scan.
    struct ScanInfo: Codable {
        /// How far the plan was turned from RoomPlan's own directions (radians). Anything drawn from
        /// house.usdz must be turned by this angle around the vertical axis to line up with the plan
        /// (in SceneKit: `node.eulerAngles.y = Float(planRotation)`).
        var planRotation: Double
        var date: Date
        /// What roomplan_scan.json holds: "room" (one CapturedRoom, also every scan saved before
        /// Dec 17, when this was missing), "structure" (a CapturedStructure joined from several
        /// rooms) or "rooms" (a list of CapturedRoom, when joining failed).
        var kind: String? = nil
        /// How many rooms were scanned (nil before Dec 17).
        var roomCount: Int? = nil
    }

    private static func write(_ data: Data, to name: String) {
        try? data.write(to: folder.appendingPathComponent(name), options: [.atomic, PredictionHistory.fileProtection])
    }

    private static func saveInfo(planRotation: Double, kind: String, roomCount: Int) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        if let data = try? enc.encode(ScanInfo(planRotation: planRotation, date: Date(), kind: kind, roomCount: roomCount)) {
            write(data, to: "scan_info.json")
        }
    }

#if canImport(RoomPlan)
    /// One room (the scan as before).
    @available(iOS 17.0, *)
    static func save(room: CapturedRoom, result: ScanConverter.Result) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        if let data = try? enc.encode(room) { write(data, to: "roomplan_scan.json") }
        saveInfo(planRotation: result.planRotation, kind: "room", roomCount: 1)
        saveHouse(result.house)
        exportModel { try room.export(to: $0) }
    }

    /// Several rooms joined by Apple's StructureBuilder.
    @available(iOS 17.0, *)
    static func save(structure: CapturedStructure, result: ScanConverter.Result) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        if let data = try? enc.encode(structure) { write(data, to: "roomplan_scan.json") }
        saveInfo(planRotation: result.planRotation, kind: "structure", roomCount: structure.rooms.count)
        saveHouse(result.house)
        exportModel {
            try structure.export(to: $0, metadataURL: nil, modelProvider: nil, exportOptions: .parametric)
        }
    }

    /// Several rooms that couldn't be joined: every room is kept in roomplan_scan.json. The 3D
    /// model is the kept room's alone (`keptRoom`), or none when the plan has every room.
    @available(iOS 17.0, *)
    static func save(rooms: [CapturedRoom], result: ScanConverter.Result, keptRoom: Int?) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        if let data = try? enc.encode(rooms) { write(data, to: "roomplan_scan.json") }
        saveInfo(planRotation: result.planRotation, kind: "rooms", roomCount: rooms.count)
        saveHouse(result.house)
        if let k = keptRoom, rooms.indices.contains(k) {
            exportModel { try rooms[k].export(to: $0) }
        } else {
            exportModel(nil)
        }
    }

    /// Replaces house.usdz. The old one is removed first, so an older scan can never stay behind.
    private static func exportModel(_ export: ((URL) throws -> Void)?) {
        let usdz = folder.appendingPathComponent("house.usdz")
        try? FileManager.default.removeItem(at: usdz)
        guard let export = export else { return }
        try? export(usdz)
        #if os(iOS)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                               ofItemAtPath: usdz.path)
        #endif
    }

    /// The saved RoomPlan scan, whatever kind it is (old single-room files still load).
    @available(iOS 17.0, *)
    enum SavedScan {
        case room(CapturedRoom)
        case structure(CapturedStructure)
        case rooms([CapturedRoom])
    }

    @available(iOS 17.0, *)
    static func loadScan() -> SavedScan? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("roomplan_scan.json")) else { return nil }
        let dec = JSONDecoder()
        switch loadInfo()?.kind ?? "room" {
        case "structure":
            if let s = try? dec.decode(CapturedStructure.self, from: data) { return .structure(s) }
        case "rooms":
            if let r = try? dec.decode([CapturedRoom].self, from: data) { return .rooms(r) }
        default:
            break
        }
        if let r = try? dec.decode(CapturedRoom.self, from: data) { return .room(r) }
        if let s = try? dec.decode(CapturedStructure.self, from: data) { return .structure(s) }
        if let r = try? dec.decode([CapturedRoom].self, from: data) { return .rooms(r) }
        return nil
    }
#endif

    /// Saves the house plan (also after you edit rooms or windows).
    static func saveHouse(_ model: HouseModel) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        if let data = try? enc.encode(model) { write(data, to: "house_plan.json") }
    }

    static func loadHouse() -> HouseModel? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("house_plan.json")) else { return nil }
        return try? JSONDecoder().decode(HouseModel.self, from: data)
    }

    static func loadInfo() -> ScanInfo? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("scan_info.json")) else { return nil }
        return try? JSONDecoder().decode(ScanInfo.self, from: data)
    }
}
