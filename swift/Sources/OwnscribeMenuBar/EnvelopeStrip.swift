import SwiftUI

enum EnvelopeLayout {
    static let initialsWidth: CGFloat = 36
    static let initialsGap: CGFloat = 8
    static let markerLabelBand: CGFloat = 20
    static let barsHeight: CGFloat = 56
    static let barsToLanes: CGFloat = 12
    static let lanePitch: CGFloat = 16
    static let laneHeight: CGFloat = 12
    static let laneMarkWidth: CGFloat = 3
    static let lanesToAxis: CGFloat = 8
    static let tickHeight: CGFloat = 4
    static let tickLabelBand: CGFloat = 18

    static func lanesTop() -> CGFloat { markerLabelBand + barsHeight + barsToLanes }

    static func axisTop(laneCount: Int) -> CGFloat {
        lanesTop() + CGFloat(laneCount) * lanePitch + (laneCount > 0 ? lanesToAxis - (lanePitch - laneHeight) : 0)
    }

    static func height(laneCount: Int, hasAxis: Bool) -> CGFloat {
        let withLanes = axisTop(laneCount: laneCount)
        return hasAxis ? withLanes + tickHeight + tickLabelBand : withLanes
    }
}

struct EnvelopeStrip: View {
    let buckets: [Double]
    let lanes: [SpeakerLane]
    let palette: SpeakerPalette
    let duration: TimeInterval
    let markerSources: EnvelopeMarkerSources
    let focus: LineFocusModel

    private var hasAxis: Bool { !TimeAxis.ticks(duration: duration).isEmpty }

    var body: some View {
        HStack(alignment: .top, spacing: EnvelopeLayout.initialsGap) {
            laneInitials
            ZStack(alignment: .topLeading) {
                EnvelopeCanvas(buckets: buckets, lanes: lanes, palette: palette, duration: duration)
                EnvelopeMarkerOverlay(
                    sources: markerSources, focus: focus, duration: duration,
                    laneCount: lanes.count, hasAxis: hasAxis)
            }
        }
        .frame(height: EnvelopeLayout.height(laneCount: lanes.count, hasAxis: hasAxis), alignment: .top)
        .padding(.leading, ReadingMeasure.lineInset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            EnvelopeAccessibility.label(
                duration: duration, speakers: lanes.map(\.speaker),
                markerTimecode: EnvelopeMarker.resolve(
                    hovered: nil, copied: markerSources.copied, highlighted: markerSources.highlighted,
                    utterances: markerSources.utterances, duration: duration)?.timecode))
    }

    private var laneInitials: some View {
        VStack(alignment: .trailing, spacing: EnvelopeLayout.lanePitch - EnvelopeLayout.laneHeight) {
            ForEach(lanes, id: \.speaker) { lane in
                Text(SpeakerAvatarStyle.displayLabel(for: lane.speaker))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .frame(width: EnvelopeLayout.initialsWidth, height: EnvelopeLayout.laneHeight, alignment: .trailing)
            }
        }
        .padding(.top, EnvelopeLayout.lanesTop())
    }
}

private struct EnvelopeCanvas: View {
    let buckets: [Double]
    let lanes: [SpeakerLane]
    let palette: SpeakerPalette
    let duration: TimeInterval

    var body: some View {
        Canvas { context, size in
            drawBars(in: &context, size: size)
            drawLanes(in: &context, size: size)
            drawAxis(in: &context, size: size)
        }
    }

    private func drawBars(in context: inout GraphicsContext, size: CGSize) {
        let bars = EnvelopeGeometry.reduce(buckets: buckets, to: EnvelopeGeometry.barCount(forWidth: size.width))
        guard !bars.isEmpty else { return }
        let pitch = size.width / CGFloat(bars.count)
        let width = min(EnvelopeGeometry.barWidth, pitch * 0.7)
        let centre = EnvelopeLayout.markerLabelBand + EnvelopeLayout.barsHeight / 2
        let shading = GraphicsContext.Shading.color(AppSurface.envelope.color)
        for (index, amplitude) in bars.enumerated() {
            let height = max(2, CGFloat(min(1, max(0, amplitude))) * EnvelopeLayout.barsHeight)
            let rect = CGRect(x: CGFloat(index) * pitch + (pitch - width) / 2, y: centre - height / 2, width: width, height: height)
            context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: shading)
        }
    }

    private func drawLanes(in context: inout GraphicsContext, size: CGSize) {
        for (index, lane) in lanes.enumerated() {
            let top = EnvelopeLayout.lanesTop() + CGFloat(index) * EnvelopeLayout.lanePitch
            let shading = GraphicsContext.Shading.color(palette.fill(for: lane.speaker).color)
            for onset in lane.onsets {
                let x = min(max(0, onset * size.width - EnvelopeLayout.laneMarkWidth / 2), size.width - EnvelopeLayout.laneMarkWidth)
                let rect = CGRect(x: x, y: top, width: EnvelopeLayout.laneMarkWidth, height: EnvelopeLayout.laneHeight)
                context.fill(Path(roundedRect: rect, cornerRadius: EnvelopeLayout.laneMarkWidth / 2), with: shading)
            }
        }
    }

    private func drawAxis(in context: inout GraphicsContext, size: CGSize) {
        let ticks = TimeAxis.ticks(duration: duration, maxCount: TimeAxis.maxCount(forWidth: size.width))
        guard !ticks.isEmpty else { return }
        let top = EnvelopeLayout.axisTop(laneCount: lanes.count)
        let ink = AppSurface.secondaryText.color
        for (index, tick) in ticks.enumerated() {
            let x = CGFloat(tick.fraction) * size.width
            var mark = Path()
            mark.move(to: CGPoint(x: x, y: top))
            mark.addLine(to: CGPoint(x: x, y: top + EnvelopeLayout.tickHeight))
            context.stroke(mark, with: .color(ink), lineWidth: 1)

            let label = context.resolve(Text(tick.label).font(.callout.monospacedDigit()).foregroundStyle(ink))
            let anchor: UnitPoint = index == 0 ? .topLeading : (index == ticks.count - 1 && tick.fraction > 0.97 ? .topTrailing : .top)
            let labelX = anchor == .topTrailing ? size.width : x
            context.draw(label, at: CGPoint(x: labelX, y: top + EnvelopeLayout.tickHeight + 1), anchor: anchor)
        }
    }
}

struct EnvelopeMarkerSources: Equatable {
    let copied: UUID?
    let highlighted: UUID?
    let utterances: [Utterance]
}

private struct EnvelopeMarkerOverlay: View {
    let sources: EnvelopeMarkerSources
    let focus: LineFocusModel
    let duration: TimeInterval
    let laneCount: Int
    let hasAxis: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var marker: EnvelopeMarker? {
        EnvelopeMarker.resolve(
            hovered: focus.hovered, copied: sources.copied, highlighted: sources.highlighted,
            utterances: sources.utterances, duration: duration)
    }

    var body: some View {
        GeometryReader { geometry in
            if let marker {
                let x = CGFloat(marker.fraction) * geometry.size.width
                let labelWidth: CGFloat = 44
                let anchor = MarkerPlacement.labelAnchor(x: x, width: geometry.size.width, labelWidth: labelWidth)
                ZStack(alignment: .topLeading) {
                    Capsule()
                        .fill(AppAccentColor.color)
                        .frame(width: 2, height: EnvelopeLayout.lanesTop() + CGFloat(laneCount) * EnvelopeLayout.lanePitch - EnvelopeLayout.markerLabelBand + 8)
                        .offset(x: x - 1, y: EnvelopeLayout.markerLabelBand - 8)
                    Circle()
                        .fill(AppAccentColor.color)
                        .frame(width: 7, height: 7)
                        .offset(x: x - 3.5, y: EnvelopeLayout.markerLabelBand - 11.5)
                    Text(marker.timecode)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(AppAccentColor.text.color)
                        .frame(width: labelWidth, alignment: anchor == .trailing ? .leading : .trailing)
                        .offset(x: anchor == .trailing ? x + MarkerPlacement.labelGap : x - MarkerPlacement.labelGap - labelWidth, y: 0)
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: marker)
            }
        }
        .allowsHitTesting(false)
    }
}
