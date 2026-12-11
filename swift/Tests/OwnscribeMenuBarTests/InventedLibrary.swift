import Foundation

enum InventedLibrary {
    enum Variant {
        case richestNewest
        case plainNewest
    }

    private struct Line {
        let speaker: String
        let start: Int
        let text: String
    }

    private struct Meeting {
        let daysAgo: Int
        let hour: Int
        let minute: Int
        let slug: String
        let durationMinutes: Int
        let lines: [Line]
        let summary: Summary?
    }

    private struct Summary {
        let prose: String
        let keyPoints: [String]
        let actions: [String]
        let anchors: [String: (timestamp: String, context: String)]
    }

    @discardableResult
    static func build(
        at home: URL,
        now: Date = Date(),
        calendar: Calendar = .current,
        variant: Variant = .richestNewest,
        fileManager: FileManager = .default
    ) -> URL {
        let library = home.appendingPathComponent("clew")
        try? fileManager.removeItem(at: home)
        try? fileManager.createDirectory(at: library, withIntermediateDirectories: true)

        var meetings = catalogue
        if variant == .plainNewest { meetings.append(newest) }

        let folderDate = DateFormatter()
        folderDate.locale = Locale(identifier: "en_US_POSIX")
        folderDate.calendar = calendar
        folderDate.dateFormat = "yyyy-MM-dd"

        for meeting in meetings {
            guard let day = calendar.date(byAdding: .day, value: -meeting.daysAgo, to: now) else { continue }
            let stem = String(format: "%@_%02d%02d", folderDate.string(from: day), meeting.hour, meeting.minute)
            let name = meeting.slug.isEmpty ? stem : "\(stem)_\(meeting.slug)"
            let folder = library.appendingPathComponent(name)
            try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            write(transcript(of: meeting), to: folder.appendingPathComponent("transcript.md"))
            write(engineJSON, to: folder.appendingPathComponent("transcription_engine.json"))
            write(envelopeJSON(seed: meeting.slug.count), to: folder.appendingPathComponent("envelope.json"))
            if let summary = meeting.summary {
                write(summaryMarkdown(summary), to: folder.appendingPathComponent("summary.md"))
                write(summaryJSON(summary), to: folder.appendingPathComponent("summary.json"))
                write(anchorsJSON(summary), to: folder.appendingPathComponent("anchors.json"))
            }
        }
        return home
    }

    private static func write(_ text: String, to url: URL) {
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func timecode(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private static func transcript(of meeting: Meeting) -> String {
        var out = "# Transcript\n\n**Language:** fr\n\n**Duration:** \(timecode(meeting.durationMinutes * 60))\n"
        var current: String?
        for line in meeting.lines {
            if line.speaker != current {
                out += "\n**\(line.speaker)** [\(timecode(line.start))]\n"
                current = line.speaker
            }
            out += "[\(timecode(line.start))] \(line.text)\n"
        }
        return out
    }

    private static func summaryMarkdown(_ summary: Summary) -> String {
        var out = "# Meeting Summary\n\n## Summary\n\(summary.prose)\n\n## Key Points\n"
        out += summary.keyPoints.map { "- \($0)" }.joined(separator: "\n")
        out += "\n\n## Action Items\n"
        out += summary.actions.isEmpty ? "- Aucune mentionnée.\n" : summary.actions.map { "- \($0)" }.joined(separator: "\n") + "\n"
        return out
    }

    private static func summaryJSON(_ summary: Summary) -> String {
        let object: [String: Any] = ["summary": summary.prose, "key_points": summary.keyPoints, "action_items": summary.actions]
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    private static func anchorsJSON(_ summary: Summary) -> String {
        var anchors: [String: [[String: String]]] = [:]
        for (token, evidence) in summary.anchors {
            anchors[token] = [["timestamp": evidence.timestamp, "context": evidence.context]]
        }
        let data = (try? JSONSerialization.data(withJSONObject: ["anchors": anchors], options: [.sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    private static let engineJSON = #"{"engine": "Qwen3-ASR 1.7B · MLX 8 bits", "fallback_used": false}"#

    private static func envelopeJSON(seed: Int) -> String {
        let buckets = (0..<500).map { index -> String in
            let slow = sin(Double(index) / 23.0 + Double(seed))
            let fast = sin(Double(index) / 3.1 + Double(seed) * 0.7)
            let silence = (index > 255 && index < 262) ? 0.05 : 1.0
            let value = max(0.04, min(1.0, (0.45 + 0.25 * slow + 0.2 * fast) * silence))
            return String(format: "%.3f", value)
        }
        return "{\"envelope\": [\(buckets.joined(separator: ", "))]}"
    }

    private static let newest = Meeting(
        daysAgo: 0, hour: 12, minute: 20, slug: "appel-fournisseur-sans-resume", durationMinutes: 6,
        lines: [
            Line(speaker: "Owner", start: 2, text: "Bonjour, je vous appelle au sujet de la livraison de jeudi, vous avez bien reçu le bon de commande ?"),
            Line(speaker: "Owner", start: 41, text: "Parfait, alors je confirme l’adresse et on se rappelle lundi matin."),
        ],
        summary: nil)

    private static let catalogue: [Meeting] = [
        Meeting(
            daysAgo: 0, hour: 11, minute: 30, slug: "revue-plan-de-bascule", durationMinutes: 72,
            lines: richLines,
            summary: Summary(
                prose: "L’équipe passe en revue le plan de bascule de vendredi soir. Trois tables restent à migrer, dont les factures archivées, et le risque principal est la fenêtre de coupure. Les traitements nocturnes tournent jusqu’à deux heures, la bascule peut donc être décalée au samedi matin si le support est prévenu.",
                keyPoints: [
                    "Trois tables restent à migrer avant la bascule, dont les factures archivées",
                    "La fenêtre de coupure de vendredi soir est jugée trop courte",
                    "Les traitements nocturnes tournent jusqu’à deux heures du matin",
                    "La bascule peut être décalée au samedi matin",
                    "Le support doit être prévenu avant le changement de créneau",
                    "Le tableau de suivi est partagé avec toute l’équipe",
                    "Un point de contrôle est prévu lundi pour valider les volumes",
                ],
                actions: ["Prévenir le support du nouveau créneau avant jeudi", "Migrer la table des factures archivées"],
                anchors: [
                    "tables": ("00:27", "il reste trois tables à migrer, dont les factures archivées"),
                    "coupure": ("00:52", "the cutover window. Hugo, you said Friday night is too tight"),
                    "traitements": ("01:08", "the batch jobs run until 2 am"),
                    "samedi": ("01:08", "On peut décaler la bascule au samedi matin"),
                    "support": ("01:41", "je préviens le support"),
                    "tableau": ("00:19", "l’écran avec le tableau de suivi"),
                ])),
        Meeting(
            daysAgo: 0, hour: 9, minute: 15, slug: "test-micro", durationMinutes: 8,
            lines: [
                Line(speaker: "Owner", start: 3, text: "Test micro, un, deux, un deux. Vous m’entendez bien ? Je coupe la caméra pour voir si le débit remonte."),
                Line(speaker: "Owner", start: 190, text: "C’est bon, le son est stable, je relance l’enregistrement complet."),
                Line(speaker: "Owner", start: 402, text: "Dernier essai avec le casque, puis j’arrête."),
            ],
            summary: nil),
        Meeting(
            daysAgo: 1, hour: 16, minute: 40, slug: "point-hebdo-equipe-produit", durationMinutes: 52,
            lines: [
                Line(speaker: "Owner", start: 4, text: "Bonjour à tous, merci d’être là. On a une heure, donc je propose de commencer par les retours clients."),
                Line(speaker: "Camille", start: 31, text: "Trois retours cette semaine, tous sur l’export des factures."),
                Line(speaker: "Owner", start: 60, text: "D’accord."),
                Line(speaker: "Idris", start: 75, text: "Je peux prendre le correctif si on garde le même format de fichier."),
                Line(speaker: "Nina", start: 140, text: "Côté design, j’ai besoin de deux jours pour la maquette de l’écran de synthèse."),
            ],
            summary: Summary(
                prose: "Point hebdomadaire de l’équipe produit: trois retours clients sur l’export, un correctif confié à Idris et une maquette attendue en milieu de semaine.",
                keyPoints: ["Trois retours clients portent sur l’export des factures", "Idris prend le correctif de l’export"],
                actions: ["Livrer le correctif de l’export avant mercredi", "Partager la maquette de synthèse"],
                anchors: ["export": ("00:31", "tous sur l’export des factures"), "correctif": ("01:15", "prendre le correctif")])),
        Meeting(
            daysAgo: 1, hour: 10, minute: 5, slug: "", durationMinutes: 26,
            lines: [
                Line(speaker: "Owner", start: 5, text: "So, quick update on the vendor contract: legal came back with two comments on the renewal clause."),
                Line(speaker: "Sam", start: 48, text: "Understood. Which clause is the blocking one?"),
                Line(speaker: "Owner", start: 70, text: "The notice period, they want ninety days instead of sixty."),
            ],
            summary: nil),
        Meeting(
            daysAgo: 2, hour: 15, minute: 30, slug: "budget-troisieme-trimestre", durationMinutes: 64,
            lines: [
                Line(speaker: "Owner", start: 6, text: "Est-ce qu’on peut passer à la partie budget ? Je n’ai pas encore les chiffres du troisième trimestre."),
                Line(speaker: "Lucie", start: 40, text: "Je les envoie dans l’heure, il manque seulement les frais de déplacement."),
                Line(speaker: "Hugo", start: 95, text: "On avait provisionné vingt mille euros, le réalisé est un peu en dessous."),
            ],
            summary: Summary(
                prose: "Revue du budget du troisième trimestre: les chiffres arrivent dans l’heure, le réalisé est sous la provision initiale.",
                keyPoints: ["Les chiffres du troisième trimestre arrivent dans l’heure", "Le réalisé est inférieur à la provision de vingt mille euros"],
                actions: [],
                anchors: ["chiffres": ("00:06", "les chiffres du troisième trimestre"), "provisionné": ("01:35", "On avait provisionné vingt mille euros")])),
        Meeting(
            daysAgo: 2, hour: 11, minute: 0, slug: "", durationMinutes: 35,
            lines: [
                Line(speaker: "Owner", start: 4, text: "Right, so the main thing I wanted to cover today is the onboarding checklist for the next two hires."),
                Line(speaker: "Nina", start: 52, text: "I would add a short session on the release process, that is where people get lost."),
            ],
            summary: nil),
        Meeting(
            daysAgo: 2, hour: 9, minute: 30, slug: "", durationMinutes: 18,
            lines: [
                Line(speaker: "Owner", start: 3, text: "Salut Hugo, ça va ? Je t’appelle pour caler la démo de vendredi, tu as cinq minutes ?"),
                Line(speaker: "Hugo", start: 28, text: "Oui bien sûr, je suis libre jusqu’à dix heures."),
            ],
            summary: nil),
        Meeting(
            daysAgo: 6, hour: 14, minute: 0, slug: "reprise-du-chantier-migration", durationMinutes: 47,
            lines: [
                Line(speaker: "Owner", start: 5, text: "Je reprends depuis le début, parce que la dernière fois on a perdu du temps sur le périmètre."),
                Line(speaker: "Lucie", start: 44, text: "Le périmètre est figé, il ne reste que la question des archives."),
                Line(speaker: "Hugo", start: 90, text: "Les archives, on peut les migrer en dernier sans bloquer personne."),
            ],
            summary: Summary(
                prose: "Reprise du chantier de migration: le périmètre est figé, les archives seront migrées en dernier.",
                keyPoints: ["Le périmètre de la migration est figé", "Les archives seront migrées en dernier"],
                actions: ["Planifier la migration des archives"],
                anchors: ["figé": ("00:44", "Le périmètre est figé"), "archives": ("01:30", "Les archives, on peut les migrer en dernier")])),
    ]

    private static var richLines: [Line] {
        let substantive: [(String, Int, String)] = [
            ("Owner", 3, "Alors pour la revue du plan de bascule, je propose qu’on regarde d’abord les points qui bloquent encore avant jeudi."),
            ("Owner", 19, "Lucie, tu peux partager l’écran avec le tableau de suivi ?"),
            ("Lucie", 27, "Oui, une seconde. Voilà. Donc côté données, il reste trois tables à migrer, dont les factures archivées."),
            ("Lucie", 52, "The main risk is the cutover window. Hugo, you said Friday night is too tight?"),
            ("Hugo", 68, "Yes, because the batch jobs run until 2 am. On peut décaler la bascule au samedi matin, mais il faut prévenir le support."),
            ("Owner", 101, "OK. Donc on retient samedi 6 h, et je préviens le support dès cet après-midi."),
            ("Lucie", 140, "Pour les factures archivées, je propose de les migrer en dernier, elles ne bloquent pas la mise en service."),
            ("Hugo", 188, "D’accord pour moi, à condition que le contrôle des volumes soit fait avant le changement de créneau."),
            ("Owner", 236, "Très bien, on ajoute un point de contrôle lundi pour valider les volumes migrés."),
            ("Lucie", 300, "Je prépare le script de vérification cette semaine, il comparera les comptes table par table."),
            ("Hugo", 384, "Il faudra aussi tester le retour arrière, au cas où la bascule se passe mal."),
            ("Owner", 450, "Bonne remarque. Combien de temps prend un retour arrière complet ?"),
            ("Hugo", 478, "Environ quarante minutes si les sauvegardes sont à jour."),
            ("Owner", 540, "Donc la fenêtre de samedi matin suffit, même avec un retour arrière."),
            ("Lucie", 700, "On a aussi la question des droits d’accès sur la nouvelle base, je ne l’ai pas encore traitée."),
            ("Owner", 760, "On la met dans les actions, avec Hugo comme relecteur."),
            ("Hugo", 1210, "Les journaux d’audit sont activés, je vous envoie la configuration après la réunion."),
            ("Owner", 1800, "Je résume: samedi 6 h, support prévenu, contrôle lundi, script de vérification cette semaine."),
            ("Lucie", 2400, "Ça me va. Je n’ai pas d’autre point sur les données."),
            ("Hugo", 3000, "Rien de mon côté non plus, on peut conclure."),
            ("Owner", 3600, "Merci à tous, je vous envoie le compte rendu avant ce soir."),
            ("Owner", 4200, "Dernier détail: pensez à fermer vos sessions avant vingt heures vendredi."),
        ]
        let interjections: [(String, Int, String)] = [
            ("Lucie", 14, "Ouais."), ("Hugo", 24, "OK."), ("Hugo", 49, "Mm-hm."), ("Owner", 66, "Voilà."),
            ("Lucie", 97, "D’accord."), ("Hugo", 120, "Ouais."), ("Lucie", 183, "OK."), ("Owner", 231, "Mm-hm."),
            ("Hugo", 296, "Voilà."), ("Lucie", 380, "D’accord."), ("Owner", 475, "Ouais."), ("Hugo", 536, "OK."),
            ("Lucie", 755, "Mm-hm."), ("Hugo", 1795, "Voilà."), ("Lucie", 3595, "D’accord."),
        ]
        return (substantive + interjections)
            .sorted { $0.1 < $1.1 }
            .map { Line(speaker: $0.0, start: $0.1, text: $0.2) }
    }
}
