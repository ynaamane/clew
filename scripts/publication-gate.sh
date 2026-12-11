#!/usr/bin/env bash
set -uo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
PATTERNS_FILE="${CLEW_GATE_PATTERNS:-$ROOT/private/publication-gate-patterns.txt}"
LIBRARY_DIR="${CLEW_GATE_LIBRARY:-$HOME/clew}"
ATTRIBUTION_FILES="${CLEW_GATE_ATTRIBUTION:-LICENSE.md pyproject.toml}"
GENERIC_HOME_NAMES='someone|testuser|user|you|example|name|me|USERNAME|runner'
GENERIC_SPEAKERS='Owner|Moi|Inconnu|Utilisateur|Unknown|Speaker|Intervenant|Voix|SPEAKER_[0-9]+'
SEARCH=/usr/bin/grep

if ! cd "$ROOT" 2>/dev/null || ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  printf 'publication gate: %s is not a git working tree\n' "$ROOT" >&2
  exit 2
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

git ls-files -co --exclude-standard -z | while IFS= read -r -d '' path; do
  [ -f "$path" ] && printf '%s\0' "$path"
done > "$WORK/files0"

: > "$WORK/hits"

scan_files() {
  xargs -0 "$SEARCH" -InH "$@" < "$WORK/files0" 2>/dev/null
}

record_hits() {
  local category="$1"
  cut -d: -f1,2 | sort -u | sed "s|\$| ($category)|" >> "$WORK/hits"
}

login_names() {
  if [ -n "${CLEW_GATE_LOGIN+x}" ]; then
    printf '%s\n' $CLEW_GATE_LOGIN
    return
  fi
  basename "$HOME"
  id -un | sed 's/@.*//'
}

login_names | awk 'length($0) >= 3' | sort -u > "$WORK/logins"
if [ -s "$WORK/logins" ]; then
  scan_files -iwF -f "$WORK/logins" | record_hits "login name"
fi

scan_files -oE '/Users/[A-Za-z0-9._-]+' \
  | awk -F: -v generic="^(${GENERIC_HOME_NAMES})$" '{ name = $3; sub("^/Users/", "", name); if (name !~ generic) print $1 ":" $2 }' \
  | record_hits "personal home path"

scan_files -E '(hf|ghp|gho|ghs)_[A-Za-z0-9]{20,}|sk-[A-Za-z0-9_-]{20,}|xox[bap]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16}|BEGIN [A-Z ]*PRIVATE KEY|Bearer [A-Za-z0-9._-]{30,}' \
  | record_hits "secret"

if [ -f "$PATTERNS_FILE" ]; then
  PATTERNS_STATE="checked"
  "$SEARCH" -vE '^[[:space:]]*(#|$)' "$PATTERNS_FILE" > "$WORK/patterns" || true
  if [ -s "$WORK/patterns" ]; then
    scan_files -iE -f "$WORK/patterns" | record_hits "private pattern"
  fi
else
  PATTERNS_STATE="not checked: no patterns file at ${PATTERNS_FILE#"$ROOT"/}, employer terms"
fi

if [ -d "$LIBRARY_DIR" ]; then
  LIBRARY_STATE="checked"
  {
    for transcript in "$LIBRARY_DIR"/*/transcript.md; do
      [ -f "$transcript" ] && sed -nE 's/^\*\*([^*:]+)\*\* \[[0-9:]+\].*$/\1/p' "$transcript"
    done
    for labels in "$LIBRARY_DIR"/*/speaker_labels.json; do
      [ -f "$labels" ] || continue
      "$SEARCH" -oE '"name": *"[^"]+"' "$labels" | sed -E 's/^"name": *"//; s/"$//'
      sed -nE 's/.*"participants": *\[ *("[^]]*)\].*/\1/p' "$labels" | "$SEARCH" -oE '"[^"]+"' | tr -d '"'
    done
  } | sed -E 's/^[[:space:]]+|[[:space:]]+$//g' \
    | "$SEARCH" -vE "^(${GENERIC_SPEAKERS})( |\$)" | awk 'length($0) >= 3' | sort -u > "$WORK/speaker-names"
  if [ -s "$WORK/speaker-names" ]; then
    : > "$WORK/files0.names"
    while IFS= read -r -d '' path; do
      skip=0
      for allowed in $ATTRIBUTION_FILES; do
        [ "$path" = "$allowed" ] && skip=1
      done
      [ "$skip" = 0 ] && printf '%s\0' "$path" >> "$WORK/files0.names"
    done < "$WORK/files0"
    xargs -0 "$SEARCH" -InHwF -f "$WORK/speaker-names" < "$WORK/files0.names" 2>/dev/null | record_hits "speaker name from your library"
  fi
else
  LIBRARY_STATE="not checked: no meeting library found, speaker names"
fi

printf 'publication gate over %s files\n' "$(tr -cd '\0' < "$WORK/files0" | wc -c | tr -d ' ')"
[ "$PATTERNS_STATE" = "checked" ] || printf '  %s\n' "$PATTERNS_STATE"
[ "$LIBRARY_STATE" = "checked" ] || printf '  %s\n' "$LIBRARY_STATE"

if [ -s "$WORK/hits" ]; then
  sort -u "$WORK/hits"
  printf 'publication gate: %s finding(s); the matched text is not printed on purpose\n' "$(sort -u "$WORK/hits" | wc -l | tr -d ' ')"
  exit 1
fi

printf 'publication gate: clean\n'
exit 0
