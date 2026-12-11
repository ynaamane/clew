import AppKit
import SwiftUI

struct LibraryWindow: View {
    static let sceneID = "library"

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(LibraryDefaults.inspectorPresentedKey) private var inspectorPresented = false
    @State private var selectedFilter: LibraryFilter = .all
    @State private var selectedMeeting: MeetingSummary?
    @State private var showBannerDetail = false
    @State private var searchQuery: String = ""
    @State private var meetingDurations: [String: TimeInterval] = [:]
    @State private var meetingPendingDeletion: MeetingSummary?
    @State private var deletionAlert: MeetingDeletionAlert?
    @State private var transcriptCopyConfirmation = CopyConfirmationState<MeetingSummary.ID>()

    private var sections: [LibrarySidebarSection] {
        LibrarySidebar.sections(for: appState.recentMeetings)
    }

    private var shownMeetings: [MeetingSummary] {
        let filtered = selectedFilter.apply(to: appState.recentMeetings)
        return MeetingSearchFilter.filter(filtered, query: searchQuery)
    }

    private var navigationSubtitleText: String {
        let known = shownMeetings.compactMap { meetingDurations[$0.id] }
        return LibraryNavigationSubtitle.text(shownCount: shownMeetings.count, totalCount: appState.recentMeetings.count, knownDurations: known)
    }

    private var processingRow: ProcessingRowState? {
        ProcessingRowState.resolve(phase: appState.phase, activeDirectory: appState.activeMeetingDirectory)
    }

    private var currentTranscriptionModelID: String? {
        TranscriptionModelChoice.configuredID()
    }

    private var transcriptCopied: Bool {
        selectedMeeting.map { transcriptCopyConfirmation.isConfirmed($0.id) } ?? false
    }

    var body: some View {
        NavigationSplitView {
            LibrarySidebarView(sections: sections, selection: $selectedFilter)
        } content: {
            MeetingListColumn(
                meetings: shownMeetings,
                totalCount: appState.recentMeetings.count,
                processing: processingRow,
                selection: $selectedMeeting,
                searchQuery: $searchQuery,
                onDelete: { meetingPendingDeletion = $0 })
                .navigationSplitViewColumnWidth(min: LibraryLayout.list.min, ideal: LibraryLayout.list.ideal, max: LibraryLayout.list.max)
        } detail: {
            detailColumn
        }
        .navigationTitle("Réunions")
        .navigationSubtitle(navigationSubtitleText)
        .tint(AppAccentColor.tintOverride())
        .background(AppSurface.list.color)
        .frame(minWidth: LibraryLayout.minimumWindowWidth, minHeight: LibraryLayout.minimumWindowHeight)
        .focusedSceneValue(\.selectedMeeting, selectedMeeting)
        .toolbar {
            if case .processing(let step, _, let detail) = appState.phase {
                ToolbarItemGroup {
                    Label(ProcessingRowText.toolbarLabel(step: step, detail: detail), systemImage: LibraryToolbarSymbols.processing)
                    Button {
                        appState.cancelProcessing()
                    } label: {
                        Label("Annuler", systemImage: LibraryToolbarSymbols.cancel)
                    }
                    .labelStyle(.iconOnly)
                    .help("Annuler le traitement en cours")
                    .accessibilityIdentifier("library.cancelButton")
                }
                ToolbarSpacer(.fixed)
            }
            if case .failed = appState.phase {
                ToolbarItem {
                    Button {
                        showBannerDetail.toggle()
                    } label: {
                        Label("Erreur", systemImage: LibraryToolbarSymbols.failure)
                    }
                    .labelStyle(.iconOnly)
                    .help("Afficher l’erreur")
                }
                ToolbarSpacer(.fixed)
            }
            ToolbarItemGroup {
                Menu {
                    ForEach(TranscriptionModelChoice.options(including: currentTranscriptionModelID)) { choice in
                        Button {
                            guard let meeting = selectedMeeting else { return }
                            Task { await appState.retranscribe(directory: meeting.directory, modelID: choice.id) }
                        } label: {
                            if choice.id == currentTranscriptionModelID {
                                Label(choice.label, systemImage: LibraryToolbarSymbols.copied)
                            } else {
                                Text(choice.label)
                            }
                        }
                    }
                } label: {
                    Label("Retranscrire", systemImage: LibraryToolbarSymbols.retranscribe)
                }
                .labelStyle(.iconOnly)
                .help("Retranscrire la réunion sélectionnée avec le modèle choisi")
                .disabled(selectedMeeting == nil || !appState.canRetranscribe)
                .accessibilityIdentifier("library.retranscribeMenu")
            }
            ToolbarSpacer(.fixed)
            ToolbarItem {
                Button {
                    guard let meeting = selectedMeeting else { return }
                    if TranscriptClipboard.copyTranscript(of: meeting.directory) { transcriptCopyConfirmation.confirm(meeting.id) }
                } label: {
                    Label(
                        transcriptCopied ? "Copié" : "Copier la transcription",
                        systemImage: transcriptCopied ? LibraryToolbarSymbols.copied : LibraryToolbarSymbols.copy)
                }
                .labelStyle(.iconOnly)
                .help("Copier la transcription complète avec les horodatages")
                .disabled(selectedMeeting?.hasTranscript != true)
                .accessibilityIdentifier("meeting.copyTranscript")
            }
            ToolbarSpacer(.fixed)
            ToolbarItem {
                Button(role: .destructive) {
                    meetingPendingDeletion = selectedMeeting
                } label: {
                    Label("Mettre à la corbeille…", systemImage: LibraryToolbarSymbols.trash)
                }
                .labelStyle(.iconOnly)
                .help("Mettre la réunion sélectionnée (transcription et enregistrements) à la corbeille")
                .disabled(selectedMeeting == nil)
                .accessibilityIdentifier("library.deleteMeetingButton")
            }
            ToolbarSpacer(.flexible)
            ToolbarItem {
                recordButton
                    .help(appState.isRecording ? "Arrêter l’enregistrement" : "Démarrer l’enregistrement")
                    .accessibilityIdentifier("library.recordButton")
            }
            ToolbarSpacer(.fixed)
            ToolbarItem {
                Button {
                    inspectorPresented.toggle()
                } label: {
                    Label(
                        inspectorPresented ? "Masquer l’inspecteur" : "Afficher l’inspecteur",
                        systemImage: LibraryToolbarSymbols.inspector)
                }
                .labelStyle(.iconOnly)
                .help(inspectorPresented ? "Masquer l’inspecteur (⌥⌘0)" : "Afficher l’inspecteur (⌥⌘0)")
                .accessibilityValue(inspectorPresented ? "affiché" : "masqué")
                .disabled(selectedMeeting == nil)
                .accessibilityIdentifier("library.inspectorToggle")
            }
        }
        .confirmationDialog(
            MeetingDeletionPrompt.title(for: meetingPendingDeletion),
            isPresented: Binding(
                get: { meetingPendingDeletion != nil },
                set: { if !$0 { meetingPendingDeletion = nil } }),
            titleVisibility: .visible,
            presenting: meetingPendingDeletion
        ) { meeting in
            Button("Mettre à la corbeille", role: .destructive) {
                confirmDeletion(of: meeting)
            }
            Button("Annuler", role: .cancel) {}
        } message: { _ in
            Text(MeetingDeletionPrompt.message)
        }
        .alert(
            deletionAlert?.title ?? "",
            isPresented: Binding(
                get: { deletionAlert != nil },
                set: { if !$0 { deletionAlert = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deletionAlert?.message ?? "")
        }
        .task {
            appState.refreshRecentMeetings()
            appState.refreshCliAvailability()
            let resolved: MeetingSummary? = LibrarySelection.resolve(current: selectedMeeting, shown: shownMeetings)
            selectedMeeting = resolved
            applyRequestedMeeting()
        }
        .task(id: appState.recentMeetings) {
            let durations = await MeetingFactsLoader.durations(for: appState.recentMeetings)
            guard !Task.isCancelled else { return }
            meetingDurations = durations
        }
        .task(id: transcriptCopyConfirmation) {
            guard transcriptCopied else { return }
            guard await CopyConfirmation.hold() else { return }
            transcriptCopyConfirmation.clear()
        }
        .onChange(of: shownMeetings) { _, newShown in
            let resolved: MeetingSummary? = LibrarySelection.resolve(current: selectedMeeting, shown: newShown)
            selectedMeeting = resolved
        }
        .onChange(of: selectedMeeting) { _, _ in
            transcriptCopyConfirmation.clear()
        }
        .onChange(of: appState.requestedMeetingFolder) { _, _ in
            applyRequestedMeeting()
        }
        .onChange(of: appState.activeMeetingDirectory) { _, activeDirectory in
            if activeDirectory != nil { appState.refreshRecentMeetings() }
        }
        .onChange(of: appState.phase) { _, newPhase in
            if case .failed = newPhase {
                showBannerDetail = true
            }
        }
    }

    private var detailColumn: some View {
        Group {
            if let meeting = selectedMeeting {
                MeetingDetailView(meeting: meeting, inspectorPresented: $inspectorPresented) { detailTopInset }
            } else {
                LibraryEmptyState(
                    hasMeetings: !appState.recentMeetings.isEmpty,
                    hasShownMeetings: !shownMeetings.isEmpty,
                    isRecording: appState.isRecording)
                    .safeAreaInset(edge: .top, spacing: 0) { detailTopInset }
            }
        }
        .frame(minWidth: LibraryLayout.detailMinWidth)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: appState.isRecording)
    }

    private var detailTopInset: some View {
        VStack(spacing: 0) {
            recordingBand
            detailBanner
        }
    }

    @ViewBuilder
    private var recordingBand: some View {
        if case .recording(let startedAt) = appState.phase {
            RecordingBand(
                startedAt: startedAt,
                indicator: appState.muteIndicator,
                micCaptureEnabled: appState.isMicCaptureEnabled)
                .transition(reduceMotion ? .identity : .move(edge: .top).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var detailBanner: some View {
        if let banner = currentBanner, showBannerDetail || banner.severity == .warning {
            InlineBanner(state: banner) {
                appState.dismissFailure()
                showBannerDetail = false
            }
            .padding(12)
        }
    }

    private var recordButtonStyle: RecordButtonPresentation.Style {
        RecordButtonPresentation.style(reduceTransparency: reduceTransparency, increasedContrast: colorSchemeContrast == .increased)
    }

    private var recordButton: some View {
        let button = Button {
            Task { await appState.toggleRecording() }
        } label: {
            Label(appState.isRecording ? "Arrêter" : "Enregistrer", systemImage: RecordButtonPresentation.symbolName(isRecording: appState.isRecording))
        }
        .labelStyle(.titleAndIcon)
        .tint(RecordButtonPresentation.tint(isRecording: appState.isRecording).color)
        return Group {
            switch recordButtonStyle {
            case .glassProminent:
                button.buttonStyle(.glassProminent)
            case .borderedProminent:
                button.buttonStyle(.borderedProminent)
            }
        }
    }

    private var currentBanner: BannerState? {
        BannerState.bannerState(
            phase: appState.phase,
            muteWarning: appState.muteWarning,
            muteIndicator: appState.muteIndicator,
            isCliAvailable: appState.isCliAvailable
        )
    }

    private func applyRequestedMeeting() {
        guard appState.requestedMeetingFolder != nil else { return }
        selectedFilter = .all
        searchQuery = ""
        selectedMeeting = LibrarySelection.resolve(current: selectedMeeting, shown: appState.recentMeetings, requestedFolderName: appState.requestedMeetingFolder)
        appState.consumeRequestedMeeting()
    }

    private func confirmDeletion(of meeting: MeetingSummary) {
        meetingPendingDeletion = nil
        deletionAlert = MeetingDeletionPrompt.alert(for: appState.deleteMeeting(directory: meeting.directory))
    }
}

struct MeetingListColumn: View {
    @Environment(AppState.self) private var appState
    let meetings: [MeetingSummary]
    let totalCount: Int
    let processing: ProcessingRowState?
    @Binding var selection: MeetingSummary?
    @Binding var searchQuery: String
    let onDelete: (MeetingSummary) -> Void

    private var daySections: [DaySection] {
        DayGrouping.sections(meetings: meetings, now: Date(), calendar: .current)
    }

    var body: some View {
        List(selection: $selection) {
            ForEach(daySections) { day in
                Section {
                    ForEach(day.meetings) { meeting in
                        MeetingRowView(meeting: meeting, processing: processing.flatMap { $0.applies(to: meeting) ? $0 : nil })
                            .tag(meeting)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
                            .contextMenu {
                                Button("Copier l’identifiant") {
                                    MeetingReference.copyIdentifier(of: meeting.directory)
                                }
                                Button("Copier la transcription") {
                                    TranscriptClipboard.copyTranscript(of: meeting.directory)
                                }
                                .disabled(!meeting.hasTranscript)
                                Divider()
                                Menu("Retranscrire") {
                                    ForEach(TranscriptionModelChoice.options(including: TranscriptionModelChoice.configuredID())) { choice in
                                        Button(choice.label) {
                                            Task { await appState.retranscribe(directory: meeting.directory, modelID: choice.id) }
                                        }
                                    }
                                }
                                .disabled(!appState.canRetranscribe)
                                Divider()
                                Button(role: .destructive) {
                                    onDelete(meeting)
                                } label: {
                                    Text("Mettre à la corbeille…")
                                }
                            }
                    }
                } header: {
                    Text(day.title)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(AppSurface.secondaryText.color)
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .background(AppSurface.list.color)
        .overlay {
            if let placeholder = LibraryEmptyContent.listPlaceholder(
                totalCount: totalCount, shownCount: meetings.count, searchQuery: searchQuery) {
                ContentUnavailableView(
                    placeholder.title, systemImage: placeholder.symbolName, description: Text(placeholder.message))
            }
        }
        .onDeleteCommand {
            if let selection { onDelete(selection) }
        }
        .accessibilityIdentifier("library.meetingList")
        .searchable(text: $searchQuery, placement: .toolbar, prompt: "Rechercher")
        .accessibilityIdentifier("library.search")
    }
}

private struct LibraryEmptyState: View {
    @Environment(AppState.self) private var appState
    let hasMeetings: Bool
    let hasShownMeetings: Bool
    let isRecording: Bool

    var body: some View {
        let content = LibraryEmptyContent.make(
            hasMeetings: hasMeetings, isRecording: isRecording, hasShownMeetings: hasShownMeetings)
        ContentUnavailableView {
            Label(content.title, systemImage: content.symbolName)
        } description: {
            Text(content.message)
        } actions: {
            if let actionTitle = content.actionTitle {
                Button(actionTitle) {
                    Task { await appState.toggleRecording() }
                }
                .buttonStyle(.borderedProminent)
                .tint(RecordButtonPresentation.tint(isRecording: false).color)
                .accessibilityIdentifier("library.emptyRecordButton")
            }
        }
    }
}
