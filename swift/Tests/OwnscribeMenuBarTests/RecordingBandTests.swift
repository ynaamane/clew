import XCTest
@testable import OwnscribeMenuBar

final class ElapsedTimeTests: XCTestCase {
    func testUnderAnHourItReadsMinutesAndSeconds() {
        XCTAssertEqual(ElapsedTime.text(seconds: 761), "12:41")
        XCTAssertEqual(ElapsedTime.text(seconds: 5), "0:05")
        XCTAssertEqual(ElapsedTime.text(seconds: 0), "0:00")
        XCTAssertEqual(ElapsedTime.text(seconds: 599), "9:59")
    }

    func testFromTheHourItKeepsTheHour() {
        XCTAssertEqual(ElapsedTime.text(seconds: 3761), "1:02:41")
        XCTAssertEqual(ElapsedTime.text(seconds: 3600), "1:00:00")
        XCTAssertEqual(ElapsedTime.text(seconds: 36000), "10:00:00")
    }

    func testAClockThatWentBackwardsOrIsNotANumberShowsZeroNotANegativeTime() {
        XCTAssertEqual(ElapsedTime.text(seconds: -4), "0:00")
        XCTAssertEqual(ElapsedTime.text(seconds: .nan), "0:00")
    }

    func testTheElapsedTimeIsMeasuredFromTheStartOfTheRecording() {
        let start = FrenchCalendarFixture.date(2026, 11, 26, 14, 4)
        let now = FrenchCalendarFixture.date(2026, 11, 26, 14, 16).addingTimeInterval(41)

        XCTAssertEqual(ElapsedTime.text(since: start, now: now), "12:41")
    }
}

final class MuteDisplayTests: XCTestCase {
    func testAnOpenMicIsSaidInWordsWithAMicrophoneGlyph() {
        let display = MuteDisplay.make(indicator: .notMuted, micCaptureEnabled: true)

        XCTAssertEqual(display.words, "Micro actif")
        XCTAssertEqual(display.symbolName, "mic")
        XCTAssertFalse(display.needsAttention)
    }

    func testAVerifiedMuteSaysItWasVerified() {
        let display = MuteDisplay.make(indicator: .mutedVerified, micCaptureEnabled: true)

        XCTAssertEqual(display.words, "Micro coupé, vérifié")
        XCTAssertEqual(display.symbolName, "mic.slash")
        XCTAssertFalse(display.needsAttention)
    }

    func testAnUnconfirmedMuteIsAWarningInWordsAndShapeNeverInColourAlone() {
        let display = MuteDisplay.make(indicator: .mutedUnverified, micCaptureEnabled: true)

        XCTAssertEqual(display.words, "Coupure non confirmée")
        XCTAssertEqual(display.symbolName, "exclamationmark.triangle.fill")
        XCTAssertTrue(display.needsAttention)
    }

    func testTheThreeStatesNeverShareAGlyphOrAWord() {
        let displays = [MuteIndicator.notMuted, .mutedVerified, .mutedUnverified].map {
            MuteDisplay.make(indicator: $0, micCaptureEnabled: true)
        }

        XCTAssertEqual(Set(displays.map(\.words)).count, 3)
        XCTAssertEqual(Set(displays.map(\.symbolName)).count, 3)
    }

    func testAMicThatIsNotRecordedIsNeverReportedAsActive() {
        let display = MuteDisplay.make(indicator: .notMuted, micCaptureEnabled: false)

        XCTAssertEqual(display.words, "Micro non enregistré")
        XCTAssertEqual(display.symbolName, "mic.slash")
        XCTAssertFalse(display.needsAttention)
    }

    func testAnUnconfirmedMuteStaysAWarningEvenWhenTheMicIsNotRecorded() {
        let display = MuteDisplay.make(indicator: .mutedUnverified, micCaptureEnabled: false)

        XCTAssertEqual(display.words, "Coupure non confirmée")
        XCTAssertTrue(display.needsAttention, "the other participants may still hear the user whatever Clew records")
    }

    func testAVerifiedMuteWinsOverTheNotRecordedWording() {
        XCTAssertEqual(MuteDisplay.make(indicator: .mutedVerified, micCaptureEnabled: false).words, "Micro coupé, vérifié")
    }
}

final class RecordingBandContentTests: XCTestCase {
    private let calendar = FrenchCalendarFixture.paris
    private let start = FrenchCalendarFixture.date(2026, 11, 26, 14, 4)

    private func content(after seconds: TimeInterval, indicator: MuteIndicator = .notMuted, micCaptureEnabled: Bool = true) -> RecordingBandContent {
        RecordingBandContent.make(
            startedAt: start, now: start.addingTimeInterval(seconds), indicator: indicator,
            micCaptureEnabled: micCaptureEnabled, calendar: calendar)
    }

    func testTheBandSaysWhatIsHappeningHowLongAndSinceWhen() {
        let band = content(after: 761)

        XCTAssertEqual(band.title, "Enregistrement en cours")
        XCTAssertEqual(band.elapsed, "12:41")
        XCTAssertEqual(band.since, "depuis 14:04")
        XCTAssertEqual(band.mic.words, "Micro actif")
    }

    func testTheSpokenLabelNeverCarriesTheTickingTime() {
        XCTAssertEqual(
            content(after: 10).accessibilityLabel, content(after: 761).accessibilityLabel,
            "a label that changes every second is announced every second by VoiceOver")
        XCTAssertFalse(content(after: 761).accessibilityLabel.contains("12"))
    }

    func testTheSpokenLabelNamesTheStartTimeAndTheMicState() {
        XCTAssertEqual(
            content(after: 10, indicator: .mutedUnverified).accessibilityLabel,
            "Enregistrement en cours, depuis 14:04, coupure non confirmée")
    }

    func testTheSinceTimeIsFormattedInFrenchWhateverTheHostCalendarLocaleIs() {
        XCTAssertEqual(calendar.locale?.identifier, "en_US")
        let afternoon = RecordingBandContent.make(
            startedAt: FrenchCalendarFixture.date(2026, 11, 26, 21, 5), now: FrenchCalendarFixture.date(2026, 11, 26, 21, 6),
            indicator: .notMuted, micCaptureEnabled: true, calendar: calendar)

        XCTAssertEqual(afternoon.since, "depuis 21:05", "a 12-hour clock would print 9:05 PM on this host")
    }
}
