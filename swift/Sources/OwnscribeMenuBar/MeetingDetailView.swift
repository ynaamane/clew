import SwiftUI

struct MeetingDetailView<TopInset: View>: View {
    let meeting: MeetingSummary
    @Binding var inspectorPresented: Bool
    @ViewBuilder let topInset: () -> TopInset

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var transcript: TranscriptDocument?
    @State private var transcriptionEngine: TranscriptionEngineInfo?
    @State private var envelope: EnvelopeDocument?
    @State private var keyPointsWithAnchors: [KeyPointWithAnchors]?
    @State private var lanes: [SpeakerLane] = []
    @State private var palette = SpeakerPalette(speakers: [])
    @State private var showBackchannel = false
    @State private var highlightedUtteranceID: UUID?
    @State private var focus = LineFocusModel()
    @State private var identifierConfirmation = CopyConfirmationState<MeetingSummary.ID>()
    @State private var lineConfirmation = CopyConfirmationState<UUID>()

    private var identifierCopied: Bool { identifierConfirmation.isConfirmed(meeting.id) }
    private var copiedReferenceLineID: UUID? { lineConfirmation.target }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                readingColumn
                    .frame(maxWidth: ReadingMeasure.columnWidth)
                    .padding(.horizontal, ReadingMeasure.pageMargin)
                    .padding(.top, 20)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
            }
            .background(.background)
            .safeAreaInset(edge: .top, spacing: 0) { topInset() }
            .accessibilityIdentifier("meeting.transcript")
            .inspector(isPresented: $inspectorPresented) {
                MeetingInspector(
                    meeting: meeting,
                    transcript: transcript,
                    onScrollToAnchor: { chip in scrollToAnchor(chip, using: proxy) }
                )
                .inspectorColumnWidth(min: LibraryLayout.inspector.min, ideal: LibraryLayout.inspector.ideal, max: LibraryLayout.inspector.max)
            }
        }
        .navigationTitle(meeting.displayTitle)
        .task(id: identifierConfirmation) {
            guard identifierCopied else { return }
            guard await CopyConfirmation.hold() else { return }
            identifierConfirmation.clear()
        }
        .task(id: lineConfirmation) {
            guard copiedReferenceLineID != nil else { return }
            guard await CopyConfirmation.hold() else { return }
            lineConfirmation.clear()
        }
        .task(id: meeting) {
            identifierConfirmation.clear()
            lineConfirmation.clear()
            let assets = loadMeetingAssets(from: meeting)
            transcript = assets.transcript
            palette = SpeakerPalette(speakers: assets.transcript?.speakers ?? [])
            lanes = assets.transcript.map { SpeakerOnsetLanes.derive(utterances: $0.utterances, duration: $0.duration) } ?? []
            transcriptionEngine = TranscriptionEngineInfo.load(from: meeting.directory)
            envelope = assets.envelope
            keyPointsWithAnchors = MeetingInspectorState.loadKeyPointsWithAnchors(from: meeting.directory)
        }
    }

    private var readingColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            MeetingHeaderView(
                title: meeting.displayTitle,
                facts: factsLine,
                languageHelp: MeetingFactsLine.languageHelp(transcript?.language ?? ""),
                engineText: transcriptionEngine?.displayText,
                identifier: MeetingReference.identifier(for: meeting.directory),
                isIdentifierCopied: identifierCopied,
                onCopyIdentifier: copyIdentifier
            )
            if let envelope {
                EnvelopeStrip(
                    buckets: envelope.buckets,
                    lanes: lanes,
                    palette: palette,
                    duration: axisDuration,
                    markerSources: EnvelopeMarkerSources(
                        copied: copiedReferenceLineID, highlighted: highlightedUtteranceID,
                        utterances: transcript?.utterances ?? []),
                    focus: focus
                )
                .padding(.top, 16)
                .accessibilityIdentifier("meeting.envelope")
            }
            if let anchoringSummary {
                AnchoringBand(content: AnchoringBandText.content(for: anchoringSummary))
                    .padding(.top, 12)
            }
            if let foldLabel = backchannelFoldLabel {
                BackchannelFoldRow(
                    presentation: FoldPresentation.make(label: foldLabel, expanded: showBackchannel),
                    toggle: { showBackchannel.toggle() }
                )
                .padding(.top, 8)
            }
            transcriptBody
                .padding(.top, 16)
        }
    }

    private var factsLine: String {
        MeetingFactsLine.text(
            start: meeting.startDate(),
            duration: transcript?.duration,
            speakerCount: transcript?.voiceCount,
            calendar: .current)
    }

    private var axisDuration: TimeInterval {
        guard let transcript else { return 0 }
        return transcript.duration > 0 ? transcript.duration : (transcript.utterances.map(\.start).max() ?? 0)
    }

    private var anchoringSummary: AnchoringSummary? {
        AnchoringSummaryCalculator.summary(for: keyPointsWithAnchors ?? [])
    }

    private func copyIdentifier() {
        if MeetingReference.copyIdentifier(of: meeting.directory) { identifierConfirmation.confirm(meeting.id) }
    }

    private func scrollToAnchor(_ chip: AnchorEvidenceChip, using proxy: ScrollViewProxy) {
        guard let target = AnchorScrollTargeting.target(
            forAnchorTimestamp: chip.timestamp,
            provingToken: chip.token,
            in: transcript?.utterances ?? [],
            backchannelVisible: showBackchannel
        ) else { return }

        highlightedUtteranceID = target.utteranceID

        guard target.revealsBackchannel else {
            scroll(to: target.utteranceID, using: proxy)
            return
        }

        showBackchannel = true
        DispatchQueue.main.async {
            scroll(to: target.utteranceID, using: proxy)
        }
    }

    private func scroll(to id: UUID, using proxy: ScrollViewProxy) {
        if reduceMotion {
            proxy.scrollTo(id, anchor: .center)
        } else {
            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
        }
    }

    @ViewBuilder
    private var transcriptBody: some View {
        if let transcript, !transcript.utterances.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(TranscriptTurnGrouping.turns(from: visibleUtterances)) { turn in
                    TranscriptTurnView(
                        turn: turn,
                        meetingDirectory: meeting.directory,
                        highlightedUtteranceID: highlightedUtteranceID,
                        copiedReferenceLineID: copiedReferenceLineID,
                        palette: palette,
                        focus: focus,
                        onReferenceCopied: { lineConfirmation.confirm($0) }
                    )
                }
            }
        } else {
            Text(meeting.hasTranscript ? "Transcription illisible." : "Pas encore de transcription pour cette réunion.")
                .font(.callout)
                .foregroundStyle(AppSurface.secondaryText.color)
        }
    }

    private var backchannelFoldLabel: BackchannelFoldLabel? {
        guard let transcript else { return nil }
        return BackchannelFoldSummary.label(for: transcript.utterances)
    }

    private var visibleUtterances: [Utterance] {
        guard let transcript else { return [] }
        return showBackchannel ? transcript.utterances : transcript.utterances.filter { !$0.isBackchannel }
    }
}
