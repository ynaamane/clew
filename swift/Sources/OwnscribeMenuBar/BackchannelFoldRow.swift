import SwiftUI

struct BackchannelFoldRow: View {
    let presentation: FoldPresentation
    let toggle: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(AppSurface.secondaryText.color)
                    .rotationEffect(.degrees(presentation.chevronDegrees))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: presentation.chevronDegrees)
                    .frame(width: 12)
                Text(presentation.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(AppSurface.secondaryText.color)
                    .lineLimit(1)
                    .fixedSize()
                if !presentation.preview.isEmpty {
                    Text(presentation.preview)
                        .font(.body)
                        .foregroundStyle(AppSurface.secondaryText.color)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .background(AppSurface.quaternaryFill.color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(presentation.accessibilityLabel)
        .accessibilityValue(presentation.accessibilityValue)
        .accessibilityIdentifier("meeting.backchannelToggle")
    }
}
