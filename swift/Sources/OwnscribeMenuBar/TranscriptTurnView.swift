import SwiftUI

struct TranscriptTurnView: View {
    let turn: TranscriptTurn
    let meetingDirectory: URL
    let highlightedUtteranceID: UUID?
    let copiedReferenceLineID: UUID?
    let palette: SpeakerPalette
    let focus: LineFocusModel
    let onReferenceCopied: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            speakerHeader
            ForEach(turn.utterances) { utterance in
                TranscriptLineRow(
                    utterance: utterance,
                    reference: MeetingReference.reference(for: utterance, in: meetingDirectory),
                    isHighlighted: LineHighlightDecision.isHighlighted(lineID: utterance.id, highlightedID: highlightedUtteranceID),
                    isCopied: copiedReferenceLineID == utterance.id,
                    focus: focus,
                    onCopy: { copyReference(of: utterance) }
                )
                .contextMenu {
                    Button(LineAccessibility.copyActionName) {
                        copyReference(of: utterance)
                    }
                }
                .id(utterance.id)
            }
        }
    }

    private func copyReference(of utterance: Utterance) {
        if MeetingReference.copyReference(of: utterance, in: meetingDirectory) { onReferenceCopied(utterance.id) }
    }

    private var speakerHeader: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(palette.tint(for: turn.speaker).color)
                Text(SpeakerAvatarStyle.displayLabel(for: turn.speaker))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
            Text(SpeakerDisplay.name(for: turn.speaker))
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
        }
        .padding(.leading, ReadingMeasure.lineInset + ReadingMeasure.gutterWidth)
        .frame(height: 28)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
