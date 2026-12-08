#!/usr/bin/env bash
# Self-contained pipeline hook for the standalone 'adr' skill.
# Handles ADR repository discovery (inventory) and Gate 1 adr-draft checks (verify-handoff).
set -euo pipefail

extract_meta_field() {
  local file="$1"
  local key="$2"
  local lower_key
  lower_key="$(printf "%s" "$key" | tr '[:upper:]' '[:lower:]')"
  awk -v k="$lower_key" '
    BEGIN { in_fm = 0 }
    NR == 1 && $0 == "---" { in_fm = 1; next }
    in_fm == 1 && $0 == "---" { in_fm = 0; next }
    {
      line = $0
      gsub(/^[[:space:]]*[-*]?[[:space:]]*\*\*/, "", line)
      gsub(/\*\*/, "", line)
      idx = index(line, ":")
      if (idx > 0) {
        lhs = tolower(substr(line, 1, idx - 1))
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", lhs)
        if (lhs == k) {
          rhs = substr(line, idx + 1)
          gsub(/<!--.*-->/, "", rhs)
          gsub(/^[[:space:]`"]+|[[:space:]`"]+$/, "", rhs)
          print rhs
          exit
        }
      }
    }
  ' "$file"
}

cmd="${1:-}"
shift || true

case "$cmd" in
  inventory)
    main_root="${1:?Usage: pipeline-hook.sh inventory <main_root>}"
    adrs=""
    if git -C "$main_root" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      adrs="$(git -C "$main_root" ls-files | grep -E '(^|/)(docs/)?(adr|architecture/decisions)/.*\.md$' | head -n 20 || true)"
    else
      adrs="$(find "$main_root" -maxdepth 4 \
        \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".pipeline" -o -name ".worktrees" \) -prune \
        -o -type f -name "*.md" -print 2>/dev/null | sed "s|^${main_root}/||" | grep -E '(^|/)(docs/)?(adr|architecture/decisions)/.*\.md$' | sort | head -n 20 || true)"
    fi
    if [[ -n "$adrs" ]]; then
      echo "- Existing ADRs (via adr):"
      while IFS= read -r apath; do
        [[ -n "$apath" ]] || continue
        echo "  - ${apath}"
      done <<< "$adrs"
    fi
    ;;

  verify-handoff)
    stage="${1:?Usage: pipeline-hook.sh verify-handoff <stage> <pipeline_dir> <main_root>}"
    pdir="${2:?Missing pipeline_dir}"
    if [[ "$stage" == "spec" && -s "${pdir}/spec.md" ]]; then
      adr_req="$(extract_meta_field "${pdir}/spec.md" "ADR_REQUIRED" | tr '[:upper:]' '[:lower:]')"
      if [[ "$adr_req" == "true" && ! -s "${pdir}/adr-draft.md" ]]; then
        echo "[HALT] ADR_REQUIRED is true but ${pdir}/adr-draft.md is missing" >&2
        exit 1
      fi
    fi
    ;;

  *)
    echo "Usage: pipeline-hook.sh <inventory|verify-handoff> ..." >&2
    exit 1
    ;;
esac
