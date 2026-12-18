import SwiftUI
#if canImport(UIKit)
import UIKit
import CoreText     // CTFontManagerRegisterFontsForURL (HemeFonts.register)
#endif

/// Colours, spacing, type and the small reusable pieces every screen uses.
///
/// Heme v2 (Dec 16 2026, eric's approved board "Heme v2 minimal"):
/// an open black layout with no boxed cards, thin hairlines between sections, cool white
/// accents (ICE #DCDFE8), Outfit headings, and unboxed glowing text buttons with an arrow.
/// The exhaust stays orange (ember). The risk colours (red / amber / green) and the amber
/// 20 ft rings are kept on purpose: they carry meaning.
///
/// The scales below (Space, Corner and the `gs...` fonts) exist so every screen looks like
/// the same app. If you need a new size, add it here instead of typing a number into a screen.
enum Theme {
    /// #030305, the board's background.
    static let background = Color(red: 0.012, green: 0.012, blue: 0.020)
    /// Only for the few surfaces that must sit on top of something (sheets, the step bar).
    static let panel = Color(red: 0.047, green: 0.047, blue: 0.063)
    /// Lines between sections (the board's .5 pt white at 10 %).
    static let hairline = Color.white.opacity(0.10)
    /// Primary text, #F4F4F8.
    static let text = Color(red: 0.957, green: 0.957, blue: 0.973)
    /// Secondary text. 0.62 white on this background is about 7.8:1 contrast (WCAG AA).
    static let dim = Color.white.opacity(0.62)
    /// The small mono captions under titles. The board uses 38-55 % white; 55 % keeps about
    /// 6.3:1 contrast so it still passes for small text.
    static let caption = Color.white.opacity(0.55)
    /// The dimmest grey: placeholders, a not-ready tab, disabled buttons, small icons. Was 0.38
    /// (about 3.4:1); 0.48 is about 4.9:1 on this background, so even small text in it passes
    /// WCAG AA (4.5:1). Still the dimmest step: faint < caption < dim < text.
    static let faint = Color.white.opacity(0.48)

    /// The exhaust and high CO. Stays orange in the Heme look.
    static let ember = Color(red: 1.00, green: 0.58, blue: 0.36)     // #FF945C
    static let amber = Color(red: 1.00, green: 0.80, blue: 0.45)     // #FFCC73
    /// Cool white accent (#DCDFE8). Was a blue in the GenSpot look.
    static let ice = Color(red: 0.863, green: 0.875, blue: 0.910)
    static let lowCO = Color(red: 0.45, green: 0.95, blue: 0.70)     // green: "Lower risk"
    static let danger = Color(red: 1.00, green: 0.32, blue: 0.30)    // #FF524D, red: "High risk"
    /// Yellow: "Warning". Clearly yellower than amber (which marks openings and the 20 ft ring).
    static let warning = Color(red: 1.00, green: 0.85, blue: 0.35)

    /// The white of the flowing airflow lines (#F6F6FE at the bright end).
    static let airWhite = Color(red: 0.965, green: 0.965, blue: 0.996)
    /// The grey end of the white airflow lines (#8C8C94). Never fades into the black.
    static let airGrey = Color(red: 0.549, green: 0.549, blue: 0.580)

    /// 0 = clean air (cool white) ... 1 = high CO (ember). Used by the flow particles and room
    /// clouds. In the Heme look clean air is white, not blue; only CO turns orange.
    static func co(_ t: Double) -> Color {
        let t = max(0, min(1, t))
        let a = (r: 0.863, g: 0.875, b: 0.910)      // ICE
        let b = (r: 1.00, g: 0.58, b: 0.36)         // ember
        return Color(red: a.r + (b.r - a.r) * t,
                     green: a.g + (b.g - a.g) * t,
                     blue: a.b + (b.b - a.b) * t)
    }

    static func color(for level: RiskLevel) -> Color {
        switch level {
        case .higher: return danger
        case .cantTell: return warning
        case .lower: return lowCO
        }
    }

    /// An SF Symbol for each answer, so colour is never the only signal.
    static func symbol(for level: RiskLevel) -> String {
        switch level {
        case .higher: return "exclamationmark.triangle.fill"
        case .cantTell: return "exclamationmark.circle.fill"
        case .lower: return "arrow.down.circle.fill"
        }
    }

    /// The answer for badges, in capitals. The words are RiskLevel.label (never rawValue, which is
    /// only a storage key).
    static func shortLabel(for level: RiskLevel) -> String {
        level.label.uppercased()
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
        static let bar: CGFloat = 26       // the bottom step bar
    }
}

// MARK: - Type scale
//
// Headings use Outfit (bundled in Resources/Fonts, OFL licence, registered at launch by
// HemeFonts.register()). Everything is built with `relativeTo:` or Apple's text styles, so it
// grows when someone turns up Dynamic Type in Settings. If Outfit failed to load, iOS falls
// back to the system font, so nothing breaks.

enum HemeFonts {
    static let light = "Outfit-Light"
    static let regular = "Outfit-Regular"
    static let medium = "Outfit-Medium"
    static let semibold = "Outfit-SemiBold"

    /// Registers the bundled Outfit fonts with iOS. Safe to call more than once.
    static func register() {
        #if canImport(UIKit)
        for name in [light, regular, medium, semibold] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else {
                print("Heme: font \(name).ttf not in the app bundle")
                continue
            }
            var error: Unmanaged<CFError>?
            if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                // Already registered (a second call) is fine; anything else is only logged.
                _ = error?.takeRetainedValue()
            }
        }
        #endif
    }
}

extension Font {
    /// The big number on a screen (Results leads with the ppm). Outfit Light, glowing.
    static let gsHero = Font.custom(HemeFonts.light, size: 56, relativeTo: .largeTitle)
    /// The title at the top of a screen ("Place the generator"). Outfit Light 30.
    static let gsTitle = Font.custom(HemeFonts.light, size: 30, relativeTo: .title)
    /// A one-sentence answer or headline under a title. Outfit Light 22.
    static let gsLead = Font.custom(HemeFonts.light, size: 22, relativeTo: .title3)
    /// A small heading inside a section. Outfit Regular 18.
    static let gsHeadline = Font.custom(HemeFonts.regular, size: 18, relativeTo: .headline)
    /// The glowing text buttons ("Start", "Predict CO"). Outfit Regular 22.
    static let gsAction = Font.custom(HemeFonts.regular, size: 22, relativeTo: .title3)
    /// Normal reading text (list rows are 17 on the board).
    static let gsBody = Font.system(.body)
    /// A small note under something.
    static let gsCaption = Font.system(.footnote)
    /// The smallest note. Keep these short.
    static let gsFootnote = Font.system(.caption2)
    /// Numbers and units, so digits line up.
    static let gsMono = Font.system(.footnote, design: .monospaced)
    /// The little uppercase labels, tags and captions (mono 11, tracked out).
    static let gsTag = Font.system(.caption2, design: .monospaced).weight(.medium)
    /// The small secondary links under an action ("Place in AR", "Weather"). 12 semibold.
    static let gsLink = Font.system(.caption, design: .default).weight(.semibold)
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

// MARK: - Sections and buttons

/// A section of a screen. Heme v2 has no boxed cards: a section is open, with a thin hairline
/// above it. (The name is kept from the GenSpot look so every screen keeps compiling.)
struct GlowCard<Content: View>: View {
    var content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content
            .padding(.top, Theme.Space.lg + 2)
            .padding(.bottom, Theme.Space.xs)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.white.opacity(0.14)).frame(height: 0.5)
            }
    }
}

/// A thin hairline between rows or sections.
struct Hairline: View {
    var body: some View {
        Rectangle().fill(Theme.hairline).frame(height: 0.5).accessibilityHidden(true)
    }
}

/// Makes a button feel pressed: it dips a little and dims while your finger is down.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The main action of a screen, Heme style: unboxed glowing text with an arrow
/// ("Start ->", "Predict CO ->"). White by default; amber actions stay amber.
/// The name is kept from the GenSpot look so every screen keeps compiling.
struct GlowButton: View {
    let title: String
    var systemImage: String? = nil
    /// The glow and text colour. Anything that was the old orange/blue primary becomes white;
    /// pass Theme.amber (or a risk colour) to keep a coloured action.
    var color: Color = Theme.text
    /// A one-line explanation for VoiceOver ("Runs the prediction and opens Results").
    var hint: String? = nil
    /// Greyed out and not tappable. Say why in `hint`.
    var isDisabled: Bool = false
    /// Show the trailing arrow (the board's look). Off for actions like "Cancel".
    var showsArrow: Bool = true
    let action: () -> Void

    /// The old screens passed Theme.ember / Theme.ice for "the main action". In Heme those
    /// are white glowing text; only amber and the risk colours stay coloured.
    private var tint: Color {
        if color == Theme.ember || color == Theme.ice { return Theme.text }
        return color
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.sm + 2) {
                if let s = systemImage { Image(systemName: s).font(.system(size: 18, weight: .light)) }
                Text(title)
                    .font(.gsAction)
                    .tracking(1)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .multilineTextAlignment(.center)
                if showsArrow {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 18, weight: .light))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)                       // easily at least 44pt to tap
            .foregroundStyle(isDisabled ? Theme.faint : tint)
            .shadow(color: isDisabled ? .clear : tint.opacity(0.45), radius: 7)
            .shadow(color: isDisabled ? .clear : tint.opacity(0.25), radius: 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(isDisabled)
        .accessibilityLabel(Text(title))
        .accessibilityHint(Text(hint ?? ""))
    }
}

/// A small secondary link under the main action ("Place in AR", "Weather"): 12 pt semibold, ICE.
struct QuietLink: View {
    let title: String
    var color: Color = Theme.ice
    var hint: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.gsLink)
                .foregroundStyle(color)
                .padding(.horizontal, Theme.Space.md)
                .frame(minWidth: 44, minHeight: 44)     // at least 44 x 44 pt to tap
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint(Text(hint ?? ""))
    }
}

/// A row of small links (QuietLink) that stacks them one under another when they don't fit
/// side by side on one line (large Dynamic Type, small phones), so no link is squeezed into a
/// column of broken words.
struct HemeLinkRow<Content: View>: View {
    var spacing: CGFloat = Theme.Space.sm
    @ViewBuilder var content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: spacing) { content() }
            VStack(spacing: 0) { content() }
        }
    }
}

/// A screen's title block: Outfit Light 30 with a soft glow, and a short mono caption under it.
struct ScreenTitle: View {
    let title: String
    var caption: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.gsTitle)
                .foregroundStyle(Theme.text)
                .shadow(color: Color.white.opacity(0.2), radius: 7)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let c = caption {
                MonoCaption(c)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The board's small uppercase mono caption ("DRAG IT · TWO FINGERS TO TURN").
struct MonoCaption: View {
    let text: String
    var color: Color = Theme.caption
    init(_ text: String, color: Color = Theme.caption) { self.text = text; self.color = color }
    var body: some View {
        Text(text.uppercased())
            .font(.gsTag)
            .tracking(1.5)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The Heme ring logo (eric's white twisted ring, Resources/HemeLogo.png), with its soft glow.
struct HemeLogo: View {
    var width: CGFloat = 170

    var body: some View {
        Group {
            #if canImport(UIKit)
            if let img = UIImage(named: "HemeLogo") {
                Image(uiImage: img).resizable().scaledToFit()
            } else {
                Text("heme").font(.custom(HemeFonts.light, size: width * 0.3)).foregroundStyle(Theme.text)
            }
            #else
            Text("heme").font(.custom(HemeFonts.light, size: width * 0.3)).foregroundStyle(Theme.text)
            #endif
        }
        .frame(width: width)
        .shadow(color: Color.white.opacity(0.25), radius: 9)
        .shadow(color: Color.black.opacity(0.6), radius: 11, y: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Heme logo"))
    }
}

/// The soft white glow at the top of every board screen
/// (radial-gradient 70% x 60% at the top centre, 6 % white).
struct TopGlow: View {
    var body: some View {
        GeometryReader { geo in
            RadialGradient(colors: [Color.white.opacity(0.06), Color.clear],
                           center: .top, startRadius: 0, endRadius: max(geo.size.width, 1) * 0.75)
                .frame(height: 460)
                .frame(maxWidth: .infinity, alignment: .top)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
            .tracking(0.6)
            .padding(.horizontal, Theme.Space.sm).padding(.vertical, Theme.Space.xs)
            .overlay(Capsule().stroke(color.opacity(0.5), lineWidth: 0.5))
    }
}

/// The little uppercase heading above a group of cards.
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.gsTag)
            .tracking(1.5)
            .foregroundStyle(Theme.dim)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The answer, as a word AND a shape AND a colour - never colour on its own,
/// because about 1 in 12 men cannot tell red from green.
struct RiskBadge: View {
    let level: RiskLevel
    /// Kept for callers; the label is already short, so long and short read the same.
    var long = false

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            Image(systemName: Theme.symbol(for: level))
            Text(Theme.shortLabel(for: level))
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
        .shadow(color: Theme.color(for: level).opacity(0.6), radius: 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(level.label))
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
            .fill(Color.white.opacity(0.03))
            .overlay(
                GeometryReader { geo in
                    LinearGradient(colors: [Color.clear, Color.white.opacity(0.08), Color.clear],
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
    /// Where the glowing fill starts; it always ends in white (board: #FF945C -> #FFFFFF).
    var color: Color = Theme.ember

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule()
                    .fill(LinearGradient(colors: [color, Color.white], startPoint: .leading, endPoint: .trailing))
                    .frame(width: geo.size.width * CGFloat(max(0, min(1, fraction))))
                    .shadow(color: Color.white.opacity(0.55), radius: 4)
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}
