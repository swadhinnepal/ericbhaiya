import Foundation

// "Your generator": a small catalog of real portable generators, bundled with the app
// (Resources/GeneratorCatalog.json, schema in co-app/ios/catalog_research/SCHEMA.md). Every model
// in it has a page that states its running watts. Picking one sets the Size and the Type the same
// way picking them by hand does. Nothing here is sent anywhere.
//
// Safety: a catalog choice can only ever do what the hand pickers already do, except that CO-reducing
// is ONLY reachable through a verified catalog entry (rule 4, Mac merge Dec 18). The size comes from
// the running watts (GeneratorSetup.sizeClass). The type is CO-reducing (.lowCO) ONLY for a model
// that is certified to UL 2201 AND has an https page that says so; everything else, including every
// model with a CO shutoff or CO sensor, is Conventional (a shutoff turns the engine off, it doesn't
// lower the CO the engine makes).
//
// Fuel (gasoline, propane, natural gas) and inverter vs regular are shown and searchable but never
// change the CO rate: no CPSC, NIST or EPA measurement shows either reliably lowers a generator's CO
// per hour (CPSC sets one 150 g/h UL 2201 limit for every fuel; its CO rates are by engine size
// only). Research: co-app/ios/catalog_research/fuel_inverter.md. A dual or tri fuel model is sized
// from its gasoline (highest) running watts: it is the same engine on every fuel.

/// One generator model from the catalog.
struct GeneratorCatalogEntry: Codable, Identifiable, Hashable {
    /// What the maker says about CO. Read through `coFeatureKind`.
    enum COFeature: String {
        case noFeature = "none", shutoff, ul2201, unknown
    }

    /// Lowercase "brand-model", unique in the catalog.
    var id: String
    var brand: String
    var model: String
    /// Other names people search for (SKUs, "Companion"). May be missing.
    var aliases: [String]?
    /// Rated / running watts (on gasoline for dual and tri fuel).
    var runningWatts: Double
    /// Peak / starting watts. nil when the source doesn't say.
    var startingWatts: Double?
    /// "Gasoline", "Dual fuel (gasoline/propane)", "Tri fuel", "Propane". Read through `fuelKind`.
    var fuel: String
    var inverter: Bool
    /// "none" | "shutoff" | "ul2201" | "unknown" (missing or anything else is read as "unknown").
    var coFeature: String?
    /// The maker's name for its CO feature ("CO-MINDER"). nil if none.
    var coFeatureName: String?
    /// The https page that says the model is certified to UL 2201. Required for "ul2201".
    var ul2201Source: String?
    /// The https page that states the running watts.
    var source: String
    var sourceName: String?
    var sourceQuote: String?
    var notes: String?

    var coFeatureKind: COFeature { coFeature.flatMap { COFeature(rawValue: $0.lowercased()) } ?? .unknown }

    /// True only for a UL 2201 model whose ul2201Source is a real https link.
    var isVerifiedUL2201: Bool {
        coFeatureKind == .ul2201 && GeneratorCatalog.isHTTPS(ul2201Source)
    }

    /// "Honda EU2200i"
    var displayName: String { "\(brand) \(model)" }

    /// What the fuel text says. Shown and searched only; it never changes the CO rate.
    var fuelKind: GeneratorFuel { GeneratorFuel(catalogText: fuel) }

    /// "Inverter" or "Regular". Shown and searched only; it never changes the CO rate.
    var kindText: String { inverter ? "Inverter" : "Regular" }

    /// One plain line on what the fuel and inverter mean for Heme's CO estimate.
    var fuelInverterNote: String {
        GeneratorSetup.fuelInverterNote(fuel: fuelKind, inverter: inverter, ul2201: isVerifiedUL2201)
    }

    /// Words a search can match besides the names ("propane", "dualfuel", "inverter", "regular").
    var searchTags: [String] {
        fuelKind.searchTags + [inverter ? "inverter" : "regular"]
    }

    /// "Gasoline", "Dual fuel" (the part before any bracket). Text that starts with a bracket,
    /// like "(odd)", gives the first bracket's words ("odd"); stray brackets and spaces are trimmed.
    /// (split's default drops an empty first piece, so "(odd)" used to come back as "odd)".)
    var fuelShort: String {
        let brackets = CharacterSet(charactersIn: "()")
        let edges = CharacterSet.whitespacesAndNewlines.union(brackets)
        let head = fuel.split(separator: "(", maxSplits: 1, omittingEmptySubsequences: false)
            .first.map(String.init) ?? ""
        let short = head.trimmingCharacters(in: edges)
        if !short.isEmpty { return short }
        let inner = fuel.components(separatedBy: brackets)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        return inner ?? ""                   // only brackets and spaces: nothing to show
    }

    /// "3,500 W RUNNING · DUAL FUEL · INVERTER" or "6,500 W RUNNING · GASOLINE · REGULAR"
    /// (MonoCaption uppercases it).
    var caption: String {
        ["\(GeneratorSetup.wattsText(runningWatts)) running", fuelShort, kindText.lowercased()]
            .joined(separator: " · ")
    }

    /// The same, for VoiceOver.
    var spokenCaption: String {
        ["\(GeneratorSetup.wattsText(runningWatts)) running", fuelShort, kindText.lowercased()]
            .joined(separator: ", ")
    }

    /// One short sentence about the CO feature, or nil when there is nothing to say.
    var coFeatureText: String? {
        switch coFeatureKind {
        case .shutoff:
            let name = coFeatureName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let has = name.isEmpty ? "Has a CO shutoff." : "Has a CO shutoff (\(name))."
            return has + " It turns the engine off when CO builds up; it doesn't lower the CO the engine makes."
        case .ul2201:
            // Without a link that says so, the claim isn't shown (and the model counts as Conventional).
            return isVerifiedUL2201 ? "Certified to UL 2201 (lower CO emissions)" : "CO feature not confirmed"
        case .noFeature:
            return "No CO feature listed"
        case .unknown:
            return nil
        }
    }

    /// Where the numbers come from, for the "Source:" link. Falls back to the site's name.
    var sourceLabel: String {
        if let n = sourceName?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        return URL(string: source)?.host ?? source
    }

    /// The source page, only when it is a real https link.
    var sourceURL: URL? { GeneratorCatalog.isHTTPS(source) ? URL(string: source) : nil }

    /// Every piece of catalog text the sheet can show (checked by the tests: never "safe").
    var shownStrings: [String] {
        [displayName, caption, spokenCaption, fuel, fuelShort, kindText, fuelInverterNote,
         coFeatureText ?? "", sourceLabel, coFeatureName ?? ""]
    }
}

/// A catalog model's fuel. Shown and searched only: it never changes the CO rate
/// (catalog_research/fuel_inverter.md).
enum GeneratorFuel: Equatable {
    case gasoline, dualFuel, triFuel, propane, unknown

    /// The `fuel` values the catalog may use (SCHEMA.md). The tests check every entry is one of them.
    static let catalogValues = ["Gasoline", "Dual fuel (gasoline/propane)", "Tri fuel", "Propane"]

    init(catalogText: String) {
        let t = catalogText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if t == "gasoline" {
            self = .gasoline
        } else if t.hasPrefix("dual fuel") {
            self = .dualFuel
        } else if t.hasPrefix("tri fuel") {
            self = .triFuel
        } else if t == "propane" {
            self = .propane
        } else {
            self = .unknown
        }
    }

    /// Can run on propane or natural gas.
    var burnsGas: Bool { self == .dualFuel || self == .triFuel || self == .propane }

    /// Normalized words a search can match (GeneratorCatalog.normalized form).
    var searchTags: [String] {
        switch self {
        case .gasoline: return ["gasoline"]
        case .dualFuel: return ["gasoline", "propane", "lpg", "lp", "dualfuel"]
        case .triFuel: return ["gasoline", "propane", "lpg", "lp", "naturalgas", "ng", "trifuel"]
        case .propane: return ["propane", "lpg", "lp"]
        case .unknown: return []
        }
    }
}

/// The bundled catalog.
struct GeneratorCatalog {
    var version: Int
    /// "2026-12-17": when the sources were last checked.
    var checked: String
    /// Usable entries only, sorted by brand then model.
    var models: [GeneratorCatalogEntry]
    /// Entries in the file that were left out: they didn't decode, had no https source, no running
    /// watts, starting watts under running watts, or a repeated id. The tests expect 0.
    var skipped: Int = 0

    static let fileName = "GeneratorCatalog"
    static let empty = GeneratorCatalog(version: 1, checked: "", models: [])

    /// The catalog in the app bundle (empty if it is missing or can't be read).
    static let shared: GeneratorCatalog = load()

    /// Reads GeneratorCatalog.json from the app bundle. Bundle(for:) finds the app bundle from unit
    /// tests too; Bundle.main is tried as well.
    static func load(bundle: Bundle? = nil) -> GeneratorCatalog {
        let bundles = bundle.map { [$0] } ?? [Bundle(for: GeneratorCatalogBundleToken.self), Bundle.main]
        for b in bundles {
            guard let url = b.url(forResource: fileName, withExtension: "json"),
                  let data = try? Data(contentsOf: url) else { continue }
            if let catalog = try? decode(data) { return catalog }
        }
        return .empty
    }

    /// Decodes the JSON. One broken entry is skipped (and counted), not the whole catalog.
    static func decode(_ data: Data) throws -> GeneratorCatalog {
        let raw = try JSONDecoder().decode(RawCatalog.self, from: data)
        var seen = Set<String>()
        var kept: [GeneratorCatalogEntry] = []
        var skipped = 0
        for item in raw.models {
            guard let e = item.entry, isUsable(e), !seen.contains(e.id.lowercased()) else {
                skipped += 1
                continue
            }
            seen.insert(e.id.lowercased())
            kept.append(e)
        }
        kept.sort {
            let a = ($0.brand.lowercased(), $0.model.lowercased())
            let b = ($1.brand.lowercased(), $1.model.lowercased())
            return a < b
        }
        return GeneratorCatalog(version: raw.version ?? 1, checked: raw.checked ?? "",
                                models: kept, skipped: skipped)
    }

    /// An entry is shown only with a non-empty id, brand and model, an https source, running watts
    /// above 0, and starting watts (when given) at least the running watts.
    static func isUsable(_ e: GeneratorCatalogEntry) -> Bool {
        let blank = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !blank(e.id), !blank(e.brand), !blank(e.model) else { return false }
        guard isHTTPS(e.source) else { return false }
        guard e.runningWatts.isFinite, e.runningWatts > 0 else { return false }
        if let s = e.startingWatts, !(s.isFinite && s >= e.runningWatts) { return false }
        return true
    }

    /// True for a link like "https://example.com/page" (https, with a host).
    static func isHTTPS(_ s: String?) -> Bool {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty,
              let url = URL(string: s), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty else { return false }
        return true
    }

    func entry(id: String?) -> GeneratorCatalogEntry? {
        guard let id else { return nil }
        return models.first { $0.id.lowercased() == id.lowercased() }
    }

    /// "Dec 17, 2026" from "2026-12-17" (the raw text if it isn't a date).
    var checkedText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: checked) else { return checked }
        return d.formatted(date: .abbreviated, time: .omitted)
    }

    // MARK: Search

    /// Lowercase letters and digits only: "GP-6500 " -> "gp6500", "Générac" -> "generac".
    static func normalized(_ s: String) -> String {
        let folded = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        var out = String.UnicodeScalarView()
        for u in folded.unicodeScalars where CharacterSet.alphanumerics.contains(u) { out.append(u) }
        return String(out)
    }

    /// Models matching what was typed (brand, model or alias; case, spaces and hyphens don't
    /// matter): "eu2200", "gp 6500", "champion 4500". Fuel and inverter words match too, after
    /// the name matches: "propane", "dual fuel", "champion inverter". Best matches first. An empty
    /// query gives every model.
    func search(_ query: String) -> [GeneratorCatalogEntry] {
        let whole = GeneratorCatalog.normalized(query)
        guard !whole.isEmpty else { return models }
        let words = query.split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == "/" })
            .map { GeneratorCatalog.normalized(String($0)) }
            .filter { !$0.isEmpty }

        var scored: [(score: Int, index: Int, entry: GeneratorCatalogEntry)] = []
        for (i, e) in models.enumerated() {
            let brand = GeneratorCatalog.normalized(e.brand)
            let model = GeneratorCatalog.normalized(e.model)
            let aliases = (e.aliases ?? []).map(GeneratorCatalog.normalized).filter { !$0.isEmpty }
            // The names a person might type, run together ("hondaeu2200i", "eu2200i", "hondaeu2200itan").
            let names = [model, brand + model] + aliases + aliases.map { brand + $0 }
            let everything = ([brand, model] + aliases).joined(separator: "|")
            let tags = e.searchTags.joined(separator: "|")

            var score: Int?
            if names.contains(whole) {
                score = 0                                       // exact
            } else if names.contains(where: { $0.hasPrefix(whole) }) {
                score = 1                                       // "eu2200" -> "eu2200i"
            } else if names.contains(where: { $0.contains(whole) }) {
                score = 2
            } else if !words.isEmpty, words.allSatisfy({ everything.contains($0) }) {
                score = 3                                       // "champion 4500"
            } else if brand.hasPrefix(whole) {
                score = 4                                       // "hon" -> every Honda
            } else if !words.isEmpty,
                      words.allSatisfy({ everything.contains($0) || tags.contains($0) }) {
                score = 5                                       // "propane", "honda inverter"
            }
            if let score { scored.append((score, i, e)) }
        }
        scored.sort { $0.score != $1.score ? $0.score < $1.score : $0.index < $1.index }
        return scored.map { $0.entry }
    }

    // MARK: Decoding

    private struct RawCatalog: Decodable {
        var version: Int?
        var checked: String?
        var models: [LossyEntry]
    }

    /// One entry that may fail to decode without failing the whole file.
    private struct LossyEntry: Decodable {
        let entry: GeneratorCatalogEntry?
        init(from decoder: Decoder) throws {
            entry = try? GeneratorCatalogEntry(from: decoder)
        }
    }
}

/// Only used to find the app bundle (Bundle(for:)), also from unit tests.
final class GeneratorCatalogBundleToken {}

/// The type and size a generator choice gives.
struct GeneratorSetting: Equatable {
    var type: GeneratorType
    var size: GeneratorSize
}

/// The rules that turn a catalog model or typed-in watts into the Type and Size pickers.
enum GeneratorSetup {
    /// Longest name kept ("Dad's generator").
    static let maxNameLength = 40
    /// Said under a catalog model's details: the catalog gives the SIZE group (from the running
    /// watts) and whether it is UL 2201 certified, never a CO rate measured for that model.
    static let coRateNote = "Heme uses the typical CO rate for this size group (CPSC data), not a measurement of this model."

    /// One line under Fuel and Kind: what they mean for Heme's CO estimate. They never change the
    /// rate: no CPSC, NIST or EPA measurement shows propane, natural gas or an inverter reliably
    /// lowers CO per hour (CPSC sets one CO limit for every fuel and gives CO rates by engine size
    /// only); see catalog_research/fuel_inverter.md. A UL 2201 model's lower rate comes from UL 2201.
    static func fuelInverterNote(fuel: GeneratorFuel, inverter: Bool, ul2201: Bool) -> String {
        if ul2201 {
            switch (fuel.burnsGas, inverter) {
            case (true, true): return "Its lower CO rate comes from UL 2201, not from the fuel or the inverter."
            case (true, false): return "Its lower CO rate comes from UL 2201, not from the fuel."
            case (false, true): return "Its lower CO rate comes from UL 2201, not from being an inverter."
            case (false, false): return "Its lower CO rate comes from UL 2201."
            }
        }
        let tail = "no test shows reliably less. Heme uses the same rate."
        switch (fuel, inverter) {
        case (.dualFuel, false), (.propane, false): return "Propane still makes CO; \(tail)"
        case (.dualFuel, true), (.propane, true): return "Propane and inverters still make CO; \(tail)"
        case (.triFuel, false): return "Propane and natural gas still make CO; \(tail)"
        case (.triFuel, true): return "Propane, natural gas and inverters still make CO; \(tail)"
        case (_, true): return "Inverters still make CO; \(tail)"
        case (.gasoline, false): return "Heme's CO rates come from tests of regular gasoline generators."
        case (.unknown, false): return "Heme uses the same CO rate whatever the fuel."
        }
    }

    /// Typed watts outside this range aren't a portable generator Heme knows (a kW value typed as
    /// "5" would otherwise look Small): the size stays Not sure.
    static let wattsRange: ClosedRange<Double> = 500...50_000

    /// Under 4,000 W small; 4,000-7,500 W medium; over 7,500 W large (the Size picker's labels).
    /// nil, 0, negative or not a number: Not sure.
    static func sizeClass(runningWatts: Double?) -> GeneratorSize {
        guard let w = runningWatts, w.isFinite, w > 0 else { return .unknown }
        if w < 4000 { return .small }
        if w <= 7500 { return .medium }
        return .large
    }

    /// A catalog model: the size from its running watts; CO-reducing only when it is certified to
    /// UL 2201 with an https source that says so, otherwise Conventional (a CO shutoff included).
    static func setting(for entry: GeneratorCatalogEntry) -> GeneratorSetting {
        GeneratorSetting(type: entry.isVerifiedUL2201 ? .lowCO : .conventional,
                         size: sizeClass(runningWatts: entry.runningWatts))
    }

    /// Typed in by hand ("Not in the list?"). The watts set the SIZE only: no (or unusable) watts
    /// gives size Not sure and type Not sure; usable watts give Conventional. Rule 4 (Mac merge,
    /// Dec 18): CO-reducing (.lowCO) comes ONLY from a verified UL 2201 catalog entry
    /// (setting(for:)), never from typed input: there used to be a "Label says UL 2201" switch here,
    /// but a label can't be checked, and a CO shutoff is easily mistaken for UL 2201.
    static func manualSetting(watts: Double?) -> GeneratorSetting {
        let usable = watts.flatMap { wattsRange.contains($0) ? $0 : nil }
        return GeneratorSetting(type: usable == nil ? .unknown : .conventional,
                                size: sizeClass(runningWatts: usable))
    }

    /// "3500", "3,500", "3500 W", "3.5 kW" -> watts. nil when empty, not a number, or outside wattsRange.
    static func parseWatts(_ text: String) -> Double? {
        var t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        var scale = 1.0
        if t.hasSuffix("kw") {
            scale = 1000
            t = String(t.dropLast(2))
        } else if t.hasSuffix("watts") {
            t = String(t.dropLast(5))
        } else if t.hasSuffix("w") {
            t = String(t.dropLast(1))
        }
        t = t.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: "")
        guard let v = Double(t), v.isFinite else { return nil }
        let w = v * scale
        return wattsRange.contains(w) ? w : nil
    }

    /// "3,500 W"
    static func wattsText(_ w: Double) -> String {
        guard w.isFinite, abs(w) < 1_000_000_000 else { return "? W" }
        return "\(Int(w.rounded()).formatted()) W"
    }

    /// A typed name, trimmed to maxNameLength. nil when blank.
    static func cleanName(_ s: String?) -> String? {
        guard let s else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : String(t.prefix(maxNameLength))
    }
}

/// The generator choice, saved on this phone (UserDefaults "heme.generator.v1"), so the Type, Size,
/// model and name are still there next time. Raw values are the GeneratorType / GeneratorSize
/// storage keys.
struct SavedGenerator: Codable, Equatable {
    var type: String
    var size: String
    /// The catalog id of the picked model. nil = none (hand pickers or typed watts).
    var modelID: String?
    /// "Brand Model" of the picked model, kept so it still reads right if the catalog changes.
    var modelName: String?
    /// The user's own name for it ("Dad's generator").
    var name: String?
    /// Running watts typed under "Not in the list?". nil = none.
    var manualWatts: Double?

    static let key = "heme.generator.v1"
    static let notSure = SavedGenerator(type: GeneratorType.unknown.rawValue, size: GeneratorSize.unknown.rawValue)

    var generatorType: GeneratorType { GeneratorType(rawValue: type) ?? .unknown }
    var generatorSize: GeneratorSize { GeneratorSize.stored(size) }

    /// The saved choice (Not sure / Not sure when there is none or it can't be read), checked
    /// against the catalog: see sanitized(with:).
    static func load(from defaults: UserDefaults = .standard,
                     catalog: GeneratorCatalog = .shared) -> SavedGenerator {
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode(SavedGenerator.self, from: data) else { return .notSure }
        return saved.sanitized(with: catalog)
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: SavedGenerator.key)
    }

    /// A picked model that is still in the catalog gets its type and size again from today's
    /// catalog (a corrected entry wins). Otherwise (no model, or a model that is gone) the model is
    /// unlinked and CO-reducing can't be kept: it becomes Conventional (rule 4: CO-reducing needs a
    /// verified UL 2201 catalog entry, so an old "Label says UL 2201" choice is dropped too).
    /// Unknown raw values become Not sure; the name is trimmed.
    func sanitized(with catalog: GeneratorCatalog) -> SavedGenerator {
        var out = self
        out.type = generatorType.rawValue
        out.size = generatorSize.rawValue
        out.name = GeneratorSetup.cleanName(name)
        if let w = manualWatts, !(w.isFinite && GeneratorSetup.wattsRange.contains(w)) { out.manualWatts = nil }
        if let id = modelID, let entry = catalog.entry(id: id) {
            let s = GeneratorSetup.setting(for: entry)
            out.type = s.type.rawValue
            out.size = s.size.rawValue
            out.modelID = entry.id
            out.modelName = entry.displayName
            out.manualWatts = nil
            return out
        }
        out.modelID = nil
        out.modelName = nil
        if out.generatorType == .lowCO { out.type = GeneratorType.conventional.rawValue }
        return out
    }
}
