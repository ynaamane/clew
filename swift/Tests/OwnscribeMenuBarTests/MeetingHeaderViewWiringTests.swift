import XCTest
@testable import OwnscribeMenuBar

final class MeetingHeaderViewWiringTests: XCTestCase {
    private func header() throws -> String { try SourceGuard.text("MeetingHeaderView.swift") }

    private func chain(after receiver: String, in lines: [String]) throws -> [String] {
        let start = try XCTUnwrap(lines.firstIndex { $0.trimmingCharacters(in: .whitespaces) == receiver }, "\(receiver) was renamed or removed")
        var found: [String] = []
        for line in lines[(start + 1)...] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(".") else { break }
            found.append(trimmed)
        }
        return found
    }

    func testTheTitleIsOneToTwoLinesInSemiboldAndIsAHeading() throws {
        let lines = try SourceGuard.lines("MeetingHeaderView.swift")

        XCTAssertEqual(
            try chain(after: "Text(title)", in: lines),
            [
                ".font(.title2.weight(.semibold))",
                ".lineLimit(2)",
                ".fixedSize(horizontal: false, vertical: true)",
                ".accessibilityAddTraits(.isHeader)",
            ],
            "at most five lines before the envelope: title (2), facts (1), technical line (1 or 2). Weight 600 at most, hierarchy from size over a 15 pt serif body")
    }

    func testTheFactsLineIsTabularSecondaryAndCarriesTheLanguageAsHelp() throws {
        let text = try header()

        XCTAssertTrue(text.contains("let text = Text(facts)\n            .font(.body.monospacedDigit())\n            .foregroundStyle(AppSurface.secondaryText.color)"))
        XCTAssertTrue(text.contains("text.help(languageHelp)"), "the language left the line and moved to the tooltip")
    }

    func testTheTechnicalLineFallsBackFromARowToAStackToATruncatedChip() throws {
        let text = try header()
        let fits = try SourceGuard.block(after: "ViewThatFits(in: .horizontal)", in: text)

        XCTAssertEqual(fits.components(separatedBy: "chip(label: identifier)").count - 1, 2, "row and stack show the whole identifier")
        XCTAssertEqual(fits.components(separatedBy: "chip(label: ReferenceChipLabel.truncated(identifier, max: Self.truncatedIdentifierLength))").count - 1, 1)
        let row = try XCTUnwrap(fits.range(of: "HStack(alignment: .center, spacing: 12)"))
        let stack = try XCTUnwrap(fits.range(of: "VStack(alignment: .leading, spacing: 8)"))
        XCTAssertTrue(row.lowerBound < stack.lowerBound, "the row is tried first: the Moteur text is useful and must not be truncated before the chip drops below it")
        XCTAssertTrue(fits.contains("Spacer(minLength: 0)"), "the chip sits at the trailing edge of the row")
    }

    func testWithoutAnEngineTheChipSitsAloneAtTheLeadingEdge() throws {
        let line = try SourceGuard.block(after: "private var technicalLine: some View", in: try header())

        XCTAssertTrue(line.contains("if engineText == nil {\n            chip(label: identifier)\n        } else {"), "a chip pushed to the right of an empty line reads as a layout bug")
    }

    func testTheEngineLineKeepsItsIdentifierAndNeverWraps() throws {
        let lines = try SourceGuard.lines("MeetingHeaderView.swift")

        XCTAssertEqual(
            try chain(after: "Text(engineText)", in: lines),
            [
                ".font(.callout)",
                ".foregroundStyle(AppSurface.secondaryText.color)",
                ".lineLimit(1)",
                ".truncationMode(.tail)",
                ".accessibilityIdentifier(\"meeting.transcriptionEngine\")",
            ])
    }

    func testTheDetailViewFeedsTheHeaderTheTestedFactsLineAndLanguageHelp() throws {
        let text = try SourceGuard.text("MeetingDetailView.swift")

        XCTAssertTrue(text.contains("facts: factsLine"))
        XCTAssertTrue(text.contains("languageHelp: MeetingFactsLine.languageHelp(transcript?.language ?? \"\")"))
        let facts = try SourceGuard.block(after: "private var factsLine: String", in: text)
        XCTAssertTrue(facts.contains("MeetingFactsLine.text("))
        XCTAssertTrue(facts.contains("start: meeting.startDate()"))
        XCTAssertFalse(facts.contains("meeting.displayDate"), "displayDate is the search string; the facts line is built from the folder's date with the weekday")
    }

    func testThePaletteIsBuiltFromTheTranscriptsOwnVoicesAndSharedByTheTurnsAndTheLanes() throws {
        let text = try SourceGuard.text("MeetingDetailView.swift")

        XCTAssertTrue(text.contains("palette = SpeakerPalette(speakers: assets.transcript?.speakers ?? [])"))
        XCTAssertTrue(try SourceGuard.text("EnvelopeStrip.swift").contains("palette.fill(for: lane.speaker)"))
        XCTAssertTrue(try SourceGuard.text("TranscriptTurnView.swift").contains("palette.tint(for: turn.speaker)"))
    }
}
