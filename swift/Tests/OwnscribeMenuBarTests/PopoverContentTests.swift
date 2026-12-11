import AppKit
import XCTest
@testable import OwnscribeMenuBar

final class MuteIndicatorWordsTests: XCTestCase {
    func testEachStateHasItsOwnWordsAndTheUnconfirmedOneSaysSo() {
        XCTAssertEqual(MuteIndicator.notMuted.words, "Micro actif")
        XCTAssertEqual(MuteIndicator.mutedVerified.words, "Micro coupé")
        XCTAssertEqual(MuteIndicator.mutedUnverified.words, "Micro coupé, non confirmé")
        XCTAssertEqual(Set([MuteIndicator.notMuted, .mutedVerified, .mutedUnverified].map(\.words)).count, 3)
    }

    func testTheMenuBarWordExistsOnlyForTheMutedStates() {
        XCTAssertNil(MuteIndicator.notMuted.menuBarWord)
        XCTAssertEqual(MuteIndicator.mutedVerified.menuBarWord, "Coupé")
        XCTAssertEqual(MuteIndicator.mutedUnverified.menuBarWord, "Non confirmé")
    }

    func testTheMenuBarSymbolsAreTheOnesThePriseGlyphsDraw() {
        XCTAssertEqual(MuteIndicator.notMuted.symbolName, "waveform")
        XCTAssertEqual(MuteIndicator.mutedVerified.symbolName, "mic.slash")
        XCTAssertEqual(MuteIndicator.mutedUnverified.symbolName, "exclamationmark.triangle.fill")
    }
}

final class HotKeyComboDisplayTests: XCTestCase {
    func testTheDefaultMuteShortcutReadsCommandShiftM() {
        XCTAssertEqual(HotKeyCombo.defaultMuteToggle.displayText, "⌘⇧M")
    }

    func testEveryModifierHasItsGlyphInTheDocumentedOrder() {
        let all = HotKeyCombo(keyCode: HotKeyCombo.kVK_ANSI_M, modifiers: [.command, .shift, .option, .control])

        XCTAssertEqual(all.displayText, "⌘⇧⌥⌃M")
    }

    func testAKeyTheTableDoesNotKnowYieldsNoKeycapRatherThanAWrongOne() {
        XCTAssertNil(HotKeyCombo(keyCode: 0xFFFF, modifiers: [.command]).displayText)
    }

    func testTheKeycapFollowsTheRegisteredCombo() {
        XCTAssertEqual(HotKeyCombo(keyCode: 0x2D, modifiers: [.command, .shift]).displayText, "⌘⇧N")
        XCTAssertEqual(HotKeyCombo(keyCode: HotKeyCombo.kVK_ANSI_M, modifiers: [.command]).displayText, "⌘M")
    }
}

final class PopoverMicRowTests: XCTestCase {
    private let shortcut = "⌘⇧M"

    private func row(_ indicator: MuteIndicator, mic: Bool = true) -> PopoverMicRow {
        PopoverMicRow.make(indicator: indicator, micCaptureEnabled: mic, shortcut: shortcut)
    }

    func testAnOpenMicIsAMicrophoneSaidInWords() {
        XCTAssertEqual(row(.notMuted).symbolName, "mic")
        XCTAssertEqual(row(.notMuted).words, "Micro actif")
    }

    func testAMuteIsASlashedMicrophoneInBothMutedStatesAndOnlyTheWordsTellThemApart() {
        XCTAssertEqual(row(.mutedVerified).symbolName, "mic.slash")
        XCTAssertEqual(row(.mutedUnverified).symbolName, "mic.slash")
        XCTAssertEqual(row(.mutedVerified).words, "Micro coupé")
        XCTAssertEqual(row(.mutedUnverified).words, "Micro coupé, non confirmé")
    }

    func testAMicThatIsNotRecordedIsNeverReportedAsActive() {
        XCTAssertEqual(row(.notMuted, mic: false).words, "Micro non enregistré")
        XCTAssertEqual(row(.notMuted, mic: false).symbolName, "mic.slash")
    }

    func testAMuteStillWinsOverTheNotRecordedWording() {
        XCTAssertEqual(row(.mutedUnverified, mic: false).words, "Micro coupé, non confirmé")
        XCTAssertEqual(row(.mutedVerified, mic: false).words, "Micro coupé")
    }

    func testTheHintNamesTheActionTheRowWillPerformAndTheShortcut() {
        XCTAssertEqual(row(.notMuted).accessibilityHint, "Couper le micro. Raccourci ⌘⇧M")
        XCTAssertEqual(row(.mutedVerified).accessibilityHint, "Réactiver le micro. Raccourci ⌘⇧M")
        XCTAssertEqual(row(.mutedUnverified).accessibilityHint, "Réactiver le micro. Raccourci ⌘⇧M")
    }

    func testWithoutAShortcutTheHintIsJustTheAction() {
        let bare = PopoverMicRow.make(indicator: .notMuted, micCaptureEnabled: true, shortcut: nil)

        XCTAssertEqual(bare.accessibilityHint, "Couper le micro")
    }
}

final class PopoverStatusTests: XCTestCase {
    private let calendar = FrenchCalendarFixture.paris
    private let meeting = URL(fileURLWithPath: "/tmp/clew-fixture/2026-11-26_1302_point")

    private func status(_ phase: AppState.Phase, directory: URL? = nil) -> PopoverStatus? {
        PopoverStatus.make(phase: phase, activeDirectory: directory, calendar: calendar)
    }

    func testRestShowsNoStatusLine() {
        XCTAssertNil(status(.idle))
        XCTAssertNil(status(.done(directory: meeting)))
    }

    func testRecordingNamesTheStartTimeAndNeverTheElapsedTimeBecauseTheMenuBarHasIt() {
        let started = FrenchCalendarFixture.date(2026, 11, 26, 14, 4)

        XCTAssertEqual(status(.recording(startedAt: started)), .recording(text: "Enregistrement depuis 14:04"))
    }

    func testTranscriptionNamesTheMeetingItWorksOnWithItsPercentage() {
        let shown = status(.processing(step: "transcribing", fraction: 0.624), directory: meeting)

        XCTAssertEqual(shown, .processing(title: "Transcription de 13:02", fraction: 0.624, percent: "62 %"))
    }

    func testAnUnknownFractionIsIndeterminateAndNeverZeroPercent() {
        let shown = status(.processing(step: "transcribing", fraction: nil), directory: meeting)

        XCTAssertEqual(shown, .processing(title: "Transcription de 13:02", fraction: nil, percent: nil))
    }

    func testAStepOtherThanTranscriptionKeepsItsOwnTitle() {
        let shown = status(.processing(step: "summarizing", fraction: 0.5), directory: meeting)

        XCTAssertEqual(shown, .processing(title: "Résumé en cours", fraction: 0.5, percent: "50 %"))
    }

    func testWithoutAKnownMeetingTheGenericTitleIsUsed() {
        let shown = status(.processing(step: "transcribing", fraction: 0.2), directory: nil)

        XCTAssertEqual(shown, .processing(title: "Transcription en cours", fraction: 0.2, percent: "20 %"))
    }

    func testAFailureCarriesItsMessage() {
        XCTAssertEqual(status(.failed("boom")), .failure("boom"))
    }
}

final class PopoverRecentTests: XCTestCase {
    private let calendar = FrenchCalendarFixture.paris

    private func recent(_ folder: String, seconds: TimeInterval? = 4320) -> PopoverRecent {
        let facts = seconds.map { MeetingTranscriptFacts(duration: $0, speakerCount: 3, firstSubstantiveLine: nil) }
        return PopoverRecent.make(meeting: FrenchCalendarFixture.meeting(folder), facts: facts, calendar: calendar)
    }

    func testARowCarriesTheTimeTheDurationAndTheFullIdentifier() {
        let row = recent("2026-11-26_1130_revue-plan-bascule")

        XCTAssertEqual(row.timeText, "11:30")
        XCTAssertEqual(row.durationText, "1 h 12")
        XCTAssertEqual(row.folderName, "2026-11-26_1130_revue-plan-bascule")
        XCTAssertEqual(row.chipLabel, "2026-11-26_1130_revue-plan-bascule", "a Prise-length identifier is shown whole")
    }

    func testAnUnknownDurationIsOmittedAndNeverShownAsZero() {
        XCTAssertNil(recent("2026-11-26_1130_revue-plan-bascule", seconds: nil).durationText)
        XCTAssertNil(recent("2026-11-26_1130_revue-plan-bascule", seconds: 0).durationText)
    }

    func testALongExcerptIsCutAtAWordAndNeverMidWord() {
        let slug = "alors-pour-la-revue-du-plan-de-bascule-je-propose-quon-regarde-dabord-les-points-qui-bloquent-encore"
        let row = recent("2026-11-26_1130_\(slug)")

        XCTAssertLessThanOrEqual(row.excerpt.count, PopoverLayout.excerptBudget + 1)
        XCTAssertTrue(row.excerpt.hasSuffix("…"))
        XCTAssertFalse(row.excerpt.hasSuffix(" …"))
        let beforeEllipsis = String(row.excerpt.dropLast())
        XCTAssertTrue(
            row.fullExcerpt.hasPrefix(beforeEllipsis) && (row.fullExcerpt.dropFirst(beforeEllipsis.count).first == " "),
            "the cut must land on a word boundary: \(row.excerpt)")
    }

    func testAShortExcerptIsShownWhole() {
        XCTAssertEqual(recent("2026-11-26_0915_test-micro").excerpt, "Test micro")
    }

    func testTheChipOfAFiftyOneCharacterIdentifierKeepsTheDayTheTimeAndTheTail() {
        let folder = "2026-11-26_1130_revue-du-plan-de-bascule-et-maintenance"
        XCTAssertEqual(folder.count, 55)
        let row = recent(folder)

        XCTAssertEqual(row.chipLabel.count, PopoverLayout.chipCharacterBudget)
        XCTAssertTrue(row.chipLabel.hasPrefix("2026-11-26_1130"))
        XCTAssertTrue(row.chipLabel.hasSuffix("maintenance"))
        XCTAssertTrue(row.chipLabel.contains("…"))
    }

    func testTheAccessibilityLabelNamesTheMeetingByItsTimeAndDuration() {
        XCTAssertEqual(recent("2026-11-26_1130_revue-plan-bascule").accessibilityLabel, "Réunion de 11:30, 1 h 12")
        XCTAssertEqual(recent("2026-11-26_1130_revue-plan-bascule", seconds: nil).accessibilityLabel, "Réunion de 11:30")
    }

    func testAFolderWithoutADateStillProducesARow() {
        let row = recent("sans-date")

        XCTAssertEqual(row.timeText, "")
        XCTAssertEqual(row.accessibilityLabel, "Réunion, 1 h 12")
    }
}

final class PopoverLayoutTests: XCTestCase {
    private var monospacedAdvance: CGFloat {
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .regular)
        return ("0" as NSString).size(withAttributes: [.font: font]).width
    }

    func testThePopoverIsThreeHundredEightyWideAndKeepsFiveRecents() {
        XCTAssertEqual(PopoverLayout.width, 380)
        XCTAssertEqual(PopoverLayout.recentLimit, 5)
    }

    func testTheChipBudgetFillsTheRowWithoutOverflowingIt() {
        let available = PopoverLayout.chipMaxWidth
        let fits = PopoverChipMetrics.width(forCharacters: PopoverLayout.chipCharacterBudget)
        let oneMore = PopoverChipMetrics.width(forCharacters: PopoverLayout.chipCharacterBudget + 1)

        XCTAssertLessThanOrEqual(fits, available, "the budgeted chip must fit the meta line beside the duration")
        XCTAssertGreaterThan(oneMore, available, "the budget must be the largest that fits, or day and tail are cut for nothing")
    }

    func testAnIdentifierOfPriseLengthFitsWholeAtAnyDynamicTypeBaseline() {
        XCTAssertGreaterThanOrEqual(
            PopoverLayout.chipCharacterBudget, "2026-11-26_1130_revue-plan-bascule".count,
            "the mock shows 34 characters whole: the day, the time and the name stay readable")
    }

    func testTheMonospacedAdvanceIsTheOneTheBudgetWasMeasuredWith() {
        XCTAssertEqual(
            PopoverChipMetrics.width(forCharacters: 20) - PopoverChipMetrics.width(forCharacters: 10),
            monospacedAdvance * 10, accuracy: 0.5)
    }

    func testAnAverageFrenchExcerptAtTheBudgetFitsBesideTheTime() {
        let sample = "Est-ce qu’on peut passer à la partie budget ? Je n’ai pas encore les chiffres du troisième trimestre."
        let cut = ExcerptTruncation.wordBoundary(sample, max: PopoverLayout.excerptBudget)
        let width = (cut as NSString).size(withAttributes: [.font: NSFont.preferredFont(forTextStyle: .body)]).width

        XCTAssertLessThanOrEqual(width, PopoverLayout.excerptMaxWidth, "an average excerpt cut at the budget must not need SwiftUI's character cut: \(cut)")
    }
}
