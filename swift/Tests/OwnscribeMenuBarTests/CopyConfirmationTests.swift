import XCTest
@testable import OwnscribeMenuBar

final class CopyConfirmationTests: XCTestCase {
    func testTheConfirmationIsLongEnoughToBeSeenAndShortEnoughNotToLinger() {
        XCTAssertGreaterThanOrEqual(
            CopyConfirmation.duration, .seconds(1),
            "a checkmark gone in a few milliseconds is a confirmation nobody sees")
        XCTAssertLessThanOrEqual(
            CopyConfirmation.duration, .seconds(3),
            "a checkmark that lingers keeps claiming a copy the user may have since replaced")
    }

    func testAnUndisturbedWaitLastsTheWholeDurationThenReportsThatTheConfirmationMayBeCleared() async {
        let clock = ContinuousClock()
        var completed = false

        let elapsed = await clock.measure { completed = await CopyConfirmation.hold() }

        XCTAssertTrue(completed)
        XCTAssertGreaterThanOrEqual(
            elapsed, CopyConfirmation.duration - .milliseconds(100),
            "the views call hold() with nothing else: a wait shorter than the declared duration makes the checkmark vanish before it can be read")
        XCTAssertLessThan(elapsed, CopyConfirmation.duration + .seconds(1))
    }

    func testACancelledWaitReportsThatItMustNotClearAnything() async {
        let waiting = Task { await CopyConfirmation.hold() }
        waiting.cancel()

        let completed = await waiting.value

        XCTAssertFalse(
            completed,
            "SwiftUI cancels the previous .task(id:) the moment a second line is copied; if the cancelled wait still reported completion, it would clear the NEW line's checkmark at once. Measured in a scratch NSHostingView: with a swallowed cancellation the second checkmark was gone 0.3 s after its click, with the guard it held until its own timer")
    }
}

final class CopyConfirmationStateTests: XCTestCase {
    func testAFreshStateConfirmsNothing() {
        let state = CopyConfirmationState<String>()

        XCTAssertNil(state.target)
        XCTAssertFalse(state.isConfirmed("a"))
    }

    func testConfirmingMarksThatTargetAndNoOtherOne() {
        var state = CopyConfirmationState<String>()

        state.confirm("a")

        XCTAssertEqual(state.target, "a")
        XCTAssertTrue(state.isConfirmed("a"))
        XCTAssertFalse(state.isConfirmed("b"), "a checkmark for one meeting or line must not show on another")
    }

    func testConfirmingAnotherTargetReplacesTheFirstOne() {
        var state = CopyConfirmationState<String>()
        state.confirm("a")

        state.confirm("b")

        XCTAssertEqual(state.target, "b")
        XCTAssertFalse(state.isConfirmed("a"))
    }

    func testConfirmingTheSameTargetAgainIsADifferentStateSoItsTimerRestarts() {
        var state = CopyConfirmationState<String>()
        state.confirm("a")
        let afterTheFirstCopy = state

        state.confirm("a")

        XCTAssertEqual(state.target, afterTheFirstCopy.target)
        XCTAssertNotEqual(
            state, afterTheFirstCopy,
            ".task(id:) restarts only when its id changes. If a second copy of the same target left the state equal, the first copy's timer would clear the second checkmark early: click at 0 s and again at 1.4 s, and the checkmark vanishes at 1.5 s instead of 2.9 s")
    }

    func testClearingForgetsTheTarget() {
        var state = CopyConfirmationState<String>()
        state.confirm("a")

        state.clear()

        XCTAssertNil(state.target)
        XCTAssertFalse(state.isConfirmed("a"))
    }

    func testClearingIsADifferentStateSoTheRevertTaskNoticesIt() {
        var state = CopyConfirmationState<String>()
        state.confirm("a")
        let confirmed = state

        state.clear()

        XCTAssertNotEqual(state, confirmed)
    }

    func testCopyingAgainAfterAClearIsNeverEqualToAnEarlierConfirmation() {
        var state = CopyConfirmationState<String>()
        state.confirm("a")
        let first = state
        state.clear()

        state.confirm("a")

        XCTAssertNotEqual(state, first, "the serial must keep counting through a clear, or a stale task id could match a new copy")
    }
}
