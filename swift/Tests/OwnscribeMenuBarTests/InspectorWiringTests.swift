import XCTest
@testable import OwnscribeMenuBar

final class InspectorWiringTests: XCTestCase {
    private func inspector() throws -> String { try SourceGuard.text("MeetingInspector.swift") }

    func testNeitherTheInspectorNorTheTrackRowsCarryTheOldCheckAndWarningCharacters() throws {
        for file in ["MeetingInspector.swift", "AudioTrackRow.swift", "AudioTracksPresence.swift"] {
            let text = try SourceGuard.text(file)
            XCTAssertFalse(text.contains("✓"), "\(file) still draws a text checkmark; a real SF Symbol replaces it")
            XCTAssertFalse(text.contains("⚠"), "\(file) still draws a text warning sign; a real SF Symbol replaces it")
            XCTAssertFalse(text.contains("displayStatus"), "\(file) still has the textual status the rows replaced")
        }
    }

    func testTheInspectorUsesOnlyTheSecondaryInkTokenAndNoLiteralStatusColour() throws {
        let text = try inspector()

        XCTAssertFalse(text.contains(".foregroundStyle(.secondary)"), "system secondary measured below 4.5 to 1 on white; AppSurface.secondaryText is the token")
        let literal = try NSRegularExpression(pattern: #"(?:[(\s,]|Color)\.(?:red|orange|green|yellow|purple|blue)\b"#)
        XCTAssertNil(literal.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), "green and orange are AppSurface.ok and AppSurface.attention")
    }

    func testTheTrackRowsAreBuiltFromTheTestedRowModelWithSymbolAndTooltip() throws {
        let text = try inspector()

        XCTAssertTrue(text.contains("AudioTrackRow.rows(from: tracks)"))
        XCTAssertTrue(text.contains("Image(systemName: row.symbolName)"))
        XCTAssertTrue(text.contains(".help(row.filename)"), "the file name moved from the row to the tooltip")
        XCTAssertTrue(text.contains("Text(row.title)"))
        XCTAssertTrue(text.contains("Text(row.durationText)"))
        XCTAssertTrue(text.contains("row.isAttention ? AppSurface.attention.color : AppSurface.ok.color"))
        XCTAssertTrue(text.contains(".accessibilityLabel(row.accessibilityLabel)"))
    }

    func testTheKeyPointRowsShowTheirTimecodesOrTheirAbsenceInTheTrailingColumn() throws {
        let text = try inspector()

        XCTAssertTrue(text.contains("KeyPointTrailing.make(for: keyPoint)"))
        XCTAssertTrue(text.contains("onScrollToAnchor(chip)"), "the jump to the passage survives the redesign")
        XCTAssertTrue(text.contains("AnchorScrollTargeting.interactivity(forAnchorTimestamp: chip.timestamp, in: utterances)"))
        XCTAssertTrue(text.contains("Image(systemName: symbol)") && text.contains("Text(words)"), "a missing anchor is a glyph and words, never colour alone")
        XCTAssertTrue(text.contains(".monospacedDigit()"))
    }

    func testTheSummaryHeadingCarriesTheUnverifiedMarkAndTheEmptyStateTheProductSentence() throws {
        let text = try inspector()

        XCTAssertTrue(text.contains("InspectorCopy.summaryUnverified"))
        XCTAssertTrue(text.contains("Text(InspectorCopy.noSummary)"))
        XCTAssertTrue(text.contains("Text(InspectorCopy.noActions)"))
        XCTAssertFalse(text.contains("actionItemsPlaceholder"), "the summariser's placeholder can be English; the interface says Aucune action")
    }

    func testTheVoicesUseTheSameAvatarChipAsTheTurnsWithTheDisplayedNames() throws {
        let text = try inspector()

        XCTAssertTrue(text.contains("SpeakerPalette(speakers: transcript.speakers)") || text.contains("SpeakerPalette(speakers:"))
        XCTAssertTrue(text.contains("SpeakerAvatarStyle.displayLabel(for: speaker)"))
        XCTAssertTrue(text.contains("Text(row.title)"), "Owner reads Moi here too")
        XCTAssertTrue(
            try SourceGuard.text("MeetingVoiceRows.swift").contains("title: SpeakerDisplay.name(for: speaker)"),
            "the row title must come from the one place that turns a label into a displayed name")
        XCTAssertFalse(text.contains("Text(speaker)"))
    }

    func testTheInspectorKeepsItsIdentifierAndItsOpaqueRail() throws {
        let text = try inspector()

        XCTAssertTrue(text.contains(".accessibilityIdentifier(\"inspector.form\")"))
        XCTAssertFalse(text.contains(".glassEffect("))
    }

    func testTheInspectorReloadsWhenTheMeetingItShowsIsRewrittenNotOnlyWhenAnotherIsSelected() throws {
        let text = try inspector()

        XCTAssertTrue(
            text.contains(".task(id: meeting) {"),
            "the detail reloads on the whole meeting value; keyed on the id alone the inspector keeps the old summary and the old x/y ancrés after Retranscrire while the band beside it shows the new ratio")
        XCTAssertFalse(text.contains(".task(id: meeting.id)"))
    }
}

final class SliceDFrenchCopyGuardTests: XCTestCase {
    private let sources = [
        "MeetingInspector.swift", "InspectorCopy.swift", "AudioTrackRow.swift", "KeyPointTrailing.swift", "MenuBarContentView.swift",
        "PopoverRecordZone.swift", "PopoverMicZone.swift", "PopoverRecentsZone.swift", "PopoverRecentRow.swift", "PopoverNotice.swift",
        "PopoverContent.swift", "MenuBarStatus.swift", "MuteWording.swift", "MuteIndicator.swift", "LibraryEmptyContent.swift",
        "SystemMuteController.swift", "OwnscribeMenuBarApp.swift", "AnchoringSummary.swift",
        "MeetingTrash.swift", "BannerState.swift", "SettingsView.swift",
    ]

    private func userVisibleLiterals(in text: String) -> [String] {
        let withoutIdentifiers = text.replacingOccurrences(
            of: #"\.accessibilityIdentifier\("[^"]*"\)"#, with: "", options: .regularExpression)
        let pattern = try! NSRegularExpression(pattern: #""((?:[^"\\]|\\.)*)""#)
        let range = NSRange(withoutIdentifiers.startIndex..., in: withoutIdentifiers)
        return pattern.matches(in: withoutIdentifiers, range: range).compactMap { match in
            Range(match.range(at: 1), in: withoutIdentifiers).map {
                String(withoutIdentifiers[$0]).replacingOccurrences(of: #"\\\([^)]*\)"#, with: "", options: .regularExpression)
            }
        }
    }

    func testTheScannerSeesEnglishInALiteralButNotInsideAnInterpolation() {
        let source = #"Text("Mute the microphone") ; Text("\(summary.anchored) ancrés") ; Text("Réactiver le micro")"#

        XCTAssertEqual(userVisibleLiterals(in: source), ["Mute the microphone", " ancrés", "Réactiver le micro"])
    }

    func testNoVisibleStringTutoiesTheUserOrSpeaksEnglish() throws {
        let forbidden = [
            #"\bClique\b"#, #"\bChoisis\b"#, #"\bLance\b"#, #"\bRestaure\b"#, #"\btranscript\b"#, #"\bError\b"#, #"\bSettings\b"#,
            #"\bQuit\b"#, #"\bRecording\b"#, #"\bCopied\b"#, #"\bCopy\b"#, #"\bMute\b"#, #"\bUnmute\b"#, #"\bStart\b"#, #"\bStop\b"#,
            #"\bmicrophone\b"#, #"\bmeetings?\b"#, #"\bsummary\b"#, #"\bCouldn"#,
            #"\bAttends\b"#, #"\bRelance\b"#, #"\btu\b"#, #"\btes\b"#,
            #"\bEnter\b"#, #"\bSaved\b"#, #"\bFailed\b"#, #"\bApply\b"#, #"\bRestart\b"#, #"\bseconds\b"#,
            #"\bdisables\b"#, #"\bKeychain\b"#, #"\bonly\b"#,
        ]
        for file in sources {
            for literal in userVisibleLiterals(in: try SourceGuard.text(file)) {
                for pattern in forbidden {
                    XCTAssertNil(
                        literal.range(of: pattern, options: .regularExpression),
                        "\(file): \"\(literal)\" matches \(pattern); the interface is French, one address form (infinitive), and says transcription")
                }
            }
        }
    }

    func testNoVisibleStringUsesAStraightApostrophe() throws {
        for file in sources {
            for literal in userVisibleLiterals(in: try SourceGuard.text(file)) where literal.contains("'") {
                XCTFail("\(file): \"\(literal)\" uses a straight apostrophe; the interface uses ’")
            }
        }
    }

    func testTheGuardActuallyReadsTheLiteralsOfTheSliceSources() throws {
        let literals = try sources.flatMap { userVisibleLiterals(in: try SourceGuard.text($0)) }

        XCTAssertTrue(literals.contains("Quitter Clew"))
        XCTAssertTrue(literals.contains("Coupure non confirmée."))
        XCTAssertTrue(literals.contains("Pistes audio"))
        XCTAssertGreaterThan(literals.count, 40, "a guard that reads nothing guards nothing")
    }
}
