#!/usr/bin/env bash
# Self-contained pipeline hook for the standalone 'rn-testing' skill.
# Detects React Native / Expo manifests during inventory and enforces screenshots at tester-p2.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_MD="$(cd "${SCRIPT_DIR}/.." && pwd)/SKILL.md"
CONFIG_FILE="${ORCHESTRATION_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/orchestration/config.json}"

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

read_repo_screenshots_override() {
  local main_root="$1"
  [[ -f "$CONFIG_FILE" ]] || return 0
  if command -v node >/dev/null 2>&1; then
    node -e '
      const fs = require("fs");
      try {
        const cfg = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
        const ov = cfg && cfg.repo_overrides && cfg.repo_overrides[process.argv[2]];
        if (ov && ov.screenshots_required !== undefined && ov.screenshots_required !== null) {
          process.stdout.write(typeof ov.screenshots_required === "boolean" ? (ov.screenshots_required ? "true" : "false") : String(ov.screenshots_required));
        }
      } catch {}
    ' "$CONFIG_FILE" "$main_root" 2>/dev/null || true
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8") as f:
        cfg = json.load(f)
    ov = (cfg.get("repo_overrides") or {}).get(sys.argv[2]) or {}
    if "screenshots_required" in ov and ov["screenshots_required"] is not None:
        v = ov["screenshots_required"]
        sys.stdout.write(("true" if v else "false") if isinstance(v, bool) else str(v))
except Exception:
    pass
' "$CONFIG_FILE" "$main_root" 2>/dev/null || true
  fi
}

cmd="${1:-}"
shift || true

case "$cmd" in
  inventory)
    main_root="${1:?Usage: pipeline-hook.sh inventory <main_root>}"
    while IFS= read -r pkg; do
      [[ -n "$pkg" ]] || continue
      if grep -qE '"(react-native|expo)"' "$pkg" 2>/dev/null; then
        rel_m="${pkg#"${main_root}"/}"
        echo "- ${rel_m}: React Native / Expo -> Attach capability ui_mobile: ${SKILL_MD}"
      fi
    done < <(find "$main_root" -maxdepth 3 \
      \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".pipeline" -o -name ".worktrees" -o -name "dist" -o -name "build" -o -name "out" -o -name "target" \) -prune \
      -o -type f -name "package.json" -print 2>/dev/null | sort)
    ;;

  verify-handoff)
    stage="${1:?Usage: pipeline-hook.sh verify-handoff <stage> <pipeline_dir> <main_root>}"
    pdir="${2:?Missing pipeline_dir}"
    main_root="${3:-}"
    [[ -s "${pdir}/spec.md" ]] || exit 0

    if [[ "$stage" == "tester-p2" ]]; then
      ui_imp="$(extract_meta_field "${pdir}/spec.md" "UI_IMPACT" | tr '[:upper:]' '[:lower:]')"
      shots_req="$(extract_meta_field "${pdir}/spec.md" "SCREENSHOTS_REQUIRED" | tr '[:upper:]' '[:lower:]')"
      if [[ -n "$main_root" ]]; then
        repo_shots="$(read_repo_screenshots_override "$main_root")"
        [[ -n "$repo_shots" ]] && shots_req="$(printf "%s" "$repo_shots" | tr '[:upper:]' '[:lower:]')"
      fi
      if [[ "$ui_imp" == "true" && "$shots_req" != "false" ]]; then
        png_count=0
        if [[ -d "${pdir}/screenshots" ]]; then
          png_count="$(find "${pdir}/screenshots" -maxdepth 1 -name '*.png' 2>/dev/null | wc -l | tr -d '[:space:]')"
        fi
        if (( png_count == 0 )); then
          echo "[HALT] UI_IMPACT is true (and SCREENSHOTS_REQUIRED != false) but no .png screenshots found in ${pdir}/screenshots/" >&2
          exit 1
        fi
      fi
    fi
    ;;

  *)
    echo "Usage: pipeline-hook.sh <inventory|verify-handoff> ..." >&2
    exit 1
    ;;
esac
