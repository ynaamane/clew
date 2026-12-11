import XCTest
@testable import OwnscribeMenuBar

final class RecordingBandWiringTests: XCTestCase {
    func testTheWindowShowsTheBandFromTheRecordingPhaseWithTheLiveMuteAndMicState() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")
        let band = try SourceGuard.block(after: "private var recordingBand: some View", in: window)

        XCTAssertTrue(band.contains("if case .recording(let startedAt) = appState.phase"), "the band exists only while recording and carries the real start time")
        XCTAssertTrue(band.contains("startedAt: startedAt"))
        XCTAssertTrue(band.contains("indicator: appState.muteIndicator"), "a hard-coded indicator would show Micro actif while the mute is not confirmed")
        XCTAssertTrue(band.contains("micCaptureEnabled: appState.isMicCaptureEnabled"))
        XCTAssertTrue(band.contains(".transition(reduceMotion ? .identity : .move(edge: .top).combined(with: .opacity))"), "the band enters instantly under Reduce Motion")
    }

    func testTheBandSitsAboveTheErrorBannerInBothTheSelectedAndTheEmptyDetail() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")
        let inset = try SourceGuard.block(after: "private var detailTopInset: some View", in: window)
        let column = try SourceGuard.block(after: "private var detailColumn: some View", in: window)

        let band = try XCTUnwrap(SourceGuard.position(of: "recordingBand", in: inset))
        let banner = try XCTUnwrap(SourceGuard.position(of: "detailBanner", in: inset))
        XCTAssertLessThan(band, banner)
        XCTAssertGreaterThanOrEqual(column.components(separatedBy: "detailTopInset").count - 1, 2, "the selected meeting and the empty state both show it")
        XCTAssertTrue(column.contains(".animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: appState.isRecording)"))
    }

    func testTheBandDoesNotAnnounceEverySecondAndKeepsTheTimeOutOfItsLabel() throws {
        let band = try SourceGuard.text("RecordingBand.swift")

        XCTAssertTrue(band.contains("TimelineView(.periodic(from: startedAt, by: 1))"))
        XCTAssertTrue(band.contains(".accessibilityAddTraits(.updatesFrequently)"), "the elapsed time changes every second; VoiceOver must not announce each tick")
        XCTAssertTrue(
            band.contains(".accessibilityLabel(content(at: startedAt).accessibilityLabel)"),
            "the label is computed at the start instant, so it is the same string on every tick")
        XCTAssertTrue(band.contains(".accessibilityValue(current.elapsed)"))
        XCTAssertTrue(band.contains(".accessibilityIdentifier(\"meeting.recordingBand\")"))
    }

    func testTheBandIsOpaqueContentWithARedWashAndNoGlass() throws {
        let band = try SourceGuard.text("RecordingBand.swift")

        XCTAssertFalse(band.contains(".glassEffect("))
        XCTAssertTrue(band.contains("AppSurface.content.color") && band.contains("AppSurface.recordingWash.color"))
        XCTAssertTrue(band.contains("AppSurface.recordingDot.color"))
        XCTAssertTrue(band.contains(".fontWidth(.expanded)"), "only the chrono is set wide")
    }

    func testTheBandIsTheOnlyPlaceTheElapsedTimeAppearsInTheLibraryWindow() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")

        XCTAssertFalse(window.contains("ElapsedTime"), "once per surface: the toolbar button says Arrêter and nothing else")
    }

    func testTheMicStateIsWordsPlusAShapeNotColourAlone() throws {
        let band = try SourceGuard.text("RecordingBand.swift")

        XCTAssertTrue(band.contains("Image(systemName: current.mic.symbolName)"))
        XCTAssertTrue(band.contains("Text(current.mic.words)"))
    }
}
