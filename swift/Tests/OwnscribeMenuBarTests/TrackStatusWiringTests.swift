import AVFoundation
import XCTest
@testable import OwnscribeMenuBar

final class TrackStatusWiringTests: XCTestCase {
    private func writeWav(at url: URL, seconds: Double, tone: Bool) throws {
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

    private func meetingDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("wire-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    func testSilentAndSpeechTracksRenderDifferently() throws {
        let silentDir = try meetingDirectory()
        let speechDir = try meetingDirectory()
        try writeWav(at: silentDir.appendingPathComponent("recording.wav"), seconds: 2, tone: false)
        try writeWav(at: speechDir.appendingPathComponent("recording.wav"), seconds: 2, tone: true)

        let silent = try XCTUnwrap(AudioTrackRow.rows(from: AudioTracksPresence.checkTracks(in: silentDir)).first { $0.title == "Mixage" })
        let speech = try XCTUnwrap(AudioTrackRow.rows(from: AudioTracksPresence.checkTracks(in: speechDir)).first { $0.title == "Mixage" })

        XCTAssertNotEqual(silent.symbolName, speech.symbolName, "a silent capture must not render like one with speech")
        XCTAssertEqual(silent.symbolName, "exclamationmark.triangle", "silence must not carry a checkmark")
        XCTAssertEqual(speech.symbolName, "checkmark.circle", "a real capture must carry a checkmark")
    }

    func testAbsentTrackRendersDash() throws {
        let tmp = try meetingDirectory()

        let row = try XCTUnwrap(AudioTrackRow.rows(from: AudioTracksPresence.checkTracks(in: tmp)).first)

        XCTAssertEqual(row.durationText, "—", "an absent track must render as a dash, never a checkmark")
        XCTAssertNotEqual(row.symbolName, "checkmark.circle")
    }
}
