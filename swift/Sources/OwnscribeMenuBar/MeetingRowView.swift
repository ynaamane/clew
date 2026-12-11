import SwiftUI

struct MeetingRowView: View {
    let meeting: MeetingSummary
    let processing: ProcessingRowState?
    @Environment(\.backgroundProminence) private var backgroundProminence
    @State private var summaryExcerpt: String?
    @State private var transcriptFacts: MeetingTranscriptFacts?

    private var onEmphasisedSelection: Bool {
        backgroundProminence == .increased
    }

    private var secondaryColor: Color {
        onEmphasisedSelection ? .white : AppSurface.secondaryText.color
    }

    private var anchorState: UnanchoredClaimBadge {
        UnanchoredClaimBadge.state(unanchoredClaimCount: meeting.unanchoredClaimCount)
    }

    private var states: [RowIndicator] {
        RowIndicator.all(isProcessing: processing != nil, anchor: anchorState, actionCount: meeting.actionItemCount)
    }

    private var indicator: RowIndicator? {
        RowIndicator.decide(isProcessing: processing != nil, anchor: anchorState, actionCount: meeting.actionItemCount)
    }

    private var startTime: String? {
        meeting.startDate().map { FrenchDate.time(of: $0, calendar: .current) }
    }

    private var metaText: String {
        MeetingRowMeta.text(time: startTime, duration: transcriptFacts?.duration, speakerCount: transcriptFacts?.speakerCount)
    }

    private var spokenTitle: String {
        guard let processing else { return meeting.displayTitle }
        return [ProcessingRowText.title(step: processing.step), ProcessingRowText.percent(fraction: processing.fraction)]
            .compactMap { $0 }
            .joined(separator: " ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            indicatorColumn
            VStack(alignment: .leading, spacing: 2) {
                titleBlock
                metaLine
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .frame(height: LibraryLayout.rowHeight, alignment: .top)
        .contentShape(Rectangle())
        .help(summaryExcerpt ?? "")
        .accessibilityElement(children: .combine)
        .accessibilityLabel(MeetingRowAccessibility.label(title: spokenTitle, meta: metaText, states: states))
        .task(id: meeting.transcriptModifiedAt) {
            loadSummaryExcerpt()
            transcriptFacts = await MeetingFactsLoader.facts(for: meeting)
        }
    }

    private var indicatorColumn: some View {
        ZStack {
            if let indicator {
                Image(systemName: indicator.symbolName)
                    .font(.callout)
                    .foregroundStyle(indicatorColor(for: indicator))
                    .help(indicator.help)
            }
        }
        .frame(width: LibraryLayout.rowIndicatorWidth, height: 18)
        .accessibilityHidden(true)
    }

    private func indicatorColor(for indicator: RowIndicator) -> Color {
        guard !onEmphasisedSelection else { return .white }
        return indicator.isAttention ? AppSurface.attention.color : AppSurface.secondaryText.color
    }

    @ViewBuilder
    private var titleBlock: some View {
        if let processing {
            VStack(alignment: .leading, spacing: 2) {
                Text(ProcessingRowText.title(step: processing.step))
                    .font(.body)
                    .foregroundStyle(secondaryColor)
                    .lineLimit(1)
                progressLine
            }
        } else {
            Text(meeting.displayTitle)
                .font(.body)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var progressLine: some View {
        if let state = processing {
            HStack(spacing: 8) {
                Group {
                    if let fraction = state.fraction {
                        ProgressView(value: fraction)
                    } else {
                        ProgressView()
                    }
                }
                .progressViewStyle(.linear)
                .tint(secondaryColor)
                .frame(width: LibraryLayout.processingBarWidth)
                if let percent = ProcessingRowText.percent(fraction: state.fraction) {
                    Text(percent)
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(secondaryColor)
                }
            }
        }
    }

    private var metaLine: some View {
        Text(metaText)
            .font(.callout)
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(secondaryColor)
    }

    private func loadSummaryExcerpt() {
        guard meeting.hasSummary, summaryExcerpt == nil else { return }

        let homeDir = HomeDirectory.resolve()
        let configPath = homeDir.appendingPathComponent(".config/clew/config.toml")

        summaryExcerpt = MeetingRowSummary.loadExcerpt(
            from: meeting.directory,
            configURL: configPath
        )
    }
}
