import XCTest
@testable import OwnscribeMenuBar

final class SpeakerDisplayTests: XCTestCase {
    func testTheOwnerIsShownAsMoi() {
        XCTAssertEqual(SpeakerDisplay.name(for: "Owner"), "Moi")
    }

    func testAnUnidentifiedVoiceIsShownInFrench() {
        XCTAssertEqual(SpeakerDisplay.name(for: "Unknown"), "Inconnu")
    }

    func testAPersonsNameIsShownAsItIsWritten() {
        XCTAssertEqual(SpeakerDisplay.name(for: "Lucie"), "Lucie")
        XCTAssertEqual(SpeakerDisplay.name(for: "Léa_B"), "Léa_B")
    }

    func testAnUnnamedVoiceIsNeverShownAsARawDiarizationId() {
        XCTAssertEqual(SpeakerDisplay.name(for: "Voix 2"), "Voix 2")
        XCTAssertEqual(SpeakerDisplay.name(for: "SPEAKER_01"), "Voix 2")
        XCTAssertEqual(SpeakerDisplay.name(for: "Unknown-1"), "Voix 1")
    }

    func testTheClipboardHandedToAgentsStillSaysOwnerWhileTheScreenSaysMoi() throws {
        let transcript = try TranscriptDocument(markdown: """
        **Owner** [00:03]
        [00:03] Alors pour la revue du plan de bascule, je propose qu’on regarde les points bloquants.
        **Lucie** [00:27]
        [00:27] Oui, une seconde, je partage l’écran avec le tableau de suivi.
        """)

        XCTAssertTrue(transcript.copyText.contains("Owner:"), "the text an agent receives keeps the diarization label")
        XCTAssertFalse(transcript.copyText.contains("Moi"), "the display name is a screen concern; an agent must not receive it")
        XCTAssertEqual(transcript.speakers.map(SpeakerDisplay.name(for:)), ["Moi", "Lucie"])
    }

    func testTheAvatarInitialFollowsTheDisplayedNameNotTheRawLabel() {
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "Owner"), "M", "the avatar sits next to the word Moi")
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "Unknown"), "?")
    }
}
