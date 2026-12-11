import XCTest
import SwiftUI
import AppKit
@testable import OwnscribeCapture
@testable import OwnscribeMenuBar

@MainActor
final class DesignRenderTests: XCTestCase {
    private struct RenderResult {
        var success: Bool
        var message: String
        var detailWidth: CGFloat?

        init(_ success: Bool, _ message: String, detailWidth: CGFloat? = nil) {
            self.success = success
            self.message = message
            self.detailWidth = detailWidth
        }
    }

    private struct Scenario {
        let name: String
        let variant: InventedLibrary.Variant
        let inspectorOpen: Bool
        let recording: Bool
    }

    private var useRealLibrary: Bool {
        ProcessInfo.processInfo.environment["OWNSCRIBE_RENDER_FIXTURE"] == "real"
    }

    private var outputDirectory: String {
        ProcessInfo.processInfo.environment["OWNSCRIBE_RENDER_OUTPUT"] ?? "/tmp/ui-render"
    }

    private func requireRenderRun() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["OWNSCRIBE_RENDER_UI"] == "1",
            "Renders LibraryWindow off-screen for design review. Works with screen locked. Run with OWNSCRIBE_RENDER_UI=1.")
        try FileManager.default.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
    }

    func testRenderLibraryWindowOffScreen() throws {
        try requireRenderRun()

        let scenarios = [
            Scenario(name: "library", variant: .richestNewest, inspectorOpen: false, recording: false),
            Scenario(name: "library-inspector", variant: .richestNewest, inspectorOpen: true, recording: false),
            Scenario(name: "library-twin", variant: .plainNewest, inspectorOpen: false, recording: false),
        ]
        _ = renderScenario(scenarios[0], dark: false, outputPath: "/tmp/clew-render-warmup.png")
        for scenario in scenarios {
            for dark in [false, true] {
                let path = "\(outputDirectory)/\(scenario.name)-\(dark ? "dark" : "light").png"
                let result = renderScenario(scenario, dark: dark, outputPath: path)
                XCTAssertTrue(result.success, "\(scenario.name) \(dark ? "dark" : "light") render failed: \(result.message)")
                verifyRenderedContent(at: path, assertsDetail: !scenario.inspectorOpen)
                let detail = result.detailWidth ?? 0
                print("RENDER DETAIL WIDTH \(scenario.name)-\(dark ? "dark" : "light"): \(detail) (inspector \(scenario.inspectorOpen ? "open" : "closed"))")
                XCTAssertGreaterThanOrEqual(
                    detail, LibraryLayout.detailMinWidth,
                    "the reading column measured in the live split view must keep \(LibraryLayout.detailMinWidth) pt; got \(detail)")
                print("SUCCESS: \(path)")
            }
        }

        printCannotVerifyWarning()
    }

    func testRenderRecordingLibraryOffScreen() async throws {
        try requireRenderRun()

        let scenario = Scenario(name: "library-recording", variant: .richestNewest, inspectorOpen: false, recording: true)
        for dark in [false, true] {
            let path = "\(outputDirectory)/\(scenario.name)-\(dark ? "dark" : "light").png"
            let result = await renderRecordingScenario(scenario, dark: dark, outputPath: path)
            XCTAssertTrue(result.success, "recording \(dark ? "dark" : "light") render failed: \(result.message)")
            verifyRenderedContent(at: path)
            print("SUCCESS: \(path)")
        }
    }

    func testRenderRecordingMuteStatesOffScreen() async throws {
        try requireRenderRun()

        for (name, mute) in [("library-recording-muted-verified", RenderMute.verified), ("library-recording-muted-unconfirmed", RenderMute.unconfirmed)] {
            let scenario = Scenario(name: name, variant: .richestNewest, inspectorOpen: false, recording: true)
            for dark in [false, true] {
                let path = "\(outputDirectory)/\(scenario.name)-\(dark ? "dark" : "light").png"
                let result = await renderRecordingScenario(scenario, dark: dark, mute: mute, outputPath: path)
                XCTAssertTrue(result.success, "\(name) \(dark ? "dark" : "light") render failed: \(result.message)")
                verifyRenderedContent(at: path)
                print("SUCCESS: \(path)")
            }
        }
    }

    func testRenderDetailPiecesOffScreen() throws {
        try requireRenderRun()

        let home = isolatedHome(for: Scenario(name: "detail-pieces", variant: .richestNewest, inspectorOpen: false, recording: false))
        let focus = LineFocusModel()
        let longIdentifier = "2026-11-26_1130_revue-du-plan-de-bascule-et-de-la-fenetre-de-maintenance"
        let line = Utterance(speaker: "Hugo", start: 68, text: "Yes, because the batch jobs run until 2 am. On peut décaler la bascule au samedi matin, mais il faut prévenir le support.")
        let interjections = BackchannelFoldLabel(count: 41, examples: ["Ouais.", "OK.", "Mm-hm.", "Voilà.", "D’accord.", "Oui."])
        let started = Date().addingTimeInterval(-761)

        for dark in [false, true] {
            let path = "\(outputDirectory)/detail-pieces-\(dark ? "dark" : "light").png"
            let ok: Bool = withRenderEnvironment(home: home, inspectorOpen: false) {
                let pieces = VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 12) {
                        ReferenceChip(identifier: "2026-11-26_1130_revue-plan-bascule", displayLabel: "2026-11-26_1130_revue-plan-bascule", isCopied: false, action: {})
                        ReferenceChip(identifier: "2026-11-26_1130_revue-plan-bascule", displayLabel: "2026-11-26_1130_revue-plan-bascule", isCopied: true, action: {})
                    }
                    MeetingHeaderView(
                        title: "Alors pour la revue du plan de bascule, je propose qu’on regarde d’abord les points qui bloquent encore avant jeudi. On a aussi parlé de la fenêtre de maintenance.",
                        facts: "jeu. 26 nov. · 11:30 · 1 h 12 · 3 voix", languageHelp: nil,
                        engineText: "Moteur · Qwen3-ASR 1.7B · MLX 8 bits", identifier: longIdentifier, isIdentifierCopied: false, onCopyIdentifier: {})
                        .frame(width: 560)
                    MeetingHeaderView(
                        title: "Point rapide sur le contrat fournisseur", facts: "mar. 24 nov. · 10:05 · 26 min · 2 voix", languageHelp: nil,
                        engineText: "Moteur · Qwen3-ASR 1.7B · MLX 8 bits", identifier: longIdentifier, isIdentifierCopied: false, onCopyIdentifier: {})
                        .frame(width: 420)
                    ForEach([MuteIndicator.notMuted, .mutedVerified, .mutedUnverified], id: \.self) { indicator in
                        RecordingBand(startedAt: started, indicator: indicator, micCaptureEnabled: true)
                            .frame(width: 720)
                    }
                    AnchoringBand(content: AnchoringBandText.content(for: AnchoringSummary(anchored: 6, total: 7)))
                    AnchoringBand(content: AnchoringBandText.content(for: AnchoringSummary(anchored: 7, total: 7)))
                    BackchannelFoldRow(presentation: FoldPresentation.make(label: interjections, expanded: false), toggle: {})
                    BackchannelFoldRow(presentation: FoldPresentation.make(label: interjections, expanded: true), toggle: {})
                    VStack(alignment: .leading, spacing: 4) {
                        TranscriptLineRow(utterance: line, reference: "2026-11-26_1130_revue-plan-bascule [01:08]", isHighlighted: false, isCopied: false, focus: focus, onCopy: {})
                        TranscriptLineRow(utterance: line, reference: "2026-11-26_1130_revue-plan-bascule [01:08]", isHighlighted: true, isCopied: false, focus: focus, onCopy: {})
                        TranscriptLineRow(utterance: line, reference: "2026-11-26_1130_revue-plan-bascule [01:08]", isHighlighted: false, isCopied: true, focus: focus, onCopy: {})
                    }
                    .frame(width: ReadingMeasure.columnWidth)
                }
                .padding(24)
                .background(AppSurface.content.color)
                return renderPanel(pieces, size: CGSize(width: 780, height: 1260), dark: dark, outputPath: path)
            }
            XCTAssertTrue(ok, "detail pieces \(dark ? "dark" : "light") render failed")
            XCTAssertGreaterThan(Self.panelVariance(at: path), 0.0001, "the detail pieces of \(path) are blank")
            print("SUCCESS: \(path)")
        }
    }

    func testIdleAndActiveTranscriptLinesWrapIdentically() throws {
        try requireRenderRun()

        let focus = LineFocusModel()
        let line = Utterance(speaker: "Hugo", start: 68, text: "Yes, because the batch jobs run until 2 am. On peut décaler la bascule au samedi matin, mais il faut prévenir le support.")
        let width = ReadingMeasure.columnWidth
        let textLeft = ReadingMeasure.lineInset + ReadingMeasure.gutterWidth + 2
        let textRight = width - ReadingMeasure.lineInset - ReadingMeasure.trailingSlotWidth
        let states: [(name: String, highlighted: Bool, copied: Bool)] = [("idle", false, false), ("highlighted", true, false), ("copied", false, true)]

        for dark in [false, true] {
            var profiles: [String: [Int]] = [:]
            for state in states {
                let view = TranscriptLineRow(
                    utterance: line, reference: "2026-11-26_1130_revue-plan-bascule [01:08]",
                    isHighlighted: state.highlighted, isCopied: state.copied, focus: focus, onCopy: {})
                    .frame(width: width)
                    .padding(.vertical, 8)
                    .background(AppSurface.content.color)
                let rep = try XCTUnwrap(renderBitmap(view, size: CGSize(width: width, height: 120), dark: dark), "\(state.name) did not render")
                let scale = Double(rep.pixelsWide) / width
                var profile: [Int] = []
                var inkInTheSlot = 0
                for y in 0..<rep.pixelsHigh {
                    guard let background = rep.colorAt(x: Int(2 * scale), y: y) else { continue }
                    var rightmost = -1
                    for x in stride(from: Int(textLeft * scale), to: Int((width - ReadingMeasure.lineInset) * scale), by: 1) {
                        guard let pixel = rep.colorAt(x: x, y: y) else { continue }
                        let distance = max(
                            abs(pixel.redComponent - background.redComponent),
                            abs(pixel.greenComponent - background.greenComponent),
                            abs(pixel.blueComponent - background.blueComponent))
                        guard distance > 0.25 else { continue }
                        if Double(x) / scale > textRight { inkInTheSlot += 1 } else { rightmost = x }
                    }
                    profile.append(rightmost)
                }
                XCTAssertTrue(profile.contains { $0 > 0 }, "\(state.name) \(dark ? "dark" : "light"): no text was drawn, the measurement is vacuous")
                if state.name == "idle" {
                    XCTAssertEqual(inkInTheSlot, 0, "idle text reached into the 56 pt slot that the icon and Copié use: it would shrink and re-wrap on hover")
                }
                profiles[state.name] = profile
            }
            XCTAssertEqual(profiles["idle"], profiles["highlighted"], "the highlighted line wraps differently from the idle one (\(dark ? "dark" : "light"))")
            XCTAssertEqual(profiles["idle"], profiles["copied"], "the copied line wraps differently from the idle one (\(dark ? "dark" : "light"))")
        }
    }

    func testRenderNarrowLibraryOffScreen() throws {
        try requireRenderRun()

        let scenario = Scenario(name: "library-narrow", variant: .richestNewest, inspectorOpen: false, recording: false)
        let narrow = CGSize(width: 1000, height: 800)
        let home = isolatedHome(for: scenario)
        for dark in [false, true] {
            let path = "\(outputDirectory)/\(scenario.name)-\(dark ? "dark" : "light").png"
            let result = withRenderEnvironment(home: home, inspectorOpen: false) {
                renderLibraryWindow(appState: makeRenderState(home: home), dark: dark, size: narrow, outputPath: path)
            }
            XCTAssertTrue(result.success, "narrow \(dark ? "dark" : "light") render failed: \(result.message)")
            verifyRenderedContent(at: path)
            let detail = result.detailWidth ?? 0
            print("RENDER DETAIL WIDTH \(scenario.name)-\(dark ? "dark" : "light"): \(detail)")
            XCTAssertGreaterThanOrEqual(detail, LibraryLayout.detailMinWidth)
            XCTAssertLessThan(detail, ReadingMeasure.columnWidth + 2 * ReadingMeasure.pageMargin, "the narrow render must actually compress the reading column")
            print("SUCCESS: \(path)")
        }
    }

    func testRenderInspectorPanelOffScreen() throws {
        try requireRenderRun()

        let scenario = Scenario(name: "inspector-panel", variant: .richestNewest, inspectorOpen: true, recording: false)
        let home = isolatedHome(for: scenario)
        let meetings = RecentTranscriptsStore.recentMeetings(in: home.appendingPathComponent("clew"))
        let rich = try XCTUnwrap(
            meetings.first { $0.directory.lastPathComponent.hasSuffix("revue-plan-de-bascule") },
            "the invented library must contain the rich meeting; with OWNSCRIBE_RENDER_FIXTURE=real this panel render is skipped")
        let bare = try XCTUnwrap(meetings.first { !$0.hasSummary && $0.hasTranscript }, "the invented library must contain a meeting without a summary")
        try RenderWav.write(at: rich.directory.appendingPathComponent("system.wav"), seconds: 74, tone: true)
        try RenderWav.write(at: rich.directory.appendingPathComponent("mic.wav"), seconds: 74, tone: true)
        try RenderWav.write(at: bare.directory.appendingPathComponent("system.wav"), seconds: 9, tone: true)
        try RenderWav.write(at: bare.directory.appendingPathComponent("mic.wav"), seconds: 9, tone: false)

        for (name, meeting) in [("inspector-panel", rich), ("inspector-panel-nosummary", bare)] {
            let transcript = try? TranscriptDocument(contentsOf: meeting.directory.appendingPathComponent("transcript.md"))
            for dark in [false, true] {
                let path = "\(outputDirectory)/\(name)-\(dark ? "dark" : "light").png"
                let ok: Bool = withRenderEnvironment(home: home, inspectorOpen: true) {
                    let size = NSSize(width: LibraryLayout.inspector.ideal, height: 800)
                    let view = MeetingInspector(meeting: meeting, transcript: transcript, onScrollToAnchor: { _ in })
                        .frame(width: size.width, height: size.height)
                    let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    let host = NSHostingView(rootView: view)
                    host.frame = NSRect(origin: .zero, size: size)
                    host.appearance = appearance
                    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                    window.appearance = appearance
                    window.contentView = host
                    window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
                    window.orderBack(nil)
                    host.layoutSubtreeIfNeeded()
                    RunLoop.main.run(until: Date().addingTimeInterval(1.5))
                    guard let rep = Self.capture(host), let png = rep.representation(using: .png, properties: [:]) else { return false }
                    defer { window.orderOut(nil) }
                    return (try? png.write(to: URL(fileURLWithPath: path))) != nil
                }
                XCTAssertTrue(ok, "\(name) \(dark ? "dark" : "light") render failed")
                XCTAssertGreaterThan(Self.panelVariance(at: path), 0.0001, "the inspector panel of \(path) is blank")
                print("SUCCESS: \(path)")
            }
        }
    }

    func testRenderInspectorVoicesOffScreen() throws {
        try requireRenderRun()

        let home = URL(fileURLWithPath: "/tmp/clew-render-inspector-voices")
        try? FileManager.default.removeItem(at: home)
        let folder = home.appendingPathComponent("clew/2026-11-27_1000_demo-voix")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let transcript = """
        # Transcript

        **Language:** fr
        **Duration:** 12:18


        **Owner** [00:00]
        [00:00] Bonjour tout le monde.

        **Alice** [00:05]
        [00:05] Bonjour, on commence.

        **Voix 1** [00:10]
        [00:10] Je partage mon écran.

        **Voix 2** [00:20]
        [00:20] D'accord.

        **Unknown-3** [00:30]
        [00:30] Ancien format.
        """
        try transcript.write(to: folder.appendingPathComponent("transcript.md"), atomically: true, encoding: .utf8)
        let identities = """
        {"version": 2, "clusters": {}, "assignments": {"SPEAKER_00": "Alice"}, "identities": {
          "SPEAKER_00": {"label": "Alice", "status": "enrolled", "name": "Alice", "score": 0.91, "candidate": null},
          "SPEAKER_01": {"label": "Voix 1", "status": "borderline", "name": null, "score": 0.66, "candidate": "Bob"},
          "SPEAKER_02": {"label": "Voix 2", "status": "unknown", "name": null, "score": null, "candidate": null}}}
        """
        try identities.write(to: folder.appendingPathComponent("speaker_embeddings.json"), atomically: true, encoding: .utf8)
        try #"{"engine": "Qwen3-ASR 1.7B MLX 8bit local", "fallback_used": false, "voices": {"status": "model_missing"}, "mic_only": false}"#
            .write(to: folder.appendingPathComponent("transcription_engine.json"), atomically: true, encoding: .utf8)
        try #"{"version": 1, "count": 59, "lines": []}"#
            .write(to: folder.appendingPathComponent("mic_bleed.json"), atomically: true, encoding: .utf8)

        let meeting = try XCTUnwrap(RecentTranscriptsStore.recentMeetings(in: home.appendingPathComponent("clew")).first)
        let document = try? TranscriptDocument(contentsOf: folder.appendingPathComponent("transcript.md"))
        for dark in [false, true] {
            let path = "\(outputDirectory)/inspector-voices-\(dark ? "dark" : "light").png"
            let ok: Bool = withRenderEnvironment(home: home, inspectorOpen: true) {
                let size = NSSize(width: LibraryLayout.inspector.ideal, height: 700)
                let view = MeetingInspector(meeting: meeting, transcript: document, onScrollToAnchor: { _ in })
                    .frame(width: size.width, height: size.height)
                let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let host = NSHostingView(rootView: view)
                host.frame = NSRect(origin: .zero, size: size)
                host.appearance = appearance
                let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.appearance = appearance
                window.contentView = host
                window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
                window.orderBack(nil)
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(1.5))
                guard let rep = Self.capture(host), let png = rep.representation(using: .png, properties: [:]) else { return false }
                defer { window.orderOut(nil) }
                return (try? png.write(to: URL(fileURLWithPath: path))) != nil
            }
            XCTAssertTrue(ok, "inspector voices \(dark ? "dark" : "light") render failed")
            print("SUCCESS: \(path)")
        }
    }

    private enum PopoverScenario: String, CaseIterable {
        case processing = "popover-processing"
        case recording = "popover-recording"
        case recordingMutedVerified = "popover-recording-muted-verified"
        case recordingUnconfirmed = "popover-recording-unconfirmed"
        case idleMutedUnconfirmed = "popover-idle-muted-unconfirmed"
        case failure = "popover-failure"
    }

    func testRenderPopoverOffScreen() async throws {
        try requireRenderRun()

        for scenario in PopoverScenario.allCases {
            let home = isolatedHome(for: Scenario(name: scenario.rawValue, variant: .richestNewest, inspectorOpen: false, recording: false))
            let refuses = scenario == .recordingUnconfirmed || scenario == .idleMutedUnconfirmed
            let state = makeRenderState(home: home, muteDevice: RenderMuteDevice(refusesToMute: refuses))
            state.isMicCaptureEnabled = true
            state.systemCaptureFactory = { _ in RenderFakeSystemCapture() }
            var stopping: Task<Void, Never>?

            switch scenario {
            case .processing:
                state.pipelineRunnerFactory = { HangingRenderRunner() }
                await state.toggleRecording()
                stopping = Task { @MainActor in await state.toggleRecording() }
                try await Task.sleep(for: .milliseconds(500))
                state.handle(ProgressEvent(event: .update, step: "transcribing", fraction: 0.62))
                XCTAssertTrue(state.isProcessing, "the hanging runner must hold the app in .processing, or this scenario renders another state")
            case .recording:
                await state.toggleRecording()
            case .recordingMutedVerified, .recordingUnconfirmed:
                await state.toggleRecording()
                state.toggleMasterMute()
            case .idleMutedUnconfirmed:
                state.toggleMasterMute()
            case .failure:
                state.systemCaptureFactory = { _ in RenderFakeSystemCapture(failingWith: RecordingController.RecordingError.systemAudioPermissionDenied) }
                await state.toggleRecording()
            }

            for dark in [false, true] {
                let path = "\(outputDirectory)/\(scenario.rawValue)-\(dark ? "dark" : "light").png"
                let ok = await renderFittedAsync(MenuBarContentView().environment(state), width: PopoverLayout.width, dark: dark, outputPath: path)
                XCTAssertTrue(ok, "\(scenario.rawValue) \(dark ? "dark" : "light") render failed")
                XCTAssertGreaterThan(Self.panelVariance(at: path), 0.0001, "the popover of \(path) is blank")
                print("SUCCESS: \(path)")
            }

            state.cancelProcessing()
            stopping?.cancel()
            if state.isRecording { await state.toggleRecording() }
        }
    }

    func testRenderMenuBarGlyphsOffScreen() throws {
        try requireRenderRun()

        let now = Date()
        let started = now.addingTimeInterval(-761)
        let recording = AppState.Phase.recording(startedAt: started)
        let states: [(String, MenuBarStatus)] = [
            ("Au repos", MenuBarStatus.presentation(phase: .idle, indicator: .notMuted, now: now)),
            ("Enregistrement", MenuBarStatus.presentation(phase: recording, indicator: .notMuted, now: now)),
            ("Micro coupé, vérifié", MenuBarStatus.presentation(phase: recording, indicator: .mutedVerified, now: now)),
            ("Micro coupé, non confirmé", MenuBarStatus.presentation(phase: recording, indicator: .mutedUnverified, now: now)),
            ("Au repos, micro coupé, vérifié", MenuBarStatus.presentation(phase: .idle, indicator: .mutedVerified, now: now)),
            ("Au repos, coupure non confirmée", MenuBarStatus.presentation(phase: .idle, indicator: .mutedUnverified, now: now)),
        ]
        for dark in [false, true] {
            let path = "\(outputDirectory)/menubar-glyphs-\(dark ? "dark" : "light").png"
            let strip = VStack(alignment: .leading, spacing: 10) {
                ForEach(states, id: \.0) { entry in
                    HStack(spacing: 16) {
                        Text(entry.0)
                            .font(.callout)
                            .foregroundStyle(AppSurface.secondaryText.color)
                            .frame(width: 230, alignment: .leading)
                        MenuBarStatusView(status: entry.1)
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(AppSurface.quaternaryFill.color, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(16)
            .background(Color(nsColor: .windowBackgroundColor))
            let ok = renderPanel(strip, size: CGSize(width: 560, height: CGFloat(states.count) * 32 + 32), dark: dark, outputPath: path)
            XCTAssertTrue(ok, "menu bar glyphs \(dark ? "dark" : "light") render failed")
            XCTAssertGreaterThan(Self.panelVariance(at: path), 0.0001, "the glyph strip of \(path) is blank")
            print("SUCCESS: \(path)")
        }
    }

    func testRenderEmptyLibraryOffScreen() throws {
        try requireRenderRun()

        let home = URL(fileURLWithPath: "/tmp/clew-render-empty-library")
        try? FileManager.default.removeItem(at: home)
        try FileManager.default.createDirectory(at: home.appendingPathComponent("clew"), withIntermediateDirectories: true)
        for dark in [false, true] {
            let path = "\(outputDirectory)/library-empty-\(dark ? "dark" : "light").png"
            let result = withRenderEnvironment(home: home, inspectorOpen: false) {
                renderLibraryWindow(appState: makeRenderState(home: home), dark: dark, outputPath: path)
            }
            XCTAssertTrue(result.success, "empty library \(dark ? "dark" : "light") render failed: \(result.message)")
            print("SUCCESS: \(path)")
        }
    }

    func testRenderErrorBannerLibraryOffScreen() throws {
        try requireRenderRun()

        let scenario = Scenario(name: "library-banner", variant: .richestNewest, inspectorOpen: false, recording: false)
        for dark in [false, true] {
            let path = "\(outputDirectory)/\(scenario.name)-\(dark ? "dark" : "light").png"
            let home = isolatedHome(for: scenario)
            let state = makeRenderState(home: home)
            state.systemCaptureFactory = { _ in RenderFakeSystemCapture(failingWith: RecordingController.RecordingError.systemAudioPermissionDenied) }
            let result = withRenderEnvironment(home: home, inspectorOpen: scenario.inspectorOpen) {
                renderLibraryWindow(appState: state, dark: dark, outputPath: path) {
                    Task { @MainActor in await state.toggleRecording() }
                }
            }
            guard case .failed = state.phase else {
                XCTFail("the failing fake capture must put the app in .failed, live, so the error banner is shown by the window's own phase observer")
                return
            }
            XCTAssertTrue(result.success, "banner \(dark ? "dark" : "light") render failed: \(result.message)")
            verifyRenderedContent(at: path)
            print("SUCCESS: \(path)")
        }
    }

    func testRenderLibraryColumnsOffScreen() throws {
        try requireRenderRun()

        let scenario = Scenario(name: "library-columns", variant: .richestNewest, inspectorOpen: false, recording: false)
        let home = isolatedHome(for: scenario)
        let meetings = RecentTranscriptsStore.recentMeetings(in: home.appendingPathComponent("clew"))
        let sections = LibrarySidebar.sections(for: meetings)
        let processingTarget = try XCTUnwrap(meetings.first { $0.directory.lastPathComponent.hasSuffix("test-micro") })
        let unknownProgress = try XCTUnwrap(meetings.first { $0.directory.lastPathComponent.hasSuffix("point-hebdo-equipe-produit") })
        let state = makeRenderState(home: home)

        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            let listPath = "\(outputDirectory)/library-list-\(suffix).png"
            let listOK: Bool = withRenderEnvironment(home: home, inspectorOpen: false) {
                let list = MeetingListColumn(
                    meetings: meetings,
                    totalCount: meetings.count,
                    processing: ProcessingRowState(directory: processingTarget.directory, step: "transcribing", fraction: 0.62),
                    selection: .constant(nil),
                    searchQuery: .constant(""),
                    onDelete: { _ in })
                    .environment(state)
                    .frame(width: LibraryLayout.list.ideal, height: LibraryLayout.defaultWindow.height)
                return renderPanel(list, size: CGSize(width: LibraryLayout.list.ideal, height: LibraryLayout.defaultWindow.height), dark: dark, outputPath: listPath)
            }
            XCTAssertTrue(listOK, "list column \(suffix) render failed")
            XCTAssertGreaterThan(Self.panelVariance(at: listPath), 0.0001, "the list column of \(listPath) is blank")

            let indeterminatePath = "\(outputDirectory)/library-list-indeterminate-\(suffix).png"
            let indeterminateOK: Bool = withRenderEnvironment(home: home, inspectorOpen: false) {
                let list = MeetingListColumn(
                    meetings: Array(meetings.prefix(4)),
                    totalCount: meetings.count,
                    processing: ProcessingRowState(directory: unknownProgress.directory, step: "starting", fraction: nil),
                    selection: .constant(nil),
                    searchQuery: .constant(""),
                    onDelete: { _ in })
                    .environment(state)
                return renderPanel(list, size: CGSize(width: LibraryLayout.list.ideal, height: 420), dark: dark, outputPath: indeterminatePath)
            }
            XCTAssertTrue(indeterminateOK, "indeterminate list \(suffix) render failed")

            let sidebarPath = "\(outputDirectory)/library-sidebar-\(suffix).png"
            let sidebarOK: Bool = withRenderEnvironment(home: home, inspectorOpen: false) {
                let sidebar = LibrarySidebarView(sections: sections, selection: .constant(.all))
                    .listStyle(.sidebar)
                return renderPanel(sidebar, size: CGSize(width: LibraryLayout.sidebar.ideal, height: 420), dark: dark, outputPath: sidebarPath)
            }
            XCTAssertTrue(sidebarOK, "sidebar \(suffix) render failed")
            XCTAssertGreaterThan(Self.panelVariance(at: sidebarPath), 0.0001, "the sidebar of \(sidebarPath) is blank")

            let neverAnalysed = LibrarySidebar.sections(for: meetings.filter { !$0.hasSummary })
            let unknownPath = "\(outputDirectory)/library-sidebar-unknown-\(suffix).png"
            let unknownOK: Bool = withRenderEnvironment(home: home, inspectorOpen: false) {
                let sidebar = LibrarySidebarView(sections: neverAnalysed, selection: .constant(.withActions))
                    .listStyle(.sidebar)
                return renderPanel(sidebar, size: CGSize(width: LibraryLayout.sidebar.ideal, height: 300), dark: dark, outputPath: unknownPath)
            }
            XCTAssertTrue(unknownOK, "sidebar with nothing analysed \(suffix) render failed")
            print("SUCCESS: \(listPath) \(sidebarPath)")
        }
    }

    private func renderFittedAsync<Content: View>(_ view: Content, width: CGFloat, dark: Bool, outputPath: String) async -> Bool {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let probe = NSHostingView(rootView: view.frame(width: width))
        probe.appearance = appearance
        let size = CGSize(width: width, height: ceil(probe.fittingSize.height))
        let host = NSHostingView(
            rootView: view
                .environment(\.controlActiveState, .key)
                .background(Color(nsColor: .windowBackgroundColor))
                .frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = appearance
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderBack(nil)
        NSApplication.shared.setActivationPolicy(.prohibited)
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .seconds(2.5))
        defer { window.orderOut(nil) }
        guard let rep = Self.capture(host), let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: outputPath))) != nil
    }

    private func renderPanel<Content: View>(_ view: Content, size: CGSize, dark: Bool, outputPath: String) -> Bool {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = appearance
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderBack(nil)
        NSApplication.shared.setActivationPolicy(.prohibited)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(2.5))
        defer { window.orderOut(nil) }
        guard let rep = Self.capture(host), let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: outputPath))) != nil
    }

    private func renderBitmap<Content: View>(_ view: Content, size: CGSize, dark: Bool) -> NSBitmapImageRep? {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = appearance
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderBack(nil)
        NSApplication.shared.setActivationPolicy(.prohibited)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        defer { window.orderOut(nil) }
        return Self.capture(host)
    }

    private static func panelVariance(at path: String) -> Double {
        guard let image = NSImage(contentsOfFile: path), let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return 0 }
        return bodyVariance(of: bitmap, fromX: 0, toX: 1)
    }

    private func isolatedHome(for scenario: Scenario) -> URL {
        let home = URL(fileURLWithPath: "/tmp/clew-render-\(scenario.name)")
        if useRealLibrary {
            return RenderFixture.isolatedHome(
                copyingLibraryFrom: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("clew"),
                to: home)
        }
        return InventedLibrary.build(at: home, variant: scenario.variant)
    }

    private func makeRenderState(home: URL, muteDevice: AudioMuteDevice = NoOpMuteDevice()) -> AppState {
        let state = AppState(
            homeDir: home,
            muteDevice: muteDevice,
            terminationSignals: TerminationSignalHandlers(
                makeSource: { _ in UnusedRenderSignalSource() },
                ignoreDefaultDisposition: { _ in },
                onTerminate: {}))
        state.systemCaptureFactory = nil
        state.isMicCaptureEnabled = false
        state.micCaptureFactory = { nil }
        state.pipelineRunnerFactory = { StubPipelineRunner() }
        return state
    }

    private func renderScenario(_ scenario: Scenario, dark: Bool, outputPath: String) -> RenderResult {
        let home = isolatedHome(for: scenario)
        return withRenderEnvironment(home: home, inspectorOpen: scenario.inspectorOpen) {
            renderLibraryWindow(appState: makeRenderState(home: home), dark: dark, outputPath: outputPath)
        }
    }

    private enum RenderMute {
        case open
        case verified
        case unconfirmed
    }

    private func renderRecordingScenario(_ scenario: Scenario, dark: Bool, mute: RenderMute = .open, outputPath: String) async -> RenderResult {
        let home = isolatedHome(for: scenario)
        let state = makeRenderState(home: home, muteDevice: RenderMuteDevice(refusesToMute: mute == .unconfirmed))
        state.systemCaptureFactory = { _ in RenderFakeSystemCapture() }
        state.isMicCaptureEnabled = true
        await state.toggleRecording()
        guard state.isRecording else { return RenderResult(false, "THE_FAKE_CAPTURE_DID_NOT_START") }
        if mute != .open { state.toggleMasterMute() }
        let result = withRenderEnvironment(home: home, inspectorOpen: scenario.inspectorOpen) {
            renderLibraryWindow(appState: state, dark: dark, outputPath: outputPath)
        }
        await state.toggleRecording()
        return result
    }

    private func withRenderEnvironment<T>(home: URL, inspectorOpen: Bool, _ body: () -> T) -> T {
        let defaults = UserDefaults.standard
        let key = LibraryDefaults.inspectorPresentedKey
        let previousInspector = defaults.object(forKey: key)
        let previousHome = ProcessInfo.processInfo.environment["CLEW_HOME"]
        defaults.set(inspectorOpen, forKey: key)
        setenv("CLEW_HOME", home.path, 1)

        let result = body()

        if let previousInspector { defaults.set(previousInspector, forKey: key) } else { defaults.removeObject(forKey: key) }
        if let previousHome { setenv("CLEW_HOME", previousHome, 1) } else { unsetenv("CLEW_HOME") }
        XCTAssertEqual(defaults.object(forKey: key) as? Bool, previousInspector as? Bool, "the render must restore the inspector preference it found")
        XCTAssertEqual(ProcessInfo.processInfo.environment["CLEW_HOME"], previousHome, "the render must restore CLEW_HOME")
        return result
    }

    private func renderLibraryWindow(
        appState: AppState, dark: Bool, size: CGSize = LibraryLayout.defaultWindow, outputPath: String,
        afterFirstLayout: (() -> Void)? = nil
    ) -> RenderResult {
        let view = LibraryWindow().environment(appState).frame(width: size.width, height: size.height)

        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: size.width, height: size.height)
        host.appearance = appearance

        let window = NSWindow(
            contentRect: host.frame,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Réunions"
        window.appearance = appearance
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderBack(nil)

        NSApplication.shared.setActivationPolicy(.prohibited)

        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(afterFirstLayout == nil ? 3.0 : 1.5))
        if let afterFirstLayout {
            afterFirstLayout()
            RunLoop.main.run(until: Date().addingTimeInterval(2.5))
        }

        guard let frame = host.superview else { return RenderResult(false, "NO_SUPERVIEW") }
        let composite = Self.compositePNG(host: host, windowFrame: frame)
        guard let png = composite else { return RenderResult(false, "NO_COMPOSITE") }

        let url = URL(fileURLWithPath: outputPath)
        do {
            try png.write(to: url)
            window.orderOut(nil)
            return RenderResult(true, "\(outputPath) (\(png.count) bytes)", detailWidth: Self.visibleDetailWidth(host: host, windowFrame: frame))
        } catch {
            return RenderResult(false, "WRITE_FAILED: \(error)")
        }
    }

    private static func capture(_ view: NSView) -> NSBitmapImageRep? {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    private static func descendants(of view: NSView, where matches: (NSView) -> Bool) -> [NSView] {
        view.subviews.flatMap { subview in (matches(subview) ? [subview] : []) + descendants(of: subview, where: matches) }
    }

    static let toolbarStripHeight: CGFloat = 52

    static func inspectorOpenPlaceholders(host: NSView, windowFrame: NSView) -> [(rect: NSRect, text: String)] {
        let panes = descendants(of: host) { view in
            let name = String(describing: type(of: view))
            return name.hasPrefix("NSHostingView<ModifiedContent<_ViewList_View") && name.contains("NavigationPaneModifier")
        }
        guard let pane = panes.first else { return [] }
        let paneFrame = pane.convert(pane.bounds, to: windowFrame)
        let inspectors = descendants(of: host) { view in
            String(describing: type(of: view)).contains("GlassEffectView")
                && view.convert(view.bounds, to: windowFrame).minX > paneFrame.minX + 100
        }
        guard let inspector = inspectors.first else { return [] }
        let inspectorFrame = inspector.convert(inspector.bounds, to: windowFrame)
        let detailFrame = NSRect(x: paneFrame.minX, y: paneFrame.minY, width: inspectorFrame.minX - paneFrame.minX, height: paneFrame.height - toolbarStripHeight)
        return [
            (NSRect(x: inspectorFrame.minX, y: inspectorFrame.minY, width: inspectorFrame.width, height: inspectorFrame.height - toolbarStripHeight), "Volet inspecteur : verre système, non rendu hors écran.\nVoir inspector-panel-*.png pour son contenu."),
            (detailFrame, "Colonne de lecture : non capturée hors écran quand l’inspecteur est ouvert.\nLargeur mesurée dans la vue réelle : voir RENDER DETAIL WIDTH."),
        ]
    }

    static func visibleDetailWidth(host: NSView, windowFrame: NSView) -> CGFloat? {
        let panes = descendants(of: host) { view in
            let name = String(describing: type(of: view))
            return name.hasPrefix("NSHostingView<ModifiedContent<_ViewList_View") && name.contains("NavigationPaneModifier")
        }
        guard let pane = panes.first else { return nil }
        let paneFrame = pane.convert(pane.bounds, to: windowFrame)
        let inspectorPanels = descendants(of: host) { view in
            String(describing: type(of: view)).contains("GlassEffectView")
                && view.convert(view.bounds, to: windowFrame).minX > paneFrame.minX + 100
        }
        if let inspector = inspectorPanels.first {
            return inspector.convert(inspector.bounds, to: windowFrame).minX - paneFrame.minX
        }
        return paneFrame.width
    }

    static func compositePNG(host: NSView, windowFrame: NSView) -> Data? {
        guard let framePart = capture(windowFrame), let contentPart = capture(host) else { return nil }
        guard let canvas = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: framePart.pixelsWide, pixelsHigh: framePart.pixelsHigh,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        canvas.size = windowFrame.bounds.size
        guard let context = NSGraphicsContext(bitmapImageRep: canvas) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        var background = NSColor.white
        host.effectiveAppearance.performAsCurrentDrawingAppearance {
            if let resolved = NSColor.windowBackgroundColor.usingColorSpace(.sRGB) {
                background = NSColor(srgbRed: resolved.redComponent, green: resolved.greenComponent, blue: resolved.blueComponent, alpha: 1)
            }
        }
        framePart.draw(in: windowFrame.bounds)

        let belowToolbar = NSRect(
            x: 0, y: 0, width: windowFrame.bounds.width, height: windowFrame.bounds.height - toolbarStripHeight)
        NSBezierPath(rect: belowToolbar).addClip()
        contentPart.draw(in: host.convert(host.bounds, to: windowFrame))

        NSGraphicsContext.current?.cgContext.resetClip()
        for placeholder in inspectorOpenPlaceholders(host: host, windowFrame: windowFrame) {
            background.setFill()
            NSBezierPath.fill(placeholder.rect)
            NSAttributedString(
                string: placeholder.text,
                attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor]
            ).draw(in: placeholder.rect.insetBy(dx: 16, dy: 16))
        }
        NSGraphicsContext.current?.compositingOperation = .destinationOver
        background.setFill()
        NSBezierPath.fill(windowFrame.bounds)
        NSGraphicsContext.restoreGraphicsState()
        return canvas.representation(using: .png, properties: [:])
    }

    private func verifyRenderedContent(at path: String, assertsDetail: Bool = true) {
        guard let image = NSImage(contentsOfFile: path),
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            XCTFail("Cannot load rendered image at \(path)")
            return
        }

        XCTAssertGreaterThan(bitmap.pixelsWide, 800, "Rendered width too small")
        XCTAssertGreaterThan(bitmap.pixelsHigh, 400, "Rendered height too small")

        let bands: [(name: String, from: Double, to: Double)] = [("list", 0.19, 0.40), ("detail", 0.45, 0.98)]
        let sidebarVariance = Self.bodyVariance(of: bitmap, fromX: 0.02, toX: 0.15)
        print("RENDER VARIANCE \(URL(fileURLWithPath: path).lastPathComponent) sidebar (not asserted, system-glass hosted, not capturable off-screen): \(sidebarVariance)")
        for band in bands where assertsDetail || band.name != "detail" {
            let variance = Self.bodyVariance(of: bitmap, fromX: band.from, toX: band.to)
            print("RENDER VARIANCE \(URL(fileURLWithPath: path).lastPathComponent) \(band.name): \(variance)")
            XCTAssertGreaterThan(
                variance, 0.0001,
                "The \(band.name) column of \(path) is blank or nearly (variance \(variance)). Only the toolbar strip drew: the earlier verifier passed such an image because the toolbar text alone cleared its global threshold.")
        }
    }

    static func bodyVariance(of bitmap: NSBitmapImageRep, fromX: Double, toX: Double) -> Double {
        let firstRow = Int(Double(bitmap.pixelsHigh) * 0.10)
        let firstColumn = Int(Double(bitmap.pixelsWide) * fromX)
        let lastColumn = Int(Double(bitmap.pixelsWide) * toX)
        var sum = 0.0
        var squares = 0.0
        var count = 0.0
        for y in stride(from: firstRow, to: bitmap.pixelsHigh, by: 2) {
            for x in stride(from: firstColumn, to: lastColumn, by: 2) {
                guard let color = bitmap.colorAt(x: x, y: y) else { continue }
                let gray = 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent
                sum += gray
                squares += gray * gray
                count += 1
            }
        }
        guard count > 0 else { return 0 }
        let mean = sum / count
        return squares / count - mean * mean
    }

    private func printCannotVerifyWarning() {
        let warning = """

        ⚠️  CANNOT VERIFY (compositor-dependent, off-screen limitations):

        1. Liquid Glass / glassEffect: silent NO-OP off-screen
           Evidence: Four sidebar variants (glass-on-List, glass-on-container, NO glass,
           .background(.bar)) rendered via cacheDisplay. First three were BYTE-IDENTICAL
           (md5 613f4c7e77be8ae7bfb878d0b77bde8c). Only .background(.bar) differed.
           Liquid Glass needs the real compositor; cacheDisplay bypasses it.

        2. Selected row content: ENTIRE ROW UNREADABLE off-screen
           Evidence: Off-screen selected row renders as opaque (0,0,0) black across
           the full row (x=40..235, y=146..194 sampled uniformly black). Icon, label,
           AND badge are invisible. Real capture shows same row as (225,226,226) grey.
           The content IS being drawn (fixture data correct) but invisible against black.
           Materials/vibrancy do not composite off-screen, so the entire selected row
           is unverifiable — not just its background.

        4. Any other compositor-dependent effects: translucency, vibrancy, materials

        ✓  CAN VERIFY (and this harness is trustworthy for):
           - Layout, spacing, type scale, colour, text content, truncation
           - Light vs dark appearance switching (genuinely differ)
           - Sidebar badges on UNSELECTED rows, section headers, meeting rows, toolbar, empty states

        📋 Ground truth comparison (expected badges from /tmp/ui-ev/window.png):
           Expected: [9, 1+, 1+, 5] for Bibliothèque section items
           Visible in render: [missing on selected row, 1+, 1+, 5]

           Note: MISSING strings may mean "obscured by the black selection artifact"
           rather than "absent from the app". The selected row's entire content
           (icon, label, badge) is invisible off-screen. Check fixture data before
           filing a missing-badge defect.

        """
        print(warning)
    }
}

private struct NoOpMuteDevice: AudioMuteDevice {
    func readInputMute() -> Bool? { nil }
    func setInputMute(_ muted: Bool) -> Bool { false }
    func isBluetooth() -> Bool { false }
    func nominalSampleRate() -> Double? { nil }
}

private final class RenderMuteDevice: AudioMuteDevice {
    private let refusesToMute: Bool
    private var muted = false

    init(refusesToMute: Bool) { self.refusesToMute = refusesToMute }

    func readInputMute() -> Bool? { muted }

    func setInputMute(_ newValue: Bool) -> Bool {
        if refusesToMute { return false }
        muted = newValue
        return true
    }

    func isBluetooth() -> Bool { false }
    func nominalSampleRate() -> Double? { nil }
}

private struct HangingRenderRunner: PipelineRunning {
    func run(arguments: [String], onEvent: @escaping @Sendable (ProgressEvent) -> Void) async throws {
        try await Task.sleep(for: .seconds(3600))
    }
    func cancel() {}
}

private struct StubPipelineRunner: PipelineRunning {
    func run(arguments: [String], onEvent: @escaping @Sendable (ProgressEvent) -> Void) async throws {}
    func cancel() {}
}

@MainActor
private final class UnusedRenderSignalSource: TerminationSignalSource {
    func setHandler(_ handler: @escaping () -> Void) {}
    func begin() {}
}

private final class RenderFakeSystemCapture: SystemAudioCapturing {
    var micCapture: MicCapture?
    var silenceTimeout: TimeInterval = 0
    var onSilenceTimeout: (() -> Void)?
    var startHostTime: UInt64 = 0
    private let failure: Error?

    init(failingWith failure: Error? = nil) {
        self.failure = failure
    }

    func start() async throws {
        if let failure { throw failure }
    }

    func stop() {}
}

enum RenderFixture {
    static func isolatedHome(copyingLibraryFrom library: URL, to home: URL, fileManager: FileManager = .default) -> URL {
        let meetings = home.appendingPathComponent("clew")
        try? fileManager.removeItem(at: home)
        try? fileManager.createDirectory(at: meetings, withIntermediateDirectories: true)
        guard fileManager.fileExists(atPath: library.path) else { return home }
        let contents = try? fileManager.contentsOfDirectory(at: library, includingPropertiesForKeys: nil)
        for dir in contents ?? [] {
            let copy = meetings.appendingPathComponent(dir.lastPathComponent)
            try? fileManager.createDirectory(at: copy, withIntermediateDirectories: true)
            let files = (try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for file in files where !audioExtensions.contains(file.pathExtension.lowercased()) {
                try? fileManager.copyItem(at: file, to: copy.appendingPathComponent(file.lastPathComponent))
            }
        }
        return home
    }

    private static let audioExtensions: Set<String> = ["wav", "m4a", "mp3", "aac", "flac", "aiff", "caf", "ogg"]
}

final class RenderFixtureCopyTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("render-fixture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func names(in directory: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
    }

    func testTheRenderFixtureCopiesTheTextOfAMeetingAndNoneOfItsAudio() throws {
        let live = root.appendingPathComponent("live")
        let meeting = live.appendingPathComponent("2026-11-05_0931")
        try FileManager.default.createDirectory(at: meeting, withIntermediateDirectories: true)
        for file in [
            "transcript.md", "summary.md", "envelope.json", "recording.wav", "mic.wav", "system.wav",
            "recording.wav.sys.tmp.wav", "recording.wav.mic.tmp.wav", "call.m4a",
        ] {
            try Data("x".utf8).write(to: meeting.appendingPathComponent(file))
        }
        let home = root.appendingPathComponent("home")

        _ = RenderFixture.isolatedHome(copyingLibraryFrom: live, to: home)

        XCTAssertEqual(
            try names(in: home.appendingPathComponent("clew/2026-11-05_0931")),
            ["envelope.json", "summary.md", "transcript.md"],
            "render.sh copied the whole live library (57.6 GB, including the growing *.tmp.wav of a meeting being recorded) onto /tmp: heavy disk I/O on a machine that is recording, for a render that never plays a sample.")
    }

    func testAMeetingWithOnlyAudioIsStillListedByTheRender() throws {
        let live = root.appendingPathComponent("live")
        let meeting = live.appendingPathComponent("2026-11-25_1404")
        try FileManager.default.createDirectory(at: meeting, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: meeting.appendingPathComponent("recording.wav.sys.tmp.wav"))
        let home = root.appendingPathComponent("home")

        _ = RenderFixture.isolatedHome(copyingLibraryFrom: live, to: home)

        XCTAssertEqual(try names(in: home.appendingPathComponent("clew")), ["2026-11-25_1404"], "the row for a meeting in progress must still render")
        XCTAssertEqual(try names(in: home.appendingPathComponent("clew/2026-11-25_1404")), [])
    }

    func testAMissingLibraryYieldsAnEmptyIsolatedHome() throws {
        let home = root.appendingPathComponent("home")

        _ = RenderFixture.isolatedHome(copyingLibraryFrom: root.appendingPathComponent("absent"), to: home)

        XCTAssertEqual(try names(in: home.appendingPathComponent("clew")), [])
    }
}
