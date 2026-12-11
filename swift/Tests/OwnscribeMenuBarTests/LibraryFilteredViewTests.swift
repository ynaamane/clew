import XCTest
@testable import OwnscribeMenuBar

final class LibraryToolbarProcessingLabelTests: XCTestCase {
    func testWithoutADetailTheToolbarSaysWhatTheRowSaysNotTheRawStepId() {
        XCTAssertEqual(ProcessingRowText.toolbarLabel(step: "transcribing", detail: nil), "Transcription en cours")
        XCTAssertEqual(ProcessingRowText.toolbarLabel(step: "starting", detail: nil), "Préparation en cours")
        XCTAssertEqual(ProcessingRowText.toolbarLabel(step: "some_future_step", detail: nil), "Traitement en cours")
    }

    func testADetailTheEngineReportedWins() {
        XCTAssertEqual(ProcessingRowText.toolbarLabel(step: "transcribing", detail: "Moteur : Qwen"), "Moteur : Qwen")
    }

    func testAnEmptyDetailFallsBackToTheStepWording() {
        XCTAssertEqual(ProcessingRowText.toolbarLabel(step: "transcribing", detail: ""), "Transcription en cours")
    }

    func testTheLibraryToolbarReachesThatWordingInsteadOfPrintingTheStep() throws {
        let source = try SourceGuard.text("LibraryWindow.swift")

        XCTAssertFalse(
            source.contains("detail ?? step"),
            "Label(detail ?? step) prints `transcribing` as soon as the next progress update clears the detail")
        XCTAssertTrue(source.contains("ProcessingRowText.toolbarLabel(step: step, detail: detail)"))
    }
}

final class LibraryFilteredViewTests: XCTestCase {
    func testASearchWithNoResultNamesTheQueryInsteadOfLeavingABlankList() throws {
        let content = try XCTUnwrap(LibraryEmptyContent.listPlaceholder(totalCount: 12, shownCount: 0, searchQuery: "budget"))

        XCTAssertEqual(content.title, "Aucun résultat")
        XCTAssertTrue(content.message.contains("« budget »"), content.message)
        XCTAssertEqual(content.symbolName, "magnifyingglass")
        XCTAssertNil(content.actionTitle)
    }

    func testAnEmptyFilterWithoutASearchSaysTheFilterIsEmptyAndHowToLeaveIt() throws {
        let content = try XCTUnwrap(LibraryEmptyContent.listPlaceholder(totalCount: 12, shownCount: 0, searchQuery: "   "))

        XCTAssertEqual(content.title, "Aucune réunion dans ce filtre")
        XCTAssertTrue(content.message.contains("Toutes les réunions"), content.message)
    }

    func testAListWithRowsOrAnEmptyLibraryNeedsNoPlaceholderInTheListColumn() {
        XCTAssertNil(LibraryEmptyContent.listPlaceholder(totalCount: 12, shownCount: 3, searchQuery: "budget"))
        XCTAssertNil(
            LibraryEmptyContent.listPlaceholder(totalCount: 0, shownCount: 0, searchQuery: ""),
            "the detail column already carries the empty-library message and the record button")
    }

    func testTheDetailColumnDoesNotSendTheUserToAnEmptyList() {
        let content = LibraryEmptyContent.make(hasMeetings: true, isRecording: false, hasShownMeetings: false)

        XCTAssertEqual(content.title, "Aucune réunion sélectionnée")
        XCTAssertFalse(content.message.contains("dans la liste"), content.message)
        XCTAssertTrue(content.message.contains("recherche") && content.message.contains("filtre"), content.message)
        XCTAssertNil(content.actionTitle)
    }

    func testTheDefaultDetailMessageIsUnchangedWhenTheListHasRows() {
        let content = LibraryEmptyContent.make(hasMeetings: true, isRecording: false)

        XCTAssertEqual(content.message, "Choisir une réunion dans la liste pour lire sa transcription.")
    }

    func testTheFilteredWordingIsFrenchAndNeverTutoiesTheUser() throws {
        let texts = [
            LibraryEmptyContent.listPlaceholder(totalCount: 5, shownCount: 0, searchQuery: "x"),
            LibraryEmptyContent.listPlaceholder(totalCount: 5, shownCount: 0, searchQuery: ""),
            LibraryEmptyContent.make(hasMeetings: true, isRecording: false, hasShownMeetings: false),
        ].compactMap { $0 }.map { [$0.title, $0.message].joined(separator: " ") }

        XCTAssertEqual(texts.count, 3)
        for text in texts {
            XCTAssertFalse(text.contains("'"), text)
            for forbidden in [#"\bChoisis\b"#, #"\bModifie\b"#, #"\btranscript\b"#] {
                XCTAssertNil(text.range(of: forbidden, options: .regularExpression), "\(text) matches \(forbidden)")
            }
        }
    }

    func testTheListColumnShowsThePlaceholderAndTheDetailColumnKnowsTheListIsEmpty() throws {
        let source = try SourceGuard.text("LibraryWindow.swift")

        XCTAssertTrue(source.contains("LibraryEmptyContent.listPlaceholder("), "the list column must show its own empty state")
        XCTAssertTrue(source.contains("hasShownMeetings: !shownMeetings.isEmpty"), "the detail column must know the list is empty")
    }

    func testTheSelectionIsResolvedAgainstWhatTheListShowsNotAgainstTheWholeLibrary() throws {
        let source = try SourceGuard.text("LibraryWindow.swift")

        let unfilteredResolutions = source.components(separatedBy: "shown: appState.recentMeetings").count - 1
        XCTAssertEqual(
            unfilteredResolutions, 1,
            "only the requested-folder path resets the filters first, so only it may resolve against the whole library; any other one selects a meeting the list does not show")
        XCTAssertFalse(source.contains("shown: newMeetings"))
    }

    func testAnEmptyFilterSelectsNothingEvenWhenTheLibraryHasMeetings() {
        let newest = MeetingSummary(
            directory: URL(fileURLWithPath: "/tmp/clew/2026-11-26_1130"), hasTranscript: true, hasSummary: false)

        XCTAssertNil(LibrarySelection.resolve(current: nil, shown: []), "nothing shown means nothing selected")
        XCTAssertEqual(LibrarySelection.resolve(current: nil, shown: [newest]), newest)
    }
}
