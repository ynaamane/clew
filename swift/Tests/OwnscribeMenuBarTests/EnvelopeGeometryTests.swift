import CoreGraphics
import XCTest
@testable import OwnscribeMenuBar

final class EnvelopeGeometryTests: XCTestCase {
    func testAPointerPositionIsAShareOfTheStripWidth() {
        XCTAssertEqual(EnvelopeGeometry.fraction(x: 250, width: 500), 0.5, accuracy: 1e-9)
    }

    func testAPointerOutsideTheStripIsClampedToItsEnds() {
        XCTAssertEqual(EnvelopeGeometry.fraction(x: -30, width: 500), 0)
        XCTAssertEqual(EnvelopeGeometry.fraction(x: 900, width: 500), 1)
    }

    func testAZeroWidthStripDoesNotDivideByZero() {
        XCTAssertEqual(EnvelopeGeometry.fraction(x: 10, width: 0), 0)
    }

    func testBarsAreSizedFromTheWidthAtTheFixedPitch() {
        XCTAssertEqual(EnvelopeGeometry.barCount(forWidth: 500), 100)
        XCTAssertEqual(EnvelopeGeometry.barCount(forWidth: 507), 101)
        XCTAssertEqual(EnvelopeGeometry.barCount(forWidth: 0), 0)
        XCTAssertGreaterThan(EnvelopeGeometry.barPitch, EnvelopeGeometry.barWidth, "a gap of 1 to 2 pt separates two bars")
        XCTAssertLessThanOrEqual(EnvelopeGeometry.barPitch - EnvelopeGeometry.barWidth, 2)
    }

    func testReducingKeepsThePeakOfEachGroupNotItsAverage() {
        XCTAssertEqual(EnvelopeGeometry.reduce(buckets: [0.1, 0.9, 0.2, 0.3], to: 2), [0.9, 0.3])
        XCTAssertEqual(EnvelopeGeometry.reduce(buckets: [1, 2, 3, 4, 5, 6], to: 3), [2, 4, 6])
    }

    func testEveryBucketBelongsToExactlyOneGroupWhenTheSplitIsUneven() {
        let reduced = EnvelopeGeometry.reduce(buckets: [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.9], to: 3)

        XCTAssertEqual(reduced.count, 3)
        XCTAssertEqual(reduced.max(), 0.9, "the loudest bucket must survive whichever group it falls in")
        XCTAssertEqual(reduced, [0.2, 0.4, 0.9])
    }

    func testFewerBucketsThanBarsAreReturnedUntouched() {
        XCTAssertEqual(EnvelopeGeometry.reduce(buckets: [0.2, 0.8], to: 10), [0.2, 0.8])
    }

    func testNoBarsOrNoBucketsGiveAnEmptyStrip() {
        XCTAssertEqual(EnvelopeGeometry.reduce(buckets: [0.2, 0.8], to: 0), [])
        XCTAssertEqual(EnvelopeGeometry.reduce(buckets: [], to: 5), [])
    }
}

final class EnvelopeMarkerTests: XCTestCase {
    private let first = Utterance(speaker: "Lucie", start: 27, text: "Oui, une seconde. Voilà. Donc côté données.")
    private let second = Utterance(speaker: "Hugo", start: 68, text: "Yes, because the batch jobs run until 2 am.")
    private let third = Utterance(speaker: "Owner", start: 101, text: "OK. Donc on retient samedi 6 h.")

    private func marker(hovered: Utterance? = nil, copied: Utterance? = nil, highlighted: Utterance? = nil) -> EnvelopeMarker? {
        EnvelopeMarker.resolve(
            hovered: hovered?.id, copied: copied?.id, highlighted: highlighted?.id,
            utterances: [first, second, third], duration: 200)
    }

    func testTheHoveredLineWinsOverTheCopiedAndTheAnchoredOnes() {
        XCTAssertEqual(marker(hovered: second, copied: first, highlighted: third)?.timecode, "01:08")
    }

    func testTheCopiedLineWinsOverTheAnchoredOne() {
        XCTAssertEqual(marker(copied: first, highlighted: third)?.timecode, "00:27")
    }

    func testTheAnchoredLineShowsTheMarkerWhenNothingElseDoes() {
        XCTAssertEqual(marker(highlighted: third)?.timecode, "01:41")
    }

    func testNoLineMeansNoMarker() {
        XCTAssertNil(marker())
    }

    func testAnIdentifierThatIsNotInTheTranscriptMeansNoMarker() {
        let stranger = Utterance(speaker: "Lucie", start: 5, text: "Une ligne qui n’est plus affichée dans cette transcription")

        XCTAssertNil(marker(hovered: stranger))
    }

    func testTheMarkerSitsAtTheLinesShareOfTheDuration() {
        XCTAssertEqual(marker(hovered: second)?.fraction ?? -1, 0.34, accuracy: 1e-9)
    }

    func testALineBeyondTheDurationIsPinnedToTheEndOfTheStrip() {
        let late = Utterance(speaker: "Lucie", start: 400, text: "Une réplique après la fin déclarée de la réunion")
        let resolved = EnvelopeMarker.resolve(hovered: late.id, copied: nil, highlighted: nil, utterances: [late], duration: 200)

        XCTAssertEqual(resolved?.fraction, 1)
    }

    func testWithoutADurationTheLastLineDefinesTheEnd() {
        let resolved = EnvelopeMarker.resolve(hovered: second.id, copied: nil, highlighted: nil, utterances: [first, second], duration: 0)

        XCTAssertEqual(resolved?.fraction, 1)
    }
}
