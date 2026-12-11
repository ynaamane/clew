import SwiftUI

struct ReferenceChip: View {
    let identifier: String
    let displayLabel: String
    let isCopied: Bool
    let action: () -> Void

    private var width: CGFloat {
        ChipMetrics.width(idleLabel: displayLabel, copiedLabel: ReferenceChip.copiedTitle)
    }

    static let copiedTitle = "Copié"

    var body: some View {
        Button(action: action) {
            HStack(spacing: ChipMetrics.itemSpacing) {
                if isCopied {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(AppSurface.ok.color)
                        .frame(width: ChipMetrics.glyphWidth)
                    Text(ReferenceChip.copiedTitle)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                } else {
                    Text(displayLabel)
                        .font(.callout.monospaced())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .accessibilityIdentifier("meeting.identifier")
                    Image(systemName: "doc.on.doc")
                        .font(.callout)
                        .foregroundStyle(AppSurface.secondaryText.color)
                        .frame(width: ChipMetrics.glyphWidth)
                }
            }
            .padding(.leading, ChipMetrics.leadingPadding)
            .padding(.trailing, ChipMetrics.trailingPadding)
            .frame(width: width, height: ChipMetrics.height, alignment: .leading)
            .background(AppSurface.quaternaryFill.color, in: RoundedRectangle(cornerRadius: ChipMetrics.cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: ChipMetrics.cornerRadius, style: .continuous)
                    .strokeBorder(AppSurface.hairline.color)
            }
            .contentShape(RoundedRectangle(cornerRadius: ChipMetrics.cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .help("Copier « \(identifier) »")
        .accessibilityLabel("Copier l’identifiant \(identifier)")
        .accessibilityIdentifier("meeting.copyIdentifier")
    }
}
