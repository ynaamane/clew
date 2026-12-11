import XCTest
@testable import OwnscribeMenuBar

final class MuteWordingTests: XCTestCase {
    private func warning(
        requestedMuted: Bool = true, bluetooth: Bool = false, voiceMuted: Bool = false, recording: Bool
    ) -> MuteWarning {
        MuteWording.warning(
            for: MuteFailure(requestedMuted: requestedMuted, isBluetoothDevice: bluetooth),
            recording: MuteRecordingState(isLive: recording, micLocallyMuted: voiceMuted))
    }

    func testAnUnconfirmedMuteLeadsWithTheFactThatItIsUnconfirmed() {
        XCTAssertEqual(warning(recording: false).headline, "Coupure non confirmée.")
    }

    func testTheOtherParticipantsMayStillHearTheUserWhateverElseIsTrue() {
        for recording in [true, false] {
            for voiceMuted in [true, false] {
                XCTAssertTrue(
                    warning(voiceMuted: voiceMuted, recording: recording).detail
                        .contains("Les autres participants peuvent encore vous entendre."),
                    "recording \(recording), voice muted \(voiceMuted): this sentence is the whole point of the warning")
            }
        }
    }

    func testItSaysTheVoiceIsNotRecordedOnlyWhenARecordingIsLiveAndTheLocalMuteTookEffect() {
        let detail = warning(voiceMuted: true, recording: true).detail

        XCTAssertTrue(detail.contains("Votre voix n’est pas enregistrée."), detail)
    }

    func testItNeverClaimsTheVoiceIsNotRecordedWhenTheLocalMuteDidNotTakeEffect() {
        let detail = warning(voiceMuted: false, recording: true).detail

        XCTAssertFalse(
            detail.contains("n’est pas enregistrée"),
            "the local mute applies only to a live mic capture; claiming the voice is not recorded when it is would be the worst possible false reassurance: \(detail)")
    }

    func testOnceTheRecordingHasStoppedTheRecordingClauseGoesWithIt() {
        let detail = warning(voiceMuted: true, recording: false).detail

        XCTAssertFalse(detail.contains("enregistr"), "a warning raised during a recording must not keep describing it afterwards: \(detail)")
    }

    func testItTellsTheUserWhatToDoInTheCallApplication() {
        XCTAssertTrue(warning(recording: false).detail.contains("Coupez aussi le micro dans votre application d’appel."))
    }

    func testTheBluetoothNoteAppearsOnlyForABluetoothDevice() {
        XCTAssertTrue(warning(bluetooth: true, recording: false).detail.contains("Bluetooth"))
        XCTAssertFalse(warning(bluetooth: false, recording: false).detail.contains("Bluetooth"))
    }

    func testAFailedUnmuteIsNotPresentedAsAFailedMute() {
        let unmute = warning(requestedMuted: false, voiceMuted: true, recording: true)

        XCTAssertEqual(unmute.headline, "Réactivation non confirmée.")
        XCTAssertTrue(unmute.detail.contains("application d’appel"))
        XCTAssertFalse(unmute.detail.contains("n’est pas enregistrée"), "an unmute failure says nothing about the recording being muted")
    }

    func testTheTextIsTheHeadlineThenTheDetail() {
        let result = warning(recording: true)

        XCTAssertEqual(result.text, "\(result.headline) \(result.detail)")
    }

    func testEveryVariantIsFrenchWithTypographicApostrophes() {
        for requestedMuted in [true, false] {
            for bluetooth in [true, false] {
                for voiceMuted in [true, false] {
                    for recording in [true, false] {
                        let text = warning(requestedMuted: requestedMuted, bluetooth: bluetooth, voiceMuted: voiceMuted, recording: recording).text
                        XCTAssertFalse(text.contains("'"), text)
                        for english in ["Couldn", "microphone", "call app", "Mute", "manually"] {
                            XCTAssertFalse(text.contains(english), "\(text) contains \(english)")
                        }
                    }
                }
            }
        }
    }
}

final class MuteRecordingStateTests: XCTestCase {
    private let mute = MuteFailure(requestedMuted: true, isBluetoothDevice: false)
    private let unmute = MuteFailure(requestedMuted: false, isBluetoothDevice: false)

    private func saysVoiceIsNotRecorded(_ failure: MuteFailure, _ state: MuteRecordingState) -> Bool {
        MuteWording.warning(for: failure, recording: state).detail.contains("Votre voix n’est pas enregistrée.")
    }

    func testTheVoiceCountsAsMutedOnlyWhenARecordingIsLiveAndItsMicIsLocallyMuted() {
        XCTAssertTrue(MuteRecordingState(isLive: true, micLocallyMuted: true).voiceIsMuted)
        XCTAssertFalse(MuteRecordingState(isLive: false, micLocallyMuted: true).voiceIsMuted)
        XCTAssertFalse(MuteRecordingState(isLive: true, micLocallyMuted: false).voiceIsMuted)
        XCTAssertFalse(MuteRecordingState(isLive: false, micLocallyMuted: false).voiceIsMuted)
    }

    func testAFailedUnmuteNeverClaimsAMutedVoice() {
        XCTAssertFalse(saysVoiceIsNotRecorded(unmute, MuteRecordingState(isLive: true, micLocallyMuted: true)))
    }

    func testASecondRecordingStartedAfterAMutedOneDoesNotInheritTheClaim() {
        let firstRecordingMutedLocally = MuteRecordingState(isLive: true, micLocallyMuted: true)
        let betweenRecordings = MuteRecordingState.idle
        let secondRecordingFreshMic = MuteRecordingState(isLive: true, micLocallyMuted: false)

        XCTAssertTrue(saysVoiceIsNotRecorded(mute, firstRecordingMutedLocally))
        XCTAssertFalse(saysVoiceIsNotRecorded(mute, betweenRecordings))
        XCTAssertFalse(
            saysVoiceIsNotRecorded(mute, secondRecordingFreshMic),
            "a new recording builds a new, unmuted microphone capture: the sentence must follow the live capture, never the mute attempt of an earlier recording")
    }

    func testTheIdleStateIsNotLiveAndNotMuted() {
        XCTAssertEqual(MuteRecordingState.idle, MuteRecordingState(isLive: false, micLocallyMuted: false))
    }
}
