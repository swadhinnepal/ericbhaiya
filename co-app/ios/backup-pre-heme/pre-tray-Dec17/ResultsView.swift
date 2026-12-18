import SwiftUI

/// Step 3: the answer. Heme v2 layout (board frames "Results-higher / -cant-tell / -lower"):
/// the answer badge, the worst room's peak ppm as one big number, the headline in one line,
/// the 3D airflow picture edge to edge, a one-line mono legend, then room by room, then the
/// CO alarm line and a small link that opens Safety as a sheet. The flat top-down plan and
/// the lower-CO zone shading are small chips on the picture.
///
/// This is the screen people will see in the demo video, so it is built to be read from across
/// a room: one big answer at the top, the picture next, and the small print last.
struct ResultsView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.scenePhase) private var scenePhase
    @State private var showZone = true
    @State private var visual: Visual = .airflow3D
    @State private var onScreen = true
    /// False for the first moment on screen, while the 3D scene is being built. A skeleton
    /// is shown until then, so the screen is never just a blank hole.
    @State private var sceneReady = false
    /// Rooms whose reason line is unfolded (tap a room to see why).
    @State private var openRooms: Set<UUID> = []
    /// The Safety page, opened as a sheet from the small link under the CO alarm line
    /// (Safety is no longer a tab in the bottom bar).
    @State private var showSafety = false

    /// Which picture to show: the 3D airflow (the default), or the flat top-down plan.
    enum Visual: Hashable { case airflow3D, plan }

    var body: some View {
        Group {
            if let p = state.prediction {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Space.lg) {
                        answer(p)
                            .padding(.horizontal, Theme.Space.xl)

                        // the picture, edge to edge
                        picture

                        VStack(alignment: .leading, spacing: Theme.Space.lg) {
                            if visual == .airflow3D {
                                MonoCaption("ORANGE EXHAUST · WHITE AIR · 20 FT RINGS")
                                    .accessibilityLabel(Text("Orange lines are the generator's exhaust. White lines are outdoor air. Dashed amber rings are 20 feet from every opening that leads outside, the CPSC minimum."))
                            }

                            VStack(spacing: 0) {
                                ForEach(p.rooms) { r in roomRow(r) }
                            }

                            HStack(spacing: Theme.Space.sm) {
                                Image(systemName: "checkmark.shield")
                                    .foregroundStyle(Theme.text)
                                Text("Always run a battery CO alarm.")
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .font(.gsCaption)
                            .foregroundStyle(Theme.dim)
                            .accessibilityElement(children: .combine)

                            QuietLink(title: "How Heme stays cautious",
                                      hint: "Opens the safety rules Heme follows") {
                                showSafety = true
                            }
                            .padding(.leading, -Theme.Space.md)    // line the text up with the column
                        }
                        .padding(.horizontal, Theme.Space.xl)
                    }
                    .padding(.top, Theme.Space.xl)
                    .padding(.bottom, Theme.Space.xl)
                }
            } else {
                emptyState
            }
        }
        .background(alignment: .top) {
            TopGlow().ignoresSafeArea()
        }
        .onAppear {
            onScreen = true
            if state.prediction == nil { state.runPrediction() }
            // Give the scene a moment to build, then fade it in. Nothing cancels this timer,
            // so the skeleton can never get stuck on screen.
            if !sceneReady {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    withAnimation(.easeOut(duration: 0.3)) { sceneReady = true }
                }
            }
        }
        .onDisappear { onScreen = false }
        .sheet(isPresented: $showSafety) {
            SafetyView()
                .environmentObject(state)
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.background)
                .preferredColorScheme(.dark)
        }
    }

    /// Only draw the 3D scene while this screen is really in front of the user.
    private var isActive: Bool {
        onScreen && scenePhase == .active
    }

    // MARK: nothing yet

    /// Board frame "Results-empty": a pin, "No prediction yet", one caption, one action.
    private var emptyState: some View {
        VStack(spacing: Theme.Space.md) {
            Spacer(minLength: 0)
            VStack(spacing: Theme.Space.sm + 2) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(Theme.text)
                    .shadow(color: Color.white.opacity(0.5), radius: 10)
                    .accessibilityHidden(true)
                Text("No prediction yet")
                    .font(.custom(HemeFonts.light, size: 28, relativeTo: .title))
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                MonoCaption("PLACE THE GENERATOR FIRST")
                    .multilineTextAlignment(.center)
            }
            Spacer().frame(height: Theme.Space.xl)
            GlowButton(title: "Go to Place",
                       hint: "Put the generator where you would really run it") {
                state.step = .place
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, Theme.Space.xl)
    }

    // MARK: the big answer

    /// The badge, the worst room's peak as one big number, and the headline.
    private func answer(_ p: Prediction) -> some View {
        let worst = p.rooms.first
        return VStack(alignment: .leading, spacing: Theme.Space.sm) {
            if p.isPlaceholder {
                Tag(text: "PLACEHOLDER MODEL · NOT REAL PREDICTIONS YET", color: Theme.amber)
            }

            RiskBadge(level: p.overall)
                .shadow(color: Theme.color(for: p.overall).opacity(0.6), radius: 8)

            if let worst = worst, worst.peakPPM >= 1 {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm + 2) {
                    Text("\(Int(worst.peakPPM))")
                        .font(.gsHero)
                        .foregroundStyle(Theme.color(for: worst.level))
                        .shadow(color: Theme.color(for: worst.level).opacity(0.6), radius: 7)
                        .lineLimit(1)
                    MonoCaption("PPM PEAK · \(worst.name)")
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Highest room: \(worst.name), \(Int(worst.peakPPM)) parts per million at its peak"))
            }

            Text(p.headline)
                .font(.gsLead)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: the picture

    private var picture: some View {
        ZStack(alignment: .topTrailing) {
            pictureBody
            pictureChips
                .padding(.horizontal, Theme.Space.md)
        }
        .frame(height: visual == .airflow3D ? 440 : 360)
    }

    @ViewBuilder private var pictureBody: some View {
        ZStack {
            if sceneReady {
                Group {
                    if visual == .airflow3D {
                        Airflow3DView(showZone: showZone, isActive: isActive)
                    } else {
                        HousePlanView(showFlow: true, showZone: showZone, editable: true, tilt: 28)
                            .padding(.horizontal, Theme.Space.sm)
                    }
                }
                .transition(.opacity)
            } else {
                buildingPlaceholder
                    .transition(.opacity)
            }
        }
    }

    /// PLAN / 3D, and the lower-CO zone shading, as small chips on top of the picture.
    private var pictureChips: some View {
        HStack(spacing: Theme.Space.xs) {
            ResultsChip(title: "ZONE",
                        isOn: showZone,
                        label: "Shade the lower-CO zone",
                        hint: "Shades the parts of the yard with the lowest predicted CO") {
                showZone.toggle()
            }
            ResultsChip(title: visual == .airflow3D ? "PLAN" : "3D",
                        isOn: false,
                        label: visual == .airflow3D ? "Switch to the flat plan" : "Switch to the 3D airflow",
                        hint: "") {
                visual = (visual == .airflow3D) ? .plan : .airflow3D
            }
        }
    }

    /// The grey stand-in shown while the airflow scene is being built.
    private var buildingPlaceholder: some View {
        SkeletonBox(corner: 0)
            .overlay(
                VStack(spacing: Theme.Space.sm) {
                    ProgressView().tint(Theme.ice)
                    MonoCaption("WORKING OUT TONIGHT'S AIRFLOW…")
                }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Working out tonight's airflow"))
    }

    // MARK: one room

    /// A dot, the room's name and its ppm, with a hairline above. Tap to see the reason.
    private func roomRow(_ r: RoomResult) -> some View {
        let colour = Theme.color(for: r.level)
        let isOpen = openRooms.contains(r.id)
        return Button {
            guard !r.reason.isEmpty else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                toggleRoom(r.id)
            }
        } label: {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                HStack(spacing: Theme.Space.md) {
                    Circle()
                        .fill(colour)
                        .frame(width: 7, height: 7)
                        .shadow(color: colour, radius: 4)
                    Text(r.name)
                        .font(.gsBody)
                        .foregroundStyle(Theme.text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Theme.Space.sm)
                    if r.isBedroom {
                        Image(systemName: "bed.double")
                            .font(.footnote)
                            .foregroundStyle(Theme.faint)
                    }
                    Text("\(Int(r.peakPPM)) ppm")
                        .font(.gsMono)
                        .foregroundStyle(colour)
                }
                if isOpen {
                    Text(r.reason)
                        .font(.gsCaption)
                        .foregroundStyle(Theme.dim)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 7 + Theme.Space.md)
                }
            }
            .padding(.vertical, Theme.Space.sm)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .overlay(alignment: .top) { Hairline() }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        // VoiceOver reads the whole room as one sentence instead of five scraps.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(roomSentence(r)))
    }

    /// Unfolds or folds a room's reason line.
    private func toggleRoom(_ id: UUID) {
        if openRooms.contains(id) {
            openRooms.remove(id)
        } else {
            openRooms.insert(id)
        }
    }

    /// The whole room result as one sentence, for VoiceOver.
    private func roomSentence(_ r: RoomResult) -> String {
        var parts = [r.name]
        if r.isBedroom { parts.append("bedroom") }
        parts.append(r.level.rawValue)
        parts.append("\(Int(r.peakPPM)) parts per million at its peak")
        if !r.reason.isEmpty { parts.append(r.reason) }
        return parts.joined(separator: ". ")
    }
}

/// A small chip on top of the Results picture (ZONE / PLAN / 3D). At least 44 pt tall to tap.
private struct ResultsChip: View {
    let title: String
    let isOn: Bool
    let label: String
    let hint: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.gsTag)
                .tracking(1)
                .foregroundStyle(isOn ? Theme.text : Theme.caption)
                .padding(.horizontal, Theme.Space.md)
                .padding(.vertical, 6)
                .background(Capsule().fill(isOn ? Color.white.opacity(0.12) : Color.black.opacity(0.35)))
                .overlay(Capsule().stroke(Color.white.opacity(isOn ? 0.35 : 0.14), lineWidth: 0.5))
                .shadow(color: isOn ? Color.white.opacity(0.3) : Color.clear, radius: 5)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(label))
        .accessibilityHint(Text(hint))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
