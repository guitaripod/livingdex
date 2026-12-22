import Foundation
import LivingDexCore
import MidgarCore

/// Real, grounded context for a captured species from the Living Dex domain
/// Worker: a rarity tier computed from GBIF occurrence density near the sighting,
/// plus a short Wikipedia summary used to ground narration. Best-effort — a
/// timeout or failure leaves the on-device candidate's own values intact.
struct SpeciesEnrichment: Sendable {
    var rarity: Rarity
    /// GBIF taxon key of the confirmed species, when the Worker resolved one. Lets
    /// a cloud "sci:" capture adopt the canonical "gbif:<taxonKey>" id so it fills
    /// its (gbif-keyed) Regional Dex slot instead of orphaning in an unmatchable id.
    var taxonKey: Int?
    var scientificName: String?
    var commonName: String?
    var summary: String?
    var iucnCategory: String?
    /// The name in the interface language, nil when the app runs in English or no source knows one.
    var localName: String? = nil

    /// The single common-name adoption rule shared by the capture and heal paths:
    /// take a name only when the enrichment confirms the same species
    /// (case-insensitive scientific-name match) and the name is non-empty; otherwise
    /// keep the caller's current name unchanged. The local name wins. Without one, an
    /// interface in another language keeps the name it has, which the vision model
    /// gave in that language, because the enrichment's `commonName` is then English.
    func adoptedCommonName(
        current commonName: String, scientificName: String, language: String? = SpeciesEnricher.factLanguage
    ) -> String {
        guard let sci = self.scientificName, sci.caseInsensitiveCompare(scientificName) == .orderedSame else { return commonName }
        if let localName, !localName.isEmpty { return localName }
        let hasOwnName = !commonName.isEmpty && commonName.caseInsensitiveCompare(scientificName) != .orderedSame
        if language != nil, hasOwnName { return commonName }
        guard let candidate = self.commonName, !candidate.isEmpty else { return commonName }
        return candidate
    }
}

/// The outcome of asking the worker to ground a candidate against GBIF.
/// The distinction matters for correctness: `unresolved` means GBIF actively
/// rejected the name (a likely hallucination — must NOT be minted), while
/// `unavailable` means we couldn't reach the service (offline/timeout — mint
/// provisionally and heal on a later card open).
enum EnrichmentResult: Sendable {
    case resolved(SpeciesEnrichment)
    case unresolved
    case unavailable
}

final class SpeciesEnricher: Sendable {
    static let shared = SpeciesEnricher()

    static let timeout: TimeInterval = 3.5

    private let gateway: LivingDexGateway

    init(gateway: LivingDexGateway = LivingDexMidgar.workerGateway(timeout: SpeciesEnricher.timeout)) {
        self.gateway = gateway
    }

    func enrich(candidate: SpeciesCandidate, context: CaptureContext) async -> EnrichmentResult {
        let data: Data
        do throws(MidgarHTTPError) {
            data = try await gateway.fetchFromWorker("v1/enrich", query: Self.query(for: candidate, context: context))
        } catch {
            return Self.result(for: error, candidate: candidate)
        }
        do {
            let decoded = try JSONDecoder().decode(EnrichResponse.self, from: data)
            guard let rarity = Rarity(rawValue: decoded.rarity) else { return .unavailable }
            MidgarLog.info("enriched \(candidate.commonName) -> \(rarity.rawValue)", category: .identify)
            return .resolved(SpeciesEnrichment(
                rarity: rarity,
                taxonKey: decoded.taxonKey,
                scientificName: decoded.factSheet.scientificName,
                commonName: decoded.factSheet.commonName,
                summary: decoded.factSheet.summary,
                iucnCategory: decoded.factSheet.iucnCategory,
                localName: decoded.factSheet.localName))
        } catch {
            MidgarLog.notice("enrich failed: \(error.localizedDescription)", category: .identify)
            return .unavailable
        }
    }

    private static func query(for candidate: SpeciesCandidate, context: CaptureContext) -> [URLQueryItem] {
        var items = [URLQueryItem(name: "name", value: candidate.scientificName)]
        if let key = gbifKey(from: candidate.speciesId) {
            items.append(URLQueryItem(name: "taxonKey", value: key))
        }
        if let lat = context.latitude, let lng = context.longitude {
            items.append(URLQueryItem(name: "lat", value: String(coarsened(lat))))
            items.append(URLQueryItem(name: "lng", value: String(coarsened(lng))))
        }
        if let language = factLanguage {
            items.append(URLQueryItem(name: "lang", value: language))
        }
        return items
    }

    /// The language the worker names species in: the interface language, or none in English, which is what the worker answers in by itself.
    static var factLanguage: String? {
        factLanguage(for: Bundle.main.preferredLocalizations.first ?? "en")
    }

    static func factLanguage(for localization: String) -> String? {
        localization == "en" || localization.hasPrefix("en-") || localization == "Base" ? nil : localization
    }

    /// The worker answers 404 with a plain `{"error": "unresolved species"}` when GBIF rejects the name, which carries
    /// no error code. The gateway's own 404s (an unknown route or service) carry a code, so they mean the worker was
    /// never asked and must not reject a species.
    private static func result(for error: MidgarHTTPError, candidate: SpeciesCandidate) -> EnrichmentResult {
        if case .notFound(let code) = error, code == nil {
            MidgarLog.notice("enrich unresolved: \(candidate.scientificName)", category: .identify)
            return .unresolved
        }
        MidgarLog.notice("enrich failed: \(error.localizedDescription)", category: .identify)
        return .unavailable
    }

    /// Rounds a coordinate to 0.1° (about 11 km). Rarity is judged over a 150 km radius, so
    /// anything finer would only reveal more about where the player stands.
    static func coarsened(_ degrees: Double) -> Double {
        (degrees * 10).rounded() / 10
    }

    static func gbifKey(from speciesId: String) -> String? {
        guard speciesId.hasPrefix("gbif:") else { return nil }
        return String(speciesId.dropFirst("gbif:".count))
    }

    private struct EnrichResponse: Decodable {
        var rarity: String
        var taxonKey: Int?
        var factSheet: FactSheet
        struct FactSheet: Decodable {
            var scientificName: String?
            var commonName: String?
            var summary: String?
            var iucnCategory: String?
            var localName: String?
        }
    }
}
