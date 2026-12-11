# Local transcription — validation du 26 octobre 2026

Machine : Apple M5 Max, 36 Gio, 18 cœurs CPU (6 Super + 12 Performance),
GPU 32 cœurs. WhisperX 3.8.5,
CTranslate2 CPU int8, 6 threads. Les chiffres des anciennes sessions sur un autre
Mac ne décrivent pas cette machine.

## Choix livré

**Whisper medium multilingue**, 769 M de paramètres, est installé et proposé dans
Réglages et Retranscrire, avec **Qwen3-ASR 0.6B MLX 8 bits**. Qwen est un moteur
local explicite.
Medium est plus petit que large (1 550 M) et n’en dérive pas.
`large-v3-turbo` dérive de large et ne répond donc pas au critère demandé.
Source : [OpenAI Whisper](https://github.com/openai/whisper#available-models-and-languages).

Medium réutilise le pipeline WhisperX existant : VAD pyannote, alignement des mots
français/anglais, puis diarisation pyannote si activée et autorisée. Les dépendances
Python existaient déjà ; FFmpeg 9.0.2 et les données NLTK `punkt_tab` ont été installés.
Les poids [CTranslate2 medium](https://huggingface.co/Systran/faster-whisper-medium),
le VAD et les alignements FR/EN sont téléchargés. Hugging Face répond normalement,
sans miroir. La transcription et l’alignement ont fonctionné avec `HF_HUB_OFFLINE=1`.

**Installation de la diarisation non terminée** : aucun jeton HF n’est configuré
sur ce Mac dans le TOML ou le trousseau de l’app ; le dépôt officiel
[pyannote community-1](https://huggingface.co/pyannote/speaker-diarization-community-1)
renvoie 401. L’utilisateur doit accepter ses conditions et fournir son jeton dans
les réglages de Clew. Il faudra ensuite télécharger les poids et activer
`[diarization] enabled = true`. Ne pas annoncer des identifiants réels de locuteurs
validés tant que cet essai n’a pas eu lieu.

## Mesures et limites

Essai sur une copie de 60 s d’une réunion, uniquement sous
`/tmp/clew-local-validation/`, sans modification de la source :

| Moteur | Mesure | Résultat |
| --- | --- | --- |
| Whisper medium / WhisperX | ASR + alignement, chargement inclus | 26,37 s ; 167 mots alignés |
| Qwen3-ASR 0.6B MLX 8 bits | ASR seul, modèle déjà chargé | 3,75 s ; 186 mots |

Les nombres de mots ne mesurent pas la précision. Aucune référence corrigée du
clip réel n’a été produite. Les temps Qwen et WhisperX ne couvrent pas les mêmes
étapes et ne sont pas un ratio de vitesse à qualité égale.

Stimulus synthétique contrôlé, 51 mots, français suivi d’anglais (voix Thomas et
Samantha écrites dans des fichiers, jamais diffusées) : medium **3,92 % WER**, Qwen
**0 % WER**. Normalisation : minuscules, ponctuation et espaces. Ce test court ne
représente ni les chevauchements ni les changements de langue dans une même phrase.

## Candidats communautaires examinés

- [Qwen3-ASR 0.6B](https://huggingface.co/Qwen/Qwen3-ASR-0.6B) et sa
  [conversion MLX 8 bits](https://huggingface.co/mlx-community/Qwen3-ASR-0.6B-8bit) :
  candidat le plus prometteur de cet essai. Poids téléchargés et moteur intégré
  dans les sélecteurs de l’app. Worker `mlx-audio==0.6.1` dans un venv dédié
  (`~/clew-qwen/.venv`, versions figées dans `qwen_mlx_requirements.txt`,
  créé par `bash scripts/setup-qwen-mlx.sh`), dépendances isolées sans modifier le
  verrou de Clew. Plus de `uv` au moment de transcrire : voir la panne du 18 novembre
  plus bas. Découpage
  VAD de 25 s maximum, langue détectée par passage, alignement WhisperX FR/EN.
  Le chemin complet a produit 51 mots alignés en 6,08 s sur le stimulus bilingue ;
  deux réunions complètes ont été transcrites et alignées (détails ci-dessous).
  La diarisation réelle reste bloquée par le jeton HF. Les débits publiés sur accélérateurs avec
  forte concurrence ne décrivent pas un M5 Max.
- [Parakeet v3 0.6B NVIDIA](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3),
  [conversion MLX](https://huggingface.co/mlx-community/parakeet-tdt-0.6b-v3) et
  [parakeet-mlx](https://github.com/senstella/parakeet-mlx) : français et anglais,
  horodatages natifs, exécution Apple Silicon. Pas retenu : le projet documente
  des traductions involontaires sur français spontané ; pas de nouveau benchmark
  sur ce Mac permettant de lever ce défaut.
- [Canary 1B v2](https://huggingface.co/nvidia/canary-1b-v2) : 978 M de paramètres,
  25 langues. Adaptateur pilote déjà présent. L’ancien pilote du projet indique
  une régression sur les passages avec changement de langue ; non réévalué ici.
- [CrisperWhisper 2.0 medium](https://huggingface.co/nyralabs/CrisperWhisper2.0_medium) :
  modèle récent, surtout documenté/évalué en anglais et allemand, moteur CT2
  spécifique et licence de recherche non commerciale. Pas retenu pour ce pipeline
  de réunions FR/EN.

## Comportement de l’app

Le choix `local:medium` écrit `engine = "whisperx"`, `model = "medium"` dans la
section transcription, en préservant les autres réglages.
Le choix `local:qwen3-asr-0.6b` écrit `engine = "qwen_mlx"` et son identifiant
de modèle. Retranscrire utilise `reprocess --local-model medium DIR` ou
`reprocess --local-model qwen3-asr-0.6b DIR`.

Un fichier `transcription_engine.json` conserve le moteur réellement utilisé ; la
fiche de réunion l’affiche. Les détails de progression gardent le moteur pendant les
mises à jour. Le basculement automatique d’un ancien moteur cloud vers medium n’existe
plus : `fallback_used` vaut toujours `false`, et reste dans le fichier parce que les
anciennes réunions et l’app le lisent.

Un `config.toml` qui nomme encore un moteur retiré ne casse rien : ses sections
orphelines sont ignorées, et un `[transcription] engine` hors de `whisperx`,
`qwen_mlx` et `canary_mlx` retombe sur Qwen3-ASR 1.7B local, avec une ligne
d’avertissement sur stderr.

L’ancienne attribution des noms par un LLM, qui devinait à partir du texte seul, a été
retirée. Ses fichiers `speaker_labels.json` restent lisibles : la copie d’une
transcription avertit que ces noms ont été devinés. Aucun audio d’une réunion existante
n’a été réécrit ; aucun certificat n’a été créé.

## Deux réunions traitées à la demande de l’utilisateur

Autorisation explicite après les essais temporaires : transcrire les deux réunions
sans transcript. Noms, résumé et correction désactivés pour ce traitement, sans
modifier les préférences globales.

| Réunion | Durée audio | Qwen + alignement, mix final | Mots | Segments |
| --- | --- | --- | --- | --- |
| 2026-10-23 12:03 | 37 min 07 s | 69,79 s | 5 691 | 478 |
| 2026-10-26 09:41 | 34 min 25 s | 66,01 s | 5 064 | 201 |

La première passe double piste révélait une duplication : 59,8 % des groupes de
cinq mots du micro étaient aussi présents sur le système au même moment. Le
résultat initial comptait 10 751 mots. Les deux résultats finaux utilisent donc
`recording.wav` mixé, une seule fois ; les premiers résultats de cette session ont
été sauvegardés sous `/tmp/clew-local-validation/`. Les WAV sources ont conservé
leur taille et mtime. Les bornes et l’ordre des segments finaux ont été vérifiés.

Chaque réunion reçoit `transcription_input.json` avec `{"mode":"mixed"}` afin que
Retranscrire conserve ce choix. Sans ce fichier, le pipeline conserve son
comportement double piste. Ce n’est pas une détection automatique d’écho pour les
nouveaux enregistrements. Un mode invalide ou une piste mixée absente déclenche une
erreur explicite. Aucune identité de locuteur n’a été attribuée à ces mixes sans
la diarisation autorisée ; la détection de langue et les horodatages sont disponibles.

## Qwen défini par défaut et call de 16:31

À la demande explicite de l’utilisateur, la configuration de ce Mac utilise maintenant
Qwen local par défaut. Le call de 16:31 (46 min 37,51 s) a été refait depuis le mix avec Qwen :
95,026 s pour 9 459 mots et 250 segments, alignement inclus, sans noms LLM ni diarisation.
Cela représente **2,038 s par minute audio** en moyenne. Un extrait isolé de 60 s a
pris **6,348 s** (205 mots alignés), chargement inclus. Les deux mesures incluent le
chargement ; le coût fixe est amorti sur une longue réunion.

La topologie a été vérifiée par sysctl (`Super`, `Performance`) et correspond aux
[spécifications Apple](https://support.apple.com/en-us/126319). La règle CT2 héritée
qui ne lit que perflevel0 ne mobilise que 6 threads sur ce M5 : ce n’est pas une preuve
d’optimalité à 6 contre 18. Qwen utilise bien le GPU Metal par défaut ; l’alignement
reste sur CPU. Aucun réglage ne garantit que tous les cœurs soient saturés à chaque
instant, et réserver toute la RAM ne constitue pas une optimisation.

## Mise à jour du 27 octobre : priorité qualité

**Qwen3-ASR 1.7B MLX 8 bits est maintenant le défaut utilisateur et le choix recommandé
par l’app.** Le 0.6B reste proposé pour la vitesse. L’utilisateur précise que ses
réunions sont surtout monolingues FR ou EN. Les poids 1.7B ont été téléchargés et le
worker charge réellement le repo demandé ; la provenance affiche la bonne taille.

`reprocess --local-model qwen3-asr-1.7b DIR` sélectionne explicitement cette taille.
La sélection dans les réglages écrit `engine="qwen_mlx"` et
`model="qwen3-asr-1.7b"`. Les choix 0.6B et medium sont conservés.

Tests réels sans réseau sur copies temporaires de 60 s : anglais 10,356 s (142 mots
alignés), français 5,661 s (204 mots alignés). Ce sont des validations de fonctionnement
et de temps, pas une mesure de WER ni une parité avec un moteur cloud. Aucun transcript
existant n’a été refait pour ces essais. Voir la
[comparaison de qualité publiée](local-model-benchmarks-2026-10-27.md).

## Panne du 18 novembre : le worker Qwen ne dépend plus du cache uv

Homebrew a mis `uv` à jour (0.13.9) le 17 novembre. Cette version lit ses paquets dans de
nouveaux répertoires de cache (`simple-v28`, `wheels-v8`) ; ceux d'octobre restaient dans
`simple-v27`/`wheels-v7`. Le worker était lancé en `uv run --offline --with
mlx-audio==0.6.1`, donc hors ligne il ne trouvait plus rien et chaque transcription locale
échouait : `mlx-audio was not found in the cache`. Une résolution en ligne aurait aussi
fait dériver les dépendances non figées (transformers 5.20.2 → 5.23.0, huggingface_hub
2.3.0 → 2.4.0), sans validation.

Le worker tourne maintenant avec le Python d'un venv dédié, `[qwen_mlx] python`
(par défaut `~/clew-qwen/.venv/bin/python`), lancé en `python -I`. Les 37 paquets de
l'environnement qui a produit les transcriptions de novembre sont figés dans
`src/clew/transcription/qwen_mlx_requirements.txt`. Installation, une seule fois et en
ligne :

```bash
bash scripts/setup-qwen-mlx.sh            # ou : bash scripts/setup-qwen-mlx.sh /autre/chemin/.venv
```

Si le venv manque, la transcription échoue tout de suite avec un message qui donne le
chemin et cette commande. `tests/test_qwen_mlx_real.py` (`hardware`, donc hors
`check.sh`) fait dire une phrase française à `say` et la transcrit par le vrai chemin de
production, avec un PATH réduit à `/usr/bin:/bin`. Le pilote Canary utilise encore
`uv run --with`.
