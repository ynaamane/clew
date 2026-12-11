#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REQUIREMENTS="$REPO_ROOT/src/clew/transcription/qwen_mlx_requirements.txt"
REPOS=("mlx-community/Qwen3-ASR-1.7B-8bit" "mlx-community/Qwen3-ASR-0.6B-8bit")

CHECK_ONLY=0
if [[ "${1:-}" == "--check" ]]; then
  CHECK_ONLY=1
  shift
fi
VENV_ARG="${1:-}"
VENV="${VENV_ARG:-$HOME/clew-qwen/.venv}"
PYTHON="$VENV/bin/python"

if ! command -v uv >/dev/null 2>&1; then
  echo "uv is required to create or check the Qwen MLX environment" >&2
  exit 1
fi

if [[ $CHECK_ONLY -eq 0 ]]; then
  uv venv --allow-existing --python 3.12 "$VENV"
  uv pip sync --python "$PYTHON" "$REQUIREMENTS"
elif [[ ! -x "$PYTHON" ]]; then
  echo "    no Qwen MLX environment at $VENV. Run: bash scripts/setup-qwen-mlx.sh" >&2
  exit 1
fi

normalize() { tr '[:upper:]_' '[:lower:]-' | sort; }
if ! diff <(grep -v '^\s*$' "$REQUIREMENTS" | normalize) <(uv pip freeze --python "$PYTHON" | normalize) >&2; then
  echo "    $VENV differs from qwen_mlx_requirements.txt. Run: bash scripts/setup-qwen-mlx.sh" >&2
  exit 1
fi
uv pip check --python "$PYTHON" >&2

loaded=0
for repo in "${REPOS[@]}"; do
  if HF_HUB_OFFLINE=1 HF_HUB_DISABLE_TELEMETRY=1 "$PYTHON" -I -c \
    "import sys; from mlx_audio.stt.utils import load_model; load_model(sys.argv[1])" "$repo" >/dev/null 2>&1; then
    echo "    weights ready: $repo"
    loaded=$((loaded + 1))
  else
    echo "    weights NOT loadable offline: $repo (download them once from Hugging Face)" >&2
  fi
done
if [[ $loaded -eq 0 ]]; then
  echo "    no Qwen weights load offline; local transcription will fail" >&2
  exit 1
fi
echo "Qwen MLX environment ready: $VENV"
