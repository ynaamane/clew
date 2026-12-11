import XCTest
@testable import OwnscribeMenuBar

final class VoiceWiringTests: XCTestCase {
    func testTheInspectorListsTheVoicesThroughTheRowModelAndNamesThemThroughAppState() throws {
        let text = try SourceGuard.text("MeetingInspector.swift")

        XCTAssertTrue(text.contains("VoiceRow.rows(speakers: transcript.speakers, identities: voiceIdentities)"))
        XCTAssertTrue(text.contains(".sheet(item: $naming)"))
        XCTAssertTrue(
            text.contains("appState?.nameVoice(directory: meeting.directory, label: request.row.speaker, name: name)"),
            "a sheet whose confirm closure does not reach AppState.nameVoice names nothing")
        XCTAssertTrue(text.contains("MeetingVoiceIdentities.load(from: meeting.directory)"))
        XCTAssertTrue(text.contains("voiceNotes = MeetingVoiceNotes.load(from: meeting.directory)"))
    }

    func testTheNameButtonIsOnlyOfferedForAVoiceThatCanBeNamed() throws {
        let text = try SourceGuard.text("MeetingInspector.swift")

        XCTAssertTrue(text.contains("if row.canName {"))
        XCTAssertTrue(text.contains(".disabled(appState?.canRetranscribe == false)"), "naming runs the pipeline, so it follows the same busy rule as Retranscrire")
    }

    func testTheSheetOnlyConfirmsAValidatedName() throws {
        let text = try SourceGuard.text("VoiceNamingSheet.swift")

        XCTAssertTrue(text.contains("guard let validName else { return }"))
        XCTAssertTrue(text.contains(".disabled(validName == nil)"))
        XCTAssertTrue(text.contains("onConfirm(validName)"), "the cleaned name is what is sent, not the raw field")
    }

    func testTheSettingsSwitchWritesTheConfigAndTheStatusLookAtTheRealModelFolder() throws {
        let text = try SourceGuard.text("SettingsView.swift")

        XCTAssertTrue(text.contains("OwnscribeConfigWriter.writeDiarizationEnabled("))
        XCTAssertTrue(text.contains("OwnscribeConfigReader.parseDiarizationEnabled(") || text.contains("OwnscribeConfigWriter.readDiarizationEnabled("))
        XCTAssertTrue(text.contains("VoiceModelLocator.isInstalled()"))
        XCTAssertTrue(text.contains("VoiceRecognitionSettings.statusText("))
    }

    func testNamingAVoiceFollowsTheSameBusyRuleAsRetranscribeAndNamesOnlyAVoiceThatCanBeNamed() throws {
        let text = try SourceGuard.text("AppState.swift")
        let body = try SourceGuard.block(after: "public func nameVoice(directory: URL, label: String, name: String) async", in: text)

        XCTAssertTrue(body.contains("guard Self.canRetranscribe(during: phase)"), "naming runs the pipeline: starting it during a recording or a transcription would corrupt that run")
        XCTAssertTrue(body.contains("SpeakerKind.classify(label).isNameable"))
        XCTAssertTrue(body.contains("VoiceNaming.validate(name)"))
        XCTAssertTrue(body.contains("VoiceNaming.arguments(directory: directory, label: label, name: cleaned)"), "the cleaned name is what is sent")
    }

    func testNoSidebarSourceKeepsTheRetiredEnrollRow() throws {
        XCTAssertFalse(try SourceGuard.text("LibrarySidebar.swift").contains("enroll"))
    }
}
