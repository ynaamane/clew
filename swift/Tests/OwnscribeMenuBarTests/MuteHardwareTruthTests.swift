import XCTest
@testable import OwnscribeCapture
@testable import OwnscribeMenuBar

private final class TruthMuteDevice: AudioMuteDevice {
    enum Readback {
        case truth
        case unreadable
        case alwaysUnmuted
    }

    var hardwareMuted = false
    var refuseUnmute = false
    var refuseMute = false
    var readback = Readback.truth
    var setCalls: [Bool] = []

    func isBluetooth() -> Bool { false }

    func setInputMute(_ muted: Bool) -> Bool {
        setCalls.append(muted)
        if muted && refuseMute { return false }
        if !muted && refuseUnmute { return false }
        hardwareMuted = muted
        return true
    }

    func readInputMute() -> Bool? {
        switch readback {
        case .truth: return hardwareMuted
        case .unreadable: return nil
        case .alwaysUnmuted: return false
        }
    }

    func nominalSampleRate() -> Double? { nil }
}

@MainActor
final class MuteHardwareTruthTests: XCTestCase {
    private func makeState(_ device: TruthMuteDevice) -> AppState {
        SliceDTestState.make(muteDevice: device)
    }

    func testQuitRetriesTheUnmuteWhenAnEarlierUnmuteWasRefusedAndTheMicIsStillMuted() {
        let device = TruthMuteDevice()
        let state = makeState(device)
        state.toggleMasterMute()
        XCTAssertTrue(device.hardwareMuted, "precondition: the app muted the hardware")
        device.refuseUnmute = true
        state.toggleMasterMute()
        XCTAssertTrue(device.hardwareMuted, "precondition: the device refused the unmute")
        device.refuseUnmute = false

        state.restoreUnmutedOnQuit()

        XCTAssertFalse(
            device.hardwareMuted,
            "A refused unmute must not end the app's duty to restore: the display flag said 'live', so quit skipped the retry and left the mic muted for every other app")
    }

    func testQuitRetriesTheUnmuteWhenTheRefusedUnmuteCouldNotBeReadBackEither() {
        let device = TruthMuteDevice()
        let state = makeState(device)
        state.toggleMasterMute()
        XCTAssertTrue(device.hardwareMuted, "precondition: the app muted the hardware")
        device.refuseUnmute = true
        device.readback = .unreadable
        state.toggleMasterMute()
        XCTAssertTrue(device.hardwareMuted, "precondition: the device refused the unmute and cannot say so")
        XCTAssertFalse(state.isMuted, "precondition: nothing readable says the mic is still muted, so the display reads live")
        device.refuseUnmute = false
        device.readback = .truth

        state.restoreUnmutedOnQuit()

        XCTAssertFalse(
            device.hardwareMuted,
            "The app muted this mic and its unmute never landed: an unreadable device is not proof that the mic is live, so quit must try again whatever the display says")
    }

    func testARefusedUnmuteWhileTheHardwareIsStillMutedIsNeverShownAsLive() {
        let device = TruthMuteDevice()
        let state = makeState(device)
        state.toggleMasterMute()
        device.refuseUnmute = true

        state.toggleMasterMute()

        XCTAssertEqual(
            state.muteIndicator, .mutedUnverified,
            "The hardware still reads muted: 'Micro actif' would tell the user they are heard when they are not")
        XCTAssertTrue(state.isMuted)
        XCTAssertEqual(state.muteWarningContent?.headline, "Réactivation non confirmée.")
    }

    func testTheNextToggleAfterARefusedUnmuteRetriesTheUnmuteInsteadOfRequestingAMute() {
        let device = TruthMuteDevice()
        let state = makeState(device)
        state.toggleMasterMute()
        device.refuseUnmute = true
        state.toggleMasterMute()
        device.refuseUnmute = false

        state.toggleMasterMute()

        XCTAssertFalse(device.hardwareMuted, "the retry must reach the hardware")
        XCTAssertEqual(state.muteIndicator, .notMuted)
        XCTAssertNil(state.muteWarning)
    }

    func testAMuteThatTheDeviceAcceptedButCouldNotReadBackIsStillRestoredOnQuit() {
        let device = TruthMuteDevice()
        device.readback = .unreadable
        let state = makeState(device)

        state.toggleMasterMute()

        XCTAssertTrue(device.hardwareMuted, "precondition: the set landed")
        XCTAssertEqual(state.muteIndicator, .mutedUnverified, "precondition: the readback could not confirm it")
        device.readback = .truth

        state.restoreUnmutedOnQuit()

        XCTAssertFalse(
            device.hardwareMuted,
            "Ownership was only claimed when the readback verified, so a mute the app itself issued was left on at quit")
    }

    func testAMuteWhoseReadbackLiesUnmutedIsStillRestoredOnQuit() {
        let device = TruthMuteDevice()
        device.readback = .alwaysUnmuted
        let state = makeState(device)

        state.toggleMasterMute()
        XCTAssertTrue(device.hardwareMuted, "precondition: the set landed although the readback says otherwise")
        device.setCalls = []

        state.restoreUnmutedOnQuit()

        XCTAssertEqual(
            device.setCalls, [false],
            "The known Bluetooth bug lands the mute where the readback does not look; the unmute on quit is the only thing that can undo it")
    }

    func testAMuteTheDeviceRefusedLeavesNothingToRestore() {
        let device = TruthMuteDevice()
        device.refuseMute = true
        let state = makeState(device)
        state.toggleMasterMute()
        device.setCalls = []

        state.restoreUnmutedOnQuit()

        XCTAssertTrue(device.setCalls.isEmpty, "nothing was muted by this app, so quit must not write to the hardware")
    }

    func testQuitAfterAVerifiedUnmuteDoesNotTouchTheHardware() {
        let device = TruthMuteDevice()
        let state = makeState(device)
        state.toggleMasterMute()
        state.toggleMasterMute()
        device.setCalls = []

        state.restoreUnmutedOnQuit()

        XCTAssertTrue(device.setCalls.isEmpty)
    }

    func testAMuteLiftedBehindTheAppsBackIsNoticedByTheNextHotkeyPress() {
        let device = TruthMuteDevice()
        let state = makeState(device)
        state.toggleMasterMute()
        XCTAssertEqual(state.muteIndicator, .mutedVerified)
        device.hardwareMuted = false

        state.toggleMasterMute()

        XCTAssertTrue(
            device.hardwareMuted,
            "The cached flag still said muted, so the press requested an unmute of a live mic and the user needed two presses to actually mute")
        XCTAssertEqual(state.muteIndicator, .mutedVerified)
    }

    func testRefreshingFromTheHardwareDropsAMuteThatWasLiftedElsewhere() {
        let device = TruthMuteDevice()
        let state = makeState(device)
        state.toggleMasterMute()
        device.hardwareMuted = false

        state.refreshMuteStateFromHardware()

        XCTAssertFalse(state.isMuted)
        XCTAssertEqual(state.muteIndicator, .notMuted, "'Micro coupé, vérifié' must not outlive the mute it verified")
    }

    func testRefreshingFromTheHardwareShowsAMuteSetElsewhere() {
        let device = TruthMuteDevice()
        let state = makeState(device)
        device.hardwareMuted = true

        state.refreshMuteStateFromHardware()

        XCTAssertTrue(state.isMuted)
        XCTAssertEqual(state.muteIndicator, .mutedVerified)
    }

    func testRefreshingFromTheHardwareLeavesAnUnverifiedLocalMuteAlone() {
        let device = TruthMuteDevice()
        device.refuseMute = true
        let state = makeState(device)
        state.toggleMasterMute()
        XCTAssertEqual(state.muteIndicator, .mutedUnverified, "precondition: only the local fallback muted")

        state.refreshMuteStateFromHardware()

        XCTAssertTrue(state.isMuted, "the hardware is live by design here; the display carries the local mute")
        XCTAssertEqual(state.muteIndicator, .mutedUnverified)
    }

    func testRefreshingFromAnUnreadableDeviceChangesNothing() {
        let device = TruthMuteDevice()
        let state = makeState(device)
        state.toggleMasterMute()
        device.readback = .unreadable

        state.refreshMuteStateFromHardware()

        XCTAssertTrue(state.isMuted)
        XCTAssertEqual(state.muteIndicator, .mutedVerified)
    }

    func testAMuteLiftedBehindTheAppsBackUpdatesTheIndicatorWithoutAnyUserAction() throws {
        throw XCTSkip("Pushing a mute change to the app needs AudioObjectAddPropertyListenerBlock on the real default input device and on the default-device selector. Registering and tearing those down cannot be exercised without CoreAudio hardware, so no listener is shipped: the state is re-read at every toggle, at every recording start and each time the popover opens.")
    }
}
