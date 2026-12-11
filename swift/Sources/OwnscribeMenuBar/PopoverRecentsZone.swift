import SwiftUI

struct PopoverRecentsZone: View {
    @Environment(AppState.self) private var appState
    @Environment(\.openWindow) private var openWindow
    @State private var identifierConfirmation = CopyConfirmationState<MeetingSummary.ID>()

    private var daySections: [DaySection] {
        DayGrouping.sections(
            meetings: PopoverRecentsSelection.meetings(
                from: appState.recentMeetings, inFlight: appState.inFlightMeetingDirectories, limit: PopoverLayout.recentLimit),
            now: Date(),
            calendar: .current)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Récentes")
                .font(.callout.weight(.medium))
                .foregroundStyle(AppSurface.secondaryText.color)
                .padding(.horizontal, PopoverLayout.rowInset)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
            if appState.recentMeetings.isEmpty {
                Text("Aucune réunion")
                    .font(.body)
                    .foregroundStyle(AppSurface.secondaryText.color)
                    .padding(.horizontal, PopoverLayout.rowInset)
                    .padding(.vertical, 8)
            } else {
                ForEach(daySections) { day in
                    Text(day.title)
                        .font(.callout)
                        .foregroundStyle(AppSurface.secondaryText.color)
                        .padding(.horizontal, PopoverLayout.rowInset)
                        .padding(.top, 8)
                        .padding(.bottom, 2)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(day.meetings) { meeting in
                        PopoverRecentRow(
                            meeting: meeting,
                            isCopied: identifierConfirmation.isConfirmed(meeting.id),
                            onOpen: { open(meeting) },
                            onCopy: { copy(meeting) })
                    }
                }
            }
        }
        .task(id: identifierConfirmation) {
            guard identifierConfirmation.target != nil else { return }
            guard await CopyConfirmation.hold() else { return }
            identifierConfirmation.clear()
        }
    }

    private func open(_ meeting: MeetingSummary) {
        appState.requestMeeting(folderName: meeting.directory.lastPathComponent)
        openWindow(id: LibraryWindow.sceneID)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func copy(_ meeting: MeetingSummary) {
        if MeetingReference.copyIdentifier(of: meeting.directory) { identifierConfirmation.confirm(meeting.id) }
    }
}
