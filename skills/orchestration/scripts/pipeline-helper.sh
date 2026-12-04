#!/usr/bin/env bash
# Orca Multi-Agent Orchestrator Pipeline Helper (v3.2)
# Automates dynamic path/CLI resolution, profile loading, worktree isolation bootstrap,
# reuse inventory, handoff verification, anti-tamper checks, scoped checks, and diagnostics.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
CONFIG_DEFAULT="${SKILL_DIR}/config/profiles.env"

resolve_main_root() {
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git worktree list --porcelain | head -n 1 | sed 's/^worktree //'
  else
    pwd
  fi
}

resolve_current_root() {
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git rev-parse --show-toplevel
  else
    pwd
  fi
}

# Detect Orca CLI safely across OSes.
# On Linux, bare /usr/bin/orca can be the GNOME screen reader unless Orca's CLI shim is active.
is_orca_cli_binary() {
  local bin_path="$1"
  [[ -n "$bin_path" ]] || return 1
  if [[ "$(uname -s 2>/dev/null || echo unknown)" != "Linux" ]]; then
    return 0
  fi
  if [[ "$bin_path" == *"orca-cli-shim"* || "$bin_path" == *"orca-ide"* ]]; then
    return 0
  fi
  # GNOME screen reader /usr/bin/orca is a Python script referencing 'orca.orca' or 'speechd'
  if [[ -f "$bin_path" ]] && head -n 20 "$bin_path" 2>/dev/null | grep -qiE "gnome|speechd|orca\.orca|atspi"; then
    return 1
  fi
  return 0
}

resolve_orca_bin() {
  if [[ -n "${ORCA_CLI_COMMAND:-}" ]]; then
    printf "%s" "$ORCA_CLI_COMMAND"
    return 0
  fi
  if command -v orca-ide >/dev/null 2>&1; then
    printf "%s" "orca-ide"
    return 0
  fi
  if command -v orca >/dev/null 2>&1; then
    local orca_path
    orca_path="$(command -v orca)"
    if is_orca_cli_binary "$orca_path"; then
      printf "%s" "orca"
      return 0
    fi
  fi
  if [[ -x "${HOME}/.config/orca/linux-orca-cli-shim/orca" ]]; then
    printf "%s" "${HOME}/.config/orca/linux-orca-cli-shim/orca"
    return 0
  fi
  printf "%s" "orca"
}

# Load layered profiles while preserving explicit ORCA_* shell environment overrides (including empty string overrides).
load_profiles() {
  local main_root="${1:-$(resolve_main_root)}"
  local user_cfg="${ORCA_ORCH_USER_CONFIG:-${XDG_CONFIG_HOME:-${HOME}/.config}/orca-orchestrator/profiles.env}"
  local repo_cfg="${main_root}/.orca-orchestrator.env"
  local explicit_cfg="${ORCA_ORCH_CONFIG:-}"

  # Snapshot explicit environment overrides before sourcing config files
  local has_worker_agent=0 val_worker_agent=""
  local has_worker_args=0 val_worker_args=""
  local has_worker_chain=0 val_worker_chain=""
  local has_coder_agent=0 val_coder_agent=""
  local has_coder_args=0 val_coder_args=""
  local has_coder_chain=0 val_coder_chain=""
  local has_sdd_coder_agent=0 val_sdd_coder_agent=""
  local has_sdd_coder_args=0 val_sdd_coder_args=""
  local has_sdd_coder_chain=0 val_sdd_coder_chain=""
  local has_tester_agent=0 val_tester_agent=""
  local has_tester_args=0 val_tester_args=""
  local has_tester_chain=0 val_tester_chain=""
  local has_tester_red_agent=0 val_tester_red_agent=""
  local has_tester_red_args=0 val_tester_red_args=""
  local has_tester_red_chain=0 val_tester_red_chain=""
  local has_fast_agent=0 val_fast_agent=""
  local has_fast_args=0 val_fast_args=""
  local has_reviewer_agent=0 val_reviewer_agent=""
  local has_reviewer_args=0 val_reviewer_args=""
  local has_reviewer_chain=0 val_reviewer_chain=""
  local has_adr_dir=0 val_adr_dir=""
  local has_boot_deps=0 val_boot_deps=""
  local has_boot_env=0 val_boot_env=""

  [[ -n "${ORCA_WORKER_AGENT+x}" ]] && { has_worker_agent=1; val_worker_agent="$ORCA_WORKER_AGENT"; }
  [[ -n "${ORCA_WORKER_MODEL_ARGS+x}" ]] && { has_worker_args=1; val_worker_args="$ORCA_WORKER_MODEL_ARGS"; }
  [[ -n "${ORCA_WORKER_FALLBACK_CHAIN+x}" ]] && { has_worker_chain=1; val_worker_chain="$ORCA_WORKER_FALLBACK_CHAIN"; }
  [[ -n "${ORCA_CODER_AGENT+x}" ]] && { has_coder_agent=1; val_coder_agent="$ORCA_CODER_AGENT"; }
  [[ -n "${ORCA_CODER_MODEL_ARGS+x}" ]] && { has_coder_args=1; val_coder_args="$ORCA_CODER_MODEL_ARGS"; }
  [[ -n "${ORCA_CODER_FALLBACK_CHAIN+x}" ]] && { has_coder_chain=1; val_coder_chain="$ORCA_CODER_FALLBACK_CHAIN"; }
  [[ -n "${ORCA_SDD_CODER_AGENT+x}" ]] && { has_sdd_coder_agent=1; val_sdd_coder_agent="$ORCA_SDD_CODER_AGENT"; }
  [[ -n "${ORCA_SDD_CODER_MODEL_ARGS+x}" ]] && { has_sdd_coder_args=1; val_sdd_coder_args="$ORCA_SDD_CODER_MODEL_ARGS"; }
  [[ -n "${ORCA_SDD_CODER_FALLBACK_CHAIN+x}" ]] && { has_sdd_coder_chain=1; val_sdd_coder_chain="$ORCA_SDD_CODER_FALLBACK_CHAIN"; }
  [[ -n "${ORCA_TESTER_AGENT+x}" ]] && { has_tester_agent=1; val_tester_agent="$ORCA_TESTER_AGENT"; }
  [[ -n "${ORCA_TESTER_MODEL_ARGS+x}" ]] && { has_tester_args=1; val_tester_args="$ORCA_TESTER_MODEL_ARGS"; }
  [[ -n "${ORCA_TESTER_FALLBACK_CHAIN+x}" ]] && { has_tester_chain=1; val_tester_chain="$ORCA_TESTER_FALLBACK_CHAIN"; }
  [[ -n "${ORCA_TESTER_RED_AGENT+x}" ]] && { has_tester_red_agent=1; val_tester_red_agent="$ORCA_TESTER_RED_AGENT"; }
  [[ -n "${ORCA_TESTER_RED_MODEL_ARGS+x}" ]] && { has_tester_red_args=1; val_tester_red_args="$ORCA_TESTER_RED_MODEL_ARGS"; }
  [[ -n "${ORCA_TESTER_RED_FALLBACK_CHAIN+x}" ]] && { has_tester_red_chain=1; val_tester_red_chain="$ORCA_TESTER_RED_FALLBACK_CHAIN"; }
  [[ -n "${ORCA_FAST_WORKER_AGENT+x}" ]] && { has_fast_agent=1; val_fast_agent="$ORCA_FAST_WORKER_AGENT"; }
  [[ -n "${ORCA_FAST_WORKER_MODEL_ARGS+x}" ]] && { has_fast_args=1; val_fast_args="$ORCA_FAST_WORKER_MODEL_ARGS"; }
  [[ -n "${ORCA_REVIEWER_AGENT+x}" ]] && { has_reviewer_agent=1; val_reviewer_agent="$ORCA_REVIEWER_AGENT"; }
  [[ -n "${ORCA_REVIEWER_MODEL_ARGS+x}" ]] && { has_reviewer_args=1; val_reviewer_args="$ORCA_REVIEWER_MODEL_ARGS"; }
  [[ -n "${ORCA_REVIEWER_FALLBACK_CHAIN+x}" ]] && { has_reviewer_chain=1; val_reviewer_chain="$ORCA_REVIEWER_FALLBACK_CHAIN"; }
  [[ -n "${ORCA_ADR_DIR+x}" ]] && { has_adr_dir=1; val_adr_dir="$ORCA_ADR_DIR"; }
  [[ -n "${ORCA_ORCH_BOOTSTRAP_DEPS+x}" ]] && { has_boot_deps=1; val_boot_deps="$ORCA_ORCH_BOOTSTRAP_DEPS"; }
  [[ -n "${ORCA_ORCH_BOOTSTRAP_ENV+x}" ]] && { has_boot_env=1; val_boot_env="$ORCA_ORCH_BOOTSTRAP_ENV"; }

  ACTIVE_PROFILE_SOURCES=()
  local cfg
  for cfg in "$CONFIG_DEFAULT" "$user_cfg" "$repo_cfg" "$explicit_cfg"; do
    if [[ -n "$cfg" && -f "$cfg" ]]; then
      # shellcheck disable=SC1090
      source "$cfg"
      ACTIVE_PROFILE_SOURCES+=("$cfg")
    fi
  done

  # Re-apply explicit shell overrides (highest precedence)
  (( has_worker_agent == 1 )) && WORKER_AGENT="$val_worker_agent"
  (( has_worker_args == 1 )) && WORKER_MODEL_ARGS="$val_worker_args"
  (( has_worker_chain == 1 )) && WORKER_FALLBACK_CHAIN="$val_worker_chain"
  (( has_coder_agent == 1 )) && CODER_AGENT="$val_coder_agent"
  (( has_coder_args == 1 )) && CODER_MODEL_ARGS="$val_coder_args"
  (( has_coder_chain == 1 )) && CODER_FALLBACK_CHAIN="$val_coder_chain"
  (( has_sdd_coder_agent == 1 )) && SDD_CODER_AGENT="$val_sdd_coder_agent"
  (( has_sdd_coder_args == 1 )) && SDD_CODER_MODEL_ARGS="$val_sdd_coder_args"
  (( has_sdd_coder_chain == 1 )) && SDD_CODER_FALLBACK_CHAIN="$val_sdd_coder_chain"
  (( has_tester_agent == 1 )) && TESTER_AGENT="$val_tester_agent"
  (( has_tester_args == 1 )) && TESTER_MODEL_ARGS="$val_tester_args"
  (( has_tester_chain == 1 )) && TESTER_FALLBACK_CHAIN="$val_tester_chain"
  (( has_tester_red_agent == 1 )) && TESTER_RED_AGENT="$val_tester_red_agent"
  (( has_tester_red_args == 1 )) && TESTER_RED_MODEL_ARGS="$val_tester_red_args"
  (( has_tester_red_chain == 1 )) && TESTER_RED_FALLBACK_CHAIN="$val_tester_red_chain"
  (( has_fast_agent == 1 )) && FAST_WORKER_AGENT="$val_fast_agent"
  (( has_fast_args == 1 )) && FAST_WORKER_MODEL_ARGS="$val_fast_args"
  (( has_reviewer_agent == 1 )) && REVIEWER_AGENT="$val_reviewer_agent"
  (( has_reviewer_args == 1 )) && REVIEWER_MODEL_ARGS="$val_reviewer_args"
  (( has_reviewer_chain == 1 )) && REVIEWER_FALLBACK_CHAIN="$val_reviewer_chain"
  (( has_adr_dir == 1 )) && ADR_DIR="$val_adr_dir"
  (( has_boot_deps == 1 )) && ORCA_ORCH_BOOTSTRAP_DEPS="$val_boot_deps"
  (( has_boot_env == 1 )) && ORCA_ORCH_BOOTSTRAP_ENV="$val_boot_env"

  # Safe fallbacks if config omitted fields
  WORKER_AGENT="${WORKER_AGENT:-antigravity}"
  WORKER_MODEL_ARGS="${WORKER_MODEL_ARGS:-}"
  WORKER_FALLBACK_CHAIN="${WORKER_FALLBACK_CHAIN:-${WORKER_AGENT}:${WORKER_MODEL_ARGS}}"
  CODER_AGENT="${CODER_AGENT:-$WORKER_AGENT}"
  CODER_MODEL_ARGS="${CODER_MODEL_ARGS:-}"
  CODER_FALLBACK_CHAIN="${CODER_FALLBACK_CHAIN:-${CODER_AGENT}:${CODER_MODEL_ARGS}}"
  SDD_CODER_AGENT="${SDD_CODER_AGENT:-codex}"
  SDD_CODER_MODEL_ARGS="${SDD_CODER_MODEL_ARGS:-}"
  SDD_CODER_FALLBACK_CHAIN="${SDD_CODER_FALLBACK_CHAIN:-${SDD_CODER_AGENT}:${SDD_CODER_MODEL_ARGS}}"
  TESTER_AGENT="${TESTER_AGENT:-codex}"
  TESTER_MODEL_ARGS="${TESTER_MODEL_ARGS:-}"
  TESTER_FALLBACK_CHAIN="${TESTER_FALLBACK_CHAIN:-${TESTER_AGENT}:${TESTER_MODEL_ARGS}}"
  if (( has_tester_agent == 1 && has_tester_red_agent == 0 )); then
    TESTER_RED_AGENT="$TESTER_AGENT"
    TESTER_RED_MODEL_ARGS="${TESTER_MODEL_ARGS}"
  else
    TESTER_RED_AGENT="${TESTER_RED_AGENT:-$TESTER_AGENT}"
    TESTER_RED_MODEL_ARGS="${TESTER_RED_MODEL_ARGS:-$TESTER_MODEL_ARGS}"
  fi
  TESTER_RED_FALLBACK_CHAIN="${TESTER_RED_FALLBACK_CHAIN:-${TESTER_RED_AGENT}:${TESTER_RED_MODEL_ARGS}}"
  if (( has_worker_agent == 1 && has_fast_agent == 0 )); then
    FAST_WORKER_AGENT="$WORKER_AGENT"
    FAST_WORKER_MODEL_ARGS="$WORKER_MODEL_ARGS"
  else
    FAST_WORKER_AGENT="${FAST_WORKER_AGENT:-$WORKER_AGENT}"
    FAST_WORKER_MODEL_ARGS="${FAST_WORKER_MODEL_ARGS:-$WORKER_MODEL_ARGS}"
  fi
  REVIEWER_AGENT="${REVIEWER_AGENT:-codex}"
  REVIEWER_MODEL_ARGS="${REVIEWER_MODEL_ARGS:-}"
  REVIEWER_FALLBACK_CHAIN="${REVIEWER_FALLBACK_CHAIN:-${REVIEWER_AGENT}:${REVIEWER_MODEL_ARGS}}"
  ADR_DIR="${ADR_DIR:-docs/adr}"
  ORCA_ORCH_BOOTSTRAP_DEPS="${ORCA_ORCH_BOOTSTRAP_DEPS:-1}"
  ORCA_ORCH_BOOTSTRAP_ENV="${ORCA_ORCH_BOOTSTRAP_ENV:-1}"
}

emit_shell_var() {
  printf "%s=%q\n" "$1" "$2"
}

# Ensure .pipeline, .env*, node_modules, .venv/venv, and local .agents/.agent are excluded in Git's local info/exclude
# so git status --short and git add -A remain 100% clean without dirtying tracked .gitignore files.
ensure_git_excludes() {
  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    return 0
  fi
  local common_dir exclude_file
  common_dir="$(git rev-parse --git-common-dir 2>/dev/null || true)"
  [[ -n "$common_dir" ]] || return 0
  mkdir -p "${common_dir}/info"
  exclude_file="${common_dir}/info/exclude"
  touch "$exclude_file"

  local patterns=(".pipeline/" "node_modules" ".venv" "venv" ".agents/" ".agent/" "skills-lock.json" ".env" ".env.*" "!.env.example" "!.env.sample" "!.env.template")
  for pat in "${patterns[@]}"; do
    if ! grep -qxF "$pat" "$exclude_file" 2>/dev/null; then
      printf "%s\n" "$pat" >> "$exclude_file"
    fi
  done
}

# Copy a directory from MAIN_ROOT into a child worktree without symlinks (uses CoW reflink when supported).
copy_tree() {
  local src="$1"
  local dst="$2"
  mkdir -p "$(dirname "$dst")"
  if [[ -L "$dst" ]]; then
    rm -f "$dst" 2>/dev/null || true
  fi
  if cp --reflink=auto -a "$src" "$dst" 2>/dev/null; then
    return 0
  fi
  cp -Rp "$src" "$dst" 2>/dev/null || true
}

# Copy missing files/subdirectories from src into dst without overwriting tracked worktree files.
merge_copy_dir() {
  local src="$1"
  local dst="$2"
  if [[ -L "$dst" ]]; then
    rm -f "$dst" 2>/dev/null || true
  fi
  if [[ ! -e "$dst" ]]; then
    copy_tree "$src" "$dst"
    return 0
  fi
  if [[ -d "$dst" ]]; then
    if cp --reflink=auto -an "${src}/." "${dst}/" 2>/dev/null; then
      return 0
    fi
    cp -Rn "${src}/." "${dst}/" 2>/dev/null || true
  fi
}

# Safely bootstrap untracked .env* files, node_modules, .venv/venv, and .agents/.agent (all copied, no symlinks)
# from MAIN_ROOT into a child worktree up to depth 3 when missing.
bootstrap_worktree() {
  local main_root="$1"
  local wt_root="$2"
  ensure_git_excludes

  if [[ "$main_root" == "$wt_root" ]]; then
    return 0
  fi

  # 1. Copy untracked .env* files and skills-lock.json (root + monorepo packages up to depth 3) if missing in child worktree
  if [[ "${ORCA_ORCH_BOOTSTRAP_ENV:-1}" != "0" ]]; then
    while IFS= read -r env_path; do
      [[ -n "$env_path" ]] || continue
      local rel="${env_path#"${main_root}/"}"
      local base="${rel##*/}"
      case "$base" in
        .env.example|.env.sample|.env.template) continue ;;
      esac
      local target="${wt_root}/${rel}"
      if [[ -L "$target" ]]; then
        rm -f "$target" 2>/dev/null || true
      fi
      if [[ ! -e "$target" && -d "$(dirname "$target")" ]]; then
        cp -p "$env_path" "$target" 2>/dev/null || true
      fi
    done < <(find "$main_root" -maxdepth 3 \
      \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".agents" -o -name ".agent" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name "dist" -o -name "build" -o -name "target" \) -prune \
      -o -type f \( -name ".env" -o -name ".env.*" -o -name "skills-lock.json" \) -print 2>/dev/null)
  fi

  if [[ "${ORCA_ORCH_BOOTSTRAP_DEPS:-1}" != "0" ]]; then
    # 2. Bootstrap node_modules (root + monorepo workspaces up to depth 3) via copy instead of symlink
    # Never symlink node_modules because Next.js/Turbopack/Metro/bundlers resolve symlinks outside the worktree.
    while IFS= read -r nm_path; do
      [[ -n "$nm_path" ]] || continue
      local rel="${nm_path#"${main_root}/"}"
      local target="${wt_root}/${rel}"
      local wt_pkg_dir
      wt_pkg_dir="$(dirname "$target")"
      [[ -d "$wt_pkg_dir" ]] || continue

      if [[ -L "$target" && "$(readlink "$target" 2>/dev/null || true)" == "$nm_path" ]]; then
        rm -f "$target" 2>/dev/null || true
      fi

      local is_isolated_js=0
      if [[ -f "${wt_pkg_dir}/bun.lock" || -f "${wt_pkg_dir}/bun.lockb" || -f "${wt_pkg_dir}/pnpm-lock.yaml" ]]; then
        is_isolated_js=1
      elif [[ -f "${wt_pkg_dir}/package.json" ]] && grep -qE '"(react-native|expo)"' "${wt_pkg_dir}/package.json" 2>/dev/null; then
        is_isolated_js=1
      fi

      if [[ ! -e "$target" && ! -L "$target" ]]; then
        if (( is_isolated_js == 1 )); then
          if [[ -f "${wt_pkg_dir}/bun.lock" || -f "${wt_pkg_dir}/bun.lockb" ]] && command -v bun >/dev/null 2>&1; then
            (cd "$wt_pkg_dir" && bun install --frozen-lockfile >/dev/null 2>&1 || true)
          elif [[ -f "${wt_pkg_dir}/pnpm-lock.yaml" ]] && command -v pnpm >/dev/null 2>&1; then
            (cd "$wt_pkg_dir" && (pnpm install --frozen-lockfile --offline >/dev/null 2>&1 || pnpm install --frozen-lockfile >/dev/null 2>&1 || true))
          fi
          if [[ ! -e "$target" ]]; then
            copy_tree "$nm_path" "$target"
          fi
        else
          copy_tree "$nm_path" "$target"
        fi
      fi
    done < <(find "$main_root" -maxdepth 3 \
      \( -name ".git" -o -name ".venv" -o -name "venv" -o -name ".agents" -o -name ".agent" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name "dist" -o -name "build" -o -name "target" \) -prune \
      -o -type d -name "node_modules" -print -prune 2>/dev/null)

    # 3. Copy Python .venv / venv (root + monorepo services up to depth 3) if missing in child worktree
    while IFS= read -r venv_path; do
      [[ -n "$venv_path" ]] || continue
      local rel="${venv_path#"${main_root}/"}"
      local target="${wt_root}/${rel}"
      if [[ -L "$target" && "$(readlink "$target" 2>/dev/null || true)" == "$venv_path" ]]; then
        rm -f "$target" 2>/dev/null || true
      fi
      if [[ ! -e "$target" && ! -L "$target" && -d "$(dirname "$target")" ]]; then
        copy_tree "$venv_path" "$target"
      fi
    done < <(find "$main_root" -maxdepth 3 \
      \( -name ".git" -o -name "node_modules" -o -name ".agents" -o -name ".agent" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name "dist" -o -name "build" -o -name "target" \) -prune \
      -o -type d \( -name ".venv" -o -name "venv" \) -print -prune 2>/dev/null)
  fi

  # 4. Copy local .agents / .agent directories (root + monorepo services up to depth 3) into child worktree
  while IFS= read -r agent_path; do
    [[ -n "$agent_path" ]] || continue
    local rel="${agent_path#"${main_root}/"}"
    local target="${wt_root}/${rel}"
    if [[ -d "$(dirname "$target")" ]]; then
      merge_copy_dir "$agent_path" "$target"
    fi
  done < <(find "$main_root" -maxdepth 3 \
    \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name "dist" -o -name "build" -o -name "target" \) -prune \
    -o -type d \( -name ".agents" -o -name ".agent" \) -print -prune 2>/dev/null)
}

resolve_slug() {
  local main_root="$1"
  local slug="${2:-}"
  if [[ -n "$slug" ]]; then
    printf "%s" "$slug"
    return 0
  fi

  local branch cand=""
  branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
  if [[ "$branch" =~ ^(feat|fix|chore|refactor|fanout|task)/(.+)$ ]]; then
    cand="${BASH_REMATCH[2]}"
  elif [[ "$branch" =~ ^(feat|fix|chore|refactor|fanout|task)-(.+)$ ]]; then
    cand="${BASH_REMATCH[2]}"
  fi

  if [[ -n "$cand" && -d "${main_root}/.pipeline/${cand}" ]]; then
    printf "%s" "$cand"
    return 0
  fi

  if [[ -d "${main_root}/.pipeline" ]]; then
    local dname
    while IFS= read -r dname; do
      [[ -n "$dname" ]] || continue
      if [[ -n "$branch" && "$branch" == *"$dname"* ]]; then
        printf "%s" "$dname"
        return 0
      fi
    done < <(ls -1t "${main_root}/.pipeline" 2>/dev/null || true)

    if [[ -n "$cand" ]]; then
      printf "%s" "$cand"
      return 0
    fi
    ls -1t "${main_root}/.pipeline" 2>/dev/null | head -n 1 || true
  elif [[ -n "$cand" ]]; then
    printf "%s" "$cand"
  fi
}

run_one() {
  local label="$1"
  local cmd_str="$2"
  local safe_label="${label//[^a-zA-Z0-9._-]/_}"
  local logfile="/tmp/orca-check-${safe_label}.log"
  if bash -c "$cmd_str" >"$logfile" 2>&1; then
    echo "[PASS] ${label}"
  else
    echo "[FAIL] ${label} (showing last 45 lines of ${logfile}):"
    tail -n 45 "$logfile"
    return 1
  fi
}

detect_pkg_mgr() {
  local dir="$1"
  local wt_root="$2"
  local check_dir
  for check_dir in "$dir" "$wt_root"; do
    [[ -f "${check_dir}/pnpm-lock.yaml" ]] && { echo "pnpm"; return 0; }
    [[ -f "${check_dir}/bun.lockb" || -f "${check_dir}/bun.lock" ]] && { echo "bun"; return 0; }
    [[ -f "${check_dir}/yarn.lock" ]] && { echo "yarn"; return 0; }
  done
  echo "npm"
}

pkg_has_script() {
  local pkg="$1"
  local script_name="$2"
  if command -v node >/dev/null 2>&1; then
    node -e '
      const fs = require("fs");
      const p = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
      const s = p.scripts && p.scripts[process.argv[2]];
      if (!s || /no test specified/i.test(s)) process.exit(1);
    ' "$pkg" "$script_name" 2>/dev/null
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
s = (d.get("scripts") or {}).get(sys.argv[2], "")
sys.exit(0 if s and "no test specified" not in s.lower() else 1)
' "$pkg" "$script_name" 2>/dev/null
  else
    grep -qE "\"${script_name}\"[[:space:]]*:" "$pkg"
  fi
}

find_verify_skills() {
  local root="$1"
  find "$root" -maxdepth 5 \
    \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name "dist" -o -name "build" -o -name "target" \) -prune \
    -o -type f -name "SKILL.md" \( \
      -path "*/.agents/skills/verify-*/SKILL.md" -o \
      -path "*/.agent/skills/verify-*/SKILL.md" -o \
      -path "*/.claude/skills/verify-*/SKILL.md" -o \
      -path "*/.codex/skills/verify-*/SKILL.md" \
    \) -print 2>/dev/null | sort
}

find_companion_skill() {
  local name="$1"
  local main_root="${2:-}"
  local parent_skills
  parent_skills="$(cd "${SKILL_DIR}/.." && pwd)"
  local cand
  for cand in \
    "${parent_skills}/${name}/SKILL.md" \
    "${main_root:+$main_root/.agents/skills/${name}/SKILL.md}" \
    "${main_root:+$main_root/.claude/skills/${name}/SKILL.md}" \
    "${HOME}/.agents/skills/${name}/SKILL.md" \
    "${HOME}/.claude/skills/${name}/SKILL.md" \
    "${HOME}/.codex/skills/${name}/SKILL.md" \
    "${HOME}/.gemini/config/skills/${name}/SKILL.md"; do
    if [[ -n "$cand" && -f "$cand" ]]; then
      printf "%s" "$cand"
      return 0
    fi
  done
  return 0
}

find_venv_dir() {
  local dir="$1"
  local wt_root="$2"
  local main_root="$3"
  local cand
  for cand in "${dir}/.venv" "${dir}/venv" "${wt_root}/.venv" "${wt_root}/venv" "${main_root}/.venv" "${main_root}/venv"; do
    if [[ -d "$cand" ]]; then
      printf "%s" "$cand"
      return 0
    fi
  done
  return 0
}

has_dotnet_manifest() {
  local dir="$1"
  compgen -G "${dir}/*.sln" >/dev/null 2>&1 || compgen -G "${dir}/*.csproj" >/dev/null 2>&1
}

has_subproject_manifest() {
  local dir="$1"
  [[ -f "${dir}/package.json" || -f "${dir}/pyproject.toml" || -f "${dir}/pytest.ini" || -f "${dir}/go.mod" || -f "${dir}/Cargo.toml" ]] || has_dotnet_manifest "$dir"
}

find_subproject_root() {
  local start_path="$1"
  local stop_root="$2"
  local cur="$start_path"
  [[ -f "$cur" ]] && cur="$(dirname "$cur")"
  while [[ -n "$cur" && "$cur" == "${stop_root}"* ]]; do
    if has_subproject_manifest "$cur"; then
      printf "%s" "$cur"
      return 0
    fi
    [[ "$cur" == "$stop_root" ]] && break
    cur="$(dirname "$cur")"
  done
  return 0
}

collect_subprojects() {
  local wt_root="$1"
  local target_dir="${2:-}"
  local -a found=()

  add_unique() {
    local item="$1"
    local existing
    [[ -n "$item" ]] || return 0
    for existing in "${found[@]:-}"; do
      [[ "$existing" == "$item" ]] && return 0
    done
    found+=("$item")
  }

  if [[ -n "$target_dir" ]]; then
    local abs_dir="$target_dir"
    [[ "$abs_dir" != /* ]] && abs_dir="${wt_root}/${target_dir}"
    if [[ ! -d "$abs_dir" ]]; then
      echo "[HALT] Target directory not found: ${target_dir}" >&2
      return 1
    fi
    abs_dir="$(cd "$abs_dir" && pwd)"
    if has_subproject_manifest "$abs_dir"; then
      add_unique "$abs_dir"
    else
      local mdir
      while IFS= read -r mdir; do
        add_unique "$(dirname "$mdir")"
      done < <(find "$abs_dir" -maxdepth 2 \
        \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name "dist" -o -name "build" -o -name "target" -o -name "bin" -o -name "obj" \) -prune \
        -o -type f \( -name "package.json" -o -name "pyproject.toml" -o -name "pytest.ini" -o -name "go.mod" -o -name "Cargo.toml" -o -name "*.sln" -o -name "*.csproj" \) -print 2>/dev/null)
    fi
    printf "%s\n" "${found[@]:-}"
    return 0
  fi

  # 1. Prefer subprojects containing modified/untracked or branch-changed files
  if git -C "$wt_root" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    local changed_files=""
    changed_files="$(git -C "$wt_root" diff --name-only HEAD 2>/dev/null || true)"
    local untracked
    untracked="$(git -C "$wt_root" ls-files --others --exclude-standard 2>/dev/null || true)"
    changed_files="${changed_files}"$'\n'"${untracked}"

    if [[ -z "${changed_files//[[:space:]]/}" ]]; then
      local base_ref="" ref
      for ref in origin/dev dev origin/main main master; do
        if git -C "$wt_root" rev-parse --verify "$ref" >/dev/null 2>&1; then
          base_ref="$(git -C "$wt_root" merge-base "$ref" HEAD 2>/dev/null || true)"
          [[ -n "$base_ref" && "$base_ref" != "$(git -C "$wt_root" rev-parse HEAD 2>/dev/null || true)" ]] && break
          base_ref=""
        fi
      done
      if [[ -n "$base_ref" ]]; then
        changed_files="$(git -C "$wt_root" diff --name-only "${base_ref}..HEAD" 2>/dev/null || true)"
      fi
    fi

    local rel_file subp
    while IFS= read -r rel_file; do
      [[ -n "$rel_file" ]] || continue
      subp="$(find_subproject_root "${wt_root}/${rel_file}" "$wt_root")"
      add_unique "$subp"
    done <<< "$changed_files"
  fi

  # 2. Fallback to root and immediate monorepo directories if nothing matched
  if [[ ${#found[@]} -eq 0 ]]; then
    local mfile
    while IFS= read -r mfile; do
      add_unique "$(dirname "$mfile")"
    done < <(find "$wt_root" -maxdepth 3 \
      \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name "dist" -o -name "build" -o -name "target" -o -name "bin" -o -name "obj" \) -prune \
      -o -type f \( -name "package.json" -o -name "pyproject.toml" -o -name "pytest.ini" -o -name "go.mod" -o -name "Cargo.toml" -o -name "*.sln" -o -name "*.csproj" \) -print 2>/dev/null | sort)
  fi

  printf "%s\n" "${found[@]:-}"
}

run_subproject_checks() {
  local dir="$1"
  local check_type="$2"
  local wt_root="$3"
  local main_root="$4"

  local name="${dir#"${wt_root}"/}"
  [[ "$dir" == "$wt_root" || -z "$name" ]] && name="root"

  local ran=0
  local rc=0

  # Node / TypeScript
  if [[ -f "${dir}/package.json" ]]; then
    local pm script
    pm="$(detect_pkg_mgr "$dir" "$wt_root")"
    for script in test typecheck lint build; do
      if [[ "$check_type" == "all" || "$check_type" == "$script" ]]; then
        if pkg_has_script "${dir}/package.json" "$script"; then
          ran=$((ran + 1))
          run_one "${name}:${script}" "cd \"${dir}\" && ${pm} run ${script}" || rc=1
        fi
      fi
    done
  fi

  # Python
  if [[ -f "${dir}/pyproject.toml" || -f "${dir}/pytest.ini" || -f "${dir}/setup.py" || -d "${dir}/.venv" ]]; then
    local venv_dir
    venv_dir="$(find_venv_dir "$dir" "$wt_root" "$main_root")"

    if [[ "$check_type" == "all" || "$check_type" == "test" ]]; then
      ran=$((ran + 1))
      if [[ -n "$venv_dir" && -x "${venv_dir}/bin/pytest" ]]; then
        run_one "${name}:pytest" "cd \"${dir}\" && \"${venv_dir}/bin/pytest\" -q --tb=short" || rc=1
      elif [[ -n "$venv_dir" && -x "${venv_dir}/bin/python" ]]; then
        run_one "${name}:unittest" "cd \"${dir}\" && \"${venv_dir}/bin/python\" -m unittest discover" || rc=1
      elif command -v uv >/dev/null 2>&1 && [[ -f "${dir}/pyproject.toml" ]]; then
        if uv run --offline --directory "$dir" python -m pytest --version >/dev/null 2>&1; then
          run_one "${name}:uv-pytest" "cd \"${dir}\" && uv run --offline pytest -q --tb=short" || rc=1
        else
          run_one "${name}:uv-unittest" "cd \"${dir}\" && uv run --offline python -m unittest discover" || rc=1
        fi
      elif command -v pytest >/dev/null 2>&1; then
        run_one "${name}:pytest" "cd \"${dir}\" && pytest -q --tb=short" || rc=1
      else
        run_one "${name}:unittest" "cd \"${dir}\" && python3 -m unittest discover" || rc=1
      fi
    fi

    if [[ "$check_type" == "all" || "$check_type" == "typecheck" ]]; then
      if [[ -n "$venv_dir" && -x "${venv_dir}/bin/mypy" ]]; then
        ran=$((ran + 1))
        run_one "${name}:mypy" "cd \"${dir}\" && \"${venv_dir}/bin/mypy\" ." || rc=1
      elif [[ -n "$venv_dir" && -x "${venv_dir}/bin/pyright" ]]; then
        ran=$((ran + 1))
        run_one "${name}:pyright" "cd \"${dir}\" && \"${venv_dir}/bin/pyright\"" || rc=1
      fi
    fi

    if [[ "$check_type" == "all" || "$check_type" == "lint" ]]; then
      if [[ -n "$venv_dir" && -x "${venv_dir}/bin/ruff" ]]; then
        ran=$((ran + 1))
        run_one "${name}:ruff" "cd \"${dir}\" && \"${venv_dir}/bin/ruff\" check ." || rc=1
      elif [[ -n "$venv_dir" && -x "${venv_dir}/bin/flake8" ]]; then
        ran=$((ran + 1))
        run_one "${name}:flake8" "cd \"${dir}\" && \"${venv_dir}/bin/flake8\"" || rc=1
      fi
    fi
  fi

  # Go
  if [[ -f "${dir}/go.mod" ]]; then
    if [[ "$check_type" == "all" || "$check_type" == "test" ]]; then
      ran=$((ran + 1))
      run_one "${name}:go-test" "cd \"${dir}\" && go test ./..." || rc=1
    fi
    if [[ "$check_type" == "all" || "$check_type" == "typecheck" || "$check_type" == "lint" ]]; then
      ran=$((ran + 1))
      run_one "${name}:go-vet" "cd \"${dir}\" && go vet ./..." || rc=1
    fi
    if [[ "$check_type" == "all" || "$check_type" == "build" ]]; then
      ran=$((ran + 1))
      run_one "${name}:go-build" "cd \"${dir}\" && go build ./..." || rc=1
    fi
  fi

  # Rust
  if [[ -f "${dir}/Cargo.toml" ]]; then
    if [[ "$check_type" == "all" || "$check_type" == "test" ]]; then
      ran=$((ran + 1))
      run_one "${name}:cargo-test" "cd \"${dir}\" && cargo test" || rc=1
    fi
    if [[ "$check_type" == "all" || "$check_type" == "typecheck" ]]; then
      ran=$((ran + 1))
      run_one "${name}:cargo-check" "cd \"${dir}\" && cargo check" || rc=1
    fi
    if [[ "$check_type" == "all" || "$check_type" == "build" ]]; then
      ran=$((ran + 1))
      run_one "${name}:cargo-build" "cd \"${dir}\" && cargo build" || rc=1
    fi
  fi

  # .NET / C#
  if has_dotnet_manifest "$dir" && command -v dotnet >/dev/null 2>&1; then
    if [[ "$check_type" == "all" || "$check_type" == "build" || "$check_type" == "typecheck" ]]; then
      ran=$((ran + 1))
      run_one "${name}:dotnet-build" "cd \"${dir}\" && dotnet build --no-restore" || rc=1
    fi
    if [[ "$check_type" == "all" || "$check_type" == "test" ]]; then
      ran=$((ran + 1))
      run_one "${name}:dotnet-test" "cd \"${dir}\" && dotnet test --no-build" || rc=1
    fi
  fi

  if (( ran == 0 )); then
    echo "[SKIP] ${name}: no matching ${check_type} command detected"
  fi
  return $rc
}

extract_chain_agents() {
  local chain="$1"
  local entry agent
  IFS='|' read -ra entries <<< "$chain"
  for entry in "${entries[@]}"; do
    agent="${entry%%:*}"
    [[ -n "$agent" ]] && printf "%s\n" "$agent"
  done
}

cmd="${1:-help}"
shift || true

case "$cmd" in
  init)
    slug="${1:?Usage: pipeline-helper.sh init <feature-slug>}"
    main_root="$(resolve_main_root)"
    load_profiles "$main_root"
    orca_bin="$(resolve_orca_bin)"
    pipeline_dir="${main_root}/.pipeline/${slug}"
    mkdir -p "${pipeline_dir}/screenshots" "${pipeline_dir}/outputs" "${pipeline_dir}/tasks"
    ensure_git_excludes

    emit_shell_var "MAIN_ROOT" "$main_root"
    emit_shell_var "PIPELINE_DIR" "$pipeline_dir"
    emit_shell_var "SKILL_DIR" "$SKILL_DIR"
    emit_shell_var "ORCA_BIN" "$orca_bin"
    emit_shell_var "ADR_DIR" "$ADR_DIR"
    ;;

  resolve)
    main_root="$(resolve_main_root)"
    wt_root="$(resolve_current_root)"
    load_profiles "$main_root"
    orca_bin="$(resolve_orca_bin)"
    bootstrap_worktree "$main_root" "$wt_root"

    slug="$(resolve_slug "$main_root" "${1:-}")"
    emit_shell_var "MAIN_ROOT" "$main_root"
    emit_shell_var "SKILL_DIR" "$SKILL_DIR"
    emit_shell_var "ORCA_BIN" "$orca_bin"
    emit_shell_var "ADR_DIR" "$ADR_DIR"
    if [[ -n "$slug" ]]; then
      emit_shell_var "PIPELINE_DIR" "${main_root}/.pipeline/${slug}"
    fi
    ;;

  profiles)
    export_mode=0
    if [[ "${1:-}" == "--export" ]]; then
      export_mode=1
    fi
    main_root="$(resolve_main_root)"
    load_profiles "$main_root"
    orca_bin="$(resolve_orca_bin)"

    if (( export_mode == 1 )); then
      emit_shell_var "ORCA_BIN" "$orca_bin"
      emit_shell_var "SKILL_DIR" "$SKILL_DIR"
      emit_shell_var "WORKFLOWS_DIR" "${SKILL_DIR}/workflows"
      emit_shell_var "ROLES_DIR" "${SKILL_DIR}/roles"
      emit_shell_var "TEMPLATES_DIR" "${SKILL_DIR}/templates"
      emit_shell_var "REFS_DIR" "${SKILL_DIR}/references"
      emit_shell_var "HELPER" "${SKILL_DIR}/scripts/pipeline-helper.sh"
      emit_shell_var "WORKER_AGENT" "$WORKER_AGENT"
      emit_shell_var "WORKER_MODEL_ARGS" "$WORKER_MODEL_ARGS"
      emit_shell_var "WORKER_FALLBACK_CHAIN" "$WORKER_FALLBACK_CHAIN"
      emit_shell_var "CODER_AGENT" "$CODER_AGENT"
      emit_shell_var "CODER_MODEL_ARGS" "$CODER_MODEL_ARGS"
      emit_shell_var "CODER_FALLBACK_CHAIN" "$CODER_FALLBACK_CHAIN"
      emit_shell_var "SDD_CODER_AGENT" "$SDD_CODER_AGENT"
      emit_shell_var "SDD_CODER_MODEL_ARGS" "$SDD_CODER_MODEL_ARGS"
      emit_shell_var "SDD_CODER_FALLBACK_CHAIN" "$SDD_CODER_FALLBACK_CHAIN"
      emit_shell_var "TESTER_AGENT" "$TESTER_AGENT"
      emit_shell_var "TESTER_MODEL_ARGS" "$TESTER_MODEL_ARGS"
      emit_shell_var "TESTER_FALLBACK_CHAIN" "$TESTER_FALLBACK_CHAIN"
      emit_shell_var "TESTER_RED_AGENT" "$TESTER_RED_AGENT"
      emit_shell_var "TESTER_RED_MODEL_ARGS" "$TESTER_RED_MODEL_ARGS"
      emit_shell_var "TESTER_RED_FALLBACK_CHAIN" "$TESTER_RED_FALLBACK_CHAIN"
      emit_shell_var "FAST_WORKER_AGENT" "$FAST_WORKER_AGENT"
      emit_shell_var "FAST_WORKER_MODEL_ARGS" "$FAST_WORKER_MODEL_ARGS"
      emit_shell_var "REVIEWER_AGENT" "$REVIEWER_AGENT"
      emit_shell_var "REVIEWER_MODEL_ARGS" "$REVIEWER_MODEL_ARGS"
      emit_shell_var "REVIEWER_FALLBACK_CHAIN" "$REVIEWER_FALLBACK_CHAIN"
      emit_shell_var "ADR_DIR" "$ADR_DIR"
    else
      echo "=== Active Orca Orchestrator Configuration ==="
      echo "SKILL_DIR:               ${SKILL_DIR}"
      echo "ORCA_BIN:                ${orca_bin}"
      echo "ADR_DIR:                 ${ADR_DIR}"
      echo "Config Sources:"
      for src in "${ACTIVE_PROFILE_SOURCES[@]}"; do
        echo "  - ${src}"
      done
      echo ""
      echo "Role Routing & Quota Fallback Chains:"
      echo "  WORKER (Critic):       ${WORKER_AGENT} ${WORKER_MODEL_ARGS}  [chain: ${WORKER_FALLBACK_CHAIN}]"
      echo "  CODER (General):       ${CODER_AGENT} ${CODER_MODEL_ARGS}  [chain: ${CODER_FALLBACK_CHAIN}]"
      echo "  SDD_CODER (SDD):       ${SDD_CODER_AGENT} ${SDD_CODER_MODEL_ARGS}  [chain: ${SDD_CODER_FALLBACK_CHAIN}]"
      echo "  TESTER_RED (P1):       ${TESTER_RED_AGENT} ${TESTER_RED_MODEL_ARGS}  [chain: ${TESTER_RED_FALLBACK_CHAIN}]"
      echo "  TESTER (P2 Verify):    ${TESTER_AGENT} ${TESTER_MODEL_ARGS}  [chain: ${TESTER_FALLBACK_CHAIN}]"
      echo "  FAST_WORKER (Shard):   ${FAST_WORKER_AGENT} ${FAST_WORKER_MODEL_ARGS}"
      echo "  REVIEWER (Audit):      ${REVIEWER_AGENT} ${REVIEWER_MODEL_ARGS}  [chain: ${REVIEWER_FALLBACK_CHAIN}]"
    fi
    ;;

  doctor)
    main_root="$(resolve_main_root)"
    load_profiles "$main_root"
    orca_bin="$(resolve_orca_bin)"
    failures=0

    echo "=== Orca Orchestrator Doctor ==="
    echo "OS:                      $(uname -s 2>/dev/null || echo unknown) ($(uname -m 2>/dev/null || echo unknown))"
    echo "SKILL_DIR:               ${SKILL_DIR}"
    echo "MAIN_ROOT:               ${main_root}"

    if command -v git >/dev/null 2>&1; then
      echo "[OK] git: $(git --version)"
    else
      echo "[FAIL] git not found in PATH"
      failures=$((failures + 1))
    fi

    if command -v "$orca_bin" >/dev/null 2>&1 || [[ -x "$orca_bin" ]]; then
      echo "[OK] Orca CLI: ${orca_bin} ($(command -v "$orca_bin" 2>/dev/null || echo "$orca_bin"))"
    else
      echo "[WARN] Orca CLI '${orca_bin}' not found in PATH (set ORCA_CLI_COMMAND or install Orca IDE)"
    fi

    echo ""
    echo "Configured Profile Sources:"
    for src in "${ACTIVE_PROFILE_SOURCES[@]}"; do
      echo "  - ${src}"
    done

    echo ""
    echo "Agent CLI Availability (from active fallback chains):"
    all_agents="$(
      {
        printf "%s\n" "$WORKER_AGENT" "$CODER_AGENT" "$SDD_CODER_AGENT" "$TESTER_AGENT" "$TESTER_RED_AGENT" "$REVIEWER_AGENT"
        extract_chain_agents "$WORKER_FALLBACK_CHAIN"
        extract_chain_agents "$CODER_FALLBACK_CHAIN"
        extract_chain_agents "$SDD_CODER_FALLBACK_CHAIN"
        extract_chain_agents "$TESTER_FALLBACK_CHAIN"
        extract_chain_agents "$TESTER_RED_FALLBACK_CHAIN"
        extract_chain_agents "$REVIEWER_FALLBACK_CHAIN"
      } | awk 'NF && !seen[$0]++'
    )"
    while IFS= read -r ag; do
      [[ -n "$ag" ]] || continue
      if command -v "$ag" >/dev/null 2>&1; then
        echo "  [OK] ${ag}: $(command -v "$ag")"
      elif [[ "$ag" == "antigravity" ]] && [[ -d "${HOME}/.gemini" ]]; then
        echo "  [INFO] ${ag}: Orca-managed agent (local ~/.gemini detected)"
      else
        echo "  [INFO] ${ag}: not directly in shell PATH (may still be managed via Orca runtime)"
      fi
    done <<< "$all_agents"

    echo ""
    echo "Companion Skills & Optional Tooling:"
    rn_path="$(find_companion_skill "rn-testing" "$main_root" || true)"
    pr_path="$(find_companion_skill "pr-review" "$main_root" || true)"
    [[ -n "$rn_path" ]] && echo "  [OK] rn-testing: ${rn_path}" || echo "  [INFO] rn-testing: not installed (optional for React Native/Expo)"
    [[ -n "$pr_path" ]] && echo "  [OK] pr-review: ${pr_path}" || echo "  [INFO] pr-review: not installed (optional standalone PR reviews)"

    for tool in node python3 gh glab; do
      if command -v "$tool" >/dev/null 2>&1; then
        echo "  [OK] ${tool}: $(command -v "$tool")"
      else
        echo "  [INFO] ${tool}: not found (optional)"
      fi
    done

    exit "$failures"
    ;;

  bootstrap-worktree)
    main_root="$(resolve_main_root)"
    wt_root="$(resolve_current_root)"
    load_profiles "$main_root"
    bootstrap_worktree "$main_root" "$wt_root"
    echo "[OK] Bootstrapped worktree (${wt_root}) from ${main_root}"
    ;;

  inventory)
    main_root="$(resolve_main_root)"
    load_profiles "$main_root"
    cd "$main_root"
    is_git=0
    git rev-parse --is-inside-work-tree >/dev/null 2>&1 && is_git=1

    list_project_files() {
      if (( is_git == 1 )); then
        git ls-files
      else
        while IFS= read -r fpath; do
          [[ -n "$fpath" ]] || continue
          printf "%s\n" "${fpath#"${main_root}/"}"
        done < <(find "$main_root" -maxdepth 4 \
          \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name "dist" -o -name "build" -o -name "target" -o -name "bin" -o -name "obj" \) -prune \
          -o -type f -print 2>/dev/null) | sort
      fi
    }

    echo "=== 1. PROJECT RULES & ADR INDEX ==="
    list_project_files | grep -E "(^|/)(AGENTS\.md|CLAUDE\.md|CONTRIBUTING\.md|README\.md|(${ADR_DIR}|docs/adr|docs/decisions|adr)/.*\.md)$" | head -n 20 || echo "(none)"

    echo "=== 2. DETECTED STACK & RECOMMENDED DOMAIN SKILLS ==="
    manifests="$(find "$main_root" -maxdepth 3 \
      \( -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" -o -name ".pipeline" -o -name ".worktrees" -o -name ".next" -o -name "dist" -o -name "build" -o -name "target" -o -name "bin" -o -name "obj" \) -prune \
      -o -type f \( -name "package.json" -o -name "pyproject.toml" -o -name "go.mod" -o -name "Cargo.toml" -o -name "*.sln" -o -name "*.csproj" \) -print 2>/dev/null | sort)"
    if [[ -n "$manifests" ]]; then
      while IFS= read -r mpath; do
        rel_m="${mpath#"${main_root}"/}"
        if [[ "$rel_m" == *package.json ]] && grep -qE '"(react-native|expo)"' "$mpath" 2>/dev/null; then
          rn_skill="$(find_companion_skill "rn-testing" "$main_root" || true)"
          if [[ -n "$rn_skill" ]]; then
            echo "- ${rel_m}: React Native / Expo Mobile -> Attach skill: ${rn_skill}"
          else
            echo "- ${rel_m}: React Native / Expo Mobile -> Optional companion skill 'rn-testing' recommended if installed"
          fi
        else
          echo "- ${rel_m}"
        fi
      done <<< "$manifests"
    else
      echo "- Platform: Generic / Non-App Workspace"
      echo "=== 2b. TOP-LEVEL WORKSPACE FILES & DOCS ==="
      list_project_files | head -n 45 || echo "(none)"
    fi
    verify_skills="$(find_verify_skills "$main_root" || true)"
    if [[ -n "$verify_skills" ]]; then
      while IFS= read -r vpath; do
        [[ -n "$vpath" ]] || continue
        echo "- Project verification skill -> Attach in REQUIRED_SKILLS (for Tester Phase 2): ${vpath}"
      done <<< "$verify_skills"
    fi

    echo "=== 3. EXISTING REUSABLE UI COMPONENTS (Reuse before creating new files!) ==="
    list_project_files | grep -iE "(^|/)(components|ui|shared|views|widgets)/.*\.(tsx|jsx|vue|svelte)$" | grep -vE "\.(test|spec|stories)\." | head -n 45 || echo "(none)"

    echo "=== 4. EXISTING HOOKS, STORES, SERVICES, SCHEMAS & UTILS ==="
    list_project_files | grep -iE "(^|/)(hooks|store|stores|context|utils|lib|helpers|factories|services|repositories|schemas|dto|dtos|contracts|models)/.*\.(ts|tsx|js|jsx|py|go|rs|cs)$" | grep -vE "(\.(test|spec)\.|(^|/)tests?/)" | head -n 45 || echo "(none)"
    ;;

  verify-handoff)
    slug="${1:?Usage: pipeline-helper.sh verify-handoff <slug> <spec|brief|red|coder|tester-p2|reviewer|output|anti-tamper>}"
    stage="${2:?Missing stage: spec|brief|red|coder|tester-p2|reviewer|output|anti-tamper}"
    shift 2 || true
    main_root="$(resolve_main_root)"
    pdir="${main_root}/.pipeline/${slug}"

    case "$stage" in
      spec)
        [[ -s "${pdir}/spec.md" ]] || { echo "[HALT] Missing or empty ${pdir}/spec.md" >&2; exit 1; }
        if grep -qE "^- \[ \]" "${pdir}/spec.md"; then
          echo "[HALT] Unresolved OPEN QUESTIONS (- [ ]) found in ${pdir}/spec.md" >&2
          exit 2
        fi
        if grep -qE "ADR_REQUIRED:\*\* \`?true" "${pdir}/spec.md" && [[ ! -s "${pdir}/adr-draft.md" ]]; then
          echo "[HALT] ADR_REQUIRED is true but ${pdir}/adr-draft.md is missing" >&2
          exit 1
        fi
        if grep -qE "UI_IMPACT:\*\* \`?true" "${pdir}/spec.md" && grep -qE "REQUIRED_SKILLS:\*\* \`?NONE" "${pdir}/spec.md"; then
          echo "[WARN] UI_IMPACT is true but REQUIRED_SKILLS is NONE; attach project/companion UI testing skills if applicable." >&2
        fi
        verify_skills="$(find_verify_skills "$main_root" || true)"
        if [[ -n "$verify_skills" ]] && ! grep -qE "REQUIRED_SKILLS:.*verify-" "${pdir}/spec.md"; then
          vlist="$(printf "%s" "$verify_skills" | tr '\n' ',' | sed 's/,$//; s/,/, /g')"
          echo "[WARN] Project verification skill(s) detected (${vlist}) but not listed in spec.md REQUIRED_SKILLS; attach for Tester Phase 2 unless change is doc-only." >&2
        fi
        if [[ -d "${main_root}/apps" || -d "${main_root}/packages" ]] && grep -qE "VERIFICATION_COMMANDS:.*npm test\b" "${pdir}/spec.md" && ! grep -qE "VERIFICATION_COMMANDS:.*(--workspace|-w |run-checks)" "${pdir}/spec.md"; then
          echo "[WARN] Monorepo detected with unscoped 'npm test' in VERIFICATION_COMMANDS; prefer scoped '--workspace' or '\"\$HELPER\" run-checks'." >&2
        fi
        echo "[OK] spec.md verified for Gate 1"
        ;;
      brief)
        [[ -s "${pdir}/brief.md" ]] || { echo "[HALT] Missing or empty ${pdir}/brief.md" >&2; exit 1; }
        if grep -qE "^- \[ \]" "${pdir}/brief.md"; then
          echo "[HALT] Unresolved OPEN QUESTIONS (- [ ]) found in ${pdir}/brief.md" >&2
          exit 2
        fi
        echo "[OK] brief.md verified"
        ;;
      red)
        [[ -s "${pdir}/red-test-baseline.md" ]] || { echo "[HALT] Missing ${pdir}/red-test-baseline.md" >&2; exit 1; }
        head_line="$(head -n 1 "${pdir}/red-test-baseline.md")"
        [[ "$head_line" =~ ^STATUS:\ (RED_VERIFIED|RED_SKIPPED) ]] || {
          echo "[HALT] Invalid header in red-test-baseline.md: '$head_line'" >&2
          exit 1
        }
        echo "[OK] $head_line"
        ;;
      coder)
        [[ -s "${pdir}/changes.md" ]] || { echo "[HALT] Missing ${pdir}/changes.md" >&2; exit 1; }
        head_line="$(head -n 1 "${pdir}/changes.md")"
        [[ "$head_line" =~ ^STATUS:\ IMPLEMENTED ]] || {
          echo "[HALT] Invalid header in changes.md: '$head_line'" >&2
          exit 1
        }
        echo "[OK] $head_line"
        ;;
      tester-p2)
        [[ -s "${pdir}/test-results.md" ]] || { echo "[HALT] Missing ${pdir}/test-results.md" >&2; exit 1; }
        head_line="$(head -n 1 "${pdir}/test-results.md")"
        [[ "$head_line" =~ ^STATUS:\ (PASS|FAIL) ]] || {
          echo "[HALT] Invalid header in test-results.md: '$head_line'" >&2
          exit 1
        }
        if grep -qE "UI_IMPACT:\*\* \`?true" "${pdir}/spec.md" 2>/dev/null; then
          png_count="$(find "${pdir}/screenshots" -maxdepth 1 -name '*.png' 2>/dev/null | wc -l)"
          if (( png_count == 0 )); then
            echo "[HALT] UI_IMPACT is true but no .png screenshots found in ${pdir}/screenshots/" >&2
            exit 1
          fi
        fi
        echo "[OK] $head_line"
        ;;
      reviewer)
        [[ -s "${pdir}/review.md" ]] || { echo "[HALT] Missing ${pdir}/review.md" >&2; exit 1; }
        head_line="$(head -n 1 "${pdir}/review.md")"
        [[ "$head_line" =~ ^VERDICT:\ (SHIP|NEEDS\ WORK|BLOCK) ]] || {
          echo "[HALT] Invalid header in review.md: '$head_line'" >&2
          exit 1
        }
        echo "[OK] $head_line"
        ;;
      output)
        rel_out="${1:?Usage: verify-handoff <slug> output <relative-or-abs-file>}"
        out_file="$rel_out"
        [[ "$out_file" != /* ]] && out_file="${pdir}/${rel_out}"
        [[ -s "$out_file" ]] || { echo "[HALT] Missing or empty output file: ${out_file}" >&2; exit 1; }
        head_line="$(head -n 1 "$out_file")"
        if [[ ! "$head_line" =~ ^(STATUS:\ (DONE|BLOCKED|FAILED)|VERDICT:\ (APPROVED|NEEDS_REVISION|REJECTED)) ]]; then
          echo "[HALT] Invalid Line-1 header in ${out_file}: '$head_line'" >&2
          exit 1
        fi
        non_empty_lines="$(grep -cve '^[[:space:]]*$' "$out_file" || true)"
        if (( non_empty_lines < 4 )); then
          echo "[HALT] Anti-Empty-Pass rejected trivial output (${non_empty_lines} lines) in ${out_file}" >&2
          exit 1
        fi
        if [[ "$head_line" =~ ^(STATUS:\ DONE|VERDICT:\ APPROVED) ]] && ! grep -qiE "(Evidence|Spot-Checks|Verification|Citations|Inspected|Counts)" "$out_file"; then
          echo "[HALT] Anti-Empty-Pass rejected ${out_file}: missing Evidence/Verification section" >&2
          exit 1
        fi
        echo "[OK] $head_line (${non_empty_lines} lines)"
        ;;
      anti-tamper)
        red_commit="${1:?Usage: verify-handoff <slug> anti-tamper <red-commit> [--to <end-ref>] [--allow-commit <sha>]... [--] <test-paths...>}"
        shift
        end_ref="HEAD"
        explicit_scope=0
        explicit_allow_commits=()
        while [[ $# -gt 0 ]]; do
          case "$1" in
            --to)
              [[ $# -ge 2 ]] || { echo "[HALT] Missing ref after --to" >&2; exit 1; }
              end_ref="$2"
              explicit_scope=1
              shift 2
              ;;
            --to=*)
              end_ref="${1#--to=}"
              explicit_scope=1
              shift
              ;;
            --allow-commit)
              [[ $# -ge 2 ]] || { echo "[HALT] Missing SHA after --allow-commit" >&2; exit 1; }
              explicit_allow_commits+=("$2")
              explicit_scope=1
              shift 2
              ;;
            --allow-commit=*)
              explicit_allow_commits+=("${1#--allow-commit=}")
              explicit_scope=1
              shift
              ;;
            --)
              shift
              break
              ;;
            -*)
              echo "[HALT] Unknown option for anti-tamper: $1" >&2
              exit 1
              ;;
            *)
              break
              ;;
          esac
        done
        (( $# > 0 )) || {
          echo "[HALT] Usage: verify-handoff <slug> anti-tamper <red-commit> [--to <end-ref>] [--allow-commit <sha>]... [--] <test-paths...>" >&2
          exit 1
        }

        red_sha="$(git rev-parse --verify "${red_commit}^{commit}" 2>/dev/null)" || {
          echo "[HALT] Cannot resolve RED_COMMIT: ${red_commit}" >&2
          exit 1
        }
        end_sha="$(git rev-parse --verify "${end_ref}^{commit}" 2>/dev/null)" || {
          echo "[HALT] Cannot resolve end ref: ${end_ref}" >&2
          exit 1
        }
        if ! git merge-base --is-ancestor "$red_sha" "$end_sha"; then
          echo "[TAMPERING] RED_COMMIT (${red_commit}) is not an ancestor of ${end_ref}" >&2
          exit 1
        fi

        allowed_commits=()
        for allow_ref in "${explicit_allow_commits[@]}"; do
          allow_sha="$(git rev-parse --verify "${allow_ref}^{commit}" 2>/dev/null)" || {
            echo "[HALT] Cannot resolve --allow-commit SHA: ${allow_ref}" >&2
            exit 1
          }
          allowed_commits+=("$allow_sha")
        done

        if (( explicit_scope == 0 )) && [[ -s "${pdir}/test-results.md" ]]; then
          test_commit="$(awk -F': ' '/^TEST_COMMIT:/{print $2; exit}' "${pdir}/test-results.md" | tr -d '[:space:]')"
          if [[ -n "$test_commit" && "$test_commit" != "N/A" ]]; then
            coder_commit=""
            if [[ -s "${pdir}/changes.md" ]]; then
              coder_commit="$(awk -F': ' '/^COMMIT:/{print $2; exit}' "${pdir}/changes.md" | tr -d '[:space:]')"
            fi
            coder_sha=""
            if [[ -n "$coder_commit" && "$coder_commit" != "N/A" ]]; then
              coder_sha="$(git rev-parse --verify "${coder_commit}^{commit}" 2>/dev/null || true)"
            fi
            test_sha="$(git rev-parse --verify "${test_commit}^{commit}" 2>/dev/null || true)"
            if [[ -n "$test_sha" && "$test_sha" != "$red_sha" && "$test_sha" != "$coder_sha" ]] && git merge-base --is-ancestor "$test_sha" "$end_sha"; then
              allowed_commits+=("$test_sha")
              echo "[INFO] Excluding Tester Phase 2 TEST_COMMIT (${test_commit}) from Coder anti-tamper; Reviewer must statically audit its diff."
            fi
          fi
        fi

        tampered=0
        while IFS= read -r c; do
          [[ -n "$c" ]] || continue
          skip=0
          for allowed in "${allowed_commits[@]}"; do
            if [[ "$c" == "$allowed" ]]; then
              skip=1
              break
            fi
          done
          (( skip == 1 )) && continue
          changed="$(git diff-tree --no-commit-id --name-only -r "$c" -- "$@")"
          if [[ -n "$changed" ]]; then
            tampered=1
            echo "[TAMPERING] Commit ${c:0:7} modified Phase 1 test file(s):" >&2
            echo "$changed" >&2
          fi
        done < <(git rev-list --no-merges "${red_sha}..${end_sha}")

        if [[ "$end_ref" == "HEAD" ]] && { ! git diff --quiet HEAD -- "$@" || ! git diff --cached --quiet -- "$@"; }; then
          tampered=1
          echo "[TAMPERING] Uncommitted changes detected in Phase 1 test file(s):" >&2
          git diff --stat HEAD -- "$@" >&2
        fi

        if (( tampered == 1 )); then
          exit 1
        fi
        echo "[OK] Phase 1 tests untouched by Coder in ${red_commit}..${end_ref}"
        ;;
      *)
        echo "Unknown stage: $stage" >&2
        exit 1
        ;;
    esac
    ;;

  run-checks)
    check_type="all"
    target_dir=""
    custom_cmd=""
    while [[ $# -gt 0 ]]; do
      case "$1" in
        all|test|typecheck|lint|build)
          check_type="$1"
          shift
          ;;
        --cmd)
          custom_cmd="${2:?Missing command after --cmd}"
          shift 2
          ;;
        --cmd=*)
          custom_cmd="${1#--cmd=}"
          shift
          ;;
        *)
          if [[ -z "$target_dir" ]]; then
            target_dir="$1"
          fi
          shift
          ;;
      esac
    done

    main_root="$(resolve_main_root)"
    wt_root="$(resolve_current_root)"
    load_profiles "$main_root"
    bootstrap_worktree "$main_root" "$wt_root"

    rc=0
    if [[ -n "$custom_cmd" ]]; then
      if [[ -n "$target_dir" ]]; then
        abs_dir="$target_dir"
        [[ "$abs_dir" != /* ]] && abs_dir="${wt_root}/${target_dir}"
        run_one "custom" "cd \"${abs_dir}\" && ${custom_cmd}" || rc=1
      else
        run_one "custom" "cd \"${wt_root}\" && ${custom_cmd}" || rc=1
      fi
      exit $rc
    fi

    subprojects="$(collect_subprojects "$wt_root" "$target_dir")"
    if [[ -z "${subprojects//[[:space:]]/}" ]]; then
      echo "[INFO] No subproject manifests detected (pass --cmd \"<command>\" or check target_dir)."
      exit 0
    fi

    while IFS= read -r sdir; do
      [[ -n "$sdir" ]] || continue
      run_subproject_checks "$sdir" "$check_type" "$wt_root" "$main_root" || rc=1
    done <<< "$subprojects"
    exit $rc
    ;;

  *)
    cat <<EOF
Usage: pipeline-helper.sh <command> [args]
Commands:
  init <feature-slug>                                      Initialize .pipeline/<slug>/, configure git excludes, print runtime env
  resolve [feature-slug]                                   Resolve paths, Orca binary & auto-copy .env*, deps & .agents/.agent
  profiles [--export]                                      Display or export active role profiles and fallback chains
  doctor                                                   Verify git, Orca CLI, agent CLIs, and companion skills
  bootstrap-worktree                                       Copy untracked .env*, deps & .agents/.agent from MAIN_ROOT (no symlinks)
  inventory                                                List project rules, polyglot manifests, reusable components & services
  verify-handoff <slug> <spec|brief|red|coder|tester-p2|reviewer>
                                                           Verify handoff file existence & required header
  verify-handoff <slug> output <file>                      Verify generic output artifact & Anti-Empty-Pass evidence
  verify-handoff <slug> anti-tamper <red-commit> [--to <end-ref>] [--allow-commit <sha>]... [--] <files..>
                                                           Verify Coder did not alter Tester Phase 1 tests
  run-checks [all|test|typecheck|lint|build] [target_dir] [--cmd "<cmd>"]
                                                           Run scoped checks across Node/Python/Go/Rust/.NET with log truncation
EOF
    ;;
esac
