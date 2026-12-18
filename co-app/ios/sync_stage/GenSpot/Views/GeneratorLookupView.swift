import SwiftUI

/// "Your generator": find the generator by brand, model or alias in the bundled catalog
/// (Model/GeneratorCatalog.swift), see its sourced numbers (watts, fuel, inverter or regular, UL 2201;
/// the catalog has no CO rate per model: Heme uses the size group's typical rate; fuel and inverter
/// don't change it), and use it; or type the running watts
/// from its label ("Not in the list?"). Either way it only sets the Generator and Size pickers on the
/// Place screen, the same way picking them by hand does. CO-reducing comes only from a catalog model
/// with a sourced UL 2201 listing (rule 4: typed watts set the size only). Opened from the Generator sheet.
struct GeneratorLookupView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    var catalog: GeneratorCatalog = .shared

    @State private var query = ""
    @State private var picked: GeneratorCatalogEntry?
    @State private var showManual = false
    @State private var wattsText = ""
    @FocusState private var focus: Field?

    private enum Field { case search, name, watts }

    /// Most rows shown at once (keeps the list short; typing more narrows it).
    private let maxResults = 30

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                HStack(alignment: .top, spacing: Theme.Space.sm) {
                    ScreenTitle(title: "Your generator", caption: currentCaption)
                    QuietLink(title: "Done") { dismiss() }
                }

                nameField

                if let entry = picked {
                    detail(entry)
                } else {
                    searchSection
                    manualSection
                }

                clearRow
            }
            .padding(Theme.Space.xl)
        }
        .scrollDismissesKeyboard(.interactively)
        .alarmInset(background: Theme.panel)
        .background(Theme.panel.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.panel)
        .preferredColorScheme(.dark)
        .onAppear(perform: prefill)
    }

    // MARK: Pieces

    /// "NOW · SMALL · CONVENTIONAL" (MonoCaption uppercases it).
    private var currentCaption: String {
        "Now · \(state.generatorSize.shortLabel) · \(state.generatorType.label)"
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            MonoCaption("Name")
            TextField("", text: $state.generatorName,
                      prompt: Text("e.g. Dad's generator").foregroundStyle(Theme.faint))
                .font(.gsHeadline)
                .foregroundStyle(Theme.text)
                .textInputAutocapitalization(.sentences)
                .submitLabel(.done)
                .focused($focus, equals: .name)
                .frame(minHeight: 44)
                .accessibilityLabel(Text("Name, optional"))
                .accessibilityHint(Text("Your own name for it. Up to \(GeneratorSetup.maxNameLength) letters."))
        }
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var searchSection: some View {
        let results = catalog.search(query)
        let hasQuery = !GeneratorCatalog.normalized(query).isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.sm) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .light))
                    .foregroundStyle(Theme.dim)
                    .accessibilityHidden(true)
                TextField("", text: $query,
                          prompt: Text("Brand, model or fuel").foregroundStyle(Theme.faint))
                    .font(.gsLead)
                    .foregroundStyle(Theme.text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($focus, equals: .search)
                    .accessibilityLabel(Text("Search by brand, model, fuel or inverter"))
            }
            .frame(minHeight: 52)
            .overlay(alignment: .bottom) { Hairline() }

            MonoCaption(catalogCaption)
                .padding(.vertical, Theme.Space.sm)

            if hasQuery {
                if results.isEmpty {
                    Text("No match. Use the watts on its label.")
                        .font(.gsCaption)
                        .foregroundStyle(Theme.dim)
                        .padding(.vertical, Theme.Space.sm)
                } else {
                    ForEach(results.prefix(maxResults)) { entry in
                        resultRow(entry)
                    }
                }
            }
        }
    }

    /// "42 models · checked Dec 17, 2026"
    private var catalogCaption: String {
        let n = catalog.models.count
        let models = n == 1 ? "1 model" : "\(n) models"
        return catalog.checked.isEmpty ? models : "\(models) · checked \(catalog.checkedText)"
    }

    private func resultRow(_ entry: GeneratorCatalogEntry) -> some View {
        Button {
            Haptics.selection()
            focus = nil
            picked = entry
        } label: {
            HStack(spacing: Theme.Space.sm) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.displayName)
                        .font(.gsHeadline)
                        .foregroundStyle(Theme.text)
                        .multilineTextAlignment(.leading)
                    MonoCaption(entry.caption)
                }
                Spacer(minLength: Theme.Space.sm)
                Image(systemName: "arrow.right")
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(Theme.dim)
            }
            .padding(.vertical, Theme.Space.sm)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .overlay(alignment: .top) { Hairline() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(entry.displayName). \(entry.spokenCaption)"))
        .accessibilityHint(Text("Shows its details"))
        .accessibilityAddTraits(.isButton)
    }

    // MARK: One model

    private func detail(_ entry: GeneratorCatalogEntry) -> some View {
        let setting = GeneratorSetup.setting(for: entry)
        return VStack(alignment: .leading, spacing: 0) {
            Text(entry.displayName)
                .font(.gsLead)
                .foregroundStyle(Theme.text)
                .shadow(color: Color.white.opacity(0.2), radius: 7)
                .padding(.bottom, Theme.Space.sm)
                .accessibilityAddTraits(.isHeader)

            dataRow("Running", GeneratorSetup.wattsText(entry.runningWatts))
            dataRow("Starting", entry.startingWatts.map(GeneratorSetup.wattsText) ?? "Not listed")
            dataRow("Fuel", entry.fuel)
            dataRow("Kind", entry.kindText)
            // Fuel and kind never change the CO rate (catalog_research/fuel_inverter.md): say so.
            Text(entry.fuelInverterNote)
                .font(.gsCaption)
                .foregroundStyle(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, Theme.Space.md)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let co = entry.coFeatureText {
                Text(co)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, Theme.Space.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { Hairline() }
            }

            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                if let url = entry.sourceURL {
                    Link(destination: url) {
                        HStack(spacing: Theme.Space.xs) {
                            Text("Source: \(entry.sourceLabel)")
                                .multilineTextAlignment(.leading)
                            Image(systemName: "arrow.up.right")
                                .accessibilityHidden(true)
                        }
                        .font(.gsLink)
                        .foregroundStyle(Theme.ice)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(Text("Source: \(entry.sourceLabel)"))
                    .accessibilityHint(Text("Opens the page in Safari"))
                }
                if !catalog.checked.isEmpty {
                    MonoCaption("Checked \(catalog.checkedText)")
                }
            }
            .padding(.vertical, Theme.Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Hairline() }

            // The catalog only picks the size group (and UL 2201): the CO rate is that group's
            // typical figure (Emission.coKgPerHour), not a measurement of this model. Say so.
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                MonoCaption("Heme uses · \(setting.size.shortLabel) · \(setting.type.label) · ~\(assumedKg(setting)) kg/h CO", color: Theme.dim)
                Text(GeneratorSetup.coRateNote)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, Theme.Space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Hairline() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Heme will use size \(setting.size.shortLabel), \(setting.type.label), about \(assumedKg(setting)) kilograms of CO per hour. \(GeneratorSetup.coRateNote)"))

            GlowButton(title: "Use this",
                       hint: "Sets the generator type and size from this model") {
                Haptics.tap()
                state.applyGenerator(entry)
                dismiss()
            }
            .padding(.top, Theme.Space.sm)

            QuietLink(title: "Back to search") { picked = nil }
                .frame(maxWidth: .infinity)
        }
    }

    /// The CO rate a setting gives, as short text ("1", "1.5", "0.45"): the size group's typical
    /// CPSC figure, x0.15 when UL 2201 certified (Emission.coKgPerHour).
    private func assumedKg(_ setting: GeneratorSetting) -> String {
        Emission.kgText(Emission.coKgPerHour(type: setting.type, size: setting.size))
    }

    /// "RUNNING        3,500 W", with a hairline above.
    private func dataRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm) {
            MonoCaption(title)
            Spacer(minLength: Theme.Space.sm)
            Text(value)
                .font(.gsHeadline)
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 44)
        .overlay(alignment: .top) { Hairline() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(title): \(value)"))
    }

    // MARK: Not in the list

    private var manualSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            QuietLink(title: showManual ? "Not in the list? Hide" : "Not in the list?",
                      hint: "Type the running watts from its label instead") {
                withAnimation(.easeOut(duration: 0.2)) { showManual.toggle() }
            }
            .padding(.horizontal, -Theme.Space.md)      // line the text up with the rows

            if showManual {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    MonoCaption("Running watts")
                    TextField("", text: $wattsText,
                              prompt: Text("From the label, e.g. 3500").foregroundStyle(Theme.faint))
                        .font(.gsLead)
                        .foregroundStyle(Theme.text)
                        .keyboardType(.numberPad)
                        .focused($focus, equals: .watts)
                        .frame(minHeight: 44)
                        .accessibilityLabel(Text("Running watts, from the label"))
                    MonoCaption(manualSizeCaption, color: Theme.dim)
                }
                .overlay(alignment: .bottom) { Hairline() }

                // Rule 4 (Mac merge, Dec 18): no "Label says UL 2201" switch. A lower CO rate only
                // comes from a verified UL 2201 model picked from the list (GeneratorSetup.manualSetting).
                Text(GeneratorLookupView.manualNote)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)

                GlowButton(title: "Use these",
                           hint: "Sets the generator type and size from what you typed") {
                    Haptics.tap()
                    focus = nil
                    state.applyManualGenerator(watts: GeneratorSetup.parseWatts(wattsText))
                    dismiss()
                }
            }
        }
        .overlay(alignment: .top) { Hairline() }
    }

    /// What the typed watts give: "Size · Small", or why the size stays Not sure.
    private var manualSizeCaption: String {
        let trimmed = wattsText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Empty · size stays Not sure" }
        guard let w = GeneratorSetup.parseWatts(trimmed) else { return "Not a size Heme knows · stays Not sure" }
        return "Size · \(GeneratorSetup.sizeClass(runningWatts: w).shortLabel)"
    }

    // MARK: Clear

    private var clearRow: some View {
        HStack(spacing: Theme.Space.sm) {
            MonoCaption(state.generatorDisplayName
                            ?? state.generatorManualWatts.map { "Typed · \(GeneratorSetup.wattsText($0))" }
                            ?? "No generator set")
                .lineLimit(1)
            Spacer(minLength: Theme.Space.sm)
            QuietLink(title: "Clear", color: Theme.amber,
                      hint: "Back to Not sure for type and size, with no model and no name") {
                Haptics.selection()
                state.clearGenerator()
                query = ""
                picked = nil
                wattsText = ""
            }
        }
        .padding(.top, Theme.Space.sm)
        .overlay(alignment: .top) { Hairline() }
    }

    // MARK: Start

    /// Opens on what is already set: typed watts come back as they were.
    private func prefill() {
        if state.generatorModelID == nil, let w = state.generatorManualWatts {
            wattsText = String(Int(w.rounded()))
            showManual = true
        }
    }

    /// Under the typed watts (Mac merge, Dec 18). Never "safe". nonisolated (a plain constant
    /// string), so tests can read it without a main-actor hop, like SafetyView.privacyLine.
    nonisolated static let manualNote = "Watts set the size only. For a lower CO estimate, pick a verified UL 2201 model from the list. A CO shutoff alone does not count."
}
