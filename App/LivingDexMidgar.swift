import Foundation
import MidgarBoardUI
import MidgarCommerce
import MidgarCore
import MidgarCredits
import MidgarOffers
import MidgarPortal
import MidgarUI

/// The composition root of everything Living Dex shares with the other Midgar apps: the Midgar ID, the gateway
/// client built on it, the purchase engine and the credit wallet, the gateway addresses of mako and the worker and the
/// log file. One instance lives for the whole process, so there is one identity.
final class LivingDexMidgar: Sendable {
    /// The registry slug: the `X-App-ID` of every Midgar service call.
    static let appID = "living-dex"

    /// The tenant mako and the worker resolve the app to. It is the id AICredits and the worker have always seen, so
    /// every existing credit balance keeps its owner.
    static let tenantID = "livingdex"

    /// The bundle id the registry holds for the App Store record.
    static let bundleID = "com.guitaripod.livingdex"

    /// The log file name, kept from the retired per-app logger so the `ios-device-logs` workflow still finds it.
    static let logFileName = "livingdex.log"

    /// mako behind the gateway: `/v1/intelligence/` is stripped and the rest reaches mako's own routes, so
    /// `<this>/v1/credits/balance` is mako's `/v1/credits/balance`.
    static let intelligenceURL = MidgarHTTPConfiguration.defaultBaseURL.appendingPathComponent("v1/intelligence")

    /// The longest a call waits for the Midgar ID's access token before it goes without.
    static let tokenWait: Duration = .seconds(2)

    static let shared = LivingDexMidgar()

    /// The Midgar ID client. Minted on first launch, attached on every later one, shared through the keychain group.
    let identity: MidgarIdentity

    /// The gateway client that carries the Midgar ID's bearer token, for the portal's "Your Midgar".
    let account: MidgarHTTPClient

    /// The purchase engine for Living Dex Pro and the credit packs: StoreKit 2 with the Midgar ID as `appAccountToken`.
    /// Nil in a test host or a demo capture, which must not reach the ledger.
    let store: MidgarStore?

    /// The wallet behind the credit packs: the balance, the purchase and the credit on the Midgar ID, with the old
    /// AICredits api key as the legacy key so the balance from before the move stays linked. Nil where `store` is.
    let credits: MidgarCredits?

    private init() {
        let configuration = MidgarHTTPConfiguration(appID: Self.appID)
        let identity = MidgarIdentity(httpConfiguration: configuration, bundleID: Self.bundleID)
        self.identity = identity
        let account = MidgarHTTPClient(configuration: identity.authorizing(configuration))
        self.account = account
        let commerce = Self.makeCommerce(identity: identity, account: account, configuration: configuration)
        store = commerce?.store
        credits = commerce?.credits
    }

    /// Builds the store and the wallet on it, or nothing where the app reaches no Midgar service. The wallet takes the
    /// plain configuration, because it authorizes its own requests: the legacy key and the Midgar token travel in
    /// different headers.
    private static func makeCommerce(
        identity: MidgarIdentity,
        account: MidgarHTTPClient,
        configuration: MidgarHTTPConfiguration
    ) -> (store: MidgarStore, credits: MidgarCredits)? {
        guard reachesMidgarServices else { return nil }
        let store = MidgarStore(configuration: LivingDexPacks.storeConfiguration(), identity: identity, http: account)
        let credits = MidgarCredits(
            configuration: LivingDexPacks.creditsConfiguration(),
            http: configuration,
            identity: identity,
            purchasing: store,
            legacyAPIKey: { await AICreditsManager.shared.legacyAPIKey() }
        )
        return (store, credits)
    }

    /// The gateway client for the worker, whose calls give up after `timeout` seconds.
    static func workerGateway(timeout: TimeInterval) -> LivingDexGateway {
        gateway(timeout: timeout)
    }

    private static func gateway(timeout: TimeInterval) -> LivingDexGateway {
        LivingDexGateway(
            client: MidgarHTTPClient(
                configuration: MidgarHTTPConfiguration(appID: tenantID, timeout: timeout)))
    }

    /// The `X-Midgar-Token` header for a call to mako, which is how mako links the legacy api key to the Midgar ID,
    /// or nothing when the identity cannot answer within `tokenWait` or the host reaches no Midgar service. A call
    /// never waits on or fails for the token.
    func midgarTokenHeaders() async -> [String: String] {
        guard Self.reachesMidgarServices else { return [:] }
        return await identity.midgarTokenHeader(within: Self.tokenWait).map { [$0.name: $0.value] } ?? [:]
    }

    /// The portal configuration of Settings: the authorized client, so "Your Midgar" shows what the person owns in
    /// the other apps and a cross-sell skips an app they already use.
    var portalConfig: MidgarPortal.MidgarConfig {
        MidgarPortal.MidgarConfig(placement: "settings", account: Self.reachesMidgarServices ? account : nil)
    }

    /// Opens the log file. Call first thing at launch so nothing before the rest of the setup is lost.
    static func configureLogging() {
        MidgarLog.configure(fileName: logFileName)
        removeRetiredLogArchive()
    }

    /// Deletes `livingdex.previous.log`, the archive the retired per-app logger left. MidgarLog rotates into numbered
    /// archives, so nothing writes or reads the old name any more.
    private static func removeRetiredLogArchive() {
        guard let library = try? FileManager.default.url(
            for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        else { return }
        try? FileManager.default.removeItem(
            at: library.appendingPathComponent("Logs/livingdex.previous.log"))
    }

    /// Configures anonymous signals for the portal and starts the Midgar ID in the background, so the app holds one
    /// before mako is first asked to link it. Call once at launch. A test host or a demo capture talks to no Midgar
    /// service.
    @MainActor
    func start() {
        MidgarOffers.configure(slug: Self.appID, shop: store)
        guard Self.reachesMidgarServices else {
            MidgarLog.info("Midgar services not started: test host or demo", category: .auth)
            return
        }
        MidgarCrashReplyBanner.install()
        MidgarBugBoard.install(client: account, wording: .problem) { [store] in await store?.purchaseSummary }
        MidgarSignals.configure(configuration: MidgarHTTPConfiguration(appID: Self.appID))
        let identity = identity
        Task {
            do {
                _ = try await identity.midgarId
                MidgarLog.info("Midgar ID ready", category: .auth)
            } catch {
                MidgarLog.info("Midgar ID not available yet: \(error)", category: .auth)
            }
        }
    }

    /// False inside an XCTest or Swift Testing host and in a DEBUG demo capture, which must not mint identities or
    /// send anything to the production services.
    static var reachesMidgarServices: Bool {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return false }
        #if DEBUG
        if DemoSeeder.isEnabled { return false }
        #endif
        return true
    }
}
