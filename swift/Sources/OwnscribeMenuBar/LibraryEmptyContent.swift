import Foundation

struct LibraryEmptyContent: Equatable {
    let title: String
    let message: String
    let actionTitle: String?
    let symbolName: String

    static func listPlaceholder(totalCount: Int, shownCount: Int, searchQuery: String) -> LibraryEmptyContent? {
        guard totalCount > 0, shownCount == 0 else { return nil }
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            return LibraryEmptyContent(
                title: "Aucun résultat",
                message: "Aucune réunion ne correspond à « \(query) ».",
                actionTitle: nil,
                symbolName: "magnifyingglass")
        }
        return LibraryEmptyContent(
            title: "Aucune réunion dans ce filtre",
            message: "Choisir « Toutes les réunions » dans la barre latérale pour tout afficher.",
            actionTitle: nil,
            symbolName: "line.3.horizontal.decrease.circle")
    }

    static func make(hasMeetings: Bool, isRecording: Bool, hasShownMeetings: Bool = true) -> LibraryEmptyContent {
        if hasMeetings && !hasShownMeetings {
            return LibraryEmptyContent(
                title: "Aucune réunion sélectionnée",
                message: "Modifier la recherche ou le filtre pour afficher des réunions.",
                actionTitle: nil,
                symbolName: "waveform")
        }
        if hasMeetings {
            return LibraryEmptyContent(
                title: "Aucune réunion sélectionnée",
                message: "Choisir une réunion dans la liste pour lire sa transcription.",
                actionTitle: nil,
                symbolName: "waveform")
        }
        if isRecording {
            return LibraryEmptyContent(
                title: "Aucune réunion",
                message: "L’enregistrement est en cours : la transcription et le résumé apparaîtront ici une fois l’enregistrement arrêté.",
                actionTitle: nil,
                symbolName: "waveform")
        }
        return LibraryEmptyContent(
            title: "Aucune réunion",
            message: "Lancer un enregistrement pendant un appel : la transcription et le résumé apparaîtront ici.",
            actionTitle: "Enregistrer",
            symbolName: "waveform")
    }
}
