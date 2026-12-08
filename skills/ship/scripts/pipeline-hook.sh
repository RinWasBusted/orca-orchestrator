#!/usr/bin/env bash
# Self-contained pipeline hook & PR-provider helper for the standalone 'ship' skill.
set -euo pipefail

CONFIG_FILE="${ORCHESTRATION_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/orchestration/config.json}"

read_pr_provider_config() {
  [[ -f "$CONFIG_FILE" ]] || return 0
  if command -v node >/dev/null 2>&1; then
    node -e '
      const fs = require("fs");
      try {
        const cfg = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
        const p = cfg && cfg.git && cfg.git.pr_provider;
        if (typeof p === "string" && p.trim() !== "") process.stdout.write(p.trim());
      } catch {}
    ' "$CONFIG_FILE" 2>/dev/null || true
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8") as f:
        cfg = json.load(f)
    p = (cfg.get("git") or {}).get("pr_provider", "")
    if isinstance(p, str) and p.strip():
        sys.stdout.write(p.strip())
except Exception:
    pass
' "$CONFIG_FILE" 2>/dev/null || true
  fi
}

detect_pr_provider() {
  local repo_root="${1:-.}"
  local configured
  configured="$(read_pr_provider_config)"
  if [[ -n "$configured" && "$configured" != "auto" ]]; then
    printf "%s" "$configured"
    return 0
  fi
  local remote_url
  remote_url="$(git -C "$repo_root" remote get-url origin 2>/dev/null || true)"
  case "$remote_url" in
    *github.com*) printf "github" ;;
    *gitlab*) printf "gitlab" ;;
    *bitbucket*) printf "bitbucket" ;;
    *) printf "none" ;;
  esac
}

cmd="${1:-}"
shift || true

case "$cmd" in
  detect-provider)
    repo_root="${1:-$(pwd)}"
    printf "%s\n" "$(detect_pr_provider "$repo_root")"
    ;;

  inventory)
    main_root="${1:?Usage: pipeline-hook.sh inventory <main_root>}"
    if git -C "$main_root" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      echo "- PR_PROVIDER: $(detect_pr_provider "$main_root")"
    fi
    ;;

  verify-handoff)
    exit 0
    ;;

  *)
    echo "Usage: pipeline-hook.sh <detect-provider|inventory|verify-handoff> ..." >&2
    exit 1
    ;;
esac
