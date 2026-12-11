import XCTest
@testable import OwnscribeMenuBar

@MainActor
final class MuteWarningStateTests: XCTestCase {
    func testAFailedMuteOutsideARecordingMakesNoClaimAboutTheRecording() {
        let device = ScriptedMuteDevice()
        device.refuseSet = true
        let state = SliceDTestState.make(muteDevice: device)

        state.toggleMasterMute()

        XCTAssertEqual(state.muteIndicator, .mutedUnverified)
        XCTAssertEqual(state.muteWarningContent?.headline, "Coupure non confirmée.")
        XCTAssertFalse(try XCTUnwrap(state.muteWarning).contains("enregistr"))
    }

    func testAFailedMuteDuringARecordingWithNoMicCaptureNeverClaimsTheVoiceIsNotRecorded() async throws {
        let device = ScriptedMuteDevice()
        device.refuseSet = true
        let state = SliceDTestState.make(muteDevice: device)
        await state.toggleRecording()
        XCTAssertTrue(state.isRecording)

        state.toggleMasterMute()

        let warning = try XCTUnwrap(state.muteWarning)
        XCTAssertTrue(warning.contains("peuvent encore vous entendre"), warning)
        XCTAssertFalse(
            warning.contains("n’est pas enregistrée"),
            "no mic capture is live here, so the local fallback muted nothing in the recording: \(warning)")
    }

    func testABluetoothDeviceAddsItsNote() {
        let device = ScriptedMuteDevice()
        device.bluetooth = true
        device.refuseSet = true
        let state = SliceDTestState.make(muteDevice: device)

        state.toggleMasterMute()

        XCTAssertTrue(try XCTUnwrap(state.muteWarning).contains("Bluetooth"))
    }

    func testAFailedUnmuteReadsAsAFailedUnmuteAndStillRaisesTheWarning() {
        let device = ScriptedMuteDevice()
        let state = SliceDTestState.make(muteDevice: device)
        state.toggleMasterMute()
        XCTAssertEqual(state.muteIndicator, .mutedVerified)
        XCTAssertNil(state.muteWarning)
        device.refuseSet = true

        state.toggleMasterMute()

        XCTAssertEqual(state.muteWarningContent?.headline, "Réactivation non confirmée.")
    }

    func testASuccessfulToggleClearsTheWarning() {
        let device = ScriptedMuteDevice()
        device.refuseSet = true
        let state = SliceDTestState.make(muteDevice: device)
        state.toggleMasterMute()
        XCTAssertNotNil(state.muteWarning)
        device.refuseSet = false

        state.toggleMasterMute()
        state.toggleMasterMute()

        XCTAssertNil(state.muteWarning)
        XCTAssertNil(state.muteWarningContent)
    }

    func testTheOutcomeOfTheMasterMuteCarriesTheFailureThatFeedsTheWording() {
        let device = ScriptedMuteDevice()
        device.bluetooth = true
        device.refuseSet = true

        let outcome = applyMasterMute(true, device: device, settle: { _ in }) { _ in }

        XCTAssertEqual(outcome.failure, MuteFailure(requestedMuted: true, isBluetoothDevice: true))
        XCTAssertNotNil(outcome.warning)
        XCTAssertTrue(outcome.warning?.contains("Coupure non confirmée.") == true)
    }

    func testASuccessfulMuteCarriesNoFailure() {
        let outcome = applyMasterMute(true, device: ScriptedMuteDevice(), settle: { _ in }) { _ in }

        XCTAssertNil(outcome.failure)
        XCTAssertNil(outcome.warning)
    }
}

final class SliceDAppStateWiringTests: XCTestCase {
    private func appState() throws -> String { try SourceGuard.text("AppState.swift") }

    func testTheWarningReadsTheLiveRecordingAndTheLiveLocalMicMuteEveryTimeItIsDisplayed() throws {
        let state = try appState()
        let live = try SourceGuard.block(after: "private var liveRecordingMuteState: MuteRecordingState", in: state)
        let getter = try SourceGuard.block(after: "var muteWarningContent: MuteWarning?", in: state)

        XCTAssertTrue(
            live.contains("isLive: recordingController.isRecording"),
            "no test can build a live mic capture without touching the input device, so the arguments that decide the one claim about the voice are pinned here")
        XCTAssertTrue(live.contains("micLocallyMuted: recordingController.isLocalMicMuted"))
        XCTAssertTrue(getter.contains("MuteWording.warning(for: $0, recording: liveRecordingMuteState)"), "the wording is recomputed on every read from the live state")
    }

    func testNothingAboutTheRecordingIsFrozenWhenTheMuteIsAttempted() throws {
        let state = try appState()

        XCTAssertFalse(state.contains("MuteWarningContext"), "a snapshot taken at toggle time outlives its recording: recording 2 would repeat recording 1's claim that the voice is not recorded")
        XCTAssertFalse(state.contains("voiceMutedInRecording"))
        XCTAssertFalse(state.contains("localMicMuted:"))
        XCTAssertTrue(state.contains("private var muteFailure: MuteFailure?"), "only the failure itself is remembered")
        XCTAssertEqual(
            state.components(separatedBy: "muteFailure = ").count - 1, 3,
            "the failure is stored on toggle, on a failed restore, and cleared on a successful restore; each assignment names no recording state")
    }

    func testTheWordingIsRecomputedFromThePhaseAtDisplayTimeNotFrozenAtToggleTime() throws {
        XCTAssertTrue(
            try appState().contains("muteFailure.map { MuteWording.warning(for: $0, recording: liveRecordingMuteState) }"),
            "a warning raised during a recording must stop describing it once the recording stops")
    }

    func testTheDefaultClockIsTheSystemOneBecauseEveryTestInjectsItsOwn() throws {
        XCTAssertTrue(
            try appState().contains("self.clock = clock ?? SystemRecordingClock()"),
            "every test injects a fake clock, so a no-op default would pass the whole suite while the menu bar chrono stood still")
    }

    func testEveryPhaseChangeGoesThroughTheClockSync() throws {
        let didSet = try SourceGuard.block(after: "public private(set) var phase: Phase = .idle", in: try appState())

        XCTAssertTrue(didSet.contains("syncClock(from: oldValue)"), "the phase is the single place a recording starts or ends, silence timeout and failures included")
    }

    func testTheCloseOfTheWindowAndTheQuitPathStillRestoreTheMicBeforeTheAppGoes() throws {
        XCTAssertTrue(try appState().contains("NSApplication.willTerminateNotification"))
    }
}

final class PopoverChipMetricsTests: XCTestCase {
    func testTheCopiedWordNeverClipsInAShortLabel() {
        let copiedOnly = PopoverChipMetrics.width(idleLabel: "a", copiedLabel: "Copié")

        XCTAssertGreaterThan(copiedOnly, PopoverChipMetrics.width(forCharacters: 1), "Copié is wider than one monospaced character")
    }

    func testTheWidthDoesNotChangeWhenALongIdentifierSaysCopie() {
        let long = "2026-11-26_1130_revue-plan-bascule"

        XCTAssertEqual(
            PopoverChipMetrics.width(idleLabel: long, copiedLabel: "Copié"),
            PopoverChipMetrics.width(forCharacters: long.count), accuracy: 0.5,
            "the meta line must not reflow under the pointer when the chip confirms")
    }

    func testTheChipIsAtLeastTwentyFourPointsHighAsAPointerTarget() {
        XCTAssertGreaterThanOrEqual(PopoverChipMetrics.height, 24)
    }
}
