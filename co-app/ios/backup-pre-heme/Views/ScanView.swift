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
/// chosen before the camera starts.
///
/// One continuous scan can cover a whole floor: start in one room and walk through the doorways into
/// the next ones without stopping. RoomPlan (iOS 17) recognises the rooms (bedroom, kitchen ...) and
/// ScanConverter turns its answer into our plan. Right afterwards OpeningLabelView asks what each
/// hole in a wall is (window, door, archway, hallway, vent) and whether it leads outside. Then you
/// can check the rooms in RoomEditorView.
///
/// The scan stays on the phone. We save it to the app's own Documents folder only.
struct ScanView: View {
    @EnvironmentObject var state: AppState

    /// ready = intro or the last scan's summary; scanning = camera on; processing = RoomPlan is building the model.
    private enum Phase { case ready, scanning, processing }

    @State private var phase: Phase = .ready
    @State private var finishRequested = false
    @State private var liveWalls = 0
    @State private var liveWindows = 0
    @State private var liveDoors = 0
    @State private var problem: String?
    @State private var showEditor = false
    /// Checking the openings, right after a scan.
    @State private var showLabeler = false
    /// Indoor (walking through the rooms) or outdoor (walking around the house). Picked before the
    /// scan starts, because it changes what the app treats as the outdoors.
    @State private var mode: ScanMode = .indoor

    var body: some View {
        VStack(spacing: Theme.Space.md) {
            header
            if phase == .ready {
                readyScreen
            } else {
                scanScreen
            }
        }
        .padding(.horizontal, Theme.Space.xl)
        .padding(.top, Theme.Space.md)
        .onAppear {
            // Show the mode the saved plan was scanned with.
            if !state.usingDemoHouse { mode = state.house.scanMode }
        }
        .sheet(isPresented: $showEditor) {
            RoomEditorView().environmentObject(state)
        }
        .sheet(isPresented: $showLabeler) {
            OpeningLabelView().environmentObject(state)
        }
    }

    // MARK: header

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text("Scan your house").font(.gsTitle)
                Text("LiDAR room scan by Apple RoomPlan")
                    .font(.gsTag)
                    .foregroundStyle(Theme.dim)
            }
            Spacer(minLength: Theme.Space.sm)
            if phase == .ready && !state.usingDemoHouse {
                Tag(text: "SAVED ON THIS PHONE", color: Theme.ice)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: before / after a scan

    private var readyScreen: some View {
        VStack(spacing: Theme.Space.md) {
            // The indoor/outdoor choice is pinned here, above the scrolling part: it is the
            // first thing to decide, and it must never scroll out of sight.
            modeCard
            ScrollView {
                VStack(spacing: Theme.Space.md) {
                    if let problem = problem { problemCard(problem) }
                    if state.usingDemoHouse {
                        tipsCard
                        ParticleCloud(seed: 3, color: Theme.ice, count: 900)
                            .frame(height: 140)
                            .opacity(0.9)
                            .accessibilityHidden(true)
                    } else {
                        summaryCard
                    }
                }
                .padding(.bottom, Theme.Space.sm)
            }
            .scrollIndicatorsFlash(onAppear: true)
            readyButtons
        }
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
    /// which way the air flows in the result.
    private var modeCard: some View {
        GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                HStack {
                    Text("How are you scanning?").font(.gsHeadline)
                    Spacer(minLength: Theme.Space.sm)
                    Tag(text: mode.label.uppercased(), color: Theme.ice)
                }
                HStack(spacing: Theme.Space.sm) {
                    modeButton(.indoor, icon: "figure.walk", short: "Walking through the rooms")
                    modeButton(.outdoor, icon: "house", short: "Walking around the outside")
                }
                // Only the chosen one is explained, so the card stays short and always fits.
                Text(mode == .indoor
                     ? "Indoor: space behind a wall nobody scanned counts as more house, not outdoors."
                     : "Outdoor: every wall is an outside wall and every window opens to the outdoors.")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.text.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                Text("Pick this first: it decides which openings let outdoor air in, and that decides which way the air blows in the result.")
                    .font(.gsFootnote)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func modeButton(_ choice: ScanMode, icon: String, short: String) -> some View {
        let chosen = mode == choice
        return Button {
            Haptics.selection()
            mode = choice
            // Remember it on the plan too, so the rest of the app knows how this house was scanned.
            if state.house.scanMode != choice { state.house.scanMode = choice }
        } label: {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Image(systemName: icon).font(.title3)
                Text(choice.label)
                    .font(.system(.callout, design: .rounded).weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(short)
                    .font(.gsFootnote)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 44, alignment: .topLeading)
            .padding(Theme.Space.md)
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
        .accessibilityLabel(Text("\(choice.label). \(short)"))
        .accessibilityHint(Text("Chooses how the app treats the walls it scans"))
        .accessibilityAddTraits(chosen ? [.isSelected, .isButton] : [.isButton])
    }

    private var tipsCard: some View {
        GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                SectionLabel("BEFORE YOU START")
                Label("Start inside, in one room. Walk slowly along the walls.", systemImage: "figure.walk")
                Label("Scan the whole floor in one go: walk through each doorway into the next room without stopping.",
                      systemImage: "door.left.hand.open")
                Label("Point at every window and outside door. They glow when found.", systemImage: "window.casement")
                Label("Good light helps. Keep the phone at chest height.", systemImage: "light.max")
                Label("One floor per scan. In a two-storey house, scan the floor with the bedrooms. You can set each room's floor afterwards.",
                      systemImage: "stairs")
                Label("The scan never leaves your phone.", systemImage: "lock")
            }
            .font(.gsBody)
            .foregroundStyle(Theme.text)
            // Long lines must wrap, not get cut off, when someone turns text size up.
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// What the last scan found: rooms, windows and outside doors.
    private var summaryCard: some View {
        let house = state.house
        let bedrooms = house.rooms.filter { $0.isBedroom }.map { $0.name }
        let openCount = house.openings.filter { $0.isOpen }.count
        let oneBigRoom = house.rooms.count == 1 && house.rooms.first?.name == "Scanned space"
        let outside = house.outsideOpenings.count
        let inside = house.openings.count - outside
        let unchecked = house.unlabeledOpenings.count
        return GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                HStack {
                    Text("Your scanned house").font(.gsHeadline)
                    Spacer(minLength: Theme.Space.sm)
                    Tag(text: "APPLE ROOMPLAN", color: Theme.ice)
                }
                HStack(spacing: Theme.Space.sm) {
                    stat(house.rooms.count, "rooms")
                    stat(outside, "lead outside")
                    stat(inside, "inside the house")
                }
                Tag(text: house.scanMode.label.uppercased(), color: Theme.dim)
                if unchecked > 0 {
                    Label(unchecked == 1 ? "1 opening still needs checking"
                                         : "\(unchecked) openings still need checking",
                          systemImage: "questionmark.circle")
                        .font(.gsBody)
                        .foregroundStyle(Theme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(bedrooms.isEmpty
                     ? "No bedroom marked yet. Mark every room where someone sleeps."
                     : "Bedrooms: " + bedrooms.joined(separator: ", "))
                    .font(.gsBody)
                    .foregroundStyle(bedrooms.isEmpty ? Theme.amber : Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if oneBigRoom {
                    Text("RoomPlan couldn't tell the rooms apart, so the whole scan is one room. Rename it and mark it as a bedroom if someone sleeps there.")
                        .font(.gsCaption)
                        .foregroundStyle(Theme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if openCount > 0 {
                    Label("\(openCount) open tonight", systemImage: "wind")
                        .font(.gsCaption)
                        .foregroundStyle(Theme.amber)
                }
                if !house.garageRects.isEmpty {
                    Label("Attached garage added", systemImage: "car")
                        .font(.gsCaption)
                        .foregroundStyle(Theme.dim)
                }
                Text("Check what each opening is, then the room names and the bedrooms. Only openings that lead outside let outdoor air in.")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func stat(_ n: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(n)")
                .font(.system(.title, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.ice)
                .shadow(color: Theme.ice.opacity(0.6), radius: 8)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label.uppercased())
                .font(.gsTag)
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Space.sm)
        .background(RoundedRectangle(cornerRadius: Theme.Corner.control).fill(Theme.background.opacity(0.6)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(n) \(label)"))
    }

    @ViewBuilder private var readyButtons: some View {
        if !state.usingDemoHouse {
            let unchecked = state.house.unlabeledOpenings.count
            if !state.house.openings.isEmpty {
                GlowButton(title: unchecked > 0 ? "Check \(unchecked) openings" : "Check the openings",
                           systemImage: "rectangle.on.rectangle",
                           color: unchecked > 0 ? Theme.amber : Theme.ice,
                           hint: "Goes through the windows, doors and doorways one at a time") {
                    showLabeler = true
                }
            }
            GlowButton(title: "Check rooms & windows", systemImage: "square.grid.2x2", color: Theme.ice,
                       hint: "Rename rooms, mark bedrooms, and set which openings are open tonight") {
                showEditor = true
            }
            GlowButton(title: "Next: place the generator", systemImage: "arrow.right") {
                Haptics.tap()
                state.step = .place
            }
            HStack(spacing: Theme.Space.md) {
                if isLiDARAvailable {
                    smallButton("Scan again") { startScan() }
                }
                smallButton("Use the demo house") { useDemoHouse() }
            }
        } else {
            if isLiDARAvailable {
                GlowButton(title: "Start \(mode.label.lowercased())", systemImage: "viewfinder",
                           hint: "Turns on the camera and starts the LiDAR scan") {
                    startScan()
                }
            } else {
                GlowCard {
                    Label("No LiDAR scanner on this device (or this is the Simulator). You can still try everything with the demo house.",
                          systemImage: "exclamationmark.triangle")
                        .font(.gsBody)
                        .foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // The demo house has rooms and openings too, so these screens are reachable
            // before anyone has scanned anything.
            HStack(spacing: Theme.Space.md) {
                smallButton("Use the demo house") { useDemoHouse() }
                smallButton("Rooms & openings") { showEditor = true }
            }
        }
    }

    /// The quiet text buttons under the main ones. Still 44pt tall, so they are easy to hit.
    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.gsCaption.weight(.semibold))
                .foregroundStyle(Theme.ice)
                .padding(.horizontal, Theme.Space.md)
                .frame(minHeight: 44)
                .overlay(Capsule().stroke(Theme.ice.opacity(0.45), lineWidth: 0.8))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
    }

    // MARK: while scanning

    private var scanScreen: some View {
        VStack(spacing: Theme.Space.md) {
            scanner
                .clipShape(RoundedRectangle(cornerRadius: Theme.Corner.bar))
                .overlay(RoundedRectangle(cornerRadius: Theme.Corner.bar).stroke(Theme.ice.opacity(0.4), lineWidth: 1))
                .shadow(color: Theme.ice.opacity(0.25), radius: 18)
                .overlay(alignment: .top) { liveCounts.padding(Theme.Space.sm) }
            if phase == .scanning {
                Text(mode == .indoor
                     ? "Walk room to room without stopping. Sweep every wall, window and door. Tap Done when the whole floor is outlined."
                     : "Walk all the way around the house, keeping the walls in view. Sweep every window and door. Tap Done when you are back where you started.")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                GlowButton(title: "Done scanning", systemImage: "checkmark", color: Theme.ice,
                           hint: "Stops the camera and builds the plan from what you scanned") {
                    Haptics.tap()
                    phase = .processing
                    finishRequested = true
                }
            } else {
                HStack(spacing: Theme.Space.sm) {
                    ProgressView().tint(Theme.ice)
                    Text("Apple RoomPlan is building your plan…")
                        .font(.gsBody)
                        .foregroundStyle(Theme.text)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Space.md)
                .accessibilityElement(children: .combine)
            }
            smallButton("Cancel scan") { cancelScan() }
        }
    }

    /// What RoomPlan has found so far.
    private var liveCounts: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Space.xs) {
                Tag(text: mode.label.uppercased(), color: Theme.amber)
                Tag(text: "\(liveWalls) WALLS", color: Theme.ice)
                Tag(text: "\(liveWindows) WINDOWS", color: Theme.ice)
                Tag(text: "\(liveDoors) DOORS", color: Theme.ice)
            }
            .padding(Theme.Space.xs)
        }
        .background(Capsule().fill(Theme.background.opacity(0.7)))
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
                finishRequested: $finishRequested,
                onLiveUpdate: { walls, windows, doors in
                    liveWalls = walls
                    liveWindows = windows
                    liveDoors = doors
                },
                onSessionEnded: {
                    // RoomPlan can also stop by itself (for example if tracking is lost).
                    // It then builds the plan from what it has, so wait for it.
                    if phase == .scanning { phase = .processing }
                },
                onFinished: { room, error, north in
                    scanFinished(room: room, error: error, north: north)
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
        liveWalls = 0
        liveWindows = 0
        liveDoors = 0
        finishRequested = false
        phase = .scanning
    }

    /// Leaving the scan screen stops the camera; its result is thrown away.
    private func cancelScan() {
        finishRequested = false
        phase = .ready
    }

    private func useDemoHouse() {
        state.house = .demo
        state.usingDemoHouse = true
        state.step = .place
    }

#if canImport(RoomPlan)
    /// RoomPlan has built its model: convert it, save it on the phone, and show the summary.
    /// `north` is the compass reading taken during the scan (nil = none we could trust): it is
    /// turned with the plan (HouseModel.setNorth) before the plan is saved.
    @available(iOS 17.0, *)
    private func scanFinished(room: CapturedRoom, error: Error?, north: ScanNorthReading?) {
        Task { @MainActor in
            guard phase != .ready else { return }               // the scan was cancelled
            guard !room.walls.isEmpty else {
                Haptics.warning()
                problem = "RoomPlan didn't find any walls. Try again with more light, moving slowly along the walls."
                phase = .ready
                return
            }
            // The geometry takes a moment on a big house, so do it away from the screen updates.
            let chosenMode = mode                                // read it here, on the main actor
            let result = await Task.detached(priority: .userInitiated) { () -> ScanConverter.Result in
                var converted = ScanConverter.convert(room, mode: chosenMode)
                converted.house.setNorth(fromScan: north, planRotation: converted.planRotation)
                ScanStore.save(room: room, result: converted)
                return converted
            }.value
            guard phase != .ready else { return }               // cancelled while converting
            let onThisScreen = state.step == .scan
            state.useScannedHouse(result.house)                  // also sets a starting spot for the generator
            if onThisScreen { state.step = .scan }               // stay here: show the summary and room check first
            phase = .ready
            Haptics.success()                                    // the plan is ready: you can feel it
            if let error = error {
                problem = "RoomPlan finished with a warning: \(error.localizedDescription)"
            }
            // Straight on to checking the openings: RoomPlan cannot tell an archway into the hallway
            // from a doorway to the outside, so the user says which is which before anything is
            // predicted. Without this, outdoor air would seem to blow in through every opening.
            showLabeler = true
        }
    }
#endif
}

#if canImport(RoomPlan)
@available(iOS 16.0, *)
struct RoomCaptureRepresentable: UIViewControllerRepresentable {
    @Binding var finishRequested: Bool
    var onLiveUpdate: (Int, Int, Int) -> Void = { _, _, _ in }
    var onSessionEnded: () -> Void = {}
    let onFinished: (CapturedRoom, Error?, ScanNorthReading?) -> Void

    func makeUIViewController(context: Context) -> RoomCaptureController {
        let vc = RoomCaptureController()
        hookUp(vc)
        return vc
    }

    func updateUIViewController(_ vc: RoomCaptureController, context: Context) {
        hookUp(vc)
        if finishRequested { vc.stopScan() }
    }

    private func hookUp(_ vc: RoomCaptureController) {
        vc.onFinished = onFinished
        vc.onLiveUpdate = onLiveUpdate
        vc.onSessionEnded = onSessionEnded
    }
}

/// Apple's RoomCaptureView inside a view controller. Same pattern as Apple's
/// "Create a 3D model of an interior room" sample.
@available(iOS 16.0, *)
final class RoomCaptureController: UIViewController, RoomCaptureViewDelegate, RoomCaptureSessionDelegate {
    var onFinished: ((CapturedRoom, Error?, ScanNorthReading?) -> Void)?
    var onLiveUpdate: ((Int, Int, Int) -> Void)?
    var onSessionEnded: (() -> Void)?
    private var captureView: RoomCaptureView!
    private var stopped = false
    /// Set when the screen goes away: then a late result is ignored.
    private var discard = false
    /// Reads the compass during the scan, to find where north is on the plan.
    private let north = ScanNorthRecorder()

    override func viewDidLoad() {
        super.viewDidLoad()
        captureView = RoomCaptureView(frame: view.bounds)
        captureView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        captureView.delegate = self
        captureView.captureSession.delegate = self
        view.addSubview(captureView)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        captureView.captureSession.run(configuration: RoomCaptureSession.Configuration())
        north.start(session: captureView.captureSession.arSession)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        discard = true
        north.stop()
        if !stopped {
            stopped = true
            captureView.captureSession.stop()
        }
    }

    func stopScan() {
        guard !stopped else { return }
        stopped = true
        north.stop()
        captureView.captureSession.stop()
    }

    // RoomCaptureSessionDelegate: RoomPlan's live model, many times a second while scanning.
    func captureSession(_ session: RoomCaptureSession, didUpdate room: CapturedRoom) {
        let walls = room.walls.count, windows = room.windows.count, doors = room.doors.count
        DispatchQueue.main.async { [weak self] in
            self?.onLiveUpdate?(walls, windows, doors)
        }
    }

    // RoomCaptureSessionDelegate: the camera part is over (Done, or RoomPlan stopped by itself).
    func captureSession(_ session: RoomCaptureSession, didEndWith data: CapturedRoomData, error: Error?) {
        if let error { print("RoomPlan session ended with: \(error)") }
        DispatchQueue.main.async { [weak self] in
            self?.onSessionEnded?()
        }
    }

    // RoomCaptureViewDelegate
    func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool { true }

    func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
        if let error { print("RoomPlan error: \(error)") }
        // On the main actor: the compass recorder lives there.
        Task { @MainActor in
            guard !self.discard else { return }
            self.north.stop()     // RoomPlan may have stopped by itself; the reading is kept
            self.onFinished?(processedResult, error, self.north.reading)
        }
    }
}
#endif

/// Saves the scan in the app's private Documents folder. Nothing is uploaded.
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
    }

#if canImport(RoomPlan)
    @available(iOS 16.0, *)
    static func save(room: CapturedRoom, result: ScanConverter.Result) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        try? enc.encode(room).write(to: folder.appendingPathComponent("roomplan_scan.json"))
        try? enc.encode(ScanInfo(planRotation: result.planRotation, date: Date()))
            .write(to: folder.appendingPathComponent("scan_info.json"))
        saveHouse(result.house)
        // Remove the old 3D model first, so an older scan can never stay behind.
        let usdz = folder.appendingPathComponent("house.usdz")
        try? FileManager.default.removeItem(at: usdz)
        try? room.export(to: usdz)
    }
#endif

    /// Saves the house plan (also after you edit rooms or windows).
    static func saveHouse(_ model: HouseModel) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        try? enc.encode(model).write(to: folder.appendingPathComponent("house_plan.json"))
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
