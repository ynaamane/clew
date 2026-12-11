import SwiftUI

struct TranscriptLineRow: View {
    let utterance: Utterance
    let reference: String
    let isHighlighted: Bool
    let isCopied: Bool
    let focus: LineFocusModel
    let onCopy: () -> Void

    @State private var isHovering = false

    private var isActive: Bool { isHovering || isCopied || isHighlighted }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Button(action: onCopy) {
                Text(utterance.timecode)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(isActive ? AppAccentColor.text.color : AppSurface.secondaryText.color)
                    .frame(width: ReadingMeasure.gutterWidth, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .pointerStyle(.link)
            .help("Copier « \(reference) »")
            .accessibilityIdentifier("meeting.copyReference")

            Text(utterance.text)
                .font(.title3)
                .fontDesign(.serif)
                .lineSpacing(ReadingMeasure.lineSpacing)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, ReadingMeasure.trailingSlotWidth)
                .overlay(alignment: .topTrailing) { trailingSlot }
        }
        .padding(.horizontal, ReadingMeasure.lineInset)
        .padding(.vertical, 2)
        .background(isActive ? AppAccentColor.wash.color : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
            focus.hoverChanged(utterance.id, isHovering: hovering)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LineAccessibility.label(speaker: utterance.speaker, timecode: utterance.timecode, text: utterance.text))
        .accessibilityAction(named: LineAccessibility.copyActionName) { onCopy() }
        .accessibilityIdentifier("meeting.transcriptLine")
    }

    @ViewBuilder
    private var trailingSlot: some View {
        if isCopied {
            Text("Copié")
                .font(.callout.weight(.medium))
                .foregroundStyle(AppAccentColor.text.color)
        } else if isActive {
            Image(systemName: "doc.on.doc")
                .font(.callout)
                .foregroundStyle(AppAccentColor.text.color)
        }
    }
}
