#!/usr/bin/env bash
# Maintainer dev helper (inspired by mattpocock/skills/scripts/link-skills.sh).
# Symlinks all skills in ./skills/* into local agent harness directories so `git pull` updates everything live.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
DRY_RUN=0
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=1

DESTS=(
  "${HOME}/.agents/skills"
  "${HOME}/.claude/skills"
  "${HOME}/.codex/skills"
  "${HOME}/.gemini/config/skills"
  "${HOME}/.cursor/skills"
)

names=()
srcs=()
while IFS= read -r -d '' skill_md; do
  src="$(dirname "$skill_md")"
  names+=("$(basename "$src")")
  srcs+=("$src")
done < <(find "${REPO}/skills" -name "SKILL.md" -not -path '*/node_modules/*' -print0 | sort -z)

for DEST in "${DESTS[@]}"; do
  if [[ -L "$DEST" ]]; then
    resolved="$(readlink -f "$DEST" 2>/dev/null || true)"
    case "$resolved" in
      "$REPO"|"$REPO"/*)
        echo "error: $DEST is a symlink into this repo ($resolved)." >&2
        echo "Remove it (rm \"$DEST\") and re-run; the script recreates it as a real dir." >&2
        exit 1
        ;;
    esac
  fi

  (( DRY_RUN == 0 )) && mkdir -p "$DEST"

  for i in "${!names[@]}"; do
    name="${names[$i]}"
    src="${srcs[$i]}"
    target="${DEST}/${name}"

    if (( DRY_RUN == 1 )); then
      echo "[DRY-RUN] link ${target} -> ${src}"
      continue
    fi

    if [[ -e "$target" && ! -L "$target" ]]; then
      rm -rf "$target"
    fi
    ln -sfn "$src" "$target"
    echo "linked ${name} -> ${src} (${DEST})"
  done
done
