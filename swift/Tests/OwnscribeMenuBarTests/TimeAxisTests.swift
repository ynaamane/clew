import AppKit
import CoreGraphics
import XCTest
@testable import OwnscribeMenuBar

final class TimeAxisTests: XCTestCase {
    func testASeventyTwoMinuteMeetingGetsATickEveryTenMinutesWithNoGap() {
        let ticks = TimeAxis.ticks(duration: 4320)

        XCTAssertEqual(ticks.map(\.seconds), [0, 600, 1200, 1800, 2400, 3000, 3600, 4200])
        XCTAssertEqual(ticks.map(\.label), ["00:00", "10:00", "20:00", "30:00", "40:00", "50:00", "60:00", "70:00"])
    }

    func testEveryTickIsPlacedAtItsShareOfTheDuration() {
        let ticks = TimeAxis.ticks(duration: 4320)

        XCTAssertEqual(ticks[1].fraction, 600.0 / 4320.0, accuracy: 1e-9)
        XCTAssertEqual(ticks[0].fraction, 0)
    }

    func testTicksAreEvenlySpacedWhateverTheDuration() {
        for duration in [30.0, 59, 61, 600, 1931, 3599, 4320, 7200, 36000, 86400] {
            let ticks = TimeAxis.ticks(duration: duration)
            let gaps = Set(zip(ticks, ticks.dropFirst()).map { $1.seconds - $0.seconds })

            XCTAssertEqual(gaps.count, 1, "a skipped multiple makes the scale look non-linear: \(duration) s gave gaps \(gaps)")
        }
    }

    func testNeverMoreThanEightTicksSoTheLabelsNeverTouch() {
        for duration in [30.0, 59, 61, 600, 1931, 3599, 4320, 7200, 36000, 86400, 604_800] {
            XCTAssertLessThanOrEqual(TimeAxis.ticks(duration: duration).count, 8, "\(duration) s")
            XCTAssertGreaterThanOrEqual(TimeAxis.ticks(duration: duration).count, 2, "\(duration) s needs at least both ends")
        }
    }

    func testTheLastTickNeverPassesTheEndOfTheMeeting() {
        for duration in [30.0, 61, 1931, 4320, 7200] {
            XCTAssertLessThanOrEqual(TimeAxis.ticks(duration: duration).last?.fraction ?? 2, 1)
        }
    }

    func testMinutesKeepCountingPastTheHourBecauseThisIsATimecodeNotADuration() {
        XCTAssertEqual(TimeAxis.ticks(duration: 7200).map(\.label).last, "120:00")
    }

    func testNarrowerStripsGetFewerTicksSoNoTwoLabelsTouch() {
        XCTAssertEqual(TimeAxis.maxCount(forWidth: 508), 8)
        XCTAssertEqual(TimeAxis.maxCount(forWidth: 360), 6)
        XCTAssertEqual(TimeAxis.maxCount(forWidth: 200), 3)
        XCTAssertEqual(TimeAxis.maxCount(forWidth: 20), 2, "both ends are always labelled")
        XCTAssertEqual(TimeAxis.maxCount(forWidth: 5000), TimeAxis.maximumTicks)
    }

    func testTheTickBudgetIsHonouredAndStillEvenlySpaced() {
        for budget in 2...8 {
            let ticks = TimeAxis.ticks(duration: 4320, maxCount: budget)
            let gaps = Set(zip(ticks, ticks.dropFirst()).map { $1.seconds - $0.seconds })

            XCTAssertLessThanOrEqual(ticks.count, budget, "budget \(budget)")
            XCTAssertEqual(gaps.count, 1, "budget \(budget) gave gaps \(gaps)")
        }
        XCTAssertEqual(TimeAxis.ticks(duration: 4320, maxCount: 5).map(\.label), ["00:00", "15:00", "30:00", "45:00", "60:00"])
    }

    func testTheLabelsOfEveryBudgetFitTheirSpacingAtTheWidthThatChoseThatBudget() {
        let labelWidth = ("70:00" as NSString).size(withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .regular)]).width

        XCTAssertLessThan(labelWidth + 8, TimeAxis.minimumLabelSpacing, "a 70:00 label must clear its neighbour by a few points at the minimum spacing")
    }

    func testNoDurationMeansNoAxis() {
        XCTAssertEqual(TimeAxis.ticks(duration: 0), [])
        XCTAssertEqual(TimeAxis.ticks(duration: -5), [])
        XCTAssertEqual(TimeAxis.ticks(duration: .nan), [])
        XCTAssertEqual(TimeAxis.ticks(duration: .infinity), [])
    }
}

final class MarkerPlacementTests: XCTestCase {
    func testTheLabelSitsToTheRightOfTheMarkerWhileThereIsRoom() {
        XCTAssertEqual(MarkerPlacement.labelAnchor(x: 0, width: 500, labelWidth: 40), .trailing)
        XCTAssertEqual(MarkerPlacement.labelAnchor(x: 300, width: 500, labelWidth: 40), .trailing)
    }

    func testTheLabelFlipsToTheLeftNearTheRightEdgeInsteadOfBeingClipped() {
        XCTAssertEqual(MarkerPlacement.labelAnchor(x: 490, width: 500, labelWidth: 40), .leading)
        XCTAssertEqual(MarkerPlacement.labelAnchor(x: 500, width: 500, labelWidth: 40), .leading)
    }

    func testTheFlipHappensExactlyWhenTheLabelWouldCrossTheEdge() {
        let gap = MarkerPlacement.labelGap

        XCTAssertEqual(MarkerPlacement.labelAnchor(x: 500 - 40 - gap, width: 500, labelWidth: 40), .trailing)
        XCTAssertEqual(MarkerPlacement.labelAnchor(x: 500 - 40 - gap + 1, width: 500, labelWidth: 40), .leading)
    }
}
