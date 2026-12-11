# Comparaison qualité locale / cloud — 27 octobre 2026

## Conclusion et correction du verdict précédent

Qwen3-ASR 0.6B est un modèle local rapide déjà validé en fonctionnement sur ce Mac.
Nous n’avons PAS démontré qu’il est le meilleur modèle local ni qu’il égale
`gpt-4o-transcribe-2025-03-20`, l’ancien moteur cloud de Clew, retiré depuis. Le précédent
stimulus synthétique de 51 mots et les nombres de mots des réunions ne permettent
pas de conclure à une parité de qualité.

Qwen3-ASR 1.7B est le premier candidat à essayer pour une priorité qualité avec le
moteur MLX existant. Ce n’est pas une garantie de parité : il perd et gagne contre
GPT-4o-Transcribe selon le corpus. Sa taille dépasse la contrainte initiale « plus
petit que Whisper large » en nombre de paramètres. Aucun modèle, réglage par défaut
ou transcript utilisateur n’a été remplacé pendant cette comparaison documentaire.

## Comparaison directe publiée par Qwen

WER en %, plus bas = mieux. Chiffres provenant d’un même tableau de la fiche
[Qwen3-ASR 1.7B](https://huggingface.co/Qwen/Qwen3-ASR-1.7B#evaluation).
Évaluation par l’éditeur Qwen ; inférence BF16, pas notre conversion MLX 8 bits.
Les résultats GPT ne documentent pas ici le même identifiant daté que le hub cloud d'entreprise.

| Corpus | Qwen 0.6B | Qwen 1.7B | Whisper large-v3 | GPT-4o-Transcribe |
| --- | ---: | ---: | ---: | ---: |
| LibriSpeech anglais propre | 2,11 | 1,63 | 1,51 | 1,39 |
| LibriSpeech anglais difficile | 4,55 | 3,38 | 3,97 | 3,75 |
| Common Voice anglais | 9,92 | 7,39 | 9,90 | 9,08 |
| FLEURS anglais | 4,39 | 3,35 | 4,08 | 2,40 |

Le 1.7B réduit ici les erreurs du 0.6B d’environ 23–26 % relativement, selon le test.
Ce ne sont ni des réunions FR/EN ni des scores de diarisation. Le mauvais score GPT
sur GigaSpeech dans ce même tableau n’est pas utilisé pour prétendre que Qwen bat
universellement GPT : sensibilité au protocole, au découpage et au domaine.

Multilingue incluant le français, dans la même source (moyennes, PAS des scores
français seuls) :

| Corpus | Qwen 0.6B | Qwen 1.7B | Whisper large-v3 |
| --- | ---: | ---: | ---: |
| Common Voice, 13 langues | 12,75 | 9,18 | 10,77 |
| FLEURS, 12 langues | 7,57 | 4,90 | 5,27 |
| MLC-SLM, 11 langues | 15,84 | 12,74 | 15,68 |

Aucune preuve identifiée ici de parité avec le modèle cloud daté sur des réunions
avec changements de langue au sein d’une phrase, noms propres et chevauchements.

## Vérification Apple Silicon indépendante de l’éditeur des poids

Le mainteneur de [mlx-qwen3-asr publie son protocole et ses artefacts](https://github.com/moona3k/mlx-qwen3-asr/blob/main/docs/benchmarks/2026-02-15-quality-matrix-refresh.md)
sur M4 Pro : 100 échantillons LibriSpeech par sous-ensemble, puis un petit manifeste
FLEURS multilingue de 100 échantillons au total.

- Anglais test-other : 4,20 % WER (0.6B) contre 3,45 % (1.7B).
- Sous-ensemble français du petit manifeste : 18,2 % contre 4,1 %.
- Latence du 1.7B environ 2,8× celle du 0.6B dans ce runtime et ce protocole.

Le très petit sous-ensemble français et les différences de runtime interdisent
l’extrapolation « quatre fois meilleur en français » ou « exactement 2,8× plus lent
sur le M5 ». Ces données corroborent surtout l’intérêt d’un essai du plus gros modèle.

La [conversion MLX 1.7B 8 bits](https://huggingface.co/mlx-community/Qwen3-ASR-1.7B-8bit)
existe pour mlx-audio, avec 2,46 Go de fichiers. Ce poids sur disque n’est pas la
consommation mémoire totale. La machine a 36 Gio ; il n’y a pas ici d’obstacle évident
lié à la taille des poids, mais aucun test local 1.7B n’a encore été exécuté.

## Autres candidats

| Candidat | Preuve publiée utile | Limite pour notre besoin |
| --- | --- | --- |
| Cohere Transcribe 2B | Snapshot Open ASR du 26 mars : moyenne anglaise 5,42 %, AMI réunions 8,15 % | Cohere indique explicitement une langue présélectionnée, absence de détection automatique et résultats irréguliers en code-switching |
| IBM Granite 4.0 1B Speech | IBM publie moyenne anglaise 5,52 %, AMI 8,44 % ; français et mlx-audio documentés | Le nom 1B désigne le backbone ; la fiche compte ~2B au total. Pas d’essai de nos changements FR/EN |
| Whisper large-v3 | Référence connue et ancien pipeline du projet | Taille exclue par la décision initiale ; pas le meilleur sur tous les benchmarks ; CPU CTranslate2 sans Metal |
| Canary 1B v2 / Parakeet v3 | Français/anglais et versions locales disponibles | Défaillances sur code-switching consignées dans le projet ; pas de nouvelle preuve les levant ici |

Sources primaires : [Cohere, tableau du snapshot et limites](https://huggingface.co/CohereLabs/cohere-transcribe-03-2026),
[article de lancement daté](https://huggingface.co/blog/CohereLabs/cohere-transcribe-03-2026-release),
[IBM Granite](https://huggingface.co/ibm-granite/granite-4.0-1b-speech).
Ne pas présenter le snapshot de mars comme le classement actuel d’octobre ; les
scores de variantes HF plus récentes et de corpus nettoyés ne sont pas mélangés ici.

## Évaluation nécessaire pour choisir à qualité comparable au cloud

Conserver les sorties de production et travailler sur des extraits temporaires
identiques : français, anglais, changements de langue, termes techniques, noms,
chevauchements. Une référence humaine corrigée permet de comparer WER et mots
importants omis/ajoutés ; un résultat cloud n’est pas une vérité de référence.
Comparer 0.6B, 1.7B et le modèle cloud daté si disponible, avec les mêmes entrées et
vocabulaire. Séparer erreur de reconnaissance, qualité des horodatages et attribution
des intervenants.

Un écart de pipeline a aussi été constaté en lisant le code : le worker Qwen actuel
n’envoie ni `initial_prompt` ni `hotwords`, alors que l’ancien moteur cloud les recevait. Il faut
inclure le vocabulaire métier dans le protocole et valider sa prise en compte pour
comparer honnêtement les moteurs. Ce point n’a pas été modifié pendant la recherche.
