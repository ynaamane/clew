import XCTest
@testable import OwnscribeMenuBar

final class LibraryShellWiringTests: XCTestCase {
    private func toolbarBlock() throws -> String {
        try SourceGuard.block(after: ".toolbar", in: try SourceGuard.text("LibraryWindow.swift"))
    }

    private func positions(of markers: [String], in text: String) throws -> [Int] {
        try markers.map { marker in
            try XCTUnwrap(SourceGuard.position(of: marker, in: text), "\(marker) is missing from the toolbar; the shell order guard needs updating or the control was dropped")
        }
    }

    func testToolbarGroupsKeepTheDesignOrderRetranscribeCopyTrashRecordInspector() throws {
        let toolbar = try toolbarBlock()
        let order = try positions(
            of: [
                "library.retranscribeMenu", "meeting.copyTranscript",
                "library.deleteMeetingButton", "library.recordButton", "library.inspectorToggle",
            ],
            in: toolbar)

        XCTAssertEqual(order, order.sorted(), "toolbar order must be [Retranscrire] | [Copier] | [Corbeille] … [Enregistrer] | [Inspecteur]; got positions \(order)")
    }

    func testEveryGroupIsSeparatedFromTheNextByAToolbarSpacer() throws {
        let toolbar = try toolbarBlock()

        func between(_ first: String, _ second: String) throws -> String {
            let start = try XCTUnwrap(toolbar.range(of: first), "\(first) missing")
            let end = try XCTUnwrap(toolbar.range(of: second), "\(second) missing")
            guard start.upperBound <= end.lowerBound else {
                XCTFail("\(second) comes before \(first) in the toolbar")
                return ""
            }
            return String(toolbar[start.upperBound..<end.lowerBound])
        }

        XCTAssertTrue(try between("library.retranscribeMenu", "meeting.copyTranscript").contains("ToolbarSpacer(.fixed"), "retranscribe and copy must sit in separate capsules")
        XCTAssertTrue(try between("meeting.copyTranscript", "library.deleteMeetingButton").contains("ToolbarSpacer(.fixed"), "copy and trash must sit in separate capsules")
        XCTAssertTrue(
            try between("library.deleteMeetingButton", "library.recordButton").contains("ToolbarSpacer(.flexible"),
            "Enregistrer sits alone, after a flexible gap, and never touches the trash")
        XCTAssertTrue(try between("library.recordButton", "library.inspectorToggle").contains("ToolbarSpacer(.fixed"), "the inspector toggle is its own group")
    }

    func testTheRecordButtonIsNeverAdjacentToTheTrashButton() throws {
        let toolbar = try toolbarBlock()
        let trash = try XCTUnwrap(SourceGuard.position(of: "library.deleteMeetingButton", in: toolbar))
        let record = try XCTUnwrap(SourceGuard.position(of: "library.recordButton", in: toolbar))

        XCTAssertGreaterThan(record, trash)
        guard record > trash else { return }
        let gap = String(toolbar.dropFirst(trash).prefix(record - trash))
        XCTAssertTrue(gap.contains("ToolbarSpacer"), "a mis-click on Enregistrer must not land on a destructive control")
    }

    func testTheToolbarButtonsAreIconOnlyAndKeepTheirHelp() throws {
        let toolbar = try toolbarBlock()

        XCTAssertGreaterThanOrEqual(
            toolbar.components(separatedBy: ".labelStyle(.iconOnly)").count - 1, 4,
            "retranscribe, copy, trash and the inspector toggle are icon-only; the title becomes the VoiceOver label")
        XCTAssertGreaterThanOrEqual(
            toolbar.components(separatedBy: ".help(").count - 1, 5,
            "an icon-only button needs its .help tag: retranscribe, copy, trash, inspector, record")
    }

    func testTheRecordButtonCarriesProminentGlassOnItsOwnChainWithAnOpaqueFallback() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")
        let record = try SourceGuard.block(after: "private var recordButton: some View", in: window)

        XCTAssertTrue(
            record.contains("button.buttonStyle(.glassProminent)"),
            "the glass belongs on the record Button itself, as a toolbar control; it is the one place the design allows tinted glass")
        XCTAssertTrue(
            record.contains("button.buttonStyle(.borderedProminent)"),
            "Reduce Transparency and Increase Contrast must get an opaque style: red glass over a translucent bar is not provable and can fail contrast")
        XCTAssertTrue(record.contains("switch recordButtonStyle"), "the style is chosen by the tested decision, not hard-coded")
        XCTAssertTrue(
            window.contains("RecordButtonPresentation.style(reduceTransparency: reduceTransparency, increasedContrast: colorSchemeContrast == .increased)"),
            "the decision must be fed the live accessibility environment: Reduce Transparency and Increase Contrast")
        XCTAssertTrue(record.contains(".tint(RecordButtonPresentation.tint(isRecording: appState.isRecording).color)"), "ink at rest, red only while recording")
        XCTAssertTrue(record.contains("Label(appState.isRecording ? \"Arrêter\" : \"Enregistrer\""))
        XCTAssertTrue(
            try toolbarBlock().contains(".accessibilityIdentifier(\"library.recordButton\")"),
            "the identifier is applied where the button is placed in the toolbar, so the order guard can see it")
        XCTAssertTrue(record.contains("RecordButtonPresentation.symbolName(isRecording: appState.isRecording)"))
    }

    func testTheInspectorToggleHasNoShortcutOfItsOwnBecauseTheMenuCommandOwnsOptionCommandZero() throws {
        let toolbar = try toolbarBlock()

        XCTAssertFalse(
            toolbar.contains(".keyboardShortcut"),
            "⌥⌘0 is registered once, on the View-menu command in the App scene; a second registration on the toolbar button makes the shortcut ambiguous")
        XCTAssertTrue(toolbar.contains("LibraryDefaults.inspectorPresentedKey") == false, "the toggle goes through the bound property, not a second reading of the key")
        XCTAssertTrue(toolbar.contains("inspectorPresented.toggle()"))
    }

    func testTheInspectorStateIsOneStoredKeySharedByTheWindowAndTheMenuCommand() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")
        let app = try SourceGuard.text("OwnscribeMenuBarApp.swift")

        XCTAssertTrue(window.contains("@AppStorage(LibraryDefaults.inspectorPresentedKey) private var inspectorPresented = false"))
        XCTAssertTrue(app.contains("@AppStorage(LibraryDefaults.inspectorPresentedKey) private var inspectorPresented = false"))
        XCTAssertTrue(app.contains(".keyboardShortcut(\"0\", modifiers: [.option, .command])"))
        XCTAssertTrue(app.contains("\"Afficher l’inspecteur\"") && app.contains("\"Masquer l’inspecteur\""))
        XCTAssertTrue(app.contains("inspectorPresented.toggle()"))
    }

    func testTheInspectorIsBoundToTheStoredPreferenceAndNotPinnedOpen() throws {
        let detail = try SourceGuard.text("MeetingDetailView.swift")

        XCTAssertFalse(detail.contains("isPresented: .constant(true)"), "the inspector is a toggle, never always open")
        XCTAssertTrue(detail.contains(".inspector(isPresented: $inspectorPresented)"))
        XCTAssertTrue(detail.contains(".inspectorColumnWidth(min: LibraryLayout.inspector.min, ideal: LibraryLayout.inspector.ideal, max: LibraryLayout.inspector.max)"))
        XCTAssertTrue(
            try SourceGuard.text("LibraryWindow.swift").contains("MeetingDetailView(meeting: meeting, inspectorPresented: $inspectorPresented)"),
            "the detail view must receive the window's binding, or the toolbar toggle and the inspector drift apart")
    }

    func testNoManualGlassIsLeftOnAnyContentSurfaceOfTheShell() throws {
        for file in ["LibraryWindow.swift", "LibrarySidebarView.swift", "MeetingRowView.swift", "MeetingInspector.swift", "MeetingDetailView.swift", "InlineBanner.swift"] {
            let text = try SourceGuard.text(file)
            XCTAssertFalse(
                text.contains(".glassEffect("),
                "\(file) calls .glassEffect( — the system already gives the sidebar glass, the inspector and the banner are content and get an opaque semantic background; glass is reserved for toolbar controls.")
            XCTAssertFalse(text.contains("GlassEffectContainer"), "\(file) groups glass, which only floating controls may do")
        }
    }

    func testTheSidebarListIsTheColumnRootWithItsWidthChainedOnTheList() throws {
        let lines = try SourceGuard.lines("LibrarySidebarView.swift")
        let chain = SourceGuard.modifierChain(attachedTo: "List(selection: $selection)", in: lines)

        XCTAssertTrue(
            chain.contains { $0.contains(".navigationSplitViewColumnWidth(min: LibraryLayout.sidebar.min, ideal: LibraryLayout.sidebar.ideal, max: LibraryLayout.sidebar.max)") },
            "with the ZStack gone the List IS the sidebar column root, so the width is chained on it; chain: \(chain)")
        XCTAssertTrue(chain.contains { $0.contains(".accessibilityIdentifier(\"library.sidebar\")") }, "chain: \(chain)")
        XCTAssertFalse(try SourceGuard.text("LibrarySidebarView.swift").contains("ZStack"), "the ZStack existed only to host the glass and the banner; both are gone")
        XCTAssertFalse(try SourceGuard.text("LibraryWindow.swift").contains("ZStack"), "no container around the split view's columns")
    }

    func testThePipelineBannerLivesAtTheTopOfTheDetailColumnAndNotOverTheSidebar() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")
        let detail = try SourceGuard.text("MeetingDetailView.swift")

        XCTAssertEqual(window.components(separatedBy: "InlineBanner(").count - 1, 1, "one banner, declared once")
        let declaration = try SourceGuard.block(after: "private var detailBanner: some View", in: window)
        XCTAssertTrue(declaration.contains("InlineBanner("), "the banner is declared once, in detailBanner")
        XCTAssertTrue(
            window.contains("isRecording: appState.isRecording)\n                    .safeAreaInset(edge: .top, spacing: 0) { detailTopInset }"),
            "the empty state gets the recording band and the banner as one top inset")
        XCTAssertTrue(
            window.contains("MeetingDetailView(meeting: meeting, inspectorPresented: $inspectorPresented) { detailTopInset }"),
            "the selected state hands the band and the banner to the detail view, which owns the scroll view the inset must reach")
        XCTAssertTrue(
            try SourceGuard.block(after: "private var detailTopInset: some View", in: window).contains("detailBanner"),
            "the banner stays inside the inset the band shares")
        XCTAssertTrue(
            detail.contains(".safeAreaInset(edge: .top, spacing: 0) { topInset() }"),
            "MEASURED off-screen: an inset applied OUTSIDE .inspector does not reach the scroll view inside it (the transcript header slid under the banner), so it is applied to the ScrollView itself")
        let start = try XCTUnwrap(window.range(of: "NavigationSplitView {"))
        let end = try XCTUnwrap(window.range(of: "} content:", range: start.upperBound..<window.endIndex))
        XCTAssertFalse(String(window[start.upperBound..<end.lowerBound]).contains("InlineBanner"), "the banner must not cover the sidebar")
    }

    func testTheBannerIsOpaqueAndItsCloseButtonIsLabelled() throws {
        let banner = try SourceGuard.text("InlineBanner.swift")

        XCTAssertTrue(banner.contains(".accessibilityLabel(\"Fermer\")"), "an xmark-only button needs a spoken name")
        XCTAssertTrue(banner.contains(".help(\"Fermer\")"))
        XCTAssertTrue(banner.contains("AppSurface.bannerFill"), "the fill is the tested opaque token, not a hand-picked opacity")
        XCTAssertTrue(banner.contains("AppSurface.attention"))
    }

    func testTheInspectorIsContentWithAnOpaqueSemanticBackgroundAndALeadingHairline() throws {
        let lines = try SourceGuard.lines("MeetingInspector.swift")
        let chain = SourceGuard.modifierChain(attachedTo: "ScrollView {", in: lines)

        XCTAssertTrue(chain.contains { $0.contains(".background(AppSurface.inspector.color)") }, "root chain: \(chain)")
        XCTAssertTrue(
            chain.contains { $0.contains(".overlay(alignment: .leading)") && $0.contains("AppSurface.hairline.color") },
            "the inspector is separated from the transcript by a leading hairline, not by glass; root chain: \(chain)")
        XCTAssertTrue(chain.contains { $0.contains(".accessibilityIdentifier(\"inspector.form\")") })
    }

    func testTheToolbarAndSearchStringsAreFrenchAndTheTrashVerbIsShared() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")

        for expected in [
            "\"Mettre à la corbeille…\"", "\"Retranscrire\"", "\"Erreur\"", "\"Copier la transcription\"",
            "prompt: \"Rechercher\"",
        ] {
            XCTAssertTrue(window.contains(expected), "LibraryWindow.swift is missing \(expected)")
        }
        for forbidden in [
            "Label(\"Error\"", "Copier le transcript", "Attribuer les intervenants", "Attribuer les voix", "Supprimer la réunion\",",
            "Rechercher dans les réunions…", "(transcript et enregistrements)",
        ] {
            XCTAssertFalse(window.contains(forbidden), "LibraryWindow.swift still contains \(forbidden)")
        }
    }

    func testCopyingTheTranscriptGoesThroughTheFolderLoaderAndConfirmsOnlyOnSuccess() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")

        XCTAssertTrue(
            window.contains("if TranscriptClipboard.copyTranscript(of: meeting.directory) { transcriptCopyConfirmation.confirm(meeting.id) }"),
            "the confirmation must follow a successful copy of the folder's transcript, pinned whole so `|| true` cannot slip in")
        XCTAssertFalse(try SourceGuard.text("MeetingDetailView.swift").contains("TranscriptClipboard.copy("), "the detail view no longer owns the copy button")
    }

    func testTheWindowDeclaresTheDefaultSizeAndTheContentMinimumFromTheLayoutTokens() throws {
        let app = try SourceGuard.text("OwnscribeMenuBarApp.swift")
        let window = try SourceGuard.text("LibraryWindow.swift")

        XCTAssertTrue(app.contains(".defaultSize(width: LibraryLayout.defaultWindow.width, height: LibraryLayout.defaultWindow.height)"))
        XCTAssertTrue(app.contains(".windowResizability(.contentMinSize)"))
        XCTAssertTrue(window.contains(".frame(minWidth: LibraryLayout.minimumWindowWidth, minHeight: LibraryLayout.minimumWindowHeight)"))
        XCTAssertTrue(window.contains(".frame(minWidth: LibraryLayout.detailMinWidth)"), "the detail column's floor comes from the layout token")
    }

    func testTheListColumnWidthComesFromTheLayoutTokens() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")

        XCTAssertTrue(window.contains(".navigationSplitViewColumnWidth(min: LibraryLayout.list.min, ideal: LibraryLayout.list.ideal, max: LibraryLayout.list.max)"))
    }
}
