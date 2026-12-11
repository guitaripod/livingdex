import MidgarCommerce
import MidgarCommerceUI
import MidgarCore
import UIKit

/// Asks for an App Store rating at the end of a good moment (`docs/review-moments.md` in the monorepo): the reveal of a catch, once its card is dismissed. A new entry in the Dex is the peak and asks by itself; a catch that reached a level or was shared is a good moment, which asks when another came in the half hour before it; any other saved catch only adds to that momentum, and a sample photo carries nothing. `MidgarReviewPolicy` decides, and `MidgarReviewPrompter` asks after a beat, only while the Field is still on top with nothing over it, so the catch offer's paywall or another reveal wins.
///
/// The app never asked for a rating before the policy, so there is no earlier ask history to carry over.
@MainActor
enum ReviewPrompt {
    nonisolated static let policy = MidgarReviewPolicy(appID: LivingDexMidgar.appID)

    private static let prompter = MidgarReviewPrompter(policy: policy)

    /// Counts this launch and every return to the app as visits. Call it once at launch.
    static func start() {
        prompter.start()
    }

    /// Reports a purchase that failed, which holds the prompt back for a week.
    nonisolated static func notePurchaseFailure() {
        policy.notePurchaseFailure()
    }

    /// Reports a catch as its reveal closes onto `screen`.
    static func noteCatch(saved: Bool, isNew: Bool, leveledUp: Bool, shared: Bool, on screen: UIViewController) {
        guard let moment = catchMoment(saved: saved, isNew: isNew, leveledUp: leveledUp, shared: shared) else { return }
        prompter.note(moment, from: screen)
    }

    /// What a catch carries once its reveal closes: a new entry in the Dex is the peak; a level reached on the catch or a catch shared is good; any other saved catch only adds to the momentum; a sample photo, which is never saved, carries nothing.
    nonisolated static func catchMoment(saved: Bool, isNew: Bool, leveledUp: Bool, shared: Bool) -> MidgarReviewMoment? {
        guard saved else { return nil }
        if isNew {
            return .peak(.discovery)
        }
        if shared {
            return .good(.advocacy)
        }
        if leveledUp {
            return .good(.mastery)
        }
        return .minor(.discovery)
    }
}
