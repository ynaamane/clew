"""The per-meeting speaker_embeddings.json: cluster vectors plus what each cluster was called."""

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path

from clew.speakers.matching import STATUS_ENROLLED, STATUS_UNKNOWN, VoiceIdentity

SPEAKER_EMBEDDINGS_FILENAME = "speaker_embeddings.json"
SCHEMA_VERSION = 2


@dataclass(frozen=True)
class PersistedVoices:
    clusters: dict[str, list[float]]
    identities: dict[str, dict]


def build_payload(cluster_embeddings: dict[str, list[float]], identities: dict[str, VoiceIdentity]) -> dict:
    return {
        "version": SCHEMA_VERSION,
        "clusters": cluster_embeddings,
        "assignments": {raw: i.name for raw, i in identities.items() if i.status == STATUS_ENROLLED and i.name},
        "identities": {raw: identity.to_json() for raw, identity in identities.items()},
    }


def _synthesised_identities(clusters: dict, assignments: dict) -> dict[str, dict]:
    identities: dict[str, dict] = {}
    for raw in clusters:
        name = assignments.get(raw)
        identities[raw] = {
            "label": name or raw,
            "status": STATUS_ENROLLED if name else STATUS_UNKNOWN,
            "name": name,
            "score": None,
            "candidate": None,
        }
    return identities


def read_persisted(meeting_dir: Path) -> PersistedVoices | None:
    path = meeting_dir / SPEAKER_EMBEDDINGS_FILENAME
    try:
        data = json.loads(path.read_text())
    except (OSError, ValueError):
        return None
    if not isinstance(data, dict):
        return None
    clusters = data.get("clusters") or {}
    identities = data.get("identities")
    if not isinstance(identities, dict):
        identities = _synthesised_identities(clusters, data.get("assignments") or {})
    return PersistedVoices(clusters=clusters, identities=identities)


def raw_cluster_for(persisted: PersistedVoices | None, label: str) -> str | None:
    if persisted is None:
        return None
    if label in persisted.clusters:
        return label
    for raw in sorted(persisted.identities):
        if persisted.identities[raw].get("label") == label and raw in persisted.clusters:
            return raw
    return None


def embeddings_by_label(meeting_dir: Path) -> dict[str, list[float]]:
    persisted = read_persisted(meeting_dir)
    if persisted is None:
        return {}
    by_label: dict[str, list[float]] = {}
    for raw in sorted(persisted.clusters):
        label = persisted.identities.get(raw, {}).get("label", raw)
        by_label.setdefault(label, persisted.clusters[raw])
    return by_label
