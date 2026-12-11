import AppKit
import XCTest
@testable import OwnscribeMenuBar

final class SpeakerAvatarStyleTests: XCTestCase {
    private let appearances: [(label: String, name: NSAppearance.Name, variant: DynamicColor.Variant)] = [
        ("light", .aqua, .light), ("dark", .darkAqua, .dark),
    ]

    private func rgb(_ token: AppColorToken, _ variant: DynamicColor.Variant) -> WCAGContrast.RGB {
        WCAGContrast.RGB(hex: token.palette!.hex(for: variant))
    }

    private func content(_ name: NSAppearance.Name) -> WCAGContrast.RGB {
        WCAGContrast.opaque(AppSurface.content.nsColor, in: name, over: .white)
    }

    func testThePaletteHasSixEntries() {
        XCTAssertEqual(SpeakerAvatarStyle.palette.count, 6)
    }

    func testTheFirstVoicesGetTheFirstColoursInTheOrderTheySpoke() {
        let palette = SpeakerPalette(speakers: ["Lucie", "Hugo", "Camille"])

        XCTAssertEqual(palette.fill(for: "Lucie"), SpeakerAvatarStyle.palette[0])
        XCTAssertEqual(palette.fill(for: "Hugo"), SpeakerAvatarStyle.palette[1])
        XCTAssertEqual(palette.fill(for: "Camille"), SpeakerAvatarStyle.palette[2])
    }

    func testTheOwnerIsSkippedSoTheFirstOtherVoiceStillGetsTheFirstColour() {
        let palette = SpeakerPalette(speakers: ["Owner", "Lucie", "Hugo"])

        XCTAssertEqual(palette.fill(for: "Owner"), SpeakerAvatarStyle.owner)
        XCTAssertEqual(palette.fill(for: "Lucie"), SpeakerAvatarStyle.palette[0])
        XCTAssertEqual(palette.fill(for: "Hugo"), SpeakerAvatarStyle.palette[1])
    }

    func testTheSeventhOtherVoiceWrapsOntoTheFirstColour() {
        let speakers = (0..<7).map { "Voix \($0)" }
        let palette = SpeakerPalette(speakers: speakers)

        XCTAssertEqual(palette.fill(for: speakers[6]), palette.fill(for: speakers[0]))
        XCTAssertNotEqual(palette.fill(for: speakers[5]), palette.fill(for: speakers[0]))
    }

    func testSixOtherVoicesInOneMeetingAllGetDistinctFills() {
        let speakers = (0..<6).map { String(format: "SPEAKER_%02d", $0) }
        let palette = SpeakerPalette(speakers: speakers)

        XCTAssertEqual(Set(speakers.map { palette.fill(for: $0).palette!.light }).count, 6)
    }

    func testTwoVoicesWhoseNamesWouldHashTogetherStillGetTwoColours() {
        let names = ["Sam", "Idris", "Léa_B", "Marc_B", "Lucie", "Hugo", "Camille", "Nina", "Sofia", "Paul", "Anne", "Zoé"]
        let palette = SpeakerPalette(speakers: names.prefix(6).map { $0 })

        XCTAssertEqual(Set(names.prefix(6).map { palette.fill(for: $0).palette!.light }).count, 6, "a hash of the name collides over six colours; the order of appearance cannot")
    }

    func testAVoiceNotListedInTheMeetingFallsBackToTheNeutralUnidentifiedFill() {
        XCTAssertEqual(SpeakerPalette(speakers: ["Lucie"]).fill(for: "Stranger"), SpeakerAvatarStyle.unidentified)
    }

    func testTheOwnerIsNeutralInkAndNotOneOfTheSpeakerHues() {
        let owner = SpeakerPalette(speakers: ["Owner"]).fill(for: "Owner")

        XCTAssertEqual(owner, SpeakerAvatarStyle.owner)
        XCTAssertFalse(SpeakerAvatarStyle.palette.contains(owner))
        for appearance in appearances {
            XCTAssertLessThan(ColorDistance.chroma(rgb(owner, appearance.variant)), 0.02, "Moi is drawn in neutral ink in \(appearance.label)")
        }
    }

    func testAnUnidentifiedVoiceIsNeutralAndDistinctFromTheOwner() {
        XCTAssertEqual(SpeakerPalette(speakers: ["Unknown"]).fill(for: "Unknown"), SpeakerAvatarStyle.unidentified)
        XCTAssertNotEqual(SpeakerAvatarStyle.unidentified, SpeakerAvatarStyle.owner)
        XCTAssertFalse(SpeakerAvatarStyle.palette.contains(SpeakerAvatarStyle.unidentified))
        for appearance in appearances {
            XCTAssertLessThan(ColorDistance.chroma(rgb(SpeakerAvatarStyle.unidentified, appearance.variant)), 0.02)
        }
    }

    func testTheSameVoiceListedTwiceKeepsItsFirstColour() {
        let palette = SpeakerPalette(speakers: ["Lucie", "Hugo", "Lucie"])

        XCTAssertEqual(palette.fill(for: "Lucie"), SpeakerAvatarStyle.palette[0])
        XCTAssertEqual(palette.fill(for: "Hugo"), SpeakerAvatarStyle.palette[1])
    }

    func testNoSpeakerColourBorrowsTheMeaningOfAnotherToken() {
        let reserved: [(String, AppColorToken)] = [
            ("ok", AppSurface.ok), ("attention", AppSurface.attention), ("recording", AppSurface.recording),
            ("accent", AppAccentColor.token),
        ]
        for appearance in appearances {
            for (index, fill) in SpeakerAvatarStyle.palette.enumerated() {
                for (name, token) in reserved {
                    let distance = ColorDistance.oklab(rgb(fill, appearance.variant), rgb(token, appearance.variant))
                    XCTAssertGreaterThanOrEqual(distance, 10, "speaker colour \(index) in \(appearance.label) is too close to the \(name) token (\(distance))")
                }
            }
        }
    }

    func testEveryPairOfSpeakerColoursIsToldApartInBothAppearances() {
        let everyone = SpeakerAvatarStyle.palette + [SpeakerAvatarStyle.owner]
        for appearance in appearances {
            for (first, second) in everyone.indices.flatMap({ i in everyone.indices.filter { $0 > i }.map { (i, $0) } }) {
                let distance = ColorDistance.oklab(rgb(everyone[first], appearance.variant), rgb(everyone[second], appearance.variant))
                XCTAssertGreaterThanOrEqual(distance, 9, "colours \(first) and \(second) read as one in \(appearance.label) (\(distance))")
            }
        }
    }

    func testEveryLaneColourClearsThreeToOneOnTheContentSurface() {
        for appearance in appearances {
            let background = content(appearance.name)
            for fill in SpeakerAvatarStyle.palette + [SpeakerAvatarStyle.owner, SpeakerAvatarStyle.unidentified] {
                let ratio = WCAGContrast.ratio(rgb(fill, appearance.variant), background)
                XCTAssertGreaterThanOrEqual(ratio, 3, "a lane mark must stay a visible graphic in \(appearance.label): \(ratio)")
            }
        }
    }

    func testTheInitialInPrimaryInkClearsFourPointFiveOnItsOwnTint() {
        let speakers = SpeakerPalette(speakers: ["Owner", "Unknown", "A", "B", "C", "D", "E", "F"])
        for appearance in appearances {
            let surface = content(appearance.name)
            for speaker in ["Owner", "Unknown", "A", "B", "C", "D", "E", "F"] {
                let tint = WCAGContrast.opaque(speakers.tint(for: speaker).nsColor, in: appearance.name, over: surface)
                let ink = WCAGContrast.opaque(NSColor.labelColor, in: appearance.name, over: tint)
                let ratio = WCAGContrast.ratio(ink, tint)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(speaker) initial on its tint in \(appearance.label): \(ratio)")
            }
        }
    }

    func testTheTintIsSeventeenPercentOfTheFill() {
        for appearance in appearances {
            let resolved = WCAGContrast.resolve(SpeakerPalette(speakers: ["Lucie"]).tint(for: "Lucie").nsColor, in: appearance.name)

            XCTAssertEqual(resolved.alpha, 0.17, accuracy: 0.005)
        }
    }

    func testDisplayLabelOfARawDiarizationIdIsTheNumberOfTheVoiceItBecomes() {
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "SPEAKER_01"), "2")
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "SPEAKER_10"), "11")
    }

    func testDisplayLabelAbbreviatesEnrolledNamesToAtMostTwoInitials() {
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "Léa_B"), "LB")
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "Sam"), "S")
        XCTAssertEqual(SpeakerAvatarStyle.displayLabel(for: "Marie_Claire_Dupont"), "MC")
    }
}
