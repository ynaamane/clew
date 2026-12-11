import XCTest
@testable import OwnscribeMenuBar

final class SettingsFrenchTests: XCTestCase {
    func testAnInvalidTimeoutIsExplainedInFrenchWithATypographicApostrophe() {
        let text = SettingsAudioForm.ValidationError.timeoutNotANonNegativeWholeNumberOfSeconds.description

        XCTAssertTrue(text.contains("secondes"), text)
        XCTAssertTrue(text.contains("0 désactive"), "the explanation must keep the one value that is not a duration: \(text)")
        XCTAssertFalse(text.contains("Enter"), text)
        XCTAssertFalse(text.contains("'"), text)
    }

    func testASaveThatFailsOnDiskIsReportedInFrenchNotAsARawErrorDump() {
        let diskError = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError, userInfo: nil)

        let text = FailureWording.message(for: diskError, context: .settingsSave)

        XCTAssertTrue(text.hasPrefix("Le réglage n’a pas pu être enregistré."), text)
        XCTAssertFalse(text.contains("Error Domain"), "String(describing:) of an NSError is a debug dump, not a message: \(text)")
        XCTAssertTrue(text.contains("Détail technique"), text)
    }

    func testAValidationErrorIsShownAsItsOwnSentenceWithoutTheTechnicalWrapper() {
        let error = SettingsAudioForm.ValidationError.timeoutNotANonNegativeWholeNumberOfSeconds

        let text = FailureWording.message(for: error, context: .settingsSave)

        XCTAssertEqual(text, error.description)
    }

    func testTheSettingsViewNeverPrintsAnErrorWithStringDescribing() throws {
        let source = try SourceGuard.text("SettingsView.swift")

        XCTAssertFalse(
            source.contains("String(describing: error)"),
            "an error shown to the user goes through FailureWording; String(describing:) prints the Swift type and an English description")
        XCTAssertTrue(source.contains("FailureWording.message(for: error, context: .settingsSave)"))
    }

    func testTheSettingsViewNamesNoRetiredCloudEngine() throws {
        let source = try SourceGuard.text("SettingsView.swift").lowercased()

        XCTAssertFalse(source.contains("secure" + "gpt"))
        XCTAssertFalse(source.contains("saved to keychain"), "the interface calls it « le trousseau »")
    }

    func testTheRecordingSectionReadsInFrench() throws {
        let source = try SourceGuard.text("SettingsView.swift")

        for expected in [
            "Section(\"Enregistrement\")", "Capturer mon micro", "Arrêt automatique après un silence", "secondes",
            "0 désactive l’arrêt automatique.", "Appliquer",
        ] {
            XCTAssertTrue(source.contains(expected), "the Settings window lost its French wording for \(expected)")
        }
    }
}
