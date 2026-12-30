#!/usr/bin/env bash
# Cross-platform installer for orca-orchestrator across agent harnesses.
# Supports universal (.agents/skills), Claude Code, Codex CLI, Antigravity, and Cursor,
# installing the modular orchestration core plus standalone sibling skills.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKILLS_SRC="${REPO_ROOT}/skills"

TARGET="auto"
PACKS="all"
LOCAL_MODE=0
SYMLINK_MODE=0
ORCHESTRATION_ONLY=0
DRY_RUN=0

usage() {
  cat <<EOF
Usage: ./scripts/install.sh [options]

Options:
  --target <list>        Comma-separated targets: auto, universal, claude, codex, antigravity, cursor, opencode, all
                         (default: auto - installs to universal ~/.agents/skills plus detected agents)
  --packs <list>         Comma-separated modular packs: all, core, engineering, ui (default: all)
                           core:        orchestration, meta-orchestration, setup
                           engineering: adr, ship, pr-review
                           ui:          ui-verify, rn-testing
  --local                Install into the current working directory instead of \$HOME
  --symlink              Symlink skill folders instead of copying (great for git pull updates)
  --orchestration-only   Install only the core 'orchestration' skill (skip setup and all sibling packs)
  --dry-run              Show what would be installed without writing files
  -h, --help             Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      TARGET="${2:?Missing argument for --target}"
      shift 2
      ;;
    --target=*)
      TARGET="${1#--target=}"
      shift
      ;;
    --packs)
      PACKS="${2:?Missing argument for --packs}"
      shift 2
      ;;
    --packs=*)
      PACKS="${1#--packs=}"
      shift
      ;;
    --local)
      LOCAL_MODE=1
      shift
      ;;
    --symlink)
      SYMLINK_MODE=1
      shift
      ;;
    --orchestration-only)
      ORCHESTRATION_ONLY=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

BASE_DEST="$HOME"
(( LOCAL_MODE == 1 )) && BASE_DEST="$PWD"

resolve_dest_dirs() {
  local -a dirs=()
  local -a tokens=()

  if [[ "$TARGET" == "all" ]]; then
    tokens=(universal claude codex antigravity cursor opencode)
  elif [[ "$TARGET" == "auto" ]]; then
    tokens=(universal)
    [[ -d "${BASE_DEST}/.claude" ]] && tokens+=(claude)
    [[ -d "${BASE_DEST}/.codex" ]] && tokens+=(codex)
    [[ -d "${BASE_DEST}/.gemini/config" ]] && tokens+=(antigravity)
    [[ -d "${BASE_DEST}/.cursor" ]] && tokens+=(cursor)
    [[ -d "${BASE_DEST}/.config/opencode" || -d "${BASE_DEST}/.opencode" ]] && tokens+=(opencode)
  else
    IFS=',' read -ra tokens <<< "$TARGET"
  fi

  local tok dest seen
  for tok in "${tokens[@]}"; do
    case "$tok" in
      universal|agents) dest="${BASE_DEST}/.agents/skills" ;;
      claude)           dest="${BASE_DEST}/.claude/skills" ;;
      codex)            dest="${BASE_DEST}/.codex/skills" ;;
      antigravity)
        if (( LOCAL_MODE == 1 )); then
          dest="${BASE_DEST}/.agent/skills"
        else
          dest="${BASE_DEST}/.gemini/config/skills"
        fi
        ;;
      cursor)           dest="${BASE_DEST}/.cursor/skills" ;;
      opencode)
        if (( LOCAL_MODE == 1 )); then
          dest="${BASE_DEST}/.opencode/skills"
        else
          dest="${BASE_DEST}/.config/opencode/skills"
        fi
        ;;
      *)
        echo "[ERROR] Unsupported target: '${tok}'" >&2
        exit 1
        ;;
    esac
    seen=0
    for existing in "${dirs[@]:-}"; do
      [[ "$existing" == "$dest" ]] && { seen=1; break; }
    done
    (( seen == 0 )) && dirs+=("$dest")
  done

  (( ${#dirs[@]} > 0 )) && printf "%s\n" "${dirs[@]}"
}

install_skill() {
  local src="$1"
  local dest_parent="$2"
  local name
  name="$(basename "$src")"
  local target="${dest_parent}/${name}"

  if (( DRY_RUN == 1 )); then
    if (( SYMLINK_MODE == 1 )); then
      echo "[DRY-RUN] symlink ${target} -> ${src}"
    else
      echo "[DRY-RUN] copy ${src} -> ${target}"
    fi
    return 0
  fi

  mkdir -p "$dest_parent"
  if [[ -L "$target" ]]; then
    rm -f "$target"
  elif [[ -d "$target" ]]; then
    rm -rf "$target"
  fi

  if (( SYMLINK_MODE == 1 )); then
    ln -sfn "$src" "$target"
    echo "[LINKED] ${target} -> ${src}"
  else
    cp -Rp "$src" "$target"
    chmod +x "${target}/scripts/"*.sh 2>/dev/null || true
    echo "[INSTALLED] ${target}"
  fi
}

resolve_pack_skills() {
  if (( ORCHESTRATION_ONLY == 1 )); then
    printf "%s\n" "orchestration"
    return 0
  fi

  local -a requested=()
  if [[ "$PACKS" == "all" ]]; then
    requested=(core engineering ui)
  else
    IFS=',' read -ra requested <<< "$PACKS"
  fi

  local -a resolved=()
  local pack skill seen existing
  for pack in "${requested[@]}"; do
    [[ -n "$pack" ]] || continue
    local -a pack_skills=()
    case "$pack" in
      core)        pack_skills=(orchestration meta-orchestration setup) ;;
      engineering) pack_skills=(adr ship pr-review) ;;
      ui)          pack_skills=(ui-verify rn-testing) ;;
      *)
        echo "[ERROR] Unsupported pack: '${pack}' (valid: all, core, engineering, ui)" >&2
        exit 1
        ;;
    esac
    for skill in "${pack_skills[@]}"; do
      seen=0
      for existing in "${resolved[@]:-}"; do
        [[ "$existing" == "$skill" ]] && { seen=1; break; }
      done
      (( seen == 0 )) && resolved+=("$skill")
    done
  done

  if (( ${#resolved[@]} == 0 )); then
    echo "[ERROR] No skills resolved from --packs '${PACKS}'" >&2
    exit 1
  fi

  printf "%s\n" "${resolved[@]}"
}

SKILLS_TO_INSTALL=()
PACK_SKILLS_RAW="$(resolve_pack_skills)"
while IFS= read -r skill_name; do
  [[ -n "$skill_name" ]] && SKILLS_TO_INSTALL+=("$skill_name")
done <<< "$PACK_SKILLS_RAW"

DEST_DIRS_RAW="$(resolve_dest_dirs)"
while IFS= read -r dest_dir; do
  [[ -n "$dest_dir" ]] || continue
  for skill in "${SKILLS_TO_INSTALL[@]}"; do
    install_skill "${SKILLS_SRC}/${skill}" "$dest_dir"
  done
done <<< "$DEST_DIRS_RAW"

if (( DRY_RUN == 0 )); then
  echo ""
  echo "Done. Next steps:"
  echo "  1. Run the standalone /setup skill in your AI harness to generate ~/.config/orchestration/config.json"
  echo "  2. Verify health anytime with: ${SKILLS_SRC}/orchestration/scripts/pipeline-helper.sh doctor"
fi
