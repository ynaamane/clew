# TODO — meeting-scribe

## 11 décembre — après la v0.14.0

- [x] Lot du 26–27 novembre validé au tour 2 (relecteur et testeur indépendants), poussé sur `main` et publié en release v0.14.0 avec `Clew.app.zip`. App installée et relancée le 11/12, aucun enregistrement depuis.
- [ ] Mutant survivant dans `MuteOwnership.ownsMute` : retirer `if hardwareReadback == true { return true }` laisse `MuteHardwareTruthTests` au vert (13 tests, 0 échec). Cas non couvert : micro coupé hors de l'app, puis un « Réactiver » que l'appareil refuse. Sans cette clause, l'app perd la main et le micro peut rester coupé à la sortie. Écrire le test sans matériel (les deux captures injectées), le voir rouge sur ce mutant.
- [ ] D8 (voir « D8 non fait » au 27 novembre, tranche 2) : cas relevé au tour 2. `engine = "qwen_mlx"` sans `model` fait afficher « Unknown Qwen model large-v3 » par `_create_transcriber`, puis sortie en 1, **après** l'enregistrement ; `model = "qwen3-asr-1.7b"` sans `engine` lance WhisperX avec un nom de modèle Qwen. Réglages Swift montre alors le premier cas comme Qwen 0.6B. Piste inchangée : modèle par défaut relatif au moteur.
- [ ] `clew search` affiche un « - » nu comme locuteur des lignes non attribuées (296 lignes sur 452 dans la réunion la plus récente au 27/11, mesure du testeur). Le MCP et l'index expliquent ce que veut dire « non attribué », pas la sortie CLI.
- [ ] `SpeakerPalette.fill` (`SpeakerAvatarStyle.swift`) colore une voix `Voix N` comme une personne nommée ; le plan voulait un fond neutre avec le numéro. Seuls Moi et Inconnu sont neutres. Non regardé dans l'app.
- [ ] `docs/demo-app.gif` montre le design d'août (dont la ligne « Enrôler… » retirée) : retiré du README le 11/12. Un nouveau GIF passe par le processus design (`hig-foundations`, `unslop`, 2–3 variantes, revue visuelle) avec des données inventées, jamais la vraie bibliothèque.
- [ ] Non vérifié au 11/12 :
  - la vraie fenêtre installée (`capture.sh` : aucune fenêtre à l'écran) ;
  - `MicCapture` (moteur créé au démarrage, ordre d'arrêt) sur un vrai enregistrement ;
  - la diarisation réelle (pas de modèle pyannote, le proxy bloque huggingface.co) ;
  - les lignes d'écho jamais réécoutées. Mesure du builder au tour 2 : sur 2 556 lignes écartées dans 27 réunions, la corrélation des courbes de volume micro et système a une médiane de 0,92, contre 0,22 pour un témoin décalé de 45 à 180 s et 0,42 pour les lignes « Moi » gardées. 34 lignes (1,3 %) passent sous 0,5. Environ 34 % des lignes « Moi » gardées dépassent 0,7, signe d'un écho encore manqué.

## 27 novembre — bibliothèque, suppression et textes de l'app (groupe swift-app)

- [x] « N voix » : une réunion dont la piste système n'a jamais été séparée (un « Inconnu » dans le transcript) n'affiche plus aucun nombre, ni dans la ligne de la liste, ni dans l'en-tête (`TranscriptDocument.voiceCount` est `Int?`). Mesuré en lecture seule sur les 58 transcripts de `~/clew` avec les vraies sources compilées : 30 réunions « Moi + Inconnu » (affichées « 2 voix » avant) n'affichent plus de nombre ; « Moi » seul reste « 1 voix » ; les groupes `Intervenant X` d'anciens transcripts restent comptés (ce sont des groupes distincts de la diarisation d'alors).
- [x] Fenêtre Réglages en français (vouvoiement/infinitif, apostrophes `’`), plus de `String(describing: error)` : `FailureWording.Context.settingsSave`. Les trois fichiers hors garde (`SettingsView`, `BannerState`, `MeetingTrash`) sont dans les deux gardes de copie, avec les motifs anglais et le tutoiement en plus.
- [x] Barre d'outils de la Bibliothèque : plus d'étape brute (`transcribing`) quand le détail est effacé par la mise à jour suivante.
- [x] « Enrôler… » : la ligne inerte était déjà retirée (tranche 2). Le filtre `.speaker` reste, volontairement : `LibrarySidebarTests` le garde comme point d'accroche d'un futur filtre par personne.
- [x] Dossier `_2` (même minute) : titré par l'heure comme un dossier sans nom, jamais « 2 » ; `_2_nom` donne « Nom ».
- [x] Liste vide à cause d'une recherche ou d'un filtre : « Aucun résultat » / « Aucune réunion dans ce filtre » dans la liste, message adapté dans la colonne de détail, et la sélection suit ce que la liste montre (avant, un filtre vide faisait sélectionner la réunion la plus récente, absente de la liste).
- [x] Le store ne liste plus un dossier hors format de réunion (`INDEX-notes`, `scribe_selftest_*`) ni un dossier vide ou ne contenant que des fichiers cachés.
- [x] Suppression : un `*.tmp.wav` orphelin (plantage, arrêt brutal) ne verrouille plus la réunion à vie. Un fichier temporaire ou un audio sans transcription modifié depuis moins de 2 minutes (même fenêtre que `clew delete`) refuse la suppression, avec une phrase de sortie ; au-delà, la réunion part à la Corbeille. Un âge illisible ou daté du futur compte comme récent. L'enregistrement que l'app fait elle-même reste refusé quel que soit l'âge.
- [ ] Écart assumé avec `clew delete` : la garde « sans transcription et modifié depuis moins de 2 heures » (`_busy_reason`) n'est pas portée. L'app connaît ses propres traitements (`busyDirectories`) et la garde de 2 h empêcherait de supprimer une réunion dont la transcription vient d'échouer. `clew delete --force` ne retire toujours pas un `*.tmp.wav` orphelin (`library.py`, `_in_progress_reason` ignore `force`) : le message dit de le supprimer à la main.
- [x] Une transcription qui échoue après avoir écrit son transcript rafraîchit la Bibliothèque (avant, seul le succès le faisait). Les phases se chevauchant (deux traitements, un enregistrement pendant un traitement) sont déjà réglées par `pipelineSettlement` (groupe recording-mute) ; relues et mutées ici.
- [ ] Reste, non regardé dans une vraie fenêtre : l'état vide de la liste (`ContentUnavailableView` en `overlay` d'une `List`), le libellé de la barre d'outils pendant un traitement, la fenêtre Réglages en français (largeur 380 pt : les nouveaux libellés sont plus longs).
- [ ] Un échec de démarrage d'enregistrement pendant qu'un traitement tourne écrase la phase `.processing` par `.failed` : « Annuler » disparaît jusqu'à la fin du traitement. Volontaire pour l'instant (l'erreur de démarrage doit être vue).
- [ ] La recherche ne porte que sur le titre et la date, pas sur le contenu des transcriptions.

## 27 novembre — enregistrement, micro et sortie de l'app (groupe recording-mute)

- [x] Quitter après un « Réactiver » refusé ne laisse plus le micro coupé. `appOwnsMute` (l'app a-t-elle coupé le matériel ?) est suivi à part de l'indicateur (`MuteOwnership`). Une coupure acceptée par l'appareil mais non relisible est restaurée à la sortie. Un « Réactiver » refusé reste affiché « Coupure non confirmée » et le geste suivant réessaie l'unmute au lieu de demander un mute. « Quitter Clew » relit le matériel, réessaie 3 fois et affiche une alerte en français si le micro reste coupé (avant : une ligne anglaise sur stderr).
- [x] L'état de coupure est relu au matériel à chaque bascule, au démarrage d'un enregistrement et à l'ouverture de la pastille. Une coupure non confirmée est reportée sur le micro du nouvel enregistrement.
- [x] Démarrage raté : le micro déjà lancé, la capture système (tap + agrégat), les fichiers `.tmp.wav`, l'éventuel `recording.wav` partiel et le dossier de réunion vide sont retirés (`RecordingController.abandonFailedStart`, `AppState`). Avant, un refus de permission laissait un dossier fantôme dans la bibliothèque (tout dossier du répertoire de sortie est une réunion). `MicCapture` crée son `AVAudioEngine` au démarrage réel seulement : construire un `MicCapture` ne prend plus le périphérique d'entrée, d'où les tests sans matériel (`HardwareFreeMic`). `MicCapture.stop()` garde l'ordre d'origine : tap retiré, moteur arrêté, puis fichier relâché.
- [x] Double activation d'« Enregistrer » : une seule capture (`isStarting` dans `RecordingController`, `isStartingRecording` dans `AppState`).
- [x] Une transcription qui finit ou échoue pendant un autre enregistrement rafraîchit la bibliothèque ; l'échec est retenu puis montré quand le travail est fini (`AppState.pipelineSettlement`). « Annuler » atteint tous les processus en cours (`inFlightRunners`), même après un `refreshCliAvailability()`.
- [x] Quitter l'app pendant un enregistrement (bouton, Cmd+Q, SIGTERM, SIGINT) arrête et fusionne les pistes avant de partir (`finalizeRecordingOnQuit`). Avant, un WAV jamais relâché gardait un en-tête à 0 trame et toute la réunion était perdue. Une transcription lancée par l'app survit à l'app : `JsonProgress` ignore un stderr fermé (et redirige le descripteur vers `/dev/null`), et le stdout du processus fils va à `/dev/null` (personne ne le lisait : tube plein à 64 Ko, puis `BrokenPipeError` au premier `click.echo` après l'écriture du transcript, donc ni résumé ni titre). `swift/build-app.sh` refuse de tuer l'app installée tant qu'un `*.tmp.wav` existe ou qu'une commande `clew` tourne (`scripts/live-work-guard.sh`, `FORCE_QUIT=1` pour passer outre).
- [ ] Récupération au lancement des `*.tmp.wav` orphelins (SIGKILL, plantage, coupure de courant) : non faite. L'audio est sur le disque mais l'en-tête WAV annonce 0 trame (mesuré : 1 924 096 octets pour 5 s, `afinfo` 0 s, `AVAudioFile.length == 0`). Piste : réparer l'en-tête sur une copie (parcourir les chunks jusqu'à `data`, longueur = taille du fichier moins le décalage), déduire le décalage entre pistes des dates de création des deux fichiers, fusionner vers `recording.wav`, jamais en place.
- [ ] Pas d'écouteur CoreAudio sur `kAudioDevicePropertyMute` ni sur l'entrée par défaut : l'indicateur peut rester faux tant que l'utilisateur ne fait rien. Le test `testAMuteLiftedBehindTheAppsBackUpdatesTheIndicatorWithoutAnyUserAction` est ignoré, avec sa raison (rien ne prouve un écouteur sans matériel).
- [ ] Sorties par Cmd+Q et par signal : si le micro reste coupé, seuls `[MUTE_NOT_RESTORED]` sur stderr et un `fault` OSLog le disent (une alerte modale bloquerait la fermeture de session et le `pkill` de `build-app.sh`). Seul le bouton « Quitter Clew » affiche l'alerte.
- [ ] Non vérifié dans la vraie app, rien n'ayant été installé : la pastille se rafraîchit-elle à chaque ouverture (`.task` d'un `MenuBarExtra`), `CoreAudioTapCapture.stop()` après un `start()` interrompu (lu et jugé idempotent sur le tap, l'agrégat et l'IOProc, jamais exécuté), l'alerte « Le micro reste coupé » dans la vraie fenêtre.

## 27 novembre — voix sans modèle, tranche 2 (« L0 »)

- [x] Voix sans nom stables : `Voix 1..N` par réunion, dans l'ordre de première prise de parole (`matching.resolve_clusters`), jamais `Unknown-N`. Trois bandes autour du seuil 0,65 (marge 0,05) : nommée à partir de 0,70 ; entre 0,60 et 0,70, « Ressemble à X · à confirmer » (candidat enregistré, jamais écrit dans le transcript) ; en dessous, inconnue. Pas de registre entre réunions (décision D7).
- [x] `speaker_embeddings.json` en version 2 (`identities` par groupe : libellé, statut, nom, score, candidat) ; les fichiers v1 restent lisibles. `enroll-cluster` accepte `Voix N` ou l'id brut `SPEAKER_NN` (il échouait dès qu'un groupe était renommé). Nouvelle commande `clew name-voice <dossier> --label "Voix 2" --name ...` : enrôle le vecteur déjà stocké, réécrit seulement les en-têtes de ce libellé, refuse Owner, Moi, Inconnu et Voix N.
- [x] App : `SpeakerKind` (Moi, Inconnu, Voix N, ancien `Unknown-N` affiché « Voix N » non nommable, nom). L'inspecteur liste les voix avec légende et bouton « Nommer… » ; réglage « Reconnaissance des voix » (interrupteur `[diarization] enabled`, état du modèle, jeton) ; « Enrôler… » retiré de la barre latérale ; « N voix » ne compte plus Inconnu.
- [x] Écho des haut-parleurs dans le micro : une ligne du micro d'au moins 4 mots, couverte à 70 % par ce que la piste système dit à ±6 s, avec la piste système au moins 1,5 fois plus forte, sort du transcript et va dans `mic_bleed.json` (jamais perdue). L'inspecteur dit combien. Premières vraies réunions du 27/11 : 59 lignes écartées (498 s, sur 12:18) et 203 lignes (775 s, sur 16:28), rapport d'énergie système/micro entre 2,0 et 4,4. **Pas réécouté** : à vérifier à l'oreille que ce sont bien des voix distantes et pas celle de l'utilisateur ; les seuils (0,7 / 1,5 / 6 s) viennent de comptages agrégés, sans vérité terrain.
- [x] `transcription_engine.json` : `voices.status` (`off`, `no_token`, `model_missing`, `ok`) et `mic_only` (piste système active sur moins de 5 % des fenêtres de 0,5 s). L'inspecteur dit pourquoi les voix ne sont pas distinguées au lieu d'un « Inconnu » muet. Piste illisible = pas de drapeau, jamais « silencieuse ».
- [ ] **Attend un modèle : rien n'est installé** (ni pyannote ni embeddings ; `[diarization] enabled = false`, pas de jeton ; huggingface.co est redirigé par le proxy d'entreprise). L'utilisateur lance une fois `HF_TOKEN=hf_... bash scripts/setup-voice-models.sh` hors passerelle, puis active « Distinguer les voix » dans Réglages. Non mesuré, tant que le modèle n'est pas là : le seuil 0,65 (calibré sur N=1), la marge 0,05, la durée de diarisation CPU sur 60 min, et le chargement du snapshot par chemin local (`model_name=<snapshot>`) avec la vraie bibliothèque. Aucune exécution pyannote réelle n'a jamais eu lieu dans ce dépôt. Le script ne fige pas de révision : à figer après le premier téléchargement.
- [ ] Après installation : rétro-remplissage des anciennes réunions (commande lancée par l'app sur l'audio conservé, jamais depuis le terminal), diarisation de la piste micro pour les réunions en salle (aujourd'hui tout ce que le micro entend reste « Moi »), test réel gaté (`say -v`, deux voix).
- [ ] D8 non fait : le défaut du dataclass reste `whisperx`. `TranscriptionConfig.model` (`large-v3`) est partagé avec WhisperX : passer le moteur par défaut à `qwen_mlx` donnerait `qwen3-asr-1.7b` comme modèle Whisper à un `config.toml` qui dit `engine = "whisperx"` sans `model`, et un clone neuf n'a pas le venv Qwen. Seuls 4 tests rougissent, ce qui ne voit pas ce risque. Piste : modèle par défaut relatif au moteur.
- [ ] Un meeting dont la piste système est silencieuse (59 min tout en « Owner » le 25/11) est signalé « Micro seul », jamais ré-étiqueté : une dictée seule est légitimement toute en « Moi ».
- [ ] Non regardé dans la vraie fenêtre : le rendu hors écran de l'inspecteur (voix avec légende, bouton « Nommer… », notes) a été lu, pas l'app installée. Nit lu dans ce rendu : « · à confirmer » passe seul à la ligne dans l'inspecteur étroit.
- [x] Les trois fichiers de PID `51909`, `51971`, `52024` à la racine du dépôt ont été supprimés par la lead le 2026-11-27 (refusé à l'agent).
- [x] Publication (D5) : originaux archivés dans `private/` (exclu de Git par `.git/info/exclude`) ; HANDOFF, TODO, LESSONS_LEARNED, NOTES, PUBLICATION_CHECKLIST et APP_TEST anonymisés (rôles au lieu de prénoms, moteur cloud d'entreprise « retiré », chemins en `~`) ; prénoms de collègues retirés des tests. Garde-fou permanent : `bash scripts/publication-gate.sh` (étape de `check.sh`, `tests/test_publication_gate.py`, 29 mutants tués) ; les termes employeur vivent dans `private/publication-gate-patterns.txt` (hors Git), les prénoms viennent de la bibliothèque `~/clew`.

## 26 novembre — moteur cloud et attribution des noms par LLM retirés (tranche 1)

- [x] Moteur cloud retiré de l'app et du dépôt : transcriber, worker, secours automatique, config, option `reprocess`, réglages Swift, docs. Un ancien `config.toml` se charge : un moteur inconnu devient `qwen_mlx` / `qwen3-asr-1.7b`, avec une ligne d'avertissement sur stderr.
- [x] Passe LLM d'attribution des noms retirée (`label-speakers`, `[speaker_labeling]`, bouton « Attribuer les voix »). Les anciens `speaker_labels.json` restent lisibles : drapeau `names_attributed_by_llm` côté bibliothèque et MCP, avertissement à la copie.
- [ ] Les sections d'octobre plus bas décrivent ces moteurs retirés : les épurer ou les sortir de Git avant de pousser (décision D5 de la lead).
- [ ] Hors dépôt, à retirer à la main par l'utilisateur : le venv et le fichier d'identifiants du moteur retiré, le bundle CA dans `~/.config/clew/`, deux sections orphelines du `config.toml`.
- [ ] Le bouton « Attribuer les voix » a disparu sans remplaçant : la reconnaissance des voix par l'audio (tranche 2) le remplace.

## 26 novembre — refonte Prise

- [x] Audit `unslop` + HIG, 3 variantes rendues, choix utilisateur : Prise (transcript en New York).
- [x] Implémentation en 4 tranches, équipe en boucle convergée au tour 2, installée le 26/11 vers 16:55.
- [ ] **Regarder la vraie fenêtre** (écran verrouillé à l'installation, seul le rendu hors écran a été lu), en clair et en sombre.
- [ ] À vérifier dans l'app, invisible hors écran :
  - ouverture à froid de `clew://library/<id>` ;
  - le menu « Enregistrement » et les commandes du menu Édition ;
  - clic sur une ligne récente du popover contre clic sur sa puce d'id ;
  - contraste de la ligne sélectionnée en sombre et avec « Augmenter le contraste » (blanc sur #A855F7 = 3,96:1, sous 4,5:1 si la sélection prend la teinte de l'app) ;
  - `.glassProminent` au repos (libellé lisible ?) ;
  - teinte rouge possible de la corbeille `role: .destructive` au repos (rouge réservé à l'enregistrement).
- [ ] Le cadre de fenêtre enregistré l'emporte sur 1280×800 : réinitialiser ou accepter.
- [ ] Mute : quand la coupure système n'est pas confirmée et qu'un nouvel enregistrement démarre, le micro neuf n'est pas coupé localement. Réappliquer la coupure locale au démarrage (chemin de mute : test matériel gaté obligatoire).
- [ ] Confirmer les noms français des panneaux Réglages Système cités dans les messages (Confidentialité et sécurité › Enregistrement de l'écran et de l'audio système, › Microphone).
- [x] Un enregistrement qui ne démarre pas laissait un dossier vide, affiché comme une ligne titrée par son heure : le dossier est retiré à l'échec (groupe recording-mute) et le store n'affiche plus un dossier vide ni un dossier hors format `AAAA-MM-JJ_HHMM` (groupe swift-app, 2026-11-27).
- [ ] Les pistes par voix ne montrent que des débuts de ligne : `transcript.md` n'a pas d'heure de fin. Il faudrait que le writer Python l'écrive pour dessiner de vraies durées.
- [ ] Câblage non gardé par un test : action du clic sur la puce, ligne Moteur, appel de `drawLanes` et du marqueur (`MeetingDetailView`) ; Retranscrire de la barre d'outils, bande d'enregistrement, garde des bannières, tags de sélection, filtre et recherche (`LibraryWindow`).
- [ ] Trous de tests de formulation : pluriel du pli à 2 non lu, phrase `MuteWording.unconfirmedUnmute` non pinée en entier.
- [x] Textes hors règle : tutoiement, « transcript » et apostrophes ASCII dans `MeetingTrash.swift` et `BannerState.swift` réécrits ; `MeetingTrash.swift`, `BannerState.swift` et `SettingsView.swift` sont dans les deux listes des gardes de copie (2026-11-27).
- [x] L'élément de traitement de la barre d'outils affichait l'étape brute anglaise : `ProcessingRowText.toolbarLabel(step:detail:)` (2026-11-27). Non regardé dans une vraie fenêtre : macOS affiche peut-être seulement l'icône (le libellé sert alors à VoiceOver et à l'infobulle).
- [ ] Initiales des pistes en collision (« M » pour Moi et un autre M). Les voix sans nom affichent maintenant leur numéro (« 1 », « 2 ») au lieu de « 00 »/« 01 ».
- [x] « Enrôler… » (ligne sélectionnable qui ne faisait rien) retirée de la barre latérale ; nommer une voix se fait par le bouton « Nommer… » de l’inspecteur (2026-11-26).
- [ ] Inspecteur ouvert à 1280 : la colonne de texte tombe à ~295 pt, ~41 caractères par ligne (cible 55–70).
- [ ] Lignes de 72 pt : un titre sur une ligne laisse un vide, et la méta n'est pas calée en bas comme dans Prise.
- [ ] Pas de palier de surface entre la liste et la colonne de lecture (même fond, seul un filet sépare).
- [ ] L'emplacement de 56 pt réservé à droite de chaque ligne de transcript (anti-rebond au survol) laisse la fin du texte en retrait de l'enveloppe et des bandeaux.
- [ ] La bannière de mute ou d'erreur est plus large que la colonne de lecture et ne s'aligne pas sur le titre.
- [ ] Colonne d'indicateur de 14 pt hors grille de 4 (Prise : 12).
- [ ] `ReadingMeasureTests` héberge un `NSHostingView` (contraire à la règle de suite, rapide aujourd'hui car `Text` nu).
- [ ] Rendu hors écran : barre latérale vide, et lignes sans durée ni voix dans les scénarios d'enregistrement (capture prise avant `MeetingFactsLoader`).

## 26 novembre — identifiant copiable

- [x] Id dans l'en-tête avec bouton copier, « Copier l'identifiant » au clic droit, « Copier la référence » `<id> [mm:ss]` par ligne.
- [ ] Le regarder et cliquer en vrai (écran verrouillé au moment de l'installation).
- [ ] Perf : une confirmation de copie de ligne réévalue chaque `TurnView` (≈0,19 s de blocage hors écran sur 1435 lignes, contre ≈0,10 s pour un changement de surlignage) ; garder l'état de confirmation dans `ReferenceCopyButton`.
- [ ] `meeting.copyReference` est le même identifiant AX sur chaque ligne : le suffixer par ligne pour pouvoir viser un bouton précis.
- [ ] `MeetingReferenceRealPasteboardTests.setUpWithError` : remplacer `XCTUnwrap` par `XCTSkip` quand le presse-papiers n'est pas lisible.
- [ ] `RenderFixture.isolatedHome` copie les fichiers de `~/clew` (INDEX.md) comme des dossiers, d'où une fausse réunion dans le rendu.
- [x] Le store Swift listait tout dossier de `~/clew`, même sans nom de réunion : il filtre maintenant comme Python sur `AAAA-MM-JJ_HHMM` (2026-11-27).

## 25 novembre — Library complète, suppression, accès MCP/CLI

- [x] Afficher toutes les réunions dans la Library (limite de 10 retirée), avec la lenteur de relecture corrigée par `MeetingFactsCache`.
- [x] Supprimer une réunion (transcript + audios) vers la Corbeille depuis l'app et via `clew delete`.
- [x] `clew list/show/search/index` et serveur MCP en lecture seule, enregistré en scope user et connecté.
- [x] `~/clew/INDEX.md` écrit et rafraîchi en fin de pipeline.
- [ ] Regarder en vrai le menu contextuel, la confirmation et l'alerte de refus (sur une réunion jetable).
- [ ] L'app ignore une transcription lancée depuis le CLI (`clew resume`) : la supprimer pendant ce temps l'envoie à la Corbeille en cours d'écriture.
- [ ] Un enregistrement sans micro et silencieux plus de 2 min peut passer le garde « récent » de `clew delete --force` (non mesuré).
- [ ] Un `*.tmp.wav` laissé par un crash rend la réunion non supprimable, même avec `--force`, et elle reste affichée « recording ».
- [ ] Trous de tests (mutants survivants) : borne d'indice de reprise `earliest_left`, racine de bibliothèque via lien symbolique (`root.resolve()`), coupe de ligne du repli `rfind`.
- [ ] `test_sigint_ends_the_server_without_a_traceback` bloque 30 s quand pytest est lancé en tâche de fond (SIGINT hérité ignoré) : remettre `SIG_DFL` dans l'enfant.
- [ ] Reprise de `get_transcript` : le `end` d'origine n'est pas répété dans l'indice ; un segment isolé tôt peut désactiver la pagination (message de repli inexact).
- [x] Le compteur `PauseIO|ResumeIO` documenté se compte lui-même (`defendpointd` journalise l'argv) : filtrer avec `grep -v defendpointd`.
- [ ] `clew ask` ignore les réunions sans `summary.md` : avec la synthèse désactivée, il n'en trouve aucune ; le brancher sur `library.search_meetings`.

## 18 novembre — Qwen local indépendant d'uv

- [x] Reproduire la panne (cache uv 0.13.9) et retranscrire la réunion du 18/11 09:45.
- [x] Venv dédié aux versions figées, `[qwen_mlx] python`, script d'installation, test réel gated.
- [ ] Canary pilote : même fragilité `uv run --with` si on le réactive.
- [ ] Vérifier le venv Qwen au démarrage de l'enregistrement, pas seulement au warmup et à la transcription.
- [ ] `test_anchoring.py` (markdown, json) : bloquer le téléchargement Phi-4 ; rouge derrière le proxy d'entreprise.
- [ ] Fixtures réelles `~/clew/2026-07-27_*` absentes de ce Mac : décider (désactiver proprement ou nouvelle fixture validée) ; deux tests Swift rouges.
- [ ] `InjectedCaptureSkipsHardwareTests.testTheGateStillFiresWhenNoFakeIsInjected` rouge : dépend de l'autorisation micro de Clew sur la machine.

## 27 octobre — modèle local qualité

- [x] Installer Qwen3-ASR 1.7B MLX 8 bits ; valider deux extraits FR/EN hors ligne sans modifier les réunions.
- [x] Faire réellement parvenir le modèle sélectionné au worker et à la provenance.
- [x] Ajouter 1.7B aux sélecteurs/CLI et le recommander ; conserver0.6B comme option rapide.
- [x] Mettre 1.7B par défaut dans la configuration utilisateur, autres réglages et permissions préservés.
- [x] TDD, mutations et revue indépendante.
- [ ] Évaluer la précision0.6/1.7 sur une référence humaine de réunions.

## Complément 26 octobre — préférence Qwen et mesure du dernier call

- [x] Définir Qwen local comme défaut dans la configuration utilisateur, autres réglages préservés.
- [x] Refaire le call 16:31 avec Qwen, ancien medium sauvegardé et audios inchangés.
- [x] Mesurer : 46 min 38 s →95,026 s ; moyenne 2,038 s/min audio ; extrait seul de 60 s →6,348 s.
- [ ] Si le secours CPU doit être optimisé : mesurer 6/12/18 threads sur ce M5 (6 Super +12 Performance), sans recopier les conclusions de l’ancien Mac.

## 2026-10-26 — local et secours automatique (secours retiré le 2026-11-26) (NON COMMITÉ)

- [x] Installer Whisper medium et alignements FR/EN, VAD, NLTK, FFmpeg ; accès HF normal vérifié.
- [x] Choix local dans Réglages et Retranscrire ; override CLI qui force le moteur local.
- [x] Secours automatique sans confirmation ; indication de progression et provenance persistante.
- [x] Essai réel hors ligne dans /tmp ; transcription terminée malgré l’attribution des noms indisponible.
- [x] Revue indépendante, corrections re-vérifiées et mutations.
- [ ] Accepter les conditions HF community-1 et configurer le jeton, puis télécharger/activer/valider la diarisation (401 actuel).
- [x] Qwen3-ASR 0.6B MLX intégré avec alignement FR/EN et sélecteurs ; deux réunions complètes transcrites localement.
- [x] Choix mix mémorisé pour les deux réunions après détection empirique de doublons micro/système.
- [ ] Généraliser la détection d’écho avant transcription des nouveaux enregistrements ; diarisation Qwen réelle à valider après accès HF.

Voir `docs/local-transcription.md` pour le choix, les mesures et leurs limites.

## 2026-10-21 — moteur cloud d'entreprise, étiquetage LLM, actions de l'app (retirés le 2026-11-26)

Le moteur cloud, la passe LLM d'attribution des noms, l'option `reprocess` cloud et le secours automatique sont
retirés (voir tranche 1 plus haut ; détail archivé dans `private/TODO.md`, hors Git). Toujours en place de cette
session : sélecteur de modèle dans Réglages, Retranscrire, Copier le transcript (avertissement pour les anciennes
attributions par IA), vues rechargées quand la date de modification du transcript change. Encore ouvert :

- [ ] Corriger `scripts/setup-codesign-identity.sh` (il vérifie l'`openssl` du PATH, pas `$OPENSSL_BIN`) et
      `build-app.sh` sur un `/Applications` non administrable (voir LESSONS 2026-10-21).
- [ ] Échecs préexistants propres à cet environnement : Python 6 (ffmpeg/torchcodec, téléchargement HF, un e2e de
      capture réelle), Swift 3 (`InjectedCaptureSkipsHardwareTests` TCC, `TrackStatusWiringTests` et
      `AudioTracksPresenceRealSilentTests`, qui exigent les réunions fixtures du 2026-07-27).

## 2026-09-10, session atelier : BUILD NEXT #1 tranche 2, lane A (Python) livrée et revue, lane B (Swift) à suivre

**Livré, commité, push tenu jusqu'au SHIP** (`0c46a44..5b6118c`, 10 commits sur `db983f8` ; chaque bloc :
TDD avec RED prouvé sur le code non modifié, mutation sans cache bytecode, ruff, suite complète en
dernier ; deux reviewers indépendants (Opus, agent `reviewer`) ré-exécutant les preuves dans leurs
propres worktrees avec l'arbre chargé prouvé, avant tout push) :
- **A1 `speakers/cluster_audio.py`** (`0c46a44`) : tours par cluster, sélection « mid-run, longs »
  (hors 5 % de bordure, rognés de 1 s, tours ≥ 3 s, cumul ≤ 30 s, plus longs d'abord), reprojection
  sur l'horloge de `system.wav`/`mic.wav` via `track_alignment.json`, découpe soundfile.
- **A2 `speaker_embeddings.json`** (`cb8ad0a`) : le pipeline persiste les embeddings de cluster
  pyannote + les assignments voiceprint dans le dossier meeting (ADD-only, jamais réécrit ;
  `reprocess`, `purge` et `keep_recording=false` le suppriment avec l'audio).
- **A3 `clew enroll-cluster <dir> --cluster SPEAKER_NN --name X`** (`80c3174`) : embedding persisté
  sinon re-embed d'un clip découpé par A1 (même `SpeakerEmbedder` que `clew enroll`), `upsert` dans
  le store multi-sample. Ne tourne jamais seul ; n'écrit rien dans le dossier meeting.
- **A4 `speakers/mic_presence.py`** (`121494e`, `ef37e32`) : embedding des spans voisés de `mic.wav`,
  cosine vs chaque cluster ET vs les centroïdes enrôlés, double saut (un nom seulement si le
  cluster passe ET un centroïde passe), état `status` ∈ {matched, borderline, below}, une seule
  ligne d'évidence `mic_presence` nommée et seulement en `matched` ; la porte ≥ 2 localisations
  et l'exclusion vocative restent (mic seul ne propose jamais).
- **A5 `clew suggest-enrollment <dir> --write`** (`9a933f5`) : écrit `enrollment_suggestions.json`
  (clusters non nommés avec secondes/tours/enrollable/raison, suggestions, mic_presence avec
  status). Premier `--write` = pur ADD, un second remplace uniquement ce fichier (prouvé par
  `find -exec stat` sur le vrai dossier du 03/08, trois runs).
- **Correctifs de review** (`27aba59`, `2f9bfa2`, `93171e6`, `7bec80c`, `c298f75`, `5b6118c`) : F1 le fichier
  d'embeddings partait à côté de l'AUDIO alors que A3/reprocess lisent le dossier MEETING
  (divergence avec `output.audio_dir`) · F2 les vecteurs biométriques survivaient à `purge` et à
  `keep_recording=false` (README GDPR devenu faux) · P1 **crash TypeError** de
  `suggest-enrollment` sur tout meeting avec `mic.wav` (str passé à un `/` de Path ; la suite
  était aveugle, chaque test CLI patchait la fonction) · R2 un segment isolé absorbait tout le
  silence qui suit (fin plafonnée à +30 s, fenêtre Whisper ; puis la vraie fin JSON est respectée,
  la reconstruction ne vaut que pour le markdown) · 6 trous de tests fermés (nom de fichier figé
  épinglé par un littéral, « n'écrit que son fichier » par snapshot de dossier, arguments
  assertés, précédence des raisons, regex, rglob sur la racine temp, défaut de la bande borderline épinglé aux deux bords, clamp d'un segment qui commence après la fin de l'audio).

**Mesures réelles (meeting du 03/08, seul cas étiqueté)** : `suggest-enrollment` rend 0 suggestion
(aucune auto-présentation) ; **cosine(mic 6 s, SPEAKER_02) = 0,6658580442727938**, identique au
dernier chiffre sur trois runs CLI et sur un driver indépendant (déterministe : un seul span mic,
mêmes poids CPU) ; runner-up 0,1757, troisième -0,0789 ; paires croisées entre clusters ≤ 0,399.
Le clip mic est de 6,0 s (mute système à 6 s) contre 30 s par cluster. **Le 0,777 du 03/08 n'est
pas reproductible (clips témoins choisis à la main), ne plus le citer.** Décision du seuil :
0,65 du store + bande borderline ±0,05 (calibrée N=1 : même voix bougée de 0,017 entre clip brut
et clip sans silence ; pire paire croisée du 03/08 à 0,013 sous le seuil) → le 03/08 tombe en
`borderline` (cluster affiché, name null, aucune évidence). Contrôle F4 : retirer le silence du
clip SPEAKER_01 BAISSE l'ancre (0,6659 → 0,6492), donc pas de gating de silence côté cluster.

**Gates** : `check.sh` CHECK=0 après `bash swift/build.sh` (la porte BUG5 avait sauté : `bin/`
du 24/08 plus vieux qu'un source Swift du 26/08, aucune édition Swift dans cette lane) ; Python
1022 passed / 1 skipped / 7 deselected sous check.sh, 1032 / 1 / 1 en `uv run pytest` ; Swift 518
XCTest (9 skipped) + 48 swift-testing ; 0 cycle PauseIO/ResumeIO.

**Décision de l'utilisateur (10/09)** : OUI, le panneau offre un champ de nom ÉDITABLE par
cluster non nommé quand aucune suggestion ne passe la porte, pré-rempli quand une suggestion
existe. Le clic « Enrôler » reste celui de l'utilisateur, jamais d'un agent.

**Suit (lane B, Swift)** : B1 `.enroll` cesse d'être `.all` + lecteur du JSON · B2 panneau
d'enrôlement (champ éditable, borderline affiché tel quel, bouton « Enrôler » → `enroll-cluster`,
« Analyser » → `suggest-enrollment --write`) · B3 section Personnes avec « N échantillons ».
Preuve visuelle : fenêtre réelle capturée seule, verdict de goût à l'utilisateur.

**Follow-ups notés** : le seuil « voisé » du côté mic est le détecteur de zéro numérique
(`_MIC_SEGMENT_SILENCE_THRESHOLD`, 1e-4) : juste sur le 03/08, mais un micro ouvert et silencieux
compterait le bruit de pièce comme voix ; la bande quasi-silence (0,03) est le candidat mieux
fondé, à évaluer sur un vrai enregistrement · une seule réunion réelle porte tous les chiffres
ci-dessus · downweight/exclusion des zones de chevauchement → #5 (`Segment` sans overlap).

## 2026-08-26 — session team : BUILD NEXT #1 (tranche 1) + #2 livrés, lot finitions, doute SIGTRAP tranché

**Livré et poussé** (`3c25062..c8f28ca`, 15 commits — chaque livraison : TDD+mutation par sa lane,
review indépendante ré-exécutant les preuves AVANT push ; 2 findings de review corrigés en route) :
- **Multi-sample VoiceprintDB** (`1c6244c` + sim `48f3680`) : `upsert` AJOUTE un échantillon au lieu
  d'écraser, matching au CENTROÏDE — choix mesuré par simulation calibrée sur le croisement réel
  0,637 (MAX : 40,5 % de faux positifs avec 1 échantillon contaminé ; centroïde : 0 %), seeds fixés,
  script persisté dans `scripts/`. Rétro-compat : ancien format lu, réécrit au save ; côté Swift
  insensible (décodeur name-only, vérifié). **Ré-enrôler les 3 voix atterrit maintenant dans le
  store robuste.** Follow-up tracké : re-check de la calibration sur vraies empreintes.
- **Auto-suggest enrollment, tranche 1** (`8cc19d6`→`7a74942` + fix `c8f28ca`) : module
  `speakers/enrollment_suggest.py` — extraction structurelle FR/EN (self-intro, vocatif-EXCLUSION,
  3e-personne-absent, présence-mic), table d'évidences SANS texte de transcript, hard gate ≥2
  évidences indépendantes en Python pur, arbitre LLM sur la table seule + re-vérification
  anti-hallucination, roster `[speakers] known`, CLI `clew suggest-enrollment` (n'enrôle jamais).
  Review : un défaut regex confirmé et fixé (`re.IGNORECASE` global désactivait la garde de
  capitalisation — « Merci pour » capturait "pour" ; + stopwords Moi/Bonjour/Sorry). RESTE pour la
  tranche 2 : cosine mic↔cluster via le store multi-sample, confirmation un-clic DANS L'APP,
  downweight overlap (lié à BUILD NEXT #5).
- **Lot finitions** (`c29e316`, `0a0e38d`, `43925d6`, `2195597`, `f0bd53e`) : `clew ask` rend une
  erreur propre + exit non-zéro sur dépassement de contexte (les autres exceptions non avalées) ·
  le n_ctx choisi est visible en CLI (logger scopé, propagate=False) · min/max_speakers documentés ·
  **doute SIGTRAP TRANCHÉ : bug réel mais dans le code de TEST** (XCTAssertEqual non-fatal + index
  non gardé → crash process-killing ; production tracée saine ; fixé par XCTUnwrap, vérifié dans
  les deux directions).

## 2026-08-25 — session team : plan BMAD exécuté, diarisation 29,5× via MPS, 5 bugs de la liste traités

**Livré et poussé** (chaque commit : TDD, mutation-check, review indépendante qui ré-exécute les
preuves AVANT push) — deux lots :
- Lot 1 (`0d4520b..30111b8`) : cellules par-centroïde du gate MPS (`1209d7b`) · progress rend un
  état « ✗ failed » au lieu de vert/jamais-lancé (`57110c1`, ferme aussi le trou transcribe/diarize
  sans `fail()` rattrapé seulement par `__exit__`) · garde zero-norm/NaN sur les centroïdes avant le
  matching voiceprints (`e271a00` — exclusion + warning, le label brut survit au lieu d'Unknown-N) ·
  garde de contexte Ollama pré-requête + `num_ctx` épinglé (`7c39d2f`) · seam
  `Summarizer.native_context_length()` : `clew ask` chunke sur la vraie limite du modèle, dead code
  `model_info` supprimé, un seul `/api/show` (`8d48cd9`) · estimation sensible à la densité
  non-ASCII, trou CJK 8,6× fermé (`30111b8`).
- Lot 2 (4 commits, `de08f45` → `0c49d33` inclus) : **la diarisation tourne sur MPS par défaut** —
  `diarization.device = "auto"` (mps si dispo, fallback CPU sans crash, warning seulement sur
  `"mps"` explicite, valeur invalide = ValueError au chargement, aucune coercition de casse) + doc.

**Gate MPS exécuté en réel** (slice 240 s, 3 locuteurs) : parité bit-fidèle (84/84 segments, delta
frontières 0,000000, cosine 1,000000 par centroïde), **29,46×** mesuré (CPU 144,1 s → MPS 4,9 s ;
RTF, convention calcul/audio : 0,60 → 0,020), deux runs concordants, calcul GPU prouvé (5,1 GiB
driver MPS, pas de var de fallback). Mécanisme : `.to("mps")` déplace TOUT le pipeline — embeddings
30,7× ET segmentation 22,8×. Le « 22-32× MPS » tué par le débat BMAD du 24/08 l'était comme
NON-VÉRIFIÉ (dérivé d'une division de conventions) ; la valeur mesurée retombe dans cette bande par
un mécanisme différent et vérifié. Le plafond « seuls les embeddings s'accélèrent » (11,6×) est la
bande 9-13× prédite — dépassé parce que la segmentation bouge aussi. Sur le meeting de 68 min :
diarisation ~41 min (extrapolé du RTF 0,60 mesuré × 68 min, pas mesuré sur ce fichier) →
**~1,4 min attendu** (à confirmer sur le prochain vrai meeting).

**Spike FluidAudio : clos, « mesuré, pas nécessaire ».** Son mode offline EST le même pipeline
(community-1 : powerset+WeSpeaker+VBx) porté Core ML/ANE — pas un concurrent. Chaud : 1,09 s sur le
même slice (RTF 0,0045, ~4,5× au-delà de pyannote-MPS ; leur `realTimeFactor: 248` = convention
réciproque). Qualité proche (3 locuteurs, temps de parole à 2,7 %, embeddings 256-dim quasi-alignés
cosine >0,996 sur UN run), mais pont Swift↔Python + re-validation du seuil 0,65 non justifiés
maintenant que la diarisation n'est plus le goulot. Artefacts : scratchpad `bmad-diar/`.
Item (3) stride du plan BMAD : SANS OBJET pour la vitesse (levier CPU 2,67× éclipsé par MPS) ;
item (4) sweep threads : idem, ne vaut que si un jour MPS régresse.

**Item de triage (2026-08-26) :**
- **FOLLOW-UP** — re-vérifier la calibration CENTROID-vs-MAX (`scripts/voiceprint_strategy_sim.py`,
  chiffres 40,5 %/0 % sur calibration SYNTHÉTIQUE) contre les vraies empreintes une fois les 3 voix
  ré-enrôlées par l'utilisateur (multi-sample store livré `1c6244c`).

**Nouveaux items de triage (2026-08-25) :**
- ~~**INFO** — `clew ask` : traceback brute sur `SummarizationContextError`~~ **DONE 2026-08-26**
  (`c29e316` — message propre + exit non-zéro, autres exceptions non avalées).
- **INFO** — garde Ollama : l'estimation reste une heuristique (chars/4, chars/1.5 si >30 %
  non-ASCII) — resserre le trou CJK sans le fermer exactement (pas de tokenizer local Ollama).
- ~~**INFO** — docs/configuration.md : `min_speakers`/`max_speakers` non documentés~~
  **DONE 2026-08-26** (`43925d6`).
- **INFO** — piège pytest : `mock.patch.dict("sys.modules", ...)` snapshot/restore TOUT le dict —
  un module importé pour la 1ʳᵉ fois DANS le bloc est effacé après, et casse des tests torch
  plusieurs crans plus loin. Parade : importer le module au-dessus du patch (corrigé dans
  `de08f45`, pattern déjà présent dans un test antérieur).
- Item 3 du 24/08 (mic.wav +7,07 dBFS) : **CLOS, pas un bug** — transient physique unique de
  ~60 ms à 24:16 (346 échantillons >|1.0| sur 197 M), aucun code de gain dans la chaîne Swift, le
  mix `recording.wav` qui nourrit l'ASR est déjà clampé [-1,1] ; la 2ᵉ réunion du 24/08, même code,
  est normale. Option non retenue pour l'instant : compteur d'overs par enregistrement.

**Côté utilisateur (inchangé du 24/08)** : regarder la fenêtre Clew.app · ré-enrôler les 3 voix (le
prochain meeting profitera du MPS mais restera SPEAKER_NN sans empreintes) · billing GitHub ·
ticket GitHub Support (`178b05d`) · épingler `clew`.

## 2026-08-24 — session team : 4 fixes livrés/revus/poussés, app enfin installée, verdict BMAD diarisation

**Livré ce jour** (chaque fix : TDD deux directions, mutation-check mesuré, revue indépendante qui
ré-exécute les preuves, push après verdict, validé sur le meeting réel de 68 min) :
- `178f527` — filtre d'hallucinations Whisper scopé à une bande RMS quasi-silence (0.03) sur la piste Owner.
- `9e2ae8b` — langue du résumé INFÉRÉE du transcript (décision de l'utilisateur : jamais forcée, pas de clé de config).
- `0e839b9` — badge d'actions : les placeholders none-family (`- None mentioned.` etc.) ne comptent plus
  (comparaison exacte post-normalisation, jamais par préfixe — les deux directions testées aux deux niveaux).
- `e3f8d49`+`8fb526e` — fenêtre de contexte du summarizer local dimensionnée au VRAI modèle
  (n_ctx_train lu = 131072 ; `context_size` de la config enfin consommé ; `SummarizationContextError`
  précoce au lieu du ValueError llama_cpp en fin de pipeline). Repro du crash : le meeting du jour,
  36 676 tokens contre le 8192 en dur. Validé en réel : summarize OK en ~3 min.

**Décisions/état du jour** : `turbo` est le modèle ASR par défaut (décision de l'utilisateur, `config.toml
[transcription]`, tranche l'item « re-measure turbo » plus bas — ses propres tests fr/en concluent parité).
Clew.app ENFIN installée (le bundle installé était resté MeetingScribe.app du 03/08 : le meeting du jour
a été enregistré par le vieux binaire dans `~/ownscribe/`, récupéré à la main — la migration CLI est no-op
quand `~/clew` existe). Vieux bundle à la corbeille. **ZÉRO voiceprint sur disque** : le fix `cleanup --all`
du 08-07 a purgé les 3 empreintes (comportement voulu du cleanup, conséquence non anticipée) — ré-enrôler
l'utilisateur/collègue A/collègue B avant que l'auto-nommage revive.

**Verdict BMAD diarisation** (10 agents, 28 contestations DA, 4 lanes de réfutation à preuves fraîches ;
dossier complet : workflow `wf_c1b82628-8d0`) : l'extraction d'EMBEDDINGS = ~92 % du temps de diarisation
(mesuré 3×) — seul étage à optimiser. Plan classé : (1) **lancer le gate MPS existant**
(`scripts/verify_with_token.py check_mps_vs_cpu_diarization`, jamais exécuté) — le kernel Metal qui
crashe (#181650) N'EXISTE PAS dans notre torch 2.8.0, MPS est non-testé pas bloqué, ~9-13× si la parité
tient ; étendre le gate de cellules centroïdes avant de le lancer ; (2) spike FluidAudio (ANE ; son CLI
émet déjà segments+embeddings via `--output`, pas de target Swift à écrire) ; (3) stride 1,5-2 s
(2,67× mesuré à 3 s, PAS 8,5×) UNIQUEMENT derrière un garde anti-centroïde-zéro ; (4) sweep de threads
(indice : 4 peut battre 12, n=2) ; (5) ONNX parké. Chiffres tués par le débat, ne pas re-litiger :
8,5× stride / 22-32× MPS / 30× ONNX / batch-size (déjà à 32).

**Liste consolidée bugs/doutes de la session (à trier) :**
1. ~~**HIGH** — centroïde VBx tout-à-zéro traverse en silence~~ **DONE 2026-08-25** (`e271a00`,
   reviewed+pushed — exclusion du matching + warning, le label brut survit ; mutation testée dans
   les deux directions par la review).
2. ~~**MED** — `PipelineProgress.__exit__` peint tout en vert~~ **DONE 2026-08-25** (`57110c1`,
   reviewed+pushed — état `✗ failed`, `__exit__` lit `exc_type` ; couvre aussi les crashs
   transcribe/diarize qui ne passent par aucun `fail()`).
3. ~~**MED** — `mic.wav` du 24/08 : pic +7,07 dBFS~~ **CLOS 2026-08-25, pas un bug** (diagnostic
   dans la section du 25/08 : transient physique unique, aucun gain dans la chaîne, mix clampé).
4. ~~**MED** — `search.py:24` `_DEFAULT_CONTEXT_SIZE = 8192`~~ **DONE 2026-08-25** (`8d48cd9`,
   reviewed+pushed — seam `native_context_length()`, chunking sur la vraie limite du modèle).
5. ~~**MED** — backend Ollama : même trou de contexte~~ **DONE 2026-08-25** (`7c39d2f` + `30111b8`,
   reviewed+pushed — garde pré-requête heuristique + densité non-ASCII, `num_ctx` épinglé ;
   reste heuristique, voir INFO du 25/08).
6. ~~**DOUTE** — SIGTRAP 3/3 sous mutation extrême~~ **TRANCHÉ 2026-08-26** (`2195597` — bug réel
   mais TEST-only : index non gardé après un XCTAssertEqual non-fatal ; production saine, fixé
   par XCTUnwrap, repro rejouée par la review contre le parent).
7. **LOW** — `SummaryDocument.init(json:)` n'applique pas le filtre none-family (chemin non alimenté
   aujourd'hui — latent si branché).
8. **LOW** — `actionItemsPlaceholder` retombe sur la première ligne non-bulletée si tous les bullets
   sont filtrés (forme jamais exercée).
9. **LOW** — marge de sortie 1024 tokens (`_OUTPUT_MARGIN_TOKENS`) : choix non mesuré contre les
   longueurs réelles de résumés.
10. **LOW** — liste d'hallucinations (13 phrases) + seuil 0.03 calibrés sur N=1 cas réel — liste vivante,
    étendre sur repros réels.
11. **LOW** — la génération de TITRE ne reçoit pas d'instruction de langue (hérite implicitement de la
    langue du résumé) — question de périmètre produit.
12. ~~**INFO** — le n_ctx choisi n'est pas observable en sortie CLI~~ **DONE 2026-08-26** (`0a0e38d`).
13. **INFO** — fait d'environnement : les tâches Bash de fond du harness Claude meurent à ~60 min
    (groupe de processus entier, sans marqueur) — tout job >1 h passe par nohup+disown détaché,
    marqueurs DONE/FAILED sur disque.
14. **INFO** — `run_summarize` sur fichier passe le texte BRUT (en-têtes compris) au summarizer
    (pré-existant, inchangé).

**Côté utilisateur** : regarder la fenêtre de Clew.app (installée, ouverte, ton meeting du jour dedans) ·
ré-enrôler les 3 voix · débloquer le billing GitHub (CI) · ticket GitHub Support pour purger les objets
non-atteignables (`178b05d` encore servi par SHA sur le repo public) · épingler `clew` sur ton profil.

## WHAT IS ACTUALLY LEFT (2026-08-03)

Everything below this block is history and traps worth keeping. This is the open list, rewritten
after a four-lane audit (design gap vs the validated mockup — 34 elements; claim audit of this
file; installed-bundle currency; fresh `check.sh` run, CHECK=0, 10/10 gates) triggered by the
design being rejected again on sight.

### WHY THE WINDOW LOOKED WRONG — three stacked causes, all measured

1. ~~The judged app predates every visual fix~~ **RESOLVED same day**: bundle rebuilt+installed
   2026-08-03 13:48 (was 2026-07-30 12:18:46, 22 UI commits stale, `nm -a` → 0
   `accessibilityIdentifier` symbols — how a rejection got rendered on none of the batch).
2. ~~No real meeting has the data the design is built around~~ **RESOLVED same day**:
   `ownscribe backfill` run on the real library — the 27-Jul meeting now carries 9 real anchor
   tokens + its envelope; the 24-Jul one its envelope (anchors legitimately empty, 317-byte
   transcript). Diff-proven ADD-only.
3. ~~Real code gaps vs the validated mockup~~ **items 4-8 and most of 9 CLOSED same day** by the
   three-lane batch below; the captured window now shows the mockup's exact scene on live data.

### BUILD NEXT — what is missing in the app (2026-08-03 evening, post-first-real-call)

Ordered by value; items share no files except 1↔2 (both touch the speakers path). Full designs
for 1, 2, 5 live in the enrollment/overlap paragraphs below — read them before building.

1. **Wire "Enrôler…" → the auto-suggest enrollment flow** — **TRANCHE 1 DONE 2026-08-26**
   (`8cc19d6`→`7a74942`+`c8f28ca`, reviewed+pushed): the whole suggestion BACKEND + CLI
   `clew suggest-enrollment` ships (extraction → evidence table → hard gate ≥2 → LLM arbiter,
   never auto-enrolls). **Still open (tranche 2)**: the one-click confirmation IN THE APP
   (`LibraryFilter.apply` still treats `.enroll` like `.all`), mic↔cluster cosine via the
   multi-sample store, overlap downweight (needs #5). Original design (user-validated):
   deterministic vocative/self-intro extraction → hard rules (vocative EXCLUDES its speaker;
   boundary + overlap downweight; 3rd-person-only = absent; mic-presence signal) → local-LLM
   arbiter over the evidence TABLE → gate ≥2 independent evidences → one-click confirmation,
   never auto. Roster `[speakers] known = [...]` doubles as ASR-name-correction vocabulary.
2. ~~**Multi-sample `VoiceprintDB`**~~ **DONE 2026-08-26** (`1c6244c`+`48f3680`, reviewed+pushed —
   append semantics, CENTROID matching chosen by calibrated simulation: MAX = 40.5% false
   positives with one contaminated sample, centroid = 0%; the empirical driver was colleague B-print
   vs a colleague A segment = 0.637, 0.013 under the 0.65 threshold. Real-data recheck tracked above).
3. ~~**Action-badge lie**~~ **DONE 2026-08-24** (`0e839b9`, reviewed+pushed — exact-match
   none-family filter in `SummaryDocument.bullets()`, both directions tested at parser AND
   `MeetingCounts.compute()` level; bonus `stripBulletMarker` fix on the placeholder display).
4. **Last two design items**: prominent record button in the toolbar + empty-state permission
   rows (item 9 below).
5. **Overlap surfaced as uncertainty** — mark pyannote overlap regions "chevauchement" in the
   transcript instead of confidently attributing; exclude them from embeddings.
6. ~~**Owner-track hallucination filter**~~ **DONE 2026-08-24** (`178f527`, reviewed+pushed —
   13 known FR/EN phrases, exact-normalized match, scoped to a quasi-silence RMS band 0.03;
   list + threshold are N=1-calibrated, see the 2026-08-24 doubt list item 10).
7. ~~**Summary language**~~ **DONE 2026-08-24** (`9e2ae8b`, reviewed+pushed — the author picked INFER
   from transcript language; instruction injected at the shared summarizer seam, all 3 backends,
   both call paths. Title generation still has no language instruction — doubt list item 11).
8. **Anchor-chip → scroll e2e on real data** — the never-exercised path; today's meeting has
   first-class anchors (5 tokens) to drive it via AX.
9. (deprioritized) Item 10's original code path — diarize `mic.wav` + match Owner by voiceprint;
   only covers rooms with NO Zoom at all.

User-side gates (no build): taste verdict on the live window · `reprocess` of today's meeting to
retro-name its speakers (~30 min, REWRITES transcript/summary — explicit go only). Forced-purple
selection ruling: DECIDED 2026-08-06, not forced, see OPEN LIST item 2.

### THE OPEN LIST

**Needs YOU (2):**
1. ~~Look at the rebuilt window~~ **e2e CLOSED by agents 2026-08-03 (user GO):** backfill run for
   real (diff-proven ADD-only: 4 files, 0 existing touched — the 27-Jul meeting gained REAL
   anchors: 9 tokens incl. Lambda@05:09, Gary@08:30, JWT@05:28, matching the mockup exactly),
   `build-app.sh` rebuilt+installed (bundle now 2026-08-03 13:48), app relaunched, the real
   meeting selected via AX, window captured and read: the callout says "6 des 7 points clés sont
   ancrés", the real RMS strip renders, "27 interventions courtes masquées" with real examples,
   grouped turns, purple monospaced anchor chips, flat tracked rail. **What stays yours: the
   taste verdict** (glass/materials in motion can't be judged from a static capture).
2. ~~Accent applied: PURPLE~~ **DECIDED 2026-08-06 (the author): KEEP macOS system selection.**
   (`AppAccentColor`, one line to flip). Note from the live capture: the LIST SELECTION renders
   in your macOS **system accent** (green on this machine) — macOS drives selection from System
   Settings, not from `.tint`; the purple shows in chips/links. Forcing purple selection would
   fight the OS convention (same family as forcing dark mode). Decision: not forced, the system
   selection color stays.

**Code — the 2026-08-03 afternoon batch CLOSED items 4-8 and most of 9** (three lanes + lead
verification; every item TDD'd and mutation-checked; final gate CHECK=0, 10/10, 479+47 Swift /
676 Python; off-screen render read by the lead confirms subtitle, row meta, pills, amber
callout, turn grouping, flat tracked inspector rail with the N/M ratio):
3. ~~Backfill command + real run~~ **DONE** — `ownscribe backfill` (c87e271) run on the real
   library 2026-08-03 after the user's GO: `2026-07-27_1536` and `2026-07-24_1756` gained
   envelope.json + anchors.json; before/after `find -exec stat` diff proves exactly 4 additions
   and zero modifications. The 27-Jul anchors are non-empty (9 tokens); 24-Jul's are empty —
   legitimate, its transcript is 317 bytes.
4. ~~Sidebar glass on the List~~ **DONE** (`238619a`): glass on the ZStack container with
   `.rect(cornerRadius: 12)`; `GlassPlacementTests` rewritten to pin the modifier's TARGET by
   brace-balancing. **Second instance found by the pair-landing** (`aef350c` + `39b9fd1`): the
   inspector rewrite had silently changed the modifier's receiver to the ScrollView — the line
   never moved, the target did — caught by lane cross-review, fixed, and both rails are now
   target-pinned; the bare-literal `.glassEffect()` matcher also fixed (it declared "no glass"
   on explicit-shape calls).
5. ~~Turn grouping~~ **DONE** (`07bacab`): `TranscriptTurnGrouping` pure function, one
   avatar+name header per turn, `UtteranceRow` deleted (not just unused).
6. ~~Inspector rail~~ **DONE** (`07bacab`, `aef350c`): flat rail, uppercase tracked captions,
   hairlines, `Points clés · N/M ancrés` from `AnchoringSummaryCalculator` (nil when never
   checked — no false 0/0; a real found-nothing renders 0/N).
7. ~~Row meta + badge~~ **DONE** (`238619a`, `3ca2beb`): `date · durée · N voix` shared with
   `MeetingHeaderDetail` (absent stays absent), "non indexée" is the grey pill.
8. ~~Python refusal guard~~ **DONE** (`c0a502d`): structural on the raw title, 12 catch + 10
   keep tests; reverting to the substring list turns 5 keep-tests red (the real false positives
   it was producing). Bonus latent bug fixed: `run_summarize` wraps `summary.json` with the
   markdown header — stripped before anchoring so "Summary" can't leak in as an anchored token.
9. Landed from this list: `.navigationSubtitle` aggregate, anchoring callout, scroll-target
   highlight, backchannel fold pill, window background, purple `.tint` (`AppAccentColor`, one
   line to flip if overruled). **Still open**: a prominent record button in the toolbar, the
   empty-state permission rows.

10. **In-room speaker differentiation** — REFRAMED by the user's 2026-08-03 clarification of his
    actual workflow: the room ALSO joins Zoom (its own entity/mic) while he sits at his laptop.
    That routes room voices through Zoom → his tap → `system.wav` → diarized + voiceprint-named
    like any remote speaker, so his real in-room case is largely covered WITHOUT new code. Three
    operational rules make it work (documented for the user): (a) join WITH computer audio —
    joining "without audio" means Zoom sends no stream and `system.wav` records nothing
    (speakers at zero are fine: the tap reads the app's output pre-hardware); (b) enroll HIS OWN
    voice too, so his room-mic-carried speech gets named instead of clustering anonymously;
    (c) in-room, silence `mic.wav` with the APP's master mute or `mic = false` — **muting in
    Zoom does NOT stop the app's mic capture** (Zoom-mute only stops what Zoom transmits; the
    app records the physical device directly). The original item — diarize `mic.wav` + Owner by
    voiceprint — remains valid but drops in priority: it now only covers rooms with NO Zoom at
    all. Overlap on one mixed room mic stays the accuracy ceiling either way.
    **CONFIRMED EMPIRICALLY 2026-08-03 by the first real call** (32:45, in-room with colleague A,
    colleague B + the author's room voice via the room entity): `system.wav` carried the full meeting
    (envelope 96% active, 3 clean diarized clusters), rule (c) validated live — the user's
    system-level mute produced digital-zero `mic.wav` after 6s and the RMS gate dropped all of
    it, and the mic↔cluster cosine (0.777 to colleague A) proved usable as a WHO-IS-IN-THE-ROOM
    signal. The user's end-of-meeting overlap hypothesis explained the one mis-attributed line.

**Enrollment: DONE for the 2026-08-03 call — 3 voiceprints (the author, colleague A, colleague B).** All enrolled
from the real call WITHOUT fresh recordings: contextual inference gave SPEAKER_00 = the author (voice
forensics confirmed), the user settled the contradictory 01/02 mapping with one physical fact
(colleague A was in the room → SPEAKER_02 = colleague A, so SPEAKER_01 = colleague B), and clips were cut from
mid-run monologues per the overlap rules below. Verified 3×3 (each print vs a SECOND segment of
each voice): diagonal 0.957 / 0.725 / 0.863, all cross pairs below threshold — but the worst,
colleague B-print vs a colleague A segment, hit **0.637, only 0.013 under 0.65**. Two reasons this is safe
today and watched tomorrow: `match_speaker` is argmax-above-threshold, so colleague A's own print
(0.725+) outbids colleague B on his segments; but a meeting where one of them speaks and the other's
print exists while his own does NOT would sit on a knife edge, and overlap-contaminated segments
score ambiguously on both. Re-measure this pair as more samples accumulate; it is the empirical
argument for multi-sample prints. Future meetings now auto-name all three; today's meeting keeps
SPEAKER_NN unless the user asks for `reprocess` (rewrites transcript/summary, ~30 min).
CAUTION the inference needed: the OBVIOUS first read (SPEAKER_01 answers the "qu'est-ce qui a
changé, <prénom>" framing → must be the author) was WRONG — refuted by [24:28] where the same
voice-coherent cluster (cos 0.782 across its two blocks) itself addresses "the author". Vocatives
EXCLUDE, responses only SUGGEST. Also measured: the laptop mic's 6 unmuted seconds matched
SPEAKER_02 at 0.777 — that identifies who was IN THE ROOM (acoustic path to the laptop), not the
owner. Syntax: `uv run ownscribe enroll --name "Sam" clip.wav` (10-30s; `speakers` lists,
`unenroll <name>` removes; HF token from config). The sidebar's "Enrôler…" item is a PLACEHOLDER
(`LibraryFilter.apply` treats `.enroll` like `.all`) — CLI-only today. [Superseded 2026-11-27:
the row is removed; a voice is named from the inspector's « Nommer… » or `clew name-voice`.] Retroactive re-attribution
of an existing meeting = `ownscribe reprocess <dir> --diarize`, which REWRITES
transcript.md/summary.md and re-runs the full pipeline — user's call, never automatic.

**Feature candidate (validated live 2026-08-03): auto-suggest enrollment.** Post-pipeline step:
extract vocatives/self-intros deterministically, LLM arbitrates name↔cluster with per-mapping
evidence, gate at ≥2 independent signals with vocative-exclusion logic, surface as one-click
suggestions behind the "Enrôler…" button — never auto-enroll below the bar. The local-model
question splits cleanly: voice biometrics is NOT an LLM job (pyannote/ECAPA embeddings, already
local, already built; Ollama has no speaker-embedding models); the NAME-INFERENCE part is a text
task a local Qwen-32B-class model handles IF decomposed as above — free-form "read the
transcript, who is who" is exactly the failure mode the caution above documents.
USER 2026-08-03: validation stays in the app — the user confirms every enrollment, never
auto. Design refinements from the live case: (a) a known-names roster in config
(`[speakers] known = [...]`) doubles as ASR-correction vocabulary — Whisper wrote the same
colleague as "Camal" AND (probably) "Carl", and "PR" as "paire/pierre"; (b) DOWNWEIGHT
boundary lines — both contradictory identity clues today were the literal first and last
lines of the recording, where diarization mis-attributes most; (c) the unmuted mic seconds
are a free PHYSICAL-PRESENCE signal (mic↔cluster cosine says who sat in the room); (d) when
evidence contradicts, the suggestion UI should ask the user the ONE discriminating question
(today: "who was in the room with you?") instead of guessing. Arbiter model: try the shipped
llama.cpp summarizer first, escalate to Qwen-32B-class via Ollama only if it fails the eval;
build that eval from real meetings as they accumulate (today's = first labeled case).
Overlap refinements (USER hypothesis 2026-08-03, end-of-meeting simultaneous speech): enroll
only from long mid-run single-speaker monologues (never edges or rapid exchanges); make
`VoiceprintDB` multi-sample per name (upsert currently overwrites) so one contaminated clip
dilutes; surface pyannote's overlap regions as "chevauchement" in the transcript instead of
confidently attributing them; exclude overlap zones from embeddings and downweight
name-evidence inside them. In-room voices overlap MORE than remote ones (Zoom half-duplex
serializes remotes; room acoustics serialize nothing).

**Needs one real recording (1)**: the clickable evidence chip → scroll on live data (§ 3) —
item 3's backfill may close this without a new recording if anchoring finds tokens on the
27-July transcript. UPDATE 2026-08-03: the first real call
(`2026-08-03_1401_pptx-tool-bug-review-update`, 32:45, fr, 3 remote speakers + muted Owner)
ran the WHOLE chain clean — aligned tracks, full transcript, real summary/anchors/envelope —
so the chip→scroll path now has first-class live data too.

**Small defect found on the first real call (badge lies):** the LLM wrote `- None mentioned.`
as a bullet under `## Action Items`, and `SummaryDocument.bullets` counts it, so the row shows
"1 action" for a meeting with zero actions (`MeetingCounts.swift:26`). Fix either by filtering
none-family bullets in the parser or by prompting the section empty — parser side is testable
both directions. Same call also surfaced two cosmetic warts: a canonical Whisper hallucination
("Sous-titrage Société Radio-Canada") from the ~6 unmuted first seconds of the mic track, and
one 1-word backchannel ("Hum.") attributed to `Unknown` because the diarizer had no cluster
for it.

**And the batch was closed once BEFORE anyone had looked, which found one more bug.** I reported
seven items done without rendering the window this session, then ran
`bash scripts/ui-evidence/render.sh` and read both PNGs. The speaker avatar was drawing a whole
word inside an 18pt disc: `Unknown` spilled OUTSIDE the circle in dark mode and clipped to `kno`
in light mode, and every enrolled name did the same (`Marie_Claire`, 12 characters). Now initials
(`?`, `O`, `N`, `MC`), with `SPEAKER_NN` keeping its digits. **Two old tests asserted the
overflowing output** — third instance in this repo of a test encoding a bug as a requirement, and
the tell was the same as the other two: the name `displayLabelPreservesSpecialNames` makes the
wrong output sound like a feature. A green suite of 458 tests had nothing to say about it; one
look did.

**Closed 2026-07-31**, each mutation-verified:
- **Search field** (§ 2.3) — decided, not patched, and the SDK settled it: `.minimize` is
  `@available(macOS, unavailable)`, so `.automatic` is the only value the platform accepts. There
  was never a lever. `.searchable` stays; the decision is pinned in a test instead of prose. Found
  while writing it: `.navigationTitle("Réunions")` was declared twice.
- **CLI banner unreadable** (§ 2.10) — split into a 39-char headline plus the full recovery text,
  and translated to French. The first fix rendered `headline ?? message`, which made
  `./rec.sh redo` unreachable while a data-level test stayed green; a source guard now kills that
  exact line.
- **Inspector's column of bare `—`** (§ 2.11) — now `(aucune correspondance)`, with the three
  anchor states guarded as pairwise-distinct and non-empty. Only the presentation string changed;
  every state assertion stayed as strong.
- **`PipelineRunner.cancel()` had no caller** (§ 4) — wired to an "Annuler" button beside the
  progress label. Refused while `.recording` (a live meeting is irreplaceable) and a no-op from
  terminal phases. `cancel()` moved onto the `PipelineRunning` protocol, because the
  `as? PipelineRunner` cast made the call unobservable to every fake.
- **`.accessibilityIdentifier` on interactive views** (§ 2.8) — 10 identifiers; 0 existed before.
  Reviews can now address controls, not only read text.

- **`registerTerminationSignalHandlers` had zero tests** (§ 4) — **CLOSED**, and it was the
  highest-blast item in the batch: a failure leaves the user's mic muted system-wide, silently,
  after the process is gone. Now `TerminationSignalHandlers`, with `makeSource`,
  `ignoreDefaultDisposition` and `onTerminate` all injected, so no test raises a real signal or
  terminates the runner. Three properties are pinned that were previously unguarded and fail
  SILENTLY: the sources must be **retained** (a deallocated `DispatchSourceSignal` delivers
  nothing, so dropping the array kills the path with every other test green), the disposition must
  be ignored **before** resume (the default disposition kills the process before our handler
  runs), and the unmute must run **before** terminate. The ownership guard is pinned on this path
  too: a mute the USER made in System Settings survives a SIGTERM; a mute the app made does not.
  Mutations 6/6: drop SIGINT → 7 red; terminate-first → 2; never resume → 2; stop retaining → 2;
  skip `SIG_IGN` → 1; `AppState` never registers → 3.
  *Two process notes worth keeping.* The test design came from a lane that wrote the RED half and
  stopped, which left the tree in a state worth recognising: `swift build` was **green** while
  `swift build --build-tests` failed, so the whole suite was un-runnable for every lane while a
  sources-only build reported success. **A sources-only build is not evidence the suite can run.**
  And a `@MainActor` default value in a `nonisolated` parameter list does not compile — the
  defaults must move inside `init` as nil-coalesced values.
  *One real hole found afterwards, by the lane, and worth generalising:* all ten of those tests
  **injected** `ignoreDefaultDisposition`, so replacing the shipped default with `{ _ in }` turned
  **zero** of them red — the seam was asserting itself. Closed with a test that reads the
  disposition back through `sigaction(2)` (`SIG_IGN` → 1, `SIG_DFL` → 0, verified independently
  before being encoded), which kills that mutation while the other ten stay green. **For any
  injected seam, ask whether one test exercises the REAL default**: if `?? { real thing }` can
  become `?? { }` with the suite green, none does. That test restores the disposition it found —
  leaving `SIGTERM` ignored would make the test runner unkillable by `kill`.
  *And chasing that last caveat found something bigger: **the suite already does it, 39 times.***
  An `AppState` built WITHOUT the injected seam moves this process's dispositions from `[0, 0]` to
  `[1, 1]` — SIGTERM **and** SIGINT ignored — because `init` runs the shipped `signal(sig, SIG_IGN)`.
  So `xctest` becomes unkillable by `kill` and needs SIGKILL. Proven by flipping the new test's own
  `AppState` to `terminationSignals: nil` and watching it fail with exactly that pair, so it is a
  reproduction rather than a reading. **13 files still do this**, pinned by name and count in
  `TestRunnerSignalHygieneTests` — a NAMED gap, not a fix: those suites are sound, converting them
  is a mechanical sweep, and — the stronger reason — the failure is **invisible to the suite by
  construction**: all 39 sites pass today, and the damage only appears to whoever tries to `kill`
  the runner. A pinned count is the only thing that makes a silent out-of-band cost visible, so the
  test stays even after the sweep. **Blast radius measured, not assumed:** the parent shell reads
  `[0, 0]` before AND after a full suite run, so the leak is confined to the `xctest` child and does
  not escape to the machine — worth stating, because "the suite alters the machine" would overstate
  it, unlike the mic hijack which genuinely reached the hardware. The general form:
  **a production default that is right for the APP can be wrong for the TEST PROCESS**, and a green
  suite says nothing about what the suite did to the process it ran in.

Closed 2026-07-30: the review harness that works with a locked screen, the ffmpeg PATH bug, the
keyboard-reachable window, the inflection markup leaked to the user, the sidebar column width, the
refusal-as-title guard, default meeting selection, and four of the seven design "findings" that
turned out to be wrong.

### 0. THE DESIGN HAS NOW BEEN LOOKED AT (2026-07-30) — and it is wrong, as you said

First actual visual review in this project's history. `open "clew://library"` +
`screencapture -l <windowid>` + reading the PNG.

**⚠️ RE-CHECKED THE SAME DAY: FOUR OF THE SEVEN FINDINGS BELOW WERE WRONG**, including the one
filed as priority 1. They were struck rather than deleted, because the failure mode is worth
more than the list: *I read a screenshot and attributed an ENVIRONMENT state, and two invisible
columns, to the code.* Looking is necessary and it is not sufficient — an observation still
needs a mechanism before it becomes a defect.

1. ~~**The window is LIGHT; the validated mockup is DARK.**~~ **MIS-DIAGNOSIS — there is nothing
   to fix, and "fixing" it would have broken light mode.** The machine is IN light mode:
   `AppleInterfaceStyle` is absent from the global domain, `System Events → dark mode` returns
   **false**, and `AppleInterfaceStyleSwitchesAutomatically` is **1** (auto day/night switching).
   The app carries no `preferredColorScheme` and no `NSRequiresAquaSystemAppearance` anywhere in
   `swift/Sources/` or either Info.plist — so it is OBEYING the system, which is correct
   behaviour. It renders dark properly when told to: proven by rendering the real view tree under
   `NSAppearance(named: .darkAqua)`. `design/direction-b-glass.png` is dark because the machine
   was dark when it was mocked up. **Do not hardcode dark** — that would override an explicit
   user setting and break the light half of an auto-switching Mac.
2. **The sidebar is visually deformed** — a huge rounded white blob, an oval wider than its
   column, bleeding past the bottom edge. Cause: `.glassEffect()` sat on the `List` rather than on
   a container, so it clipped itself into a capsule instead of backing the rail. **CONFIRMED by
   independent reproduction** off-screen from the real view tree, so this one has a mechanism, not
   just a sighting. The mockup treats the rail as a container background
   (`mockup.html:95` — `background: var(--bg-sidebar); backdrop-filter: blur(28px)`).
   **Only HALF-fixed by `c2fef97`** (2026-08-03 audit): that commit removed the opaque
   `.background(.background)` over the glass but **never moved `.glassEffect()` off the `List`**
   — at HEAD it still sits there (`LibraryWindow.swift:36`), the exact configuration this finding
   blames, while the inspector has it on its container. See the open list, item 4.
   *The black selected pill in the same screenshot is an off-screen artifact, NOT a defect:*
   sampled at **(0,0,0)** in a render against **(225,226,226)** in the real window.
3. ~~**Speaker avatars are absent.**~~ **WRONG — they are built and wired.**
   `MeetingDetailView.swift:129` renders an 18pt coloured disc via `SpeakerAvatarStyle`
   (`:141-150`).
4. ~~**No RMS envelope strip.**~~ **WRONG — also built and wired.**
   `MeetingDetailView.swift:15-19` draws `EnvelopeStrip` whenever `envelope.json` exists.
5. **The right column is ~60% empty** — and this is the finding that explains 3 and 4. No meeting
   is selected by default (`LibraryWindow.swift:8`), so the detail column shows
   `LibraryEmptyState` and everything in `MeetingDetailView` is off-screen. Avatars and the
   envelope strip were reported "absent" because **nothing in that column was rendering at all.**
   So selecting a meeting by default is not cosmetic: it reveals two features already paid for.
6. ~~**Five rows read "Sans titre"**~~ — **DONE** (`b3b8628`), see § 2.7.
7. **The search field renders top-right, marooned from "Réunions"** — the observation stands; the
   first diagnosis and the first FIX proposal were both wrong. It is not in the detail column: it
   is attached to the list column (`LibraryWindow.swift:113`) with `placement: .toolbar`, which
   hoists it into the window toolbar. And it is **not a one-argument change** — I rendered
   `.toolbar`, `.sidebar` and `.automatic` side by side off-screen and all three produced
   **byte-identical** output (55218b ×3, `/tmp/win-spike/pl-*.png`), i.e. on macOS
   `NavigationSplitView` puts a `.searchable` field in the toolbar whatever you ask for. Putting a
   search box in the list-column header the way the mockup does (`mockup.html:112`, inside
   `.list-hdr`) therefore means **not using `.searchable`** for it — a plain `TextField` in a
   header view above the `List`. That is a real change with a real trade-off (losing the system
   search affordances, `⌘F`), so it needs a decision, not a patch.

What DOES match: the amber/green pills (`2 non ancrés`, `3 actions`) are the mockup's style,
summary excerpts render, search exists, and "non vérifiée" appears correctly on unchecked
meetings — the three things built earlier today.

**Two measurement notes.** `find ~/clew -name envelope.json` now returns **2** files, not
the 1 recorded below — re-measure before quoting either. And the AX tree returned **55 lines**,
not 0: it carries every row's text with pixel frames (`@433,322 174x16`), which is enough to
measure spacing. What it lacks is `.accessibilityIdentifier` on the *interactive* views, so
elements can be read but not reliably ADDRESSED.

**⚠️ THE `screencapture` LOOP IS BLOCKED WHEN THE SCREEN IS LOCKED — and it was, minutes later.**
`ioreg -n Root -d1 -r | grep CGSSessionScreenIsLocked` → `Yes`; the library window then reports
`onscreen=no`, `AXWindow` count drops to **0**, and `screencapture -l` refuses it. So the
documented review loop silently requires the user to be sitting at an unlocked machine, which is
the opposite of reviewing autonomously. **Replacement DONE and in use** — `§ 2.0`. **Dead end,
measured, do not retry:** SwiftUI's `ImageRenderer` draws `List` as a yellow no-entry placeholder
and `glassEffect` as nothing — useless for precisely the two things under review.

### 1. The design — three ABSENT elements built on 2026-07-30; the rest still needs your eyes

Rejected twice with no part named. Rather than ask a third time, the mockup was diffed against the
sources, which turns part of the question into presence/absence facts that need no judgement:

- **There was no search field at all** — `grep -rn "searchable\|Rechercher" swift/Sources/` returned
  **zero**, while the mockup puts one in the list header and the target PNG shows a "Rechercher" pill.
  The window could not search its own library. Built: filters title + date, composes with the sidebar
  filter so typing inside "Avec actions" narrows it.
- **List rows carried no summary excerpt** (mockup `.i-s`, 2-line clamp), so the middle column never
  said what a meeting was ABOUT — its whole job when scanning the next morning. Built, 0.11 ms/row
  against the 0.44 ms sidebar reference, reusing `MeetingInspectorState.loadSummary` so `output.format`
  is honoured.
- **Badges were bare coloured text, not the mockup's filled pills.** Built as one component with
  amber / green / grey variants at the mockup's padding, radius and weight.

**What this does NOT settle.** These three were absent. The window HAS now been looked at (§ 0
above), which turned the judgement checks in `APP_TEST.md` § Design pass from unanswerable into
partly answered — but **whether it reads well is still yours**, and an image cannot supply that.

Do not accept "the tests are green" as progress here, from me or anyone: 413 green tests say nothing
about how the window reads. That substitution has already been made twice.

### 2. THE NEXT DESIGN BATCH, re-ordered after the § 0 re-check

Three items are struck: two were already built (invisible behind the empty detail column) and one
was a mis-diagnosis of the machine's own setting. What is left is smaller and better grounded.

0. ~~**A review harness that works with the screen LOCKED.**~~ **DONE.**
   `bash scripts/ui-evidence/render.sh /tmp/ui-render` → `library-light.png` + `library-dark.png`,
   off-screen, works locked, renders the REAL `LibraryWindow` (it lives in the test target so it can
   `@testable import OwnscribeMenuBar` — the standalone-`swiftc` route hits a type-checker timeout and
   pushes you toward a hand-built replica, which is how a harness ends up validating a design the app
   does not have). It prints its own CANNOT-VERIFY list; read it before trusting a render.
   **It found a user-visible bug on its first correct reading** (`878de73`): the header was printing
   `^[1 voix](inflect: true)` verbatim, guarded by a test that asserted the broken string.
1. ~~**Make the window honour Dark mode.**~~ **STRUCK — it already does; the machine is in light
   mode.** See § 0 finding 1. Hardcoding dark would override the user's auto-switch setting.
2. **Fix the sidebar glass** — **NOT DONE, and this entry previously said "CODE DONE" — that was
   an intention recorded as a delivery, third instance in this repo (2026-08-03 audit).**
   What `c2fef97` actually did: removed the opaque `.background(.background)` that painted OVER
   the glass (real, kept). What it never did: move `.glassEffect()` onto a container —
   `LibraryWindow.swift:36` still chains it on the `List`, the configuration § 0 finding 2 blames
   for the deformed oval rail, while `MeetingInspector.swift:78` correctly has it on its ZStack.
   Why the suite never noticed: `GlassPlacementTests` asserts `.scrollContentBackground(.hidden)`
   appears within 6 lines ABOVE the `.glassEffect()` — a NEIGHBORHOOD assertion that is true in
   both placements. It never names the modifier's TARGET, so "glass on a container" was recorded
   as delivered without ever being testable. When fixing: pin the target in the test, and pass an
   explicit rectangular shape (`glassEffect(_:in:)` defaults to `DefaultGlassEffectShape()` at
   all 3 sites — SDK `SwiftUICore.swiftinterface:2529`). The transcript keeps its opaque
   background per the HIG content-layer rule (still guarded, still correct).
   **What no harness here can answer is whether the rail READS as glass** — glass, no-glass and
   glass-on-container render byte-identically off-screen. That needs your eye on an unlocked
   screen, after `bash swift/build-app.sh`.
3. **Decide what to do about the search field** — NOT a placement argument. `.toolbar`, `.sidebar`
   and `.automatic` all render byte-identically on macOS `NavigationSplitView` (measured, § 0
   finding 7): the field always goes to the toolbar. Matching the mockup's in-header search box
   means replacing `.searchable` with a plain `TextField` in a header above the `List`, which
   costs the system search affordances and `⌘F`. Worth asking whether the toolbar field is
   actually WORSE before paying that — it is where macOS apps normally put search.
4. ~~**Render speaker avatars.**~~ **STRUCK — built and wired** at `MeetingDetailView.swift:129`.
5. ~~**Draw the envelope strip.**~~ **STRUCK — built and wired** at `MeetingDetailView.swift:15-19`.
   (Both were invisible only because no meeting is selected — see item 6.)
6. ~~**Select the most recent meeting by default.**~~ **DONE** (`1cbb570`) via a pure
   `LibrarySelection.resolve(current:shown:)` — nil→first, filtered-out→first visible, empty→nil, and
   a **still-valid selection stays UNCHANGED** so a finishing pipeline cannot yank you out of what you
   are reading. Confirmed by render: the right column now shows résumé, points clés, actions, pistes,
   the waveform AND the speaker avatars, i.e. items 4 and 5 above were revealed rather than built.
7. ~~**Give slugless meetings a real title.**~~ **DONE** — three rounds, and each round's first
   version was wrong in a way its own tests could not see.
   `MeetingRowTitle.resolve(directory:) -> Pair` returns title AND subtitle from ONE decision, so
   they cannot drift: slug → first non-backchannel transcript line (60 chars) → bare time, and when
   the title IS the time the subtitle drops it (`29 Jul`, not `29 Jul · 15:37`). Confirmed by reading
   a render, not by the test count.
   **The LLM-refusal guard is the part worth remembering** (`8ead39f`): its first version
   substring-matched bare common words (`transcript`, `need`, `please`) and **erased 7 of 10
   legitimate titles** — in an app whose meetings are often *about* transcripts. Both its tests
   passed, because both only asserted the true-positive direction. Now **1/14 false positives, 0/7
   false negatives**, anchored and multi-word, with the keep-list in the tests. Known limit:
   `i-m-feeling-lucky-launch` is still erased by the `i-m-` prefix.
   **CORRECTION (2026-08-03 audit): the "real defence" never got this refinement.** The intended
   design — Python guard on the RAW title before `_slugify`, structural, since slugification
   destroys the punctuation a structural test needs — was never built: `pipeline.py:420-432` is
   the ORIGINAL bare-substring list from `2417a93` (`"sorry"`, `"please provide"`,
   `"transcript of"`…), untouched since, with zero keep-a-legitimate-title tests
   (`TestGenerateTitleSlug` asserts only the reject direction). The 1/14 FP / 0/7 FN numbers
   above describe the Swift BACKSTOP; the guard that runs FIRST still has the 7-of-10-titles bug
   shape. Open list, item 8.
8. **Add `.accessibilityIdentifier` to the interactive views.** The AX tree already yields 55 lines
   with pixel frames, so spacing CAN be measured today; what identifiers add is stable ADDRESSING of
   controls. Lower priority than previously recorded.
9. ~~**Sidebar labels truncate.**~~ **FIXED** (`0736ed1`) — at the third diagnosis, and the first two
   are worth keeping because both were plausible and both were wrong.
   `.navigationSplitViewColumnWidth` was applied to the **`List` inside** the sidebar's `ZStack`
   (the `ZStack` exists to host the banner overlay), so `NavigationSplitView` measured a container
   with no width preference and collapsed the column. Moved onto the `ZStack`; `ideal` returns to the
   mockup's own **216** and the descriptive labels stay. Nothing had to be sacrificed — which is what
   distinguishes a root cause from a plausible one.
   - **Wrong diagnosis 1: "the labels are too long."** Measured with `NSFont`: the longest,
     `Toutes les réunions`, is **117pt**; a row spends ~73pt on inset + icon + gaps + badge, so ~190pt
     of a 216pt column. They fit. Shortening them was tried and **reverted** (`db59d2b`) — it fixed
     nothing and turned `Non ancrées` into `Ancres`, naming the PRESENCE of anchors on the row that
     selects meetings whose claims **LACK** evidence. No test asserted any sidebar label, so the
     inversion passed the entire suite.
   - **Wrong diagnosis 2: "AppKit's persisted split frame overrides it."** The frame IS persisted
     (`defaults read com.ownscribe.menubar` → `"NSSplitView Subview Frames library…"` at 216pt) and it
     is NOT the cause: the renderer runs in a process with no such default and truncated identically.
   - **What settled it:** an A/B changing exactly ONE variable — the same `List` at the same
     `ideal: 216`, once bare and once inside the `ZStack`. Bare, labels whole; wrapped, all four
     clipped. My first attempt varied two things at once and pointed at the banner.
   Guarded structurally (a column width is invisible to any view-host test here): the test reads
   `LibraryWindow.swift` and fails if the declaration sits above the `ZStack`'s closing brace.
10. **The CLI-missing banner is unreadable** — a 200-character message inside the 216pt sidebar
    `ZStack` wraps to ~20 lines and overlaps the sidebar items. Visible whenever the CLI is absent.
11. **The inspector shows a bare `—` under every key point** where the mockup has a timestamp chip.
    Correct per `APP_TEST.md` (`—` means "no evidence found") but a column of dashes reads as broken
    rather than as unverified. Needs a legible empty state, not a data change.

After each: render both appearances with the § 2.0 harness and **read the PNG**. The old loop
(`open "clew://library"` + `bash scripts/ui-evidence/capture.sh Clew /tmp/ui-ev`) still
works when you are at an unlocked machine — activate the app first, since `screencapture -l` fails on
a window that is not frontmost — but it cannot be the harness's only path.

### 3. Needs one real recording — one item left, and it is smaller than it was

- **The clickable evidence chip → scroll**: logic is verified against the real 27-July meeting via
  `/tmp/ms-fixture`, but the window reads `~/ownscribe` and no meeting there has usable anchors, so
  a fresh recording is the only way to see it in the app.

Closed on 2026-07-30 by a real 8-second test recording, which is the argument for making them:

- ~~**Whether the mic permission prompt appears.**~~ The record button worked; audio captured at
  48 kHz, `mic.wav` written, peak −17.8 dBFS (room tone, no speech — the user did not speak, as
  intended).
- ~~**Whether `resume` writes `anchors.json` + `envelope.json`.**~~ It does. All four artifacts
  produced.
- **But the recording exposed a worse bug, now fixed** (`e345bf8`): the pipeline exited 1 six
  seconds after stop with `ffmpeg is not installed`. A Finder-launched app inherits launchd's
  minimal PATH, which has no `/opt/homebrew/bin`, so **transcription worked from a terminal and
  could never work from the app** — and the failure lands after the audio exists. Fixed by
  resolving the child's PATH rather than special-casing ffmpeg.
- ~~**Cosmetic fallout:**~~ **FIXED** (`8ead39f`, `b3b8628`). An empty transcript made the summariser
  reply "I'm sorry, but I need the transcript…" and that reply became the directory name —
  `2026-07-30_1141_sure-please-provide-the-transcript-of-the-meeting` is still on disk and is
  deliberately NOT renamed (real user data). The generator now guards the RAW title before
  `_slugify`, and the window hides the refusal on the legacy directory. Details and the
  false-positive trap: § 2.7.

### 4. The 2026-07-29 sweep list — 6 of 8 CLOSED on 2026-07-30, 2 still open

Fixed, each mutation-verified. Five builders were killed mid-task by an API stream stall; their work
survived only because it was on disk, and **every one of the six lots needed correction before it
could be trusted**
— which is the argument for reviewing a dead agent's output rather than merging it.

- ~~**`checkHasAudio` reads only the first 48,000 frames.**~~ **CLOSED, and it was LIVE, not
  "suspected".** One second at 48 kHz. Measured through production's own `checkTracks`:
  `~/clew/2026-07-27_1531/recording.wav` is a real 238.7s recording, whole-file peak 0.999,
  first audible sample at **5.33s** — it reported `hasContent=false` and wore the BUG4 ⚠ that means
  "your recording failed". `2026-07-27_1352` is silent end to end and correctly still warns. That
  pair is the discriminator. Now a chunked full scan with early exit; worst case (a silent file,
  which cannot exit early) measured **0.25s**. A bigger fixed window was rejected — same bug, longer
  fuse.
- ~~**`openAudioFileWithFrames`'s zero-frame branch is uncovered.**~~ **CLOSED** — both branches
  covered; accepting zero-frame files turns the new test red.
- ~~**`ProgressEvent.detail` is decoded then discarded.**~~ **CLOSED.** A detail now updates the
  detail alone, keeping the step and fraction it arrived under — a detail event carries no fraction,
  so overwriting would reset the bar to indeterminate. `.complete`/`.fail` stay no-ops **on purpose**,
  now pinned by a test: assigning a terminal phase from the progress stream is what once let a
  finishing pipeline clobber a live recording.
- ~~**`MeetingRow` merges two of the three anchor states.**~~ **CLOSED** — the row now says
  "non vérifiée" in secondary text, deliberately not amber: unchecked is unknown, not bad. All six
  meetings on disk are in that state, so the library used to read as fully verified.
- ~~**The sidebar badge is an unqualified lower bound.**~~ **CLOSED, with a second defect found
  underneath.** It shows "1+" when any meeting lacks the data. But zero-known-with-unknowns first
  rendered **"0+"**, which reads as "no problems, plus some unknowns" when the truth is that nothing
  was checked — and that is the only path visible on the real disk. Zero-with-unknowns now renders
  NO badge; a real zero over fully-checked meetings still renders "0", because that one is
  information.
- ~~**`WindowActivationPolicy.resetForTesting()` is test-only production code.**~~ **CLOSED** — the
  reset hook was a symptom; the disease was process-wide mutable state. Now an instance with an
  injected apply-policy closure. ~~`GlobalHotKeyRegistration.unregister()`~~ deleted (no callers,
  `deinit` does the same work).
- ~~**`_capture_prep_output` is dead and three tests patch it.**~~ **CLOSED** — wrapper deleted, the
  three tests patch `_capture_download_output` (what `prepare_models` actually reaches) and each
  asserts the call happened, so the inertness cannot return silently. Renaming the target kills all
  three by name; against the old version the same mutation left them green.

**Still open, deliberately — the two the stalled agent never reached:**

- **`PipelineRunner.cancel()` still has no caller**, so a multi-minute transcription cannot be
  stopped. Decide: wire it to a control, or delete it. If wired, it must not leave `phase` stuck on
  `.processing` and must not clobber a phase that has already moved on.
- **`registerTerminationSignalHandlers` still has zero test references** (`AppState.swift:108`) —
  the SIGTERM/SIGINT path to `restoreUnmutedOnQuit`, the highest-blast function in the app. Needs a
  seam so registration and the handler body are testable without raising a real signal, and without
  adding a test-only method to production.

**Two traps this batch produced, both worth keeping:**

- **A test can pass while the production function it names is fully sabotaged.** Four badge tests
  computed `count` and `hasUnknowns` themselves and fed them to `badgeText`, never calling
  `LibrarySidebar.sections`. Proof: sabotaging `sections()` to always claim complete data left **all
  21 tests green**. Rewritten through `sections()`, the same sabotage kills 2.
- **A new function with tests and no callers is not a fix.** `UnanchoredClaimBadge` shipped with 4
  green tests, zero production callers, and logic that returned nil for BOTH `nil` and `0` — it
  relocated the merge it was meant to remove. Same shape as `silence_timeout`. Trace a feature to its
  consumer.

### 5. Deferred by earlier decision, unchanged

Per-speaker envelope lanes · live transcript preview while recording · live vumeters in the menu bar
(`AudioLevels.computePeakLevel` already computes the value and only writes it to `stderr`) ·
diarization/language/output-dir in Settings (still TOML-only) · `AppState` re-reading config after
Apply (it reads once at launch, so the pane says restart) · the `.badge()` render site, which needs a
view-host test — the thing that deadlocked this project twice for 29 minutes holding the SwiftPM
lock · the AirPods mute case, irreducibly manual · MPS diarization until the token pass clears it.

---

## Status: 637 Python + 468 Swift green, every gate green (`git log --oneline origin/main..main | wc -l` for what is held back).

Measured at the END of 2026-07-31, after the seven-item batch: `bash scripts/check.sh` →
**`CHECK=0` read from a captured variable, 10 gates ok / 0 FAILED**, including the release build.
Swift → **422 XCTest (`Executed 431 tests, with 9 tests skipped and 0 failures`) + 46
swift-testing = 468**.
Python **inside check.sh** → **637 passed, 1 skipped, 7 deselected**.
`/usr/bin/log show --last 5m | grep -cE 'PauseIO|ResumeIO'` → **0** after the full run and after
every mutation run, so nothing reached the real input device.

**The BUG5 staleness gate fired again, and the harness again reported "exit code 0" while
`CHECK=1` sat in the log** — the run had genuinely failed on
`bin/ownscribe-audio is OLDER than swift/Sources/OwnscribeMenuBar/AppState.swift`. Correct
behaviour: the batch edited Swift sources. Closed with `bash swift/build.sh`, not with an argument
about which target holds which file — that reasoning is what shipped BUG5 for three days. Read the
exit status from a captured variable; the second run gave `CHECK=0`.

Two process failures of mine from this batch, recorded because both are cheap to repeat:
`git commit --amend` in this shared tree rewrote a peer lane's commit message (HEAD had moved in
the seconds between; restored with `reset --soft`), and a mutation claim went into a commit
message from reasoning rather than measurement — the real arithmetic was one new red per mutation,
not "red in two tests". Both are now in `.claude/skills/swift-suite-hygiene/SKILL.md`.

Measured at the END of 2026-07-30, after the render harness and the day's fixes:
`bash scripts/check.sh` → **`CHECK=0` read from a captured variable, 0 failed gates**, including the
release build. Swift → **385 XCTest (`Executed 394 tests, with 9 tests skipped and 0 failures`) + 46
swift-testing = 431**. Python **inside check.sh** → **637 passed, 1 skipped, 7 deselected**
(`check.sh:23` runs `-m "not hardware"`).
`/usr/bin/log show --last 10m | grep -cE 'PauseIO|ResumeIO'` → **0** after the full run, so nothing
reached the real input device.

**Both totals move between runs for ENVIRONMENT reasons — check before calling it a regression.**
The 9 Swift skips are the hardware-gated tests (`RealHardwareMuteTests`,
`RecordingControllerMergeFailureTests`, `AnchorEvidenceRealMeetingTests`, `EnvelopeDocumentTests`)
**plus** the new `DesignRenderTests`, deliberately behind `OWNSCRIBE_RENDER_UI=1` so the default
suite does not pay for a render. And Python prints `638 passed` or `637 passed, 1 skipped` depending
on whether `/tmp/ms-fixture` still exists: `tests/test_anchoring_context_contains_token.py:24` skips
itself when a `/tmp` sweep has removed the real-meeting fixture. A Python count is meaningless
without its invocation AND the state of `/tmp`.

The BUG5 staleness gate fired on the first attempt of two separate runs — correctly, since the lots
edited Swift sources —
and the harness reported **exit code 0 while a gate had FAILED inside**, which is exactly why the exit
status must be captured into a variable and read from the log rather than taken from the runner. Fixed
with `bash swift/build.sh`.

Measured 2026-07-29 on the merged tree, not quoted — and I first typed 355 here before running the
command, which is the fourth time today that writing a number failed as a separate step from
measuring it. `bash scripts/check.sh` → **`CHECK=0`, 0 gates failed**, including the release build;
Python **inside it** → **636 passed**, because `check.sh:23` runs `-m "not hardware"`. A Python count
without its invocation is meaningless — an independent reviewer and I once reported 635 and 629 for
the same tree before reconciling them. Swift → **330 XCTest
(`Executed 334 tests, with 4 tests skipped and 0 failures`) + 23 swift-testing = 353**. The 4 skips
are the hardware-gated tests, by design. `/usr/bin/log show --last 5m | grep -cE 'PauseIO|ResumeIO'`
→ **0** after that full run, so nothing in the suite reached the real input device.

Read the exit status from a captured variable, never off a pipeline: on the first run of this batch
the harness reported "exit code 0" while `CHECK=1` sat in the output, and the real failure was the
BUG5 staleness gate (`bin/ownscribe-audio` older than `SettingsView.swift`). Fixed with
`bash swift/build.sh` — that gate firing is it working, and it fires on ANY Swift edit, including
menu-bar-only ones the capture binary does not contain.

Both frameworks must be counted: `swift test` prints an XCTest total AND a separate
`Test run with N tests` line for swift-testing, so every "276 Swift" in this file's history was
XCTest-only. And do not pipe the run through `tail` to read a total — it truncates the summary away,
and inside a `> file` redirect it destroys the number on disk.

**⚠️ THE DESIGN IS NOT GOOD. Rejected on 2026-07-28, and rejected AGAIN on 2026-07-29** after a
rebuild that shipped 11 changed files. Nothing was done to the design between those two rejections —
the second one confirms it, it does not add information. Still nobody has named a part.

**And the 2026-07-29 rejection came with a defect that made the app unusable, which is the more
useful signal:** clicking Record reported missing permissions and refused to start. Root cause, found
in the log rather than guessed: `AVCaptureDevice.authorizationStatus` returns `.notDetermined` until
something asks, `preflightMicrophoneAccess` required `== .authorized`, and **no code in the app ever
called `requestAccess`** — `grep -rn requestAccess swift/Sources/` returned nothing. Since a missing
`[audio]` section means `mic ?? true`, the mic was always required, so the record button could never
work on a machine that had never answered a prompt it was never shown. The preflight's detail text
goes to `stderr`, which a Finder-launched app has nowhere to display, so the banner said "System
Audio Recording **or** Microphone" without naming either. Fixed: the app now requests when the answer
is unanswered, fails closed on a real denial, and names the missing permission with its exact Settings
path. Mutation-verified four ways.

And read how this line got here, because the mistake is worse than the design: earlier
on 2026-07-28 this file claimed the Glass direction was delivered, on the reasoning that
raising the deployment target to macOS 26 made standard components adopt Liquid Glass
automatically. The user opened the app, saw stock SwiftUI, and said so. That was corrected,
`glassEffect()` was applied to the sidebar and inspector, avatars and an envelope strip were
built — and then **the exact same error was repeated**: this line was rewritten to say the
window "now looks like the design you validated", again with **zero visual verification**.
262 tests green is not a design check. It never was.

**The rule, and it has now been broken twice in one day:** a claim about APPEARANCE requires
LOOKING. Not a passing suite, not 3 `glassEffect` call sites, not a symbol present in the
binary. Those prove the code runs; they say nothing about whether it reads well. If nobody
has looked, the honest status line is "unverified", never "matches the design".

**Also learned, at a real cost:** `screencapture -x` of the full screen is NOT a usable
verification method on this machine. The one attempt captured confidential content unrelated
to this project and had to be deleted immediately. Any future visual check must target the
app window ALONE (`-l <windowid>` or `-R` on its frame), never the desktop, and never while
other work is on screen.

**What is NOT yet known:** which part of the design is wrong. "Pas bon du tout" is a verdict
on the whole, so the next step is to look at the window WITH the user rather than guess at
spacing or colour and iterate blind against a target nobody has seen.

**⚠️ BUG5 WAS STILL LIVE UNTIL TODAY, in the binary the pipeline actually runs.** The July fix landed in Swift and never reached production: `coreaudio.py` prefers `bin/ownscribe-audio` over anything in `.build`, `bin/` is gitignored, and only `swift/build.sh` copies into it — so the shipped binary sat three days older than the fix and still halved playback speed. Measured on one real dual-track capture: `bin/` gave `recording.wav` **12.81s @24000Hz** from 48 kHz sources; `.build/` gave **5.52s @48000Hz**. The signature is in your retained meetings — the two from July 24 are 24000Hz.

Fixed in `001e93e`: `bin/` rebuilt, the e2e test now resolves the binary through production's own `_BINARY_CANDIDATES` and asserts the merged sample rate **equals** its sources', and `check.sh` gained a staleness gate that names the newer Swift file. **Any recording made before today from the CLI plays back at half speed — `./rec.sh redo <dir>` re-merges it correctly from the retained tracks.**

**The window now surfaces `.failed` and the unverified-mute warning** (`b8596e7`, W0-7). A banner in the glass rail — never the content layer — with the decision in a pure `bannerState()`: an error outranks the mute warning, and the mute banner is deliberately **not dismissible**, because a warning that the call can still hear you must not be silenceable while it is true. `dismissFailure()` is what makes the error surface usable at all: `.failed` previously had no exit but a retry, and when the cause persists the retry re-fails. `scripts/check.sh` is the CI replacement — 9 checks, including the release build.

**THE TWO MUTE CHECKS THAT GATED EVERYTHING ARE DONE — automated, not deferred to you.** With the AirPods disconnected the built-in mic became the default, which removed the one case the suite cannot assert against (the documented macOS Bluetooth mute bug), so both checks were written as real hardware tests and passed:

```bash
OWNSCRIBE_TEST_REAL_MUTE=1 swift test --filter RealHardwareMuteTests   # 3 tests, 0 failures
```

- A mute you made yourself in System Settings **survives quitting the app** — the app does not silently undo it.
- A mute the app made **is undone on quit** — the mic is not left muted for other apps.
- Toggling through the app takes ownership even when the mute started as pre-existing.

Verified on the real device (mic `not-muted` before, three green, `not-muted` after) and mutation-checked: removing the `appOwnsMute` guard turns the pre-existing-mute test RED against real hardware, and the mic was still restored afterwards, which proves the teardown holds on the failing path too. `setUp` records the state it found, `tearDown` restores it and ASSERTS the restore, and the suite skips itself if the default input is Bluetooth.

**Real end-to-end tests now exist, not only unit tests.** `tests/test_real_capture_e2e.py` drives the shipped `ownscribe-audio` binary (5 tests, `@pytest.mark.hardware`, so `check.sh` skips them):

```bash
uv run pytest tests/test_real_capture_e2e.py -m hardware    # 5 passed
```

Writing them corrected three assumptions about the binary, which is the argument for having them: it has no `--duration` flag (it records until SIGINT, so the tests stop it the way `rec.sh` does), it prints usage on **stderr**, and it writes **IEEE float32** — which Python's stdlib `wave` refuses outright, so the tests read via `soundfile`, the same float32 `envelope.py` depends on. They also PLAY sound while capturing, which is load-bearing: the tap records what the machine OUTPUTS, so on a muted system it correctly produces a valid 48 kHz stereo float header with **zero frames**. My first version captured that silence and blamed the binary. Mutation: replacing `afplay` with a sleep turns 2 of 5 red.

**The test suite no longer touches your microphone.** Running `swift test` used to degrade the machine's audio: 0 CoreAudio PauseIO/ResumeIO cycles before a run, **7920 after**, with the AirPods Max input dropped to 24 kHz (the HFP phone-call profile) instead of 48 kHz — which dulls playback in every app until macOS renegotiates. Three suites reached the real input device. Fixed in `25d3282`; a full run now measures **0 cycles**. If you ever see the mic sitting at 24 kHz again, that is the symptom, and `/usr/bin/log show --last 30s | grep -cE 'PauseIO|ResumeIO'` is the meter (use the absolute path — a zsh function shadows `log`).

One test is deliberately skipped: the merge-failure path only runs with a live `MicCapture`, so it needs `OWNSCRIBE_TEST_REAL_MIC=1` and built-in hardware. A hardware-free test covers the same guarantee.

**⚠️ `5c00efd` is COMMITTED BUT NOT PUSHED, deliberately.** It changes the system-wide mute path, and its central guarantee — that the app never unmutes a mute you made yourself — cannot be verified without hardware. See "What W0-2/W0-3 changed" below for the two checks that need you; once they pass, push it. The app is signed and installed at `/Applications/Clew.app`; `swift/build-app.sh` installs it and refuses to leave a stale bundle behind. There is no CI — `bash scripts/check.sh` is the replacement and runs 9 checks locally, including the release build.

**⚠️ ONE THING NEEDS YOU: which part of the design is wrong.** The window HAS now been seen — twice on 2026-07-28, and rejected both times (see the top of this file). What has never happened is a *specific* reading: "pas bon du tout" is a verdict on the whole, and nobody has named a part. So this is not "open it and say what you think" any more; it is "open ⌘0 and tell me which of the eight checks in `APP_TEST.md` § Design pass fails, and how". No audit can close this, and no amount of guessing at spacing can either.

**The installed bundle predates `0834f14` and `7a95e66`.** Re-run `bash swift/build-app.sh` before judging appearance — otherwise you are looking at older code. (Never let an agent run it: it `rm -rf`s the installed bundle and its TCC grants.)

**A full code review (2026-07-27) found 14 issues; 11 were real and are now fixed.** Four independent readings ran over the same diff — an automated pass, a lead audit, an adversarial reviewer that re-executed every claim, and a late planner — and *each one found defects the other three missed*. The worst was found two hours after everyone had declared the batch done: `silence_timeout` was plumbed all the way to the tap but the callback reached nothing, so the app still never auto-stopped. See "What the review changed" below.

**Never trust a "pushed" claim in this file — run `git log --oneline origin/main..main | wc -l`.** This sentence read "Everything is pushed" while 14 commits sat local for most of 2026-07-29, and the first fix pinned a hash that was stale one commit later, which is the same rot with an extra step. A statement about mutable state belongs in a command, not in prose. `design/directions.html` holds the three visual directions that were mocked up; **Glass** is the one being built.

**Proven on real audio (2026-07-27, a 17.5-min bilingual work call in Google Meet inside Dia):** the CoreAudio tap held for the whole call across app switches and network drops — RMS measured minute-by-minute, zero silent minutes. Diarization separated 3 speakers. The summary stayed factual and wrote "Action Items: None mentioned." rather than inventing commitments, so the BUG2 grounding net holds on real content.

**Transcription is 34% faster** since `8d9943c`: it now sizes CTranslate2 to the performance-core count instead of whisperx's `threads=4` default. Measured on a 90s slice of that call: 30.9s → 20.5s with a word-identical transcript. ⚠️ **NOT REPRODUCIBLE as recorded** — neither the slice file nor the command was kept, so this number cannot be re-derived today. It is reported as a historical measurement, not a live claim; re-measure before relying on it, and keep the input and the command next time.

## What shipped (2026-07-28)

**W0-9 — CLI availability pre-flight check** (8 tests): The app can now warn you BEFORE starting to record that the ownscribe CLI is missing, so you don't record an entire meeting then learn nothing can transcribe it. A banner appears when the CLI is unavailable: *"Audio will be recorded but not transcribed — the ownscribe CLI is missing. Restore it, then run ./rec.sh redo <dir> to transcribe this meeting from its retained audio."* The check runs before starting a recording and once when the window opens. Recording is ALLOWED (not disabled) because the meeting is irreplaceable — the audio survives for later `redo`. The check is cheap (env lookups + one `isExecutableFile`, no PATH walk) and respects the injected `pipelineRunnerFactory` seam. Banner precedence: `.failed` → mute warning → CLI warning → nil, so a real failure or an unverified-mute state always shows first. Tests pin the precedence and prove the factory is called.

**W0-4 — Sidebar counts now populate** (implemented by `builder-counts` in parallel): The action and anchor filters' counts were always zero because no writer existed — they're now computed on every sidebar refresh (0.44 ms, no cache needed). The counts are `Int?` rather than `Int`, because of the six meetings on disk **one** has an `anchors.json` at all and its `anchors` object is `{}` — so **zero have usable anchors**, measured 2026-07-29 with `find ~/clew -name anchors.json` plus a token count on the file. (This entry said "zero of six have `anchors.json`", which was true when written and is now off by one file; the distinction that matters is present-but-empty versus absent, and both must stay distinguishable from a real zero.) Rendering an absent count as `0` would claim "all claims have evidence" for meetings that were never checked, which is the W0-1 anti-hallucination signal failure. Absence → nil → rendered as grayed-out text or a distinct UI state. The trap that can be generalized: when a count's source file may not exist (a late-added `anchors.json`, a deferred check), make it `Int?` so absence cannot masquerade as zero. Scoped as cheap, so no caching layer added.

Both defects had the same shape: values plumbed to consumers that were never called. Neither was detectable by a green suite.

## Open bugs

**None of the W0 series.** W0-5 closed 2026-07-28 in `833c292`.

Deliberately unbuilt, not bugs:

- ~~**Scroll-to-evidence.**~~ **BUILT since `5c481af` (2026-07-29) — this entry was stale and
  contradicted § 3 of this same file (2026-08-03 audit).** The `ScrollViewReader` lives in
  `MeetingDetailView.swift:11` with `scrollToAnchor(_:using:)` at `:44-59`, wired from
  `MeetingInspector`'s `onScrollToAnchor`. (The `21ccb02` removal of the dead button predates
  that.) The remaining gap is § 3's: no meeting on disk has non-empty anchors, so it has never
  fired on live data.
- **The badge call site is review-guarded, not test-guarded.** `.badge(BadgeText.badgeText(for:
  item))` — adding `?? "0"` there survives the suite. Closing it needs a view-host test, which
  deadlocked this project twice for 29 minutes with the SwiftPM lock held. One named line on a
  cosmetic badge against that risk.
- ~~**`SpeakerAvatarStyle.color` maps `SPEAKER_00` and `SPEAKER_10` to the same colour**
  (`hasSuffix("0")`).~~ **CLOSED in `5c49061`, and it was worse than this entry said.** The collapse
  was not two labels but *all* of them: seven concurrent speakers produced **two** colours. Filing it
  as "unreachable on current data" was accurate about the data and missed that
  `SpeakerAvatarStyleTests.speakerEndingIn0GetsBlue` **asserted the collision**, so the suite would
  have gone red on a correct fix — a named test had locked the bug in place. Fixed by indexing the
  palette on the parsed number, which keeps `_00` blue and `_01` purple so the honest assertions stay
  true. Restoring `hasSuffix` turns **5** tests red as the suite now stands, measured 2026-07-29 —
  `5c49061`'s message claimed "exactly the two new tests", which an independent reviewer measured as
  4 at that commit and I re-measured as 5 after two more tests landed. The fix was better guarded
  than its own commit message claimed, and the failure mode is worth naming: the reds are all in
  **swift-testing**, so an XCTest-only grep shows zero and reads as "the mutation survived". A wrong
  number here is the "fix correct AND evidence wrong" class — both must hold, and they fail
  independently. Found underneath
  it: `Int("-1")` parses and `palette[-1 % 7]` **traps** — the guardless mutation exits on signal 5
  with `Fatal error: Index out of range`, i.e. a crash, not a wrong colour. `max_speakers = 0`
  (auto-detect) means nothing bounds the speaker count, so the eighth speaker wrapping onto the first
  colour is now pinned as a known limit rather than left to be discovered in a ten-person call.
- **`AudioTracksPresence` checks existence only.** A zero-byte `mic.wav` would show a green
  checkmark. BUG4 shipped 33.5s of silence past a green suite, so this is the shape to watch.
  *(Now closed in `d6bb0dc` — it reads real frames and excludes zero-byte files. An independent
  mutation confirmed it: replacing the frame check with `duration > 0` turns the real-silent-file
  test RED against the actual BUG4 artifact.)*
- **`SpeakerAvatarStyle`'s and `BadgeText`'s call sites in the views are untested.** Re-grepped
  2026-07-29 rather than inherited: `MeetingDetailView`, `LibraryWindow` and `UtteranceRow` each
  appear in **0** files under `swift/Tests/` (`MeetingInspector` now appears in 5, so the gap is
  narrower than this entry used to claim). Reverting the avatar label to `split("_").last` (which
  rendered `Léa_B` as `B`) or the badge to `?? 0` therefore survives the whole suite. The helpers are
  well covered; their consumption at the render site is review-guarded only. Closing it needs a
  view-host test — the thing that deadlocked this project twice for 29 minutes holding the SwiftPM
  lock — so it stays a NAMED gap rather than a pretended pass. Note the avatar *colour* half of this
  is now genuinely guarded (`5c49061`): the helper's collapse-to-two-colours behaviour would fail
  the suite, even though the call site still would not.

W0-6 (same-minute audio overwrite) is CLOSED in `fe4aba7`. W0-8's wedge and tap leak were
investigated and **REFUTED** on shipped code — `5c00efd`'s run-identity guard closed them as a side
effect; what remains is a latent note. BUG0/1/2/3/4/5 + all 11 review findings + W0-1/2/3/6/7 are
closed, each verified by mutation. See LESSONS_LEARNED.md.

Python-side follow-ups found while scoping W0-4, not yet filed as tasks: `_extract_rare_tokens`
extracts the markdown headings `Summary`, `Points`, `Items` as rare tokens (harmless only because
`anchoring.py:34`'s `if token_anchors:` drops unanchored tokens — anyone "fixing" that drop surfaces
three heading artefacts as evidence), and the FR/EN mismatch caps anchoring at 6 of 7 key points on
the real meeting (an English summary word like "fictitious" cannot anchor to a French "fictif"), so
`unanchored=1` there is correct and not fixable in Swift.

## The Glass batch — what the app gained (2026-07-27, evening)

The design direction is **Glass** (direction B in `design/directions.html`), chosen after three
directions were mocked up against this Mac's real appearance — Dark mode, purple accent — and
against the real RMS envelope of the 27 July call rather than invented bars.

- **The app has a real window.** Three columns via `NavigationSplitView`: sidebar → meeting list →
  detail with an inspector. This was a HIG requirement, not taste: *"Avoid relying on the presence
  of menu bar extras"* and *"Avoid making a dynamic menu item the only way to accomplish a task"*.
  Until now the dropdown WAS the entire interface.
  **⚠️ CORRECTED TWICE ON 2026-07-28, and the second correction is the instructive one.**
  This section originally claimed *"standard components carry Liquid Glass automatically"* — the
  sentence that let the design look finished for a day while the user opened the app and saw stock
  SwiftUI. Raising the deployment target had been taken for the whole job. It is not: what the
  mockup calls Glass is a LAYOUT — speaker avatars, the envelope strip, the HIG type scale, glass
  on the rails — and none of it arrives with a target.
  So the appearance work was done in `45a4f23`. Then the status line was rewritten to say the
  window matched the validated design — **on the strength of a green suite, with nobody having
  looked** — and the user rejected it on sight. Correcting a claim-without-evidence by writing a
  different claim-without-evidence is not a correction.
  Name the OBSERVABLE ("3 glassEffect sites, avatars render") rather than the intention ("the Glass
  direction"), and for anything VISUAL the only observable that counts is a human looking at it.
  The content-layer rule still holds and is now enforced: glass on the sidebar and inspector only,
  never on the transcript — *"Don't use Liquid Glass in the content layer"*, and a transcript is
  content made almost entirely of text.
- **Deployment target raised to macOS 26.** This Mac runs 27 while the package declared `.v14`, so
  the app was being rendered in the pre-26 visual language — the concrete reason it did not look
  like an Apple app here. `glassEffect()` now compiles with no availability guard. Note `.macOS(.v26)`
  does not exist in this toolchain's PackageDescription, so the target is the string `"26.0"`; and
  raising `swift-tools-version` to 6.0 switched every target into Swift 6 language mode, which
  produced 3 real strict-concurrency errors in the CoreAudio path — all five targets are therefore
  pinned to `.swiftLanguageMode(.v5)`. Migrating that audio code is its own piece of work.
- **Claim anchoring** links each summary key point to the timestamps where its rare tokens appear
  in the transcript. On the real meeting: 9 tokens, including Gary at 08:30 — the name the old
  guard missed while flagging three false positives.
- **The pipeline emits an RMS envelope** so the window can draw a timeline without opening a
  400 MB wav. This is what will make an abnormal silence visible.
- **Transcript reading handles both formats.** Meetings already on disk were written before the
  timestamp fix, so a turn's first utterance has no `[mm:ss]`; the reader inherits it from the
  speaker header. On the real transcript: 72 utterances, not the 52 a naive reader sees.
- **The menu bar icon can no longer lie about mute.** Three distinct states — not muted, muted and
  verified, muted but UNVERIFIED in amber — because the old code reported a hardware-refused mute
  as verified. The app said "muted" while Zoom could still hear you.

## What the review changed (2026-07-27)

The two that could have cost you a meeting:

- **The record button bricked itself after a failed merge.** `stop()` set `state = .stopping` before the throwing merge and never restored it; `start()` then returned *silently* while `AppState` still set `phase = .recording`. The menu bar claimed an active recording while nothing was captured, every stop threw, and only relaunching fixed it. Now the state is restored on the throwing path and `start()` throws `alreadyRecording` instead of lying.
- **The app never auto-stopped on silence.** The value travelled config → AppState → controller → tap, and the tap fired `onSilenceTimeout` into a nil optional because the CLI was its only assigner. It logged `[SILENCE_TIMEOUT]` to a stderr nobody reads and recorded forever. Now forwarded end-to-end, and a late timeout after the recording stopped is a no-op (otherwise a perfectly good recording would have flipped to `.failed`).

The rest:

- `[audio] mic` and `silence_timeout` are read from the config. Absent → mic **ON** (a deliberate, documented divergence from `AudioConfig.mic = False`: `rec.sh` always passes `--mic`, and an app that drops your half of every call is the worse failure). An explicit `mic = false` is now honored — before, it was unreachable, so a deliberate choice to mute yourself was ignored.
- The Keychain HF token now reaches the pipeline child's environment. It was write-only dead storage.
- `cpu_threads` is validated at config load, before any recording: `0`→auto, `'8'`→8, `2.0`→2; negative, `'abc'`, `1.5`, `True` and anything above 4x the core count are rejected with a message naming the value. A crash *after* the audio is captured is much worse than a bad thread count.
- `build-app.sh` can no longer destroy your install on a failed build, can no longer compare the wrong binary (a stray `*MenuBar*` match), and no longer kills dev instances or the capture helper.
- `rec.sh` asks Python's real loader instead of grepping TOML, so single-quoted tokens work and a config error is reported as a config error rather than "no token found".

**Three of the fixes' own tests could not fail** and were caught by mutation: a bare `XCTAssert(true)`, a spy asserted instead of the child process, and a `phase == .recording(startedAt: Date())` comparison that is false in every state. A green suite is not evidence — breaking the thing a test defends and watching it go red is.

## YOUR TURN — step 1 is DONE, steps 2 and 3 remain

### 1. Build the app — DONE 2026-07-27

Cert `MeetingScribeDev` created (`C722A95A6314533F47284B33AD4A0B1D7876B1AC`); the app is built, signed and installed at `/Applications/Clew.app`.
Verified: `codesign --verify --deep --strict` → "satisfies its Designated Requirement"; entitlement `device.audio-input` present; `LSUIElement`/`NSAudioCaptureUsageDescription`/`NSMicrophoneUsageDescription` all in `Contents/Info.plist`; the BUG0 fix confirmed in-binary (`strings Contents/MacOS/ownscribe-audio | grep NSAudioCaptureUsageDescription` → hit, and the helper is signed as `com.ownscribe.audio`).

⚠️ **Never delete the cert** — a recreated cert = new identity = macOS resets every permission grant. See BUILD.md.

To launch:

```bash
open /Applications/Clew.app   # the INSTALLED copy, via LaunchServices — not the inner binary, not dist/
```

Note: the app drives `~/meeting-scribe/.venv/bin/ownscribe` (present + executable), not a bundled Python — by design for v1. `OWNSCRIBE_BIN` / `OWNSCRIBE_REPO_ROOT` override it.

### 2. Hardware pass — `APP_TEST.md`

Two of these were closed by automation on 2026-07-28 rather than waiting for you — see the mute tests at the top of this file. The rest are checks that structurally cannot run without your machine (GUI prompts, key injection, a worn Bluetooth device, visual appearance). The ones marked `[x]` note precisely what the automation does and does NOT prove, so nobody reads a green test as broader than it is.

- [x] First launch: permission prompts appear (System Audio Recording + Microphone) and were granted — the 17.5-min call recorded through them
- [ ] Grants SURVIVE a rebuild (re-run build-app.sh → permissions still there; this is what the stable cert is for)
- [ ] **A call recorded with the CURRENT bundle produces `mic.wav` + `system.wav` and labels your voice `Owner`** ← the BUG4 fix; the 17.5-min call predates it, so it captured only the other participants
- [ ] **Auto-stop on silence**: start a recording, leave it silent, confirm it stops on its own after 5 minutes AND that the meeting is transcribed (not merely cut). This never worked before `2000055` — the value was plumbed but the callback reached nothing. Note the app must be rebuilt+reinstalled first: the installed bundle predates the fix.
- [x] **Master mute on the built-in mic — AUTOMATED 2026-07-28.** `OWNSCRIBE_TEST_REAL_MUTE=1 swift test --filter RealHardwareMuteTests` mutes and reads back the real device, and mutation-verified that removing the ownership guard turns it RED. What it still does NOT prove is that a *third-party app* (Zoom) observes the mute — the test asserts the CoreAudio property, not what Zoom's meter shows. That last mile is a genuine you-only check, and cheap: mute from the menu bar during any call and watch their side.
- [ ] Master mute on **AirPods Max 2 / Pro 3** → the fragile case (documented macOS Bluetooth mute bug); if the fail-loud warning fires, that's the guard working, not a break. The automated suite deliberately SKIPS itself when the default input is Bluetooth, because a red there would not distinguish our logic from the platform fault — so this one is irreducibly manual.
- [ ] Global hotkey ⌘⇧M while **Zoom has focus** (only one dev-time positive so far; display-sleep blocked re-verification)
- [x] **Mute → quit → mic is unmuted — AUTOMATED 2026-07-28**, both directions: an app-owned mute is undone on quit, and a mute you made yourself in System Settings is NOT. Note the automated test calls `restoreUnmutedOnQuit()` directly, so it proves the LOGIC; that ⌘Q actually reaches it was established separately by grep (⌘Q, force-quit and logout all route through `willTerminateNotification`) plus the SIGTERM/SIGINT sources.
- [ ] Same via `killall OwnscribeMenuBar` (raw SIGTERM path; note: process name ≠ bundle name)
- [ ] End-to-end recording from the app + Keychain token round-trip

### 3. Token pass — `scripts/verify_with_token.py`

Token already stored (see "Everyday usage" below) — this only needs the community-1 model licence accepted on huggingface.co under the same account.

```bash
uv run python scripts/verify_with_token.py
```

- [ ] Enrollment separation: does 0.65 cosine actually separate YOUR colleagues' voices? (tune if not)
- [ ] MPS vs CPU diarization — run `check_mps_vs_cpu_diarization`, which has never executed. Keep CPU unless it proves MPS produces the SAME segments: pytorch#181650 (open, filed 2026-04-27) crashes pyannote 4.0.4, the version pinned here. "It runs on MPS" is not "it gives the same timestamps".
- [ ] The 5-source capture matrix: `[x]` system audio proven twice — a YouTube test and a real Google Meet call inside Dia. Still to prove individually: Zoom (native), WhatsApp (native), Teams / Discord (web in Dia).

Also: **regenerate your HF token** — the one used during the build transited a chat session.

## The Swift side was independently audited (2026-07-27, late)

Eight mutations over the shipped code, in an isolated copy, on the five areas that carry risk.
Everything held, and two gaps were found and closed:

- **Mute path CLEAN** — the concern that mattered, since `AppState.swift` changed in this batch.
  Collapsing the mute indicator to always-verified → 1 red. Cutting the quit-time unmute retry
  loop to one attempt → 1 red. Dropping the verify-after-set read-back → **6 reds**. Exit paths
  enumerated by grep, not assumed: ⌘Q, force-quit and logout all route through
  `willTerminateNotification`. No uncovered path, and this batch's changes to `AppState` are
  additive only.
- **`TranscriptDocument`** — 72 utterances on the real transcript, not 52, cross-checked as
  52 inline stamps + 20 speaker headers. The one duplicate (`[08:50] OK.`) is real repeated
  speech in the audio, verified at source before being reported.
- **`SummaryDocument`** — "None mentioned." survives verbatim on the real summary. Guarded.
- **`EnrolledSpeakerStore`** — the biometric constraint is structural, not defensive: the decoder
  type declares only `name`, so embeddings are un-decodable by construction. Corrupt, wrong-schema
  and missing files all degrade to an empty list without crashing.
- **`WindowActivationPolicy`** — a stray close cannot drive the counter negative.

**Two properties passed 160 tests while replaceable by a constant**, both now guarded:
`isRecording` (the window's record button would read "Enregistrer" mid-recording — UI asserting an
unverified state, same class as the mute-icon bug) and the parser's double-count guard (header →
stamped line → bare line invents an utterance and puts it out of chronological order). A property
with a single consumer is the shape that escapes coverage.

## What W0-2/W0-3 changed (2026-07-28) — commit `5c00efd`, needs 2 hardware checks

Two ways the app asserted state it had never checked. Both mutation-verified in a `git worktree`
(not a copied tree — a copied `swift/.build` fails to compile on a path-pinned module cache, which
reads exactly like a discriminating test).

- **The menu bar reported the mic as live on every launch.** `isMuted` was hardcoded `false` and
  `readInputMute()` was never called although the device implemented it. A mic left muted by a
  crash, a force-quit or another app read as "Mute" — meaning NOT muted — so you would join a call
  believing you were heard. It is now seeded from the hardware.
- **But seeding alone would have been worse**, which is the part worth remembering. `restoreUnmutedOnQuit`
  fires on every exit path, so a mute *you* made in System Settings would have been silently undone
  when the app quit. The state now separates a mute this app PERFORMED from one it merely OBSERVED:
  ownership is taken only when a set is confirmed by read-back, and an observed mute is displayed
  truthfully and never touched.
- **Stopping a call bricked the next one.** A click during `.processing` was swallowed and the menu
  rendered no start button at all. Allowing it exposed a second defect: `runPipeline` assigned
  `.done`/`.failed` unconditionally, so the finishing pipeline clobbered the live recording — the
  menu would claim "last meeting saved" mid-recording and that recording could not be stopped from
  the UI. Both terminal transitions now go through a helper that declines once the phase has moved on.

Mutations: success guard dropped → 4 of 7 red · failure guard dropped → 1 of 7 (guarded
independently) · ownership check reverted → 2 red · hardware seeding reverted → 8 red.

**The two checks that decide whether `5c00efd` gets pushed** (rebuild first — `bash swift/build-app.sh`):

- [ ] Mute yourself in **System Settings → Sound → Input**, launch the app, confirm the menu shows
      "Unmute" (not "Mute"), then quit with ⌘Q and confirm **the mic is STILL muted**. If the app
      unmuted it, the ownership logic is wrong and the commit must not ship.
- [ ] Mute *through the app*, quit with ⌘Q, confirm the mic **is** unmuted. This is the existing
      guarantee and must not have regressed.

## What comes next, in order

1. **Look at the window** (⌘0). Everything below is cheaper to do once you have said whether the
   Glass direction reads right in practice.
2. ~~**W0-2** — seed the mute state from the hardware at launch.~~ **DONE** in `5c00efd`, pending
   the two hardware checks above.
3. ~~**W0-3** — keep Start Recording alive during transcription.~~ **DONE** in `5c00efd`.
4. ~~**W0-6** — two recordings in the same minute overwrite each other's audio.~~ **DONE** in
   `fe4aba7` + `36fa0b7`. Swift adds a `_N` suffix; Python strips it before appending the title slug.
   Six attempts, because every candidate name parses the DATE and only one keeps the TITLE — the
   discriminator was never `displayDate`. Worth reading the commit if you touch the directory format:
   a `-2` inside the minute field blanks the date, a `_2` between timestamp and slug makes the title
   read `2_project review`, and a greedy `^(.+)_\d+$` strip would have blanked the date on EVERY
   meeting because `1234` is itself `\d+`. All measured through the real `MeetingSummary`, and each is
   now a mutation the tests fail against.
5. ~~**W0-7** — surface `.failed` and the unverified-mute warning in the window.~~ **DONE** in
   `b8596e7`. Reuse `bannerState()` for any further status surface rather than adding a second
   mechanism.
6. **W0-9 — pre-flight the CLI check.** Disable or warn on the record button when `isCliAvailable` is
   false, and when a recording ends that way, say the audio is retained and can be resumed.
7. **W0-4 — wire the sidebar counts.** Parse `summary.md` for `actionItemCount`, read `anchors.json`
   and word-boundary match key points for `unanchoredClaimCount`. Both `Int?`; `nil` means unknown and
   must not be filtered into "Non ancrées" nor rendered as 0. Parse inline — measured at 0.44 ms per
   refresh for 10 meetings, so a cache would only add invalidation bugs.
8. ~~**W0-5 — the envelope strip.**~~ **DONE** — `EnvelopeDocument` + `EnvelopeStrip` read
   `envelope.json` and `MeetingDetailView` draws it; absent file → no strip, because a flat band
   would assert total silence over a full meeting. Of the six meetings on disk **one** has the file
   (measured 2026-07-29: `find ~/clew -name envelope.json` → 1), so absent-means-unknown is
   still the common path. Per-speaker lanes are NOT built. Note `AudioLevels.computePeakLevel` is already live (called from `CoreAudioTapCapture`,
   `MicCapture` and `main.swift`) — the level exists and only goes to `stderr`, so the live vumeters
   are a display to wire up, not a computation to write.
9. **Wire the inspector's anchors to the transcript** — clicking a key point should scroll to its
   evidence. Depends on W0-4's reader.
10. **Settings.** ~~Still a single token field.~~ **Mic on/off and silence timeout are now in the
    pane** (`6c08eec`) — the rest (diarization, language, output dir) is still TOML-only, named as
    deliberately out of scope rather than forgotten. The writer is the interesting part: the config
    holds your HF token under `[diarization]` and had no `[audio]` section at all, so a
    serialize-the-struct writer would have destroyed the token and its four neighbours. It is
    line-oriented instead, preserving every other line byte-for-byte, and it restores the file mode
    after writing because `Data.write(options: .atomic)` is a temp-file-and-rename that would
    otherwise leave the token file at `0644` instead of `600`. Verified: mutating the writer to
    discard the existing text turns the token test RED (re-run independently of the builder's own
    claim), and the real `~/.config/clew/config.toml` is untouched — mtime still 2026-07-27,
    mode still `600`, all five keys present. **`AppState` reads the config once at `init`**, so the
    pane says a restart is needed; live re-application is a separate change and is NOT done.
    **Unverified: how the pane looks. Nobody has looked at it.**

## Performance — what is settled and what is open

Measured on a 90s slice of the real bilingual call, machine idle, same audio each time:

| Config | Time | Words | Verdict |
|---|---|---|---|
| whisperx CPU int8, threads=4 | 30.9s | 74 | the old default |
| whisperx CPU int8, threads=12 | **20.5s** | 74 | **shipped** — identical transcript |
| whisperx CPU int8, threads=16 | 23-25s | 74 | worse: the 4 efficiency cores drag the batch |
| mlx-whisper GPU, defaults | 4.7s | **3** | unusable — drops the content |
| mlx-whisper GPU, tuned thresholds | 3.9s | 46 | still loses a third of the words |

Open leads, in the order worth trying:

1. **Diarization is now the dominant cost** — 0.63x realtime vs ASR's 0.33x. FluidAudio (Swift/ANE, same community-1 weights lineage, CC-BY-4.0 + Apache-2.0, exposes 256-d embeddings so enrollment survives) is the candidate, driven by subprocess like `ownscribe-audio` already is. Validate French + overlap on one real bilingual clip before adopting.
2. **large-v3-turbo** — worth measuring, and the earlier rejection was based on a bad citation. The "CommonVoice15 FR 9.0 vs 10.2" figure came from an SEO blog that relabelled an English-only number. Real French data: turbo is 10-14% relatively worse on READ French, but on the only spontaneous-French corpus found (arXiv:2508.21193, courtroom hearings) it ties or wins (8.2% vs 8.4%) and is much faster. This project's audio is spontaneous. No study exists on FR/EN code-switching either way — measure with `pilot/wer_measurement.py`, which scores switch-span WER.
3. **mlx-whisper** — the 8x is real but so is the content loss. It is a VAD/threshold problem, not a model problem (same large-v3 weights): worth instrumenting, not adopting as-is.
4. `beam_size=1` — ~12% faster, but greedy decoding costs accuracy exactly on accented/technical bilingual speech. Not worth it.

Already optimal, do not "fix": `compute_type=int8`, `batch_size=16`, pyannote VAD (silence already skipped), `condition_on_previous_text=False`.

## Everyday usage

The HF token now lives in `~/.config/clew/config.toml` (chmod 600, outside the repo) and in the login Keychain under service `com.ownscribe.menubar` / account `hf_token` for the app. Nothing to export anymore; `export HF_TOKEN=...` still works as a one-off override.

```bash
cd ~/meeting-scribe
./rec.sh          # English call (Ctrl+C to stop) — output in ~/clew/
./rec.sh fr       # French call ← use this for FR audio
./rec.sh redo DIR # re-transcribe a past meeting from its retained audio
./rec.sh enroll "Sam" clip.wav   # teach a colleague's voice → auto-named next time
```

- **Headphones** = cleanest own-voice/call separation. On speakers, call audio bleeds into your mic track → `echo_cancellation` in config mitigates.
- Audio is RETAINED → any future fix can be replayed over old meetings with `./rec.sh redo <dir>`.

## Closed bugs (all verified + independently audited)

- **BUG0 (CRITICAL)** — CoreAudio tap froze Zoom, no permission prompt. Root cause: no NSAudioCaptureUsageDescription Info.plist embedded → nothing for macOS to prompt with → unauthorized tap stalled CoreAudio ~60s, freezing every audio client. Fix: embedded Info.plist (verified in-binary via otool/strings) + CGPreflightScreenCaptureAccess fail-loud guard.
- **BUG1** — no speaker labels on `resume`. Root cause: `resume`/`reprocess` had no `--diarize` flag. Fix: threaded it through both.
- **BUG2** — summary invented names/action-items. Fix: prompt forbids invention + writes "None mentioned." for empty sections, plus deterministic `grounding.py` (warn-only). Verified with real twice-repeated phi-4-mini inference.
- **BUG3** — mic↔system offset (-28.3s) scrambled transcript order ([59:51]). Root cause was NOT the offset computation (triangulated 3 ways) but `_merge_dual_track_results` handling only offset>=0. Fix: anchor to whichever track started first. Verified on the real repro → Owner at [00:18].
- **Master-mute review findings** — restore-unmute-on-quit only fired on one button path (Cmd+Q/force-quit/logout would have left the system mic muted); fixed via willTerminateNotification + SIGTERM/SIGINT handlers. Plus a near-threshold gate test gap and a double-hardware-fire on the SIGTERM path, both closed.

## Deferred / out of scope (by design)

- Notarization (self-signed is fine for personal use; only needed to distribute to other Macs).
- Target-speaker extraction for the conference-room simultaneous-overlap case (physical ceiling — enroll + manual cleanup instead).
- Bundling Python + models into the .app (v1 drives the existing repo venv).
- MPS as default (CPU until the token pass clears it; the ASR path is CPU-bound anyway — CTranslate2 has no Metal backend).
- AirPods-gesture mute trigger (audioaccessoryd) — optional enhancement, hotkey + menu toggle cover both device types.
