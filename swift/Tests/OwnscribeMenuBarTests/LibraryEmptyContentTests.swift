import XCTest
@testable import OwnscribeMenuBar

final class LibraryEmptyContentTests: XCTestCase {
    func testAnEmptyLibraryOffersToRecordAndSaysWhatWillAppear() {
        let content = LibraryEmptyContent.make(hasMeetings: false, isRecording: false)

        XCTAssertEqual(content.title, "Aucune réunion")
        XCTAssertEqual(content.actionTitle, "Enregistrer")
        XCTAssertTrue(content.message.contains("transcription"))
        XCTAssertTrue(content.message.contains("résumé"))
    }

    func testWhileRecordingTheEmptyLibraryDoesNotOfferASecondRecordButton() {
        let content = LibraryEmptyContent.make(hasMeetings: false, isRecording: true)

        XCTAssertEqual(content.title, "Aucune réunion")
        XCTAssertNil(content.actionTitle, "the toolbar already carries Arrêter and the band says it is recording")
        XCTAssertTrue(content.message.contains("arrêt") || content.message.contains("arrêtée"))
    }

    func testWithMeetingsButNoSelectionItAsksToPickOneInTheInfinitive() {
        let content = LibraryEmptyContent.make(hasMeetings: true, isRecording: false)

        XCTAssertEqual(content.title, "Aucune réunion sélectionnée")
        XCTAssertEqual(content.message, "Choisir une réunion dans la liste pour lire sa transcription.")
        XCTAssertNil(content.actionTitle)
    }

    func testNoVariantTutoiesTheUserOrSaysTranscript() {
        for hasMeetings in [true, false] {
            for isRecording in [true, false] {
                let content = LibraryEmptyContent.make(hasMeetings: hasMeetings, isRecording: isRecording)
                let text = [content.title, content.message, content.actionTitle ?? ""].joined(separator: " ")
                for forbidden in [#"\bChoisis\b"#, #"\bLance\b"#, #"\bClique\b"#, #"\btranscript\b"#] {
                    XCTAssertNil(text.range(of: forbidden, options: .regularExpression), "\(text) matches \(forbidden)")
                }
            }
        }
    }
}
