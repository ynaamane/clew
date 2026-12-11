"""Where the diarization/voice-embedding model lives on disk, and whether voice recognition can run."""

from __future__ import annotations

import os
from collections.abc import Mapping
from pathlib import Path

from clew.config import DiarizationConfig

DIARIZATION_REPO = "pyannote/speaker-diarization-community-1"
_REQUIRED_SUBFOLDERS = ("segmentation", "embedding")

STATUS_OFF = "off"
STATUS_NO_TOKEN = "no_token"
STATUS_MODEL_MISSING = "model_missing"
STATUS_READY = "ready"


def hub_cache_dir(environ: Mapping[str, str] | None = None) -> Path:
    env = os.environ if environ is None else environ
    if env.get("HF_HUB_CACHE"):
        return Path(env["HF_HUB_CACHE"]).expanduser()
    if env.get("HF_HOME"):
        return Path(env["HF_HOME"]).expanduser() / "hub"
    return Path("~/.cache/huggingface/hub").expanduser()


def _is_usable(snapshot: Path) -> bool:
    return (snapshot / "config.yaml").is_file() and all((snapshot / name).is_dir() for name in _REQUIRED_SUBFOLDERS)


def diarization_snapshot_dir(cache_dir: Path | None = None) -> Path | None:
    model_dir = (
        cache_dir if cache_dir is not None else hub_cache_dir()
    ) / f"models--{DIARIZATION_REPO.replace('/', '--')}"
    snapshots = model_dir / "snapshots"
    if not snapshots.is_dir():
        return None

    candidates = sorted((p for p in snapshots.iterdir() if p.is_dir()), key=lambda p: p.stat().st_mtime, reverse=True)
    main_ref = model_dir / "refs" / "main"
    if main_ref.is_file():
        pinned = snapshots / main_ref.read_text().strip()
        if pinned in candidates:
            candidates.remove(pinned)
            candidates.insert(0, pinned)

    return next((snapshot for snapshot in candidates if _is_usable(snapshot)), None)


def voice_recognition_status(diarization: DiarizationConfig, cache_dir: Path | None = None) -> str:
    if not diarization.enabled:
        return STATUS_OFF
    if not diarization.hf_token:
        return STATUS_NO_TOKEN
    if diarization_snapshot_dir(cache_dir) is None:
        return STATUS_MODEL_MISSING
    return STATUS_READY
