import XCTest
@testable import OwnscribeCapture
@testable import OwnscribeMenuBar

private struct StartRefused: Error {}

private final class ScriptedSystemCapture: SystemAudioCapturing {
    var silenceTimeout: TimeInterval = 0
    var onSilenceTimeout: (() -> Void)?
    var micCapture: MicCapture?
    var startHostTime: UInt64 = 0
    var startError: Error?
    var startDelay: UInt64 = 0
    private(set) var startCalls = 0
    private(set) var stopCalls = 0

    func start() async throws {
        startCalls += 1
        if startDelay > 0 { try await Task.sleep(nanoseconds: startDelay) }
        if let startError { throw startError }
    }

    func stop() { stopCalls += 1 }
}

@MainActor
final class RecordingStartFailureTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("start-failure-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private var outputPath: String { directory.appendingPathComponent("recording.wav").path }

    private func makeController(
        system: ScriptedSystemCapture,
        mic: HardwareFreeMic?,
        micStart: @escaping (MicCapture, String, String?) throws -> Void = { _, path, _ in
            FileManager.default.createFile(atPath: path, contents: Data())
        }
    ) -> RecordingController {
        let controller = RecordingController()
        controller.enableMic = mic != nil
        controller.makeSystemCapture = { path in
            FileManager.default.createFile(atPath: path, contents: Data())
            return system
        }
        controller.makeMicCapture = { mic }
        controller.startMicCapture = micStart
        return controller
    }

    func testAFailedSystemStartStopsTheMicThatHadAlreadyStarted() async {
        let system = ScriptedSystemCapture()
        system.startError = StartRefused()
        let mic = HardwareFreeMic()
        let controller = makeController(system: system, mic: mic)

        do {
            try await controller.start(outputPath: outputPath)
            XCTFail("the system capture refused to start; start() must throw")
        } catch is StartRefused {
        } catch {
            XCTFail("unexpected error \(error)")
        }

        XCTAssertEqual(
            mic.stopCalls, 1,
            "The mic was started before the system capture, then orphaned with state back at .idle: the input device stayed claimed and nothing could ever stop it")
        XCTAssertEqual(controller.state, .idle)
        XCTAssertFalse(controller.setLocalMicMute(true), "the controller must not keep a reference to the abandoned mic")
    }

    func testAFailedSystemStartTearsTheSystemCaptureDownToo() async {
        let system = ScriptedSystemCapture()
        system.startError = StartRefused()
        let controller = makeController(system: system, mic: HardwareFreeMic())

        _ = try? await controller.start(outputPath: outputPath)

        XCTAssertEqual(
            system.stopCalls, 1,
            "A start that threw after creating the tap and aggregate device leaks both unless stop() runs on the failed capture")
        XCTAssertNil(system.micCapture, "the failed capture must not keep the mic alive through its own reference")
    }

    func testAFailedStartDeletesItsTemporaryTracksSoTheFolderIsNotLockedAsALiveCapture() async {
        let system = ScriptedSystemCapture()
        system.startError = StartRefused()
        let controller = makeController(system: system, mic: HardwareFreeMic())
        let temp = RecordingTempPaths(outputPath: outputPath, micEnabled: true)

        _ = try? await controller.start(outputPath: outputPath)

        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.micPath), "an orphan .mic.tmp.wav is what MeetingTrash reads as a capture in progress")
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.systemPath))
    }

    func testAFailedStartWithoutMicDeletesThePartialRecordingItWasWriting() async {
        let system = ScriptedSystemCapture()
        system.startError = StartRefused()
        let controller = makeController(system: system, mic: nil)

        _ = try? await controller.start(outputPath: outputPath)

        XCTAssertFalse(
            FileManager.default.fileExists(atPath: outputPath),
            "With the mic off the system capture writes straight to recording.wav: a failed start left a 0-frame file the Library offers to transcribe")
    }

    func testAMicThatFailsToStartIsStoppedAndNoSystemCaptureIsStarted() async {
        let system = ScriptedSystemCapture()
        let mic = HardwareFreeMic()
        let controller = makeController(system: system, mic: mic) { _, _, _ in throw StartRefused() }

        do {
            try await controller.start(outputPath: outputPath)
            XCTFail("the mic refused to start; start() must throw")
        } catch is StartRefused {
        } catch {
            XCTFail("unexpected error \(error)")
        }

        XCTAssertEqual(mic.stopCalls, 1, "a mic that threw midway may already hold a tap and an open file")
        XCTAssertEqual(system.startCalls, 0)
        XCTAssertEqual(controller.state, .idle)
    }

    func testTheControllerCanStartAgainAfterAFailedStart() async throws {
        let failing = ScriptedSystemCapture()
        failing.startError = StartRefused()
        let controller = makeController(system: failing, mic: HardwareFreeMic())
        _ = try? await controller.start(outputPath: outputPath)
        let working = ScriptedSystemCapture()
        controller.makeSystemCapture = { _ in working }

        try await controller.start(outputPath: outputPath)

        XCTAssertTrue(controller.isRecording)
        XCTAssertEqual(working.startCalls, 1)
    }

    func testTwoStartsAtOnceCreateOneCaptureAndTheSecondIsRefused() async {
        var created = 0
        let system = ScriptedSystemCapture()
        system.startDelay = 200_000_000
        let controller = RecordingController()
        controller.enableMic = false
        controller.makeSystemCapture = { _ in
            created += 1
            return system
        }
        let path = outputPath

        async let first = attemptStart(controller, path)
        async let second = attemptStart(controller, path)
        let outcomes = await [first, second]

        XCTAssertEqual(created, 1, "A second activation while the first is still starting built a second tap, and one of them was orphaned recording forever")
        XCTAssertEqual(outcomes.filter { $0 == nil }.count, 1)
        XCTAssertEqual(outcomes.compactMap { $0 as? RecordingController.RecordingError }, [.alreadyRecording])
        XCTAssertTrue(controller.isRecording)
    }

    func testAFailedStartReleasesTheStartingGuard() async throws {
        let system = ScriptedSystemCapture()
        system.startError = StartRefused()
        let controller = makeController(system: system, mic: nil)
        _ = try? await controller.start(outputPath: outputPath)

        system.startError = nil
        try await controller.start(outputPath: outputPath)

        XCTAssertTrue(controller.isRecording, "a guard that survives a failed start would brick the record button until relaunch")
    }

    private func attemptStart(_ controller: RecordingController, _ path: String) async -> Error? {
        do {
            try await controller.start(outputPath: path)
            return nil
        } catch {
            return error
        }
    }
}

final class MicCaptureLazyEngineGuardTests: XCTestCase {
    func testTheMicrophoneEngineIsOnlyCreatedWhenARecordingActuallyStarts() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/OwnscribeCapture/MicCapture.swift"),
            encoding: .utf8)

        XCTAssertFalse(
            source.contains("private let engine = AVAudioEngine()"),
            "A stored engine claims the input device when the object is merely constructed: three suites hijacked the mic that way (7920 PauseIO/ResumeIO cycles, AirPods forced to 24 kHz). Every hardware-free test builds a MicCapture subclass and relies on construction touching nothing")
        XCTAssertTrue(source.contains("private var createdEngine: AVAudioEngine?"))
        XCTAssertTrue(source.contains("if let createdEngine {"), "stop() on a mic that never started must not create an engine just to tear it down")
    }

    func testStopQuiescesTheTapBeforeItReleasesTheFileTheTapWritesTo() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/OwnscribeCapture/MicCapture.swift"),
            encoding: .utf8)
        let afterStop = try XCTUnwrap(source.components(separatedBy: "public func stop() {").dropFirst().first)
        let stopBody = try XCTUnwrap(afterStop.components(separatedBy: "public enum MicError").first)

        let removeTap = try XCTUnwrap(stopBody.range(of: ".inputNode.removeTap(onBus: 0)"))
        let engineStop = try XCTUnwrap(stopBody.range(of: ".stop()"))
        let releaseFile = try XCTUnwrap(stopBody.range(of: "audioFile = nil"))

        XCTAssertLessThan(
            removeTap.lowerBound, releaseFile.lowerBound,
            "The tap block writes to audioFile on the audio thread: removing the tap is what quiesces it. Releasing the file first races the last buffer against its own deallocation")
        XCTAssertLessThan(engineStop.lowerBound, releaseFile.lowerBound)
    }
}
