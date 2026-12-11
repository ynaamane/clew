import XCTest
@testable import OwnscribeMenuBar

final class DetailTypographyGuardTests: XCTestCase {
    private let detailSources = [
        "MeetingDetailView.swift", "MeetingHeaderView.swift", "ReferenceChip.swift", "EnvelopeStrip.swift", "AnchoringBand.swift",
        "BackchannelFoldRow.swift", "TranscriptTurnView.swift", "TranscriptLineRow.swift", "RecordingBand.swift",
    ]

    func testTheTranscriptBodyIsTheOnlyTextSetInTheSerifFace() throws {
        var occurrences: [String] = []
        for file in detailSources {
            let count = try SourceGuard.text(file).components(separatedBy: "fontDesign(.serif)").count - 1
            if count > 0 { occurrences.append("\(file) x\(count)") }
        }

        XCTAssertEqual(occurrences, ["TranscriptLineRow.swift x1"], "speaker names, timecodes and every other piece of interface stay SF Pro or SF Mono")
    }

    func testTheTranscriptTextCarriesTheReadingTypographyOnItsOwnChain() throws {
        let lines = try SourceGuard.lines("TranscriptLineRow.swift")
        let start = try XCTUnwrap(lines.firstIndex { $0.trimmingCharacters(in: .whitespaces) == "Text(utterance.text)" })
        var chain: [String] = []
        for line in lines[(start + 1)...] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(".") else { break }
            chain.append(trimmed)
        }

        XCTAssertEqual(
            chain,
            [
                ".font(.title3)",
                ".fontDesign(.serif)",
                ".lineSpacing(ReadingMeasure.lineSpacing)",
                ".foregroundStyle(.primary)",
                ".textSelection(.enabled)",
                ".frame(maxWidth: .infinity, alignment: .leading)",
                ".padding(.trailing, ReadingMeasure.trailingSlotWidth)",
                ".overlay(alignment: .topTrailing) { trailingSlot }",
            ],
            "New York through the title3 text style (Dynamic-Type friendly, no fixed size) at the tested 1.45 line height, selectable, in primary ink")
    }

    func testTheTimecodesAndTickLabelsAreTabularMonospacedDigitsInTheCalloutSize() throws {
        XCTAssertTrue(try SourceGuard.text("TranscriptLineRow.swift").contains("Text(utterance.timecode)\n                    .font(.callout.monospacedDigit())"))
        XCTAssertTrue(try SourceGuard.text("EnvelopeStrip.swift").contains("Text(tick.label).font(.callout.monospacedDigit())"))
    }

    func testNoDetailSourceReachesForALowContrastOrOffPaletteColour() throws {
        for file in detailSources {
            let text = try SourceGuard.text(file)
            for forbidden in [".tertiary", ".quaternary)", ".purple", "Color.purple", "Color.green", "Color.orange", "Color.red", ".foregroundStyle(.secondary)"] {
                XCTAssertFalse(
                    text.contains(forbidden),
                    "\(file) uses \(forbidden): information-bearing text takes AppSurface.secondaryText (4.5 to 1 measured), and green, orange and red are reserved tokens")
            }
        }
    }

    func testNoDetailSourceUsesGlassBoldItalicOrTrackedCapitals() throws {
        for file in detailSources {
            let text = try SourceGuard.text(file)
            for forbidden in [".glassEffect(", ".italic()", ".tracking(", ".uppercased()", ".bold()", "weight(.bold)", "weight(.heavy)"] {
                XCTAssertFalse(text.contains(forbidden), "\(file) uses \(forbidden)")
            }
        }
    }

    func testTheSpeakerNamesGoThroughTheDisplayMappingSoOwnerNeverReachesTheScreen() throws {
        XCTAssertTrue(try SourceGuard.text("TranscriptTurnView.swift").contains("Text(SpeakerDisplay.name(for: turn.speaker))"))
        XCTAssertFalse(try SourceGuard.text("TranscriptTurnView.swift").contains("Text(turn.speaker)"))
    }

    func testTheTurnHeaderCarriesNoDuplicateTimecode() throws {
        let turn = try SourceGuard.text("TranscriptTurnView.swift")

        XCTAssertFalse(turn.contains("firstTimecode"), "the timecode lives once, in the gutter of its line")
    }
}
