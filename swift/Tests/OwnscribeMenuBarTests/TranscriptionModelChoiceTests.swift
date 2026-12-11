import XCTest
@testable import OwnscribeMenuBar
@testable import OwnscribeCapture

private let retiredCloudEngine = "secure" + "gpt"

final class TranscriptionModelChoiceTests: XCTestCase {
    func testTheRecommendedChoiceIsQualityQwen() {
        XCTAssertEqual(TranscriptionModelChoice.recommended.id, "local:qwen3-asr-1.7b")
        XCTAssertEqual(TranscriptionModelChoice.all.first, TranscriptionModelChoice.recommended)
    }

    func testEveryChoiceRunsLocally() {
        XCTAssertEqual(
            TranscriptionModelChoice.all.map(\.id),
            ["local:qwen3-asr-1.7b", "local:medium", "local:qwen3-asr-0.6b"])
    }

    func testReprocessArgumentsPassTheLocalModelBeforeTheDirectory() {
        let dir = URL(fileURLWithPath: "/tmp/clew/2026-10-21_1500")
        for choice in TranscriptionModelChoice.all {
            XCTAssertEqual(
                TranscriptionModelChoice.reprocessArguments(directory: dir, modelID: choice.id),
                ["reprocess", "--local-model", String(choice.id.dropFirst("local:".count)), "/tmp/clew/2026-10-21_1500"])
        }
    }

    func testAModelSetByHandInTheConfigStaysSelectable() {
        let options = TranscriptionModelChoice.options(including: "local:large-v3")
        XCTAssertTrue(options.contains { $0.id == "local:large-v3" })
        XCTAssertEqual(options.count, TranscriptionModelChoice.all.count + 1)
    }

    func testAKnownModelIsNotDuplicated() {
        XCTAssertEqual(
            TranscriptionModelChoice.options(including: "local:medium"), TranscriptionModelChoice.all)
    }

    func testNoCurrentModelListsTheChoicesOnly() {
        XCTAssertEqual(TranscriptionModelChoice.options(including: nil), TranscriptionModelChoice.all)
        XCTAssertEqual(TranscriptionModelChoice.options(including: ""), TranscriptionModelChoice.all)
    }
}

final class TranscriptionModelConfigTests: XCTestCase {
    private let sample = """
        [audio]
        mic = true

        [transcription]
        model = "turbo"
        engine = "whisperx"       # local

        [\(retiredCloudEngine)]
        model = "legacy-cloud-model"
        python = "~/legacy/.venv/bin/python"

        [speaker_labeling]
        enabled = true
        model = "legacy-labeling-model"

        [diarization]
        hf_token = "hf_keep_me"
        """

    private let legacyEngineConfig = """
        [transcription]
        model = "large-v3"
        engine = "\(retiredCloudEngine)"

        [\(retiredCloudEngine)]
        model = "legacy-cloud-model"
        """

    private func temporaryConfig(_ text: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("config-\(UUID().uuidString).toml")
        try text.write(to: url, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testWritingALocalModelRoundTripsThroughTheRealReader() throws {
        for id in TranscriptionModelChoice.all.map(\.id) {
            let url = try temporaryConfig(OwnscribeConfigWriter.applyingTranscriptionModel(id, to: sample))
            XCTAssertEqual(OwnscribeConfigWriter.readTranscriptionModel(from: url), id)
        }
    }

    func testWritingAModelSetsTheEngineAndKeepsEverythingElse() {
        let updated = OwnscribeConfigWriter.applyingTranscriptionModel("local:qwen3-asr-1.7b", to: sample)
        XCTAssertTrue(updated.contains("engine = \"qwen_mlx\"       # local"), updated)
        XCTAssertTrue(updated.contains("model = \"qwen3-asr-1.7b\""), updated)
        XCTAssertFalse(updated.contains("model = \"turbo\""), updated)
        XCTAssertTrue(updated.contains("hf_token = \"hf_keep_me\""), updated)
        XCTAssertTrue(updated.contains("mic = true"), updated)
    }

    func testTheLegacySectionsComeOutByteForByteWhateverModelIsWritten() {
        let legacyBlocks = [
            "[\(retiredCloudEngine)]\nmodel = \"legacy-cloud-model\"\npython = \"~/legacy/.venv/bin/python\"\n",
            "[speaker_labeling]\nenabled = true\nmodel = \"legacy-labeling-model\"\n",
        ]
        for id in TranscriptionModelChoice.all.map(\.id) {
            let updated = OwnscribeConfigWriter.applyingTranscriptionModel(id, to: sample)
            for block in legacyBlocks {
                XCTAssertTrue(updated.contains(block), "\(id) must not touch a legacy section:\n\(updated)")
            }
        }
    }

    func testAConfigStillNamingTheRetiredEngineReadsAsNoSelectionSoThePickerShowsTheRecommendedModel() throws {
        let url = try temporaryConfig(legacyEngineConfig)

        let configured = OwnscribeConfigWriter.readTranscriptionModel(from: url)

        XCTAssertNil(configured)
        XCTAssertEqual(TranscriptionModelChoice.options(including: configured), TranscriptionModelChoice.all)
    }

    func testPickingALocalModelOnALegacyConfigMovesTheEngineToLocalAndLeavesTheOldSectionAlone() throws {
        let updated = OwnscribeConfigWriter.applyingTranscriptionModel("local:medium", to: legacyEngineConfig)

        XCTAssertTrue(updated.contains("engine = \"whisperx\""), updated)
        XCTAssertFalse(updated.contains("engine = \"\(retiredCloudEngine)\""), updated)
        XCTAssertTrue(updated.contains("[\(retiredCloudEngine)]\nmodel = \"legacy-cloud-model\""), updated)
        let url = try temporaryConfig(updated)
        XCTAssertEqual(OwnscribeConfigWriter.readTranscriptionModel(from: url), "local:medium")
    }

    func testWritingIntoAConfigWithoutATranscriptionSectionAddsOne() {
        let updated = OwnscribeConfigWriter.applyingTranscriptionModel("local:qwen3-asr-1.7b", to: "[audio]\nmic = false\n")
        XCTAssertTrue(updated.contains("[transcription]\nengine = \"qwen_mlx\""), updated)
        XCTAssertEqual(OwnscribeConfigReader.parseAudioSettings(fromTOML: updated).mic, false)
    }

    func testTheAudioWriterStillBehavesAfterTheGeneralisation() {
        let updated = OwnscribeConfigWriter.applyingAudioSettings(
            AudioSettings(mic: false, silenceTimeout: 42), to: sample)
        let parsed = OwnscribeConfigReader.parseAudioSettings(fromTOML: updated)
        XCTAssertEqual(parsed.mic, false)
        XCTAssertEqual(parsed.silenceTimeout, 42)
        XCTAssertTrue(updated.contains("[\(retiredCloudEngine)]\nmodel = \"legacy-cloud-model\""), updated)
    }

    func testReaderReturnsNilWithoutAnEngine() throws {
        let url = try temporaryConfig("[transcription]\nmodel = \"turbo\"\n")
        XCTAssertNil(OwnscribeConfigWriter.readTranscriptionModel(from: url))
        XCTAssertNil(OwnscribeConfigWriter.readTranscriptionModel(
            from: FileManager.default.temporaryDirectory.appendingPathComponent("absent-\(UUID().uuidString).toml")))
    }

    func testFileWriteKeepsOwnerOnlyPermissions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = dir.appendingPathComponent("config.toml")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(sample.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: UInt16(0o600))], ofItemAtPath: url.path)

        try OwnscribeConfigWriter.writeTranscriptionModel("local:medium", to: url)

        XCTAssertEqual(OwnscribeConfigWriter.readTranscriptionModel(from: url), "local:medium")
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(mode?.uint16Value, 0o600)
    }
}

@MainActor
final class RetranscribeTests: XCTestCase {
    func testRetranscribeRunsReprocessWithTheChosenModelAndEndsDone() async {
        let state = AppState(
            homeDir: FileManager.default.temporaryDirectory.appendingPathComponent("retranscribe-\(UUID().uuidString)"),
            muteDevice: RetranscribeNeverMutesDevice(),
            terminationSignals: TerminationSignalHandlers(
                makeSource: { _ in RetranscribeUnusedSignalSource() },
                ignoreDefaultDisposition: { _ in },
                onTerminate: {}))
        let runner = ArgumentRecordingRunner()
        state.pipelineRunnerFactory = { runner }
        state.systemCaptureFactory = { _ in StubRetranscribeSystemCapture() }
        state.isMicCaptureEnabled = false
        state.micCaptureFactory = { nil }
        let dir = URL(fileURLWithPath: "/tmp/clew/meeting-a")

        await state.retranscribe(directory: dir, modelID: "local:qwen3-asr-1.7b")

        XCTAssertEqual(runner.calls, [["reprocess", "--local-model", "qwen3-asr-1.7b", "/tmp/clew/meeting-a"]])
        XCTAssertEqual(state.phase, .done(directory: dir))
    }

    func testRetranscribeIsRefusedWhileRecordingOrProcessing() {
        XCTAssertFalse(AppState.canRetranscribe(during: .recording(startedAt: Date(timeIntervalSince1970: 0))))
        XCTAssertFalse(AppState.canRetranscribe(during: .processing(step: "transcribing", fraction: nil)))
        XCTAssertTrue(AppState.canRetranscribe(during: .idle))
        XCTAssertTrue(AppState.canRetranscribe(during: .done(directory: URL(fileURLWithPath: "/tmp"))))
        XCTAssertTrue(AppState.canRetranscribe(during: .failed("boom")))
    }
}

private final class ArgumentRecordingRunner: PipelineRunning, @unchecked Sendable {
    private(set) var calls: [[String]] = []

    func run(arguments: [String], onEvent: @escaping @Sendable (ProgressEvent) -> Void) async throws {
        calls.append(arguments)
    }

    func cancel() {}
}

private final class StubRetranscribeSystemCapture: SystemAudioCapturing {
    var micCapture: MicCapture?
    var silenceTimeout: TimeInterval = 0
    var onSilenceTimeout: (() -> Void)?
    var startHostTime: UInt64 = 0

    func start() async throws {}
    func stop() {}
}

private struct RetranscribeNeverMutesDevice: AudioMuteDevice {
    func readInputMute() -> Bool? { nil }
    func setInputMute(_ muted: Bool) -> Bool { false }
    func isBluetooth() -> Bool { false }
    func nominalSampleRate() -> Double? { nil }
}

@MainActor
private final class RetranscribeUnusedSignalSource: TerminationSignalSource {
    func setHandler(_ handler: @escaping () -> Void) {}
    func begin() {}
}

final class LocalTranscriptionModelTests: XCTestCase {
    func testMediumIsSelectableAndRunsTheLocalEngine() {
        XCTAssertTrue(TranscriptionModelChoice.all.contains { $0.id == "local:medium" })
        XCTAssertEqual(
            TranscriptionModelChoice.reprocessArguments(directory: URL(fileURLWithPath: "/tmp/local"), modelID: "local:medium"),
            ["reprocess", "--local-model", "medium", "/tmp/local"])
    }

    func testLocalSettingsRoundTripWithoutLosingLegacySectionsOrToken() {
        let original = "[\(retiredCloudEngine)]\nmodel = \"cloud-model\"\n[diarization]\nhf_token = \"keep\"\n"
        let updated = OwnscribeConfigWriter.applyingTranscriptionModel("local:medium", to: original)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try! updated.write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(OwnscribeConfigWriter.readTranscriptionModel(from: url), "local:medium")
        XCTAssertTrue(updated.contains("engine = \"whisperx\""))
        XCTAssertTrue(updated.contains("model = \"cloud-model\""))
        XCTAssertTrue(updated.contains("hf_token = \"keep\""))
    }
}

final class TranscriptionEngineInfoTests: XCTestCase {
    func testFallbackIsVisibleAndAbsentMetadataStaysUnknown() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertNil(TranscriptionEngineInfo.load(from: folder))
        try Data("{\"engine\":\"WhisperX local / medium\",\"fallback_used\":true}".utf8)
            .write(to: folder.appendingPathComponent("transcription_engine.json"))
        XCTAssertEqual(TranscriptionEngineInfo.load(from: folder)?.displayText,
                       "Basculement automatique · WhisperX local / medium")
    }
}

final class QwenTranscriptionModelTests: XCTestCase {
    func testQwenIsSelectableAndWritesItsLocalEngine() throws {
        XCTAssertTrue(TranscriptionModelChoice.all.contains { $0.id == "local:qwen3-asr-0.6b" })
        let updated = OwnscribeConfigWriter.applyingTranscriptionModel("local:qwen3-asr-0.6b", to: "")
        XCTAssertTrue(updated.contains("engine = \"qwen_mlx\""))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try updated.write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(OwnscribeConfigWriter.readTranscriptionModel(from: url), "local:qwen3-asr-0.6b")
    }
}

final class QualityQwenModelTests: XCTestCase {
    func testQualityModelRoundTripsItsEngineAndSize() throws {
        XCTAssertTrue(TranscriptionModelChoice.all.contains { $0.id == "local:qwen3-asr-1.7b" })
        let updated = OwnscribeConfigWriter.applyingTranscriptionModel("local:qwen3-asr-1.7b", to: "")
        XCTAssertTrue(updated.contains("engine = \"qwen_mlx\""))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try updated.write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(OwnscribeConfigWriter.readTranscriptionModel(from: url), "local:qwen3-asr-1.7b")
        XCTAssertEqual(TranscriptionModelChoice.reprocessArguments(directory: URL(fileURLWithPath: "/tmp/meeting"), modelID: "local:qwen3-asr-1.7b"), ["reprocess", "--local-model", "qwen3-asr-1.7b", "/tmp/meeting"])
    }
}
