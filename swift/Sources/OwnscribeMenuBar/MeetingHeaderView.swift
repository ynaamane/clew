import SwiftUI

struct MeetingHeaderView: View {
    let title: String
    let facts: String
    let languageHelp: String?
    let engineText: String?
    let identifier: String
    let isIdentifierCopied: Bool
    let onCopyIdentifier: () -> Void

    private static let truncatedIdentifierLength = 36

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.title2.weight(.semibold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            factsLine
                .padding(.top, 4)
            technicalLine
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var factsLine: some View {
        let text = Text(facts)
            .font(.body.monospacedDigit())
            .foregroundStyle(AppSurface.secondaryText.color)
        if let languageHelp {
            text.help(languageHelp)
        } else {
            text
        }
    }

    private func chip(label: String) -> some View {
        ReferenceChip(identifier: identifier, displayLabel: label, isCopied: isIdentifierCopied, action: onCopyIdentifier)
    }

    @ViewBuilder
    private var engine: some View {
        if let engineText {
            Text(engineText)
                .font(.callout)
                .foregroundStyle(AppSurface.secondaryText.color)
                .lineLimit(1)
                .truncationMode(.tail)
                .accessibilityIdentifier("meeting.transcriptionEngine")
        }
    }

    @ViewBuilder
    private var technicalLine: some View {
        if engineText == nil {
            chip(label: identifier)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    engine
                    Spacer(minLength: 0)
                    chip(label: identifier)
                }
                VStack(alignment: .leading, spacing: 8) {
                    engine
                    chip(label: identifier)
                }
                VStack(alignment: .leading, spacing: 8) {
                    engine
                    chip(label: ReferenceChipLabel.truncated(identifier, max: Self.truncatedIdentifierLength))
                }
            }
        }
    }
}
