import XCTest
@testable import OwnscribeMenuBar

final class EnvelopeAccessibilityTests: XCTestCase {
    func testTheLabelNamesTheDurationTheVoicesAndTheMarker() {
        XCTAssertEqual(
            EnvelopeAccessibility.label(duration: 4320, speakers: ["Owner", "Lucie", "Hugo"], markerTimecode: "01:08"),
            "Enveloppe sonore de la réunion, 1 h 12, 3 voix : Moi, Lucie, Hugo. Repère à 01:08")
    }

    func testWithoutAMarkerOrVoicesOrDurationItSaysOnlyWhatItKnows() {
        XCTAssertEqual(EnvelopeAccessibility.label(duration: nil, speakers: [], markerTimecode: nil), "Enveloppe sonore de la réunion")
        XCTAssertEqual(
            EnvelopeAccessibility.label(duration: 480, speakers: ["Owner"], markerTimecode: nil),
            "Enveloppe sonore de la réunion, 8 min, 1 voix : Moi")
    }

    func testThePassedDurationRoutesThroughTheSharedUnitFormat() {
        XCTAssertFalse(EnvelopeAccessibility.label(duration: 4320, speakers: [], markerTimecode: nil).contains("72:00"))
    }
}
