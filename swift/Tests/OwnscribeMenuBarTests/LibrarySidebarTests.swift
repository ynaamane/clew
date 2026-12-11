import XCTest
@testable import OwnscribeMenuBar

final class LibrarySidebarTests: XCTestCase {
    private func meeting(
        _ name: String,
        transcript: Bool = true,
        summary: Bool = true,
        actions: Int? = 0,
        unanchored: Int? = 0
    ) -> MeetingSummary {
        MeetingSummary(
            directory: URL(fileURLWithPath: "/tmp/\(name)"),
            hasTranscript: transcript,
            hasSummary: summary,
            actionItemCount: actions,
            unanchoredClaimCount: unanchored
        )
    }

    func testSidebarStaysWithinTwoLevelsOfHierarchy() {
        let sections = LibrarySidebar.sections(for: [])

        for section in sections {
            for item in section.items {
                XCTAssertTrue(
                    item.children.isEmpty,
                    "A sidebar may show at most two levels (group + item); deeper hierarchies belong in the content list")
            }
        }
    }

    func testTheUnanchoredFilterIsNotLabelledAsItsOwnOpposite() {
        let withMissingEvidence = meeting("bad", unanchored: 2)
        let item = LibrarySidebar.sections(for: [withMissingEvidence])
            .flatMap(\.items)
            .first { $0.filter == .unanchored }

        let title = item?.title ?? ""
        XCTAssertEqual(item?.count, 1, "the filter selects meetings whose claims LACK evidence")
        XCTAssertFalse(
            title == "Ancres" || title == "Ancrées" || title == "Avec preuves",
            "This row lists meetings MISSING evidence. A shortening to \"\(title)\" inverts the anti-hallucination signal: it names the presence of anchors while selecting their absence.")
        XCTAssertTrue(
            title.lowercased().hasPrefix("non ") || title.lowercased().hasPrefix("sans "),
            "The label must carry the negation that the filter applies; \"\(title)\" does not")
    }

    func testLibraryLabelsFitTheSidebarTheyAreRenderedIn() {
        let widest = LibrarySidebar.sections(for: [meeting("a")])
            .first { $0.id == "library" }?
            .items
            .map(\.title.count)
            .max() ?? 0

        XCTAssertLessThanOrEqual(
            widest, 20,
            "\"Toutes les réunions\" is the longest at 19 characters / 117pt, and a row spends ~73pt on inset, icon, gaps and badge, so it needs ~190pt of the 216pt column. The labels fit. Truncation in a render means the column width is not reaching the column — see testColumnWidthIsAppliedToTheSidebarContainerNotTheListInsideIt — not that a label is too long. Shortening them was tried, fixed nothing, and inverted one label's meaning.")
    }

    func testColumnWidthIsChainedOnTheListThatIsTheSidebarColumnRoot() throws {
        let lines = try SourceGuard.lines("LibrarySidebarView.swift")

        let chain = SourceGuard.modifierChain(attachedTo: "List(selection: $selection)", in: lines)

        XCTAssertTrue(
            chain.contains { $0.hasPrefix(".navigationSplitViewColumnWidth(min:") },
            "The sidebar List is the column root now that the glass ZStack is gone; the width must be chained on it directly. Under the old ZStack the same modifier on the inner List never reached the column NavigationSplitView measures, which collapsed the sidebar. Its own modifier chain: \(chain)")
        XCTAssertFalse(
            try SourceGuard.text("LibrarySidebarView.swift").contains("ZStack"),
            "reintroducing a container around the sidebar List silently changes the receiver of its column width")
    }

    func testAllMeetingsCountsEverything() {
        let meetings = [meeting("a"), meeting("b"), meeting("c")]

        let all = LibrarySidebar.sections(for: meetings)
            .flatMap(\.items)
            .first { $0.filter == .all }

        XCTAssertEqual(all?.count, 3)
    }

    func testNotIndexedCountsMeetingsSearchWouldSilentlySkip() {
        let meetings = [meeting("with"), meeting("without", summary: false)]

        let notIndexed = LibrarySidebar.sections(for: meetings)
            .flatMap(\.items)
            .first { $0.filter == .notIndexed }

        XCTAssertEqual(
            notIndexed?.count, 1,
            "Search skips meetings with no summary, so a confident 'not found' can be a lie; the count must be visible")
    }

    func testUnanchoredCountsMeetingsWithClaimsLackingEvidence() {
        let meetings = [meeting("clean"), meeting("suspect", unanchored: 2)]

        let unanchored = LibrarySidebar.sections(for: meetings)
            .flatMap(\.items)
            .first { $0.filter == .unanchored }

        XCTAssertEqual(unanchored?.count, 1)
    }

    func testNoPersonIsListedAsAFilterWhileNoFilterByVoiceExists() {
        let sections = LibrarySidebar.sections(for: [])

        XCTAssertEqual(sections.map(\.id), ["library"], "the Personnes section held one selectable row that did nothing; naming a voice lives in the inspector")
        XCTAssertTrue(
            sections.flatMap(\.items).compactMap(\.speakerName).isEmpty,
            "a row named after a person that selects every meeting is a filter that does nothing: LibraryFilter.speaker returns the whole list")
        XCTAssertEqual(
            LibraryFilter.speaker("Sam").apply(to: [meeting("a"), meeting("b")]).count, 2,
            "this is why the rows are hidden: the day the filter really narrows, list them again and delete this assertion")
    }

    func testTheSidebarTakesOnlyTheMeetingsSoNothingReadsTheEnrolmentStoreOnEveryRedraw() throws {
        XCTAssertFalse(try SourceGuard.text("LibraryWindow.swift").contains("enrolledSpeakers"))
        XCTAssertFalse(try SourceGuard.text("LibrarySidebar.swift").contains("enrolledSpeakers"))
    }

    func testNoSidebarRowIsSelectableWithoutDoingAnything() {
        let titles = LibrarySidebar.sections(for: []).flatMap(\.items).map(\.title)

        XCTAssertFalse(titles.contains("Enrôler…"), "a selectable row that returns the whole list is a button wired to nothing")
    }

    func testTheFourLibraryFiltersKeepTheirOrder() {
        let items = LibrarySidebar.sections(for: [])[0].items

        XCTAssertEqual(items.map(\.filter), [.all, .withActions, .unanchored, .notIndexed])
        XCTAssertEqual(items.map(\.title), ["Toutes les réunions", "Avec actions", "Non ancrées", "Non indexées"])
    }

    func testFilteringByNotIndexedReturnsOnlyThoseMeetings() {
        let meetings = [meeting("with"), meeting("without", summary: false)]

        let shown = LibraryFilter.notIndexed.apply(to: meetings)

        XCTAssertEqual(shown.count, 1)
        XCTAssertEqual(shown.first?.directory.lastPathComponent, "without")
    }

    func testFilteringByWithActionsUsesTheActionCount() {
        let meetings = [meeting("none"), meeting("five", actions: 5)]

        let shown = LibraryFilter.withActions.apply(to: meetings)

        XCTAssertEqual(shown.map(\.directory.lastPathComponent), ["five"])
    }

    func testBadgeForSpeakerItemIsNil() {
        let speakerItem = LibrarySidebarItem(
            id: "speaker-Sam", title: "Sam", filter: .speaker("Sam"), count: nil, hasUnknowns: false, children: [])

        let badge = BadgeText.badgeText(for: speakerItem)

        XCTAssertNil(badge, "Speaker items have no count and must show no badge")
    }

    func testBadgeForZeroCountShowsZero() {
        let sections = LibrarySidebar.sections(for: [])
        let allItem = sections.flatMap(\.items).first { $0.filter == .all }!

        let badge = BadgeText.badgeText(for: allItem)

        XCTAssertEqual(badge, "0", "A real zero count renders as '0'")
    }

    func testBadgeForPositiveCountShowsNumber() {
        let meetings = [meeting("one"), meeting("two"), meeting("three")]
        let sections = LibrarySidebar.sections(for: meetings)
        let allItem = sections.flatMap(\.items).first { $0.filter == .all }!

        let badge = BadgeText.badgeText(for: allItem)

        XCTAssertEqual(badge, "3")
    }

    func testAnUncheckedMeetingIsNotFilteredInAsIfItHadActions() {
        let unchecked = meeting("never-summarised", summary: false, actions: nil, unanchored: nil)
        let real = meeting("has-one", actions: 1, unanchored: 1)

        XCTAssertEqual(
            LibraryFilter.withActions.apply(to: [unchecked, real]).map(\.displayTitle),
            [real.displayTitle],
            "actionItemCount is Int? so that a meeting nobody indexed reads as UNKNOWN; letting nil "
                + "into 'has actions' would assert a count that was never computed")
        XCTAssertEqual(
            LibraryFilter.unanchored.apply(to: [unchecked, real]).map(\.displayTitle),
            [real.displayTitle],
            "same for unanchored claims: nil means anchoring never ran, which is not the same as "
                + "'this meeting has unverified claims'")
    }

    func testAZeroCountIsFilteredOutJustLikeNilButMeansSomethingDifferent() {
        let checkedAndClean = meeting("checked-none-found", actions: 0, unanchored: 0)
        let unchecked = meeting("never-summarised", summary: false, actions: nil, unanchored: nil)

        XCTAssertTrue(LibraryFilter.withActions.apply(to: [checkedAndClean, unchecked]).isEmpty)
        let checkedItem = LibrarySidebarItem(
            id: "checked", title: "Actions", filter: .withActions, count: 0, hasUnknowns: false, children: [])
        let uncheckedItem = LibrarySidebarItem(
            id: "unchecked", title: "Actions", filter: .withActions, count: nil, hasUnknowns: false, children: [])

        XCTAssertEqual(
            BadgeText.badgeText(for: checkedItem), "0",
            "a checked meeting with no action items renders 0")
        XCTAssertNil(
            BadgeText.badgeText(for: uncheckedItem),
            "an unchecked meeting renders NO badge, because 0 would claim a count nobody computed")
    }
}
