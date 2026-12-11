#!/usr/bin/env bash
set -euo pipefail

PROCESS_PATTERN="${LIVE_WORK_PROCESS_PATTERN:-[/ ]clew (resume|reprocess|transcribe|summarize|name-voice) }"

library_dirs=("$@")
if [ "${#library_dirs[@]}" -eq 0 ]; then
  library_dirs=("${CLEW_OUTPUT_DIR:-$HOME/clew}")
  config="${CLEW_CONFIG_FILE:-$HOME/.config/clew/config.toml}"
  if [ -f "$config" ]; then
    configured="$(awk '
      /^\[output\]/ { in_output = 1; next }
      /^\[/ { in_output = 0 }
      in_output && /^[[:space:]]*dir[[:space:]]*=/ {
        value = $0
        sub(/^[^=]*=[[:space:]]*"/, "", value)
        sub(/".*$/, "", value)
        print value
        exit
      }' "$config")"
    if [ -n "$configured" ]; then
      library_dirs=("${configured/#\~/$HOME}")
    fi
  fi
fi

for dir in "${library_dirs[@]}"; do
  [ -d "$dir" ] || continue
  live_capture="$(find "$dir" -maxdepth 2 -name '*.tmp.wav' -print -quit 2>/dev/null || true)"
  if [ -n "$live_capture" ]; then
    echo "Refusing: a recording is in progress ($live_capture)." >&2
    echo "Stop the recording first, or set FORCE_QUIT=1 to quit the app anyway." >&2
    exit 1
  fi
done

if pgrep -f "$PROCESS_PATTERN" >/dev/null 2>&1; then
  echo "Refusing: a clew transcription is running." >&2
  echo "Wait for it to finish, or set FORCE_QUIT=1 to quit the app anyway." >&2
  exit 1
fi
