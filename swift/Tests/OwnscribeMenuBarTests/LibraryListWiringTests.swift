import XCTest
@testable import OwnscribeMenuBar

final class LibraryListWiringTests: XCTestCase {
    private func listColumn() throws -> String {
        try SourceGuard.block(after: "struct MeetingListColumn: View", in: try SourceGuard.text("LibraryWindow.swift"))
    }

    func testTheListIsGroupedByDayWithQuietSecondaryHeadersAndNoSeparators() throws {
        let column = try listColumn()

        XCTAssertTrue(column.contains("DayGrouping.sections(meetings: meetings, now: Date(), calendar: .current)"), "the tested grouping must feed the list")
        XCTAssertTrue(column.contains("ForEach(daySections)"))
        XCTAssertTrue(column.contains(".listStyle(.inset)"))
        XCTAssertTrue(column.contains(".listRowSeparator(.hidden)"), "no separators between rows: the day headers and the row pitch do the grouping")
        XCTAssertTrue(column.contains("AppSurface.secondaryText.color"), "day headers use the contrast-checked secondary text token")
        XCTAssertFalse(column.contains(".tertiary"), "tertiary text fails 4.5:1")
    }

    func testEveryRowIsTheSameHeightAndItsMetaLineNeverWraps() throws {
        let row = try SourceGuard.text("MeetingRowView.swift")

        XCTAssertTrue(row.contains(".frame(height: LibraryLayout.rowHeight"), "one fixed row height")
        XCTAssertEqual(LibraryLayout.rowHeight, 72)
        XCTAssertTrue(row.contains(".lineLimit(2)"), "the excerpt is at most two lines")
        let meta = try SourceGuard.block(after: "private var metaLine: some View", in: row)
        XCTAssertTrue(meta.contains(".lineLimit(1)"), "the meta line never wraps")
        XCTAssertTrue(meta.contains(".monospacedDigit()"), "tabular figures so durations align down the column")
        XCTAssertFalse(row.contains("font(.body.weight(.semibold))") || row.contains(".bold()"), "the excerpt is regular weight, not a bold wall")
    }

    func testTheRowReadsItsIndicatorFromTheTestedDecisionAndItsMetaFromTheSharedFormatters() throws {
        let row = try SourceGuard.text("MeetingRowView.swift")

        XCTAssertTrue(row.contains("RowIndicator.all(isProcessing:"), "the row asks the tested decision for its states")
        XCTAssertTrue(row.contains("RowIndicator.decide(isProcessing:"), "and for the one it draws")
        XCTAssertTrue(row.contains("MeetingRowMeta.text(time: startTime"))
        XCTAssertTrue(row.contains("ProcessingRowText.title(step:"))
        XCTAssertTrue(row.contains("ProcessingRowText.percent(fraction:"))
        XCTAssertTrue(row.contains("MeetingRowAccessibility.label(title: spokenTitle, meta: metaText, states: states)"), "every minority state is spoken, not only the one drawn")
    }

    func testAnUnknownFractionShowsAnIndeterminateBarAndNoPercent() throws {
        let row = try SourceGuard.text("MeetingRowView.swift")
        let progress = try SourceGuard.block(after: "private var progressLine: some View", in: row)

        XCTAssertTrue(progress.contains("if let fraction = state.fraction"))
        XCTAssertTrue(progress.contains("ProgressView(value: fraction)"))
        XCTAssertTrue(progress.contains("ProgressView()"), "no fraction means an indeterminate bar, not a bar stuck at zero")
        XCTAssertTrue(progress.contains("LibraryLayout.processingBarWidth"))
    }

    func testTheMetaLineSitsUnderItsTitleAndNotPinnedToTheRowBottom() throws {
        let row = try SourceGuard.text("MeetingRowView.swift")
        let body = try SourceGuard.block(after: "var body: some View", in: row)

        let title = try XCTUnwrap(body.range(of: "titleBlock"))
        let meta = try XCTUnwrap(body.range(of: "metaLine"))
        let spacer = try XCTUnwrap(body.range(of: "Spacer(minLength: 0)"))
        XCTAssertTrue(title.lowerBound < meta.lowerBound, "title first")
        XCTAssertTrue(
            meta.lowerBound < spacer.lowerBound,
            "the free space of a one-line title goes BELOW the meta line. With the spacer between them a one-line title sat 20 pt from its own meta and 16 pt from the next row's title, so the meta read as the next row's heading (seen in the first render)")
    }

    func testTheExcerptOfTheSummaryMovesToTheTooltipInsteadOfASecondTextBlock() throws {
        let row = try SourceGuard.text("MeetingRowView.swift")

        XCTAssertTrue(row.contains(".help(summaryExcerpt ?? \"\")"), "the summary excerpt is the row's tooltip")
        XCTAssertFalse(row.contains("Text(excerpt)"), "no second text block under the meta line")
    }

    func testTheMetaOfASelectedRowStaysReadableOnTheSelectionFill() throws {
        let row = try SourceGuard.text("MeetingRowView.swift")

        XCTAssertTrue(row.contains("@Environment(\\.backgroundProminence)"), "custom secondary colours do not adapt to the emphasised selection; the row must")
        XCTAssertTrue(row.contains("backgroundProminence == .increased"))
    }

    func testTheRowContextMenuIsPlainTextInTheDesignedOrderAndActsOnItsOwnRow() throws {
        let column = try listColumn()
        let menu = try SourceGuard.block(after: ".contextMenu", in: column)

        let order = [
            "Button(\"Copier l’identifiant\")",
            "Button(\"Copier la transcription\")",
            "Divider()",
            "Menu(\"Retranscrire\")",
            "Divider()",
            "Mettre à la corbeille…",
        ]
        var cursor = menu.startIndex
        for marker in order {
            let range = try XCTUnwrap(menu.range(of: marker, range: cursor..<menu.endIndex), "\"\(marker)\" is missing or out of order in the row menu")
            cursor = range.upperBound
        }
        XCTAssertTrue(menu.contains("TranscriptClipboard.copyTranscript(of: meeting.directory)"))
        XCTAssertTrue(menu.contains("appState.retranscribe(directory: meeting.directory, modelID: choice.id)"))
        XCTAssertFalse(menu.contains("selection"), "the menu acts on the row that was right-clicked")
        XCTAssertFalse(menu.contains("selectedMeeting"))
        XCTAssertFalse(menu.contains("Label("), "plain text items: no icon in a context menu that has no other icon")
        XCTAssertTrue(menu.contains("Button(role: .destructive)"))
        XCTAssertFalse(menu.contains("Supprimer"), "the menu and the toolbar use one verb")
    }

    func testTheListColumnIsGivenTheProcessingStateAndNeverComputesItsOwn() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")

        XCTAssertTrue(
            window.contains("ProcessingRowState.resolve(phase: appState.phase, activeDirectory: appState.activeMeetingDirectory)"),
            "the row that shows progress is the one of the running pipeline's own folder")
        XCTAssertTrue(window.contains("processing: processingRow"))
    }

    func testAFreshRecordingFolderIsListedAsSoonAsItsPipelineStarts() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")

        XCTAssertTrue(
            window.contains(".onChange(of: appState.activeMeetingDirectory)"),
            "a new recording's folder is created before the library lists it; without a refresh the processing row has no row to land on")
        XCTAssertTrue(window.contains("appState.refreshRecentMeetings()"))
    }

    func testTheLibraryWindowStillOwnsTheSelectionAndTheSearch() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")

        XCTAssertTrue(window.contains(".searchable(text: $searchQuery, placement: .toolbar, prompt: \"Rechercher\")"))
        XCTAssertTrue(window.contains(".onDeleteCommand"))
        XCTAssertTrue(window.contains("LibrarySidebarView(sections: sections, selection: $selectedFilter)"))
    }
}

final class MeetingRowAccessibilityTests: XCTestCase {
    func testTheSpokenLabelIsTitleThenMetaThenEveryState() {
        let label = MeetingRowAccessibility.label(
            title: "Revue du plan de bascule", meta: "11:30 · 1 h 12 · 3 voix",
            states: [.unanchored(count: 1), .actions(count: 2)])

        XCTAssertEqual(label, "Revue du plan de bascule, 11:30 · 1 h 12 · 3 voix, 1 point clé non ancré, 2 actions relevées")
    }

    func testAnEmptyPartIsSkippedNotSpokenAsABlank() {
        XCTAssertEqual(MeetingRowAccessibility.label(title: "Test micro", meta: "", states: []), "Test micro")
    }
}
