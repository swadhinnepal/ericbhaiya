import SwiftUI

/// The launch animation: glowing streamlines sweep in, gather in the middle, and turn into the
/// Heme ring logo and wordmark. Then it hands over to the Home screen.
///
/// This is the original GenSpot launch motion, kept as it was (eric asked for it back), with
/// the Heme look: the lines are shades of white, from #F6F6FE (Theme.airWhite) at the top to
/// #8C8C94 (Theme.airGrey) at the bottom, and never fainter than 0.6 so none of them sinks into
/// the black. The house-and-plume mark became eric's ring logo.
///
/// How it is built, and why:
///   - Everything you see is worked out from ONE number: `t`, the seconds since the view appeared.
///     TimelineView gives us a new `t` every frame, so there are no animation callbacks that could
///     go missing and leave the intro half-finished.
///   - Two timers call `finish()`: a `.task` at 2.5 s and a plain timer at 3.1 s that cannot be
///     cancelled. `finish()` only ever runs once, so the app always reaches Home.
///   - Tapping anywhere skips straight to Home.
///   - If someone has "Reduce Motion" turned on, there is no sweep at all: just a quiet fade.
///
/// No video, no image files, no outside code: this is all SwiftUI shapes and Canvas drawing.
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

            if reduceMotion {
                quietIntro
            } else {
                movingIntro
            }

            // One dim CO alarm line near the bottom, faded in with the rest. It sits well below
            // the logo and the lines (this ZStack ignores the safe area, so the padding clears
            // the home indicator).
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                AlarmReminder()
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.bottom, 48)
            }
            .opacity(fadedIn ? 1 : 0)
            .allowsHitTesting(false)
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
        // The CO alarm line is on screen too, so VoiceOver reads it as part of this one element.
        .accessibilityLabel(Text("Heme. Where your generator's carbon monoxide goes. \(SafetyRules.alarmReminder)"))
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
                    drawStreamlines(in: &context, size: size, t: t)
                }
                .blur(radius: 0.4)

                wordmark(t: t)
            }
            // the whole thing dissolves at the end, which is the hand-over to Home
            .opacity(1 - IntroView.ramp(t, total - 0.35, total))
        }
    }

    /// The ring logo and the wordmark: they fade up once the lines have gathered.
    /// (Same timing as the old house mark: the ring comes first, then the word.)
    private func wordmark(t: Double) -> some View {
        let markIn = IntroView.ease(IntroView.ramp(t, 0.95, 1.75))
        let wordIn = IntroView.ease(IntroView.ramp(t, 1.15, 1.95))
        return VStack(spacing: Theme.Space.md) {
            HemeLogo(width: 150)
                .opacity(markIn)
                .scaleEffect(CGFloat(0.86 + 0.14 * markIn))

            Text("heme")
                .font(.custom(HemeFonts.light, size: 46, relativeTo: .largeTitle))
                .tracking(6)
                .foregroundStyle(Theme.text)
                .shadow(color: Color.white.opacity(0.55), radius: 14)
                .opacity(wordIn)

            Text("WHERE YOUR GENERATOR'S CO GOES")
                .font(.gsTag)
                .tracking(1.5)
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
                .opacity(wordIn)
        }
        .scaleEffect(CGFloat(0.95 + 0.05 * wordIn))
        .padding(.horizontal, Theme.Space.xl)
    }

    /// Draws the glowing lines. Each one sweeps in from the left, then slides toward the middle.
    private func drawStreamlines(in context: inout GraphicsContext, size: CGSize, t: Double) {
        context.blendMode = .plusLighter
        let w = Double(size.width)
        let h = Double(size.height)
        guard w > 1, h > 1 else { return }
        let middle = h / 2
        let count = 15

        // 0 = spread out across the screen, 1 = gathered in the middle
        let gather = IntroView.ease(IntroView.ramp(t, 0.95, 1.85))

        for i in 0..<count {
            let f = Double(i) / Double(count - 1)          // 0 at the top ... 1 at the bottom
            let delay = 0.08 + f * 0.20
            let sweep = IntroView.ease(IntroView.ramp(t, delay, delay + 1.0))
            if sweep <= 0.001 { continue }

            // where this line sits, pulled toward the middle as it gathers
            let restY = h * (0.10 + 0.80 * f)
            let y = restY + (middle - restY) * gather
            let wobble = 16.0 * (1 - gather)
            let phase = f * 6.0

            // the bright end of the line, and how long its tail is
            let headX = -40 + (w + 80) * sweep
            let tail = 170.0 * (1 - 0.6 * gather)
            let startX = max(-60, headX - tail)

            var path = Path()
            var x = startX
            path.move(to: CGPoint(x: x, y: y + sin(x / 80 + phase) * wobble))
            while x < headX {
                x = min(x + 14, headX)
                path.addLine(to: CGPoint(x: x, y: y + sin(x / 80 + phase) * wobble))
            }

            // shades of white: #F6F6FE at the top down to grey #8C8C94 at the bottom
            let colour = IntroView.lineColour(f)
            // never fainter than 0.6, so no line sinks into the black
            let fade = 0.6 + 0.4 * sweep
            var glow = context
            glow.addFilter(.shadow(color: colour.opacity(0.75), radius: CGFloat(7 + 5 * gather)))
            glow.stroke(path,
                        with: .color(colour.opacity(fade)),
                        style: StrokeStyle(lineWidth: CGFloat(1.4 + 1.2 * gather),
                                           lineCap: .round, lineJoin: .round))

            // a small bright head on the front of the line
            let headY = y + sin(headX / 80 + phase) * wobble
            let dot = CGRect(x: headX - 2, y: headY - 2, width: 4, height: 4)
            glow.fill(Path(ellipseIn: dot), with: .color(colour))
        }
    }

    // MARK: - The quiet version (Reduce Motion)

    private var quietIntro: some View {
        VStack(spacing: Theme.Space.md) {
            HemeLogo(width: 150)
            Text("heme")
                .font(.custom(HemeFonts.light, size: 46, relativeTo: .largeTitle))
                .tracking(6)
                .foregroundStyle(Theme.text)
                .shadow(color: Color.white.opacity(0.55), radius: 14)
            Text("WHERE YOUR GENERATOR'S CO GOES")
                .font(.gsTag)
                .tracking(1.5)
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, Theme.Space.xl)
        .opacity(fadedIn ? 1 : 0)
    }

    // MARK: - Small maths helpers

    /// The colour of line `f` (0 = top, 1 = bottom): #F6F6FE fading to #8C8C94.
    static func lineColour(_ f: Double) -> Color {
        let k = max(0, min(1, f))
        // #F6F6FE = (246, 246, 254), #8C8C94 = (140, 140, 148)
        let r = (246.0 + (140.0 - 246.0) * k) / 255.0
        let g = r
        let b = (254.0 + (148.0 - 254.0) * k) / 255.0
        return Color(red: r, green: g, blue: b)
    }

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
