import XCTest
@testable import OwnscribeMenuBar

final class DiarizationConfigTests: XCTestCase {
    private let sample = """
    [audio]
    mic = true

    [diarization]
    enabled = false   # keep the model off
    hf_token = "hf_secret_value"
    min_speakers = 0

    [speakers]
    known = []
    """

    func testEnablingFlipsOnlyThatKeyAndKeepsItsComment() {
        let updated = OwnscribeConfigWriter.applyingDiarizationEnabled(true, to: sample)

        XCTAssertTrue(updated.contains("enabled = true   # keep the model off"))
        XCTAssertEqual(
            updated.replacingOccurrences(of: "enabled = true", with: "enabled = false"), sample,
            "nothing but the one value may change, the token line included")
    }

    func testAMissingSectionIsAppended() {
        let updated = OwnscribeConfigWriter.applyingDiarizationEnabled(true, to: "[audio]\nmic = true\n")

        XCTAssertTrue(updated.contains("[diarization]\nenabled = true"))
        XCTAssertTrue(updated.hasPrefix("[audio]\nmic = true"))
    }

    func testTheValueIsReadBackAndDefaultsToOffWhenAbsent() {
        XCTAssertFalse(OwnscribeConfigReader.parseDiarizationEnabled(fromTOML: sample))
        XCTAssertTrue(OwnscribeConfigReader.parseDiarizationEnabled(
            fromTOML: OwnscribeConfigWriter.applyingDiarizationEnabled(true, to: sample)))
        XCTAssertFalse(OwnscribeConfigReader.parseDiarizationEnabled(fromTOML: nil))
        XCTAssertFalse(OwnscribeConfigReader.parseDiarizationEnabled(fromTOML: "[audio]\nenabled = true\n"),
                       "an enabled key in another section is not the diarization switch")
    }

    func testTheFileRoundTripKeepsOwnerOnlyPermissions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = dir.appendingPathComponent("config.toml")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(sample.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: UInt16(0o600))], ofItemAtPath: url.path)

        try OwnscribeConfigWriter.writeDiarizationEnabled(true, to: url)

        XCTAssertTrue(OwnscribeConfigWriter.readDiarizationEnabled(from: url))
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(mode?.uint16Value, 0o600)
    }
}

final class VoiceModelLocatorTests: XCTestCase {
    private func hub() throws -> URL {
        let hub = FileManager.default.temporaryDirectory.appendingPathComponent("hub-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: hub, withIntermediateDirectories: true)
        return hub
    }

    private func install(in hub: URL, revision: String = "abc", segmentation: Bool = true, embedding: Bool = true, config: Bool = true) throws {
        let snapshot = hub.appendingPathComponent("models--pyannote--speaker-diarization-community-1/snapshots/\(revision)")
        try FileManager.default.createDirectory(at: snapshot, withIntermediateDirectories: true)
        if config { try Data("version: 4".utf8).write(to: snapshot.appendingPathComponent("config.yaml")) }
        if segmentation { try FileManager.default.createDirectory(at: snapshot.appendingPathComponent("segmentation"), withIntermediateDirectories: true) }
        if embedding { try FileManager.default.createDirectory(at: snapshot.appendingPathComponent("embedding"), withIntermediateDirectories: true) }
    }

    func testACompleteSnapshotIsInstalled() throws {
        let hub = try hub()
        defer { try? FileManager.default.removeItem(at: hub) }
        try install(in: hub)

        XCTAssertTrue(VoiceModelLocator.isInstalled(hubCache: hub))
    }

    func testAnEmptyCacheIsNotInstalled() throws {
        let hub = try hub()
        defer { try? FileManager.default.removeItem(at: hub) }

        XCTAssertFalse(VoiceModelLocator.isInstalled(hubCache: hub))
    }

    func testAHalfDownloadedSnapshotIsNotInstalled() throws {
        for (segmentation, embedding, config) in [(false, true, true), (true, false, true), (true, true, false)] {
            let hub = try hub()
            defer { try? FileManager.default.removeItem(at: hub) }
            try install(in: hub, segmentation: segmentation, embedding: embedding, config: config)

            XCTAssertFalse(
                VoiceModelLocator.isInstalled(hubCache: hub),
                "segmentation=\(segmentation) embedding=\(embedding) config=\(config)")
        }
    }

    func testTheCacheFolderFollowsTheHubVariablesThenTheDefault() {
        XCTAssertEqual(
            VoiceModelLocator.hubCache(environment: ["HF_HUB_CACHE": "/x/cache", "HF_HOME": "/y"], homeDir: URL(fileURLWithPath: "/h")).path,
            "/x/cache")
        XCTAssertEqual(
            VoiceModelLocator.hubCache(environment: ["HF_HOME": "/y"], homeDir: URL(fileURLWithPath: "/h")).path, "/y/hub")
        XCTAssertEqual(
            VoiceModelLocator.hubCache(environment: [:], homeDir: URL(fileURLWithPath: "/h")).path, "/h/.cache/huggingface/hub")
    }
}

final class VoiceRecognitionStatusTextTests: XCTestCase {
    func testEveryStateSaysSomethingDifferentAndTheMissingModelNamesTheCommand() {
        let off = VoiceRecognitionSettings.statusText(enabled: false, hasToken: true, modelInstalled: true)
        let noToken = VoiceRecognitionSettings.statusText(enabled: true, hasToken: false, modelInstalled: true)
        let noModel = VoiceRecognitionSettings.statusText(enabled: true, hasToken: true, modelInstalled: false)
        let ready = VoiceRecognitionSettings.statusText(enabled: true, hasToken: true, modelInstalled: true)

        XCTAssertEqual(Set([off, noToken, noModel, ready]).count, 4)
        XCTAssertTrue(noModel.contains("scripts/setup-voice-models.sh"))
        XCTAssertTrue(noToken.contains("jeton"))
    }

    func testTokenIsCheckedBeforeTheModelBecauseTheDownloadNeedsIt() {
        XCTAssertEqual(
            VoiceRecognitionSettings.statusText(enabled: true, hasToken: false, modelInstalled: false),
            VoiceRecognitionSettings.statusText(enabled: true, hasToken: false, modelInstalled: true))
    }
}
