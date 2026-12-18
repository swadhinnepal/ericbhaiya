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
/// One continuous scan can cover a whole floor: start in one room and walk through the doorways into
/// the next ones without stopping. RoomPlan (iOS 17) recognises the rooms (bedroom, kitchen ...) and
/// ScanConverter turns its answer into our plan. Right afterwards OpeningLabelView asks what each
/// hole in a wall is (window, door, archway, hallway, vent) and whether it leads outside. Then you
/// can check the rooms in RoomEditorView.
///
/// Heme v2 look: a title, a short mono caption, the picture, one glowing action and small links.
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
        .background(alignment: .top) {
            TopGlow().ignoresSafeArea()
        }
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
        ScreenTitle(title: headerTitle, caption: headerCaption)
    }

    private var headerTitle: String {
        switch phase {
        case .scanning: return "Scanning"
        case .processing: return "Building your plan"
        case .ready: return state.usingDemoHouse ? "Scan your house" : "Your house"
        }
    }

    private var headerCaption: String {
        switch phase {
        case .scanning, .processing: return "\(mode.label) · Apple RoomPlan"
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
                VStack(spacing: Theme.Space.lg) {
                    if let problem = problem { problemCard(problem) }
                    if state.usingDemoHouse {
                        ParticleCloud(seed: 3, color: Theme.ice, count: 900)
                            .frame(height: 200)
                            .opacity(0.95)
                            .accessibilityHidden(true)
                        tipsLines
                    } else {
                        summaryCard
                    }
                }
                .padding(.bottom, Theme.Space.sm)
            }
            .scrollIndicatorsFlash(onAppear: true)
            AlarmReminder()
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
    private var modePicker: some View {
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
            mode = choice
            // Remember it on the plan too, so the rest of the app knows how this house was scanned.
            if state.house.scanMode != choice { state.house.scanMode = choice }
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
            MonoCaption("Walk slowly · every room · one floor")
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
        var facts: [String] = [house.scanMode.label]
        if openCount > 0 { facts.append("\(openCount) open tonight") }
        if !house.garageRects.isEmpty { facts.append("Attached garage") }
        return VStack(spacing: Theme.Space.lg) {
            HousePlanView(showFlow: false, showZone: false, editable: false, margin: 3)
                .frame(height: 200)
                .clipped()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("A top-down plan of the scanned house"))
            HStack(spacing: Theme.Space.sm) {
                stat(house.rooms.count, "rooms")
                stat(outside, "outside")
                stat(bedrooms, "bedrooms")
            }
            MonoCaption(facts.joined(separator: " · "))
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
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
            HStack(spacing: Theme.Space.sm) {
                if isLiDARAvailable {
                    QuietLink(title: "Scan again", hint: "Turns on the camera and starts a new LiDAR scan") {
                        startScan()
                    }
                }
                QuietLink(title: "Rooms",
                          hint: "Opens Rooms and openings: rename rooms, mark bedrooms, set which openings are open tonight") {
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
                HStack(spacing: Theme.Space.sm) {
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
            scanner
                .clipShape(RoundedRectangle(cornerRadius: Theme.Corner.bar))
                .overlay(RoundedRectangle(cornerRadius: Theme.Corner.bar).stroke(Color.white.opacity(0.14), lineWidth: 0.5))
                .shadow(color: Color.white.opacity(0.06), radius: 20)
                .overlay(alignment: .topLeading) { liveCounts.padding(Theme.Space.md) }
                .overlay(alignment: .bottom) {
                    if phase == .scanning {
                        MonoCaption("Move slowly · keep along the wall", color: Color.white.opacity(0.8))
                            .padding(.horizontal, Theme.Space.sm)
                            .padding(.vertical, Theme.Space.xs)
                            .background(Capsule().fill(Color.black.opacity(0.45)))
                            .padding(.bottom, Theme.Space.lg)
                    }
                }
            if phase == .scanning {
                MonoCaption(mode == .indoor
                            ? "Room to room without stopping · walls you don't scan count as outside"
                            : "All the way around · back to where you started")
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                GlowButton(title: "Done scanning",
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
                .frame(minHeight: 52)
                .accessibilityElement(children: .combine)
                AlarmReminder()
            }
            QuietLink(title: "Cancel scan", hint: "Stops the camera and throws this scan away") {
                cancelScan()
            }
        }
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
