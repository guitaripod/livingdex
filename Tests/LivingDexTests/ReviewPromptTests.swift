import Foundation
import MidgarCommerce
import Testing
@testable import LivingDex

struct ReviewPromptTests {
    @Test func aNewEntryInTheDexIsThePeak() {
        #expect(ReviewPrompt.catchMoment(saved: true, isNew: true, leveledUp: false, shared: false) == .peak(.discovery))
        #expect(ReviewPrompt.catchMoment(saved: true, isNew: true, leveledUp: true, shared: true) == .peak(.discovery))
    }

    @Test func aSharedOrLevellingRepeatCatchIsGood() {
        #expect(ReviewPrompt.catchMoment(saved: true, isNew: false, leveledUp: false, shared: true) == .good(.advocacy))
        #expect(ReviewPrompt.catchMoment(saved: true, isNew: false, leveledUp: true, shared: false) == .good(.mastery))
    }

    @Test func anyOtherSavedCatchOnlyAddsToTheMomentum() {
        #expect(ReviewPrompt.catchMoment(saved: true, isNew: false, leveledUp: false, shared: false) == .minor(.discovery))
    }

    @Test func aSamplePhotoCarriesNothing() {
        #expect(ReviewPrompt.catchMoment(saved: false, isNew: true, leveledUp: true, shared: true) == nil)
    }

    @Test func aRepeatCatchThenALevelInTheSameHalfHourAsks() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = SteppedClock(start)
        let storage = MemoryStorage(MidgarReviewState(firstLaunch: start.addingTimeInterval(-86_400), sessions: 2))
        let policy = MidgarReviewPolicy(storage: storage, appVersion: "1.4", clock: { clock.now }, center: NotificationCenter())

        #expect(policy.noteMoment(.minor(.discovery)) == .hold(.momentTooSmall))
        clock.now = start.addingTimeInterval(8 * 60)
        #expect(policy.noteMoment(.good(.mastery)) == .prompt)
    }

    private final class SteppedClock: @unchecked Sendable {
        var now: Date

        init(_ now: Date) {
            self.now = now
        }
    }

    private final class MemoryStorage: MidgarReviewStorage, @unchecked Sendable {
        private let lock = NSLock()
        private var state: MidgarReviewState

        init(_ state: MidgarReviewState) {
            self.state = state
        }

        func load() -> MidgarReviewState {
            lock.lock()
            defer { lock.unlock() }
            return state
        }

        @discardableResult
        func save(_ state: MidgarReviewState) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            self.state = state
            return true
        }
    }
}
