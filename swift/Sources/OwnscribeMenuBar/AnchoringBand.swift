import SwiftUI

struct AnchoringBand: View {
    let content: AnchoringBandContent

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: content.hasUnanchored ? "pin.slash" : "pin")
                .foregroundStyle(content.hasUnanchored ? AppSurface.attention.color : AppSurface.secondaryText.color)
            Text(content.primary)
                .font(.body)
                .foregroundStyle(.primary)
            if let secondary = content.secondary {
                Text("·")
                    .foregroundStyle(AppSurface.secondaryText.color)
                Text(secondary)
                    .font(.body)
                    .foregroundStyle(AppSurface.secondaryText.color)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .background(AppSurface.quaternaryFill.color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .help(content.help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.accessibilityLabel)
        .accessibilityIdentifier("meeting.anchoringBand")
    }
}
