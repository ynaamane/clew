import AppKit
import SwiftUI

struct PopoverRecentRow: View {
    let meeting: MeetingSummary
    let isCopied: Bool
    let onOpen: () -> Void
    let onCopy: () -> Void

    @State private var facts: MeetingTranscriptFacts?
    @State private var isHovering = false

    private var recent: PopoverRecent {
        PopoverRecent.make(meeting: meeting, facts: facts, calendar: .current)
    }

    var body: some View {
        let recent = self.recent
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Button(action: onOpen) {
                    Text(recent.excerpt)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(recent.fullExcerpt)
                .accessibilityLabel("Ouvrir la réunion : \(recent.fullExcerpt)")
                .accessibilityIdentifier("popover.openMeeting")
                Text(recent.timeText)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(AppSurface.secondaryText.color)
                    .frame(minWidth: PopoverLayout.timeColumnWidth, alignment: .trailing)
            }
            HStack(spacing: PopoverLayout.columnGap) {
                chip(recent)
                Spacer(minLength: 0)
                if let duration = recent.durationText {
                    Text(duration)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(AppSurface.secondaryText.color)
                        .frame(minWidth: PopoverLayout.durationColumnWidth, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, PopoverLayout.rowInset)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(isHovering ? AppSurface.quaternaryFill.color : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .onHover { isHovering = $0 }
        .contextMenu {
            Button("Afficher dans le Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([meeting.directory])
            }
            Button("Copier l’identifiant") {
                onCopy()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(recent.accessibilityLabel)
        .accessibilityIdentifier("popover.recentRow")
        .task(id: meeting.transcriptModifiedAt) {
            facts = await MeetingFactsLoader.facts(for: meeting)
        }
    }

    private func chip(_ recent: PopoverRecent) -> some View {
        Button(action: onCopy) {
            HStack(spacing: PopoverChipMetrics.itemSpacing) {
                if isCopied {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(AppSurface.ok.color)
                        .frame(width: PopoverChipMetrics.glyphWidth)
                    Text("Copié")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                } else {
                    Text(recent.chipLabel)
                        .font(.callout.monospaced())
                        .foregroundStyle(isHovering ? Color.primary : AppSurface.secondaryText.color)
                        .lineLimit(1)
                    Image(systemName: "doc.on.doc")
                        .font(.callout)
                        .foregroundStyle(AppSurface.secondaryText.color)
                        .frame(width: PopoverChipMetrics.glyphWidth)
                }
            }
            .padding(.horizontal, PopoverChipMetrics.horizontalPadding)
            .frame(
                width: PopoverChipMetrics.width(idleLabel: recent.chipLabel, copiedLabel: "Copié"),
                height: PopoverChipMetrics.height,
                alignment: .leading)
            .background(isHovering ? AppSurface.quaternaryFill.color : Color.clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.leading, -PopoverChipMetrics.horizontalPadding)
        .pointerStyle(.link)
        .help("Copier « \(recent.folderName) »")
        .accessibilityLabel("Copier l’identifiant \(recent.folderName)")
        .accessibilityIdentifier("popover.copyIdentifier")
    }
}
