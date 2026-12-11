import XCTest
@testable import OwnscribeMenuBar

final class MenuBarStatusTests: XCTestCase {
    private let started = FrenchCalendarFixture.date(2026, 11, 26, 14, 4)
    private var now: Date { started.addingTimeInterval(761) }

    private func status(_ phase: AppState.Phase, _ indicator: MuteIndicator, now: Date? = nil) -> MenuBarStatus {
        MenuBarStatus.presentation(phase: phase, indicator: indicator, now: now ?? self.now)
    }

    func testAtRestItIsTheWaveformAloneWithNoWordAndNoTime() {
        let rest = status(.idle, .notMuted)

        XCTAssertEqual(rest.leadingSymbol, "waveform")
        XCTAssertNil(rest.word)
        XCTAssertNil(rest.elapsed)
        XCTAssertFalse(rest.showsRecordingDot)
    }

    func testRecordingShowsTheStaticDotAndTheElapsedTime() {
        let recording = status(.recording(startedAt: started), .notMuted)

        XCTAssertNil(recording.leadingSymbol)
        XCTAssertNil(recording.word)
        XCTAssertTrue(recording.showsRecordingDot)
        XCTAssertEqual(recording.elapsed, "12:41")
    }

    func testAVerifiedMuteDuringARecordingSaysCoupeBeforeTheDotAndTheTime() {
        let muted = status(.recording(startedAt: started), .mutedVerified)

        XCTAssertEqual(muted.leadingSymbol, "mic.slash")
        XCTAssertEqual(muted.word, "Coupé")
        XCTAssertTrue(muted.showsRecordingDot)
        XCTAssertEqual(muted.elapsed, "12:41")
    }

    func testAnUnconfirmedMuteDuringARecordingSaysNonConfirmeInWordsAndShape() {
        let unconfirmed = status(.recording(startedAt: started), .mutedUnverified)

        XCTAssertEqual(unconfirmed.leadingSymbol, "exclamationmark.triangle.fill")
        XCTAssertEqual(unconfirmed.word, "Non confirmé")
        XCTAssertEqual(unconfirmed.elapsed, "12:41")
    }

    func testAMuteOutsideARecordingStaysVisibleBecauseTheSystemMicIsMutedForEveryApp() {
        let verified = status(.idle, .mutedVerified)
        let unconfirmed = status(.idle, .mutedUnverified)

        XCTAssertEqual(verified.leadingSymbol, "mic.slash")
        XCTAssertEqual(verified.word, "Coupé")
        XCTAssertNil(verified.elapsed)
        XCTAssertFalse(verified.showsRecordingDot)
        XCTAssertEqual(unconfirmed.leadingSymbol, "exclamationmark.triangle.fill")
        XCTAssertEqual(unconfirmed.word, "Non confirmé")
        XCTAssertNil(unconfirmed.elapsed)
    }

    func testTheSixStatesAreDistinctWithoutAnyColour() {
        let states: [MenuBarStatus] = [
            status(.idle, .notMuted), status(.idle, .mutedVerified), status(.idle, .mutedUnverified),
            status(.recording(startedAt: started), .notMuted), status(.recording(startedAt: started), .mutedVerified),
            status(.recording(startedAt: started), .mutedUnverified),
        ]
        struct Shape: Hashable { let symbol: String?; let word: String?; let dot: Bool }

        XCTAssertEqual(Set(states.map { Shape(symbol: $0.leadingSymbol, word: $0.word, dot: $0.showsRecordingDot) }).count, 6)
    }

    func testTheAccessibilityValueNeverCarriesTheTimeSoVoiceOverIsNotInterruptedEverySecond() {
        let early = status(.recording(startedAt: started), .notMuted, now: started.addingTimeInterval(5))
        let late = status(.recording(startedAt: started), .notMuted, now: started.addingTimeInterval(4000))

        XCTAssertNotEqual(early.elapsed, late.elapsed)
        XCTAssertEqual(early.accessibilityValue, late.accessibilityValue)
        XCTAssertEqual(early.help, late.help)
        XCTAssertEqual(early.accessibilityValue, "Enregistrement")
        XCTAssertFalse(late.accessibilityValue.contains(":"))
    }

    func testTheSpokenValuesNameTheMicStateInFullWords() {
        XCTAssertEqual(status(.idle, .notMuted).accessibilityValue, "Au repos")
        XCTAssertEqual(status(.recording(startedAt: started), .mutedVerified).accessibilityValue, "Enregistrement, micro coupé")
        XCTAssertEqual(
            status(.recording(startedAt: started), .mutedUnverified).accessibilityValue,
            "Enregistrement, coupure du micro non confirmée")
        XCTAssertEqual(status(.idle, .mutedUnverified).accessibilityValue, "Coupure du micro non confirmée")
    }

    func testProcessingAndFinishedPhasesAreNotRecording() {
        let directory = URL(fileURLWithPath: "/tmp/clew-fixture/2026-11-26_1130_a")
        for phase in [AppState.Phase.processing(step: "transcribing", fraction: 0.4), .done(directory: directory), .failed("x")] {
            let shown = status(phase, .notMuted)
            XCTAssertEqual(shown.leadingSymbol, "waveform", "\(phase)")
            XCTAssertFalse(shown.showsRecordingDot)
        }
    }

    func testEverySpokenValueAndHelpTextIsPinnedForTheSixCombinations() {
        let started = self.started
        let expected: [(recording: Bool, MuteIndicator, spoken: String, help: String)] = [
            (false, .notMuted, "Au repos", "Clew, au repos"),
            (false, .mutedVerified, "Micro coupé", "Clew, micro coupé et vérifié"),
            (false, .mutedUnverified, "Coupure du micro non confirmée", "Clew, coupure du micro non confirmée"),
            (true, .notMuted, "Enregistrement", "Clew, enregistrement en cours"),
            (true, .mutedVerified, "Enregistrement, micro coupé", "Clew, enregistrement en cours, micro coupé et vérifié"),
            (true, .mutedUnverified, "Enregistrement, coupure du micro non confirmée", "Clew, enregistrement en cours, coupure du micro non confirmée"),
        ]
        for (recording, indicator, spoken, help) in expected {
            let result = status(recording ? .recording(startedAt: started) : .idle, indicator)
            XCTAssertEqual(result.accessibilityValue, spoken, "recording \(recording), \(indicator)")
            XCTAssertEqual(result.help, help, "recording \(recording), \(indicator)")
        }
    }
}
