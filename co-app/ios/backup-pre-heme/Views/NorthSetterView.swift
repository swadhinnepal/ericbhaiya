import SwiftUI

/// "Where is north?" - the card that shows, checks and sets the house plan's north.
///
/// The wind forecast says where the wind comes from as a true compass direction ("from the
/// south-west"). A scanned plan is turned however the phone happened to face, so the app has to
/// know where north is on it (HouseModel.planNorthDeg). The scan records it with the compass when it
/// can; this card shows that as an arrow over the house outline so you can check it, and lets you
/// set it when it is missing or rough:
///   - drag the arrow (or use the turn buttons) until it points north, or
///   - hold the phone flat, turn until the outline lines up with the real walls, and tap
///     "Top of the plan is straight ahead": the phone's compass then says where the top points.
/// Turning the arrow only moves it on the screen; nothing changes until you tap "North is where the
/// arrow points" (so scrolling past the dial can never set north by accident). Then it goes into
/// the house plan as "set by hand". The prediction runs again when the screen showing this closes.
struct NorthCard: View {
    @EnvironmentObject var state: AppState
    @StateObject private var compass = LiveCompass()
    /// Where the arrow has been turned to but not saved yet (planNorthDeg). nil = showing the saved one.
    @State private var draft: Double?

    var body: some View {
        let house = state.house
        GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                HStack(spacing: Theme.Space.sm) {
                    Label("Where is north?", systemImage: "location.north.line")
                        .font(.gsHeadline)
                    Spacer(minLength: Theme.Space.sm)
                    Tag(text: house.isNorthKnown ? "NORTH SET" : "NORTH NOT SET",
                        color: house.isNorthKnown ? Theme.ice : Theme.amber)
                }
                Text(statusText(house))
                    .font(.gsCaption)
                    .foregroundStyle(house.isNorthKnown ? Theme.dim : Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)

                NorthDial(house: house, northDeg: northBinding, isSaved: draft == nil && house.isNorthKnown)
                    .frame(height: 230)

                HStack(spacing: Theme.Space.sm) {
                    turnButton("15°", systemImage: "arrow.counterclockwise", delta: 15,
                               spoken: "Turn the arrow 15 degrees to the left")
                    turnButton("15°", systemImage: "arrow.clockwise", delta: -15,
                               spoken: "Turn the arrow 15 degrees to the right")
                    turnButton("90°", systemImage: "arrow.clockwise", delta: -90,
                               spoken: "Turn the arrow a quarter turn to the right")
                }

                if draft != nil || !house.isNorthKnown {
                    GlowButton(title: "North is where the arrow points", systemImage: "checkmark",
                               color: Theme.amber,
                               hint: "Saves north where the arrow points now") {
                        Haptics.success()
                        state.house.setNorthByHand(planNorthDeg: draft ?? state.house.effectivePlanNorthDeg)
                        draft = nil
                    }
                    if draft != nil {
                        Button {
                            draft = nil
                        } label: {
                            Label("Put the arrow back", systemImage: "arrow.uturn.backward")
                                .font(.gsCaption)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                        .foregroundStyle(Theme.dim)
                    }
                }

                compassHelp
            }
        }
        .onAppear { compass.start() }
        .onDisappear { compass.stop() }
    }

    /// The dial's angle is planNorthDeg: the unsaved one while turning, else the saved one.
    private var northBinding: Binding<Double> {
        Binding(
            get: { draft ?? state.house.effectivePlanNorthDeg },
            set: { draft = HouseModel.normalizedDegrees($0) })
    }

    private func statusText(_ house: HouseModel) -> String {
        let accuracy = house.northAccuracyDeg.map { " (about ±\(Int(min(999, max(0, $0)).rounded()))°)" } ?? ""
        if house.isNorthKnown {
            switch house.northSource {
            case .trueNorth, .magnetic:
                return "Measured with the compass during the scan\(accuracy). Check that the arrow points north; if it doesn't, turn it."
            default:
                return "Set by hand. Turn the arrow if it doesn't point north."
            }
        }
        if house.planNorthDeg != nil {
            return "The compass reading from the scan is too rough to trust\(accuracy). Turn the arrow to north, or use the phone's compass below. Until north is set, every prediction assumes the worst wind direction and never says \"Lower predicted CO\"."
        }
        return "North isn't set for this plan. The wind forecast gives true compass directions, so the app needs to know which way the house faces. Until north is set, every prediction assumes the worst wind direction and never says \"Lower predicted CO\"."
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
                .background(
                    RoundedRectangle(cornerRadius: Theme.Corner.control)
                        .stroke(Theme.hairline, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(spoken))
    }

    // MARK: the phone's compass

    @ViewBuilder private var compassHelp: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            Text("Or use the phone's compass")
                .font(.gsBody)
                .foregroundStyle(Theme.text)
            Text("Stand inside the house and hold the phone flat. Turn yourself until the outline above lines up with the real walls around you, with the top of the plan straight ahead of you. Then tap the button.")
                .font(.gsCaption)
                .foregroundStyle(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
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
                GlowButton(title: "Top of the plan is straight ahead", systemImage: "location.north.circle",
                           color: Theme.ice,
                           hint: "Sets north from where the top of the phone points now") {
                    Haptics.success()
                    state.house.setNorthByHand(planNorthDeg: heading)
                    draft = nil
                }
                if !compass.isTrueNorth {
                    Text("This is magnetic north, which can be up to about 20° from true north.")
                        .font(.gsFootnote)
                        .foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Waiting for the compass…")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
            }
            if compass.isAvailable && compass.canAskForLocation {
                Button {
                    compass.askForTrueNorth()
                } label: {
                    Label("Allow location for true north", systemImage: "location")
                        .font(.gsCaption)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .foregroundStyle(Theme.ice)
                .accessibilityHint(Text("Your location is only used to correct the compass. It is not stored."))
            }
        }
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
    /// Saved and trusted: the arrow is drawn in ember. Unsaved or not trusted: amber.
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
                           with: .color(Theme.hairline), lineWidth: 1)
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
                let colour = isSaved ? Theme.ember : Theme.amber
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

    private var spokenValue: String {
        let arrow = HouseModel.normalizedDegrees(-northDeg)
        return "North is \(Int(arrow.rounded()) % 360) degrees clockwise from the top of the plan"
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
                    .padding(Theme.Space.xl)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Set north")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.ember)
        .preferredColorScheme(.dark)
        .onDisappear {
            // Same as Rooms & openings: predict again with the new north, and keep a scanned plan.
            state.runPrediction()
            if !state.usingDemoHouse { ScanStore.saveHouse(state.house) }
        }
    }
}
