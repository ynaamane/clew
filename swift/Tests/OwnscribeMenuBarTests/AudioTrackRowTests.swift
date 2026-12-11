import AVFoundation
import XCTest
@testable import OwnscribeMenuBar

final class AudioTrackRowTests: XCTestCase {
    private func track(_ name: String, present: Bool = true, duration: TimeInterval? = 4324, content: Bool = true) -> AudioTrackPresence {
        AudioTrackPresence(filename: name, isPresent: present, duration: duration, hasContent: content)
    }

    func testTheThreeFilesAreNamedSystemeMicroMixageAndKeepTheirFileNameForTheTooltip() {
        let rows = AudioTrackRow.rows(from: [track("system.wav"), track("mic.wav"), track("recording.wav")])

        XCTAssertEqual(rows.map(\.title), ["Système", "Micro", "Mixage"])
        XCTAssertEqual(rows.map(\.filename), ["system.wav", "mic.wav", "recording.wav"])
    }

    func testATrackWithSoundIsACheckmarkWithItsLengthAsMinutesAndSeconds() {
        let row = AudioTrackRow.rows(from: [track("system.wav")])[0]

        XCTAssertEqual(row.symbolName, "checkmark.circle")
        XCTAssertFalse(row.isAttention)
        XCTAssertEqual(row.durationText, "72:04")
    }

    func testAnAbsentTrackIsADashWithAWarningTriangleAndNeverAZeroOrACheckmark() {
        let row = AudioTrackRow.rows(from: [track("recording.wav", present: false, duration: nil, content: false)])[0]

        XCTAssertEqual(row.durationText, "—")
        XCTAssertEqual(row.symbolName, "exclamationmark.triangle")
        XCTAssertTrue(row.isAttention)
        XCTAssertNotEqual(row.durationText, "0:00")
    }

    func testASilentTrackDoesNotLookLikeASpeechOne() {
        let silent = AudioTrackRow.rows(from: [track("mic.wav", duration: 33, content: false)])[0]
        let speech = AudioTrackRow.rows(from: [track("mic.wav", duration: 33, content: true)])[0]

        XCTAssertNotEqual(silent.symbolName, speech.symbolName)
        XCTAssertEqual(silent.symbolName, "exclamationmark.triangle")
        XCTAssertEqual(silent.durationText, "0:33", "a silent track still has a length worth showing")
    }

    func testAnEmptyFileHasNoLength() {
        let row = AudioTrackRow.rows(from: [track("system.wav", present: true, duration: nil, content: false)])[0]

        XCTAssertEqual(row.durationText, "—")
        XCTAssertTrue(row.isAttention)
    }

    func testTheSpokenLabelsSaySilenceAbsenceAndPresenceInWords() {
        let rows = AudioTrackRow.rows(from: [
            track("system.wav"),
            track("mic.wav", duration: 33, content: false),
            track("recording.wav", present: false, duration: nil, content: false),
        ])

        XCTAssertEqual(rows[0].accessibilityLabel, "Système, audio présent, 72 minutes 4 secondes")
        XCTAssertEqual(rows[1].accessibilityLabel, "Micro, silence, 33 secondes")
        XCTAssertEqual(rows[2].accessibilityLabel, "Mixage, absent")
    }

    func testAFileNameTheTableDoesNotKnowKeepsItsOwnNameAsTitle() {
        XCTAssertEqual(AudioTrackRow.rows(from: [track("autre.wav")])[0].title, "autre.wav")
    }

    func testNoRowCarriesTheCheckAndWarningCharactersOfTheOldTextualStatus() {
        let rows = AudioTrackRow.rows(from: [track("system.wav"), track("mic.wav", content: false), track("recording.wav", present: false, duration: nil, content: false)])

        for row in rows {
            XCTAssertFalse(row.durationText.contains("✓") || row.durationText.contains("⚠"), row.durationText)
        }
    }

    func testAnImpossibleDurationNeverTrapsAndReadsAsAnUnknownLength() {
        for impossible in [Double.nan, .infinity, -.infinity, -1, 1e30] {
            let rows = AudioTrackRow.rows(from: [track("mic.wav", duration: impossible, content: false)])

            XCTAssertEqual(rows.count, 1, "duration \(impossible)")
            XCTAssertEqual(rows[0].durationText, "—", "an unreadable length is a dash, never a number invented from garbage: duration \(impossible)")
            XCTAssertEqual(rows[0].accessibilityLabel, "Micro, fichier vide", "duration \(impossible)")
        }
    }

    func testAZeroLengthIsStillAZeroLengthNotAnUnknownOne() {
        let row = AudioTrackRow.rows(from: [track("mic.wav", duration: 0, content: false)])[0]

        XCTAssertEqual(row.durationText, "0:00")
    }
}

final class AudioTrackRowFromRealFilesTests: XCTestCase {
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

    func testASilentCaptureAndASpokenOneRenderDifferentlyThroughTheRealScan() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tracks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        try writeWav(at: directory.appendingPathComponent("system.wav"), seconds: 2, tone: true)
        try writeWav(at: directory.appendingPathComponent("mic.wav"), seconds: 2, tone: false)

        let rows = AudioTrackRow.rows(from: AudioTracksPresence.checkTracks(in: directory))
        let byTitle = Dictionary(uniqueKeysWithValues: rows.map { ($0.title, $0) })

        XCTAssertEqual(byTitle["Système"]?.symbolName, "checkmark.circle", "a tone is sound")
        XCTAssertEqual(byTitle["Micro"]?.symbolName, "exclamationmark.triangle", "two seconds of silence must not carry a checkmark")
        XCTAssertEqual(byTitle["Mixage"]?.durationText, "—", "no recording.wav in this folder")
        XCTAssertEqual(byTitle["Mixage"]?.symbolName, "exclamationmark.triangle")
        XCTAssertEqual(byTitle["Système"]?.durationText, "0:02")
    }
}
