import SwiftUI

struct InlineBanner: View {
    let state: BannerState
    let onDismiss: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: iconName)
                .font(.title3)
                .foregroundStyle(AppSurface.attention.color)

            if let headline = state.headline {
                VStack(alignment: .leading, spacing: 4) {
                    Text(headline)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.primary)

                    Text(state.message)
                        .font(.callout)
                        .foregroundStyle(.primary)
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(state.message)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if state.isDismissible, let onDismiss {
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(AppSurface.secondaryText.color)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fermer")
                .help("Fermer")
            }
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(AppSurface.content.color)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(AppSurface.bannerFill.color)
        }
        .accessibilityIdentifier("banner")
    }

    private var iconName: String {
        switch state.severity {
        case .error: return "exclamationmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        }
    }
}
