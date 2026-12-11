import XCTest
@testable import OwnscribeMenuBar

final class PopoverWiringTests: XCTestCase {
    private let popoverFiles = [
        "MenuBarContentView.swift", "PopoverRecordZone.swift", "PopoverMicZone.swift", "PopoverRecentsZone.swift",
        "PopoverRecentRow.swift", "PopoverNotice.swift",
    ]

    func testTheRecordControlIsAFullWidthProminentButtonTintedByTheSharedPresentation() throws {
        let file = try SourceGuard.text("PopoverRecordZone.swift")
        let lines = try SourceGuard.lines("PopoverRecordZone.swift")
        let chain = SourceGuard.modifierChain(attachedTo: "Button {", in: lines)

        XCTAssertTrue(chain.contains(".buttonStyle(.borderedProminent)"), "the popover is a normal window: the opaque prominent style, never a glass fallback: \(chain)")
        XCTAssertTrue(chain.contains(".tint(RecordButtonPresentation.tint(isRecording: appState.isRecording).color)"), "ink at rest, red only while recording: \(chain)")
        XCTAssertTrue(chain.contains(".accessibilityIdentifier(\"popover.recordButton\")"))
        XCTAssertTrue(file.contains("minHeight: PopoverLayout.recordButtonHeight"), "the control is 44 pt tall")
        XCTAssertEqual(PopoverLayout.recordButtonHeight, 44)
        XCTAssertTrue(file.contains("Task { await appState.toggleRecording() }"), "the control must reach the state machine")
        XCTAssertTrue(file.contains("appState.isRecording ? \"Arrêter\" : \"Enregistrer\""))
    }

    func testTheStatusLineUnderTheControlComesFromThePopoverStatusOfTheLivePhase() throws {
        let file = try SourceGuard.text("PopoverRecordZone.swift")

        XCTAssertTrue(
            file.contains("PopoverStatus.make(phase: appState.phase, activeDirectory: appState.activeMeetingDirectory, calendar: .current)"),
            "a hard-coded status would keep saying Enregistrement depuis a time that is long gone")
        XCTAssertTrue(file.contains("ProgressView(value: fraction)"), "a known fraction is a determinate bar")
        XCTAssertTrue(file.contains("ProgressView()") || file.contains(".progressViewStyle(.linear)"), "an unknown one is indeterminate, never zero")
        XCTAssertFalse(file.contains("ElapsedTime"), "once per surface: the menu bar carries the chrono, the popover says since when")
    }

    func testTheMicRowIsOneButtonThatTogglesTheMuteAndSpeaksItsStateAndShortcut() throws {
        let file = try SourceGuard.text("PopoverMicZone.swift")
        let chain = SourceGuard.modifierChain(attachedTo: "Button {", in: try SourceGuard.lines("PopoverMicZone.swift"))
        let action = try SourceGuard.block(after: "Button", in: file)

        XCTAssertTrue(action.contains("appState.toggleMasterMute()"))
        XCTAssertTrue(chain.contains(".accessibilityLabel(row.words)"), "\(chain)")
        XCTAssertTrue(chain.contains(".accessibilityHint(row.accessibilityHint)"), "\(chain)")
        XCTAssertTrue(chain.contains(".accessibilityIdentifier(\"popover.micRow\")"))
        XCTAssertTrue(
            file.contains("PopoverMicRow.make(indicator: appState.muteIndicator, micCaptureEnabled: appState.isMicCaptureEnabled, shortcut: HotKeyCombo.defaultMuteToggle.displayText)"),
            "state, mic setting and shortcut all come from the live sources")
        XCTAssertTrue(file.contains("if let keycap = HotKeyCombo.defaultMuteToggle.displayText"), "the keycap is generated from the registered combo")
    }

    func testTheMuteWarningShowsWheneverTheStateHoldsOneNotOnlyWhenTheIndicatorIsUnconfirmed() throws {
        let file = try SourceGuard.text("PopoverMicZone.swift")

        XCTAssertTrue(file.contains("if let warning = appState.muteWarningContent"))
        XCTAssertFalse(
            file.contains("muteIndicator == .mutedUnverified"),
            "a failed unmute leaves the indicator at notMuted with a warning: gating on the indicator would hide the one case where the mic may still be muted for the call")
        XCTAssertTrue(file.contains("PopoverNotice(") && file.contains("headline: warning.headline") && file.contains("detail: warning.detail"))
        XCTAssertTrue(file.contains(".accessibilityIdentifier(\"popover.muteWarning\")"))
    }

    func testTheNoticeIsAnAttentionBannerWithAnIconPrimaryTextAndNoRedLiteral() throws {
        let file = try SourceGuard.text("PopoverNotice.swift")

        XCTAssertTrue(file.contains("Image(systemName: \"exclamationmark.triangle.fill\")"))
        XCTAssertTrue(file.contains("AppSurface.attention.color"))
        XCTAssertTrue(file.contains("AppSurface.bannerFill.color"))
        XCTAssertTrue(file.contains(".foregroundStyle(.primary)"), "the words stay primary ink on the 14 % orange fill")
        XCTAssertTrue(file.contains(".accessibilityElement(children: .combine)"))
        XCTAssertTrue(file.contains(".accessibilityAddTraits(.isStaticText)") || file.contains(".accessibilityLabel("))
    }

    func testAFailureIsShownAsANoticeNotAsRedTextBecauseRedBelongsToRecordingAlone() throws {
        let zone = try SourceGuard.text("PopoverRecordZone.swift")

        XCTAssertTrue(zone.contains("case .failure(let message)"))
        XCTAssertTrue(zone.contains("PopoverNotice(headline: nil, detail: message)"))
    }

    func testTheRecentsAreTrimmedToFiveAndGroupedByDay() throws {
        let zone = try SourceGuard.text("PopoverRecentsZone.swift")

        XCTAssertTrue(
            zone.contains("from: appState.recentMeetings, inFlight: appState.inFlightMeetingDirectories, limit: PopoverLayout.recentLimit"),
            "an untrimmed archive would become a 60-row popover, and the folder being recorded is not a recent meeting yet")
        XCTAssertFalse(zone.contains("ForEach(appState.recentMeetings)"))
        XCTAssertTrue(zone.contains("DayGrouping.sections("))
        XCTAssertTrue(zone.contains("Text(\"Récentes\")"))
        XCTAssertTrue(zone.contains("Aucune réunion"))
    }

    func testOpeningARecentSelectsItInTheLibraryInsteadOfOpeningAFinderFolder() throws {
        let zone = try SourceGuard.text("PopoverRecentsZone.swift")
        let row = try SourceGuard.text("PopoverRecentRow.swift")

        XCTAssertTrue(zone.contains("appState.requestMeeting(folderName: meeting.directory.lastPathComponent)"))
        XCTAssertTrue(zone.contains("openWindow(id: LibraryWindow.sceneID)"))
        XCTAssertTrue(zone.contains("NSApplication.shared.activate(ignoringOtherApps: true)"))
        XCTAssertFalse(row.contains("NSWorkspace.shared.open("), "the old click opened the folder; that capability moved to the context menu")
        XCTAssertFalse(zone.contains("NSWorkspace.shared.open("))
    }

    func testTheRecentRowKeepsTheFinderFolderAsAPlainTextContextMenuItem() throws {
        let row = try SourceGuard.text("PopoverRecentRow.swift")
        let menu = try SourceGuard.block(after: ".contextMenu", in: row)

        XCTAssertTrue(menu.contains("Button(\"Afficher dans le Finder\")"))
        XCTAssertTrue(menu.contains("NSWorkspace.shared.activateFileViewerSelecting([meeting.directory])"))
        XCTAssertTrue(menu.contains("Button(\"Copier l’identifiant\")"))
        XCTAssertFalse(menu.contains("Label("), "context menu items are plain text: an image-bearing item crosses into AppKit and loses its text")
    }

    func testTheRecentChipCopiesThroughMeetingReferenceAndConfirmsOnlyOnSuccess() throws {
        let zone = try SourceGuard.text("PopoverRecentsZone.swift")

        XCTAssertTrue(
            zone.contains("if MeetingReference.copyIdentifier(of: meeting.directory) { identifierConfirmation.confirm(meeting.id) }"),
            "Copié must follow a pasteboard write that succeeded")
        XCTAssertTrue(zone.contains("@State private var identifierConfirmation = CopyConfirmationState<MeetingSummary.ID>()"))
        XCTAssertTrue(zone.contains("guard await CopyConfirmation.hold() else { return }"), "the confirmation reverts through the tested hold, not a literal sleep")
        XCTAssertFalse(zone.contains("Task.sleep"))
    }

    func testTheRecentRowsChipHasAFrozenWidthAndNeverSwapsItsTextByOpacity() throws {
        let row = try SourceGuard.text("PopoverRecentRow.swift")

        XCTAssertTrue(row.contains("PopoverChipMetrics.width(idleLabel: recent.chipLabel, copiedLabel: \"Copié\")"))
        XCTAssertTrue(row.contains("if isCopied {"))
        XCTAssertTrue(row.contains(".help(\"Copier « \\(recent.folderName) »\")"), "the tooltip carries the full identifier that will be copied")
        XCTAssertTrue(row.contains(".accessibilityLabel(\"Copier l’identifiant \\(recent.folderName)\")"))
        for forbidden in [".opacity(", ".hidden()", ".accessibilityHidden("] {
            XCTAssertFalse(row.contains(forbidden), "\(forbidden) would turn the chip into a dead or invisible control")
        }
    }

    func testTheFooterIsFrenchAndQuitGoesThroughTheOneFunctionThatRestoresTheMicrophoneBeforeTerminating() throws {
        let file = try SourceGuard.text("MenuBarContentView.swift")
        let quit = try SourceGuard.block(after: "Button(\"Quitter Clew\")", in: file)
        let state = try SourceGuard.text("AppState.swift")
        let quitFunction = try SourceGuard.block(after: "public func quitApplication()", in: state)

        XCTAssertTrue(quit.contains("appState.quitApplication()"), "the menu item must not terminate by itself")
        let restore = try XCTUnwrap(SourceGuard.position(of: "restoreUnmutedOnQuit()", in: quitFunction))
        let terminate = try XCTUnwrap(SourceGuard.position(of: "terminateApplication()", in: quitFunction))
        XCTAssertLessThan(
            restore, terminate,
            "Cmd+Q and the signals are covered elsewhere; this menu item is the one exit path that is only covered if it unmutes first")
        XCTAssertTrue(file.contains("Button(\"Ouvrir Clew\")"))
        XCTAssertTrue(file.contains("SettingsLink"))
        XCTAssertTrue(file.contains("Text(\"Réglages…\")"))
        XCTAssertTrue(file.contains(".keyboardShortcut(\"0\", modifiers: .command)"))
    }

    func testThePopoverHasItsWidthItsRefreshAndTheThreeZonesInOrder() throws {
        let file = try SourceGuard.text("MenuBarContentView.swift")

        XCTAssertTrue(file.contains(".frame(width: PopoverLayout.width)"))
        XCTAssertTrue(file.contains("appState.refreshRecentMeetings()"))
        let record = try XCTUnwrap(SourceGuard.position(of: "PopoverRecordZone()", in: file))
        let mic = try XCTUnwrap(SourceGuard.position(of: "PopoverMicZone()", in: file))
        let recents = try XCTUnwrap(SourceGuard.position(of: "PopoverRecentsZone()", in: file))
        XCTAssertLessThan(record, mic)
        XCTAssertLessThan(mic, recents)
    }

    func testNoPopoverFileUsesALiteralStatusColourOrALowContrastStyle() throws {
        let literal = try NSRegularExpression(pattern: #"(?:[(\s,]|Color)\.(?:red|orange|green|yellow|purple|blue)\b"#)
        for file in popoverFiles + ["MenuBarStatus.swift"] {
            let text = try SourceGuard.text(file)
            let range = NSRange(text.startIndex..., in: text)
            XCTAssertNil(literal.firstMatch(in: text, range: range), "\(file) uses a literal status colour: red is reserved for recording, orange and green are AppSurface tokens")
            for forbidden in [".tertiary", ".foregroundStyle(.secondary)", ".glassEffect(", ".italic()", ".tracking(", ".uppercased()"] {
                XCTAssertFalse(text.contains(forbidden), "\(file) uses \(forbidden)")
            }
        }
    }

    func testTheWholeRecentRowOpensTheMeetingWhileTheChipKeepsItsOwnClick() throws {
        let lines = try SourceGuard.lines("PopoverRecentRow.swift")
        let chain = SourceGuard.modifierChain(attachedTo: "VStack(alignment: .leading, spacing: 0) {", in: lines)

        let shape = try XCTUnwrap(chain.firstIndex(of: ".contentShape(Rectangle())"), "the row highlights on hover as a whole, so it must be clickable as a whole: \(chain)")
        let tap = try XCTUnwrap(chain.firstIndex(of: ".onTapGesture(perform: onOpen)"), "the hover wash promised a click target that only the excerpt provided: \(chain)")
        XCTAssertLessThan(shape, tap)
        XCTAssertTrue(try SourceGuard.text("PopoverRecentRow.swift").contains("Button(action: onCopy) {"), "the chip is its own button, so a click on it copies instead of opening")
    }
}
