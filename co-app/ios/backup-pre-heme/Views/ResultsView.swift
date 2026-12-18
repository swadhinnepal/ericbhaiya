import SwiftUI

/// Step 3: the answer. The headline, then the 3D airflow picture full width, then the legend,
/// then room by room with the reason why. The flat top-down plan is still here as an option.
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

    /// Which picture to show: the 3D airflow (the default), or the flat top-down plan.
    enum Visual: Hashable { case airflow3D, plan }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                if let p = state.prediction {
                    VStack(alignment: .leading, spacing: Theme.Space.md) {
                        if p.isPlaceholder {
                            Tag(text: "PLACEHOLDER MODEL · NOT REAL PREDICTIONS YET", color: Theme.amber)
                        }
                        headline(p)
                    }
                    .padding(.horizontal, Theme.Space.xl)

                    // the picture, edge to edge
                    picture
                        .padding(.horizontal, Theme.Space.sm)

                    VStack(alignment: .leading, spacing: Theme.Space.md) {
                        viewControls

                        if visual == .airflow3D { cfdLegend }
                        legend

                        SectionLabel("ROOM BY ROOM")
                        ForEach(p.rooms) { r in roomRow(r) }

                        GlowCard {
                            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                                Text("Always").font(.gsHeadline)
                                ForEach(SafetyRules.alwaysSay, id: \.self) { s in
                                    Label(s, systemImage: "checkmark.shield")
                                        .font(.gsCaption)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Space.xl)
                } else {
                    // Nothing to show yet: say so, and give the one button that fixes it.
                    EmptyStateCard(systemImage: "mappin.and.ellipse",
                                   title: "No prediction yet",
                                   message: "Put the generator where you would really run it, then GenSpot works out where its CO would go tonight.",
                                   actionTitle: "Go to Place",
                                   action: { state.step = .place },
                                   tint: Theme.ember)
                        .padding(.horizontal, Theme.Space.xl)
                }
            }
            .padding(.vertical, Theme.Space.xl)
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
    }

    /// Only draw the 3D scene while this screen is really in front of the user.
    private var isActive: Bool {
        onScreen && scenePhase == .active
    }

    // MARK: the picture

    @ViewBuilder private var picture: some View {
        ZStack {
            if sceneReady {
                Group {
                    if visual == .airflow3D {
                        Airflow3DView(showZone: showZone, isActive: isActive)
                    } else {
                        HousePlanView(showFlow: true, showZone: showZone, editable: true, tilt: 28)
                    }
                }
                .transition(.opacity)
            } else {
                buildingPlaceholder
                    .transition(.opacity)
            }
        }
        .frame(height: visual == .airflow3D ? 440 : 360)
    }

    /// The grey stand-in shown while the airflow scene is being built.
    private var buildingPlaceholder: some View {
        SkeletonBox()
            .overlay(
                VStack(spacing: Theme.Space.sm) {
                    ProgressView().tint(Theme.ice)
                    Text("Working out tonight's airflow…")
                        .font(.gsCaption)
                        .foregroundStyle(Theme.dim)
                }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Working out tonight's airflow"))
    }

    /// What picture to show, and whether to shade the lower-CO zone.
    private var viewControls: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            Picker("Picture", selection: $visual) {
                Text("3D airflow").tag(Visual.airflow3D)
                Text("Flat plan").tag(Visual.plan)
            }
            .pickerStyle(.segmented)
            .accessibilityLabel(Text("Picture style"))

            Toggle(isOn: $showZone) {
                Text("Shade the lower-CO zone")
                    .font(.gsCaption)
            }
            .tint(Theme.lowCO)
            .accessibilityHint(Text("Shades the parts of the yard with the lowest predicted CO"))
        }
    }

    // MARK: the big answer

    private func headline(_ p: Prediction) -> some View {
        let hasOpening = p.nearestOpeningMeters < HouseModel.noOpeningDistance
        let feet = Int((min(p.nearestOpeningMeters, HouseModel.noOpeningDistance) / 0.3048).rounded())
        let distanceText = hasOpening ? "\(feet) FT TO NEAREST OPENING" : "NO OPENING MARKED AS LEADING OUTSIDE"
        let distanceSpoken = hasOpening
            ? "\(feet) feet to the nearest opening that leads outside."
            : "No opening is marked as leading outside."
        let worst = p.rooms.first
        return GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                RiskBadge(level: p.overall, long: true)
                    .shadow(color: Theme.color(for: p.overall).opacity(0.6), radius: 8)

                Text(p.headline)
                    .font(.gsTitle)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)

                if let worst = worst, worst.peakPPM >= 1 {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm) {
                        Text("\(Int(worst.peakPPM))")
                            .font(.gsHero)
                            .foregroundStyle(Theme.color(for: worst.level))
                            .shadow(color: Theme.color(for: worst.level).opacity(0.7), radius: 10)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("ppm peak").font(.gsMono).foregroundStyle(Theme.dim)
                            Text(worst.name).font(.gsCaption).foregroundStyle(Theme.dim)
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Highest room: \(worst.name), \(Int(worst.peakPPM)) parts per million at its peak"))
                }

                // The facts behind the answer. They scroll sideways so they never get
                // squashed when someone uses big text.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Space.sm) {
                        Tag(text: distanceText,
                            color: !hasOpening ? Theme.amber
                                : (p.nearestOpeningMeters < SafetyRules.cpscFloorMeters ? Theme.danger : Theme.ice))
                        Tag(text: "20 FT CPSC MINIMUM", color: Theme.amber)
                        Tag(text: "WIND \(String(format: "%.1f", state.weather.windSpeed)) M/S FROM \(state.weather.windFromCompass)",
                            color: Theme.ice)
                    }
                    .padding(.vertical, 1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(distanceSpoken) The CPSC minimum is 20 feet. Wind \(String(format: "%.1f", state.weather.windSpeed)) meters per second from \(state.weather.windFromCompass)."))
            }
        }
    }

    // MARK: legends

    /// Colour bar for the 3D view (blue = lower CO ... red = higher CO) and what the lines mean.
    private var cfdLegend: some View {
        GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                SectionLabel("WHAT YOU ARE LOOKING AT")
                HStack(spacing: Theme.Space.sm) {
                    Text("Lower CO").font(.gsTag).foregroundStyle(Theme.dim)
                    Capsule()
                        .fill(LinearGradient(gradient: CFDPalette.gradient, startPoint: .leading, endPoint: .trailing))
                        .frame(height: 8)
                        .shadow(color: Theme.ember.opacity(0.4), radius: 4)
                    Text("Higher CO").font(.gsTag).foregroundStyle(Theme.dim)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Colour bar: blue is lower CO, red is higher CO"))

                legendLine(Theme.ember, "Orange lines: the generator's exhaust.")
                legendLine(Theme.ice, "Blue lines: outdoor air coming in from upwind.")
                legendLine(Color(red: 0.74, green: 0.62, blue: 1.00),
                           "Violet arrows: archways and hallways, where air moves between rooms.")
                legendLine(Theme.amber, "Dashed amber rings: 20 ft (6.1 m) from every opening that leads outside, the CPSC minimum distance.")

                Text("An arrow pointing INTO a window or door means outdoor air comes in there tonight, coloured by how much CO it carries. An arrow pointing OUT means indoor air leaves there.")
                    .font(.gsFootnote)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func legendLine(_ colour: Color, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.sm) {
            Circle()
                .fill(colour)
                .frame(width: 8, height: 8)
                .shadow(color: colour.opacity(0.8), radius: 4)
                .padding(.top, 5)
            Text(text)
                .font(.gsCaption)
                .foregroundStyle(Theme.text.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    /// The three answers GenSpot can give. Each one is a word and a shape, not just a colour.
    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.sm) {
                RiskBadge(level: .higher)
                RiskBadge(level: .cantTell)
                RiskBadge(level: .lower)
            }
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                RiskBadge(level: .higher)
                RiskBadge(level: .cantTell)
                RiskBadge(level: .lower)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("The three answers GenSpot can give"))
    }

    // MARK: one room

    private func roomRow(_ r: RoomResult) -> some View {
        GlowCard {
            HStack(alignment: .top, spacing: Theme.Space.md) {
                Image(systemName: Theme.symbol(for: r.level))
                    .font(.footnote)
                    .foregroundStyle(Theme.color(for: r.level))
                    .shadow(color: Theme.color(for: r.level).opacity(0.8), radius: 6)
                    .padding(.top, 3)
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(r.name).font(.gsHeadline)
                        if r.isBedroom { Tag(text: "BEDROOM", color: Theme.ice) }
                        Spacer(minLength: Theme.Space.sm)
                        Text("\(Int(r.peakPPM)) ppm")
                            .font(.gsMono)
                            .foregroundStyle(Theme.color(for: r.level))
                    }
                    Text(r.level.rawValue)
                        .font(.gsCaption)
                        .foregroundStyle(Theme.color(for: r.level))
                    if !r.reason.isEmpty {
                        Text(r.reason)
                            .font(.gsCaption)
                            .foregroundStyle(Theme.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        // VoiceOver reads the whole room as one sentence instead of five scraps.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(roomSentence(r)))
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
