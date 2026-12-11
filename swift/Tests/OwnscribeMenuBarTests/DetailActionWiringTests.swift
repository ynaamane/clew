import XCTest
@testable import OwnscribeMenuBar

final class DetailActionWiringTests: XCTestCase {
    private func detail() throws -> String { try SourceGuard.text("MeetingDetailView.swift") }

    private func callText(startingWith marker: String, in text: String) throws -> String {
        let range = try XCTUnwrap(text.range(of: marker), "\(marker) was renamed or removed; this guard needs updating")
        return String(text[range.lowerBound...].prefix(400))
    }

    func testTheEnvelopeLanesAreDerivedFromTheTranscriptByTheTestedFunction() throws {
        XCTAssertTrue(
            try detail().contains("lanes = assets.transcript.map { SpeakerOnsetLanes.derive(utterances: $0.utterances, duration: $0.duration) } ?? []"),
            "SpeakerOnsetLanes.derive is unit-tested, but a view that never calls it draws no lane and every test stays green")
    }

    func testTheFoldRowTogglesTheStateThatDecidesWhichLinesAreVisible() throws {
        let text = try detail()
        let call = try callText(startingWith: "BackchannelFoldRow(", in: text)

        XCTAssertTrue(call.contains("presentation: FoldPresentation.make(label: foldLabel, expanded: showBackchannel)"), call)
        XCTAssertTrue(call.contains("toggle: { showBackchannel.toggle() }"), "an empty closure compiles, looks right and folds nothing: \(call)")
    }

    func testTheFoldActuallyHidesTheShortInterjectionsAndTheTurnsAreBuiltFromWhatIsVisible() throws {
        let text = try detail()
        let visible = try SourceGuard.block(after: "private var visibleUtterances: [Utterance]", in: text)

        XCTAssertTrue(visible.contains("showBackchannel ? transcript.utterances : transcript.utterances.filter { !$0.isBackchannel }"), visible)
        XCTAssertTrue(text.contains("TranscriptTurnGrouping.turns(from: visibleUtterances)"), "the turns must be built from the filtered lines, not from the whole transcript")
    }

    func testTheInspectorsKeyPointJumpScrollsTheTranscript() throws {
        let call = try callText(startingWith: "MeetingInspector(", in: try detail())

        XCTAssertTrue(call.contains("onScrollToAnchor: { chip in scrollToAnchor(chip, using: proxy) }"), "a no-op closure leaves the jump from a key point to its passage dead: \(call)")
    }
}
