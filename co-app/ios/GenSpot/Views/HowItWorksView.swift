import SwiftUI

/// "How Heme's AI works": one short scrolling page that says what the AI is, what the tests
/// showed, where it was wrong and where the facts come from. Opened as a sheet by a quiet link on
/// Home and on the caution page (SafetyView). Every sentence and number lives in HemeFacts (with
/// the file it comes from); this view only lays them out. No cards, no pictures. The CO alarm
/// line is pinned under the page (`.alarmInset()`).
struct HowItWorksView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                ScreenTitle(title: HemeFacts.title, caption: HemeFacts.caption)

                section("WHY") {
                    bodyLine(HemeFacts.why)
                }

                section("FOUR STEPS") {
                    VStack(spacing: 0) {
                        ForEach(HemeFacts.steps, id: \.title) { step in
                            stepRow(step)
                        }
                    }
                }

                section("WHAT THE TESTS SHOWED") {
                    ForEach(HemeFacts.testLines, id: \.self) { line in
                        bodyLine(line)
                    }
                }

                section("WHERE IT WAS WRONG") {
                    ForEach(HemeFacts.wrongLines, id: \.self) { line in
                        bodyLine(line)
                    }
                }

                section("SOURCES") {
                    VStack(spacing: 0) {
                        ForEach(HemeFacts.sources, id: \.name) { source in
                            sourceRow(source)
                        }
                    }
                }

                Text(HemeFacts.simulationNote)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Theme.Space.xl)
            .padding(.vertical, Theme.Space.xl)
        }
        // The CO alarm reminder pinned under the scrolling text, so it never scrolls away.
        .alarmInset()
        .background(alignment: .top) {
            TopGlow().ignoresSafeArea()
        }
    }

    /// A small mono header and the lines under it.
    private func section<Content: View>(_ header: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm + 2) {
            MonoCaption(header, color: Theme.dim)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func bodyLine(_ text: String) -> some View {
        Text(text)
            .font(.system(.subheadline))
            .foregroundStyle(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// One step: an icon, its title and one line, with a hairline above. VoiceOver reads it as one item.
    private func stepRow(_ step: HemeFacts.Step) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: step.symbol)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(Theme.text)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.title)
                    .font(.gsBody)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(step.line)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Theme.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Hairline() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(step.title). \(step.line)"))
    }

    /// One source: its name and what Heme uses it for. A tappable link only when HemeFacts holds a
    /// URL (one already written in the docs); otherwise plain text.
    @ViewBuilder
    private func sourceRow(_ source: HemeFacts.Source) -> some View {
        if let urlString = source.url, let url = URL(string: urlString) {
            Link(destination: url) {
                sourceLabel(source, isLink: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(source.name), \(source.use)"))
            .accessibilityHint(Text("Opens in your browser"))
            .accessibilityAddTraits(.isLink)
        } else {
            sourceLabel(source, isLink: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(source.name), \(source.use)"))
        }
    }

    private func sourceLabel(_ source: HemeFacts.Source, isLink: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm) {
            Text(source.name)
                .font(.gsCaption)
                .foregroundStyle(isLink ? Theme.ice : Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Text(source.use)
                .font(.gsCaption)
                .foregroundStyle(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if isLink {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(Theme.ice)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, Theme.Space.sm)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .overlay(alignment: .top) { Hairline() }
        .contentShape(Rectangle())
    }
}
