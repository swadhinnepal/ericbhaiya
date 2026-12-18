import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Colours, spacing, type and the small reusable pieces every screen uses.
///
/// Dark, with glowing lines: warm ember = more CO, cool ice = clean air.
///
/// The three scales below (Space, Corner and the `gs...` fonts) exist so every screen
/// looks like the same app. If you need a new size, add it here instead of typing a
/// number into a screen.
enum Theme {
    static let background = Color(red: 0.02, green: 0.02, blue: 0.035)
    static let panel = Color(red: 0.07, green: 0.07, blue: 0.09)
    static let hairline = Color.white.opacity(0.12)
    static let text = Color.white.opacity(0.92)
    /// Secondary text. 0.62 white on this background is about 6.7:1 contrast, which passes
    /// WCAG AA for body text. (It used to be 0.45, which was only about 4.4:1 - too dim.)
    static let dim = Color.white.opacity(0.62)
    /// Only for decoration (hairlines, hints you could not read and lose nothing). Never body text.
    static let faint = Color.white.opacity(0.38)

    static let ember = Color(red: 1.00, green: 0.58, blue: 0.36)     // high CO
    static let amber = Color(red: 1.00, green: 0.80, blue: 0.45)
    static let ice = Color(red: 0.62, green: 0.72, blue: 1.00)       // clean air
    static let lowCO = Color(red: 0.45, green: 0.95, blue: 0.70)     // "lower predicted CO"
    static let danger = Color(red: 1.00, green: 0.32, blue: 0.30)

    /// 0 = clean (ice blue) ... 1 = high CO (ember). Used by the flow particles and room clouds.
    static func co(_ t: Double) -> Color {
        let t = max(0, min(1, t))
        return Color(red: 0.62 + (1.00 - 0.62) * t,
                     green: 0.72 + (0.58 - 0.72) * t,
                     blue: 1.00 + (0.36 - 1.00) * t)
    }

    static func color(for level: RiskLevel) -> Color {
        switch level {
        case .higher: return danger
        case .cantTell: return amber
        case .lower: return lowCO
        }
    }

    /// An SF Symbol for each answer, so colour is never the only signal.
    static func symbol(for level: RiskLevel) -> String {
        switch level {
        case .higher: return "exclamationmark.triangle.fill"
        case .cantTell: return "questionmark.circle.fill"
        case .lower: return "arrow.down.circle.fill"
        }
    }

    /// A short version of the answer for badges. The long version is RiskLevel.rawValue.
    static func shortLabel(for level: RiskLevel) -> String {
        switch level {
        case .higher: return "HIGHER RISK"
        case .cantTell: return "CAN'T TELL"
        case .lower: return "LOWER PREDICTED CO"
        }
    }

    // MARK: - Spacing

    /// One spacing scale for the whole app: gaps between cards, padding inside them.
    enum Space {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16      // padding inside a card
        static let xl: CGFloat = 20      // padding around a screen
        static let xxl: CGFloat = 28
        /// How much room the bottom step bar needs. Screens leave this much space underneath.
        /// (The bar is about 72pt tall, so this leaves a small gap above it.)
        static let barClearance: CGFloat = 80
    }

    // MARK: - Corner radius

    enum Corner {
        static let small: CGFloat = 6
        static let control: CGFloat = 14   // buttons and chips
        static let card: CGFloat = 18
        static let bar: CGFloat = 22       // the bottom step bar
    }
}

// MARK: - Type scale
//
// These are built on Apple's text styles, so they grow when someone turns up
// Dynamic Type in Settings. Only the wordmark uses a fixed size.

extension Font {
    /// The big number or answer on a screen (Results leads with this).
    static let gsHero = Font.system(.largeTitle, design: .rounded).weight(.semibold)
    /// The title at the top of a screen.
    static let gsTitle = Font.system(.title2, design: .rounded).weight(.semibold)
    /// The title inside a card.
    static let gsHeadline = Font.system(.headline, design: .rounded)
    /// Normal reading text.
    static let gsBody = Font.system(.callout)
    /// A small note under something.
    static let gsCaption = Font.system(.caption)
    /// The smallest note. Keep these short.
    static let gsFootnote = Font.system(.caption2)
    /// Numbers and units, so digits line up.
    static let gsMono = Font.system(.footnote, design: .monospaced)
    /// The little uppercase labels and tags.
    static let gsTag = Font.system(.caption2, design: .monospaced).weight(.medium)
}

// MARK: - Haptics
//
// Small taps you can feel. Use them only for things that matter: a choice landing,
// a scan finishing, a prediction running. Never for scrolling or plain navigation.

// Each one hops onto the main thread itself (`Task { @MainActor in ... }`), because the
// feedback classes may only be used there. Doing it inside means these can be called from
// anywhere - a button, a sheet, the end of a scan - without the caller thinking about it.

#if canImport(UIKit)
enum Haptics {
    /// A choice landed (picked a mode, picked what an opening is).
    static func selection() {
        Task { @MainActor in
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    /// A light tick (dropped the generator, ran the prediction).
    static func tap() {
        Task { @MainActor in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    /// Something finished well (the scan built a plan).
    static func success() {
        Task { @MainActor in
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    /// Something went wrong (the scan found no walls).
    static func warning() {
        Task { @MainActor in
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
    }
}
#else
enum Haptics {
    static func selection() {}
    static func tap() {}
    static func success() {}
    static func warning() {}
}
#endif

// MARK: - Cards and buttons

struct GlowCard<Content: View>: View {
    var content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content
            .padding(Theme.Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.Corner.card)
                    .fill(Theme.panel.opacity(0.85))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Corner.card)
                        .stroke(Theme.hairline, lineWidth: 0.5))
            )
    }
}

/// Makes a button feel pressed: it dips a little and dims while your finger is down.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct GlowButton: View {
    let title: String
    var systemImage: String? = nil
    var color: Color = Theme.ember
    /// A one-line explanation for VoiceOver ("Runs the prediction and opens Results").
    var hint: String? = nil
    /// Greyed out and not tappable. Say why in `hint`.
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.sm) {
                if let s = systemImage { Image(systemName: s) }
                Text(title).font(.gsHeadline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 28)                       // + padding = at least 44pt to tap
            .padding(.vertical, Theme.Space.md)
            .foregroundStyle(Theme.background)
            .background(Capsule().fill(isDisabled ? Theme.faint : color))
            .shadow(color: isDisabled ? .clear : color.opacity(0.7), radius: 14)
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .disabled(isDisabled)
        .accessibilityLabel(Text(title))
        .accessibilityHint(Text(hint ?? ""))
    }
}

/// Small monospaced label, like the tags in a data visualisation.
struct Tag: View {
    let text: String
    var color: Color = Theme.dim
    var body: some View {
        Text(text)
            .font(.gsTag)
            .foregroundStyle(color)
            // Two lines and a bit of shrinking: long tags still fit when text size is turned up.
            .lineLimit(2)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, Theme.Space.sm).padding(.vertical, Theme.Space.xs)
            .overlay(RoundedRectangle(cornerRadius: Theme.Corner.small)
                .stroke(color.opacity(0.5), lineWidth: 0.5))
    }
}

/// The little uppercase heading above a group of cards.
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.gsTag)
            .foregroundStyle(Theme.dim)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The answer, as a word AND a shape AND a colour - never colour on its own,
/// because about 1 in 12 men cannot tell red from green.
struct RiskBadge: View {
    let level: RiskLevel
    /// true shows the full sentence ("Can't tell - move it farther").
    var long = false

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            Image(systemName: Theme.symbol(for: level))
            Text(long ? level.rawValue.uppercased() : Theme.shortLabel(for: level))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .font(.gsTag)
        .foregroundStyle(Theme.color(for: level))
        .padding(.horizontal, Theme.Space.sm)
        .padding(.vertical, Theme.Space.xs)
        .background(
            RoundedRectangle(cornerRadius: Theme.Corner.small)
                .fill(Theme.color(for: level).opacity(0.14))
                .overlay(RoundedRectangle(cornerRadius: Theme.Corner.small)
                    .stroke(Theme.color(for: level).opacity(0.55), lineWidth: 0.5))
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(level.rawValue))
    }
}

/// A grey box that stands in for something still being built, with a light sweeping across it.
/// Used while a 3D scene is getting ready, so the screen is never just blank.
struct SkeletonBox: View {
    var corner: CGFloat

    /// Written out by hand because the two private properties below would otherwise make
    /// Swift's own initialiser private, and other files could not build this view.
    init(corner: CGFloat = Theme.Corner.card) {
        self.corner = corner
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var slide = false

    var body: some View {
        RoundedRectangle(cornerRadius: corner)
            .fill(Theme.panel.opacity(0.7))
            .overlay(
                GeometryReader { geo in
                    LinearGradient(colors: [Color.clear, Theme.ice.opacity(0.14), Color.clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: geo.size.width * 0.5)
                        .offset(x: slide ? geo.size.width : -geo.size.width * 0.5)
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: corner))
            .overlay(RoundedRectangle(cornerRadius: corner).stroke(Theme.hairline, lineWidth: 0.5))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) {
                    slide = true
                }
            }
            .accessibilityHidden(true)
    }
}

/// What to show when there is nothing to show yet: an icon, a line saying why,
/// and (usually) one button that fixes it.
struct EmptyStateCard: View {
    var systemImage: String
    var title: String
    var message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var tint: Color = Theme.ice

    var body: some View {
        GlowCard {
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                HStack(spacing: Theme.Space.sm) {
                    Image(systemName: systemImage)
                        .font(.title3)
                        .foregroundStyle(tint)
                    Text(title).font(.gsHeadline)
                }
                Text(message)
                    .font(.gsBody)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle = actionTitle, let action = action {
                    GlowButton(title: actionTitle, color: tint, action: action)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// A thin glowing progress bar: how far through a list of things you are.
struct ProgressLine: View {
    /// 0 ... 1
    var fraction: Double
    var color: Color = Theme.ice

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule()
                    .fill(color)
                    .frame(width: geo.size.width * CGFloat(max(0, min(1, fraction))))
                    .shadow(color: color.opacity(0.6), radius: 6)
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}
