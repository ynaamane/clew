import XCTest
@testable import OwnscribeMenuBar

final class SpeakerKindTests: XCTestCase {
    func testTheOwnerAndTheUndiarizedLabelAreRecognised() {
        XCTAssertEqual(SpeakerKind.classify("Owner"), .owner)
        XCTAssertEqual(SpeakerKind.classify("Unknown"), .unknown)
    }

    func testAnUnnamedVoiceCarriesItsNumber() {
        XCTAssertEqual(SpeakerKind.classify("Voix 1"), .unnamedVoice(1))
        XCTAssertEqual(SpeakerKind.classify("Voix 12"), .unnamedVoice(12))
    }

    func testARawDiarizationIdIsNumberedFromOneLikeTheVoicesTheNewPipelineWrites() {
        XCTAssertEqual(SpeakerKind.classify("SPEAKER_00"), .unnamedVoice(1))
        XCTAssertEqual(SpeakerKind.classify("SPEAKER_07"), .unnamedVoice(8))
    }

    func testTheOldUnknownDashNLabelIsShownAsAVoiceButCannotBeNamed() {
        XCTAssertEqual(SpeakerKind.classify("Unknown-2"), .legacyUnnamedVoice(2))
        XCTAssertEqual(SpeakerKind.classify("Unknown-2").displayName, "Voix 2")
        XCTAssertFalse(SpeakerKind.classify("Unknown-2").isNameable)
    }

    func testAnythingElseIsAPersonsName() {
        XCTAssertEqual(SpeakerKind.classify("Lucie"), .named("Lucie"))
        XCTAssertEqual(SpeakerKind.classify("Léa_B"), .named("Léa_B"))
    }

    func testLookAlikesAreNamesNotVoices() {
        for label in ["Voix", "Voix 3b", "voix 3", "Voix  3", "Voix -1", "SPEAKER_", "SPEAKER_1a", "Unknown-", "Unknown-x", "Voix "] {
            XCTAssertEqual(SpeakerKind.classify(label), .named(label), "\(label) must not be mistaken for an unnamed voice")
        }
    }

    func testDisplayNames() {
        XCTAssertEqual(SpeakerKind.classify("Owner").displayName, "Moi")
        XCTAssertEqual(SpeakerKind.classify("Unknown").displayName, "Inconnu")
        XCTAssertEqual(SpeakerKind.classify("Voix 3").displayName, "Voix 3")
        XCTAssertEqual(SpeakerKind.classify("SPEAKER_01").displayName, "Voix 2")
        XCTAssertEqual(SpeakerKind.classify("Lucie").displayName, "Lucie")
    }

    func testOnlyAnUnnamedVoiceOfTheNewPipelineCanBeNamed() {
        XCTAssertTrue(SpeakerKind.classify("Voix 1").isNameable)
        XCTAssertTrue(SpeakerKind.classify("SPEAKER_03").isNameable)
        XCTAssertFalse(SpeakerKind.classify("Owner").isNameable)
        XCTAssertFalse(SpeakerKind.classify("Unknown").isNameable)
        XCTAssertFalse(SpeakerKind.classify("Lucie").isNameable)
    }

    func testTheAvatarOfAnUnnamedVoiceShowsItsNumberAndANamedOneItsInitials() {
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "Voix 2"), "2")
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "SPEAKER_00"), "1")
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "Unknown-3"), "3")
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "Lucie Durand"), "LD")
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "Owner"), "M")
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "Unknown"), "?")
    }

    func testTheVoiceCountIsAbsentWhenTheSystemTrackWasNeverSplit() throws {
        let transcript = try TranscriptDocument(markdown: """
        **Owner** [00:03]
        [00:03] Alors pour la revue du plan de bascule, je propose qu’on regarde les points bloquants.
        **Unknown** [00:27]
        [00:27] Oui, une seconde, je partage l’écran avec le tableau de suivi.
        """)

        XCTAssertEqual(transcript.speakers.count, 2)
        XCTAssertNil(transcript.voiceCount, "Moi plus an undistinguished system track is not a number of voices: the call may hold any number")
    }
}
