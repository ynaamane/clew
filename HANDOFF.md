# HANDOFF — reprendre le projet dans ce repo

Contexte de construction (2026-07-23 → 08-03), écrit pour pouvoir reprendre le travail depuis ce dossier sans relire l'historique complet.

## Livraison 2026-11-27 — enregistrement, micro et sortie de l'app, groupe recording-mute (NON COMMITÉ)

- **But.** Fermer les défauts à fort rayon d'action du chemin enregistrement / coupure du micro / sortie de l'app, tous
  reproduits sans matériel avant correction (fausses captures, faux `AudioMuteDevice`, 0 cycle PauseIO/ResumeIO).
- **Audit du travail d'un constructeur interrompu.** Gardé après relecture et exécution : `MuteOwnership`,
  `MuteWording`, `abandonFailedStart`, gardes `isStarting`, `pipelineSettlement`, `inFlightRunners`, `quitApplication`,
  `finalizeRecordingOnQuit`, `JsonProgress` tolérant, `scripts/live-work-guard.sh`. Rien annulé.
- **Ajouté ici.** Dossier de réunion vide et `recording.wav` partiel retirés après un démarrage raté ; stdout du fils
  du pipeline envoyé à `/dev/null` (`PipelineRunner`) : le tube non lu se bloquait à 64 Ko et se cassait à la sortie de
  l'app, ce qui tuait `clew resume` au premier `click.echo` après l'écriture du transcript (reproduit : exit 120) ;
  `MicCapture.stop()` retrouve son ordre d'origine (tap retiré, moteur arrêté, fichier relâché : le constructeur
  précédent relâchait le fichier avant le tap, une course avec le dernier tampon) ; un test pour la restauration à la
  sortie quand le « Réactiver » refusé n'est pas relisible ; un test ignoré qui nomme l'absence d'écouteur CoreAudio.
- **Vérifié.** Swift : suites ciblées (cycle de vie, démarrage raté, vérité du micro, ownership, règlement des
  pipelines, signaux, pastille, wording) vertes ; Python `-m "not hardware"` : 1788 passés, 2 échecs préexistants
  (`test_anchoring`, téléchargement Hugging Face bloqué), ruff propre. Mutations dans une copie figée : 38 mutants de
  production Swift tous tués (deux survivants du premier passage : un filtre qui omettait la classe
  `MuteOwnershipRuleTests`, et un vrai trou, la restauration à la sortie quand le « Réactiver » refusé n'est pas
  relisible, comblé par un test) ; 9 mutants Python/shell tous tués.
- **Pas fait, exprès.** Récupération au lancement des `*.tmp.wav` orphelins, écouteurs CoreAudio sur la coupure,
  alerte sur les sorties Cmd+Q et signal : voir `TODO.md`. Rien installé, relancé ni commité ; la vraie app n'a pas été
  regardée.

## Livraison 2026-11-27 — voix sans modèle, tranche 2 « L0 » (NON COMMITÉ)

- **But.** Après le retrait de l'étiquetage LLM, étiqueter les voix à partir de l'audio sans télécharger de modèle.
  Rien n'est installé pour la reconnaissance de voix (ni pyannote ni embeddings, diarisation désactivée, pas de
  jeton, Hugging Face redirigé par le proxy d'entreprise) : cette tranche livre tout ce qui ne dépend pas du modèle
  et prépare le reste.
- **Python.** `speakers/matching.resolve_clusters` (trois bandes autour de 0,65 ± 0,05, `Voix 1..N` par première prise
  de parole, jamais `Unknown-N`), `speakers/persisted.py` (`speaker_embeddings.json` v2 avec `identities`, v1 lisible),
  `speakers/naming.py`, `speakers/voice_naming.py` + `pipeline.run_name_voice` (`clew name-voice`),
  `speakers/voice_model.py` (le snapshot pyannote est cherché dans le cache HF ; la diarisation ne tourne que s'il est
  là), `transcription/mic_bleed.py` (écho des haut-parleurs dans le micro écarté vers `mic_bleed.json`),
  `transcription/track_activity.py` (`mic_only`). `transcription_engine.json` gagne `voices.status` et `mic_only`.
  `enroll-cluster` accepte `Voix N` ou l'id brut. `scripts/setup-voice-models.sh` (+ `--check`, contrôlé par
  `check.sh` en syntaxe seulement) télécharge le modèle quand l'utilisateur le décide.
- **Swift.** `SpeakerKind`, `VoiceRow`/`MeetingVoiceIdentities` (légende « Reconnue », « Ressemble à X · à confirmer »,
  « Pas encore nommée »), `VoiceNaming` + `VoiceNamingSheet` + `AppState.nameVoice` (même garde d'occupation que
  Retranscrire), `VoiceRecognitionSettings`/`VoiceModelLocator` (section « Reconnaissance des voix » des Réglages),
  `MeetingVoiceNotes` (état des voix, « Micro seul », « N lignes du micro écartées »). « Enrôler… » est retiré de la
  barre latérale ; `AppState.enrolledSpeakers` (sans consommateur) aussi.
- **Vu sur de vraies réunions.** Deux réunions du 27/11 transcrites avec ce code : `voices.status = off`,
  `mic_only = false`, 59 puis 203 lignes du micro écartées (rapport d'énergie système/micro de 2,0 à 4,4). Pas
  réécouté. Aucun nom n'a changé : la piste système reste « Inconnu » tant qu'aucun modèle n'est installé.
- **Vérifié.** Python `-m "not hardware"` : 1773 passés, 2 échecs préexistants (`test_anchoring`, téléchargement
  Hugging Face bloqué par le proxy). Swift : 1239 XCTest passés, 20 ignorés, 1 échec préexistant
  (`InjectedCaptureSkipsHardwareTests`, lit l'autorisation micro réelle) + 22 swift-testing ; `swift build -c release`
  passe ; 0 cycle PauseIO/ResumeIO avant et après. Mutations : 79 mutants sur le code de production Python, tous tués
  (14 avaient survécu aux tests existants, 11 tests ajoutés les tuent) ; 40 mutants Swift dans une copie de l'arbre,
  39 tués (un survivant tué par un nouveau test) et un équivalent (`Int("٣")` est déjà `nil`).
- **Pas fait, exprès.** Aucun modèle téléchargé ; pas de diarisation de la piste micro ; pas de rétro-remplissage ;
  pas d'annulation d'écho à la capture (chemin de mute, AirPods) ; le style de parole sans LLM n'est pas fiable, non
  construit ; D8 (moteur par défaut) non fait, voir `TODO.md`. Rien installé, relancé ni commité.
- **Publication (D5).** Les originaux de HANDOFF, TODO, LESSONS_LEARNED, NOTES, PUBLICATION_CHECKLIST et APP_TEST sont
  dans `private/` (exclu de Git) ; les versions suivies sont anonymisées.

## Livraison 2026-11-26 — moteur cloud et attribution LLM retirés (NON COMMITÉ)

- **Décision utilisateur.** Le moteur cloud et la passe LLM qui devinait les noms des intervenants
  à partir du texte sont retirés : ils ne servent pas et ne doivent pas figurer sur GitHub. Les
  noms venaient d'un LLM qui n'entendait pas les voix (propriétaire dupliqué, « Utilisateur » à côté
  de « Owner », des réunions entières réduites à « Owner »).
- **Ce qui a été retiré.** Le transcriber et le worker du moteur cloud, `speaker_labeling`, `fallback`
  (`LocalFallbackTranscriber`), les deux dataclasses de config associées, `pipeline._label_speakers_if_enabled`,
  `run_label_speakers`, `clew label-speakers`, l'option cloud de `reprocess`, le choix cloud du sélecteur de modèle
  et de l'écriture du TOML, la phrase de repli des Réglages, `AppState.labelSpeakers` et le bouton
  « Attribuer les voix ». Tests et docs suivent.
- **Ce qui reste, exprès.** (1) Un ancien `config.toml` se charge sans erreur : `Config._merge_toml` ignore
  les sections retirées et remplace tout `[transcription] engine` hors `whisperx`/`qwen_mlx`/`canary_mlx`
  par `qwen_mlx` / `qwen3-asr-1.7b`, en posant `Config.engine_notice` que `pipeline` imprime une fois sur
  stderr. (2) `transcription_engine.json` garde `fallback_used` (toujours `false`) : l'app le décode.
  (3) `speaker_labels.json` n'est plus écrit mais reste lu : `MeetingInfo.names_attributed_by_llm`
  (CLI, MCP, INDEX) et l'avertissement à la copie des anciennes transcriptions. Une retranscription
  supprime l'ancien fichier.
- **Nouveaux modules.** `transcription/audio_io.py` (`load_mono_16k`, `chunk_spans`) et
  `transcription/engine_progress.py` (`EngineProgress`), extraits des fichiers supprimés.
- **Pas touché.** Le venv et le fichier d'identifiants du moteur retiré, le bundle CA et les deux sections
  orphelines du `config.toml` de l'utilisateur (tous hors dépôt), ainsi qu'un outil local exclu de Git.

## Livraison 2026-11-26 — refonte Prise (NON COMMITÉ, apparence dans l'app NON VÉRIFIÉE)

- **Décision.** Audit `unslop` + HIG (slop léger, « look template »), puis trois variantes
  rendues (`design/redesign-2026-11/` : Carnet, Relevé, Prise ; direction, must-fix et reviews
  dans `DIRECTION.json`). L'utilisateur a choisi **Prise** : neutres système non teintés, un
  seul accent violet (sélection, marqueur, focus), rouge uniquement pendant l'enregistrement.
  Le transcript est en New York (`.fontDesign(.serif)`, `.title3`, interligne ×1,45, mesure
  plafonnée par `ReadingMeasure`) ; toute l'interface reste en SF Pro / SF Mono tabulaire.
  La direction « verre violet » d'octobre (`design/direction-b-glass.png`) est remplacée.
- **Ce qui a changé.** Plus de `glassEffect` manuel sur la liste ni l'inspecteur ; fenêtre
  1280×800 par défaut ; inspecteur repliable (bouton de barre d'outils et ⌥⌘0, fermé par
  défaut) ; barre d'outils en groupes, Enregistrer/Arrêter seul ; liste par jour
  (Aujourd'hui, Hier, « mar. 24 nov. ») avec lignes de 72 pt et indicateurs seulement pour la
  minorité ; en-tête titre + faits + Moteur et puce d'id (`ReferenceChip`) ; frise neutre avec
  une piste par voix (débuts de ligne réels) et marqueur ; bande d'enregistrement ; « Owner »
  affiché « Moi » ; popover et libellé de barre de menus refaits avec un texte de coupure
  micro qui dit seulement ce qui est vrai (`MuteWording`) ; menu « Enregistrement » sans
  raccourci (exprès) ; interface entièrement en français, formats pinés sur `fr_FR`.
  `SystemMuteController` n'a changé que pour la formulation (`MasterMuteOutcome.failure`) :
  la logique de mute et de vérification est intacte. 79 fichiers source et 83 fichiers de test
  créés ou modifiés depuis le choix de la direction (formatters purs : `DurationFormat`, `FrenchDate`, `DayGrouping`, `RowIndicator`,
  `SpeakerOnsetLanes`, `TimeAxis`, `AppSurface`, `LibraryLayout`…). `MeetingStatusBadge` est supprimé.
- **Équipe en boucle** (workflow `wf_7afd3a1d-509`) : planner, 4 tranches construites en TDD,
  puis 2 tours reviewer + testeur + reviewer visuel/HIG ; convergé au tour 2 sans finding
  important. Le reviewer a saboté la production environ 197 fois sur une copie figée ; chaque
  groupe logique passe au rouge sur une assertion nommée. Suite complète : 1198 XCTest
  (1177 verts, 20 skips, 1 rouge `InjectedCaptureSkipsHardwareTests`, permission micro) et
  22 swift-testing (1 rouge `AudioTracksPresenceRealSilentTests`, fixture de juillet absente).
  Compteur micro à 0 avant et après chaque passage.
- **Installé le 26/11 vers 16:55**, sans enregistrement en cours. **Pas regardé en vrai** :
  écran verrouillé. Seul le rendu hors écran a été lu. Il tourne désormais sur une
  bibliothèque inventée (`InventedLibrary.swift` ; `OWNSCRIBE_RENDER_FIXTURE=real` pour copier
  `~/clew`), sélectionne la réunion la plus récente et produit 46 PNG (fenêtre, détail,
  inspecteur, popover dans chaque état de micro, glyphes). Artefacts connus de ce rendu : la
  colonne de barre latérale est vide (matériau système), et dans les scénarios
  d'enregistrement les lignes perdent durée et voix parce que `MeetingFactsLoader` est
  asynchrone et la capture est prise avant.
- **Le cadre enregistré d'une fenêtre existante l'emporte** sur 1280×800 : la fenêtre de
  l'utilisateur gardera sa taille précédente tant que ce cadre n'est pas réinitialisé.
- Reste ouvert : voir TODO « 26 novembre — refonte Prise ».

## Livraison 2026-11-26 — identifiant de réunion visible et copiable (NON COMMITÉ)

- L'en-tête de la réunion affiche l'id (le nom du dossier, slug compris) en texte secondaire
  sélectionnable, avec un bouton copier qui passe en ✓ pendant 1,5 s. Le clic droit sur une
  ligne de la Library propose « Copier l'identifiant » (il agit sur la ligne cliquée, pas sur la
  sélection). Chaque ligne de transcript a un bouton et un menu « Copier la référence » qui
  copient `<id> [mm:ss]`. Code : `MeetingReference.swift` (formats, `PasteboardWriting`),
  `CopyConfirmation.swift` et le câblage dans `MeetingDetailView.swift` et `LibraryWindow.swift`.
- Équipe en boucle : 3 tours, après une coupure réseau (ENOTFOUND) qui avait tué le premier run.
  Mutations : 68 sur 69 tuées, la survivante est équivalente. Vérification aller-retour sur les
  données réelles : 55 réunions et 20 445 lignes, 0 échec de `resolve_meeting`, 0 décalage de
  timestamp. Deux tests écrivent dans le vrai presse-papiers : ils le restaurent et vérifient la
  restauration. Suite complète : 612 + 43 XCTest et 48 swift-testing, avec les 3 rouges
  préexistants seulement.
- Installé le 26/11 vers 11:00. Pas vu en vrai : l'écran était verrouillé (`IOConsoleLocked`), et
  le rendu hors écran ne sélectionne aucune réunion, donc l'en-tête n'y apparaît pas. Ce rendu a
  aussi montré une fausse ligne « INDEX.md » : `RenderFixture.isolatedHome` crée un dossier pour
  chaque entrée de `~/clew`, fichiers compris. C'est un défaut de l'outil de rendu, pas de l'app,
  qui ne liste que des dossiers.

## Livraison 2026-11-25 — toutes les réunions visibles, suppression, accès agents (NON COMMITÉ)

- **Symptôme : rien avant le 20/11 dans la Library.** Les 57 réunions étaient intactes sur le disque.
  Cause : `RecentTranscriptsStore.recentMeetings(limit: 10)` codé en dur et utilisé par défaut
  par `AppState`. La limite par défaut a été retirée ; la barre de menus garde `prefix(5)`.
  Afficher 57 lignes a révélé une lenteur : chaque changement de liste relisait chaque
  `transcript.md` en entier, sur le thread principal (≈150 ms à 57 réunions, 1,9 s à 636).
  `MeetingFactsCache` (cache par mtime, calcul hors du thread principal) ramène ça à ≈4 ms.
- **Suppression dans l'app** : clic droit « Supprimer la réunion… », ⌫, ou bouton corbeille de
  la barre d'outils, puis une confirmation (Entrée ne confirme pas). `MeetingTrash` envoie le
  dossier, et celui de `audio_dir` s'il est séparé (lu désormais par `OwnscribeConfigReader`),
  à la Corbeille, enregistrements d'abord, arrêt au premier échec (`.incomplete`). Refus avec
  message : réunion en cours d'enregistrement ou de traitement par l'app, `*.tmp.wav` ou audio sans
  transcription modifié depuis moins de 2 minutes (un reste de plantage plus ancien ne verrouille plus la
  réunion, contrairement à `clew delete`), nom différent de `yyyy-MM-dd_HHmm`, lien symbolique, chemin hors
  bibliothèque. La Bibliothèque ne liste plus que les dossiers de ce format qui contiennent quelque chose.
- **Accès pour Claude et les agents** : `src/clew/library.py` (cœur commun), `library_cli.py`
  (`clew list/show/search/delete/index/mcp`) et `mcp_server.py`. Le serveur MCP stdio n'a aucune
  dépendance et il est **en lecture seule** : outils `list_meetings`, `get_meeting`,
  `get_transcript` (pagination exacte), `search_meetings` et `get_index`. Il n'expose pas la
  suppression, exprès. Il est enregistré au niveau utilisateur
  (`claude mcp add --scope user clew -- …/.venv/bin/python -I -m clew.mcp_server`, ✔ Connected),
  et ses instructions disent que le texte des transcripts n'est pas fiable (injection de prompt).
  `clew delete` envoie à la Corbeille, avec confirmation et `--dry-run` ; il refuse les
  enregistrements en cours et récents sauf `--force`. `~/clew/INDEX.md` est écrit par
  `clew index --write` et rafraîchi à la fin de chaque pipeline seulement s'il existe déjà
  (`refresh_index_if_present`, une exception y est journalisée et ne fait jamais échouer le pipeline).
- **Méthode** : équipes planner, builder, reviewer et testeur bouclées jusqu'à validation (Swift :
  2 tours ; Python : 2 tours, puis un tour de 11 correctifs). Mutations : Swift 43/45 et 24/24,
  Python 42/45, puis 55/59. Les survivants restants sont listés dans TODO. Python :
  1498 verts, 2 rouges réseau connus (`test_anchoring`). Swift complet : 577 + 43 XCTest et
  48 swift-testing ; 3 rouges préexistants, identiques sur HEAD.
- **Installé** le 25/11 à 16:37 après la fin de l'enregistrement : le binaire contient `MeetingTrash`.
  La fenêtre réelle a été vue : « 57 réunions · 23 h 23 min », le bouton corbeille est présent.
  Le menu contextuel, la confirmation et l'alerte n'ont **pas** été vus en vrai (aucune vraie
  réunion supprimée).

## Correctif 2026-11-18 — Qwen local cassé par la mise à jour d'uv (NON COMMITÉ)

- Symptôme : la réunion `2026-11-18_0945` enregistrée sans transcript. Cause reproduite :
  Homebrew a mis uv en 0.13.9 le 17/11 à 17:29 ; il lit `simple-v28`/`wheels-v8`, le cache
  d'octobre est en `v27`/`v7`, donc `uv run --offline --with mlx-audio==0.6.1` ne trouvait plus
  mlx-audio. Dernier succès : 17/11 10:02.
- Déblocage : cache réchauffé une fois en ligne, puis `clew resume ~/clew/2026-11-18_0945`
  (exit 0, Qwen 1.7B, sans secours). Cette réunion a tourné sur la résolution DÉRIVÉE
  (transformers 5.23.0, huggingface_hub 2.4.0), pas sur les versions figées.
- Correctif : `[qwen_mlx] python` (défaut `~/clew-qwen/.venv/bin/python`), worker lancé en
  `python -I`, plus d'uv à l'exécution ; 37 paquets figés depuis l'env d'octobre dans
  `qwen_mlx_requirements.txt` ; `scripts/setup-qwen-mlx.sh` (déjà exécuté sur ce Mac).
  TDD rouge → vert, 6 mutations toutes rouges, test réel `tests/test_qwen_mlx_real.py`
  (`say` FR → vrai worker, PATH `/usr/bin:/bin`) vert en 5,6 s.
- Revue indépendante : correctif confirmé de bout en bout (CLI sous `env -i`, sans uv). Ses
  9 constats traités : stderr du worker remonté dans l'erreur, message d'exception complet,
  venv vérifié dès le warmup, chemin vide ou dossier refusé, `-I` épinglé par un test, défauts
  dataclass/modèle de config/script liés par un test, `setup-qwen-mlx.sh --check` (versions
  figées, `uv pip check`, poids chargeables hors ligne) ajouté à `check.sh`.
- `check.sh` final : 1183 pytest verts, 2 rouges préexistants (`test_anchoring`, téléchargement
  Phi-4 bloqué par le proxy) ; Swift 503 XCTest dont 3 rouges + 1 Swift Testing, tous hors Qwen
  (fixtures de juillet absentes, autorisation micro). Voir TODO 18 novembre.
- L'utilisateur a demandé de NE RIEN COMMITER : tout reste dans l'arbre de travail pour sa relecture.
- Reste : Canary (pilote) dépend encore de `uv run --with`. Qwen ne vérifie toujours pas son venv
  au démarrage de l'enregistrement, seulement au warmup et à la transcription (audio conservé).

## Livraison 2026-10-27 — Qwen 1.7B qualité installé et défini par défaut

- L’utilisateur a confirmé la priorité qualité et le passage au modèle recommandé ;
  les réunions sont le plus souvent monolingues français OU anglais. Sa contrainte
  de taille initiale a été discutée avant cet accord.
- Poids `mlx-community/Qwen3-ASR-1.7B-8bit` téléchargés officiellement. Le worker
  reçoit maintenant le repo correspondant au modèle configuré au lieu de charger
  toujours 0.6B. Engine/provenance/progression indiquent la taille réellement choisie.
- CLI et sélecteurs : `qwen3-asr-1.7b` ajouté ; 0.6B conservé pour la vitesse,
  medium et le moteur cloud d'entreprise (depuis retiré) restent disponibles. Recommandation UI désormais1.7B.
  Reader/writer Swift conservent exactement la taille choisie. La configuration
  utilisateur utilise `engine="qwen_mlx"`, `model="qwen3-asr-1.7b"`, mode0600,
  autres sections/réglages inchangés (vérification par comparaison TOML en mémoire).
- Validation réelle hors ligne dans `/tmp/clew-qwen17-validation/` uniquement :
  extrait anglais 60 s →10,356s,142 mots alignés ; extrait français 60 s →5,661s,
  204 mots alignés. Les timings ne sont pas un benchmark de précision : pas de
  référence humaine corrigée et coûts de chargement différents. Aucun transcript
  existant réécrit pendant cette installation.
- TDD : 3 échecs Python puis17 ciblés verts ; échecs Swift de recommandation et
  lecture/écriture avant correction, puis14 ciblés verts. Mutations repo worker,
  chargement réel depuis main, provenance, mapping CLI et roundtrip Swift tuées.
  Revue indépendante : tailles 0.6/1.7, offsets, transport réel remplacé par enfant
  stdlib sansGPU et drapeaux offline re-vérifiés, aucun défaut nouveau identifié.
- Warmup Qwen prépare toujours les alignements, pas les poids ASR : l’installation
  séparée du snapshot suivie de la validation réelle assure le cache sur CE Mac.
  Le vocabulaire métier reste un axe d’amélioration (initial_prompt/hotwords non
  transmis au worker Qwen, inchangé ici). Diarisation toujours en attente HF.
- Bundle et helper reconstruits avec le certificat EXISTANT. Installation signée
  et contrôles complets de fin de session : `/tmp/clew-qwen17-check-final.log`.
  Aucun commit ni push ; changements précédents préservés.

## Recherche 2026-10-27 — priorité qualité, comparaison au cloud

Demande : vérifier le meilleur modèle local et une qualité proche du moteur cloud d'entreprise (retiré).
Verdict corrigé : le 0.6B est rapide et fonctionnel, pas « meilleur local » ni parité
cloud démontrée. Les 51 mots synthétiques n’établissent pas cette parité.
Comparaison sourcée et limites : `docs/local-model-benchmarks-2026-10-27.md`.
Premier candidat : Qwen3-ASR 1.7B MLX 8 bits (poids2,46Go), mieux classé que0.6B
sur plusieurs corpus, mais plus gros que la contrainte initiale en paramètres.
Cohere2B : bons scores anglais/AMI, mais fiche explicite défavorable aux changements
de langue. Granite4.0 : candidat FR/EN et MLX, pas encore testé. Aucun poids installé,
aucun défaut ou transcript changé pour cette recherche. Attention : worker Qwen
actuel ne transmet pas initial_prompt/hotwords alors que le moteur cloud d'entreprise (retiré) les recevait.

## Complément 2026-10-26 — Qwen devient le défaut utilisateur, call de 16:31 refait

- Demande explicite : Qwen par défaut, refaire le dernier call, mesurer le temps par
  minute. `~/.config/clew/config.toml` utilise désormais `engine = "qwen_mlx"`,
  `model = "qwen3-asr-0.6b"`. Autres réglages inchangés, mode 0600 conservé.
  Ceci remplace la préférence pour le moteur cloud d'entreprise (retiré) mentionnée dans la session ci-dessous.
- Le traitement automatique antérieur avait fini via secours medium CPU. Sa sortie
  est sauvegardée sous `/tmp/clew-call1631-check/previous-medium/` avant remplacement.
  Résultat Qwen final : `~/clew/2026-10-26_1631/transcript.md`, 9 459 mots,
  250 segments, piste mixée mémorisée, WAV inchangés (taille/mtime contrôlés).
- Mesure bout en bout locale, chargement + alignement inclus, noms LLM/résumé/diarisation
  désactivés pour la mesure : 2 797,51 s d’audio → **95,026 s**, soit **2,038 s par
  minute audio** (29,44× temps réel). Essai séparé sur 60 s de ce call : **6,348 s**,
  205 mots alignés ; le coût fixe de chargement explique la différence.
- Correction de topologie importante : M5 Max **18 CPU = 6 Super + 12 Performance**,
  pas 6 Performance + 12 Efficiency. GPU local confirmé : **32 cœurs**, MLX
  `default_device()` = GPU Metal, mémoire recommandée ~30,15 Go. Le dimensionnement
  CT2 existant ne lit que perflevel0 et limite medium à 6 threads ; ne pas présenter
  ce réglage comme optimal mesuré pour les 18 cœurs de ce M5. Aucun changement aveugle
  du nombre de threads : Qwen passe la reconnaissance au GPU, alignement sur CPU.
- Qwen3-ASR 0.6B installé ne réalise pas lui-même la diarisation. Le moteur réutilise
  le hook pyannote, toujours en attente d’accès HF. L’ancienne passe LLM d'attribution des noms (retirée)
  devinait les noms/tours depuis le texte, sans entrée audio ; ce n’est pas une séparation
  acoustique des voix. Conserver cette distinction dans les explications.

## Session 2026-10-26 — local, secours et deux réunions transcrites (UNCOMMITTED)

- **Livré et installé** : Whisper medium + Qwen3-ASR 0.6B MLX 8 bits dans Réglages
  et Retranscrire. `--local-model medium|qwen3-asr-0.6b` force le moteur local ;
  Le moteur cloud d'entreprise (retiré) restait le choix primaire. Son échec déclenchait automatiquement
  medium sans confirmation et les pistes suivantes restent locales. Provenance
  persistée/affichée, y compris moteurs mixtes ; warmup prépare le secours.
- **Installé** : medium, Qwen MLX, VAD, alignements FR/EN, NLTK punkt_tab,
  FFmpeg 9.0.2. Qwen utilise un worker isolé `mlx-audio==0.6.1`, `uv --offline
  --no-project`, sans modifier pyproject/uv.lock. Langue par chunk VAD ≤25 s,
  alignement WhisperX réutilisé. HF normal accessible, inférence vérifiée offline. *(SUPERSEDÉ le 2026-11-18 : venv dédié `~/clew-qwen/.venv`, plus d'uv à l'exécution.)*
- **Deux réunions traitées, demande explicite de l’utilisateur** :
  `~/clew/2026-10-23_1203/transcript.md` (5 691 mots, 478 segments, 69,79 s de calcul)
  et `~/clew/2026-10-26_0941/transcript.md` (5 064 mots, 201 segments, 66,01 s).
  Aucun cloud/noms/résumé/correction ; audios inchangés (taille+mtime vérifiés).
  Première passe double piste détectée dupliquée : 59,8 % des 5-grams micro aussi
  présents sur système au même moment, 10 751 mots pour la première réunion.
  Résultats finaux depuis `recording.wav` mixé ; premières sorties de CETTE SESSION
  sauvegardées sous `/tmp/clew-local-validation/`, aucun ancien transcript utilisateur
  écrasé (les deux réunions n’en avaient pas).
- **Choix de source mémorisé pour ces deux réunions** :
  `transcription_input.json {"mode":"mixed"}` lu par le pipeline avant sélection
  des pistes ; un clic Retranscrire garde donc le mix. Défaut dual inchangé ailleurs.
  La détection générale d’écho des nouveaux meetings n’est PAS implémentée. Ne pas
  attribuer Owner aux voix du mix : la diarisation n’a pas encore été installée.
- **Reste indispensable** : pyannote community-1 renvoie 401, aucun jeton HF dans
  le TOML/trousseau au contrôle initial. Question envoyée : accepter les conditions
  et configurer le jeton dans l’app (ne jamais le coller en conversation). Télécharger,
  activer la diarisation puis la tester sur le clip temporaire. Pas de validation
  réelle des identifiants de locuteurs à ce stade.
- **Mesures/recherche** : `docs/local-transcription.md` (sources officielles et limites).
  Medium 60 s →26,37 s ASR+alignement ; Qwen ASR seul 3,75 s, comparaisons NON
  équivalentes. WER synthétique FR puis EN : Qwen 0 %, medium 3,92 %, pas un WER
  réel de réunions. Chemin Qwen intégré : 51 mots alignés /51 en 6,08 s.
- **Revue indépendante** : erreurs de détail moteur/provenance double piste/warmup
  corrigées et reproductions re-vérifiées. Qwen : transport subprocess testé sans GPU,
  offsets contrôlés, langue absente corrigée rouge→vert. Choix mix revu via véritable
  orchestrateur. Tests Python ciblés 14 verts, mutations des comportements Python et
  Swift tuées. Contrôle complet final : Python 1064 passed, 2 skipped, 7 deselected ;
  ruff et builds Swift debug/release OK. Swift conserve les cas préexistants :
  `InjectedCaptureSkipsHardwareTests.testTheGateStillFiresWhenNoFakeIsInjected`
  (classification permission micro), `TrackStatusWiringTests` et
  `AudioTracksPresenceRealSilentTests` (fixtures juillet absentes). Ciblés Swift14/14.
- App reconstruite, signée avec l’identité EXISTANTE, installée via ditto, signature
  et égalité du binaire vérifiées ; relance uniquement après contrôle sans audio ouvert
  ni traitement enfant. Pas de capture matérielle pour les tests, pas de certificat créé.
  Pas de commit/push ; changements non commitées du 21 octobre préservés.

## Session 2026-10-21 — poste géré par l'entreprise : moteur cloud, étiquetage LLM, actions de l'app (retirés le 2026-11-26)

Le moteur cloud d'entreprise et la passe LLM d'attribution des noms construits ce jour-là sont retirés
(voir « Livraison 2026-11-26 — moteur cloud et attribution LLM retirés »). Le détail de la machine, des
identifiants et du réseau d'entreprise est archivé dans `private/HANDOFF.md` (hors Git). Ce qui reste utile :

- **Poste géré** : dépôt cloné en HTTPS (`GIT_CONFIG_GLOBAL=/dev/null`), `~/meeting-scribe` lien symbolique vers
  lui (c'est là que l'app cherche `.venv/bin/clew`), `~/.local/bin/clew` vers `~/clew-src/.venv/bin/clew`.
- **Réseau** : Hugging Face, Ollama et LM Studio sont redirigés par la politique du proxy d'entreprise ; ne pas
  passer par des miroirs publics. `pytorch.org` reste ouvert.
- **Signature** : Xcode installé le 2026-10-21 ; identité de signature créée sur cette machine (nouveau hash,
  les autorisations TCC ont été réinitialisées une fois) ; ne jamais la recréer. Installation :
  `SKIP_INSTALL=1 bash swift/build-app.sh`, puis `ditto` dans `/Applications/Clew.app`, `codesign --verify` et
  `cmp` (l'installation de `build-app.sh` échoue sur un `/Applications` non administrable).
- **Piège de configuration** : `[audio] mic = false` avait été écrit par erreur jusqu'au 2026-10-21 ; l'appel de
  14:30 n'a donc pas de piste micro.
- **Toujours en place de cette session** : sélecteur de modèle de transcription dans Réglages, Retranscrire,
  Copier le transcript (avec l'avertissement pour les anciennes attributions par IA), vues rechargées quand la
  date de modification du transcript change.

## Session 2026-09-10, atelier : BUILD NEXT #1 tranche 2, lane A livrée (Python), lane B à faire (Swift)

Résumé (détail, chiffres et décisions : `TODO.md § 2026-09-10`) :
- **Ce qui existe maintenant côté CLI** : `clew enroll-cluster <dir> --cluster SPEAKER_NN --name X`
  (confirme une suggestion ou nomme un cluster identifié par l'utilisateur ; embedding persisté
  sinon re-embed d'un clip mid-run découpé dans `system.wav`/`mic.wav` ; store multi-sample) ·
  `clew suggest-enrollment <dir> --write` (écrit `enrollment_suggestions.json`, schéma figé dans
  le plan, avec `mic_presence.status` ∈ {matched, borderline, below}) · le pipeline persiste
  `speaker_embeddings.json` dans le dossier meeting (ADD-only, supprimé avec l'audio par
  `purge`/`keep_recording=false`/`reprocess`).
- **Ce que la review a attrapé avant le push** (deux reviewers Opus indépendants, preuves
  ré-exécutées dans leurs worktrees, arbre chargé prouvé à cause du `clew.pth` qui pointe sur le
  checkout principal) : un crash TypeError qui tuait `suggest-enrollment` sur tout meeting avec
  `mic.wav` (suite aveugle : chaque test CLI patchait la fonction fautive), le fichier
  d'embeddings écrit à côté de l'audio et non du meeting (`output.audio_dir`), des vecteurs
  biométriques qui survivaient à la purge, un segment isolé qui absorbait tout le silence suivant.
  Leçon nouvelle : un faux survivant de mutation par `__pycache__` périmé entre deux mutants de
  même taille dans la même seconde → mutations avec `PYTHONDONTWRITEBYTECODE=1` et
  `-p no:cacheprovider`.
- **Mesure réelle** : cosine(mic 6 s, SPEAKER_02) = 0,6659 sur le 03/08, déterministe sur trois
  runs, à 0,016 du seuil 0,65 → état `borderline` (bande ±0,05). Le 0,777 historique n'est pas
  reproductible, ne plus le citer.
- **Décision de l'utilisateur 10/09** : le panneau d'enrôlement offre un champ de nom éditable par cluster
  non nommé (pré-rempli quand une suggestion existe) ; le clic reste celui de l'utilisateur.
- **État de l'app** : INCHANGÉ (aucun fichier Swift touché ; `LibraryFilter.apply` traite encore
  `.enroll` comme `.all`). La reprise = lane B dans `TODO.md § 2026-09-10`, schéma JSON dans
  `/tmp/atelier/plan-build-next-1-t2.md` (copie du schéma dans TODO.md si /tmp a été nettoyé :
  le rapport A5 est aussi la référence, `src/clew/speakers/enrollment_report.py`).
- `check.sh` CHECK=0 après `bash swift/build.sh` (porte BUG5 sautée sur un `bin/` du 24/08, pas
  une édition de cette session). 0 cycle PauseIO/ResumeIO.

## Session 2026-08-25 — team complète : plan BMAD exécuté, diarisation 29,5× via MPS, 5 bugs du triage traités

Résumé (détail + chiffres audités : `TODO.md § 2026-08-25`) :
- **La diarisation tourne sur MPS par défaut** (`diarization.device = "auto"`, fallback CPU sans
  crash, valeur invalide = ValueError au chargement). Gate de parité exécuté en réel AVANT le flip :
  84/84 segments identiques, cosine 1,000000 par centroïde, **29,46×** mesuré (RTF 0,60 → 0,020,
  convention calcul/audio), mécanisme vérifié par stage (embeddings 30,7×, segmentation 22,8×).
  Attendu sur un meeting de 68 min : ~41 min → ~1,4 min de diarisation (extrapolé, à confirmer).
- **FluidAudio : mesuré et clos « pas nécessaire »** — son mode offline est le MÊME pipeline
  (community-1) porté Core ML/ANE ; encore ~4,5× au-delà de pyannote-MPS mais le goulot a disparu
  et le pont Swift↔Python + la re-validation du seuil voiceprints ne se justifient plus.
- **5 bugs de la liste du 24/08 traités** : garde zero-norm centroid (HIGH, `e271a00`) · progress
  rend un état « ✗ failed » (`57110c1`) · `clew ask` chunke sur la vraie limite du modèle, seam
  `native_context_length()` (`8d48cd9`) · garde de contexte Ollama + fix densité CJK
  (`7c39d2f`+`30111b8`) · mic.wav +7,07 dBFS **clos pas-un-bug** (transient physique unique, mix
  ASR déjà clampé — vérifié en relisant le WAV brut).
- **Process** : 12 commits — 9 de code (chacun TDD+mutation par sa lane puis review indépendante
  ré-exécutant les preuves AVANT push) et 3 de docs (0c49d33 revu par le reviewer indépendant en
  delta docs-only ; 37adcaa/1da5045 = TODO.md audité contre les artefacts disque avant push).
  Leçons nouvelles (patch.dict/sys.modules, .pyc périmé, côté vérificateur de « valeur ≠
  construction ») : `LESSONS_LEARNED.md § 2026-08-25`.

## Session 2026-08-24 — team complète : 4 fixes revus/poussés, incident du vieux bundle, verdict BMAD diarisation, app enfin installée

Résumé (détail + liste des 14 bugs/doutes : `TODO.md § 2026-08-24`) :
- **Incident du jour** : un vrai meeting de 68 min enregistré par le VIEUX bundle
  `/Applications/MeetingScribe.app` (du 03/08, jamais rebuildé après le rename Clew du 07/08) →
  parti dans `~/ownscribe/` legacy, intranscriptible par lui (l'alias CLI `ownscribe` n'existe
  plus). Récupéré à la main ; **Clew.app est enfin buildée+installée** (HEAD `8fb526e`), vieux
  bundle à la corbeille, e2e complet re-validé sur un clip stimulus (48 kHz, phrase retrouvée
  mot pour mot dans le transcript, pipeline auto-déclenché, slug généré).
- **4 fixes produits** (TDD, mutation-check, revue indépendante ré-exécutant les preuves, push
  après verdict, validés sur le meeting réel) : filtre d'hallucinations Whisper (`178f527`),
  langue du résumé inférée du transcript (`9e2ae8b`, décision de l'utilisateur), badge d'actions débarrassé
  des placeholders none-family (`0e839b9`), fenêtre de contexte du summarizer dimensionnée au
  vrai modèle au lieu d'un 8192 en dur (`e3f8d49`+`8fb526e` — le crash : 36 676 tokens, la clé
  `context_size` documentée « auto » n'avait AUCUN consommateur).
- **turbo est le modèle ASR de cette machine** (décision de l'utilisateur, `~/.config/clew/config.toml` ;
  le défaut CODE reste large-v3). Le rejet historique de turbo reposait sur une citation
  invalide — voir la note SUPERSEDED dans `LESSONS_LEARNED.md`.
- **BMAD diarisation** (10 agents, réfutations à preuves fraîches) : embeddings = ~92 % du coût ;
  plan classé dans `TODO.md` — (1) gate MPS jamais exécuté (le kernel qui crashe n'existe pas
  dans notre torch 2.8, ~9-13× en jeu), (2) spike FluidAudio, (3) stride gaté anti-centroïde-zéro
  (2,67× mesuré, pas 8,5×). Bug latent HIGH découvert en route : un centroïde VBx tout-à-zéro
  rend un locuteur définitivement in-nommable, en silence.
- **ZÉRO voiceprint sur disque** : le fix `cleanup --all` du 08-07 a purgé les 3 empreintes du
  03/08 — le bloc « 3 voix enrôlées » ci-dessous décrit un état RÉVOLU ; ré-enrôler avant que
  l'auto-nommage revive.
- Côté pipeline : les tâches de fond du harness Claude meurent à ~60 min (groupe entier, sans
  marqueur) — tout job >1 h passe en `nohup … & disown` détaché avec marqueurs disque.

## Session 2026-08-03 (suite) — premier VRAI appel vérifié bout en bout, 3 voix enrôlées

Le premier appel réel (`2026-08-03_1401_pptx-tool-bug-review-update`, 32:45, fr, en salle avec
collègue A, collègue B en 3ᵉ voix) a traversé toute la chaîne sans intervention : pistes alignées à 26 ms,
48 kHz partout, transcript complet, titre passé le garde anti-refus, 5 tokens d'ancres, envelope
96 % active, pipeline ~1× temps réel. Le mute SYSTÈME de l'utilisateur a produit un `mic.wav` en zéro
numérique après 6 s — gate RMS impeccable ; l'unique tour Owner est l'hallucination Whisper
canonique sur quasi-silence (« Sous-titrage Société Radio-Canada », filtre à construire).

**Enrollment fait depuis l'appel lui-même, sans enregistrement neuf** : l'utilisateur identifié par
forensique contextuel + voix — **la première lecture (SPEAKER_01=l'utilisateur) était FAUSSE**, réfutée
par un vocatif au milieu d'un monologue voix-cohérent (règle : un vocatif EXCLUT son locuteur,
une réponse ne fait que suggérer ; les deux indices contradictoires étaient la première et la
dernière ligne de l'enregistrement). collègue A/collègue B départagés par UN fait physique fourni par
l'utilisateur (collègue A dans la salle = le cluster qui matche le mic à 0.777). Matrice 3×3 sur segments
témoins : diagonale 0.957/0.725/0.863, pire croisement **0.637 (marge 0.013 sous le seuil)** →
c'est l'argument des prints multi-échantillons. Vérifié dans l'app VIVANTE par AX tree : la
sidebar Personnes affiche l'utilisateur/collègue A/collègue B. Prochains meetings auto-nommés ; celui du jour
reste en SPEAKER_NN sauf `reprocess` explicitement demandé (réécrit transcript/summary, ~30 min).

Défaut réel trouvé en regardant : badge « 1 action » sur un meeting dont le summary dit
« Action Items: None mentioned. » (le parseur compte le bullet). Designs validés par l'utilisateur :
auto-suggest enrollment avec **confirmation in-app obligatoire**, et règles anti-overlap
(clips mi-run seulement, chevauchement affiché comme incertitude). **La reprise se fait par
`TODO.md` § BUILD NEXT** — 9 items ordonnés, designs complets dans les paragraphes en dessous.

## Session 2026-08-03 — l'audit 4 lanes puis le batch design, e2e fermé par les agents

Déclencheur : « le design n'est pas bon » — et l'audit a montré que le verdict avait été rendu
sur un bundle périmé de 22 commits UI, sur des réunions sans données d'ancrage. Trois causes
empilées, toutes fermées le jour même. Livré (commits `c0a502d`→`436229d`) : verre sur les
conteneurs des 3 surfaces avec tests qui épinglent le **receveur** du modificateur (deux bugs
attrapés par revue croisée : un receveur changé sans que la ligne bouge, un matcher littéral
aveugle aux appels à arguments) ; tours de parole groupés ; rail inspecteur plat + ratio N/M ;
callout d'ancrage ; pilule interventions courtes ; méta de rangées ; accent violet
(`AppAccentColor`) ; sous-titre ; garde anti-refus Python structurel testé dans les deux sens ;
commande `ownscribe backfill` **exécutée en réel** (le 27-juil. a 9 tokens d'ancres : Lambda@05:09,
Gary@08:30, JWT@05:28 — la scène exacte de la maquette, vérifiée sur capture de la vraie fenêtre).
Chiffres au moment du dernier check.sh de la session (re-mesure-les, règle ci-dessous) :
479 XCTest + 47 swift-testing, 676 Python (1 skipped, 7 deselected), CHECK=0, 10/10.

Trois directives/faits nouveaux à connaître avant de reprendre :
- **« Aucune action n'est interdite aux agents »** (l'utilisateur, 2026-08-03) : les agents font l'e2e
  complet, `build-app.sh` compris. Invariants conservés : ne jamais recréer/supprimer le cert de
  signature ; capture de la fenêtre seule, jamais l'écran ; `~/clew/` en ADD-only ;
  restaurer tout état système modifié.
- **La sélection de liste suit l'accent SYSTÈME** (vert sur cette machine), pas le `.tint` —
  c'est macOS, pas un bug ; le violet s'applique aux puces/liens.
- **Réunions en salle** : la salle rejoint Zoom aussi → les voix de la salle passent par
  `system.wav` et sont diarisables/nommables. Règles : rejoindre AVEC l'audio ordinateur ;
  enrôler sa propre voix ; couper `mic.wav` avec le mute de l'APP — **le mute Zoom n'arrête pas
  la capture micro de l'app**. Détail : TODO item 10. ~~Enrôlement toujours à faire (0
  empreinte).~~ Fait le soir même — voir le bloc de session au-dessus (3 empreintes vérifiées).

## Où en est le projet

**637 Python + 468 Swift verts**, toutes les portes de `scripts/check.sh` au vert (`CHECK=0`,
0 porte en échec), plus les tests matériel à la demande. Mesuré le **2026-07-31 en fin de
session** — mais ne crois pas ce nombre, re-mesure-le : il a été faux dans ce fichier cinq fois,
et « écrire le nombre » est une étape distincte de « le mesurer » qui se rate seule. De même pour
« tout est poussé » : lance `git log --oneline origin/main..main | wc -l`. Un fait mutable
appartient à une commande, pas à une phrase.

Le compte Swift demande d'additionner **deux** frameworks : `swift test` imprime un total XCTest
(`Executed 431 tests, with 9 tests skipped` → 422 qui passent) *et* une ligne séparée
`Test run with 46 tests` pour swift-testing. Tout « 276 Swift », « 343 Swift », « 413 Swift »,
« 431 Swift », « 448 Swift » ou « 458 Swift » plus haut dans l'historique ne comptait que XCTest, ou datait
d'avant les derniers lots.
Ne lis jamais le total via `tail` : ça tronque le résumé, et dans une redirection `> fichier` ça
détruit le chiffre sur le disque. Un échec peut n'apparaître que dans **un** des deux formats :
le 2026-07-30 une vraie mutation tuée affichait « Executed 0 tests » côté XCTest pendant que le
rouge était côté swift-testing.

**Les deux totaux bougent d'un run à l'autre pour des raisons d'ENVIRONNEMENT, pas de code** —
sachez-le avant de crier à la régression. Les 9 sauts Swift comprennent les tests matériel
(`RealHardwareMuteTests`, `RecordingControllerMergeFailureTests`) **et** le nouveau
`DesignRenderTests`, qui est volontairement derrière `OWNSCRIBE_RENDER_UI=1`. Et Python affiche
`637 passed, 1 skipped` ou `638 passed` selon que `/tmp/ms-fixture` existe :
`tests/test_anchoring_context_contains_token.py:24` se saute lui-même quand la fixture de la vraie
réunion a été effacée par un nettoyage de `/tmp`. Un chiffre Python sans son invocation ET sans
l'état de `/tmp` ne veut rien dire.

Lis le code de sortie depuis une **variable capturée**, jamais au bout d'un pipeline : deux fois
le harness a annoncé « exit 0 » alors qu'une porte avait ÉCHOUÉ dans la sortie — la porte
anti-péremption de BUG5 (`bin/ownscribe-audio` plus vieux qu'un source Swift), que
`bash swift/build.sh` referme. Elle saute à **chaque** édition Swift, y compris menu-bar.

Après le run complet : `/usr/bin/log show --last 10m | grep -cE 'PauseIO|ResumeIO'` → **0**.
Aucun test n'a touché le micro.

## Ce qui a changé le 2026-07-31 (à lire en premier)

**Les sept items de code sont fermés**, chacun mutation-vérifié. Il reste **deux** choses, et
aucune ne se ferme en écrivant du code ici : ton œil sur la fenêtre (le verre rend des octets
identiques avec ou sans lui hors-écran, donc il n'a qu'un seul juge possible), et un vrai
enregistrement pour la puce de preuve cliquable.

- **Le champ de recherche est une décision, pas un patch** — et le SDK a tranché ce que les pixels
  suggéraient : `SearchToolbarBehavior.minimize` est `@available(macOS, unavailable)`, donc
  `.automatic` est la seule valeur que la plateforme accepte. Il n'y a jamais eu de levier. La
  décision est épinglée dans un test plutôt que laissée en prose, là où elle allait être
  re-débattue une troisième fois.
- **Le bandeau CLI**, 200 caractères dans un rail de 216pt, est devenu un titre de 39 caractères
  plus le texte de récupération, en français. La première correction rendait `headline ?? message`,
  ce qui rendait `./rec.sh redo` **inatteignable** alors qu'un test au niveau des données restait
  vert : la chaîne existait dans la struct et aucun chemin de vue ne l'affichait. Même forme que
  `UnanchoredClaimBadge` livré avec 4 tests verts et zéro appelant.
- **`cancel()` est enfin appelé.** Une transcription de plusieurs minutes s'arrête. Refusé pendant
  `.recording` — une réunion en cours est irremplaçable — et sans effet depuis un état terminal.
  `cancel()` est passé sur le protocole `PipelineRunning` : le `as? PipelineRunner` compilait et
  rendait l'appel **inobservable** par tous les fakes, donc un espion aurait prouvé que la phase
  changeait pendant que le process enfant continuait à transcrire.
- **10 identifiants d'accessibilité** là où il y en avait 0. Une revue peut désormais *adresser*
  les contrôles, pas seulement lire du texte. Le bouton d'enregistrement était le cas à réfléchir :
  son titre change avec l'état (Enregistrer / Arrêter), donc l'adresser par titre le perd au moment
  précis où on voudrait appuyer sur stop.
- **La colonne de `—` nus** de l'inspecteur devient `(aucune correspondance)`, avec les trois états
  d'ancrage gardés comme deux-à-deux distincts et non vides.
- **Le chemin SIGTERM vers l'unmute est enfin gardé** — l'item le plus à risque du lot : un échec
  laisse le micro de l'utilisateur coupé pour tout le système, silencieusement, après la mort du
  process. `TerminationSignalHandlers` injecte les trois effets (`makeSource`,
  `ignoreDefaultDisposition`, `onTerminate`), donc aucun test ne lève un vrai signal ni ne tue le
  runner. Trois propriétés qui échouaient **silencieusement** sont épinglées : les sources doivent
  être **retenues** (un `DispatchSourceSignal` désalloué ne délivre plus rien, donc supprimer le
  tableau tue le chemin avec toute la suite au vert), la disposition doit être ignorée **avant** le
  resume, et l'unmute doit passer **avant** le terminate. Le garde de propriété est épinglé sur ce
  chemin aussi : un mute que l'UTILISATEUR a fait dans Réglages Système survit à un SIGTERM.
  Mutations 6/6. Le design des tests vient d'une lane qui a écrit la moitié ROUGE puis s'est
  arrêtée — état à reconnaître : `swift build` était **vert** pendant que
  `swift build --build-tests` échouait, donc la suite entière était injouable alors qu'un build de
  sources seules annonçait le succès.

Deux erreurs de process de ma part, notées parce qu'elles se répètent facilement :
`git commit --amend` dans cet arbre partagé a réécrit le message de commit d'une lane voisine
(HEAD avait bougé entre-temps ; restauré par `reset --soft`), et un chiffre de mutation est parti
dans un message de commit par raisonnement au lieu d'être mesuré. Les deux sont maintenant dans
`.claude/skills/swift-suite-hygiene/SKILL.md`.

## Ce qui a changé le 2026-07-30

**Je peux enfin voir la fenêtre moi-même, sans action de l'utilisateur.** C'était le blocage
central de tout ce projet : chaque revue de design dépendait d'un humain avec une souris.

- **Les permissions étaient DÉJÀ accordées** — `AXIsProcessTrusted()` → `true`,
  `screencapture -l` produit un PNG. Rien à activer. Le blocage était **l'app**.
- **Il n'existait aucune route pour ouvrir la fenêtre sans clic.** Le popover
  `MenuBarExtra(.window)` de SwiftUI n'expose RIEN à l'accessibilité (`AXPress` réussit, le
  sous-arbre est juste `AXMenuBarItem "Audio Waveform"`), aucun `CFBundleURLTypes`, et `⌘0`
  était déclaré sur un `Button` **à l'intérieur** du popover donc inerte quand il est fermé.
  C'était aussi un vrai trou d'accessibilité clavier.
- **Corrigé** (`c41e387`) : `open "clew://library"` ouvre la fenêtre, plus une commande de
  menu portant `⌘0` au niveau app. Le handler est installé via `NSAppleEventManager` au niveau
  AppKit — un `.onOpenURL` sur une scène n'existerait que pendant que la scène est rendue, soit
  le même piège une couche plus haut.
- **L'outil de revue** : `bash scripts/ui-evidence/capture.sh Clew /tmp/ui-ev` →
  screenshot **ciblé sur la fenêtre** + arbre d'accessibilité. Il résout le window-id **par
  propriétaire** puis le passe à `screencapture -l`, donc il ne peut structurellement pas
  capturer l'écran (la seule tentative plein écran avait attrapé du contenu confidentiel).
  Note : `screencapture -l` échoue si la fenêtre n'est pas au premier plan — activer l'app d'abord.

**⚠️ ET LA BOUCLE CI-DESSUS EXIGE UN ÉCRAN DÉVERROUILLÉ — elle a été bloquée le jour même.**
`ioreg -n Root -d1 -r | grep CGSSessionScreenIsLocked` → `Yes` : la fenêtre existe mais se déclare
`onscreen=no`, son compte `AXWindow` tombe à **0**, et `screencapture -l` la refuse. Une boucle
« autonome » qui exige quelqu'un devant la machine ne l'est pas.

**Le remplaçant fonctionne écran verrouillé** :

```bash
bash scripts/ui-evidence/render.sh /tmp/ui-render   # library-light.png + library-dark.png
```

Un `NSWindow` hors-écran + `NSHostingView` + `cacheDisplay`, dans la cible de TEST pour pouvoir
faire `@testable import OwnscribeMenuBar` (la voie `swiftc` autonome bute sur un timeout du
type-checker et pousse vers une réplique écrite à la main — exactement comme un harnais finit par
valider un design que l'app n'a pas). Capture `contentView.superview` (**NSThemeFrame**), sinon la
barre de titre et tout le champ de recherche sont absents de l'image.

**Connais ses angles morts avant de lui faire confiance** — ils sont imprimés à chaque run et
détaillés dans `APP_TEST.md` : `glassEffect` rend des octets **identiques** avec verre,
sans verre et verre-sur-conteneur (un seul md5 pour les trois), et la ligne sélectionnée est
peinte en noir opaque **par-dessus son icône, son libellé et son badge** — donc un badge présent
dans l'app est absent du rendu. Ne certifie jamais le verre ni un matériau sur un rendu.
Voie morte mesurée, ne pas réessayer : `ImageRenderer` dessine `List` en carré jaune d'interdiction.

**⚠️ LE DESIGN N'EST TOUJOURS PAS VALIDÉ, mais la liste a beaucoup changé : QUATRE des sept
écarts étaient FAUX.** Détail dans `TODO.md § 0`. Le premier, classé priorité 1 — « la fenêtre est
claire, la maquette est sombre » — était un fait sur **la machine** : elle est en mode clair,
l'app n'a aucun `preferredColorScheme`, donc elle obéissait correctement, et « corriger » aurait
écrasé le réglage auto de l'utilisateur. Deux autres (avatars, bande d'enveloppe) étaient déjà
codés et invisibles parce qu'**aucune réunion n'était sélectionnée** : rien ne rendait dans cette
colonne. Le seul écart qui a survécu est celui qui a été **REPRODUIT**, pas seulement vu.

**Regarder est nécessaire et ne suffit pas.** Une capture superpose un état système et un état de
code, et ne dit pas lequel produit quoi. Avant de coder sur un constat visuel, nomme le mécanisme.

Ce que l'arbre AX donne, contrairement à ce que ce fichier disait : **55 lignes**, avec le texte de
chaque ligne et ses cadres en pixels (`@433,322 174x16`) — de quoi mesurer l'espacement. Ce qui
manque, c'est `.accessibilityIdentifier` sur les vues *interactives*, donc on peut LIRE les
éléments mais pas les ADRESSER de façon stable.

## L'historique de la faute sur le design (gardé, parce qu'elle a été commise deux fois)

**Rejeté par l'utilisateur le 2026-07-28 après avoir ouvert l'app.**

Et la manière dont cette ligne est arrivée là compte plus que le design lui-même, parce que
**la même faute a été commise deux fois dans la même journée**.

Round 1 : `TODO.md` affirmait le design Glass livré, sur la foi de « standard components carry
Liquid Glass automatically ». La cible de déploiement avait bien été montée à macOS 26, et on en
avait déduit que Glass arrivait gratuitement. Faux : ce que la maquette appelle Glass est une
**mise en page** — avatars, bande d'enveloppe, échelle typo HIG, verre sur les rails. L'utilisateur
a ouvert l'app et l'a vu en secondes.

Round 2, le 2026-07-28 en fin de journée : le travail d'apparence était fait (`45a4f23`, 3 sites
`glassEffect`, jamais sur le transcript — la HIG l'interdit dans la couche contenu), la suite était
verte à 262, et la ligne de statut a été réécrite en « la fenêtre ressemble enfin au design validé »
— **sans que personne ait regardé**. Rejeté sur le champ.

La faute n'est pas une négligence sur un fait, c'est d'avoir **substitué la preuve disponible à la
preuve requise**. Une suite verte, 3 appels `glassEffect`, un symbole présent dans le binaire :
tout ça prouve que le code TOURNE. Rien n'est une preuve sur la façon dont il se LIT. Quand la
seule réponse honnête est « personne n'a regardé », il faut l'écrire. Et corriger une
affirmation-sans-preuve par une *autre* affirmation-sans-preuve n'est pas une correction.

**Piège d'outillage : la capture plein écran est interdite ici.** `screencapture -x` plein écran
est INUTILISABLE : un écran capture tout ce qui s'y trouve, pas seulement l'app sous test, et la
seule tentative a capturé du contenu confidentiel sans aucun rapport avec ce projet. Supprimé
immédiatement, mais l'exposition était réelle. Toute vérif visuelle doit cibler la fenêtre de
l'app SEULE (`-l <windowid>` ou `-R` sur son cadre), jamais le bureau. Et mieux vaut demander à
l'utilisateur de regarder que d'automatiser une capture d'un écran qui porte d'autres travaux.

**Ce qu'on ne sait PAS encore :** quelle partie du design est mauvaise. « Pas bon du tout » est un
verdict global, donc l'étape suivante est de regarder la fenêtre AVEC l'utilisateur, pas de deviner
un espacement ou une couleur et d'itérer à l'aveugle contre une cible que personne n'a vue.

**⚠️ BUG5 était encore vivant jusqu'au 2026-07-28**, dans le binaire que le pipeline utilise réellement. Le correctif de juillet a atterri dans les sources Swift sans jamais atteindre la production : `coreaudio.py` préfère `bin/ownscribe-audio` à tout ce qui est dans `.build`, `bin/` est gitignored, et seul `swift/build.sh` y copie. Le binaire livré avait donc trois jours de retard sur le correctif et halvait toujours la vitesse de lecture. Mesuré sur une vraie capture double piste : `bin/` → **12,81 s @24000 Hz** depuis des sources à 48 kHz ; `.build/` → **5,52 s @48000 Hz**. La signature est dans tes réunions conservées — celles du 24 juillet sont à 24000 Hz. Corrigé dans `001e93e` (rebuild + le test e2e résout le binaire via `_BINARY_CANDIDATES` et compare le taux fusionné à celui des sources + garde de péremption dans `check.sh`). **Tout enregistrement CLI d'avant le 2026-07-28 se lit à moitié vitesse — `./rec.sh redo <dir>` le refusionne correctement depuis les pistes conservées.** Leçon générale : demande quel artefact la production **charge**, pas celui que tu viens de construire.

**La fenêtre affiche enfin les échecs et l'avertissement de mute non confirmé** (`b8596e7`). Bannière dans le rail en verre, jamais dans la couche contenu, avec la décision dans une fonction pure : une erreur passe devant l'avertissement de mute, et cet avertissement n'est **volontairement pas dismissible** — on ne doit pas pouvoir faire taire « le call peut encore t'entendre » pendant que c'est vrai. Leçon de méthode retenue au passage : la première version élargissait l'accès de `phase` pour permettre un test, ce qui est le motif interdit sous un autre nom, et trois de ses tests forçaient des états que la production ne peut pas produire. Après reprise, la mutation ne tue plus qu'**1** test sur 3 — c'est le chiffre honnête, pas un chiffre plus faible.

**Les deux vérifications de mute qui bloquaient tout sont faites — automatisées, pas déléguées.** Dès que les AirPods se sont déconnectés, le micro intégré est devenu le défaut, ce qui a écarté le seul cas non assertable (le bug Bluetooth documenté de macOS). `OWNSCRIBE_TEST_REAL_MUTE=1 swift test --filter RealHardwareMuteTests` → 3 tests verts sur le vrai périphérique : un mute que *tu* as fait survit au quit, un mute fait par l'app est défait au quit, et basculer via l'app en prend possession. Mutation-vérifié : retirer la garde `appOwnsMute` rend le test rouge sur du vrai matériel, et le micro était quand même restauré ensuite — c'est ce qui prouve que le teardown tient aussi sur le chemin d'échec.

**Il y a maintenant de vrais tests bout-en-bout, pas seulement unitaires.** `tests/test_real_capture_e2e.py` (5 tests, `@pytest.mark.hardware`) pilote le binaire `ownscribe-audio` livré. Les écrire a corrigé trois croyances fausses que 617 tests mockés laissaient passer : pas de flag `--duration` (il enregistre jusqu'au SIGINT), l'aide sort sur **stderr**, et il écrit du **float32 IEEE** que le `wave` de la stdlib refuse — d'où la lecture via `soundfile`. Ils jouent aussi du son pendant la capture, ce qui est essentiel : le tap enregistre ce que la machine **sort**, donc sur un système muet il produit correctement un en-tête valide à **zéro frame**. Ma première version captait ce silence et accusait le binaire.

**La suite de tests ne touche plus ton micro.** `swift test` dégradait l'audio de la machine : 0 cycle CoreAudio `PauseIO/ResumeIO` avant un run, **7920 après**, et l'entrée des AirPods Max bloquée à 24 kHz (profil HFP « téléphone ») au lieu de 48 kHz — ce qui étouffe le son de toutes les apps jusqu'à renégociation. Trois suites atteignaient le vrai périphérique d'entrée. Corrigé dans `25d3282`, un run complet mesure désormais **0 cycle**. La cause profonde vaut d'être retenue : injecter un point d'entrée sur `start()` ne suffisait pas, car `MicCapture` détient `AVAudioEngine` en propriété stockée — le périphérique est réservé à la **construction** de l'objet, pas à son démarrage. Le meter : `/usr/bin/log show --last 30s | grep -cE 'PauseIO|ResumeIO'` (chemin absolu obligatoire, une fonction zsh masque `log`).

**⚠️ `5c00efd` est COMMITÉ MAIS PAS POUSSÉ, volontairement.** Il touche le mute système, et sa garantie centrale — l'app ne démute jamais un mute que tu as fait toi-même — n'est pas vérifiable sans matériel. Les deux tests qui décident sont dans `TODO.md` § « What W0-2/W0-3 changed ».

**Ce qui a été livré (2026-07-28) — W0-9 et W0-4:**

**W0-9 — Vérification de disponibilité CLI avant l'enregistrement** (8 tests) : L'app te prévient AVANT de commencer l'enregistrement que le CLI ownscribe est absent, donc tu ne record plus une réunion entière puis apprends que rien ne peut la transcrire. Une bannière apparaît quand le CLI n'est pas dispo : *« Audio will be recorded but not transcribed — the ownscribe CLI is missing. Restore it, then run ./rec.sh redo <dir> to transcribe this meeting from its retained audio. »* La vérif tourne avant le start et une fois à l'ouverture de fenêtre. L'enregistrement est **autorisé** (pas désactivé) car la réunion est irremplaçable — l'audio survit pour un `redo` ultérieur. La vérif est pas chère (lookup env + un `isExecutableFile`, pas de walk PATH) et respecte le seam `pipelineRunnerFactory` injecté. Précédence bannière : `.failed` → avertissement mute → avertissement CLI → nil, donc un vrai échec ou un état mute-non-confirmé passe toujours en premier. Les tests épinglent la précédence et prouvent que la factory est appelée.

**W0-4 — Les compteurs sidebar fonctionnent maintenant** (implémenté par `builder-counts` en parallèle) : Les compteurs des filtres action et anchor étaient toujours à zéro car aucun writer n'existait — ils sont maintenant calculés à chaque refresh sidebar (0,44 ms, pas de cache nécessaire). Les compteurs sont `Int?` plutôt que `Int`, car sur les six réunions sur disque **une seule** a un `anchors.json`, et son objet `anchors` est `{}` — donc **zéro** a des ancres exploitables (mesuré le 2026-07-29). Render un compteur absent comme `0` clamerait « toutes les affirmations ont une preuve » pour des réunions jamais vérifiées, ce qui est l'échec du signal anti-hallucination W0-1. Absence → nil → rendu en texte grisé ou état UI distinct. Le piège qui se généralise : quand un compteur a une source-fichier qui peut ne pas exister (un `anchors.json` ajouté tardivement, une vérif différée), le typer `Int?` pour que l'absence ne se fasse pas passer pour zéro. Scope comme pas cher, donc pas de couche cache ajoutée.

Les deux défauts avaient la même forme : des valeurs câblées jusqu'à des consommateurs jamais appelés. Ni l'un ni l'autre n'était détectable par une suite verte.

**Un seul bug ouvert, trouvé le 2026-07-28** en traçant les valeurs jusqu'à leur CONSOMMATEUR : rien en Swift ne lit `envelope.json`, donc la timeline ne peut pas être dessinée (W0-5). La collision d'audio dans la même minute est corrigée (`fe4aba7`), et le blocage de l'app + la fuite du tap ont été **réfutés** sur le code livré : la garde d'identité de run de `5c00efd` les avait fermés par effet de bord.

**Leçon la plus coûteuse de la journée** (six tentatives sur un seul correctif) : quand plusieurs consommateurs lisent une même chaîne, le moins exigeant passe et c'est le plus exigeant qui décide. `MeetingSummary` dérive deux valeurs du nom de dossier — la date (`parts[1]` doit valoir exactement `HHmm`) et le titre (`parts[2]` = le slug). **Tous les noms candidats parsaient la date ; un seul préservait le titre**, donc chaque test aller-retour bâti sur la date passait sur toutes les mauvaises réponses. Avant de changer un format : énumérer ses consommateurs (`grep -rn lastPathComponent`), asserter sur la sortie de *chacun*, et sonder toute regex en cinq lignes — « ça parse » est nécessaire, jamais suffisant.

**Piège de diagnostic à connaître** (un handoff d'une autre session s'y est fait prendre le 28/07) : cinq SIGTRAP `xctest` ont été attribués à `EnrolledSpeakerStore.names(in:)`, avec un correctif recommandé sur du code qui n'a **aucun** défaut — la fonction n'a jamais contenu d'`assertionFailure` de toute son histoire. `_assertionFailure` est le symbole de trap générique de Swift ; la frame au-dessus était `Array._checkSubscript`, donc un index hors limites. Et les cinq crashs tournaient depuis `/private/tmp/*/ownscribe-audioPackageTests` — des copies isolées d'agents de revue, pas le dépôt, dont la suite était verte pendant tout ce temps. Vérifier le chemin du bundle qui crashe avant de toucher la production.

**⚠️ Une seule chose attend l'utilisateur, et ce n'est plus « la voir ».** La fenêtre **a** été vue, deux fois le 28/07, et rejetée les deux fois (voir plus haut). Ce qui manque est une lecture *précise* : « pas bon du tout » porte sur l'ensemble, personne n'a nommé une partie. Donc la question est « ouvre `⌘0` et dis laquelle des huit vérifications de `APP_TEST.md` § Design pass échoue, et comment » — aucun audit ne peut la fermer, et deviner l'espacement encore moins. Le bundle installé est plus ancien que ces commits : relancer `bash swift/build-app.sh` d'abord (jamais depuis un agent : il `rm -rf` le bundle et ses autorisations TCC).

Le volet Réglages ajouté le 29/07 (micro + délai de silence) est dans le même cas : les tests prouvent que l'écriture du fichier de config est correcte, ils ne disent **rien** de son apparence. Personne ne l'a regardé.

**Design retenu : Glass** (direction B de `design/directions.html`), choisie après trois maquettes construites sur l'apparence réelle de ce Mac (mode sombre, accent violet) et sur l'enveloppe RMS réelle du call du 27 juillet — pas des barres inventées. Cible de déploiement montée à macOS 26 pour que Liquid Glass soit natif ; les 5 targets sont épinglés en mode langage Swift 5, car passer les outils en 6.0 a sorti 3 erreurs de concurrence stricte dans le code CoreAudio (chantier séparé).

**Le Swift a été audité indépendamment** (huit mutations, copie isolée). Le chemin de mute tient : indicateur figé sur « vérifié » → 1 rouge, boucle de démute au quit réduite à un essai → 1 rouge, suppression de la relecture verify-after-set → **6 rouges**. Chemins de sortie énumérés par grep, pas supposés — ⌘Q, force-quit et déconnexion passent tous par `willTerminateNotification`. Deux propriétés passaient 160 tests tout en étant remplaçables par une constante (`isRecording`, et le garde anti-double-comptage du parseur) : les deux sont désormais gardées. Détail dans `TODO.md` et `LESSONS_LEARNED.md`.

**Il n'y a plus de CI.** GitHub Actions n'a jamais réussi une seule fois (29 `startup_failure` à 0 s, repo privé, runner macOS facturé 10x). Remplacé par `bash scripts/check.sh` : 9 contrôles locaux dont la compile release.

**Une revue de code complète (2026-07-27) a fermé 11 findings réels sur 14.** Quatre relectures indépendantes ont tourné sur le même diff, et **chacune a trouvé ce que les trois autres avaient manqué**. La pire trouvaille est arrivée deux heures après que tout le monde ait déclaré le lot terminé : `silence_timeout` était câblé jusqu'au tap mais le callback n'atteignait personne — l'app ne s'arrêtait donc toujours jamais. Détail dans `TODO.md` § What the review changed.

**Deux leçons du 28 juillet, qui coûtent du temps si on les redécouvre.** (1) Un test qui exige un entrelacement précis sur un acteur sérialisé est le mauvais outil : vérifier que le pipeline qui se termine n'écrase pas l'enregistrement en cours a produit **deux blocages** de 23 min et 6 min, verrou SwiftPM tenu, deux autres agents bloqués — `AppState`, le faux runner et le corps XCTest sont tous `@MainActor` pendant que XCTest fait tourner une runloop sur ce thread. La sortie est d'extraire la DÉCISION de la chorégraphie : une fonction pure, 7 tests, 0,001 s. Un test qui se bloque est pire qu'un test qui échoue — il ne rapporte rien et bloque la machine : on le supprime, on ne le désactive pas. Repère utile : la suite entière tourne en ~38 s, donc au-delà de ~90 s ça bloque, et `lldb -p <pid> --batch -o "thread backtrace all"` nomme la cause en une commande. (2) Corriger un indicateur menteur peut créer un mensonge pire — semer `isMuted` depuis le matériel aurait fait démuter silencieusement au quit un mute fait dans Réglages Système.

Leçon de méthode qui vaut pour la suite : **trois des tests écrits pour ces corrections ne pouvaient pas échouer** (un `XCTAssert(true)` nu, un espion asserté au lieu du processus enfant, une comparaison `phase == .recording(startedAt: Date())` fausse dans tous les cas). Une suite verte n'est pas une preuve. Casser ce qu'un test défend et le voir rougir, si.

**Éprouvée sur un vrai call de 17,5 min** (2026-07-27, réunion de travail bilingue sur Google Meet dans Dia) : le tap a tenu tout le call malgré des changements d'app et des coupures réseau, zéro minute silencieuse, 3 locuteurs séparés, résumé factuel. Mais ce call a tourné sur un bundle antérieur au fix BUG4, donc il n'a capté que les autres participants — la voix du propriétaire n'y est pas.

Il reste la passe matériel côté utilisateur — voir `TODO.md` § YOUR TURN.

## Comment on est arrivé là (décisions et pourquoi)

Point de départ : remplacer Spark AI par une solution locale, fiable, avec diarisation, sur Mac, FR+EN.

Décisions tranchées par débat adversarial (BMAD) + recherche cross-vérifiée, puis par un pilote empirique :

- **Fork `paberr/ownscribe`** plutôt que greenfield — il apportait déjà la capture macOS + le pipeline whisperx/pyannote. Construire de zéro était de la sur-ingénierie.
- **Whisper large-v3**, pas turbo, pas Parakeet, pas Canary. *(Volet turbo SUPERSEDÉ le
  2026-08-24 — tests utilisateur + audit BMAD : turbo ≈ large-v3 en fr spontané, la citation
  anti-turbo d'origine était invalide ; `turbo` est le modèle de cette machine via config.toml,
  le défaut code reste large-v3. Voir LESSONS_LEARNED.md.)* Turbo est plus faible en FR. Parakeet n'a aucun conditionnement de langue → il **traduit involontairement** le français spontané en anglais (falsification silencieuse, disqualifiant). Canary était un vrai candidat A/B (il a `source_lang`) mais le **pilote sur audio réel code-switché l'a fait perdre de 66 points** sur les spans de bascule → whisperx reste défaut.
- **Capture = CoreAudio process tap** (macOS 14.2+), pas ScreenCaptureKit : SCK exige la permission « Enregistrement d'écran » même pour de l'audio seul, ce qui contredisait l'exigence « audio uniquement ». Le tap utilise la permission audio-only. SCK gardé en fallback <14.2.
- **Ta voix vs le call = deux sources physiques**, pas de la diarisation : ton micro (ce que tu envoies) = `mic.wav` = « Owner » ; le tap système (ce que tu reçois) = `system.wav` = diarisé. Séparation parfaite par construction — mais seulement **au casque** (sur haut-parleurs, l'audio du call re-rentre dans le micro → `echo_cancellation`).
- **Diarisation pyannote community-1 sur CPU**, jamais MPS. De toute façon tout le chemin ASR est CPU-bound (CTranslate2 n'a pas de backend Metal), donc forcer CPU ne coûte rien.
- **Nommage réutilise les embeddings par cluster de pyannote** — aucune dépendance ECAPA/SpeechBrain ajoutée.
- **Mute maître système** via `kAudioDevicePropertyMute` avec **verify-after-set obligatoire** : on relit l'état, et on ne dit « muté » que si la relecture confirme. C'est ce qui attrape le bug macOS documenté sur AirPods (le mute atterrit sur la sortie au lieu de l'entrée) sans avoir à traiter le Bluetooth comme un cas spécial.
- **Canary isolé en subprocess** (`uv run --with mlx-audio`) : mlx-audio exige `huggingface-hub>=1.0`, whisperx le cape `<1.0` — conflit irréductible, aucun fix par config ne marche. Le venv de base reste bit-identique.

## Les bugs qui comptent (détail complet dans `LESSONS_LEARNED.md`)

Trouvés par des runs RÉELS, pas par des tests synthétiques :

- **BUG0 (critique)** — le tap a **gelé Zoom** au point de ne plus pouvoir rejoindre un call ; Ctrl+C libérait instantanément. Cause : aucun Info.plist embarqué → pas de `NSAudioCaptureUsageDescription` → macOS n'avait rien à afficher comme prompt → le tap non autorisé bloquait CoreAudio ~60s, gelant tous les clients audio. Un test sur tonalité synthétique n'aurait jamais pu l'attraper.
- **13 Go / 38,9 h de sortie depuis 3 s de capture** (pré-existant dans ownscribe) — un fichier temp sans chunk `data` alimentait un compte de frames corrompu.
- **BUG2** — le résumé LLM **inventait** des noms et des engagements absents de l'audio. Dangereux sur un compte-rendu pro.
- **BUG3** — offset mic↔système de -28,3 s → l'ordre chronologique du transcript cassé. La cause n'était PAS le calcul d'offset (triangulé 3 fois) mais le merge qui ne gérait que les offsets positifs.
- **Le mute pouvait te laisser muté** — le démute automatique ne se déclenchait que via un bouton précis du menu ; Cmd+Q, force-quit ou une extinction laissaient le micro système coupé, silencieusement. Trouvé par le reviewer indépendant en grepant tous les chemins de sortie.

## Hygiène de travail (règle permanente, voir `CLAUDE.md`)

TDD test-first (rouge → vert, transition rapportée), reviewer **indépendant** qui re-exécute les preuves au lieu de lire le diff, scrutin renforcé sur le code à fort blast radius (mute système, tap CoreAudio), et « vérifie, ne suppose pas » — le disque et `git log` sont la vérité, pas un message disant « c'est fait ».

Cette boucle a attrapé, entre autres : une preuve de vérification inexacte, un faux négatif de test (venv qui shadow-importait le repo principal), deux violations de la règle no-comments, un test qui dormait 3,2 s, et une commande erronée dans la checklist de test elle-même.

## Ce que le token et le build ne demandent plus

- **Le token HF n'est plus à exporter.** Il vit dans `~/.config/clew/config.toml` (chmod 600, hors du repo) pour le CLI, et dans le Keychain login (`com.ownscribe.menubar` / `hf_token`) pour l'app. `export HF_TOKEN=...` reste un override ponctuel.
- **`swift/build-app.sh` installe lui-même dans `/Applications`** et échoue si le binaire installé diffère de celui buildé. Raison : un call de 17 min a été enregistré contre un bundle périmé parce que builder et installer étaient deux gestes manuels séparés.

## Performance — le levier trouvé

whisperx impose `threads=4` par défaut (`asr.py:329`) et le code ne le surchargeait pas : sur un M4 Max à 12 cœurs performance, un quart de la machine travaillait. La transcription se dimensionne maintenant sur `hw.perflevel0.physicalcpu`. Mesuré sur 90 s du vrai call : **30,9 s → 20,5 s, transcript identique au mot près**. Contre-intuitif : 16 threads est PIRE (23-25 s), les 4 cœurs d'efficacité freinent le lot.

La diarisation est désormais l'étape la plus chère (0,63x temps réel contre 0,33x pour l'ASR). Le détail des pistes ouvertes (FluidAudio, turbo, mlx-whisper) et des mesures est dans `TODO.md` § Performance. *(SUPERSEDÉ le 2026-08-25 : la diarisation tourne sur MPS par défaut — RTF 0,60 → 0,020 mesuré, 29,5×, parité bit-fidèle vérifiée par gate ; voir `TODO.md § 2026-08-25`. FluidAudio mesuré et clos « pas nécessaire ».)*

## Points ouverts / pièges connus

- Le **raccourci global ⌘⇧M** n'a qu'**une** confirmation en conditions réelles (la re-vérification a été bloquée par l'écran en veille, qui empêche l'injection de touches). À valider sur matériel réveillé.
- **AirPods** : le mute système y est le cas fragile (bug macOS documenté). Le garde-fou avertit si la relecture échoue — si tu vois l'avertissement, c'est le garde qui fonctionne, pas une panne.
- **Le cas salle de réunion** (N personnes sur un seul canal Zoom) a un **plafond physique** : une fois les voix sommées en mono, la parole simultanée n'est pas récupérable. L'extraction de locuteur cible (VoiceFilter & co) a été évaluée et écartée : mauvaise direction (elle extrait la cible et supprime les autres), mesurée sur de l'anglais lu propre, et sans artefact déployable sur Mac/FR.
- Ne **jamais supprimer** le certificat de signature une fois créé : un cert recréé = nouvelle identité = macOS réinitialise toutes les permissions.

## Fichiers à lire en priorité

`TODO.md` (état + les 3 étapes restantes) · `CLAUDE.md` (règles projet + hygiène) · `LESSONS_LEARNED.md` (journal des bugs) · `APP_TEST.md` (checklist matériel) · `BUILD.md` (cert + build de l'app) · `NOTES.md` (détails d'implémentation).
