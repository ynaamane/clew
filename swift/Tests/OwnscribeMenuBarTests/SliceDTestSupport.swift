import AVFoundation
import Foundation
@testable import OwnscribeCapture
@testable import OwnscribeMenuBar

final class ScriptedMuteDevice: AudioMuteDevice {
    var bluetooth = false
    var refuseSet = false
    private(set) var hardwareMuted = false

    func isBluetooth() -> Bool { bluetooth }

    func setInputMute(_ muted: Bool) -> Bool {
        if refuseSet { return false }
        hardwareMuted = muted
        return true
    }

    func readInputMute() -> Bool? { hardwareMuted }

    func nominalSampleRate() -> Double? { 16000 }
}

@MainActor
final class InertTerminationSource: TerminationSignalSource {
    func setHandler(_ handler: @escaping () -> Void) {}
    func begin() {}
}

struct InstantPipelineRunner: PipelineRunning {
    func run(arguments: [String], onEvent: @escaping @Sendable (ProgressEvent) -> Void) async throws {}
    func cancel() {}
}

final class InstantFakeCapture: SystemAudioCapturing {
    var silenceTimeout: TimeInterval = 0
    var onSilenceTimeout: (() -> Void)?
    var micCapture: MicCapture?
    var startHostTime: UInt64 = 0

    func start() async throws {}
    func stop() {}
}

@MainActor
final class FakeRecordingClock: RecordingClockTicking {
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private var onTick: (@MainActor (Date) -> Void)?

    var isRunning: Bool { onTick != nil }

    func start(onTick: @escaping @MainActor (Date) -> Void) {
        startCount += 1
        self.onTick = onTick
    }

    func stop() {
        stopCount += 1
        onTick = nil
    }

    func fire(at date: Date) {
        onTick?(date)
    }
}

@MainActor
enum SliceDTestState {
    static func make(
        muteDevice: AudioMuteDevice = ScriptedMuteDevice(),
        clock: (any RecordingClockTicking)? = nil
    ) -> AppState {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("slice-d-\(UUID().uuidString)")
        let state = AppState(
            homeDir: home,
            muteDevice: muteDevice,
            terminationSignals: TerminationSignalHandlers(
                makeSource: { _ in InertTerminationSource() },
                ignoreDefaultDisposition: { _ in },
                onTerminate: {}),
            clock: clock)
        state.isMicCaptureEnabled = false
        state.micCaptureFactory = { nil }
        state.systemCaptureFactory = { _ in InstantFakeCapture() }
        state.pipelineRunnerFactory = { InstantPipelineRunner() }
        return state
    }
}

enum RenderWav {
    static func write(at url: URL, seconds: Double, tone: Bool) throws {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        let frames = AVAudioFrameCount(seconds * 16000)
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        if tone {
            for frame in 0..<Int(frames) { buffer.floatChannelData![0][frame] = sin(2 * .pi * 440 * Float(frame) / 16000) * 0.5 }
        }
        try file.write(from: buffer)
    }
}
