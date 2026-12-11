"""Cosine-similarity matching between diarized speaker clusters and enrolled voiceprints."""

from __future__ import annotations

import math
from dataclasses import dataclass

from clew.speakers.base import DEFAULT_MATCH_THRESHOLD, VoiceprintDB

DEFAULT_BORDERLINE_MARGIN = 0.05

STATUS_ENROLLED = "enrolled"
STATUS_BORDERLINE = "borderline"
STATUS_UNKNOWN = "unknown"

UNNAMED_VOICE_PREFIX = "Voix"


def cosine_similarity(a: list[float], b: list[float]) -> float:
    if len(a) != len(b) or not a:
        return 0.0
    dot = sum(x * y for x, y in zip(a, b, strict=True))
    norm_a = math.sqrt(sum(x * x for x in a))
    norm_b = math.sqrt(sum(y * y for y in b))
    if norm_a == 0.0 or norm_b == 0.0:
        return 0.0
    return dot / (norm_a * norm_b)


def centroid_embedding(embeddings: list[list[float]]) -> list[float]:
    """Elementwise mean of N enrolled samples.

    Matched with CENTROID rather than MAX-per-sample (measured, not guessed):
    a synthetic simulation calibrated to the empirical Kim-vs-Dana 0.637
    cosine gave MAX a 40.5% false-positive rate against a single contaminated
    sample, vs 0% for CENTROID at zero false-negative cost either way -- MAX
    only needs ONE bad sample to misfire; CENTROID dilutes it to 1/N weight.
    Simulation: not shipped in this repo; see the 2026-08-26 design proposal
    in the multi-sample VoiceprintDB task thread. Caveat: the calibration is
    synthetic (real enrolled voiceprints were purged before this landed) --
    re-checking against real re-enrolled samples is a follow-up, not done here.
    Cosine similarity is scale-invariant in both arguments, so this doesn't
    need to be re-normalized to unit length before comparison.
    """
    if not embeddings:
        return []
    dim = len(embeddings[0])
    return [sum(sample[i] for sample in embeddings) / len(embeddings) for i in range(dim)]


def match_speaker(
    embedding: list[float],
    db: VoiceprintDB,
    threshold: float = DEFAULT_MATCH_THRESHOLD,
) -> str | None:
    best_name: str | None = None
    best_score = threshold
    for vp in db.voiceprints:
        score = cosine_similarity(embedding, centroid_embedding(vp.embeddings))
        if score >= best_score:
            best_score = score
            best_name = vp.name
    return best_name


@dataclass(frozen=True)
class VoiceIdentity:
    raw: str
    label: str
    status: str
    name: str | None = None
    score: float | None = None
    candidate: str | None = None

    def to_json(self) -> dict:
        return {
            "label": self.label,
            "status": self.status,
            "name": self.name,
            "score": self.score,
            "candidate": self.candidate,
        }


def best_voiceprint_match(embedding: list[float], db: VoiceprintDB) -> tuple[str | None, float | None]:
    best_name: str | None = None
    best_score: float | None = None
    if not embedding:
        return None, None
    for vp in db.voiceprints:
        if not vp.embeddings:
            continue
        score = cosine_similarity(embedding, centroid_embedding(vp.embeddings))
        if best_score is None or score > best_score:
            best_score = score
            best_name = vp.name
    return best_name, best_score


def resolve_clusters(
    cluster_embeddings: dict[str, list[float]],
    db: VoiceprintDB,
    first_speech_time: dict[str, float],
    *,
    threshold: float = DEFAULT_MATCH_THRESHOLD,
    margin: float = DEFAULT_BORDERLINE_MARGIN,
) -> dict[str, VoiceIdentity]:
    """Decide what each diarized cluster is called, in three bands around `threshold`.

    A score at or above threshold + margin names the cluster after the enrolled voice.
    A score within the margin is borderline: the cluster stays an unnamed voice and the
    enrolled name is kept only as a candidate, because a wrong name is worse than none.
    Below that the cluster is unknown. Unnamed voices are numbered "Voix 1..N" in order of
    first speech, so the label never depends on dict order or on how many clusters matched.
    """
    raws = set(cluster_embeddings) | set(first_speech_time)
    matched: dict[str, VoiceIdentity] = {}
    unresolved: dict[str, tuple[str, float | None, str | None]] = {}
    for raw in raws:
        name, score = best_voiceprint_match(cluster_embeddings.get(raw) or [], db)
        if name is not None and score is not None and score >= threshold + margin:
            matched[raw] = VoiceIdentity(raw=raw, label=name, status=STATUS_ENROLLED, name=name, score=score)
        elif name is not None and score is not None and score >= threshold - margin:
            unresolved[raw] = (STATUS_BORDERLINE, score, name)
        else:
            unresolved[raw] = (STATUS_UNKNOWN, score, None)

    order = sorted(unresolved, key=lambda raw: (raw not in first_speech_time, first_speech_time.get(raw, 0.0), raw))
    identities = dict(matched)
    for index, raw in enumerate(order, start=1):
        status, score, candidate = unresolved[raw]
        identities[raw] = VoiceIdentity(
            raw=raw, label=f"{UNNAMED_VOICE_PREFIX} {index}", status=status, score=score, candidate=candidate
        )
    return identities
