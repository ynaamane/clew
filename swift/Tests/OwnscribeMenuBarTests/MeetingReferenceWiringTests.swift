import XCTest
@testable import OwnscribeMenuBar

final class MeetingReferenceWiringTests: XCTestCase {
    private func arguments(ofCallStartingWith marker: String, in text: String) throws -> [String] {
        XCTAssertEqual(
            text.components(separatedBy: marker).count - 1, 1,
            "\(marker) must appear exactly once, or this guard reads the wrong call")
        let range = try XCTUnwrap(text.range(of: marker), "\(marker) was renamed or removed; this guard needs updating")
        var depth = 0
        var current = ""
        var found: [String] = []
        var cursor = range.upperBound
        while cursor < text.endIndex {
            let character = text[cursor]
            if "([{".contains(character) {
                depth += 1
            } else if ")]}".contains(character) {
                if depth == 0 {
                    found.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                    return found
                }
                depth -= 1
            } else if character == ",", depth == 0 {
                found.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = ""
                cursor = text.index(after: cursor)
                continue
            }
            current.append(character)
            cursor = text.index(after: cursor)
        }
        XCTFail("\(marker) is never closed")
        return []
    }

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func testTheHeaderHandsTheChipTheFolderNameNotTheMeetingsPathID() throws {
        let call = try arguments(ofCallStartingWith: "MeetingHeaderView(", in: try SourceGuard.text("MeetingDetailView.swift"))

        XCTAssertTrue(
            call.contains("identifier: MeetingReference.identifier(for: meeting.directory)"),
            "the chip displays and copies the identifier agents resolve, built by the tested type from the folder")
        XCTAssertFalse(call.contains { $0.contains("meeting.id") }, "meeting.id is the absolute path: an agent cannot resolve it")
    }

    func testTheChipCopiesTheFoldersIdentifierThroughTheTestedTypeAndConfirmsOnSuccessOnly() throws {
        let text = try SourceGuard.text("MeetingDetailView.swift")
        let copy = try SourceGuard.block(after: "private func copyIdentifier()", in: text)

        XCTAssertEqual(
            trimmed(copy),
            "if MeetingReference.copyIdentifier(of: meeting.directory) { identifierConfirmation.confirm(meeting.id) }",
            "Copié must appear only when the pasteboard write succeeded, otherwise it confirms a copy that did not happen; the statement is pinned whole so a short-circuit such as `|| true` cannot slip in")
        XCTAssertFalse(text.contains("copyIdentifier(of: meeting.id"), "meeting.id is a path, not an identifier")
        XCTAssertFalse(
            text.contains("NSPasteboard") || text.contains("setString("),
            "the view must go through MeetingReference so the pasteboard write stays testable and cannot drift")
    }

    func testTheChipIsOneWholeSurfaceButtonWithAFrozenWidthAndAPointerTargetOfAtLeast28() throws {
        let chip = try SourceGuard.text("ReferenceChip.swift")
        let label = try SourceGuard.block(after: "Button(action: action)", in: chip)

        XCTAssertTrue(chip.contains(".buttonStyle(.plain)"))
        XCTAssertTrue(
            label.contains(".frame(width: width, height: ChipMetrics.height, alignment: .leading)"),
            "the chip's width is frozen from the tested metrics so Copié never reflows the technical line, and its height is the tested 28 pt")
        XCTAssertTrue(
            chip.contains("ChipMetrics.width(idleLabel: displayLabel, copiedLabel: ReferenceChip.copiedTitle)"),
            "the width must come from the idle label AND the confirmation, or the longer of the two clips")
        XCTAssertTrue(label.contains(".contentShape(RoundedRectangle(cornerRadius: ChipMetrics.cornerRadius, style: .continuous))"), "the whole surface is the hit target, not the glyph")
        XCTAssertTrue(label.contains(".strokeBorder(AppSurface.hairline.color)"), "a hairline, not a fill alone")
        XCTAssertTrue(chip.contains(".help(\"Copier « \\(identifier) »\")"), "the tooltip carries the exact string that will be copied")
        XCTAssertTrue(chip.contains(".accessibilityLabel(\"Copier l’identifiant \\(identifier)\")"))
        XCTAssertFalse(chip.contains("Copier l'identifiant"), "typographic apostrophe, as in the row menu")
    }

    func testTheCopiedStateIsAConditionalViewThatReplacesTheIdentifierInPlace() throws {
        let chip = try SourceGuard.text("ReferenceChip.swift")
        let label = try SourceGuard.block(after: "Button(action: action)", in: chip)
        let copiedBranch = try XCTUnwrap(label.range(of: "if isCopied {"))
        let idleBranch = try XCTUnwrap(label.range(of: "} else {", range: copiedBranch.upperBound..<label.endIndex))
        let copied = String(label[copiedBranch.upperBound..<idleBranch.lowerBound])
        let idle = String(label[idleBranch.upperBound...])

        XCTAssertTrue(copied.contains("ReferenceChip.copiedTitle") && copied.contains("checkmark.circle"))
        XCTAssertFalse(copied.contains("displayLabel"), "while copied the chip says Copié instead of the id")
        XCTAssertTrue(idle.contains("Text(displayLabel)") && idle.contains("doc.on.doc"))
        XCTAssertTrue(chip.contains("static let copiedTitle = \"Copié\""))
    }

    func testTheChipsIdentifiersAreDeclaredExactlyOnce() throws {
        let chip = try SourceGuard.text("ReferenceChip.swift")

        for identifier in ["meeting.identifier", "meeting.copyIdentifier"] {
            XCTAssertEqual(
                chip.components(separatedBy: ".accessibilityIdentifier(\"\(identifier)\")").count - 1, 1,
                "\(identifier) must be declared once so the AX tree can address it")
        }
    }

    func testTheConfirmationRevertsByItselfAndIsClearedWhenAnotherMeetingIsOpened() throws {
        let text = try SourceGuard.text("MeetingDetailView.swift")

        XCTAssertTrue(text.contains("@State private var identifierConfirmation = CopyConfirmationState<MeetingSummary.ID>()"))
        XCTAssertTrue(
            text.contains("private var identifierCopied: Bool { identifierConfirmation.isConfirmed(meeting.id) }"),
            "Copié is shown only for the meeting that was copied")
        XCTAssertFalse(
            text.contains(".task(id: identifierCopied)"),
            "a Bool id does not change when the same id is copied twice, so the first timer clears the second confirmation early")
        let revert = try SourceGuard.block(after: ".task(id: identifierConfirmation)", in: text)
        XCTAssertTrue(revert.contains("guard identifierCopied"), "the revert task must do nothing while nothing was copied")
        let hold = try XCTUnwrap(
            revert.range(of: "guard await CopyConfirmation.hold() else { return }"),
            "the wait goes through CopyConfirmation so the delay is tested and a cancelled wait cannot clear a newer confirmation")
        let clear = try XCTUnwrap(revert.range(of: "identifierConfirmation.clear()"), "the chip must go back to the identifier by itself")
        XCTAssertTrue(hold.upperBound <= clear.lowerBound, "the confirmation may only be cleared after the wait completed")

        let onSelection = try SourceGuard.block(after: ".task(id: meeting)", in: text)
        XCTAssertTrue(onSelection.contains("identifierConfirmation.clear()"), "Copié must not follow the user to the next meeting")
        XCTAssertTrue(onSelection.contains("lineConfirmation.clear()"), "a line confirmation must not follow the user to the next meeting")
    }

    func testNoDurationIsHardCodedInTheDetailSourcesSoTheConfirmationHasOneSourceOfTruth() throws {
        for file in ["MeetingDetailView.swift", "ReferenceChip.swift", "TranscriptLineRow.swift", "TranscriptTurnView.swift"] {
            XCTAssertFalse(
                try SourceGuard.text(file).contains("Task.sleep"),
                "\(file): every confirmation waits through CopyConfirmation.hold(); a literal delay here escapes the duration bounds the tests pin")
        }
    }

    func testTheRowContextMenuOffersTheIdentifierBeforeAndApartFromTheDestructiveItem() throws {
        let column = try SourceGuard.block(after: "struct MeetingListColumn: View", in: try SourceGuard.text("LibraryWindow.swift"))
        let menu = try SourceGuard.block(after: ".contextMenu", in: column)

        let copy = try XCTUnwrap(menu.range(of: "Button(\"Copier l’identifiant\")"), "the row menu must offer Copier l’identifiant, as plain text with a typographic apostrophe")
        let divider = try XCTUnwrap(menu.range(of: "Divider()"), "a divider must separate the destructive item")
        let delete = try XCTUnwrap(menu.range(of: "Mettre à la corbeille…"))
        XCTAssertTrue(copy.lowerBound < divider.lowerBound, "the copy item comes first")
        XCTAssertTrue(divider.lowerBound < delete.lowerBound, "the destructive item stays last and separated")

        let copyItem = String(menu[menu.startIndex..<divider.lowerBound])
        XCTAssertFalse(
            copyItem.contains("systemImage"),
            "context menus are plain text items: a styled chip cannot live in a SwiftUI .contextMenu, and an icon here would be the only one in the menu")
        XCTAssertTrue(
            copyItem.contains("MeetingReference.copyIdentifier(of: meeting.directory)"),
            "the row's own meeting must be copied, by folder, through the tested type")
        XCTAssertFalse(copyItem.contains("copyIdentifier(of: meeting.id"), "meeting.id is a path")
        XCTAssertFalse(copyItem.contains("selection"), "the menu acts on the row that was right-clicked, not on whatever is selected")
    }

    func testEveryLineBuildsItsOwnReferenceFromItsOwnTimecodeAndConfirmsOnSuccessOnly() throws {
        let turn = try SourceGuard.text("TranscriptTurnView.swift")

        XCTAssertTrue(turn.contains("let meetingDirectory: URL"))
        let row = try arguments(ofCallStartingWith: "TranscriptLineRow(", in: turn)
        XCTAssertEqual(
            row,
            [
                "utterance: utterance",
                "reference: MeetingReference.reference(for: utterance, in: meetingDirectory)",
                "isHighlighted: LineHighlightDecision.isHighlighted(lineID: utterance.id, highlightedID: highlightedUtteranceID)",
                "isCopied: copiedReferenceLineID == utterance.id",
                "focus: focus",
                "onCopy: { copyReference(of: utterance) }",
            ],
            "every argument is pinned whole: the tooltip, the confirmation and the copy all belong to this very line, and a whole-turn reference would give the first line's time to every line")

        let copy = try SourceGuard.block(after: "private func copyReference(of utterance: Utterance)", in: turn)
        XCTAssertEqual(
            trimmed(copy),
            "if MeetingReference.copyReference(of: utterance, in: meetingDirectory) { onReferenceCopied(utterance.id) }",
            "the confirmation is reported only when the pasteboard write succeeded, for the line that was copied")
        XCTAssertFalse(copy.contains("turn."))
    }

    func testTheRightClickMenuOfALineStaysAsASecondRouteToTheSameCopy() throws {
        let turn = try SourceGuard.text("TranscriptTurnView.swift")

        let menu = try SourceGuard.block(after: ".contextMenu", in: turn)
        XCTAssertTrue(menu.contains("copyReference(of: utterance)"))
        XCTAssertTrue(menu.contains("Button(LineAccessibility.copyActionName)"), "a plain text item, named like the VoiceOver action")
        XCTAssertFalse(menu.contains("systemImage"))
        XCTAssertFalse(menu.contains("turn."))
    }

    func testTheGutterTimecodeIsAButtonThatRunsTheCopyItWasGiven() throws {
        let row = try SourceGuard.text("TranscriptLineRow.swift")

        XCTAssertEqual(
            row.components(separatedBy: "Button(action: onCopy) {").count - 1, 1,
            "the timecode button is the pointer route to the per-line copy (the selectable text swallows the click). A Button given an empty or different closure compiles, looks right and copies nothing")
        let button = try SourceGuard.block(after: "Button(action: onCopy)", in: row)
        XCTAssertTrue(button.contains("Text(utterance.timecode)"), "the timecode is always the gutter content")
        XCTAssertFalse(button.contains("if "), "the gutter never swaps its content: the timecode stays visible while Copié is shown beside it")
        XCTAssertFalse(row.contains("checkmark"), "the confirmation is the word Copié, not a glyph that replaces the timecode")
        XCTAssertTrue(button.contains(".frame(width: ReadingMeasure.gutterWidth, alignment: .leading)"))
        XCTAssertTrue(button.contains(".contentShape(Rectangle())"), "the plain style makes only the digits clickable; the whole gutter must be")
    }

    func testTheLineIsOneSpokenElementWithTheNamedCopyAction() throws {
        let lines = try SourceGuard.lines("TranscriptLineRow.swift")
        let chain = SourceGuard.modifierChain(attachedTo: ".onHover { hovering in", in: lines)

        XCTAssertTrue(chain.contains(".accessibilityElement(children: .ignore)"), "one element per line, not three focus stops: \(chain)")
        XCTAssertTrue(chain.contains(".accessibilityAction(named: LineAccessibility.copyActionName) { onCopy() }"), "the named VoiceOver action runs the same copy: \(chain)")
        XCTAssertTrue(chain.contains { $0.hasPrefix(".accessibilityLabel(LineAccessibility.label(speaker: utterance.speaker, timecode: utterance.timecode, text: utterance.text))") })
        XCTAssertTrue(chain.contains(".accessibilityIdentifier(\"meeting.transcriptLine\")"))
        XCTAssertTrue(try SourceGuard.text("TranscriptLineRow.swift").contains(".focusable(false)"), "no tab stop per line: the named action is the keyboard route")
    }

    func testTheLineConfirmationIsOwnedByTheDetailViewAndRevertsWithoutClearingANewerOne() throws {
        let text = try SourceGuard.text("MeetingDetailView.swift")

        XCTAssertTrue(text.contains("@State private var lineConfirmation = CopyConfirmationState<UUID>()"))
        XCTAssertTrue(text.contains("private var copiedReferenceLineID: UUID? { lineConfirmation.target }"))
        XCTAssertFalse(
            text.contains(".task(id: copiedReferenceLineID)"),
            "a UUID id does not change when the same line is copied twice, so the first timer clears the second confirmation early")
        let revert = try SourceGuard.block(after: ".task(id: lineConfirmation)", in: text)
        XCTAssertTrue(revert.contains("guard copiedReferenceLineID != nil else { return }"), "nothing to revert while no line was copied")
        let hold = try XCTUnwrap(revert.range(of: "guard await CopyConfirmation.hold() else { return }"))
        let clear = try XCTUnwrap(revert.range(of: "lineConfirmation.clear()"))
        XCTAssertTrue(
            hold.upperBound <= clear.lowerBound,
            "copying a second line cancels the first line's task; clearing after a cancelled wait would wipe the second line's confirmation at once")
    }

    func testTheTurnViewCallSiteHandsOverTheMeetingsOwnFolderAndTheConfirmationState() throws {
        let call = try arguments(ofCallStartingWith: "TranscriptTurnView(", in: try SourceGuard.text("MeetingDetailView.swift"))

        XCTAssertEqual(
            call,
            [
                "turn: turn",
                "meetingDirectory: meeting.directory",
                "highlightedUtteranceID: highlightedUtteranceID",
                "copiedReferenceLineID: copiedReferenceLineID",
                "palette: palette",
                "focus: focus",
                "onReferenceCopied: { lineConfirmation.confirm($0) }",
            ],
            "every argument is pinned whole: a suffix such as .deletingLastPathComponent() on the folder would make every reference start with the library's name instead of the meeting's id")
    }

    func testNoModifierTurnsTheCopyControlsIntoDeadOrInvisibleOnes() throws {
        let neutralisers = [".disabled(", ".hidden()", ".opacity(", ".allowsHitTesting(", ".accessibilityHidden("]
        for file in ["ReferenceChip.swift", "TranscriptLineRow.swift"] {
            let text = try SourceGuard.text(file)
            for modifier in neutralisers {
                XCTAssertFalse(
                    text.contains(modifier),
                    "\(file) carries \(modifier): the control still compiles, still reads in the source, and is dead or invisible on screen. Source guards cannot see the effect, so the modifier itself is forbidden; the glyph and the confirmation are conditional views")
            }
        }
    }

    func testTheLineIdentifiersAreDeclaredExactlyOnce() throws {
        let row = try SourceGuard.text("TranscriptLineRow.swift")

        for identifier in ["meeting.copyReference", "meeting.transcriptLine"] {
            XCTAssertEqual(row.components(separatedBy: ".accessibilityIdentifier(\"\(identifier)\")").count - 1, 1, identifier)
        }
    }

    func testTheLinesCopiedStateShowsTheWordCopieNextToTheStillVisibleTimecodeAndNoOpacitySwap() throws {
        let row = try SourceGuard.text("TranscriptLineRow.swift")
        let slot = try SourceGuard.block(after: "private var trailingSlot: some View", in: row)

        XCTAssertTrue(slot.contains("if isCopied {") && slot.contains("Text(\"Copié\")"))
        XCTAssertTrue(slot.contains("} else if isActive {") && slot.contains("Image(systemName: \"doc.on.doc\")"))
        XCTAssertTrue(row.contains("private var isActive: Bool { isHovering || isCopied || isHighlighted }"), "hover, copied and anchored all raise the same wash")
    }
}
