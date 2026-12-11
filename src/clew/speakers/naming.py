"""Rules for the names a voice may be enrolled under."""

from __future__ import annotations

import re

_RESERVED_LABELS = frozenset({"owner", "moi", "inconnu", "unknown"})
_UNNAMED_VOICE_RE = re.compile(r"voix\s+\d+", re.IGNORECASE)
UNRESOLVED_VOICE_LABEL_RE = re.compile(r"SPEAKER_\d+|Voix \d+")


def clean_voice_name(name: str) -> str:
    return " ".join(name.split())


def reserved_name_error(name: str) -> str | None:
    cleaned = clean_voice_name(name)
    if cleaned.lower() in _RESERVED_LABELS or _UNNAMED_VOICE_RE.fullmatch(cleaned):
        return f"'{cleaned}' is a reserved label, not a person's name; choose the person's actual name."
    return None
