import XCTest
@testable import OwnscribeMenuBar

@MainActor
final class PipelineSettlementTests: XCTestCase {
    private let directory = URL(fileURLWithPath: "/tmp/settlement-meeting")
    private let processing = AppState.Phase.processing(step: "transcribing", fraction: 0.5)
    private let recording = AppState.Phase.recording(startedAt: Date(timeIntervalSince1970: 0))

    private func settle(
        _ phase: AppState.Phase,
        failure: String? = nil,
        others: Bool = false,
        deferred: String? = nil
    ) -> AppState.PipelineSettlement {
        AppState.pipelineSettlement(
            currentPhase: phase,
            directory: directory,
            failure: failure,
            otherPipelinesInFlight: others,
            deferredFailure: deferred)
    }

    func testTheLastPipelineToFinishDeclaresTheWorkDone() {
        XCTAssertEqual(settle(processing), .init(phase: .done(directory: directory), deferredFailure: nil))
    }

    func testTheLastPipelineToFailShowsItsFailure() {
        XCTAssertEqual(settle(processing, failure: "boom"), .init(phase: .failed("boom"), deferredFailure: nil))
    }

    func testAnEarlierFailureSurfacesWhenTheLastPipelineSucceeds() {
        XCTAssertEqual(
            settle(processing, deferred: "earlier"),
            .init(phase: .failed("earlier"), deferredFailure: nil))
    }

    func testTheLastFailureWinsOverAnEarlierOne() {
        XCTAssertEqual(
            settle(processing, failure: "later", deferred: "earlier"),
            .init(phase: .failed("later"), deferredFailure: nil))
    }

    func testAPipelineEndingBesideAnotherChangesNoPhase() {
        XCTAssertEqual(settle(processing, others: true), .init(phase: nil, deferredFailure: nil))
    }

    func testAFailureBesideAnotherPipelineIsRememberedNotShown() {
        XCTAssertEqual(settle(processing, failure: "boom", others: true), .init(phase: nil, deferredFailure: "boom"))
    }

    func testAnythingEndingDuringARecordingLeavesTheRecordingPhaseAlone() {
        XCTAssertEqual(settle(recording), .init(phase: nil, deferredFailure: nil))
        XCTAssertEqual(settle(recording, failure: "boom"), .init(phase: nil, deferredFailure: "boom"))
    }

    func testARememberedFailureSurvivesAnUneventfulEnd() {
        XCTAssertEqual(settle(recording, deferred: "earlier"), .init(phase: nil, deferredFailure: "earlier"))
        XCTAssertEqual(settle(processing, others: true, deferred: "earlier"), .init(phase: nil, deferredFailure: "earlier"))
    }

    func testACancelledPipelineEndingAfterTheUserWentIdleShowsNothing() {
        XCTAssertEqual(settle(.idle, failure: "terminated"), .init(phase: nil, deferredFailure: nil))
        XCTAssertEqual(settle(.idle, failure: "terminated", others: true), .init(phase: nil, deferredFailure: nil))
    }

    func testATerminalPhaseIsNeverRewritten() {
        XCTAssertEqual(settle(.done(directory: directory), failure: "late"), .init(phase: nil, deferredFailure: nil))
        XCTAssertEqual(settle(.failed("first"), failure: "late"), .init(phase: nil, deferredFailure: nil))
    }
}

final class MuteOwnershipRuleTests: XCTestCase {
    private func owns(_ requested: Bool, accepted: Bool, readback: Bool?, before: Bool = false) -> Bool {
        MuteOwnership.ownsMute(
            afterRequestingMuted: requested,
            setAccepted: accepted,
            hardwareReadback: readback,
            previouslyOwned: before)
    }

    func testAMuteThatLandedAndReadsBackIsOwned() {
        XCTAssertTrue(owns(true, accepted: true, readback: true))
    }

    func testAMuteTheDeviceAcceptedIsOwnedWhateverTheReadbackSays() {
        XCTAssertTrue(owns(true, accepted: true, readback: nil))
        XCTAssertTrue(owns(true, accepted: true, readback: false))
    }

    func testARefusedMuteOnALiveMicIsNotOwned() {
        XCTAssertFalse(owns(true, accepted: false, readback: false))
    }

    func testARefusedMuteWithAnUnreadableDeviceKeepsWhatWasKnown() {
        XCTAssertTrue(owns(true, accepted: false, readback: nil, before: true))
        XCTAssertFalse(owns(true, accepted: false, readback: nil, before: false))
    }

    func testAVerifiedUnmuteReleasesOwnership() {
        XCTAssertFalse(owns(false, accepted: true, readback: false, before: true))
    }

    func testARefusedUnmuteOnAMutedMicIsOwnedEvenWhenItStartedAsSomeoneElsesMute() {
        XCTAssertTrue(owns(false, accepted: false, readback: true, before: false))
    }

    func testAnAcceptedUnmuteTheDeviceCannotConfirmKeepsOwnership() {
        XCTAssertTrue(owns(false, accepted: true, readback: nil, before: true))
    }
}
