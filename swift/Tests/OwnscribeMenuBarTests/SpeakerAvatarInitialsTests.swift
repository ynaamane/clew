import XCTest
@testable import OwnscribeMenuBar

final class SpeakerAvatarInitialsTests: XCTestCase {
    private let discBudget = 3

    func testNoLabelOverflowsTheDiscItIsDrawnIn() {
        let speakers = ["Owner", "Unknown", "Sam", "Marie_Claire", "Léa_B", "SPEAKER_00", "SPEAKER_10"]

        for speaker in speakers {
            let label = SpeakerAvatarStyle.displayLabel(for: speaker)
            XCTAssertLessThanOrEqual(
                label.count, discBudget,
                "\(speaker) renders as \"\(label)\" (\(label.count) chars) inside a 20pt circle at 11pt semibold — measured in a render, \"Unknown\" spilled OUTSIDE the disc in dark mode and clipped to \"kno\" in light mode. The disc fits about \(discBudget) characters. A label is an initial, not a name; the full name is already displayed next to the avatar.")
        }
    }

    func testOwnerAndUnknownBecomeInitialsRatherThanClippedWords() {
        XCTAssertEqual(
            SpeakerAvatarStyle.displayLabel(for: "Owner"), "M",
            "Owner is displayed as Moi, so the avatar carries the M of the word printed next to it, not the O of a label nobody reads.")
        XCTAssertEqual(
            SpeakerAvatarStyle.displayLabel(for: "Unknown"), "?",
            "An unidentified speaker is genuinely unknown, so a question mark says that in one glyph, where a clipped \"kno\" says nothing. This is the state EVERY meeting on disk is in, because none has enrolled voices.")
    }

    func testAnEnrolledNameBecomesItsInitials() {
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "Sam"), "S")
        XCTAssertEqual(
            SpeakerAvatarStyle.displayLabel(for: "Marie_Claire"), "MC",
            "an underscore separates given and family name in an enrolled label, so both initials survive")
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "Léa_B"), "LB")
    }

    func testAnUnnamedVoiceShowsItsNumberWhichAlreadyFitsTheDisc() {
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "Voix 1"), "1")
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "SPEAKER_00"), "1", "a raw id is shown as the voice it stands for")
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "SPEAKER_10"), "11")
    }

    func testTwoDifferentSpeakersMayShareAnInitialAndTheNameBesideItSeparatesThem() {
        let sam = SpeakerAvatarStyle.displayLabel(for: "Sam")
        let sofia = SpeakerAvatarStyle.displayLabel(for: "Sofia")

        XCTAssertEqual(sam, sofia, "two names sharing an initial DO share a glyph, that is expected")
        XCTAssertNotEqual(
            SpeakerDisplay.name(for: "Sam"), SpeakerDisplay.name(for: "Sofia"),
            "identity is never colour or initial alone: the full name is printed next to the avatar")
    }

    func testAThreePartNameStillFitsTheDisc() {
        let label = SpeakerAvatarStyle.displayLabel(for: "Marie_Claire_Dupont")

        XCTAssertEqual(
            label, "MC",
            "At most TWO initials, whatever the name's part count. This test exists because a mutation widening .prefix(2) to .prefix(4) SURVIVED the budget test above: every name in it has at most two parts, so nothing could observe the change. A three-part name is the only input that distinguishes them, and enrolled labels are user-supplied, so \"Marie_Claire_Dupont\" is a name a colleague can actually have.")
        XCTAssertLessThanOrEqual(label.count, discBudget)
    }

    func testAnEmptyOrPunctuationOnlySpeakerStillRendersSomething() {
        XCTAssertFalse(
            SpeakerAvatarStyle.displayLabel(for: "").isEmpty,
            "an empty disc reads as a rendering failure; a transcript with a malformed speaker header must still draw a glyph")
        XCTAssertFalse(
            SpeakerAvatarStyle.displayLabel(for: "_").isEmpty,
            "splitting on underscores must not produce an empty label from a degenerate name")
    }
}
