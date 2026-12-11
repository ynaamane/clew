import SwiftUI

struct RecordingBand: View {
    let startedAt: Date
    let indicator: MuteIndicator
    let micCaptureEnabled: Bool

    private func content(at now: Date) -> RecordingBandContent {
        RecordingBandContent.make(
            startedAt: startedAt, now: now, indicator: indicator, micCaptureEnabled: micCaptureEnabled, calendar: .current)
    }

    var body: some View {
        TimelineView(.periodic(from: startedAt, by: 1)) { timeline in
            let current = content(at: timeline.date)
            HStack(spacing: 12) {
                Circle()
                    .fill(AppSurface.recordingDot.color)
                    .frame(width: 8, height: 8)
                Text(current.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Text(current.elapsed)
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .fontWidth(.expanded)
                    .foregroundStyle(.primary)
                Spacer(minLength: 12)
                Text(current.since)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(AppSurface.secondaryText.color)
                HStack(spacing: 6) {
                    Image(systemName: current.mic.symbolName)
                        .foregroundStyle(current.mic.needsAttention ? AppSurface.attention.color : Color.primary)
                    Text(current.mic.words)
                        .font(.body.weight(current.mic.needsAttention ? .medium : .regular))
                        .foregroundStyle(.primary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: ReadingMeasure.columnWidth)
            .padding(.horizontal, ReadingMeasure.pageMargin)
            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
            .background {
                AppSurface.content.color
                AppSurface.recordingWash.color
            }
            .overlay(alignment: .bottom) {
                AppSurface.hairline.color.frame(height: 1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(content(at: startedAt).accessibilityLabel)
            .accessibilityValue(current.elapsed)
            .accessibilityAddTraits(.updatesFrequently)
        }
        .accessibilityIdentifier("meeting.recordingBand")
    }
}
