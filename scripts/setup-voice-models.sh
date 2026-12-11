#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PYTHON="$REPO_ROOT/.venv/bin/python"
MODEL_REPO="pyannote/speaker-diarization-community-1"

CHECK_ONLY=0
if [[ "${1:-}" == "--check" ]]; then
  CHECK_ONLY=1
  shift
fi

if [[ ! -x "$PYTHON" ]]; then
  echo "    no clew environment at $REPO_ROOT/.venv. Run: uv sync" >&2
  exit 1
fi

installed() {
  "$PYTHON" -I -c \
    "from clew.speakers.voice_model import diarization_snapshot_dir; import sys; sys.exit(0 if diarization_snapshot_dir() else 1)"
}

if installed; then
  echo "Voice recognition model ready: $MODEL_REPO"
  exit 0
fi

if [[ $CHECK_ONLY -eq 1 ]]; then
  echo "    voice recognition model $MODEL_REPO is not installed. Run: bash scripts/setup-voice-models.sh" >&2
  exit 1
fi

TOKEN="${HF_TOKEN:-}"
if [[ -z "$TOKEN" ]]; then
  echo "Set HF_TOKEN to a Hugging Face token that accepted the terms of $MODEL_REPO, then run this again." >&2
  exit 1
fi

HF_TOKEN="$TOKEN" "$PYTHON" -I -c \
  "import os, sys; from huggingface_hub import snapshot_download; print(snapshot_download(sys.argv[1], token=os.environ['HF_TOKEN']))" \
  "$MODEL_REPO"

if installed; then
  echo "Voice recognition model ready: $MODEL_REPO"
else
  echo "    the download finished but the model is not usable (missing config or sub-models)." >&2
  exit 1
fi
