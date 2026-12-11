import SwiftUI

struct PopoverNotice: View {
    let headline: String?
    let detail: String

    private var spoken: String {
        [headline, detail].compactMap { $0 }.joined(separator: " ")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppSurface.attention.color)
                .accessibilityHidden(true)
            Group {
                if let headline {
                    Text("\(Text(headline).fontWeight(.semibold)) \(detail)")
                } else {
                    Text(detail)
                }
            }
            .font(.body)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(AppSurface.bannerFill.color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spoken)
    }
}
