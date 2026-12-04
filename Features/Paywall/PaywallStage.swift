import CoreGraphics
import Foundation
import ImageIO
import MidgarCommerceUI
import MidgarStage

/// How Living Dex's paywall hero looks on the stage every Midgar app shares (`MidgarHeroView`): the person's own
/// latest catches as a hand of cards, the light pouring out from behind the front photo in that photo's own
/// colours, with specks drifting up through it. A Dex with fewer catches than a hand needs is filled up with the
/// bundled sample photos, so the paywall at the end of the first run, where the starter is the only catch, still
/// opens on a full fan.
enum PaywallStage {
    static let look = MidgarHeroLook(
        atmosphere: .glow,
        palette: [0x33CC8C, 0x1F8F6B, 0xE8C15A, 0x7AD9A8].map { MidgarHeroColor(hex: $0) },
        motes: .dust,
        moteCount: 40,
        arrangement: .fan,
        lightFollowsCards: true,
        cardHeight: 0.88
    )

    /// The same look and catches at the top of the credit store.
    static var creditStore: MidgarPaywallStage {
        MidgarPaywallStage(look: look, cards: { await cards() })
    }

    /// The stage's height, the same as the fan of cards it took over from, so the plans start where they did.
    static let height: CGFloat = 140

    /// The most catches hung, and the fewest cards a hand is filled up to with samples.
    private static let handSize = 5
    private static let fullHand = 3
    /// The longest edge a card's photo is decoded at: sharp on a 3x screen at the size the stage shows it.
    private static let edge = 640
    /// A card's width over its height, the shape of the trading cards the app deals everywhere else.
    private static let shape = 0.76
    private static let corner = 0.085

    private static let queue = DispatchQueue(label: "cc.midgarcorp.livingdex.paywall-stage", qos: .userInitiated)

    /// The cards to hang, read and decoded off the main thread.
    static func cards(store: CollectionStore = .shared, bundle: Bundle = .main) async -> [MidgarHeroCard] {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: hand(store: store, bundle: bundle)) }
        }
    }

    /// The person's latest catches, newest in front, then sample photos of species they have not caught until the
    /// hand is full.
    private static func hand(store: CollectionStore, bundle: Bundle) -> [MidgarHeroCard] {
        let catches = (try? store.latestCatches(limit: handSize)) ?? []
        var cards = catches.compactMap { entry in
            ImageStore.resolve(entry.bestImagePath).flatMap { card(id: "catch." + entry.speciesId, at: $0) }
        }
        let caught = Set(catches.map(\.speciesId))
        for starter in StarterCatalog.all where cards.count < fullHand && !caught.contains(starter.speciesId) {
            guard let url = bundle.url(forResource: starter.photoResource, withExtension: "jpg"),
                  let sample = card(id: "sample." + starter.id, at: url)
            else { continue }
            cards.append(sample)
        }
        return cards
    }

    private static func card(id: String, at url: URL) -> MidgarHeroCard? {
        portrait(at: url).map { MidgarHeroCard(id: id, image: $0, corner: corner) }
    }

    /// Decodes the photo no larger than `edge` and redraws the middle of it in the card's shape as plain sRGB
    /// RGBA: a decoder hands back whatever byte layout the file had, and a camera's photo may be wide.
    private static func portrait(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: edge,
              ] as CFDictionary)
        else { return nil }
        let height = min(decoded.height, Int(Double(decoded.width) / shape))
        let width = Int(Double(height) * shape)
        guard width >= 16, height >= 16,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.interpolationQuality = .high
        let origin = CGPoint(x: -CGFloat(decoded.width - width) / 2, y: -CGFloat(decoded.height - height) / 2)
        context.draw(decoded, in: CGRect(origin: origin, size: CGSize(width: decoded.width, height: decoded.height)))
        return context.makeImage()
    }
}
