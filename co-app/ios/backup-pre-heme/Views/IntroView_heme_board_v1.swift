import SwiftUI

/// The launch animation (the board's "Main" frame): eric's white ring logo, the "heme" wordmark,
/// and fifteen white streamlines flowing out from behind the ring, with bright pulses running
/// along them. Then it hands over to the Home screen.
///
/// How it is built, and why:
///   - Everything you see is worked out from ONE number: `t`, the seconds since the view appeared.
///     TimelineView gives us a new `t` every frame, so there are no animation callbacks that could
///     go missing and leave the intro half-finished.
///   - Two timers call `finish()`: a `.task` at 2.5 s and a plain timer at 3.1 s that cannot be
///     cancelled. `finish()` only ever runs once, so the app always reaches Home. (RootView also
///     takes the intro away after 4 s, whatever happens here.)
///   - Tapping anywhere skips straight to Home.
///   - If someone has "Reduce Motion" turned on, nothing moves: the finished picture fades in
///     quietly and the pulses stand still.
///
/// The streamlines are the board's, line for line: shades of white from #F6F6FE at the top to
/// #8C8C94 at the bottom, never fainter than 0.6, so none of them sinks into the black.
struct IntroView: View {
    /// Called when the intro is over (or skipped). RootView uses it to show the Home screen.
    var onFinish: () -> Void

    /// Written out by hand instead of letting Swift make one: the properties below are
    /// private, and Swift's own initialiser would then be private too, so RootView
    /// (another file) could not build this view.
    init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// When the intro appeared. Every frame is drawn from "now minus this".
    @State private var start = Date()
    /// Set the moment we hand over, so we can never hand over twice.
    @State private var done = false
    /// Drives the quiet fade used when Reduce Motion is on.
    @State private var fadedIn = false

    /// How long the whole thing lasts, in seconds.
    private var total: Double { reduceMotion ? 1.1 : 2.5 }

    var body: some View {
        ZStack {
            // The launch screen is plain black and Theme.background is almost black, so the
            // first frame of the intro looks the same as the launch screen: no white flash.
            // (The black underneath is belt and braces, in case the colour above ever changes.)
            Color.black
            Theme.background
            TopGlow()
            // The board's soft glow behind the ring (centred a little above the middle, 7 % white).
            GeometryReader { geo in
                RadialGradient(colors: [Color.white.opacity(0.07), Color.clear],
                               center: UnitPoint(x: 0.5, y: 0.46),
                               startRadius: 0,
                               endRadius: max(geo.size.width, 1) * 0.6)
            }
            .accessibilityHidden(true)

            if reduceMotion {
                quietIntro
            } else {
                movingIntro
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .onAppear {
            start = Date()
            withAnimation(.easeOut(duration: 0.45)) { fadedIn = true }
            // Belt and braces: a second timer that nothing can cancel (the `.task` below is
            // cancelled if this view goes away). Even if everything else fails, the app
            // still moves on to the Home screen.
            let wait = UInt64((total + 0.6) * 1_000_000_000)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: wait)
                finish()
            }
        }
        .task {
            try? await Task.sleep(nanoseconds: UInt64(total * 1_000_000_000))
            await MainActor.run { finish() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Heme. Where your generator's carbon monoxide goes."))
        .accessibilityHint(Text("Double tap to skip the opening animation"))
        .accessibilityAddTraits(.isButton)
    }

    /// Hands over to the Home screen. Safe to call as often as you like: only the first call counts.
    private func finish() {
        guard !done else { return }
        done = true
        onFinish()
    }

    // MARK: - The moving version

    private var movingIntro: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSince(start)

            ZStack {
                Canvas { context, size in
                    IntroView.drawStreamlines(in: &context, size: size, t: t, still: false)
                }

                logoBlock(t: t)
            }
            // the whole thing dissolves at the end, which is the hand-over to Home
            .opacity(1 - IntroView.ramp(t, total - 0.35, total))
        }
    }

    /// The ring, the wordmark and the line under it: they fade up while the lines flow out.
    private func logoBlock(t: Double) -> some View {
        let ringIn = IntroView.ease(IntroView.ramp(t, 0.15, 0.95))
        let wordIn = IntroView.ease(IntroView.ramp(t, 0.65, 1.35))
        let captionIn = IntroView.ease(IntroView.ramp(t, 0.9, 1.6))
        return IntroLogoBlock(ringOpacity: ringIn,
                              ringScale: 0.94 + 0.06 * ringIn,
                              wordOpacity: wordIn,
                              captionOpacity: captionIn)
    }

    // MARK: - The quiet version (Reduce Motion)

    private var quietIntro: some View {
        ZStack {
            Canvas { context, size in
                IntroView.drawStreamlines(in: &context, size: size, t: 1.6, still: true)
            }
            IntroLogoBlock(ringOpacity: 1, ringScale: 1, wordOpacity: 1, captionOpacity: 1)
        }
        .opacity(fadedIn ? 1 : 0)
    }

    // MARK: - The streamlines (the board's launch drawing, 440 x 956 pt)

    /// The board's box the lines were drawn in.
    private static let refWidth: Double = 440
    private static let refHeight: Double = 956
    private static let lineCount = 15

    /// Draws the fifteen lines. Each one is a gentle wave 215 pt long; the top one starts at
    /// the ring's right side and each line below starts a little further left.
    /// `t` drives the draw-on and the pulses; `still` draws every line whole.
    static func drawStreamlines(in context: inout GraphicsContext, size: CGSize, t: Double, still: Bool) {
        let w = Double(size.width)
        let h = Double(size.height)
        guard w > 1, h > 1 else { return }

        // Fit the board's box, centred.
        let s = min(w / refWidth, h / refHeight)
        context.translateBy(x: CGFloat((w - refWidth * s) / 2), y: CGFloat((h - refHeight * s) / 2))
        context.scaleBy(x: CGFloat(s), y: CGFloat(s))

        var lines: [Path] = []
        var colours: [Color] = []
        var opacities: [Double] = []
        var heads: [CGPoint] = []
        var reveals: [Double] = []

        for i in 0..<lineCount {
            let f = Double(i)
            // each line is drawn on from its left end, one just after another
            let delay = 0.04 * f
            let reveal = still ? 1.0 : IntroView.ease(IntroView.ramp(t, delay, delay + 0.9))
            reveals.append(reveal)

            let startX = 214.5 - 4.75 * f - 0.165 * f * f
            let centreY = 229.8 + 35.5 * f
            let phase = 0.04 + 0.43 * f
            let endX = startX + 214.9 * max(0.001, reveal)

            var path = Path()
            var x = startX
            path.move(to: CGPoint(x: x, y: centreY + 10.5 * sin(0.0124 * x + phase)))
            while x < endX {
                x = min(x + 7, endX)
                path.addLine(to: CGPoint(x: x, y: centreY + 10.5 * sin(0.0124 * x + phase)))
            }
            lines.append(path)
            heads.append(CGPoint(x: x, y: centreY + 10.5 * sin(0.0124 * x + phase)))

            // #F6F6FE at the top to #8C8C94 at the bottom; opacity 0.70 down to 0.61
            let k = f / Double(lineCount - 1)
            colours.append(Color(red: 0.965 + (0.549 - 0.965) * k,
                                 green: 0.965 + (0.549 - 0.965) * k,
                                 blue: 0.996 + (0.580 - 0.996) * k))
            opacities.append(0.70 - 0.09 * k)
        }

        // Pulses: a 22 pt bright dash every 140 pt, travelling 140 pt every 2.4 s,
        // each line a little behind the one above it.
        let period = 140.0
        let speed = period / 2.4
        let base = StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
        var pulses: [StrokeStyle] = []
        for i in 0..<lineCount {
            let travel = (t + 0.29 * Double(i)) * speed
            let dashPhase = period - travel.truncatingRemainder(dividingBy: period)
            pulses.append(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round,
                                      dash: [22, 118], dashPhase: CGFloat(dashPhase)))
        }

        // The board's glow (a blur of 5 under the sharp lines), then the sharp lines on top.
        for pass in 0..<2 {
            var ctx = context
            if pass == 0 {
                ctx.addFilter(.blur(radius: 5))
            }
            ctx.drawLayer { layer in
                for i in 0..<lineCount where reveals[i] > 0.001 {
                    layer.stroke(lines[i], with: .color(colours[i].opacity(opacities[i])), style: base)
                    let dot = CGRect(x: heads[i].x - 2, y: heads[i].y - 2, width: 4, height: 4)
                    layer.fill(Path(ellipseIn: dot), with: .color(colours[i].opacity(0.75)))
                    layer.stroke(lines[i], with: .color(Color.white.opacity(0.85 * reveals[i])), style: pulses[i])
                }
            }
        }
    }

    // MARK: - Small maths helpers

    /// 0 before `from`, 1 after `to`, and a straight line in between.
    static func ramp(_ t: Double, _ from: Double, _ to: Double) -> Double {
        guard to > from else { return t >= to ? 1 : 0 }
        return max(0, min(1, (t - from) / (to - from)))
    }

    /// Starts fast and slows down, which looks less mechanical than a straight line.
    static func ease(_ x: Double) -> Double {
        let x = max(0, min(1, x))
        return 1 - pow(1 - x, 3)
    }
}

/// The middle of the launch screen: the ring (300 wide on the board), "heme" and the line under it.
private struct IntroLogoBlock: View {
    var ringOpacity: Double
    var ringScale: Double
    var wordOpacity: Double
    var captionOpacity: Double

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 10) {
                HemeLogo(width: min(300, max(geo.size.width, 1) * 0.72))
                    .shadow(color: Color.white.opacity(0.12), radius: 16)
                    .opacity(ringOpacity)
                    .scaleEffect(CGFloat(ringScale))

                Text("heme")
                    .font(.custom(HemeFonts.light, size: 56))
                    .tracking(10)
                    .foregroundStyle(Theme.text)
                    .shadow(color: Color.white.opacity(0.35), radius: 9)
                    .padding(.top, 6)
                    .opacity(wordOpacity)

                Text("WHERE YOUR GENERATOR'S CO GOES")
                    .font(.gsTag)
                    .tracking(1.5)
                    .foregroundStyle(Theme.dim)
                    .multilineTextAlignment(.center)
                    .opacity(captionOpacity)
            }
            .padding(.horizontal, Theme.Space.xl)
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

// MARK: - The old GenSpot mark (no longer shown; kept so nothing that refers to it breaks)

/// The house outline: floor, left wall, roof, right wall. Drawn as one line so `trim` can
/// draw it on from one end to the other.
struct HouseGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let w = Double(rect.width), h = Double(rect.height)
        func p(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: Double(rect.minX) + x * w, y: Double(rect.minY) + y * h)
        }
        var path = Path()
        path.move(to: p(0.08, 0.92))        // bottom left
        path.addLine(to: p(0.08, 0.50))     // up the left wall
        path.addLine(to: p(0.34, 0.16))     // up to the ridge
        path.addLine(to: p(0.60, 0.50))     // down to the right eave
        path.addLine(to: p(0.60, 0.92))     // down the right wall
        path.addLine(to: p(0.08, 0.92))     // back along the floor
        return path
    }
}

/// Three curls of exhaust drifting up and away from the house.
struct PlumeGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let w = Double(rect.width), h = Double(rect.height)
        func p(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: Double(rect.minX) + x * w, y: Double(rect.minY) + y * h)
        }
        var path = Path()
        // lowest curl
        path.move(to: p(0.66, 0.86))
        path.addQuadCurve(to: p(0.98, 0.70), control: p(0.84, 0.92))
        // middle curl
        path.move(to: p(0.68, 0.64))
        path.addQuadCurve(to: p(1.00, 0.46), control: p(0.86, 0.70))
        // top curl
        path.move(to: p(0.70, 0.42))
        path.addQuadCurve(to: p(0.96, 0.24), control: p(0.86, 0.46))
        return path
    }
}
