#if DEBUG
import LivingDexCore
import MidgarCore
import MidgarOffersUI
import UIKit

/// DEBUG-only: seeds a populated collection of real, public-domain or CC0 species
/// photographs so every screen can be driven and recorded. Enabled via the
/// `LIVINGDEX_DEMO` launch environment variable, whose value picks the first
/// screen (dex, caught, nearby, card, profile, reveal). `LIVINGDEX_DEMO_PHOTOS`
/// names a folder of `<photo>.jpg` files; a species without one falls back to a
/// symbol-on-gradient tile. The `reveal` route holds the Stag Beetle back and
/// presents its catch celebration over the collection, saving it on dismissal.
/// `names.json` in the same folder names the species in the interface language.
enum DemoSeeder {
    struct Sample {
        let common: String, scientific: String, speciesId: String, realm: Realm, rarity: Rarity
        let photo: String, symbol: String, category: String, size: String, entry: String
    }

    static let samples: [Sample] = [
        .init(common: "Stag Beetle", scientific: "Lucanus cervus", speciesId: "demo-stag-beetle", realm: .animals, rarity: .epic, photo: "stag-beetle", symbol: "ladybug.fill", category: "Oak Wood Knight", size: "~7 cm", entry: "Europe's largest beetle. The males carry antler-like jaws and wrestle each other on old oaks on warm summer evenings.\n\n• The big jaws are for wrestling, not for biting\n• Larvae spend years feeding on dead wood underground\n• Adults live for only a few weeks and drink tree sap"),
        .init(common: "European Garden Spider", scientific: "Araneus diadematus", speciesId: "demo-garden-spider", realm: .animals, rarity: .common, photo: "garden-spider", symbol: "circle.hexagongrid.fill", category: "", size: "", entry: ""),
        .init(common: "Peacock Butterfly", scientific: "Aglais io", speciesId: "demo-peacock-butterfly", realm: .animals, rarity: .common, photo: "peacock-butterfly", symbol: "leaf.fill", category: "", size: "", entry: ""),
        .init(common: "Fly Agaric", scientific: "Amanita muscaria", speciesId: "gbif:8168319", realm: .fungi, rarity: .common, photo: "fly-agaric", symbol: "circle.hexagongrid.fill", category: String(localized: "Woodland Enchanter"), size: String(localized: "~15 cm cap"), entry: String(localized: "The classic red toadstool with white flecks, a fairy-tale icon of birch and pine woods that is beautiful but poisonous.\n\n• Forms a partnership with tree roots\n• Its red cap fades to orange as it ages\n• Never to be eaten, though it features in folklore")),
        .init(common: "European Hornet", scientific: "Vespa crabro", speciesId: "demo-hornet", realm: .animals, rarity: .uncommon, photo: "hornet", symbol: "ladybug.fill", category: "", size: "", entry: ""),
        .init(common: "European Robin", scientific: "Erithacus rubecula", speciesId: "gbif:2492462", realm: .animals, rarity: .common, photo: "robin", symbol: "bird.fill", category: String(localized: "Garden Sentinel"), size: String(localized: "~14 cm · ~18 g"), entry: String(localized: "A bold garden regular whose rusty-orange breast makes it one of the easiest birds to know, and one of the few that sings through winter.\n\n• Fiercely territorial, even toward its own reflection\n• Follows gardeners to catch turned-up worms\n• Sings at dawn, dusk and under street lamps")),
        .init(common: "Seven-spot Ladybird", scientific: "Coccinella septempunctata", speciesId: "demo-ladybird", realm: .animals, rarity: .common, photo: "ladybird", symbol: "ladybug.fill", category: "", size: "", entry: ""),
        .init(common: "Brown Marmorated Stink Bug", scientific: "Halyomorpha halys", speciesId: "demo-stink-bug", realm: .animals, rarity: .uncommon, photo: "stink-bug", symbol: "ladybug.fill", category: "", size: "", entry: ""),
        .init(common: "Red Fox", scientific: "Vulpes vulpes", speciesId: "demo-red-fox", realm: .animals, rarity: .uncommon, photo: "red-fox", symbol: "pawprint.fill", category: String(localized: "Twilight Prowler"), size: String(localized: "~70 cm · ~6 kg"), entry: String(localized: "An agile, clever hunter that has made itself at home from forest edges to city streets, most active at dusk and through the night.\n\n• Pounces on mice and voles with a high arcing leap\n• Uses its bushy tail for balance and warmth\n• Digs dens, called earths, in banks and under sheds")),
        .init(common: "Golden Eagle", scientific: "Aquila chrysaetos", speciesId: "demo-golden-eagle", realm: .animals, rarity: .legendary, photo: "golden-eagle", symbol: "bird.fill", category: String(localized: "Mountain Monarch"), size: String(localized: "~85 cm · ~4.5 kg"), entry: String(localized: "A powerful mountain monarch with a wingspan over two metres, hunting hares and grouse across open ground at breathtaking speed.\n\n• Pairs hold huge territories and return to the same cliff eyries\n• Can dive at well over 150 km/h\n• Named for the golden sheen on its neck feathers")),
        .init(common: "Grey Heron", scientific: "Ardea cinerea", speciesId: "demo-grey-heron", realm: .animals, rarity: .rare, photo: "grey-heron", symbol: "bird.fill", category: String(localized: "Patient Angler"), size: String(localized: "~95 cm · ~1.5 kg"), entry: String(localized: "A tall, patient angler that stands motionless in shallow water for long minutes before striking at a fish with lightning speed.\n\n• Nests high in tree colonies called heronries\n• Flies with its neck folded back in an S shape\n• Eats fish, frogs and even small mammals")),
        .init(common: "Great Tit", scientific: "Parus major", speciesId: "gbif:9705453", realm: .animals, rarity: .common, photo: "great-tit", symbol: "bird.fill", category: String(localized: "Feeder Acrobat"), size: String(localized: "~14 cm · ~19 g"), entry: String(localized: "A bold black-capped songbird with a bright yellow breast, quick to find a feeder and famous for its two-note teacher-teacher call.\n\n• Learns new feeding tricks from other birds\n• Stores seeds for the lean winter months\n• Nests in tree holes and nest boxes")),
        .init(common: "Eurasian Blue Tit", scientific: "Cyanistes caeruleus", speciesId: "gbif:2487879", realm: .animals, rarity: .common, photo: "blue-tit", symbol: "bird.fill", category: String(localized: "Tiny Acrobat"), size: String(localized: "~12 cm · ~11 g"), entry: String(localized: "A tiny, colourful acrobat that hangs upside down from the thinnest twigs while searching for insects and spiders.\n\n• Wears a blue cap that glows in ultraviolet light\n• Raises up to a dozen chicks in a single nest\n• Often visits garden feeders in winter flocks")),
        .init(common: "Wood Anemone", scientific: "Anemone nemorosa", speciesId: "gbif:3033263", realm: .plants, rarity: .common, photo: "wood-anemone", symbol: "leaf.fill", category: String(localized: "Spring Carpet"), size: String(localized: "~15 cm tall"), entry: String(localized: "A delicate white woodland flower that carpets the forest floor each spring before the trees above come into leaf.\n\n• Flowers close at night and in dull weather\n• Spreads very slowly through creeping roots\n• A sign of ancient, undisturbed woodland")),
        .init(common: "Lily-of-the-valley", scientific: "Convallaria majalis", speciesId: "gbif:7459480", realm: .plants, rarity: .common, photo: "lily-of-the-valley", symbol: "leaf.fill", category: String(localized: "Fragrant Bell"), size: String(localized: "~20 cm tall"), entry: String(localized: "A small woodland plant with arching sprays of white bell-shaped flowers and a sweet scent that signals the start of late spring.\n\n• Every part of the plant is poisonous\n• Spreads in dense patches through underground stems\n• Produces bright red berries in late summer")),
    ]

    private static let regionalSpecies: [RegionSpecies] = [
        .init(speciesId: "demo-stag-beetle", commonName: "Stag Beetle", scientificName: "Lucanus cervus", realm: .animals, rarity: .epic),
        .init(speciesId: "gbif:0-1", commonName: "Common Brimstone", scientificName: "Gonepteryx rhamni", realm: .animals, rarity: .common),
        .init(speciesId: "demo-garden-spider", commonName: "European Garden Spider", scientificName: "Araneus diadematus", realm: .animals, rarity: .common),
        .init(speciesId: "demo-peacock-butterfly", commonName: "Peacock Butterfly", scientificName: "Aglais io", realm: .animals, rarity: .common),
        .init(speciesId: "demo-hornet", commonName: "European Hornet", scientificName: "Vespa crabro", realm: .animals, rarity: .uncommon),
        .init(speciesId: "gbif:0-2", commonName: "Emperor Dragonfly", scientificName: "Anax imperator", realm: .animals, rarity: .uncommon),
        .init(speciesId: "demo-ladybird", commonName: "Seven-spot Ladybird", scientificName: "Coccinella septempunctata", realm: .animals, rarity: .common),
        .init(speciesId: "gbif:9705453", commonName: "Great Tit", scientificName: "Parus major", realm: .animals, rarity: .common),
        .init(speciesId: "gbif:3149879", commonName: "Colt's-foot", scientificName: "Tussilago farfara", realm: .plants, rarity: .common),
        .init(speciesId: "gbif:2487879", commonName: "Eurasian Blue Tit", scientificName: "Cyanistes caeruleus", realm: .animals, rarity: .common),
        .init(speciesId: "gbif:3033263", commonName: "Wood Anemone", scientificName: "Anemone nemorosa", realm: .plants, rarity: .common),
        .init(speciesId: "gbif:2542395", commonName: "Red Belted Conk", scientificName: "Fomitopsis pinicola", realm: .fungi, rarity: .common),
        .init(speciesId: "gbif:2492462", commonName: "European Robin", scientificName: "Erithacus rubecula", realm: .animals, rarity: .common),
        .init(speciesId: "gbif:2493052", commonName: "Willow Warbler", scientificName: "Phylloscopus trochilus", realm: .animals, rarity: .common),
        .init(speciesId: "gbif:8168319", commonName: "Fly Agaric", scientificName: "Amanita muscaria", realm: .fungi, rarity: .common),
        .init(speciesId: "gbif:5284884", commonName: "Norway Spruce", scientificName: "Picea abies", realm: .plants, rarity: .common),
        .init(speciesId: "gbif:2494422", commonName: "Common Chaffinch", scientificName: "Fringilla coelebs", realm: .animals, rarity: .common),
        .init(speciesId: "gbif:2882833", commonName: "Bilberry", scientificName: "Vaccinium myrtillus", realm: .plants, rarity: .common),
        .init(speciesId: "gbif:9515886", commonName: "Barn Swallow", scientificName: "Hirundo rustica", realm: .animals, rarity: .common),
        .init(speciesId: "gbif:7459480", commonName: "Lily-of-the-valley", scientificName: "Convallaria majalis", realm: .plants, rarity: .common),
        .init(speciesId: "gbif:2492606", commonName: "European Pied Flycatcher", scientificName: "Ficedula hypoleuca", realm: .animals, rarity: .common),
        .init(speciesId: "gbif:6065824", commonName: "Black-headed Gull", scientificName: "Chroicocephalus ridibundus", realm: .animals, rarity: .common),
        .init(speciesId: "gbif:2484596", commonName: "Goldcrest", scientificName: "Regulus regulus", realm: .animals, rarity: .common),
        .init(speciesId: "gbif:5285637", commonName: "Scots Pine", scientificName: "Pinus sylvestris", realm: .plants, rarity: .common),
        .init(speciesId: "gbif:9809229", commonName: "European Starling", scientificName: "Sturnus vulgaris", realm: .animals, rarity: .common),
        .init(speciesId: "gbif:2493129", commonName: "Sedge Warbler", scientificName: "Acrocephalus schoenobaenus", realm: .animals, rarity: .common),
        .init(speciesId: "gbif:3012167", commonName: "Rowan", scientificName: "Sorbus aucuparia", realm: .plants, rarity: .common),
        .init(speciesId: "gbif:7823145", commonName: "Common Coral Slime", scientificName: "Ceratiomyxa fruticulosa", realm: .protists, rarity: .rare),
        .init(speciesId: "gbif:8222574", commonName: "Bladder Wrack", scientificName: "Fucus vesiculosus", realm: .protists, rarity: .common),
        .init(speciesId: "gbif:8068867", commonName: "Tinder Bracket", scientificName: "Fomes fomentarius", realm: .fungi, rarity: .common),
        .init(speciesId: "gbif:2481139", commonName: "Herring Gull", scientificName: "Larus argentatus", realm: .animals, rarity: .common),
    ]

    private static let heldBackSpeciesId = "demo-stag-beetle"

    /// How one demo species is named and described in the interface language.
    private struct LocalText: Decodable {
        var name: String?, category: String?, size: String?, entry: String?
    }

    /// The interface language's part of `names.json` in the photos folder, keyed by English name. It lives beside the photos so that no demo text ships in the app's catalog; without it, or in English, the names above stand.
    private static let localTexts: [String: LocalText] = {
        guard let folder = ProcessInfo.processInfo.environment["LIVINGDEX_DEMO_PHOTOS"], let language = SpeciesEnricher.factLanguage,
              let data = try? Data(contentsOf: URL(fileURLWithPath: "\(folder)/names.json")),
              let table = try? JSONDecoder().decode([String: [String: LocalText]].self, from: data) else { return [:] }
        return table[language] ?? [:]
    }()

    static func localName(_ english: String) -> String { localTexts[english]?.name ?? english }

    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["LIVINGDEX_DEMO"] != nil
    }

    /// The requested screen route, if any (dex, profile, card, caught, nearby, reveal).
    static var route: String {
        ProcessInfo.processInfo.environment["LIVINGDEX_DEMO"] ?? ""
    }

    static func seedIfNeeded() {
        guard isEnabled, route != "onboarding" else { return }
        AppSettings.hasOnboarded = true
        seedRegionalCache()
        let store = CollectionStore.shared
        guard needsReseed(store) else { return }
        let progress = ProgressStore.shared
        let now = Date()
        let seeded = samples.enumerated().filter { route != "reveal" || $0.element.speciesId != heldBackSpeciesId }
        for (i, s) in seeded.reversed() {
            let capturedAt = now.addingTimeInterval(-Double(i / 2) * 86_400 - Double(i % 2) * 3600)
            let sighting = makeSighting(s, id: "demo-\(i)", capturedAt: capturedAt)
            let isNew = (try? store.save(sighting)) ?? false
            _ = try? progress.record(rarity: s.rarity, isNew: isNew, now: capturedAt)
        }
        MidgarLog.info("demo data seeded (\(seeded.count) species)", category: .persistence)
    }

    private static let withholdsStarKey = "demoSeededWithoutStar"

    /// True when the collection is empty or was seeded for a different route than this
    /// launch: the `reveal` route needs the Stag Beetle absent and every other route
    /// needs it present, so a relaunch on another route wipes and reseeds, while a
    /// relaunch on the same route keeps what is there.
    private static func needsReseed(_ store: CollectionStore) -> Bool {
        let withholds = route == "reveal"
        let defaults = UserDefaults.standard
        let isEmpty = ((try? store.dexCount()) ?? 0) == 0
        if !isEmpty && !withholds && !defaults.bool(forKey: withholdsStarKey) { return false }
        if !isEmpty { try? DatabaseManager.shared.eraseAllData() }
        defaults.set(withholds, forKey: withholdsStarKey)
        return true
    }

    /// The Stag Beetle's catch celebration, presented over the collection. The
    /// sighting is saved when the card is dismissed so the grid gains its tile live.
    @MainActor
    static func presentReveal(from presenter: UIViewController) {
        guard route == "reveal", let sample = samples.first(where: { $0.speciesId == heldBackSpeciesId }) else { return }
        let sighting = makeSighting(sample, id: "demo-reveal", capturedAt: Date())
        let image = photo(for: sample) ?? artwork(for: sample)
        let event = try? ProgressStore.shared.record(rarity: sample.rarity, isNew: true)
        let card = CardRevealViewController(sighting: sighting, image: image, isNewDexEntry: true, progress: event)
        card.modalPresentationStyle = .overFullScreen
        card.modalTransitionStyle = .crossDissolve
        presenter.present(card, animated: true)
        Task { @MainActor in
            while !card.isBeingDismissed && card.presentingViewController != nil {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            try? await Task.sleep(nanoseconds: 450_000_000)
            _ = try? CollectionStore.shared.save(sighting)
        }
    }

    private static func makeSighting(_ s: Sample, id: String, capturedAt: Date) -> Sighting {
        let image = photo(for: s) ?? artwork(for: s)
        let path = ImageStore.save(image, id: id) ?? ""
        let text = localTexts[s.common]
        return Sighting(
            id: id, speciesId: s.speciesId, commonName: localName(s.common), scientificName: s.scientific,
            realm: s.realm, rarity: s.rarity, confidence: 0.96,
            capturedAt: capturedAt, latitude: 60.17, longitude: 24.94,
            elevationMeters: 12, imagePath: path,
            pokedexEntry: text?.entry ?? s.entry, category: text?.category ?? s.category, typicalSize: text?.size ?? s.size, enriched: true)
    }

    /// Writes the curated Regional Dex for the Helsinki cell so Nearby opens
    /// fresh and offline, with the caught species interleaved among locked slots.
    private static func seedRegionalCache() {
        struct Entry: Codable { var species: [RegionSpecies]; var fetchedAt: Date }
        let cell = RegionStore.cacheKey(latitude: 60.1699, longitude: 24.9384, language: SpeciesEnricher.factLanguage)
        let named = regionalSpecies.map { species in
            var species = species
            species.commonName = species.commonName.map(localName)
            return species
        }
        guard let support = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true),
            let data = try? JSONEncoder().encode([cell: Entry(species: named, fetchedAt: Date())])
        else { return }
        try? data.write(to: support.appendingPathComponent("region-cache.json"), options: .atomic)
    }

    /// The Pro paywall over the Profile tab with live-looking store prices, for the App
    /// Review screenshots of the subscriptions (a simulator has no App Store to price them).
    @MainActor
    static func presentPaywall(from presenter: UIViewController) {
        PaywallPresenter.present(
            from: presenter, access: ProAccess(store: nil, entitlementStore: ProEntitlementStore(suiteName: "livingdex.demo")),
            reason: String(localized: "Every identification uses a credit."), fixedPlans: { demoPlans })
    }

    /// The two plans at their store prices, with no free trial (decision D22).
    @MainActor
    private static var demoPlans: [PaywallPlan] {
        PaywallPlan.assemble(from: ProPlanQuote.onSale([
            ProPlanQuote(product: .annual, displayPrice: "$29.99", price: 29.99, currencyCode: "USD", trialDays: nil),
            ProPlanQuote(product: .monthly, displayPrice: "$4.99", price: 4.99, currencyCode: "USD", trialDays: nil),
        ], campaign: .current(among: LivingDexPacks.proProductIDs)))
    }

    /// The photograph the `field` route shows in place of the live camera feed:
    /// `field-backdrop.jpg` in the photos folder, else the Stag Beetle.
    static func fieldBackdrop() -> UIImage? {
        guard let folder = ProcessInfo.processInfo.environment["LIVINGDEX_DEMO_PHOTOS"] else { return nil }
        return UIImage(contentsOfFile: "\(folder)/field-backdrop.jpg") ?? UIImage(contentsOfFile: "\(folder)/stag-beetle.jpg")
    }

    static func photo(for s: Sample) -> UIImage? {
        guard let folder = ProcessInfo.processInfo.environment["LIVINGDEX_DEMO_PHOTOS"] else { return nil }
        return UIImage(contentsOfFile: "\(folder)/\(s.photo).jpg")
    }

    /// A clean gradient tile with the species' symbol, used when no photo is supplied.
    private static func artwork(for s: Sample) -> UIImage {
        let size = CGSize(width: 600, height: 600)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let c = ctx.cgContext
            let top = s.rarity.color
            let bottom = top.withAlphaComponent(0.65)
            let colors = [top.cgColor, bottom.cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
            c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            let config = UIImage.SymbolConfiguration(pointSize: 260, weight: .semibold)
            if let sym = UIImage(systemName: s.symbol, withConfiguration: config)?.withTintColor(.white.withAlphaComponent(0.92), renderingMode: .alwaysOriginal) {
                let r = CGRect(x: (size.width - sym.size.width) / 2, y: (size.height - sym.size.height) / 2, width: sym.size.width, height: sym.size.height)
                sym.draw(in: r)
            }
        }
    }
}
#endif
