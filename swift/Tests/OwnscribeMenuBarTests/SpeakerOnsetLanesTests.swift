import XCTest
@testable import OwnscribeMenuBar

final class SpeakerOnsetLanesTests: XCTestCase {
    private func utterance(_ speaker: String, _ start: TimeInterval, _ text: String = "Une réplique quelconque pour la frise") -> Utterance {
        Utterance(speaker: speaker, start: start, text: text)
    }

    func testEachOnsetIsTheLinesStartOverTheMeetingDuration() {
        let lanes = SpeakerOnsetLanes.derive(
            utterances: [utterance("Lucie", 0), utterance("Lucie", 1080), utterance("Hugo", 2160)],
            duration: 4320)

        XCTAssertEqual(lanes.map(\.speaker), ["Lucie", "Hugo"])
        XCTAssertEqual(lanes[0].onsets, [0, 0.25])
        XCTAssertEqual(lanes[1].onsets, [0.5])
    }

    func testTheOwnerLaneComesFirstEvenWhenSomeoneElseSpokeBefore() {
        let lanes = SpeakerOnsetLanes.derive(
            utterances: [utterance("Lucie", 5), utterance("Hugo", 9), utterance("Owner", 20)],
            duration: 100)

        XCTAssertEqual(lanes.map(\.speaker), ["Owner", "Lucie", "Hugo"])
    }

    func testOtherLanesFollowTheOrderOfFirstAppearance() {
        let lanes = SpeakerOnsetLanes.derive(
            utterances: [utterance("Hugo", 5), utterance("Lucie", 9), utterance("Hugo", 12), utterance("Camille", 15)],
            duration: 100)

        XCTAssertEqual(lanes.map(\.speaker), ["Hugo", "Lucie", "Camille"])
        XCTAssertEqual(lanes[0].onsets, [0.05, 0.12])
    }

    func testAnOnsetPastTheDeclaredDurationIsClampedToTheEnd() {
        let lanes = SpeakerOnsetLanes.derive(utterances: [utterance("Lucie", 130)], duration: 100)

        XCTAssertEqual(lanes.first?.onsets, [1])
    }

    func testAMissingDurationFallsBackToTheLastStartSoNothingIsDrawnOffTheStrip() {
        let lanes = SpeakerOnsetLanes.derive(utterances: [utterance("Lucie", 10), utterance("Lucie", 40)], duration: 0)

        XCTAssertEqual(lanes.first?.onsets, [0.25, 1])
    }

    func testNoUtterancesMeansNoLanes() {
        XCTAssertEqual(SpeakerOnsetLanes.derive(utterances: [], duration: 4320), [])
    }

    func testAllLinesAtTheSameInstantWithNoDurationDoNotDivideByZero() {
        let lanes = SpeakerOnsetLanes.derive(utterances: [utterance("Lucie", 0)], duration: 0)

        XCTAssertEqual(lanes.first?.onsets, [0])
    }

    func testInterjectionsCountAsSpeechBecauseTheyAreRealOnsets() {
        let lanes = SpeakerOnsetLanes.derive(utterances: [utterance("Lucie", 14, "Ouais."), utterance("Lucie", 52)], duration: 100)

        XCTAssertEqual(lanes.first?.onsets.count, 2)
    }
}
