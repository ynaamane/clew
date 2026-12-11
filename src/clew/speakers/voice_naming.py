"""Rewrite one voice label in a saved transcript and in the meeting's voice identities."""

from __future__ import annotations

import json
import os
import re
import tempfile
from pathlib import Path

from clew.speakers.matching import STATUS_ENROLLED
from clew.speakers.persisted import SPEAKER_EMBEDDINGS_FILENAME, build_payload, raw_cluster_for, read_persisted


def write_atomically(path: Path, text: str) -> None:
    descriptor, temporary = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.", suffix=".tmp")
    try:
        with os.fdopen(descriptor, "w") as handle:
            handle.write(text)
        os.replace(temporary, path)
    except BaseException:
        Path(temporary).unlink(missing_ok=True)
        raise


def rename_label_in_markdown(text: str, label: str, name: str) -> tuple[str, int]:
    header = re.compile(rf"^\*\*{re.escape(label)}\*\*(?P<rest>\s+\[(?:\d{{2}}:){{1,2}}\d{{2}}\]\s*)$", re.MULTILINE)
    return header.subn(lambda match: f"**{name}**{match.group('rest')}", text)


def rename_label_in_json(text: str, label: str, name: str) -> tuple[str, int]:
    data = json.loads(text)
    renamed = 0
    for segment in data.get("segments", []):
        if segment.get("speaker") == label:
            segment["speaker"] = name
            renamed += 1
        for word in segment.get("words") or []:
            if word.get("speaker") == label:
                word["speaker"] = name
    return json.dumps(data, indent=2, ensure_ascii=False), renamed


def rename_label_in_transcript(transcript_path: Path, label: str, name: str) -> int:
    text = transcript_path.read_text()
    if transcript_path.suffix == ".json":
        rewritten, count = rename_label_in_json(text, label, name)
    else:
        rewritten, count = rename_label_in_markdown(text, label, name)
    if count:
        write_atomically(transcript_path, rewritten)
    return count


def record_voice_named(meeting_dir: Path, label: str, name: str) -> None:
    persisted = read_persisted(meeting_dir)
    raw = raw_cluster_for(persisted, label)
    if persisted is None or raw is None:
        return
    identities = dict(persisted.identities)
    identities[raw] = {"label": name, "status": STATUS_ENROLLED, "name": name, "score": None, "candidate": None}
    payload = build_payload(persisted.clusters, {})
    payload["identities"] = identities
    payload["assignments"] = {
        r: i["name"] for r, i in identities.items() if i.get("status") == STATUS_ENROLLED and i.get("name")
    }
    write_atomically(meeting_dir / SPEAKER_EMBEDDINGS_FILENAME, json.dumps(payload))
