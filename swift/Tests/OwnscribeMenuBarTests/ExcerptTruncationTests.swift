import XCTest
@testable import OwnscribeMenuBar

final class ExcerptTruncationTests: XCTestCase {
    func testTextThatFitsIsReturnedUntouched() {
        XCTAssertEqual(ExcerptTruncation.wordBoundary("Merci.", max: 90), "Merci.")
        XCTAssertEqual(ExcerptTruncation.wordBoundary("exactly ten", max: 11), "exactly ten")
        XCTAssertEqual(ExcerptTruncation.wordBoundary("", max: 10), "")
    }

    func testACutInsideAWordBacksUpToTheLastWholeWord() {
        let cut = ExcerptTruncation.wordBoundary("Alors pour la revue du plan de bascule", max: 33)

        XCTAssertEqual(cut, "Alors pour la revue du plan de…", "\"bascule\" would have been cut to \"basc\"; the partial word is dropped")
    }

    func testACutRightAfterAWholeWordKeepsIt() {
        let cut = ExcerptTruncation.wordBoundary("Alors pour la revue du plan de bascule", max: 30)

        XCTAssertEqual(cut, "Alors pour la revue du plan de…")
    }

    func testTrailingPunctuationIsStrippedSoTheEllipsisIsNotStackedOnIt() {
        XCTAssertEqual(ExcerptTruncation.wordBoundary("Bonjour à tous, merci d’être là", max: 15), "Bonjour à tous…")
        XCTAssertEqual(ExcerptTruncation.wordBoundary("Voici : la liste complète", max: 7), "Voici…")
        XCTAssertEqual(ExcerptTruncation.wordBoundary("Un point; puis un autre", max: 9), "Un point…")
    }

    func testTheEllipsisIsGluedToTheLastWordWithNoSpaceBeforeIt() {
        let cut = ExcerptTruncation.wordBoundary("Test micro, un, deux, un deux. Vous m’entendez bien ?", max: 25)

        XCTAssertTrue(cut.hasSuffix("…"))
        XCTAssertFalse(cut.contains(" …"), "a space before the ellipsis is the \", …\" the design review flagged: \(cut)")
        XCTAssertFalse(cut.contains(",…"), "a comma left before the ellipsis: \(cut)")
    }

    func testAWordLongerThanTheBudgetIsCutHardRatherThanVanishing() {
        XCTAssertEqual(ExcerptTruncation.wordBoundary("Supercalifragilisticexpialidocious", max: 10), "Supercalif…")
    }

    func testTheContentNeverExceedsTheBudget() {
        let text = "Je reprends depuis le début, parce que la dernière fois on a perdu du temps sur le périmètre."
        for budget in 1...text.count {
            let cut = ExcerptTruncation.wordBoundary(text, max: budget)
            XCTAssertLessThanOrEqual(cut.count, budget + 1, "budget \(budget) gave \(cut.count) characters: \(cut)")
        }
    }

    func testAnAbsurdBudgetDoesNotTrap() {
        XCTAssertEqual(ExcerptTruncation.wordBoundary("abc", max: 0), "…")
        XCTAssertEqual(ExcerptTruncation.wordBoundary("abc", max: -4), "…")
    }

    func testTheRowTitleUsesIt() throws {
        let source = try SourceGuard.text("MeetingRowTitle.swift")

        XCTAssertTrue(source.contains("ExcerptTruncation.wordBoundary("), "the row title is the excerpt: it must cut on a word, not at a character")
        XCTAssertFalse(source.contains("prefix(maxLength)"), "the character cut that produced \"…\" mid-word is gone")
    }
}
