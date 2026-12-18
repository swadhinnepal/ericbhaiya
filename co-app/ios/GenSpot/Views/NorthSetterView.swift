import SwiftUI

/// "Where is north?" - the card that shows, checks and sets the house plan's north.
///
/// The wind forecast says where the wind comes from as a true compass direction ("from the
/// south-west"). A scanned plan is turned however the phone happened to face, so the app has to
/// know where north is on it (HouseModel.planNorthDeg). The scan records it with the compass when it
/// can; this card shows that as an arrow over the house outline so you can check it, and lets you
/// set it when it is missing or rough:
///   - drag the arrow (or use the turn buttons) until it points north, or
///   - tap "Use the phone's compass", hold the phone flat, turn until the outline lines up with the
///     real walls, and tap "Top of the plan is straight ahead": the phone's compass then says where
///     the top points.
/// Turning the arrow only moves it on the screen; nothing changes until you tap "North is where the
/// arrow points" (so scrolling past the dial can never set north by accident). Then it goes into
/// the house plan as "set by hand". The prediction runs again when the screen showing this closes.
///
/// Heme v2 look ("Set north" board): one short mono status line, the dial, three unboxed turn
/// buttons, one amber glowing action, and the compass behind a small link.
struct NorthCard: View {
    @EnvironmentObject var state: AppState
    @StateObject private var compass = LiveCompass()
    /// Where the arrow has been turned to but not saved yet (planNorthDeg). nil = showing the saved one.
    @State private var draft: Double?
    /// The phone's-compass way of setting north, opened by its small link.
    @State private var showCompass = false

    var body: some View {
        let house = state.house
        VStack(alignment: .center, spacing: Theme.Space.lg + 2) {
            MonoCaption(statusText(house), color: house.isNorthKnown ? Theme.caption : Theme.amber)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

            NorthDial(house: house, northDeg: northBinding, isSaved: draft == nil && house.isNorthKnown)
                .frame(height: 300)

            HStack(spacing: 0) {
                turnButton("15°", systemImage: "arrow.counterclockwise", delta: 15,
                           spoken: "Turn the arrow 15 degrees to the left")
                turnButton("15°", systemImage: "arrow.clockwise", delta: -15,
                           spoken: "Turn the arrow 15 degrees to the right")
                turnButton("90°", systemImage: "arrow.clockwise", delta: -90,
                           spoken: "Turn the arrow a quarter turn to the right")
            }

            if draft != nil || !house.isNorthKnown {
                GlowButton(title: "North is where the arrow points",
                           color: Theme.amber,
                           hint: "Saves north where the arrow points now") {
                    Haptics.success()
                    state.house.setNorthByHand(planNorthDeg: draft ?? state.house.effectivePlanNorthDeg)
                    draft = nil
                }
            }

            // Side by side, or one under the other when they don't fit (large text).
            HemeLinkRow {
                if draft != nil {
                    QuietLink(title: "Put the arrow back", hint: "Shows the saved north again") {
                        draft = nil
                    }
                }
                QuietLink(title: showCompass ? "Hide the compass" : "Use the phone's compass",
                          hint: "Sets north with the phone's compass instead of turning the arrow") {
                    withAnimation(.easeInOut(duration: 0.2)) { showCompass.toggle() }
                }
            }

            if showCompass {
                compassHelp
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear { compass.start() }
        .onDisappear { compass.stop() }
    }

    /// The dial's angle is planNorthDeg: the unsaved one while turning, else the saved one.
    private var northBinding: Binding<Double> {
        Binding(
            get: { draft ?? state.house.effectivePlanNorthDeg },
            set: { draft = HouseModel.normalizedDegrees($0) })
    }

    /// One short mono line (MonoCaption shows it in capitals).
    private func statusText(_ house: HouseModel) -> String {
        let accuracy = house.northAccuracyDeg.map { " ±\(Int(min(999, max(0, $0)).rounded()))°" } ?? ""
        if house.isNorthKnown {
            switch house.northSource {
            case .trueNorth, .magnetic:
                return "North set by the compass during the scan\(accuracy) · turn the arrow if it's wrong"
            default:
                return "North set by hand · turn the arrow if it's wrong"
            }
        }
        if house.planNorthDeg != nil {
            return "Compass reading too rough\(accuracy) · until north is set, Heme assumes the worst wind"
        }
        return "Until north is set, Heme assumes the worst wind"
    }

    private func turnButton(_ title: String, systemImage: String, delta: Double, spoken: String) -> some View {
        Button {
            Haptics.selection()
            draft = HouseModel.normalizedDegrees((draft ?? state.house.effectivePlanNorthDeg) + delta)
        } label: {
            Label(title, systemImage: systemImage)
                .font(.gsCaption)
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(spoken))
    }

    // MARK: the phone's compass

    @ViewBuilder private var compassHelp: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            MonoCaption("Hold the phone flat inside · line the outline up with the real walls · top of the plan straight ahead")
            if !compass.isAvailable {
                Text("This phone has no compass. Turn the arrow instead.")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.amber)
            } else if let heading = compass.headingDeg {
                Text(liveLine(heading))
                    .font(.gsMono)
                    .foregroundStyle(Theme.ice)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(Text(liveLine(heading)))
                GlowButton(title: "Top of the plan is straight ahead",
                           hint: "Sets north from where the top of the phone points now") {
                    Haptics.success()
                    state.house.setNorthByHand(planNorthDeg: heading)
                    draft = nil
                }
                if !compass.isTrueNorth {
                    MonoCaption("Magnetic north · can be up to about 20° from true north")
                }
            } else {
                Text("Waiting for the compass…")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
            }
            if compass.isAvailable && compass.canAskForLocation {
                HStack {
                    Spacer(minLength: 0)
                    QuietLink(title: "Allow location for true north",
                              hint: "Your location is only used to correct the compass. It is not stored.") {
                        compass.askForTrueNorth()
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func liveLine(_ heading: Double) -> String {
        let i = Int((HouseModel.normalizedDegrees(heading) / 22.5).rounded())
        let word = Weather.compassPoints[((i % 16) + 16) % 16]
        let accuracy = compass.accuracyDeg.map { " ±\(Int(min(999, max(0, $0)).rounded()))°" } ?? ""
        return "Top of the phone points \(Int(HouseModel.normalizedDegrees(heading).rounded()) % 360)° \(word)\(accuracy)"
            + (compass.isTrueNorth ? " (true north)" : " (magnetic)")
    }
}

/// The house outline, as drawn on the plan, with a north arrow you turn with a finger.
/// `northDeg` is HouseModel.planNorthDeg (the compass bearing of the top of the plan), so the arrow
/// points at plan angle -northDeg (clockwise from the top of the plan).
struct NorthDial: View {
    let house: HouseModel
    @Binding var northDeg: Double
    /// Saved and trusted: the arrow is drawn in white. Unsaved or not trusted: amber.
    var isSaved: Bool

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = max(10, min(size.width, size.height) / 2 - 6)
            Canvas { ctx, _ in
                // the dial
                ctx.stroke(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                                  width: radius * 2, height: radius * 2)),
                           with: .color(Color.white.opacity(0.12)), lineWidth: 1)
                // the house, fitted inside the dial, the same way up as on the plan
                let b = house.buildingBounds
                let span = max(Double(b.width), Double(b.height), 0.1)
                let scale = CGFloat(Double(radius) * 1.15 / span)
                func toView(_ p: CGPoint) -> CGPoint {
                    CGPoint(x: center.x + (p.x - b.midX) * scale, y: center.y + (p.y - b.midY) * scale)
                }
                for w in house.walls {
                    var path = Path()
                    path.move(to: toView(w.start))
                    path.addLine(to: toView(w.end))
                    ctx.stroke(path, with: .color(w.isExterior ? Theme.ice.opacity(0.8) : Theme.ice.opacity(0.3)),
                               lineWidth: w.isExterior ? 2 : 1)
                }
                for g in house.garageRects {
                    let r = CGRect(origin: toView(g.origin), size: CGSize(width: g.width * scale, height: g.height * scale))
                    ctx.stroke(Path(r), with: .color(Theme.dim), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                // the north arrow: from the middle out to the rim
                let a = -HouseModel.normalizedDegrees(northDeg) * Double.pi / 180
                let dir = CGVector(dx: sin(a), dy: -cos(a))
                let tip = CGPoint(x: center.x + dir.dx * (radius - 16), y: center.y + dir.dy * (radius - 16))
                let tail = CGPoint(x: center.x - dir.dx * (radius * 0.35), y: center.y - dir.dy * (radius * 0.35))
                var shaft = Path()
                shaft.move(to: tail)
                shaft.addLine(to: tip)
                let colour = isSaved ? Theme.text : Theme.amber
                ctx.stroke(shaft, with: .color(colour), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                let side = CGVector(dx: -dir.dy, dy: dir.dx)
                var head = Path()
                head.move(to: CGPoint(x: tip.x + dir.dx * 12, y: tip.y + dir.dy * 12))
                head.addLine(to: CGPoint(x: tip.x + side.dx * 8, y: tip.y + side.dy * 8))
                head.addLine(to: CGPoint(x: tip.x - side.dx * 8, y: tip.y - side.dy * 8))
                head.closeSubpath()
                ctx.fill(head, with: .color(colour))
                let label = CGPoint(x: center.x + dir.dx * (radius - 34), y: center.y + dir.dy * (radius - 34))
                ctx.draw(Text("N").font(.system(.headline, design: .rounded)).foregroundColor(colour),
                         at: CGPoint(x: label.x + side.dx * 14, y: label.y + side.dy * 14))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let dx = Double(g.location.x - center.x), dy = Double(g.location.y - center.y)
                guard hypot(dx, dy) > 12 else { return }          // too close to the middle to tell
                let clockwiseFromTop = atan2(dx, -dy) * 180 / Double.pi
                northDeg = HouseModel.normalizedDegrees(-clockwiseFromTop.rounded())
            }.onEnded { _ in
                Haptics.selection()
            })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("North arrow over the house outline"))
        .accessibilityValue(Text(spokenValue))
        .accessibilityHint(Text("Swipe up or down to turn the arrow until it points north"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: northDeg = HouseModel.normalizedDegrees(northDeg - 5)   // arrow turns right
            case .decrement: northDeg = HouseModel.normalizedDegrees(northDeg + 5)   // arrow turns left
            @unknown default: break
            }
        }
    }

    /// The arrow's angle, and (as the amber colour shows on screen) whether it is saved yet.
    private var spokenValue: String {
        let arrow = HouseModel.normalizedDegrees(-northDeg)
        let saved = isSaved ? "" : ". Not saved yet"
        return "North is \(Int(arrow.rounded()) % 360) degrees clockwise from the top of the plan\(saved)"
    }
}

/// The "Set north" sheet, opened from the Place screen's nudge. The same card as in
/// Rooms & openings, on its own.
struct NorthSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                NorthCard()
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.vertical, Theme.Space.md)
            }
            .alarmInset()
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Set north")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.ice)
        .preferredColorScheme(.dark)
        .onDisappear {
            // Same as Rooms & openings: predict again with the new north, and keep a scanned plan.
            state.runPrediction()
            if !state.usingDemoHouse { ScanStore.saveHouse(state.house) }
        }
    }
}
