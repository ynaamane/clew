import SwiftUI

struct MeetingInspector: View {
    let meeting: MeetingSummary
    let transcript: TranscriptDocument?
    let onScrollToAnchor: (AnchorEvidenceChip) -> Void

    @Environment(AppState.self) private var appState: AppState?
    @State private var summary: SummaryDocument?
    @State private var keyPointsWithAnchors: [KeyPointWithAnchors]?
    @State private var tracks: [AudioTrackPresence] = []
    @State private var voiceIdentities = MeetingVoiceIdentities(statuses: [:])
    @State private var voiceNotes: [String] = []
    @State private var naming: VoiceNamingRequest?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                summarySections
                voicesSection
                tracksSection
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollContentBackground(.hidden)
        .background(AppSurface.inspector.color)
        .overlay(alignment: .leading) { AppSurface.hairline.color.frame(width: 1) }
        .accessibilityIdentifier("inspector.form")
        .task(id: meeting) {
            summary = loadSummary()
            keyPointsWithAnchors = MeetingInspectorState.loadKeyPointsWithAnchors(from: meeting.directory)
            tracks = AudioTracksPresence.checkTracks(in: meeting.directory)
            voiceIdentities = MeetingVoiceIdentities.load(from: meeting.directory)
            voiceNotes = MeetingVoiceNotes.load(from: meeting.directory)
        }
        .sheet(item: $naming) { request in
            VoiceNamingSheet(
                request: request,
                suggestions: VoiceNaming.suggestions(
                    candidate: request.row.candidate,
                    enrolled: EnrolledSpeakerStore.names(in: HomeDirectory.resolve())),
                onConfirm: { name in
                    naming = nil
                    Task { await appState?.nameVoice(directory: meeting.directory, label: request.row.speaker, name: name) }
                },
                onCancel: { naming = nil })
        }
    }

    @ViewBuilder
    private var summarySections: some View {
        if let summary {
            section(InspectorCopy.summaryTitle, trailing: InspectorCopy.summaryUnverified) {
                Text(summary.prose)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let keyPoints = keyPointsWithAnchors, !keyPoints.isEmpty {
                section(InspectorCopy.keyPointsTitle, trailing: PointsClesCaption.ratioText(for: AnchoringSummaryCalculator.summary(for: keyPoints))) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(keyPoints.enumerated()), id: \.offset) { _, keyPoint in
                            keyPointRow(keyPoint)
                        }
                    }
                }
            }

            section(InspectorCopy.actionsTitle, trailing: nil) {
                if summary.actionItems.isEmpty {
                    Text(InspectorCopy.noActions)
                        .font(.body)
                        .foregroundStyle(AppSurface.secondaryText.color)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(summary.actionItems.enumerated()), id: \.offset) { _, item in
                            Text(item)
                                .font(.body)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        } else {
            section(InspectorCopy.summaryTitle, trailing: nil) {
                Text(InspectorCopy.noSummary)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var voicesSection: some View {
        if let transcript, !transcript.speakers.isEmpty {
            let palette = SpeakerPalette(speakers: transcript.speakers)
            section(InspectorCopy.voicesTitle, trailing: nil) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(voiceNotes, id: \.self) { note in
                        Text(note)
                            .font(.callout)
                            .foregroundStyle(AppSurface.secondaryText.color)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 6)
                    }
                    ForEach(VoiceRow.rows(speakers: transcript.speakers, identities: voiceIdentities)) { row in
                        voiceRow(row, palette: palette)
                    }
                }
            }
        }
    }

    private func voiceRow(_ row: VoiceRow, palette: SpeakerPalette) -> some View {
        HStack(spacing: 8) {
            SpeakerAvatarBadge(speaker: row.speaker, palette: palette)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(.body)
                    .foregroundStyle(.primary)
                if let caption = row.caption {
                    Text(caption)
                        .font(.callout)
                        .foregroundStyle(AppSurface.secondaryText.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if row.canName {
                Button(VoiceCopy.nameButton) { naming = VoiceNamingRequest(row: row) }
                    .disabled(appState?.canRetranscribe == false)
                    .accessibilityIdentifier("voice.name.\(row.speaker)")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private var tracksSection: some View {
        section(InspectorCopy.tracksTitle, trailing: nil) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(AudioTrackRow.rows(from: tracks), id: \.filename) { row in
                    HStack(spacing: 8) {
                        Image(systemName: row.symbolName)
                            .foregroundStyle(row.isAttention ? AppSurface.attention.color : AppSurface.ok.color)
                            .frame(width: 20)
                        Text(row.title)
                            .font(.body)
                            .foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        Text(row.durationText)
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(AppSurface.secondaryText.color)
                    }
                    .padding(.vertical, 4)
                    .help(row.filename)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(row.accessibilityLabel)
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, trailing: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(AppSurface.secondaryText.color)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if let trailing {
                    Text(trailing)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(AppSurface.secondaryText.color)
                }
            }
            content()
        }
    }

    private func keyPointRow(_ keyPoint: KeyPointWithAnchors) -> some View {
        let trailing = KeyPointTrailing.make(for: keyPoint)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(keyPoint.text)
                .font(.body)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            keyPointTrailing(trailing)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func keyPointTrailing(_ trailing: KeyPointTrailing) -> some View {
        switch trailing {
        case .evidence(let chips):
            VStack(alignment: .trailing, spacing: 2) {
                ForEach(chips, id: \.timestamp) { chip in
                    evidenceChip(chip)
                }
            }
        case .unanchored, .unverified:
            if let words = trailing.words {
                HStack(spacing: 4) {
                    if let symbol = trailing.symbolName {
                        Image(systemName: symbol)
                            .foregroundStyle(AppSurface.attention.color)
                    }
                    Text(words)
                        .foregroundStyle(AppSurface.secondaryText.color)
                }
                .font(.callout)
                .fixedSize()
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder
    private func evidenceChip(_ chip: AnchorEvidenceChip) -> some View {
        let utterances = transcript?.utterances ?? []
        switch AnchorScrollTargeting.interactivity(forAnchorTimestamp: chip.timestamp, in: utterances) {
        case .scrollButton:
            AnchorTimecodeButton(timestamp: chip.timestamp, token: chip.token) {
                onScrollToAnchor(chip)
            }
        case .staticText:
            Text(chip.timestamp)
                .font(.callout.monospacedDigit())
                .foregroundStyle(AppSurface.secondaryText.color)
        }
    }

    private func loadSummary() -> SummaryDocument? {
        let homeDir = HomeDirectory.resolve()
        let configURL = homeDir.appendingPathComponent(".config/clew/config.toml")
        return MeetingInspectorState.loadSummary(
            from: meeting.directory,
            configURL: configURL,
            fileManager: FileManager.default
        )
    }
}

private struct AnchorTimecodeButton: View {
    let timestamp: String
    let token: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(timestamp)
                .font(.callout.monospacedDigit())
                .foregroundStyle(isHovering ? AnyShapeStyle(.tint) : AnyShapeStyle(AppSurface.secondaryText.color))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .pointerStyle(.link)
        .help("Aller au passage de « \(token) »")
        .accessibilityLabel("Aller à \(timestamp)")
    }
}

private struct SpeakerAvatarBadge: View {
    let speaker: String
    let palette: SpeakerPalette

    var body: some View {
        Circle()
            .fill(palette.tint(for: speaker).color)
            .overlay {
                Text(SpeakerAvatarStyle.displayLabel(for: speaker))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
    }
}
